///|
/// xcel fix の段 C の規則の直し。当たる所は check と同じ関数（layout_check.mbt）で決め、列の幅、折り返し、縦の揃え、
/// 行の高さを 1 つの版で当てる並びにする。行の高さは、同じ直しで変える列の幅と折り返しを当てた後の描く行の数から出す
/// （サーバーは出した高さをそのまま書く。dry_run の返事にも当てた後の高さが出る）。

///|
/// 段 C の規則の直しの中身。sheet_fixes がセルの直しをほかの規則とまとめる。
priv struct LayoutFixes {
  /// セルの書式（折り返す、縦の揃え）
  cells : Array[(@core.CellRef, CheckRule, @core.FormatPatch)]
  /// (規則, 列, 今の幅, 直した幅)。列の順
  widths : Array[(CheckRule, Int32, Double?, Double)]
  /// (規則, 行, 今の高さ, 直した高さ)。行の順
  heights : Array[(Array[CheckRule], Int32, @core.RowHeight?, @core.RowHeight?)]
}

///|
/// シート sheet の段 C の規則の直し。range があれば、その中のセルと、range と交わる列と行だけを直す。
/// - column-too-wide: 幅を check と同じ上限（数の表示が収まる幅を下限にした max_col_width）にし、上限の幅に収まらなくなる
///   文字のセルだけ折り返す。range と交わる列は、列の全部のセルを直す（幅は列の全部に効くので、範囲の外のセルだけ切れたまま
///   残さない）。幅を変えた列の折り返すセルの行は、range の外でも高さを合わせる（行の数が変わるため）
/// - row-height-off: 行の高さを中身に合わせる（row-height … fit と同じ高さ）
/// - text-clipped: 先に、文字が収まる幅まで列を広げる（column-too-wide の上限の max_col_width まで。今より狭くはしない）。
///   広げても収まらないセルだけ折り返し、その行の高さを中身に合わせる（折り返しただけでは行の高さが足りず、縦に切れる）。
///   広げた列の折り返すセルの行も、column-too-wide と同じく range の外でも高さを合わせる。
///   WHY 先に広げる: 細い列で長い文を折り返すと行が増え、直した後に too-many-lines（直さない規則）が新しく当たる。広げれば
///   当たる数が減る。上限まで広げても収まらない文は折り返すので、too-many-lines が残ることはある
/// - wrap-bottom-aligned: 当たったセルを上揃えにする
/// WHY 折り返すのは収まらないセルだけ: 収まるセルに折り返しを当てても見た目は変わらず、書式の番号だけが増える。
fn layout_fixes(
  book : @core.Workbook,
  sheet : @core.Sheet,
  rules : Array[CheckRule],
  range : @core.Range?,
  limits : LayoutLimits,
  measure : (String, FontWeight) -> Double,
) -> LayoutFixes {
  let out : LayoutFixes = { cells: [], widths: [], heights: [], }
  let on = (r : CheckRule) => rules.contains(r)
  if !(on(ColumnTooWide) ||
    on(RowHeightOff) ||
    on(TextClipped) ||
    on(WrapBottomAligned)) {
    return out
  }
  let inside = (at : @core.CellRef) => {
    match range {
      Some(r) => r.contains(at)
      None => true
    }
  }
  let col_inside = (col : Int32) => {
    match range {
      Some(r) => r.start.col <= col && col <= r.end.col
      None => true
    }
  }
  let row_inside = (row : Int32) => {
    match range {
      Some(r) => r.start.row <= row && row <= r.end.row
      None => true
    }
  }
  let l = TextLayout::of(book, sheet)
  let wrap_patch = { ..@core.FormatPatch::none(), wrap: Some(true), }
  // 直した後の列の幅と、折り返すセル。行の高さはこれを当てた後で数える
  let new_widths : Map[Int32, Double] = Map([])
  let wrapped : @hashset.HashSet[@core.CellRef] = @hashset.HashSet([])
  // 高さを合わせる行と、そうさせた規則
  let fit_rows : Map[Int32, Array[CheckRule]] = Map([])
  let fit_row = (row : Int32, rule : CheckRule) => {
    let rs = fit_rows.get_or_init(row, () => [])
    if !rs.contains(rule) {
      rs.push(rule)
    }
  }
  // 列ごとの、結合でないセル（列の幅の直しで折り返し、広げる幅を決めるセル）と、その列にかかる全部のセル（結合なら
  // 結合した列の全部にかかる。幅を変えると行の数が変わる）
  let by_col : Map[Int32, Array[LaidCell]] = Map([])
  let over_col : Map[Int32, Array[LaidCell]] = Map([])
  for c in l.cells {
    if c.merge is None {
      by_col.get_or_init(c.at.col, () => []).push(c)
    }
    for col in c.at.col..<=c.last_col() {
      over_col.get_or_init(col, () => []).push(c)
    }
  }
  // 幅を変えた列にかかる、折り返すセルの行の高さを合わせる（幅が変わると行の数も変わる）
  let refit_col = (col : Int32, rule : CheckRule) => {
    for c in over_col.get(col).unwrap_or([]) {
      if (c.wrap || wrapped.contains(c.at)) && c.sets_row_height() {
        fit_row(c.at.row, rule)
      }
    }
  }
  if on(ColumnTooWide) {
    for w in too_wide_columns(sheet, l, limits, measure) {
      let col = w.col
      let target = w.limit
      guard col_inside(col) else { continue }
      new_widths[col] = target
      out.widths.push(
        (ColumnTooWide, col, sheet.custom_column_width(col), target),
      )
      let avail = col_px(target) - 2.0 * cell_pad
      for c in by_col.get(col).unwrap_or([]) {
        let number = sheet.get(c.at) is Some({ value: Number(_), .. })
        if !c.wrap && !number && c.px(measure) > avail {
          wrapped.insert(c.at)
          out.cells.push((c.at, ColumnTooWide, wrap_patch))
        }
      }
      refit_col(col, ColumnTooWide)
    }
  }
  // 直した後の幅と折り返しの並び
  let laid = () => {
    let cells = l.cells.map(c => {
      ..c,
      wrap: c.wrap || wrapped.contains(c.at),
      avail_px: span_avail_px(c.at.col, c.last_col(), col => {
        match new_widths.get(col) {
          Some(w) => col_px(w)
          None => visible_col_px(sheet, col)
        }
      }),
    })
    { ..l, cells, }
  }
  if on(TextClipped) {
    // 列を狭めると、その列の空のセルの上へはみ出していた左右の文字が、先の値に届いて切れることがある。直した後の幅で見る
    let width = (col : Int32) => {
      match new_widths.get(col) {
        Some(w) => w
        None => sheet.column_width(col).unwrap_or(default_col_width)
      }
    }
    // 切れるセルの列ごとに、一番広い文字が収まる幅
    let need : Map[Int32, Double] = Map([])
    for at in clipped_cells(book, sheet, laid(), measure, width).filter(inside) {
      guard by_col.get(at.col).unwrap_or([]).search_by(c => c.at == at)
        is Some(i) &&
        fit_col_width(by_col[at.col][i].px(measure)) is Some(w) else {
        continue
      }
      if w > need.get(at.col).unwrap_or(0.0) {
        need[at.col] = w
      }
    }
    let widened = need.keys().collect()
    widened.sort()
    for col in widened {
      // 広げるのは max_col_width まで。column-too-wide の上限（max_col_width か、それより広い数の幅）を超えないので、
      // column-too-wide が狭めた列は広げず、広げた列が直した後の column-too-wide に当たることも無い
      let target = @cmp.minimum(limits.max_col_width(), need[col])
      guard target > width(col) else { continue }
      new_widths[col] = target
      out.widths.push(
        (TextClipped, col, sheet.custom_column_width(col), target),
      )
      refit_col(col, TextClipped)
    }
    for at in clipped_cells(book, sheet, laid(), measure, width).filter(inside) {
      if !wrapped.contains(at) {
        wrapped.insert(at)
        out.cells.push((at, TextClipped, wrap_patch))
      }
      fit_row(at.row, TextClipped)
    }
  }
  // 行の高さと縦の揃えは、column-too-wide と text-clipped の直しを当てた後の幅と折り返しで決める（row-height … fit と
  // 同じ fit_row_span）。直す前の幅で決めると、直した後の check に残る
  let fixed_layout = laid()
  if on(RowHeightOff) {
    for r in off_rows(sheet, fixed_layout, limits, measure) {
      if row_inside(r.row) {
        fit_row(r.row, RowHeightOff)
      }
    }
  }
  if on(WrapBottomAligned) {
    let top = {
      ..@core.FormatPatch::none(),
      vertical: Some(@core.VAlign::Top),
    }
    for r in bottom_rows(book, sheet, fixed_layout, measure) {
      for at in r.1.filter(inside) {
        out.cells.push((at, WrapBottomAligned, top))
      }
    }
  }
  out.widths.sort_by_key(w => w.1)
  let lines = fixed_layout.row_lines(measure)
  let rows = fit_rows.keys().collect()
  rows.sort()
  for row in rows {
    let before = sheet.row_height_kind(row)
    let to = fit_row_span(row, lines.get(row).unwrap_or(0), None).to
    let after : @core.RowHeight? = to.size.map(h => Fitted(h))
    guard after != before else { continue }
    let rs = fit_rows[row]
    rs.sort_by_key(CheckRule::rank)
    out.heights.push((rs, row, before, after))
  }
  out
}
