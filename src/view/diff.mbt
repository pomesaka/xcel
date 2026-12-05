///|
/// 2 つのセルが違うか。値、表示の文字、式のどれかが違えば変わったとみなす。
/// 表示の形式だけを変えた（値は同じで文字が変わった）セルも、人の見え方が変わるので出す。
fn cell_changed(a : CellView?, b : CellView?) -> Bool {
  match (a, b) {
    (None, None) => false
    (Some(x), Some(y)) =>
      x.value != y.value || x.text != y.text || x.formula != y.formula
    _ => true
  }
}

///|
/// 変わった列。
#derive(Eq, Debug)
pub(all) struct ColumnChange {
  header : String
  before : CellView?
  after : CellView?
}

///|
/// 片方にしか無い行。cells は見出しの順で、空のセルは入れない。
#derive(Eq, Debug)
pub(all) struct KeyedRow {
  key : String
  row_index : Int32
  cells : Array[(String, CellView)]
}

///|
/// 両方にあり、中身の変わった行。行の番号はそれぞれのブックでの位置。
#derive(Eq, Debug)
pub(all) struct ChangedRow {
  key : String
  before_row_index : Int32
  after_row_index : Int32
  columns : Array[ColumnChange]
}

///|
/// キーで行を対応させた差分。
#derive(Eq, Debug)
pub(all) struct KeyedDiff {
  added : Array[KeyedRow]
  removed : Array[KeyedRow]
  changed : Array[ChangedRow]
  /// b にだけある見出し、a にだけある見出し。その列のセルは、行の差分に入れない。
  added_columns : Array[String]
  removed_columns : Array[String]
  /// キーが空なのに、ほかの列に値がある行（0 から数えた行の番号）。対応させられないので、差分に入れない。
  unkeyed_rows_before : Array[Int32]
  unkeyed_rows_after : Array[Int32]
  /// 同じブックの中で 2 回以上出たキー。出た順に対応させているので、行が入れ替わると違う行どうしを比べうる。
  duplicate_keys : Array[String]
}

///|
priv struct KeyedSide {
  columns : Array[Column]
  /// キーの文字ごとの (行の番号, セル) を、出た順に。
  by_key : Map[String, Array[(Int32, Array[CellView?])]]
  /// キーの初出の順。
  order : Array[String]
  unkeyed : Array[Int32]
}

///|
fn keyed_side(
  wb : @core.Workbook,
  sheet_name : String,
  key : String,
  header_row : Int32?,
  side : String,
) -> Result[KeyedSide, ViewError] {
  guard wb.sheet(sheet_name) is Some(sheet) else {
    return Err(SheetNotFound(sheet_name))
  }
  let g = match grid(wb, sheet, header_row, None) {
    Ok(g) => g
    Err(e) => return Err(e)
  }
  let mut key_i = -1
  for i, c in g.columns {
    if c.header == key {
      key_i = i
      break
    }
  }
  if key_i < 0 {
    return Err(KeyNotFound(key, side))
  }
  let by_key : Map[String, Array[(Int32, Array[CellView?])]] = Map([])
  let order = []
  let unkeyed = []
  for r in g.rows {
    let (row, cells) = r
    let k = match cells[key_i] {
      Some(v) =>
        match v.flat() {
          Some(f) => f.key_text()
          None => ""
        }
      None => ""
    }
    if k == "" {
      unkeyed.push(row)
      continue
    }
    match by_key.get(k) {
      Some(list) => list.push((row, cells))
      None => {
        by_key.set(k, [(row, cells)])
        order.push(k)
      }
    }
  }
  Ok({ columns: g.columns, by_key, order, unkeyed, })
}

///|
fn KeyedSide::row_cells(
  self : KeyedSide,
  cells : Array[CellView?],
) -> Array[(String, CellView)] {
  let out = []
  for i, c in cells {
    match c {
      Some(v) => out.push((self.columns[i].header, v))
      None => ()
    }
  }
  out
}

///|
/// 2 つのブックの同じ名前のシートを、見出し key の列の値で行を対応させて比べる。
/// 列は見出しの文字で対応させるので、列の挿入で位置がずれても、ずれただけの列は出ない。
/// 行の挿入で下の行がずれても、ずれただけの行は出ない。
/// added は b の行の順、removed と changed は a の行の順。
pub fn diff_keyed(
  a : @core.Workbook,
  b : @core.Workbook,
  sheet : String,
  key : String,
  header_row~ : Int32? = None,
) -> Result[KeyedDiff, ViewError] {
  let sa = match keyed_side(a, sheet, key, header_row, "a") {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  let sb = match keyed_side(b, sheet, key, header_row, "b") {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  // 両方にある見出しと、その列の位置。
  let index_of = fn(cols : Array[Column], h : String) -> Int32? {
    for i, c in cols {
      if c.header == h {
        return Some(i)
      }
    }
    None
  }
  let common : Array[(String, Int32, Int32)] = []
  let removed_columns = []
  for i, c in sa.columns {
    match index_of(sb.columns, c.header) {
      Some(j) => common.push((c.header, i, j))
      None => removed_columns.push(c.header)
    }
  }
  let added_columns = sb.columns
    .filter(fn(c) { index_of(sa.columns, c.header) is None })
    .map(fn(c) { c.header })
  let duplicate_keys = []
  let removed = []
  let changed = []
  for k in sa.order {
    let ra = sa.by_key.get(k).unwrap()
    let rb = match sb.by_key.get(k) {
      Some(l) => l
      None => []
    }
    if ra.length() > 1 || rb.length() > 1 {
      duplicate_keys.push(k)
    }
    for n, pa in ra {
      let (row_a, cells_a) = pa
      match rb.get(n) {
        None =>
          removed.push({
            key: k,
            row_index: row_a,
            cells: sa.row_cells(cells_a),
          })
        Some((row_b, cells_b)) => {
          let cols = []
          for c in common {
            let (h, i, j) = c
            if cell_changed(cells_a[i], cells_b[j]) {
              cols.push({ header: h, before: cells_a[i], after: cells_b[j], })
            }
          }
          if cols.length() > 0 {
            changed.push({
              key: k,
              before_row_index: row_a,
              after_row_index: row_b,
              columns: cols,
            })
          }
        }
      }
    }
  }
  let added = []
  for k in sb.order {
    let rb = sb.by_key.get(k).unwrap()
    let na = match sa.by_key.get(k) {
      Some(l) => l.length()
      None => 0
    }
    if rb.length() > 1 && sa.by_key.get(k) is None {
      duplicate_keys.push(k)
    }
    for n, pb in rb {
      if n >= na {
        let (row_b, cells_b) = pb
        added.push({ key: k, row_index: row_b, cells: sb.row_cells(cells_b), })
      }
    }
  }
  added.sort_by_key(fn(r) { r.row_index })
  Ok({
    added,
    removed,
    changed,
    added_columns,
    removed_columns,
    unkeyed_rows_before: sa.unkeyed,
    unkeyed_rows_after: sb.unkeyed,
    duplicate_keys,
  })
}

///|
/// 位置で比べて変わったセル。
#derive(Eq, Debug)
pub(all) struct CellChange {
  sheet : String
  at : @core.CellRef
  before : CellView?
  after : CellView?
}

///|
#derive(Eq, Debug)
pub(all) struct PositionalDiff {
  added_sheets : Array[String]
  removed_sheets : Array[String]
  /// 両方にあるシート（a の順）の、変わったセル。シートの中は行の順、行の中は列の順。
  cells : Array[CellChange]
}

///|
/// キーを使わずに比べる。シートは名前で対応させ（大文字と小文字は区別しない）、セルは同じ位置どうしを比べる。
pub fn diff_positional(
  a : @core.Workbook,
  b : @core.Workbook,
) -> PositionalDiff {
  let removed_sheets = []
  let cells = []
  for sa in a.sheets() {
    match b.sheet(sa.name()) {
      None => removed_sheets.push(sa.name())
      Some(sb) => {
        // 両方のセルの位置を合わせて、行と列の順に並べる。
        let refs : Map[@core.CellRef, Bool] = Map([])
        for p in sa.cells() {
          refs.set(p.0, true)
        }
        for p in sb.cells() {
          refs.set(p.0, true)
        }
        let all = refs.keys().collect()
        all.sort_by_key(fn(r) { (r.row, r.col) })
        for at in all {
          let before = cell_view(a, sa, at)
          let after = cell_view(b, sb, at)
          if cell_changed(before, after) {
            cells.push({ sheet: sa.name(), at, before, after, })
          }
        }
      }
    }
  }
  let added_sheets = b
    .sheets()
    .filter(fn(s) { a.sheet(s.name()) is None })
    .map(fn(s) { s.name() })
  { added_sheets, removed_sheets, cells, }
}
