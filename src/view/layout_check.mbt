///|
/// xcel check の段 C の規則（列の幅、行の高さ、折り返しで決まる 5 つ）。どれもシートの測るセル（TextLayout::of）を読み、
/// 描く行の数は fit.mbt の cell_lines と fit_row_lines で数える（規則の側で数え直さない）。xcel fix の直し（fix.mbt）も
/// 同じ関数で当たるセルを決める。文字の幅は measure で、本番は estimate_px（画面の canvas の測りより狭くならない見積もり）。

///|
/// 段 C の規則の閾値。CLI の `xcel check --max-col-chars N --max-lines N --height-slack N` と、POST /api/read の check と
/// POST /api/fix の本文の `max_col_chars`、`max_lines`、`height_slack` で変える。
/// WHY NOT 設定のファイル: xcel には設定のファイルが無く、1 つの閾値のために置き場とその読み方を増やさない。
#derive(Eq, Debug)
pub(all) struct LayoutLimits {
  /// 列の幅の上限を、全角の字の数で数えたもの（column-too-wide）
  max_col_chars : Int32
  /// 1 つのセルを折り返して描く行の数の上限（too-many-lines）
  max_lines : Int32
  /// 書かれた行の高さと中身の高さのずれを許す、描く行の数（row-height-off）。見積もり（estimate_px）は画面の測りより
  /// 広めで 1 行多く数えることがあるので、低すぎる側も高すぎる側もこの分だけ許す
  height_slack_lines : Int32
}

///|
/// 全角 30 字、2 行、1 行。dotclaude の skills/xcel/references/table-practices.md の「列の幅は全角 30 字ほどまで」
/// 「折り返して 2 行まで」から。
pub fn LayoutLimits::default() -> LayoutLimits {
  { max_col_chars: 30, max_lines: 2, height_slack_lines: 1, }
}

///|
/// 全角の字が max_col_chars 字収まる列の幅（文字の幅）。幅を中身に合わせるのと同じ fit_col_width で、左右の余白と書体の
/// 違いの余りを足す（上限まで広げた列にも余りが入り、全角 max_col_chars 字の列を fit しても上限を超えない）。
pub fn LayoutLimits::max_col_width(self : LayoutLimits) -> Double {
  fit_col_width(self.max_col_chars.to_double() * font_px).unwrap()
}

///|
/// 本文の欄。parse_layout_limits で読み戻すと同じ値になる。
fn LayoutLimits::put_json(self : LayoutLimits, o : Map[String, Json]) -> Unit {
  o["max_col_chars"] = Json::number(self.max_col_chars.to_double())
  o["max_lines"] = Json::number(self.max_lines.to_double())
  o["height_slack"] = Json::number(self.height_slack_lines.to_double())
}

///|
/// 本文の閾値の欄を読む。無い欄は LayoutLimits::default の値。max_col_chars と max_lines は 1 以上、height_slack は 0 以上の整数。
fn parse_layout_limits(o : Map[String, Json]) -> Result[LayoutLimits, String] {
  let d = LayoutLimits::default()
  let int = (key : String, least : Int32, dflt : Int32) => {
    match o.get(key) {
      None | Some(Null) => Ok(dflt)
      Some(Number(n, ..)) if n >= least.to_double() &&
        n == n.floor() &&
        n < 2147483648.0 => Ok(n.to_int())
      Some(_) => Err("\{key} は \{least} 以上の整数")
    }
  }
  let max_col_chars = match int("max_col_chars", 1, d.max_col_chars) {
    Ok(n) => n
    Err(e) => return Err(e)
  }
  let max_lines = match int("max_lines", 1, d.max_lines) {
    Ok(n) => n
    Err(e) => return Err(e)
  }
  let height_slack_lines = match int("height_slack", 0, d.height_slack_lines) {
    Ok(n) => n
    Err(e) => return Err(e)
  }
  Ok({ max_col_chars, max_lines, height_slack_lines, })
}

///|
/// シート sheet の、段 C の規則の提案。rules に無い規則は探さない。並べ替えは呼ぶ側（suggestions）がする。
fn layout_suggestions(
  book : @core.Workbook,
  sheet : @core.Sheet,
  rules : Array[CheckRule],
  limits : LayoutLimits,
  measure : (String, FontWeight) -> Double,
) -> Array[Suggestion] {
  let on = (r : CheckRule) => rules.contains(r)
  if !(on(ColumnTooWide) ||
    on(TooManyLines) ||
    on(RowHeightOff) ||
    on(TextClipped) ||
    on(WrapBottomAligned)) {
    return []
  }
  let name = sheet.name()
  let l = TextLayout::of(book, sheet)
  let out : Array[Suggestion] = []
  if on(ColumnTooWide) {
    for w in too_wide_columns(sheet, l, limits, measure) {
      out.push(
        ColumnTooWide(sheet=name, col=w.col, width=w.width, limit=w.limit),
      )
    }
  }
  if on(TooManyLines) {
    for c in crowded_cells(l, limits, measure) {
      out.push(TooManyLines(sheet=name, at=c.0, lines=c.1))
    }
  }
  if on(RowHeightOff) {
    for r in off_rows(sheet, l, limits, measure) {
      out.push(RowHeightOff(sheet=name, row=r.row, height=r.height, fit=r.fit))
    }
  }
  if on(TextClipped) {
    let width = (col : Int32) => {
      sheet.column_width(col).unwrap_or(default_col_width)
    }
    for at in clipped_cells(book, sheet, l, measure, width) {
      out.push(TextClipped(sheet=name, at~))
    }
  }
  if on(WrapBottomAligned) {
    for r in bottom_rows(book, sheet, l, measure) {
      let ranges = runs(r.1)
      out.push(
        WrapBottomAligned(
          sheet=name,
          row=r.0,
          count=r.1.length(),
          samples=ranges.iter().take(5).collect(),
        ),
      )
    }
  }
  out
}

///|
/// column-too-wide の 1 列。limit はその列の上限の幅（文字の幅）で、直しはこの幅にする。
priv struct WideColumn {
  col : Int32
  width : Double
  limit : Double
}

///|
/// column-too-wide。測る文字のある列で、幅が上限を超えるもの。列の順。上限は max_col_width と、列の一番広い数の表示が
/// 収まる幅（fit_col_width）の大きい方。
/// WHY 数の幅で上限を上げる: 数は折り返さず ### で見せるので、数より狭くは直せない。max_col_width のままだと、直した後の
/// check に同じ列が残る。
/// 文字の無い列（空けておく列）は、幅が広くても読みにくくならないので出さない。
fn too_wide_columns(
  sheet : @core.Sheet,
  l : TextLayout,
  limits : LayoutLimits,
  measure : (String, FontWeight) -> Double,
) -> Array[WideColumn] {
  let base = limits.max_col_width()
  let widest_number : Map[Int32, Double] = Map([])
  let cols : Array[Int32] = []
  for c in l.cells {
    // 結合したセルの幅は 1 つの列のものでない
    guard c.merge is None else { continue }
    if !cols.contains(c.at.col) {
      cols.push(c.at.col)
    }
    if sheet.get(c.at) is Some({ value: Number(_), .. }) {
      let px = c.px(measure)
      if px > widest_number.get(c.at.col).unwrap_or(0.0) {
        widest_number[c.at.col] = px
      }
    }
  }
  cols.sort()
  cols.filter_map(col => {
    let width = sheet.column_width(col).unwrap_or(default_col_width)
    let limit = match widest_number.get(col).bind(fit_col_width) {
      Some(need) => @cmp.maximum(base, need)
      None => base
    }
    if width > limit {
      Some({ col, width, limit, })
    } else {
      None
    }
  })
}

///|
/// too-many-lines。折り返すセルで、改行で分けた段落のどれかが、折り返して max_lines より多い行になるもの
/// （番地, 一番多い段落の行の数）。
/// WHY NOT セル全部の行の数: 改行は書き手が決めた区切り（結論の 1 文と箇条書きに分けるなど）で、崩れではない。セル全部で
/// 見ると、改行で分けただけのセルが当たる。
fn crowded_cells(
  l : TextLayout,
  limits : LayoutLimits,
  measure : (String, FontWeight) -> Double,
) -> Array[(@core.CellRef, Int32)] {
  l.cells.filter_map(c => {
    guard c.wrap else { return None }
    let n = c.paragraph_lines(measure)
    if n > limits.max_lines {
      Some((c.at, n))
    } else {
      None
    }
  })
}

///|
/// row-height-off の 1 行。height は書かれた高さ、fit は中身の高さ（ポイント。どちらも None は既定の高さ）。
priv struct OffRow {
  row : Int32
  height : Double?
  fit : Double?
}

///|
/// row-height-off。測る文字のある行で、書かれた高さ（既定ならシートの既定の高さ）と中身の高さ（row-height … fit が書く高さ。
/// 1 行までならシートの既定の高さ）のずれが、height_slack_lines 行（wrap_line_h）を超えるもの。行の順。
/// 手で決めた高さか中身に合わせた高さかは問わない（推して打った手で決めた高さを見つけるのが目的）。
fn off_rows(
  sheet : @core.Sheet,
  l : TextLayout,
  limits : LayoutLimits,
  measure : (String, FontWeight) -> Double,
) -> Array[OffRow] {
  let lines = l.row_lines(measure)
  let rows = lines.keys().collect()
  rows.sort()
  let px = (pt : Double) => pt / 0.75
  let slack = limits.height_slack_lines.to_double() * wrap_line_h
  rows.filter_map(row => {
    let fit = fit_row_span(row, lines[row], None).to.size
    let written = sheet.custom_row_height(row)
    let have = px(written.unwrap_or(sheet.default_row_height()))
    let want = px(fit.unwrap_or(sheet.default_row_height()))
    if (have - want).abs() > slack {
      Some({ row, height: written, fit, })
    } else {
      None
    }
  })
}

///|
/// text-clipped。折り返さない文字の値のセルで、一番広い段（text_px）が置ける幅を超え、はみ出した文字が届く前に値のある
/// セルがあるもの。文字は空のセルの上へはみ出して描くので、はみ出す側の空の列の幅を足していき、文字が届き切る前に値の
/// あるセルに当たれば切れて見える。はみ出す側は横の揃えで決める（左と標準は右、右は左、中央は両側に半分ずつ）。
/// 隠した列は幅 0 として飛ばす。width は列の幅（文字の幅）で、fix は同じ直しで変える列の幅を渡す。
/// 出さない: 届く先が全部空（表の題を右へはみ出させるのはよくある書き方）、数（Excel は途中で切らず ### で見せる）、
/// 両端揃えと均等割り付け（Excel は折り返して描く）、繰り返し（幅いっぱいまで繰り返すのが目的）。
fn clipped_cells(
  book : @core.Workbook,
  sheet : @core.Sheet,
  l : TextLayout,
  measure : (String, FontWeight) -> Double,
  width : (Int32) -> Double,
) -> Array[@core.CellRef] {
  let filled = (row : Int32, col : Int32) => {
    match sheet.get({ row, col, }) {
      Some({ formula: Some(_), .. }) => true
      Some({ value: Empty, .. }) | None => false
      Some(_) => true
    }
  }
  // col から step の向きへ、空の列の上に over ピクセルはみ出す文字が、届き切る前に値のあるセルに当たるか
  let blocked = (row : Int32, col : Int32, step : Int32, over : Double) => {
    let mut left = over
    let mut c = col + step
    while left > 0.0 && c >= 0 && c < @core.MAX_COLS {
      if !sheet.column_hidden(c) {
        if filled(row, c) {
          return true
        }
        left = left - col_px(width(c))
      }
      c = c + step
    }
    false
  }
  l.cells.filter_map(c => {
    // 結合したセルは隣へはみ出さず、結合の幅で切れる。text-clipped は、はみ出す先の値で切れるセルの規則なので見ない
    guard c.merge is None &&
      !c.wrap &&
      sheet.get(c.at) is Some({ value: Text(_), style, .. }) else {
      return None
    }
    let over = c.px(measure) - c.avail_px
    guard over > 0.0 else { return None }
    let (row, col) = (c.at.row, c.at.col)
    let hit = match look_of(book.styles, style).horizontal {
      General | Left => blocked(row, col, 1, over)
      Right => blocked(row, col, -1, over)
      Center | CenterContinuous =>
        blocked(row, col, -1, over / 2.0) || blocked(row, col, 1, over / 2.0)
      Fill | Justify | Distributed => false
    }
    if hit {
      Some(c.at)
    } else {
      None
    }
  })
}

///|
/// wrap-bottom-aligned。2 行以上に描くセルのある行で、その行の一番多い行の数より少なく描く、縦の揃えが下のセル（行, 番地）。
/// 下に揃うと、隣の長い文の 1 行目と並ばず、行の下に寄って見える。行の順。
fn bottom_rows(
  book : @core.Workbook,
  sheet : @core.Sheet,
  l : TextLayout,
  measure : (String, FontWeight) -> Double,
) -> Array[(Int32, Array[@core.CellRef])] {
  let lines = l.row_lines(measure)
  let by_row : Map[Int32, Array[@core.CellRef]] = Map([])
  for c in l.cells {
    let most = lines.get(c.at.row).unwrap_or(1)
    guard most >= 2 && c.sets_row_height() else { continue }
    guard c.lines(measure) < most else { continue }
    let style = match sheet.get(c.at) {
      Some(cell) => cell.style
      None => 0
    }
    if look_of(book.styles, style).vertical is Bottom {
      by_row.get_or_init(c.at.row, () => []).push(c.at)
    }
  }
  let rows = by_row.keys().collect()
  rows.sort()
  rows.map(r => (r, by_row[r]))
}
