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
    model(part, replay_line(sheet, e))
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
/// 開いたときのシート orig に、記録した編集を当て直す。結合とオートフィルターは、セルと分けて扱う。
/// - 結合は当て直さず、開いたときのまま残す。書くのはいつも今のモデルの結合で（merges_rewrite）、開いたときと同じなら
///   元の文字を残す。比べに要るのは開いたときの結合だけ
/// - オートフィルターは、編集が範囲を動かさないか、動いた先が今のモデル（cur_filter）の範囲と同じときだけ残す（kept_filter）。part_edits が
///   絞り込みの列の番号をずらして元の文字を残す。ほかは外したシートにし、part_edits が元の要素を消し、
///   auto_filter_rewrite が今のモデルから新しく書く。範囲を割って外したフィルターを同じ範囲で付け直した場合も、元の
///   filterColumn の属性と sortState は残らない（前は保存ごと断っていた）
/// FIXME: フィルターを外したことを編集の記録から導き、外した後に付け直したものを、残ったものと見分ける。今は、編集が
/// 範囲を動かさないか、当て直した位置と同じ範囲で付け直すと、残ったものとして元の filterColumn の属性と sortState を
/// 持ち越す（sortState は、新しい範囲の外を指せば auto_filter_text が除く）
/// WHY 開いたときの位置で断らない: 人が解くか範囲の移動で動かした結合と、外すか変えたオートフィルターは、今のモデルに
/// 無いので編集の確かめを通る。開いたときの位置で断ると（範囲を割る、動かせない sortState を持つ）、画面に無いものを
/// 理由に保存が断る
fn replay_outside(
  part : String,
  orig : @core.Sheet,
  edits : Replay,
  cur_filter : @core.AutoFilter?,
) -> Unit raise XlsxError {
  let merges = orig.merges()
  let filter = kept_filter(part, orig, edits, cur_filter)
  for m in merges {
    orig.remove_merge(m)
  }
  model(part, orig.set_auto_filter(None))
  replay(part, orig, edits)
  for m in merges {
    model(part, orig.add_merge(m))
  }
  model(part, orig.set_auto_filter(filter))
}

///|
/// 開いたときのフィルターに記録した行の編集を当てた位置。今のモデルにフィルターがあり、編集が範囲を割らず、
/// 範囲を動かさないか、動いた先が今のモデルの範囲と同じときだけ返す。ほかは None。
/// 動かさないなら、範囲を変えたフィルターでも元の文字を残す（auto_filter_rewrite が ref と条件を直し、範囲の外を指す sortState を除く）。行の編集の無い
/// 保存と同じ扱いにするため
fn kept_filter(
  part : String,
  orig : @core.Sheet,
  edits : Replay,
  cur_filter : @core.AutoFilter?,
) -> @core.AutoFilter? raise XlsxError {
  guard orig.auto_filter() is Some(opened) && cur_filter is Some(now) else {
    return None
  }
  // 名前は当て直すシートと同じにする（違うと、ほかのシートの編集として扱い、何も動かさない）。
  // セルも式も無いので、シートの名前の変更（edits.renames）で変わるものは無い
  let s = @core.Sheet::new(orig.name())
  model(part, s.set_auto_filter(Some(opened)))
  for e in edits.lines {
    match replay_line(s, e) {
      Ok(_) => ()
      Err(SplitsFilter(_, _)) => return None
      Err(err) => model(part, Err(err))
    }
  }
  s
  .auto_filter()
  .filter(af => af.range == opened.range || af.range == now.range)
}

///|
/// 記録した行の編集 1 つ（シートの名前, 編集）を sheet に当て直す。
fn replay_line(
  sheet : @core.Sheet,
  e : (String, @core.LineEdit),
) -> Result[Unit, @core.ModelError] {
  sheet.apply_line_edit(
    e.0,
    e.1,
    @formula.line_edit_rewrite(e.0, e.1),
    shift=@formula.formula_shift(),
  )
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
fn move_rows(
  layout : SheetSource,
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
/// 共有の式の組の、1 つのセルの書き方。
priv enum SharedCell {
  /// 組を展開して、セルの式を書く
  Expand
  /// この `<f>` の文字をセルに写す
  Fixed(String)
}

///|
/// 共有の式の組の書き方。書き戻す位置で引く。載っていないセルは、組に触れずにふだんどおり書く。
priv struct SharedPlan {
  cells : Map[@core.CellRef, SharedCell]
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
  layout : SheetSource,
  shared : SharedFormulas,
  base : @core.Sheet,
  cur : @core.Sheet,
  moves : Array[@core.LineEdit],
) -> SharedPlan raise XlsxError {
  let plan : SharedPlan = { cells: Map([]), }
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
        plan.cells[m.1] = Expand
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
    plan.cells[anchor] = Fixed(f)
    if before != after {
      for m in list {
        if m.1 != anchor && span_of(m.1) is Some({ formula: Some(ms), .. }) {
          plan.cells[m.1] = Fixed(layout.slice(ms.start, ms.end))
        }
      }
    }
  }
  plan
}

///|
/// `<dimension>` を、今のシートの使っている範囲に書き直す編集。行を動かしたシートで使う
/// （消すと範囲が縮むので、広げるだけの dimension_edit では足りない）。
fn dimension_reset(
  part : String,
  layout : SheetSource,
  cur : @core.Sheet,
) -> TextEdit? raise XlsxError {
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
    Some({ start: d.start, end: d.tag_end, text: edited, })
  }
}

///|
/// 編集の前に取っておく、シートのセルの外のモデル。当て直した後と比べ、変わった要素だけを書き直す。
priv struct SheetBefore {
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
  layout : SheetSource,
  sheet : @core.Sheet,
  before : SheetBefore,
  edits : Replay,
  moves : Array[@core.LineEdit],
) -> Array[TextEdit] raise XlsxError {
  let src = layout.src
  let top = layout.top(part)
  let out : Array[TextEdit] = []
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
    match c.worksheet() {
      Some(AutoFilter) => {
        let text = slice(c.span)
        // 絞り込みの列の番号と並べ替えの状態の ref は、範囲が変わらなくても行か列が動けばずれる（足して消す、範囲が端で止まる）
        let refilter = (
            moves.iter().any(e => e.axis() is Cols) &&
            text.contains("filterColumn")
          ) ||
          (!moves.is_empty() && text.contains("sortState"))
        if sheet.auto_filter() != before.auto_filter || refilter {
          match (sheet.auto_filter(), before.auto_filter) {
            (None, _) =>
              out.push({ start: c.span.start, end: c.span.end, text: "", })
            (Some(af), old) =>
              match old {
                Some(o) if refilter =>
                  if auto_filter_edit(part, text, o.range, af.range, moves, r => {
                      filter_inner_after(o.range, af.range, r, moves)
                    })
                    is Some(edited) {
                    out.push({
                      start: c.span.start,
                      end: c.span.end,
                      text: edited,
                    })
                  }
                _ => {
                  let tag = start_tag(
                    part,
                    src.slice(c.span.start, c.span.tag_end),
                    [("ref", Some(af.range.to_a1()))],
                  )
                  // 要素の全体を書く。auto_filter_rewrite は要素の全体の編集だけを拾い（take_child_text）、
                  // 開始タグだけの編集だと、重ねて要素を書いて壊す
                  out.push({
                    start: c.span.start,
                    end: c.span.end,
                    text: tag + src.slice(c.span.tag_end, c.span.end),
                  })
                }
              }
          }
        }
      }
      Some(SheetViews) =>
        if sheet.freeze() != before.freeze {
          out.push({
            start: c.span.start,
            end: c.span.end,
            text: freeze_views(
              part,
              slice(c.span),
              before.freeze,
              sheet.freeze(),
            ),
          })
        }
      Some(ConditionalFormatting) =>
        match conditional_edit(part, src, c.span, sheet.name(), edits) {
          Some(t) =>
            out.push({ start: c.span.start, end: c.span.end, text: t, })
          None => ()
        }
      Some(DataValidations) =>
        match validations_edit(part, slice(c.span), sheet.name(), edits) {
          Some(t) =>
            out.push({ start: c.span.start, end: c.span.end, text: t, })
          None => ()
        }
      Some(CustomSheetViews) =>
        if !moves.is_empty() {
          match custom_views_edit(part, slice(c.span), moves) {
            Some(t) =>
              out.push({ start: c.span.start, end: c.span.end, text: t, })
            None => ()
          }
        }
      Some(Cols) =>
        if cols_move {
          match cols_edit(part, slice(c.span), moves) {
            Some(t) =>
              out.push({ start: c.span.start, end: c.span.end, text: t, })
            None => ()
          }
        }
      Some(Hyperlinks) => {
        let moved = if moves.is_empty() {
          None
        } else {
          hyperlinks_edit(part, slice(c.span), moves)
        }
        let text = moved.unwrap_or(slice(c.span))
        match hyperlink_renames(part, text, edits.renames) {
          Some(t) =>
            out.push({ start: c.span.start, end: c.span.end, text: t, })
          None =>
            if moved is Some(t) {
              out.push({ start: c.span.start, end: c.span.end, text: t, })
            }
        }
      }
      _ => ()
    }
  }
  out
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
/// シートのオートフィルターの中の範囲（sortState と sortCondition の ref）が移る先。old と new は編集の前と後のフィルターの範囲。
/// 行の端がフィルターの境（見出しの行、最初のデータの行、最後の行）にあれば、新しい境に合わせる。ほかは range_after。
/// WHY: 最初のデータの行への挿入で、range_after は範囲を伸ばさずに下へずらすので、足した行が並べ替えの外に出る。
/// 決まりは @core.Table::inner_after（見出し 1 行、集計の行なし）と同じ
/// FIXME: @core のオートフィルターの決まり（filter_col_after の隣）に寄せ、Table::inner_after と 1 つにする
fn filter_inner_after(
  old : @core.Range,
  new : @core.Range,
  inner : @core.Range,
  moves : Array[@core.LineEdit],
) -> @core.Range? {
  guard map_range(moves, inner) is Some(base) else { return None }
  let first = if inner.start.row == old.start.row {
    new.start.row
  } else if inner.start.row == old.start.row + 1 {
    new.start.row + 1
  } else {
    base.start.row
  }
  let last = if inner.end.row == old.end.row {
    new.end.row
  } else {
    base.end.row
  }
  Some({
    start: { ..base.start, row: first, },
    end: { ..base.end, row: last, },
  })
}

///|
/// オートフィルターの要素に行と列の編集を当てた文字。範囲（ref）を new にし、絞り込み（`<filterColumn colId>`）の列の番号と、
/// 並べ替えの状態（`<sortState>`）の ref をずらす。変わらなければ None（元の文字を保つ）。
/// colId は範囲の左の列から数えるので、元の範囲で列に戻し、編集を当て、新しい範囲の左から数え直す。列が消えた絞り込みは除く。
/// 並べ替えの状態は shift_sort_state で sort_shift に従ってずらし、残らなければ除く。
fn auto_filter_edit(
  part : String,
  text : String,
  old : @core.Range,
  new : @core.Range,
  moves : Array[@core.LineEdit],
  sort_shift : (@core.Range) -> @core.Range?,
) -> String? raise XlsxError {
  let e = element_of(part, text)
  let mut changed = old != new
  set_attr(part, e, "ref", new.to_a1())
  let kept : Array[@xml.Node] = []
  for node in e.children {
    match node {
      Element(fc) if local_name(fc.name) == "filterColumn" => {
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
      Element(ss) if local_name(ss.name) == "sortState" =>
        match shift_sort_state(part, ss, sort_shift) {
          Kept(changed=c) => {
            if c {
              changed = true
            }
            kept.push(node)
          }
          Gone => changed = true
        }
      _ => kept.push(node)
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
