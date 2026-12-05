///|
/// 行の挿入と削除の書き戻し。モデルは編集を記録し（@core.Workbook::row_edits）、保存は開いたときの部品を読み直して、
/// 同じ編集を当て直す。ずらし方の決まりは core と formula だけが持ち、ここはその結果を部品の文字に写す。
///
/// - セル: 元のシートの行だけを動かした写し（式の綴りは変えない）を元の値として、今のモデルと比べる。
///   参照がずれて綴りの変わった式は、変わったセルとして書き直す。動いただけのセルは元の文字のまま、r だけを直す
/// - セルの外（結合、条件付き書式、入力規則、オートフィルター、固定、ハイパーリンク）: 部品の要素を読み、
///   同じ編集を当てたモデルから、範囲と式を書き直す。変わらない要素は元の文字のまま
/// - 定義された名前: workbook.xml の definedName の式を書き直す
/// - ずらせない部品（表、コメント、図、改ページ、拡張の規則など）は、書けば位置が食い違うので断る

///|
/// 行を動かすシートで、残してよい worksheet の直下の子。ほかの子（tableParts、legacyDrawing、drawing、
/// rowBreaks、ignoredErrors、sortState、protectedRanges など）はセルの位置を持ち、ずらせないので断る。
let movable_children : Array[String] = [
  "sheetPr", "dimension", "sheetViews", "sheetFormatPr", "cols", "sheetData", "sheetCalcPr",
  "sheetProtection", "autoFilter", "mergeCells", "phoneticPr", "conditionalFormatting",
  "dataValidations", "hyperlinks", "printOptions", "pageMargins", "pageSetup", "headerFooter",
  "colBreaks", "picture", "extLst",
]

///|
/// そのシートの行を動かす編集（当てた順）。
fn moves_of(
  edits : Array[(String, @core.RowEdit)],
  sheet : String,
) -> Array[@core.RowEdit] {
  let name = sheet.to_lower()
  edits.filter(e => e.0.to_lower() == name).map(e => e.1)
}

///|
/// 部品の中の行が、編集を全部当てた後に移る先。消えれば None。
fn map_row(moves : Array[@core.RowEdit], row : Int32) -> Int32? {
  let mut r = row
  for e in moves {
    match e.row(r) {
      Some(x) => r = x
      None => return None
    }
  }
  Some(r)
}

///|
/// 部品の中の範囲が、編集を全部当てた後に移る先。全部が消えれば None。
fn map_range(moves : Array[@core.RowEdit], range : @core.Range) -> @core.Range? {
  let mut r = range
  for e in moves {
    match e.range(r) {
      Some(x) => r = x
      None => return None
    }
  }
  Some(r)
}

///|
/// 部品から読んだシートに、ブックの行の編集を当て直す。
fn replay(
  part : String,
  sheet : @core.Sheet,
  edits : Array[(String, @core.RowEdit)],
) -> Unit raise XlsxError {
  for e in edits {
    model(
      part,
      sheet.apply_row_edit(e.0, e.1, @formula.row_edit_rewrite(e.0, e.1)),
    )
  }
}

///|
/// 元のシートの、セルと行の情報だけを動かした写し。式の綴りは変えない。セルの差分の元にする。
fn moved_copy(orig : @core.Sheet, moves : Array[@core.RowEdit]) -> @core.Sheet {
  let out = @core.Sheet::new(orig.name())
  for p in orig.cells() {
    if map_row(moves, p.0.row) is Some(r) {
      out.set({ ..p.0, row: r }, p.1) |> ignore
    }
  }
  for p in orig.rows_with_info() {
    if map_row(moves, p.0) is Some(r) {
      out.set_row_info(r, Some(p.1)) |> ignore
    }
  }
  out
}

///|
/// 部品の中の行を、書き戻す位置へ動かす。消える行の位置を返す。
/// 動く行の中の式が dataTable なら断る（r1、r2 の参照をずらさないため）。
fn move_layout(
  part : String,
  layout : SheetLayout,
  moves : Array[@core.RowEdit],
) -> Array[Span] raise XlsxError {
  let kept : Array[RowSpan] = []
  let removed : Array[Span] = []
  for rs in layout.rows {
    match map_row(moves, rs.row) {
      None => removed.push(rs.span)
      Some(r) => {
        if r != rs.row {
          for c in rs.cells {
            if c.formula is Some(f) &&
              layout.slice(f.start, f.tag_end).contains("dataTable") {
              raise fail(
                part,
                "the data table at \{c.at.to_a1()} cannot be moved by a row edit",
              )
            }
          }
        }
        kept.push({
          ..rs,
          row: r,
          cells: rs.cells.map(c => { ..c, at: { ..c.at, row: r } }),
        })
      }
    }
  }
  layout.rows.clear()
  layout.rows.append(kept)
  removed
}

///|
/// 共有の式の組の書き方。forced は組を展開して書くセル、fixed はセルに写す `<f>` の文字。
/// どちらも書き戻す位置で引く。
priv struct SharedPlan {
  forced : Map[@core.CellRef, Bool]
  fixed : Map[@core.CellRef, String]
}

///|
/// 共有の式の組を保てるかを決める。行を動かさないときは、基準の式が変われば展開する（これまでと同じ）。
///
/// 組を保つのは、基準が残り、残ったセルが全部同じ行の数だけ動き、組のどのセルの式も、
/// 基準の今の式をそのセルまでずらしたものと同じとき。基準の式が変わらなければ ref だけを書き直し、
/// 変わっていれば（参照がずれた）基準の `<f>` の式と ref を書き直し、ほかのセルは元の `<f t="shared">` を写す。
/// 読む先が組の中で違うだけ動いた（組の途中の行を読む式の前に入れた）ときは、ずらした式と合わないので展開する。
fn shared_plan(
  part : String,
  layout : SheetLayout,
  shared : SharedFormulas,
  base : @core.Sheet,
  cur : @core.Sheet,
  moves : Array[@core.RowEdit],
) -> SharedPlan raise XlsxError {
  let plan : SharedPlan = { forced: Map([]), fixed: Map([]) }
  // 組ごとの、残ったセル（書き戻す位置）
  let members : Map[Int32, Array[(@core.CellRef, @core.CellRef)]] = Map([])
  for at, si in shared.members {
    match map_row(moves, at.row) {
      Some(r) => {
        let list = members.get(si).unwrap_or([])
        list.push((at, { ..at, row: r }))
        members[si] = list
      }
      None => ()
    }
  }
  let spans : Map[@core.CellRef, CellSpan] = Map([])
  for rs in layout.rows {
    for c in rs.cells {
      spans[c.at] = c
    }
  }
  for si, g in shared.groups {
    let list = members.get(si).unwrap_or([])
    let expand = () => for m in list {
      plan.forced[m.1] = true
    }
    guard map_row(moves, g.anchor.row) is Some(anchor_row) else {
      expand()
      continue
    }
    let anchor : @core.CellRef = { ..g.anchor, row: anchor_row }
    let delta = anchor_row - g.anchor.row
    let before = base.get(anchor).bind(c => c.formula)
    let after = cur.get(anchor).bind(c => c.formula)
    if moves.is_empty() {
      if before != after {
        expand()
      }
      continue
    }
    guard list.iter().all(m => m.1.row - m.0.row == delta) &&
      after is Some({ text, kind: Normal }) &&
      spans.get(anchor) is Some({ formula: Some(fspan), .. }) else {
      expand()
      continue
    }
    // ほかのセルの今の式が、基準の今の式をずらしたものと同じか
    let consistent = list.iter().all(m => {
      m.1 == anchor ||
      (cur.get(m.1).bind(c => c.formula) is Some({ text: t, kind: Normal }) &&
      (Some(@formula.shift_formula(text, anchor, m.1)) catch { _ => None }) ==
      Some(t))
    })
    guard consistent else {
      expand()
      continue
    }
    let range = g.range.bind(r => map_range(moves, r))
    let ref_edit : Array[(String, String?)] = match range {
      Some(r) => [("ref", Some(r.to_a1()))]
      None => []
    }
    let tag = start_tag(part, layout.slice(fspan.start, fspan.tag_end), ref_edit)
    let f = if before == after {
      match fspan.close {
        Some(_) => tag + layout.slice(fspan.tag_end, fspan.end)
        None => tag
      }
    } else {
      let (open, close) = open_close(tag)
      open + xml_text(part, text) + close
    }
    plan.fixed[anchor] = f
    if before != after {
      for m in list {
        if m.1 != anchor &&
          spans.get(m.1) is Some({ formula: Some(ms), .. }) {
          plan.fixed[m.1] = layout.slice(ms.start, ms.end)
        }
      }
    }
  }
  plan
}

///|
/// 新しく足す行の開始タグの属性。行の情報（高さ、隠す、書式、グループ）を写す。
fn row_attrs(row : Int32, info : @core.RowInfo?) -> String {
  let buf = StringBuilder()
  buf.write_string(" r=\"\{row + 1}\"")
  guard info is Some(i) else { return buf.to_string() }
  if i.style is Some(s) {
    buf.write_string(" s=\"\{s}\" customFormat=\"1\"")
  }
  if i.height is Some(h) {
    buf.write_string(" ht=\"\{number_text_plain(h)}\" customHeight=\"1\"")
  }
  if i.hidden {
    buf.write_string(" hidden=\"1\"")
  }
  if i.outline_level > 0 {
    buf.write_string(" outlineLevel=\"\{i.outline_level}\"")
  }
  if i.collapsed {
    buf.write_string(" collapsed=\"1\"")
  }
  buf.to_string()
}

///|
/// 高さのような数を、整数なら小数点なしで書く。
fn number_text_plain(x : Double) -> String {
  if x == x.floor() && x.abs() < 1.0e15 {
    x.to_int64().to_string()
  } else {
    x.to_string()
  }
}

///|
/// `<dimension>` を、今のシートの使っている範囲に書き直す編集。行を動かしたシートで使う
/// （消すと範囲が縮むので、広げるだけの dimension_edit では足りない）。
fn dimension_reset(
  part : String,
  layout : SheetLayout,
  cur : @core.Sheet,
) -> (Int32, Int32, String)? raise XlsxError {
  guard layout.dimension is Some(d) else { return None }
  let tag = layout.slice(d.start, d.tag_end)
  let used = match cur.used_range() {
    Some(r) => r.to_a1()
    None => "A1"
  }
  let edited = start_tag(part, tag, [("ref", Some(used))])
  if edited == tag {
    None
  } else {
    Some((d.start, d.tag_end, edited))
  }
}

///|
/// 編集の前に取っておく、シートのセルの外のモデル。当て直した後と比べ、変わった要素だけを書き直す。
priv struct SheetBefore {
  merges : Array[@core.Range]
  freeze : @core.Freeze?
  auto_filter : @core.AutoFilter?
}

///|
/// 行の編集で変わる、sheetData の外の要素の書き直し。sheet は当て直した後のシート。
fn part_edits(
  part : String,
  src : String,
  sheet : @core.Sheet,
  before : SheetBefore,
  edits : Array[(String, @core.RowEdit)],
  moves : Array[@core.RowEdit],
  prefix : String,
) -> Array[(Int32, Int32, String)] raise XlsxError {
  let top = top_level(part, src)
  let out : Array[(Int32, Int32, String)] = []
  let slice = (s : Span) => src.unsafe_substring(start=s.start, end=s.end)
  let edited_names = edits.map(e => e.0.to_lower())
  for c in top.children {
    if !moves.is_empty() && !movable_children.contains(c.name) {
      raise fail(
        part,
        "<\{c.name}> holds cell positions that a row edit cannot move",
      )
    }
    match c.name {
      "extLst" => {
        let text = slice(c.span)
        let lower = text.to_lower()
        let refers = !moves.is_empty() ||
          edited_names.iter().any(n => lower.contains(n))
        if refers && (text.contains("sqref") || text.contains("xm:f")) {
          raise fail(
            part,
            "the extension list (x14 rules or sparklines) holds cell positions that a row edit cannot move",
          )
        }
      }
      "mergeCells" =>
        if sheet.merges() != before.merges {
          let merges = sheet.merges()
          let text = if merges.is_empty() {
            ""
          } else {
            let buf = StringBuilder()
            let tag = start_tag(
              part,
              src.unsafe_substring(start=c.span.start, end=c.span.tag_end),
              [("count", Some(merges.length().to_string()))],
            )
            let (open, close) = open_close(tag)
            buf.write_string(open)
            for m in merges {
              buf.write_string("<\{prefix}mergeCell ref=\"\{m.to_a1()}\"/>")
            }
            buf.write_string(close)
            buf.to_string()
          }
          out.push((c.span.start, c.span.end, text))
        }
      "autoFilter" =>
        if sheet.auto_filter() != before.auto_filter {
          match sheet.auto_filter() {
            None => out.push((c.span.start, c.span.end, ""))
            Some(af) => {
              if slice(c.span).contains("sortState") {
                raise fail(
                  part, "the sort state of the auto filter cannot be moved by a row edit",
                )
              }
              let tag = start_tag(
                part,
                src.unsafe_substring(start=c.span.start, end=c.span.tag_end),
                [("ref", Some(af.range.to_a1()))],
              )
              out.push((c.span.start, c.span.tag_end, tag))
            }
          }
        }
      "sheetViews" =>
        if sheet.freeze() != before.freeze {
          out.push((c.span.start, c.span.end, freeze_views(part, slice(c.span), before.freeze, sheet.freeze())))
        }
      "conditionalFormatting" =>
        match conditional_edit(part, src, c.span, sheet.name(), edits) {
          Some(t) => out.push((c.span.start, c.span.end, t))
          None => ()
        }
      "dataValidations" =>
        match validations_edit(part, slice(c.span), sheet.name(), edits) {
          Some(t) => out.push((c.span.start, c.span.end, t))
          None => ()
        }
      "hyperlinks" =>
        if !moves.is_empty() {
          match hyperlinks_edit(part, slice(c.span), moves) {
            Some(t) => out.push((c.span.start, c.span.end, t))
            None => ()
          }
        }
      _ => ()
    }
  }
  out
}

///|
/// 要素の文字を木にする。
fn element_of(part : String, text : String) -> @xml.Element raise XlsxError {
  (@xml.parse(text) catch { e => raise fail(part, "\{e}") }).root()
}

///|
/// 固定した行の数を書き直した sheetViews。固定した行が無くなる（列だけを固定していた）変更は、
/// 枠の種類（activePane、selection の pane）も変わるので断る。
fn freeze_views(
  part : String,
  text : String,
  before : @core.Freeze?,
  after : @core.Freeze?,
) -> String raise XlsxError {
  guard before is Some(b) && after is Some(a) && a.rows > 0 && b.rows > 0 else {
    raise fail(
      part, "a row edit that removes all frozen rows is not supported",
    )
  }
  let e = element_of(part, text)
  guard child(e, "sheetView").bind(v => child(v, "pane")) is Some(pane) else {
    raise fail(part, "no frozen pane")
  }
  let set = (name : String, value : String) => {
    pane.set_attr(name, value) catch {
      err => raise fail(part, "cannot edit the pane: \{err}")
    }
  }
  set("ySplit", a.rows.to_string())
  match pane.attr("topLeftCell").bind(t => @core.CellRef::parse(t)) {
    Some(tl) =>
      set("topLeftCell", { ..tl, row: tl.row + a.rows - b.rows }.to_a1())
    None => ()
  }
  e.to_string()
}

///|
/// 条件付き書式に行の編集を当て直した文字。変わらなければ None、規則の範囲が全部消えれば空の文字。
/// 要素を core のモデルとして読み（apply_subtree）、同じ編集を当て、範囲（sqref）と式（`<formula>`）を書き戻す。
fn conditional_edit(
  part : String,
  src : String,
  span : Span,
  sheet_name : String,
  edits : Array[(String, @core.RowEdit)],
) -> String? raise XlsxError {
  let tmp = @core.Sheet::new(sheet_name)
  apply_subtree(part, tmp, src, span.start, span.end)
  let orig = tmp.conditional_formats()
  replay(part, tmp, edits)
  let now = tmp.conditional_formats()
  if now == orig {
    return None
  }
  guard now is [cf] else { return Some("") }
  let e = element_of(part, src.unsafe_substring(start=span.start, end=span.end))
  set_attr(part, e, "sqref", sqref_text(cf.ranges))
  for i, r in children(e, "cfRule").to_array() {
    guard cf.rules.get(i) is Some(rule) else { break }
    set_formulas(part, r, "formula", cf_texts(rule.kind))
  }
  Some(e.to_string())
}

///|
/// 入力規則に行の編集を当て直した文字。変わらなければ None、規則が全部消えれば空の文字。
fn validations_edit(
  part : String,
  text : String,
  sheet_name : String,
  edits : Array[(String, @core.RowEdit)],
) -> String? raise XlsxError {
  let e = element_of(part, text)
  let kept : Array[@xml.Node] = []
  let mut changed = false
  let mut count = 0
  for node in e.children {
    guard node is Element(dv) && local_name(dv.name) == "dataValidation" else {
      kept.push(node)
      continue
    }
    let tmp = @core.Sheet::new(sheet_name)
    model(part, tmp.add_validation(validation(part, dv)))
    let orig = tmp.validations()
    replay(part, tmp, edits)
    match tmp.validations() {
      [v] => {
        if [v] != orig {
          changed = true
          set_attr(part, dv, "sqref", sqref_text(v.ranges))
          let fs = dv_texts(v.kind)
          set_formulas(part, dv, "formula1", fs.get(0).map(f => [f]).unwrap_or([]))
          set_formulas(part, dv, "formula2", fs.get(1).map(f => [f]).unwrap_or([]))
        }
        count += 1
        kept.push(node)
      }
      _ => changed = true
    }
  }
  if !changed {
    return None
  }
  if count == 0 {
    return Some("")
  }
  e.children.clear()
  e.children.append(kept)
  set_attr(part, e, "count", count.to_string())
  Some(e.to_string())
}

///|
/// ハイパーリンクの ref を動かした文字。変わらなければ None、全部消えれば空の文字。
/// 消えたリンクの関係（r:id の指す先）は、.rels に残しても開くのに差し支えないので残す。
fn hyperlinks_edit(
  part : String,
  text : String,
  moves : Array[@core.RowEdit],
) -> String? raise XlsxError {
  let e = element_of(part, text)
  let kept : Array[@xml.Node] = []
  let mut changed = false
  let mut count = 0
  for node in e.children {
    guard node is Element(h) && h.attr("ref") is Some(text_ref) else {
      kept.push(node)
      continue
    }
    guard @core.Range::parse(text_ref) is Some(r) else {
      raise fail(part, "bad hyperlink ref \{text_ref}")
    }
    match map_range(moves, r) {
      Some(moved) => {
        if moved != r {
          changed = true
          set_attr(part, h, "ref", moved.to_a1())
        }
        count += 1
        kept.push(node)
      }
      None => changed = true
    }
  }
  if !changed {
    return None
  }
  if count == 0 {
    return Some("")
  }
  e.children.clear()
  e.children.append(kept)
  Some(e.to_string())
}

///|
fn set_attr(
  part : String,
  e : @xml.Element,
  name : String,
  value : String,
) -> Unit raise XlsxError {
  e.set_attr(name, value) catch {
    err => raise fail(part, "cannot set \{name}: \{err}")
  }
}

///|
/// 子の name の要素の文字を、順に texts に置き換える。数は読んだときと同じ（式の数は規則の種類で決まる）。
fn set_formulas(
  part : String,
  e : @xml.Element,
  name : StringView,
  texts : Array[String],
) -> Unit raise XlsxError {
  for i, f in children(e, name).to_array() {
    guard texts.get(i) is Some(t) else { break }
    if f.text() == t {
      continue
    }
    f.children.clear()
    f.children.push(
      @xml.Node::text(
        @xml.Text::of(t) catch {
          err => raise fail(part, "cannot write a formula: \{err}")
        },
      ),
    )
  }
}

///|
fn sqref_text(ranges : Array[@core.Range]) -> String {
  ranges.map(r => r.to_a1()).join(" ")
}

///|
fn comparison_texts(c : @core.Comparison) -> Array[String] {
  match c {
    Between(a, b) | NotBetween(a, b) => [a, b]
    Equal(a)
    | NotEqual(a)
    | GreaterThan(a)
    | GreaterThanOrEqual(a)
    | LessThan(a)
    | LessThanOrEqual(a) => [a]
  }
}

///|
/// 条件付き書式の規則の `<formula>` の並び（cf_rule が読んだ順）。
fn cf_texts(kind : @core.CfKind) -> Array[String] {
  match kind {
    Expression(t) => [t]
    CellIs(c) => comparison_texts(c)
    DuplicateValues | UniqueValues | Unsupported(_) => []
  }
}

///|
/// 入力規則の formula1 と formula2（validation が読んだ順）。
fn dv_texts(kind : @core.ValidationKind) -> Array[String] {
  match kind {
    AnyValue => []
    List(t) | Custom(t) => [t]
    Whole(c) | Decimal(c) | Date(c) | Time(c) | TextLength(c) =>
      comparison_texts(c)
  }
}

///|
/// 行の編集を当てた定義された名前を、workbook.xml に書く。変わった名前の式だけを書き換える。
/// 名前は definedName の要素の順に読んだので（Book::open）、同じ順で対応する。
fn save_defined_names(
  archive : @zip.Archive,
  part : String,
  before : Array[@core.DefinedName],
  after : Array[@core.DefinedName],
) -> Unit raise XlsxError {
  let (bom, src) = part_text(archive, part)
  let top = top_level(part, src)
  guard top.children.search_by(c => c.name == "definedNames") is Some(i) else {
    raise fail(part, "no definedNames")
  }
  let span = top.children[i].span
  let e = element_of(part, src.unsafe_substring(start=span.start, end=span.end))
  for k, d in children(e, "definedName").to_array() {
    guard before.get(k) is Some(b) && after.get(k) is Some(a) else { break }
    set_formulas_self(part, d, b.formula, a.formula)
  }
  put_text(
    archive,
    part,
    bom,
    apply_edits(src, [(span.start, span.end, e.to_string())]),
  )
}

///|
/// 要素の文字を before から after に置き換える。同じなら触らない。
fn set_formulas_self(
  part : String,
  e : @xml.Element,
  before : String,
  after : String,
) -> Unit raise XlsxError {
  if before == after {
    return
  }
  e.children.clear()
  e.children.push(
    @xml.Node::text(
      @xml.Text::of(after) catch {
        err => raise fail(part, "cannot write a defined name: \{err}")
      },
    ),
  )
}

///|
/// 行を動かすシートを指しうる、シートの外の部品（グラフ、ピボットのキャッシュ）を断る。
/// これらはシートの名前付きの参照を持つが、ずらさないので、書けば指す先が食い違う。
fn check_outside_refs(
  archive : @zip.Archive,
  edits : Array[(String, @core.RowEdit)],
) -> Unit raise XlsxError {
  let names = edits.map(e => e.0.to_lower())
  for entry in archive.entries() {
    let name = entry.name()
    guard name.has_prefix("xl/charts/") || name.has_prefix("xl/pivotCache/") else {
      continue
    }
    guard part_bytes(archive, name) is Some(bytes) else { continue }
    let text = (@xml.decode_utf8(bytes) catch { _ => continue }).1.to_lower()
    for n in names {
      if text.contains(n) {
        raise fail(
          name, "a chart or pivot cache refers to a sheet whose rows were edited",
        )
      }
    }
  }
}
