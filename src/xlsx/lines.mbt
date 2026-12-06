///|
/// 行の挿入と削除の書き戻し。モデルは編集を記録し（@core.Workbook::line_edits）、保存は開いたときの部品を読み直して、
/// 同じ編集を当て直す。ずらし方の決まりは core と formula だけが持ち、ここはその結果を部品の文字に写す。
///
/// - セル: 元のシートの行だけを動かした写し（式の綴りは変えない）を元の値として、今のモデルと比べる。
///   参照がずれて綴りの変わった式は、変わったセルとして書き直す。動いただけのセルは元の文字のまま、r だけを直す
/// - セルの外（結合、条件付き書式、入力規則、オートフィルター、固定、ハイパーリンク）: 部品の要素を読み、
///   同じ編集を当てたモデルから、範囲と式を書き直す。変わらない要素は元の文字のまま
/// - 定義された名前: workbook.xml の definedName の式を書き直す
/// - 表、メモ、図: 部品の位置を同じ編集でずらす（placed.mbt）
/// - ずらせない部品（改ページ、拡張の規則など）は、書けば位置が食い違うので断る

///|
/// 行を動かすシートで、残してよい worksheet の直下の子。ほかの子（rowBreaks、ignoredErrors、sortState、
/// protectedRanges、controls など）はセルの位置を持ち、ずらせないので断る。表、メモ、図（tableParts、legacyDrawing、
/// drawing）は placed.mbt がずらす。
let movable_children : Array[String] = [
  "sheetPr", "dimension", "sheetViews", "sheetFormatPr", "cols", "sheetData", "sheetCalcPr",
  "sheetProtection", "autoFilter", "mergeCells", "phoneticPr", "conditionalFormatting",
  "dataValidations", "hyperlinks", "printOptions", "pageMargins", "pageSetup", "headerFooter",
  "colBreaks", "picture", "extLst", "tableParts", "legacyDrawing", "drawing",
]

///|
/// そのシートの行を動かす編集（当てた順）。
fn moves_of(
  edits : Array[(String, @core.LineEdit)],
  sheet : String,
) -> Array[@core.LineEdit] {
  let name = sheet.to_lower()
  edits.filter(e => e.0.to_lower() == name).map(e => e.1)
}

///|
fn map_row(moves : Array[@core.LineEdit], row : Int32) -> Int32? {
  @core.whole_index_after(moves[:], Rows, row)
}

///|
/// 部品の中のセルの文字が書き戻す位置。行全体と列全体の編集だけで動かす（map_row と同じ）。
/// 帯の編集（セルの挿入と削除）で動いたセルは、ここで動かさず、元の位置と新しい位置の両方を変わったセルとして
/// モデルから書き直す。WHY: 部品の文字は行ごとに並び、行をまたいでセルの文字を移す作りが無い
fn map_cell(
  moves : Array[@core.LineEdit],
  at : @core.CellRef,
) -> @core.CellRef? {
  guard map_row(moves, at.row) is Some(row) &&
    @core.whole_index_after(moves[:], Cols, at.col) is Some(col) else {
    return None
  }
  Some({ row, col, })
}

///|
/// 列の編集のうち、セルの列を実際に動かすもの。どのセルの列も変わらなければ空（行を書き直さず、元のバイト列を保つ）。
fn cols_moving(
  orig : @core.Sheet,
  moves : Array[@core.LineEdit],
) -> Array[@core.LineEdit] {
  let cols = moves.filter(e => e.axis() is Cols)
  if cols.is_empty() {
    return []
  }
  let moved = orig
    .cells()
    .any(p => @core.whole_index_after(cols[:], Cols, p.0.col) != Some(p.0.col))
  if moved {
    cols
  } else {
    []
  }
}

///|
fn map_range(
  moves : Array[@core.LineEdit],
  range : @core.Range,
) -> @core.Range? {
  @core.range_after(moves[:], range)
}

///|
/// 部品から読んだシートに、ブックの行の編集を当て直す。
fn replay(
  part : String,
  sheet : @core.Sheet,
  edits : Replay,
) -> Unit raise XlsxError {
  for e in edits.lines {
    model(
      part,
      sheet.apply_line_edit(
        e.0,
        e.1,
        @formula.line_edit_rewrite(e.0, e.1),
        shift=@formula.formula_shift(),
      ),
    )
  }
  // シートの削除では書き換えない。消したシートを指す規則の式は、モデルでは #REF! になって元と違うので、
  // 規則の書き直し（rules_write.mbt）がモデルの式を書く。セルと名前の式は、保存がモデルから書く
  for r in edits.renames {
    guard r.1 is Some(to) else { continue }
    model(part, sheet.rewrite_formulas(@formula.sheet_rename_rewrite(r.0, to)))
    |> ignore
  }
}

///|
/// 当て直しの前に、セルのふつうの式を外し、値のある印にする。配列数式とこぼれる式はそのまま残す。
/// WHY: 当て直した元のシートは、断る理由（配列数式を割る、値を端の外へ押し出す）と、シート全体の情報（行の情報、結合、
/// 規則など）を比べるのにだけ使い、セルの式は使わない（セルの比べは当て直す前の写しで行う）。式を残すと、編集の数だけ
/// 全部の式を読んで書き換え、実際のブック（式 6040、行の編集 20 回）で保存が 1.8 秒かかった。
/// 値が空の式のセルも、端の外へ押し出せば断るよう、空でない値にする
fn drop_cell_formulas(sheet : @core.Sheet) -> Unit {
  let plain = sheet
    .content_cells()
    .filter(p => p.1.formula is Some({ kind: Normal, .. }))
    .to_array()
  for p in plain {
    let (at, cell) = p
    let value : @core.Value = if cell.value == Empty {
      Number(0.0)
    } else {
      cell.value
    }
    sheet.set(at, cell.with_value(value).with_formula(None)) |> ignore
  }
}

///|
/// `<hyperlinks>` の location（ブックの中の行き先 `シート!A1`）の、名前を変えたシートの名前を書き換える。
/// 消したシートを指す location は、Excel と同じく行き先の無いリンクとして残す（未検証）。変わらなければ None。
/// FIXME: Excel がシートの名前の変更でハイパーリンクの行き先を書き換えるかは、実機で確かめていない
fn hyperlink_renames(
  part : String,
  text : String,
  renames : Array[(String, String?)],
) -> String? raise XlsxError {
  if renames.iter().all(r => r.1 is None) {
    return None
  }
  let e = element_of(part, text)
  let mut changed = false
  for h in children(e, "hyperlink") {
    guard h.attr("location") is Some(loc) else { continue }
    let mut now = loc
    for r in renames {
      match r.1 {
        // 消したシートを指すリンクは元のまま残し、後の名前の変更（消した名前を別のシートに付ける）でも書き換えない
        None =>
          if @formula.refers_to_sheet(now, r.0) {
            now = loc
            break
          }
        Some(to) =>
          if @formula.sheet_rename_rewrite(r.0, to)(now, "", 0, 0) is Some(t) {
            now = t
          }
      }
    }
    if now != loc {
      set_attr(part, h, "location", now)
      changed = true
    }
  }
  if changed {
    Some(e.to_string())
  } else {
    None
  }
}

///|
/// 開いたときの部品に当て直す編集。行の編集（シートの名前は開いたときの名前）を当ててから、シートの名前の変更と
/// 削除（元の名前, 新しい名前。消したら None）を当てた順に当てる。名前の変更と削除は行を動かさないので、
/// 行の編集との順を入れ替えても結果は同じ（sheets.mbt の sheet_history）。
priv struct Replay {
  lines : Array[(String, @core.LineEdit)]
  renames : Array[(String, String?)]
}

///|
fn Replay::is_empty(self : Replay) -> Bool {
  self.lines.is_empty() && self.renames.is_empty()
}

///|
/// 元のシートの、セルと行の情報だけを動かした写し。式の綴りは変えない。セルの差分の元にする。
/// 列の情報は写さない（列の編集の書き戻しは <cols> を part_edits が書く）。
fn moved_copy(orig : @core.Sheet, moves : Array[@core.LineEdit]) -> @core.Sheet {
  let out = @core.Sheet::new(orig.name())
  for p in orig.cells() {
    if map_cell(moves, p.0) is Some(at) {
      out.set(at, p.1) |> ignore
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
fn move_layout(
  layout : SheetLayout,
  moves : Array[@core.LineEdit],
) -> Array[Span] {
  let kept : Array[RowSpan] = []
  let removed : Array[Span] = []
  for rs in layout.rows {
    match map_row(moves, rs.row) {
      None => removed.push(rs.span)
      Some(r) => kept.push({ ..rs, row: r, })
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
  moves : Array[@core.LineEdit],
) -> SharedPlan raise XlsxError {
  let plan : SharedPlan = { forced: Map([]), fixed: Map([]), }
  // 組ごとの、残ったセル（書き戻す位置）
  let members : Map[Int32, Array[(@core.CellRef, @core.CellRef)]] = Map([])
  for at, si in shared.members {
    match map_cell(moves, at) {
      Some(to) => {
        let list = members.get(si).unwrap_or([])
        list.push((at, to))
        members[si] = list
      }
      None => ()
    }
  }
  // 組のセルの `<c>` の位置。組のセルのある行だけを読み直し、組のセルの位置だけを残す。
  // WHY 行の全部を残さない: 実際のブックでは組のある行に 1 行 700 ほどのセルがあり、全部を残すと保存の山が約 20MB 高くなった
  let rows_by_row : Map[Int32, RowSpan] = Map([])
  for rs in layout.rows {
    rows_by_row[rs.row] = rs
  }
  let wanted : Map[@core.CellRef, Bool] = Map([])
  for _, list in members {
    for m in list {
      wanted[m.1] = true
    }
  }
  for _, g in shared.groups {
    if map_cell(moves, g.anchor) is Some(a) {
      wanted[a] = true
    }
  }
  let read_rows : Map[Int32, Bool] = Map([])
  let found : Map[@core.CellRef, CellSpan] = Map([])
  let span_of = (at : @core.CellRef) => {
    if !read_rows.contains(at.row) {
      read_rows[at.row] = true
      if rows_by_row.get(at.row) is Some(rs) {
        for c in layout.row_cells(part, rs) {
          if c.to is Some(to) && wanted.contains(to) {
            found[to] = c
          }
        }
      }
    }
    found.get(at)
  }
  for si, g in shared.groups {
    let list = members.get(si).unwrap_or([])
    let expand = () => {
      for m in list {
        plan.forced[m.1] = true
      }
    }
    guard map_cell(moves, g.anchor) is Some(anchor) else {
      expand()
      continue
    }
    let (drow, dcol) = (anchor.row - g.anchor.row, anchor.col - g.anchor.col)
    let before = base.get(anchor).bind(c => c.formula)
    let after = cur.get(anchor).bind(c => c.formula)
    if moves.is_empty() {
      if !same_formula(before, after) {
        expand()
      }
      continue
    }
    guard list
      .iter()
      .all(m => m.1.row - m.0.row == drow && m.1.col - m.0.col == dcol) &&
      after is Some({ text, kind: Normal, }) &&
      span_of(anchor) is Some({ formula: Some(fspan), .. }) else {
      expand()
      continue
    }
    // ほかのセルの今の式が、基準の今の式をずらしたものと同じか
    let consistent = list
      .iter()
      .all(m => {
        m.1 == anchor ||
        (
          cur.get(m.1).bind(c => c.formula) is Some({ text: t, kind: Normal, }) &&
          (Some(@formula.shift_formula(text, anchor, m.1)) catch { _ => None }) ==
          Some(t)
        )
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
    let tag = start_tag(
      part,
      layout.slice(fspan.start, fspan.tag_end),
      ref_edit,
    )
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
        if m.1 != anchor && span_of(m.1) is Some({ formula: Some(ms), .. }) {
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
  match i.height {
    Some(Custom(h)) =>
      buf.write_string(" ht=\"\{number_text_plain(h)}\" customHeight=\"1\"")
    Some(Fitted(h)) => buf.write_string(" ht=\"\{number_text_plain(h)}\"")
    None => ()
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
/// 結合の一覧を書いた `<mergeCells>` の文字。tag は元の開始タグ（count だけを直す）。結合が無ければ空の文字。
fn merge_cells_text(
  part : String,
  tag : String,
  merges : Array[@core.Range],
  prefix : String,
) -> String raise XlsxError {
  if merges.is_empty() {
    return ""
  }
  let buf = StringBuilder()
  let tag = start_tag(part, tag, [("count", Some(merges.length().to_string()))])
  let (open, close) = open_close(tag)
  buf.write_string(open)
  for m in merges {
    buf.write_string("<\{prefix}mergeCell ref=\"\{m.to_a1()}\"/>")
  }
  buf.write_string(close)
  buf.to_string()
}

///|
/// 行の編集で変わる、sheetData の外の要素の書き直し。sheet は当て直した後のシート。
fn part_edits(
  _archive : Overlay,
  part : String,
  src : Src,
  sheet : @core.Sheet,
  before : SheetBefore,
  edits : Replay,
  moves : Array[@core.LineEdit],
  prefix : String,
) -> Array[(Int32, Int32, String)] raise XlsxError {
  let top = top_level(part, src)
  let out : Array[(Int32, Int32, String)] = []
  let slice = (s : Span) => src.slice(s.start, s.end)
  // 列全体を動かす編集。帯の列の編集は、列の情報と列の改ページを動かさない
  let cols_move = moves.iter().any(e => e.axis() is Cols && e.across() is Whole)
  check_sheet_movable(
    part,
    src,
    top,
    !moves.is_empty(),
    cols_move,
    edits.lines.map(e => e.0),
  )
  for c in top.children {
    match c.name {
      "mergeCells" =>
        if sheet.merges() != before.merges {
          let text = merge_cells_text(
            part,
            src.slice(c.span.start, c.span.tag_end),
            sheet.merges(),
            prefix,
          )
          out.push((c.span.start, c.span.end, text))
        }
      "autoFilter" => {
        let text = slice(c.span)
        // 絞り込みの列の番号は、範囲が変わらなくても列が動けばずれる（足して消す、範囲が端で止まる）
        let refilter = moves.iter().any(e => e.axis() is Cols) &&
          text.contains("filterColumn")
        if sheet.auto_filter() != before.auto_filter || refilter {
          match (sheet.auto_filter(), before.auto_filter) {
            (None, _) => out.push((c.span.start, c.span.end, ""))
            (Some(af), old) => {
              if text.contains("sortState") {
                raise fail(
                  part, "the sort state of the auto filter cannot be moved by a row or column edit",
                )
              }
              match old {
                Some(o) if refilter =>
                  if filter_columns_edit(part, text, o.range, af.range, moves)
                    is Some(edited) {
                    out.push((c.span.start, c.span.end, edited))
                  }
                _ => {
                  let tag = start_tag(
                    part,
                    src.slice(c.span.start, c.span.tag_end),
                    [("ref", Some(af.range.to_a1()))],
                  )
                  out.push((c.span.start, c.span.tag_end, tag))
                }
              }
            }
          }
        }
      }
      "sheetViews" =>
        if sheet.freeze() != before.freeze {
          out.push(
            (
              c.span.start,
              c.span.end,
              freeze_views(part, slice(c.span), before.freeze, sheet.freeze()),
            ),
          )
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
      "customSheetViews" =>
        if !moves.is_empty() {
          match custom_views_edit(part, slice(c.span), moves) {
            Some(t) => out.push((c.span.start, c.span.end, t))
            None => ()
          }
        }
      "cols" =>
        if cols_move {
          match cols_edit(part, slice(c.span), moves) {
            Some(t) => out.push((c.span.start, c.span.end, t))
            None => ()
          }
        }
      "hyperlinks" => {
        let moved = if moves.is_empty() {
          None
        } else {
          hyperlinks_edit(part, slice(c.span), moves)
        }
        let text = moved.unwrap_or(slice(c.span))
        match hyperlink_renames(part, text, edits.renames) {
          Some(t) => out.push((c.span.start, c.span.end, t))
          None =>
            if moved is Some(t) {
              out.push((c.span.start, c.span.end, t))
            }
        }
      }
      _ => ()
    }
  }
  out
}

///|
/// 行の編集を書き戻せないシートの部品を断る。moving は行を動かすシートか、edited は行を動かすシートの名前。
/// 保存（part_edits）と、編集の前の確かめ（Book::check_line_edit）が同じ決まりで断るよう、ここに寄せる。
/// - 行を動かすシートの、セルの位置を持つのにずらさない子（movable_children の外）
/// - データテーブル（`<f t="dataTable">` の r1、r2 をずらさない）と、色のスケールなどの式の閾値（`<cfvo type="formula">`）
/// - 拡張（x14 の条件付き書式と入力規則、スパークライン）の範囲と式。ほかのシートの拡張も、編集したシートを指せば断る
/// ユーザー設定のビュー（`<customSheetViews>`）は、改ページと並べ替えの状態を持たないものだけを通す。
fn check_sheet_movable(
  part : String,
  src : Src,
  top : TopLevel,
  moving : Bool,
  cols : Bool,
  edited : Array[String],
) -> Unit raise XlsxError {
  // 写さずに探す。sheetData は部品のほとんど（実際のブックで約 19MB の String）で、写すと保存の山がその分高くなる
  let slice = (s : Span) => src.slice(s.start, s.end)
  for c in top.children {
    // 列の改ページは列の位置を持ち、ずらさない。ユーザー設定のビューのオートフィルターの絞り込みは、列の番号（colId）を持つ
    if cols &&
      (
        c.name == "colBreaks" ||
        (c.name == "customSheetViews" && slice(c.span).contains("filterColumn"))
      ) {
      raise fail(
        part,
        "<\{c.name}> holds column positions that a column edit cannot move",
      )
    }
    // ユーザー設定のビューは通す。オートフィルターの範囲は part_edits がずらす。選んだセルと表示の左上
    // （selection、pane の topLeftCell）はずらさないが、ずれても表示の位置が変わるだけで、ブックの中身は食い違わない。
    // 改ページと並べ替えの状態を持てば断る
    if moving &&
      c.name == "customSheetViews" &&
      !(slice(c.span).contains("Breaks") || slice(c.span).contains("sortState")) {
      continue
    }
    if moving && !movable_children.contains(c.name) {
      raise fail(
        part,
        "<\{c.name}> holds cell positions that a row or column edit cannot move",
      )
    }
    match c.name {
      "sheetData" if moving && slice(c.span).contains("dataTable") =>
        raise fail(part, "a data table cannot be moved by a row or column edit")
      "conditionalFormatting" if moving &&
        slice(c.span).contains("type=\"formula\"") =>
        raise fail(
          part, "a formula threshold of a color scale, data bar or icon set cannot be moved by a row or column edit",
        )
      "extLst" => {
        let text = slice(c.span)
        let refers = moving || edited.iter().any(n => mentions_sheet(text, n))
        if refers && (text.contains("sqref") || text.contains("xm:f")) {
          raise fail(
            part, "the extension list (x14 rules or sparklines) holds cell positions that a row or column edit cannot move",
          )
        }
      }
      _ => ()
    }
  }
}

///|
/// シートの `<drawing r:id>` が指す図の部品に、アンカー（図や画像の置き場所）が 1 つも無いか。
/// 図の部品が見つからなければ false（断る側にする）。
fn empty_drawing(
  archive : Overlay,
  part : String,
  child : TopChild,
) -> Bool raise XlsxError {
  guard rel_id(child.attrs) is Some(id) else { return false }
  let rels = read_rels(archive, part)
  guard rels.search_by(r => r.id == id) is Some(i) else { return false }
  guard part_bytes(archive, rels[i].target) is Some(bytes) else { return false }
  let text = @utf8.decode(@xml.strip_bom(bytes).1) catch { _ => return false }
  !(text.contains("twoCellAnchor") ||
  text.contains("oneCellAnchor") ||
  text.contains("absoluteAnchor"))
}

///|
/// XML の文字が、式の参照の形（`名前!` か `'名前'!`）でシートを指すか。大文字小文字を区別しない。
/// 実体参照（`&apos;` など）を戻してから照らす。`Sheet1!` は `Sheet10!` に当たらず、前が名前の続きの文字なら当てない。
fn mentions_sheet(xml : String, name : String) -> Bool {
  let text = @xml.unescape_text(xml).to_lower()
  let lower = name.to_lower()
  let quoted = @formula.quoted_sheet_name(lower) + "!"
  if text.contains(quoted) {
    return true
  }
  let bare = (lower + "!").to_array()
  let chars = text.to_array()
  let name_char = (c : Char) => {
    (c >= 'a' && c <= 'z') ||
    (c >= '0' && c <= '9') ||
    c == '_' ||
    c == '.' ||
    c.to_int() > 0x7f
  }
  for at in 0..<(chars.length() - bare.length() + 1) {
    if at > 0 && name_char(chars[at - 1]) {
      continue
    }
    if (0).until(bare.length()).all(k => chars[at + k] == bare[k]) {
      return true
    }
  }
  false
}

///|
/// 要素の文字を木にする。
fn element_of(part : String, text : String) -> @xml.Element raise XlsxError {
  (@xml.parse(text) catch { e => raise fail(part, "\{e}") }).root()
}

///|
/// 固定した行と列の数を書き直した sheetViews。固定した行か列が無くなる変更は、
/// 枠の種類（activePane、selection の pane）も変わるので断る。
fn freeze_views(
  part : String,
  text : String,
  before : @core.Freeze?,
  after : @core.Freeze?,
) -> String raise XlsxError {
  guard before is Some(b) &&
    after is Some(a) &&
    !(b.rows > 0 && a.rows == 0) &&
    !(b.cols > 0 && a.cols == 0) else {
    raise fail(
      part, "an edit that removes all frozen rows or columns is not supported",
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
  if a.rows != b.rows {
    set("ySplit", a.rows.to_string())
  }
  if a.cols != b.cols {
    set("xSplit", a.cols.to_string())
  }
  match pane.attr("topLeftCell").bind(t => @core.CellRef::parse(t)) {
    Some(tl) =>
      set(
        "topLeftCell",
        @core.CellRef::{
          row: tl.row + a.rows - b.rows,
          col: tl.col + a.cols - b.cols,
        }.to_a1(),
      )
    None => ()
  }
  e.to_string()
}

///|
/// 条件付き書式に行の編集を当て直した文字。変わらなければ None、規則の範囲が全部消えれば空の文字。
/// 要素を core のモデルとして読み（apply_subtree）、同じ編集を当て、範囲（sqref）と式（`<formula>`）を書き戻す。
fn conditional_edit(
  part : String,
  src : Src,
  span : Span,
  sheet_name : String,
  edits : Replay,
) -> String? raise XlsxError {
  let tmp = @core.Sheet::new(sheet_name)
  apply_subtree(part, tmp, src.bytes[span.start:span.end])
  let orig = tmp.conditional_formats()
  replay(part, tmp, edits)
  let now = tmp.conditional_formats()
  if now == orig {
    return None
  }
  guard now is [cf] else { return Some("") }
  let e = element_of(part, src.slice(span.start, span.end))
  set_attr(part, e, "sqref", sqref_text(cf.ranges))
  for i, r in children(e, "cfRule").to_array() {
    guard cf.rules.get(i) is Some(rule) else { break }
    set_formulas(part, r, "formula", rule.kind.formulas())
  }
  Some(e.to_string())
}

///|
/// 入力規則に行の編集を当て直した文字。変わらなければ None、規則が全部消えれば空の文字。
fn validations_edit(
  part : String,
  text : String,
  sheet_name : String,
  edits : Replay,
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
          let fs = v.kind.formulas()
          set_formulas(
            part,
            dv,
            "formula1",
            fs.get(0).map(f => [f]).unwrap_or([]),
          )
          set_formulas(
            part,
            dv,
            "formula2",
            fs.get(1).map(f => [f]).unwrap_or([]),
          )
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
/// ユーザー設定のビューの、オートフィルターの ref を動かした文字。変わらなければ None。
/// 範囲が全部消えたオートフィルターは除く。
fn custom_views_edit(
  part : String,
  text : String,
  moves : Array[@core.LineEdit],
) -> String? raise XlsxError {
  let e = element_of(part, text)
  let mut changed = false
  for view in e.elements() {
    let kept : Array[@xml.Node] = []
    for node in view.children {
      guard node is Element(af) &&
        local_name(af.name) == "autoFilter" &&
        af.attr("ref") is Some(text_ref) else {
        kept.push(node)
        continue
      }
      guard @core.Range::parse(text_ref) is Some(r) else {
        raise fail(part, "bad autoFilter ref \{text_ref}")
      }
      match map_range(moves, r) {
        Some(moved) => {
          if moved != r {
            changed = true
            set_attr(part, af, "ref", moved.to_a1())
          }
          kept.push(node)
        }
        None => changed = true
      }
    }
    view.children.clear()
    view.children.append(kept)
  }
  if changed {
    Some(e.to_string())
  } else {
    None
  }
}

///|
/// `<cols>` に列の編集を当てた文字。変わらなければ None、全部の列の情報が消えれば空の文字。
/// 範囲の動かし方と、挿入した列に写す情報は @core.column_spans が決める（モデルと同じ決まり）。
fn cols_edit(
  part : String,
  text : String,
  moves : Array[@core.LineEdit],
) -> String? raise XlsxError {
  let e = element_of(part, text)
  let mut changed = false
  for edit in moves {
    guard edit.axis() is Cols && edit.across() is Whole else { continue }
    let cols = e.elements().filter(c => local_name(c.name) == "col").collect()
    let spans = []
    for c in cols {
      guard attr_int(part, c, "min") is Some(min) &&
        attr_int(part, c, "max") is Some(max) else {
        raise fail(part, "col without min or max")
      }
      spans.push((min - 1, max - 1))
    }
    let after = @core.column_spans(spans, edit)
    let same = after.length() == spans.length() &&
      (0)
      .until(after.length())
      .all(i => {
        let s = after[i]
        s.source == i && !s.copied && (s.min, s.max) == spans[i]
      })
    if same {
      continue
    }
    changed = true
    let nodes : Array[@xml.Node] = []
    for s in after {
      let c = if s.copied {
        // 写した列の情報は、隠すとグループの畳みの印を外す（見出しの列の印で、入れた列には付かない）
        let c = element_of(part, cols[s.source].to_string())
        c.remove_attr("hidden") |> ignore
        c.remove_attr("collapsed") |> ignore
        c
      } else {
        cols[s.source]
      }
      set_attr(part, c, "min", (s.min + 1).to_string())
      set_attr(part, c, "max", (s.max + 1).to_string())
      nodes.push(@xml.Node::element(c))
    }
    e.children.clear()
    e.children.append(nodes)
  }
  if !changed {
    None
  } else if e.elements().any(c => local_name(c.name) == "col") {
    Some(e.to_string())
  } else {
    Some("")
  }
}

///|
/// オートフィルターの絞り込み（`<filterColumn colId>`）の列の番号を、列の編集に合わせて直した文字。
/// colId は範囲の左の列から数えるので、元の範囲で列に戻し、編集を当て、新しい範囲の左から数え直す。
/// 列が消えた絞り込みは除く。範囲も絞り込みの列も変わらなければ None（元の文字を保つ）。
fn filter_columns_edit(
  part : String,
  text : String,
  old : @core.Range,
  new : @core.Range,
  moves : Array[@core.LineEdit],
) -> String? raise XlsxError {
  let e = element_of(part, text)
  let mut changed = old != new
  set_attr(part, e, "ref", new.to_a1())
  let kept : Array[@xml.Node] = []
  for node in e.children {
    guard node is Element(fc) && local_name(fc.name) == "filterColumn" else {
      kept.push(node)
      continue
    }
    guard attr_int(part, fc, "colId") is Some(id) else {
      raise fail(part, "filterColumn without colId")
    }
    match @core.filter_col_after(old, new, moves[:], id) {
      Some(new_id) => {
        if new_id != id {
          changed = true
          set_attr(part, fc, "colId", new_id.to_string())
        }
        kept.push(node)
      }
      None => changed = true
    }
  }
  if !changed {
    return None
  }
  e.children.clear()
  e.children.append(kept)
  Some(e.to_string())
}

///|
/// ハイパーリンクの ref を動かした文字。変わらなければ None、全部消えれば空の文字。
/// 消えたリンクの関係（r:id の指す先）は、.rels に残しても開くのに差し支えないので残す。
fn hyperlinks_edit(
  part : String,
  text : String,
  moves : Array[@core.LineEdit],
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
/// 行の編集を当てた定義された名前を、workbook.xml に書く。変わった名前の式だけを書き換える。
/// 名前は definedName の要素の順に読んだので（Book::open）、同じ順で対応する。
fn save_defined_names(
  archive : Overlay,
  part : String,
  before : Array[@core.DefinedName],
  after : Array[(Int32, @core.DefinedName)],
) -> Unit raise XlsxError {
  let (bom, src) = part_text(archive, part)
  let top = top_level(part, src)
  guard top.children.search_by(c => c.name == "definedNames") is Some(i) else {
    raise fail(part, "no definedNames")
  }
  let span = top.children[i].span
  if after.is_empty() {
    put_text(archive, part, bom, apply_edits(src, [(span.start, span.end, "")]))
    return
  }
  let e = element_of(part, src.slice(span.start, span.end))
  let removed : Array[@xml.Element] = []
  for k, d in children(e, "definedName").to_array() {
    guard before.get(k) is Some(b) else { break }
    match after.search_by(p => p.0 == k) {
      Some(j) => {
        let a = after[j].1
        set_formulas_self(part, d, b.formula, a.formula)
        if a.local_sheet != b.local_sheet && a.local_sheet is Some(n) {
          set_attr(part, d, "localSheetId", n.to_string())
        }
      }
      // 消したシートだけの名前
      None => removed.push(d)
    }
  }
  e.children.retain(n => {
    !(n is Element(x) && removed.iter().any(r => physical_equal(r, x)))
  })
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
/// 行を動かすシートを指す、シートの外の部品（グラフ、ピボットのキャッシュ、表の計算列）を断る。
/// これらはシートの名前付きの参照を持つが、ずらさないので、書けば指す先が食い違う。
fn check_outside_refs(
  archive : Overlay,
  edits : Array[(String, @core.LineEdit)],
) -> Unit raise XlsxError {
  check_outside_names(archive, edits.map(e => e.0))
}

///|
/// シートの外の部品（グラフ、ピボットのキャッシュ、表の計算列）が、names のどれかのシートを指していれば断る。
fn check_outside_names(
  archive : Overlay,
  names : Array[String],
) -> Unit raise XlsxError {
  for name, _ in archive.base.index {
    guard name.has_prefix("xl/charts/") ||
      name.has_prefix("xl/pivotCache/") ||
      name.has_prefix("xl/tables/") else {
      continue
    }
    guard part_bytes(archive, name) is Some(bytes) else { continue }
    let text = @utf8.decode(@xml.strip_bom(bytes).1) catch { _ => continue }
    for n in names {
      if mentions_sheet(text, n) {
        raise fail(
          name, "a chart, pivot cache or table refers to a sheet whose rows were edited, or that was renamed or deleted",
        )
      }
    }
  }
}

///|
/// 行の編集を当てる前に、保存で断ることになる編集かを確かめる。断るなら XlsxError。
/// 編集はモデルに当てると元に戻せないので、編集を受ける口（サーバー）は、Calc::edit_lines の前にこれを呼ぶ。
/// 確かめるのは、編集するシートの部品（check_sheet_movable）、シートの外の部品（check_outside_refs）、
/// 固定した行を全部消す編集。ほかのシートの拡張が編集したシートを指すかは、保存のときに確かめる
/// （全部のシートの部品を読むことになるため）。
pub fn Book::check_line_edit(
  self : Book,
  sheet : String,
  edit : @core.LineEdit,
) -> Unit raise XlsxError {
  let wb = self.workbook
  guard wb.sheet_index(sheet) is Some(i) && wb.sheet_at(i) is Some(s) else {
    raise fail(self.parts.workbook, "no sheet \{sheet}")
  }
  // シートの編集の後は、今の位置と開いたときの部品の位置が違う。足したシートは部品が無く、保存で空の部品と比べるので
  // 部品の決まりを確かめない
  let history = sheet_history(self)
  guard history.origins[i] is Some(k) else {
    check_freeze(self.parts.workbook, s, edit)
    return
  }
  guard self.parts.sheets.get(k) is Some(Some(part)) else {
    raise fail(self.parts.workbook, "the sheet \{sheet} is a chart sheet")
  }
  // 部品と、部品の外の参照は、開いたときの名前で書かれている
  let name = self.parts.sheet_names[k].0
  let archive = Overlay::new(self.zip)
  let facts = self.part_facts(archive, part)
  let refused = match edit.axis() {
    Rows => facts.rows
    Cols => facts.cols
  }
  if refused is Some(e) {
    raise e
  }
  // 表、メモ、図は、開いたときからの編集を全部当てた位置で確かめる（見出しの行を消すかは、前の編集で動いた位置で決まる）
  if facts.placed is Ok(placed) {
    let lines = moves_of(history.lines, name)
    lines.push(edit)
    placed.check(part, name, lines[:])
  }
  self.check_outside(archive, [name])
  check_freeze(part, s, edit)
  // 範囲の移動は当て直さない（比べで書く）ので、移動の後の行の編集は、保存で移動の前の位置に当て直す。
  // 移動の前の位置で断る編集（配列数式を割る、値を端の外へ押し出す）は、保存で初めて断ることになるので、ここで試す
  if wb.range_moves() > 0 {
    self.check_replayed(archive, part, name, history.lines, edit)
  }
}

///|
/// 開いたときの部品に、記録した行と列の編集（lines）を当て直したシート。lines は当てた編集で、ブックの記録の頭と同じ。
/// 断る理由になるセル（値か式のあるセル）だけを持つ。
priv struct ReplayedSheet {
  sheet : @core.Sheet
  lines : Array[(String, @core.LineEdit)]
}

///|
/// 範囲の移動の後の行か列の編集 edit を、開いたときの部品に記録した編集 history を当て直したシートで試す。
/// 当て直したシートは部品ごとに覚え、次は覚えた後に記録した編集だけを当てる。断らなければ edit も当てて覚える
/// （サーバーはこの後に編集を当てて記録する。当てなかったら、次の確かめで記録の頭が合わず、作り直す）。
/// WHY 覚える: 毎回作り直すと、部品の読み直し（実際のブックで約 65ms）と、開いてからの編集の全部の当て直しが
/// 編集のたびに要り、移動の後の列の削除が 100 回目で 5 秒を超えた。
/// WHY 値か式のあるセルだけ: Sheet::plan_line_edit が断るのは、配列数式を割るか、値か式のあるセルを端の外へ出すか、
/// 読めない式のときだけで、値も式も無いセル（書式だけのセル。実際のブックで約 41 万）は断る理由にならない
fn Book::check_replayed(
  self : Book,
  archive : Overlay,
  part : String,
  name : String,
  history : Array[(String, @core.LineEdit)],
  edit : @core.LineEdit,
) -> Unit raise XlsxError {
  let kept = match self.facts.replayed.get(part) {
    Some(r) if r.lines.length() <= history.length() &&
      r.lines.iter().zip(history.iter()).all(p => p.0 == p.1) => r
    _ => {
      let orig = @core.Sheet::new(name)
      read_sheet(
        archive,
        part,
        orig,
        self.parts.strings,
        self.workbook.date_system(),
        self.parts.dynamic.cells,
        self.parts.value_errors,
        layout=SheetLayout::new(),
      )
      |> ignore
      // 消すより写す方が速い（セルを 1 つずつ消すと、実際のブックで約 0.8 秒かかった）
      let sheet = @core.Sheet::new(name)
      for p in orig.content_cells() {
        if p.1.formula is Some(_) || p.1.value != Empty {
          sheet.set(p.0, p.1) |> ignore
        }
      }
      drop_cell_formulas(sheet)
      { sheet, lines: [], }
    }
  }
  let rest = history[kept.lines.length():].to_owned()
  replay(part, kept.sheet, { lines: rest, renames: [], })
  kept.lines.append(rest)
  self.facts.replayed[part] = kept
  replay(part, kept.sheet, { lines: [(name, edit)], renames: [], })
  kept.lines.push((name, edit))
}

///|
/// 行か列の削除が、元に戻す（同じ位置に足し直す）で戻せない形で、表、メモ、図、ハイパーリンクを変えるなら、その理由。
/// これらは core のモデルに入れず、保存で開いたときの部品に記録した編集を当て直して書くので、消した行か列に
/// 掛かっていたもの（消えたメモとハイパーリンク、端に寄った図、縮んだ表）は、足し直しても元に戻らない。
/// 掛かるかで粗く決める（真ん中を消して足し直せば戻る図と表も、戻せないとする）。
/// 削除を受けるか（Book::check_line_edit）は別に確かめる。
pub fn Book::line_delete_loses(
  self : Book,
  sheet : String,
  edit : @core.LineEdit,
) -> String? {
  guard edit is Delete(axis~, at~, count~, ..) else { return None }
  let wb = self.workbook
  guard wb.sheet_index(sheet) is Some(i) else { return None }
  let history = sheet_history(self)
  // 足したシートは部品を持たない
  guard history.origins[i] is Some(k) &&
    self.parts.sheets.get(k) is Some(Some(part)) else {
    return None
  }
  let name = self.parts.sheet_names[k].0
  let lines_gone : @core.Range = match axis {
    Rows =>
      {
        start: { row: at, col: 0, },
        end: { row: at + count - 1, col: @core.MAX_COLS - 1, },
      }
    Cols =>
      {
        start: { row: 0, col: at, },
        end: { row: @core.MAX_ROWS - 1, col: at + count - 1, },
      }
  }
  // 帯の編集（セルの削除）は帯の中だけを消す
  let deleted = lines_gone.intersect(edit.below()).unwrap_or(lines_gone)
  // 画面の帯にそのまま出すので、日本語で書く
  let what = match axis {
    Rows => "消す行"
    Cols => "消す列"
  }
  let facts = self.part_facts(Overlay::new(self.zip), part) catch {
    e => return Some("シートの部品が読めない: \{e}")
  }
  let lines = moves_of(history.lines, name)
  if facts.placed is Ok(placed) &&
    placed.overlap(name, lines[:], deleted) is Some(m) {
    return Some(
      match m {
        Table(part~, ..) => "\{what}に表（\{part}）が掛かる"
        Note(at~, ..) => "\{what}に \{at.to_a1()} のメモがある"
        Drawing(at~, ..) => "\{what}に図（\{at.to_a1()}）が掛かる"
        StuckDrawing(..) =>
          "\{what}の近くに、位置を決められない図がある"
      },
    )
  }
  for r in facts.hyperlinks {
    // ハイパーリンクの ref は開いたときの番地。今の番地に動かしてから比べる
    let mut now : @core.Range? = Some(r)
    for e in lines {
      now = now.bind(x => e.range(x))
    }
    if now is Some(x) && x.overlaps(deleted) {
      return Some("\{what}に \{x.to_a1()} のハイパーリンクがある")
    }
  }
  None
}

///|
/// 固定した行か列を全部消す編集を断る。
fn check_freeze(
  part : String,
  s : @core.Sheet,
  edit : @core.LineEdit,
) -> Unit raise XlsxError {
  // 帯の編集は固定を変えない
  if edit.across() is Whole && s.freeze() is Some(fz) {
    let frozen = match edit.axis() {
      Rows => fz.rows
      Cols => fz.cols
    }
    if frozen > 0 && edit.span(0, frozen - 1) is None {
      raise fail(
        part, "an edit that removes all frozen rows or columns is not supported",
      )
    }
  }
}
