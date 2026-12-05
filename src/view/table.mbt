///|
/// 人の見方で読むときに、指定が合わないエラー。
#derive(Eq, Debug)
pub(all) enum ViewError {
  SheetNotFound(String)
  /// 見出しの行に、キーに指定した見出しが無い。(見出し, どちらのブックか "a" か "b")
  KeyNotFound(String, String)
  /// 見出しの行を決められない（範囲にセルが無い）。
  NoHeaderRow
}

///|
/// 表の列。col は 0 から数えた列の番号、header はキーにする見出しの文字。
#derive(Eq, Debug)
pub(all) struct Column {
  col : Int32
  header : String
}

///|
/// 見出しを除いた表の 1 行。cells は列の順で、空のセルは入れない。
#derive(Eq, Debug)
pub(all) struct TableRow {
  /// 0 から数えた行の番号。CLI は 1 を足して Excel の行の番号にする。
  row_index : Int32
  cells : Array[(String, FlatValue)]
  /// 先頭の空白（半角と全角の両方を 1 つと数える）が 1 つ以上ある文字のセルの、見出しと空白の数。
  /// 実物の WBS では、タスク名の先頭の全角空白が階層を表す。
  indent : Array[(String, Int32)]
}

///|
#derive(Eq, Debug)
pub(all) struct Table {
  /// 0 から数えた見出しの行の番号。
  header_row : Int32
  columns : Array[Column]
  rows : Array[TableRow]
}

///|
/// 見出しと、見出しより下の行のセル。table と diff_keyed が共有する。
priv struct Grid {
  header_row : Int32
  columns : Array[Column]
  /// (行の番号, 列ごとのセル（columns と同じ位置。空のセルは None）)。すべて空の行は入れない。
  rows : Array[(Int32, Array[CellView?])]
}

///|
/// 見出しの文字を決める。
/// - 結合の中の見出しのセルは、結合の左上のセルの文字を使う（横に結合した見出しは、どの列も同じ見出しになる）
/// - 見出しが空の列は、列の綴りを括弧に入れたもの（`(F)`）
/// - 同じ見出しが 2 回目以降に出たら、列の綴りを足す（`開始 (G)`）。1 つめはそのまま
fn header_columns(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  header_row : Int32,
  from_col : Int32,
  to_col : Int32,
) -> Array[Column] {
  let seen : Map[String, Bool] = Map([])
  let out = []
  for col in from_col..<=to_col {
    let at : @core.CellRef = { row: header_row, col, }
    let src = match sheet.merge_at(at) {
      Some(m) => m.start
      None => at
    }
    let letters = @core.col_to_letters(col)
    let base = match cell_view(wb, sheet, src) {
      Some(v) =>
        match v.flat() {
          Some(FlatDate(d)) => d
          _ => v.text
        }
      None => ""
    }
    let header = if base == "" {
      "(" + letters + ")"
    } else if seen.contains(base) {
      base + " (" + letters + ")"
    } else {
      base
    }
    seen.set(base, true)
    out.push({ col, header, })
  }
  out
}

///|
fn grid(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  header_row : Int32?,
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
  let row_has_cell = fn(row : Int32) -> Bool {
    for col in area.start.col..<=area.end.col {
      if cell_view(wb, sheet, { row, col, }) is Some(_) {
        return true
      }
    }
    false
  }
  let header_row = match header_row {
    Some(h) => h
    None => {
      let mut found = -1
      for row in area.start.row..<=area.end.row {
        if row_has_cell(row) {
          found = row
          break
        }
      }
      if found < 0 {
        return Err(NoHeaderRow)
      }
      found
    }
  }
  let columns = header_columns(
    wb,
    sheet,
    header_row,
    area.start.col,
    area.end.col,
  )
  let rows = []
  for row in (header_row + 1)..<=area.end.row {
    let cells = columns.map(fn(c) { cell_view(wb, sheet, { row, col: c.col, }) })
    if cells.iter().any(fn(c) { c is Some(_) }) {
      rows.push((row, cells))
    }
  }
  Ok({ header_row, columns, rows, })
}

///|
/// 文字の先頭の空白（半角の空白と全角の空白）の数。
pub fn leading_spaces(s : String) -> Int32 {
  let mut n = 0
  for c in s {
    if c == ' ' || c == '\u{3000}' {
      n = n + 1
    } else {
      break
    }
  }
  n
}

///|
/// シートを見出し付きの表として読む。header_row（0 から数える）を省くと、範囲の中で最初に
/// 空でないセルがある行を見出しにする。range を省くと、シートのセルを含む最小の範囲。
/// すべて空の行は返さない。縦に結合したセルは、左上のセルだけが値を持つ。
pub fn table(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  header_row~ : Int32? = None,
  range~ : @core.Range? = None,
) -> Result[Table, ViewError] {
  let g = match grid(wb, sheet, header_row, range) {
    Ok(g) => g
    Err(e) => return Err(e)
  }
  let rows = g.rows.map(fn(r) {
    let (row_index, cells) = r
    let flat = []
    let indent = []
    for i, c in cells {
      match c {
        Some(v) =>
          match v.flat() {
            Some(f) => {
              let h = g.columns[i].header
              flat.push((h, f))
              if f is FlatText(s) {
                let k = leading_spaces(s)
                if k > 0 {
                  indent.push((h, k))
                }
              }
            }
            None => ()
          }
        None => ()
      }
    }
    { row_index, cells: flat, indent, }
  })
  Ok({ header_row: g.header_row, columns: g.columns, rows, })
}
