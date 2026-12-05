///|
/// 人の見方で読むときに、指定が合わないエラー。
#derive(Eq, Debug)
pub(all) enum ViewError {
  SheetNotFound(String)
  /// 見出しの行に、キーに指定した見出しが無い。(見出し, どちらのブックか "a" か "b")
  KeyNotFound(String, String)
  /// 見出しの行を決められない（範囲にセルが無い）。
  NoHeaderRow
  /// 見出しの段の指定が逆か、負の行。
  BadHeaderRows(HeaderRows)
}

///|
/// 見出しの段。0 から数えた行の番号で、first から last まで（両端を含む）。
#derive(Eq, Debug)
pub(all) struct HeaderRows {
  first : Int32
  last : Int32
}

///|
/// 表の欄。ふつうは 1 列で、見出しの最下段のセルが横に結合されていれば、結合の幅の列を 1 つの欄にする。
/// 実物の WBS では、階層を表す 4 列に 1 つの見出しが結合され、どの列に名前があるかが階層を表す。
#derive(Eq, Debug)
pub(all) struct Column {
  /// 0 から数えた列の番号。1 列の欄は from_col == to_col。
  from_col : Int32
  to_col : Int32
  /// キーにする見出しの文字。段が 2 つ以上なら、上の段から "/" でつないだ文字。
  header : String
}

///|
pub fn Column::spans(self : Column) -> Bool {
  self.to_col > self.from_col
}

///|
/// 欄の中の 1 つのセル。level は値を取った列の、欄の中での位置（0 から）。1 列の欄では 0。
#derive(Eq, Debug)
pub(all) struct FieldCell {
  view : CellView
  level : Int32
}

///|
/// 見出しを除いた表の 1 行。cells は欄の順で、空のセルは入れない。
#derive(Eq, Debug)
pub(all) struct TableRow {
  /// 0 から数えた行の番号。CLI は 1 を足して Excel の行の番号にする。
  row_index : Int32
  cells : Array[(String, FlatValue)]
  /// 複数の列にまたがる欄の、値を取った列の位置。
  levels : Array[(String, Int32)]
}

///|
#derive(Eq, Debug)
pub(all) struct Table {
  header : HeaderRows
  columns : Array[Column]
  rows : Array[TableRow]
}

///|
/// 見出しと、見出しより下の行のセル。table と diff_keyed が共有する。
priv struct Grid {
  header : HeaderRows
  columns : Array[Column]
  /// (行の番号, 欄ごとのセル（columns と同じ位置。空のセルは None）)。すべて空の行は入れない。
  rows : Array[(Int32, Array[FieldCell?])]
}

///|
/// 表で値の無いものとして扱うセル。式の結果が空の文字列のセルは、画面では空に見え、
/// 補助の列の式が並ぶと中身が埋もれるので、表とキーの差分では空のセルと同じにする。
fn table_cell(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  at : @core.CellRef,
) -> CellView? {
  match cell_view(wb, sheet, at) {
    Some({ value: Text(""), .. }) => None
    other => other
  }
}

///|
/// 見出しの 1 つの段の文字。結合の中のセルは結合の左上のセルの文字、日付は `yyyy-mm-dd`。
fn header_text(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  src : @core.CellRef,
) -> String {
  match cell_view(wb, sheet, src) {
    Some(v) =>
      match v.flat() {
        Some(FlatDate(d)) => d
        _ => v.text
      }
    None => ""
  }
}

///|
/// 範囲の中で、最初に値のあるセル（空の文字列は数えない）を持つ行。見出しの行を省いたときに使う。
pub fn first_row_with_value(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  area : @core.Range,
) -> Int32? {
  for row in area.start.row..<=area.end.row {
    for col in area.start.col..<=area.end.col {
      if table_cell(wb, sheet, { row, col, }) is Some(_) {
        return Some(row)
      }
    }
  }
  None
}

///|
/// 見出しのセルの文字。結合の中のセルは結合の左上の文字、日付は `yyyy-mm-dd`。空なら None。
/// 表の見出しと、cf の from_header と to_header が使う。
pub fn header_value(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  at : @core.CellRef,
) -> String? {
  let src = match sheet.merge_at(at) {
    Some(m) => m.start
    None => at
  }
  match header_text(wb, sheet, src) {
    "" => None
    t => Some(t)
  }
}

///|
/// 欄と見出しの文字を決める。
/// - 見出しの最下段のセルを含む結合が横に 2 列以上あれば、その列を 1 つの欄にする。欄は limit_col の列で切る
/// - 見出しの文字は、上の段から順に各段の文字を "/" でつなぐ。縦に結合して同じ結合が続く段は 1 回だけ数え、空の段は飛ばす
/// - 見出しが空の欄は、最初の列の綴りを括弧に入れたもの（`(F)`）
/// - 同じ見出しが 2 回目以降に出たら、最初の列の綴りを足す（`開始 (G)`）。1 つめはそのまま
fn header_columns(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  header : HeaderRows,
  from_col : Int32,
  to_col : Int32,
  limit_col : Int32,
) -> Array[Column] {
  let seen : Map[String, Bool] = Map([])
  let out = []
  let mut col = from_col
  while col <= to_col {
    let last_cell : @core.CellRef = { row: header.last, col, }
    let end = match sheet.merge_at(last_cell) {
      Some(m) if m.end.col > col =>
        if m.end.col < limit_col {
          m.end.col
        } else {
          limit_col
        }
      _ => col
    }
    let parts = []
    let mut prev : @core.CellRef? = None
    for row in header.first..<=header.last {
      let at : @core.CellRef = { row, col, }
      let src = match sheet.merge_at(at) {
        Some(m) => m.start
        None => at
      }
      if prev == Some(src) {
        continue
      }
      prev = Some(src)
      let t = header_text(wb, sheet, src)
      if t != "" {
        parts.push(t)
      }
    }
    let base = parts.join("/")
    let letters = @core.col_to_letters(col)
    let text = if base == "" {
      "(" + letters + ")"
    } else if seen.contains(base) {
      base + " (" + letters + ")"
    } else {
      base
    }
    seen.set(base, true)
    out.push({ from_col: col, to_col: end, header: text, })
    col = end + 1
  }
  out
}

///|
/// 欄の値。欄の列を左から見て、最初に値のある列から取る。
fn field_cell(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  row : Int32,
  c : Column,
) -> FieldCell? {
  for col in c.from_col..<=c.to_col {
    if table_cell(wb, sheet, { row, col, }) is Some(view) {
      return Some({ view, level: col - c.from_col, })
    }
  }
  None
}

///|
fn grid(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  header : HeaderRows?,
  range : @core.Range?,
) -> Result[Grid, ViewError] {
  let area = match range {
    Some(r) => r
    None =>
      match sheet.used_range() {
        Some(r) => r
        None => return Err(NoHeaderRow)
      }
  }
  let header = match header {
    Some(h) => {
      guard h.first >= 0 && h.first <= h.last else {
        return Err(BadHeaderRows(h))
      }
      h
    }
    None =>
      match first_row_with_value(wb, sheet, area) {
        Some(r) => { first: r, last: r, }
        None => return Err(NoHeaderRow)
      }
  }
  // 範囲を省いたときは、見出しの結合が値のある列より右へ伸びても欄を切らない
  // （値の無い右の列を持つ版と持たない版で、欄の幅が変わらないように）。
  let limit_col = if range is Some(_) {
    area.end.col
  } else {
    @core.MAX_COLS - 1
  }
  let columns = header_columns(
    wb,
    sheet,
    header,
    area.start.col,
    area.end.col,
    limit_col,
  )
  let rows = []
  for row in (header.last + 1)..<=area.end.row {
    let cells = columns.map(c => field_cell(wb, sheet, row, c))
    if cells.iter().any(c => c is Some(_)) {
      rows.push((row, cells))
    }
  }
  Ok({ header, columns, rows, })
}

///|
/// シートを見出し付きの表として読む。header（0 から数える）を省くと、範囲の中で最初に
/// 空でないセルがある行を 1 段の見出しにする。range を省くと、シートのセルを含む最小の範囲。
/// すべて空の行は返さない。縦に結合したセルは、左上のセルだけが値を持つ。
/// 空のセルと、式の結果が空の文字列のセルは入れない。
pub fn table(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  header? : HeaderRows,
  range? : @core.Range,
) -> Result[Table, ViewError] {
  let g = match grid(wb, sheet, header, range) {
    Ok(g) => g
    Err(e) => return Err(e)
  }
  let rows = g.rows.map(r => {
    let (row_index, cells) = r
    let flat = []
    let levels = []
    for i, c in cells {
      guard c is Some(fc) && fc.view.flat() is Some(f) else { continue }
      let col = g.columns[i]
      flat.push((col.header, f))
      if col.spans() {
        levels.push((col.header, fc.level))
      }
    }
    { row_index, cells: flat, levels, }
  })
  Ok({ header: g.header, columns: g.columns, rows, })
}
