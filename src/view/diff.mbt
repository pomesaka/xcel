///|
/// 2 つのセルが違うか。値、表示の文字、式のどれかが違えば変わったとみなす。
/// 表示の形式だけを変えた（値は同じで文字が変わった）セルも、人の見え方が変わるので出す。
/// same_formula は、2 つの式を同じと見るか。省けば文字と種類が同じとき。
fn cell_changed(
  a : CellView?,
  b : CellView?,
  same_formula~ : (@core.Formula, @core.Formula) -> Bool = (x, y) => x == y,
) -> Bool {
  match (a, b) {
    (None, None) => false
    (Some(x), Some(y)) =>
      x.value != y.value ||
      x.text != y.text ||
      (match (x.formula, y.formula) {
        (Some(fx), Some(fy)) => !same_formula(fx, fy)
        (None, None) => false
        _ => true
      })
    _ => true
  }
}

///|
/// キーで対応させた 2 つのセルが違うか。行や列の挿入で位置がずれただけの式（`B3*2` が `B4*2` になる）は、
/// 同じ式と見る。式は、それぞれのセルからの相対の位置に直して比べる。sheet は比べているシートの名前。
fn field_changed(a : FieldCell?, b : FieldCell?, sheet : String) -> Bool {
  match (a, b) {
    (Some(x), Some(y)) =>
      cell_changed(Some(x.view), Some(y.view), same_formula=(fx, fy) => {
        relative_kind(fx.kind, x.at) == relative_kind(fy.kind, y.at) &&
        relative_formula(written_spelling(fx.text), x.at, sheet) ==
        relative_formula(written_spelling(fy.text), y.at, sheet)
      })
    _ => cell_changed(a.map(c => c.view), b.map(c => c.view))
  }
}

///|
/// 式を、xcel が書き換えたときに書く綴り（Expr::to_formula）に揃える。読めない式は元の文字のまま。
/// 行の編集や範囲の移動で書き換えた式は綴りを作り直すので、ファイルから読んだ綴り（`sum( a1:.a10 )`）と
/// 書き換えた綴り（`SUM(_xlfn.TRIMRANGE(A2:A11,2,2))`）が、ずれただけの同じ式でも文字では違うため。
fn written_spelling(text : String) -> String {
  @formula.parse(text).to_formula() catch {
    _ => text
  }
}

///|
/// 式の種類を、配列数式の範囲を at からのずれにして比べられる形にする。
fn relative_kind(
  kind : @core.FormulaKind,
  at : @core.CellRef,
) -> (Int32, Int32, Int32, Int32)? {
  match kind {
    // こぼれる式の範囲は、計算の結果で変わるので比べない
    Normal | Spill(_) => None
    Array(r) =>
      Some(
        (
          r.start.row - at.row,
          r.start.col - at.col,
          r.end.row - at.row,
          r.end.col - at.col,
        ),
      )
  }
}

///|
/// 変わった欄。複数の列にまたがる欄では、値を取った列の位置（level）も比べる。
#derive(Eq, Debug)
pub(all) struct ColumnChange {
  header : String
  before : CellView?
  after : CellView?
  /// 複数の列にまたがる欄の level。1 列の欄と、値の無い側は None。
  before_level : Int32?
  after_level : Int32?
}

///|
/// 片方にしか無い行。cells は見出しの順で、空のセルは入れない。
#derive(Eq, Debug)
pub(all) struct KeyedRow {
  key : String
  row_index : Int32
  cells : Array[(String, CellView)]
  /// 複数の列にまたがる欄の level。
  levels : Array[(String, Int32)]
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
  /// --key を解決した見出し（a と b）。子の名前で渡しても、行の cells のキーと同じ見出しの全体になる。
  key_before : String
  key_after : String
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
  /// キーの欄が続けて空になり、表を終えた行（table の end と同じ）。
  end_before : Int32?
  end_after : Int32?
  /// unkeyed_rows のうち、キーの欄が計算の結果を持たない式の行。本当にキーの無い行と見分けるため。
  uncomputed_keys_before : Array[Int32]
  uncomputed_keys_after : Array[Int32]
  /// unkeyed_rows のうち、キーの欄がエラーの値（#VALUE! など）の行。
  error_keys_before : Array[Int32]
  error_keys_after : Array[Int32]
  /// 相手のブックにキーの使えない行があるときの、相手に同じキーの無い行。相手の行のキーが使えなくなっただけかも
  /// しれないので、removed と added に入れずにここに置く。before は a の行の順、after は b の行の順。
  unmatched_before : Array[KeyedRow]
  unmatched_after : Array[KeyedRow]
}

///|
priv struct KeyedSide {
  /// --key を解決した見出し
  key : String
  columns : Array[Column]
  /// キーの文字ごとの (行の番号, セル) を、出た順に。
  by_key : Map[String, Array[(Int32, Array[FieldCell?])]]
  /// キーの初出の順。
  order : Array[String]
  unkeyed : Array[Int32]
  end : Int32?
  uncomputed : Array[Int32]
  error_keys : Array[Int32]
}

///|
fn keyed_side(
  wb : @core.Workbook,
  sheet_name : String,
  key : String,
  header : HeaderRows?,
  side : String,
) -> Result[KeyedSide, ViewError] {
  guard wb.sheet(sheet_name) is Some(sheet) else {
    return Err(SheetNotFound(sheet_name, side))
  }
  let (header, columns, area) = match grid_columns(wb, sheet, header, None) {
    Ok(c) => c
    Err(e) => return Err(e)
  }
  let key_i = match key_index(columns, key, side) {
    Ok(i) => i
    Err(e) => return Err(e)
  }
  let g = grid_rows(wb, sheet, header, columns, area, Some(key_i))
  let by_key : Map[String, Array[(Int32, Array[FieldCell?])]] = Map([])
  let order = []
  let unkeyed = []
  let error_keys = []
  for r in g.rows {
    let (row, cells) = r
    // エラーの値（#VALUE! など）は、行ごとに違う値でないので、行の対応に使わない
    let k = match cells[key_i] {
      Some(fc) =>
        match fc.view.flat() {
          Some(FlatError(_)) => {
            error_keys.push(row)
            ""
          }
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
  Ok({
    key: columns[key_i].header,
    columns: g.columns,
    by_key,
    order,
    unkeyed,
    end: g.end,
    uncomputed: g.uncomputed_keys,
    error_keys,
  })
}

///|
fn KeyedSide::keyed_row(
  self : KeyedSide,
  key : String,
  row_index : Int32,
  cells : Array[FieldCell?],
) -> KeyedRow {
  let (values, levels) = field_values(self.columns, cells)
  { key, row_index, cells: values, levels, }
}

///|
/// 欄の level。1 列の欄と、値の無い側は None。
fn level_of(col : Column, c : FieldCell?) -> Int32? {
  match c {
    Some(fc) if col.spans() => Some(fc.level)
    _ => None
  }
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
  header? : HeaderRows,
) -> Result[KeyedDiff, ViewError] {
  let sa = match keyed_side(a, sheet, key, header, "a") {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  let sb = match keyed_side(b, sheet, key, header, "b") {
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
        None => removed.push(sa.keyed_row(k, row_a, cells_a))
        Some((row_b, cells_b)) => {
          let cols = []
          for c in common {
            let (h, i, j) = c
            let before_level = level_of(sa.columns[i], cells_a[i])
            let after_level = level_of(sb.columns[j], cells_b[j])
            let before = cells_a[i].map(fc => fc.view)
            let after = cells_b[j].map(fc => fc.view)
            if field_changed(cells_a[i], cells_b[j], sheet) ||
              before_level != after_level {
              cols.push({ header: h, before, after, before_level, after_level, })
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
        added.push(sb.keyed_row(k, row_b, cells_b))
      }
    }
  }
  added.sort_by_key(fn(r) { r.row_index })
  let unusable = (side : KeyedSide) => {
    side.uncomputed.length() + side.error_keys.length() > 0
  }
  // 相手にキーの使えない行があれば、対応の無い行は消えたか足したかを決められない
  let (removed, unmatched_before) = if unusable(sb) {
    ([], removed)
  } else {
    (removed, [])
  }
  let (added, unmatched_after) = if unusable(sa) {
    ([], added)
  } else {
    (added, [])
  }
  Ok({
    key_before: sa.key,
    key_after: sb.key,
    unmatched_before,
    unmatched_after,
    added,
    removed,
    changed,
    added_columns,
    removed_columns,
    unkeyed_rows_before: sa.unkeyed,
    unkeyed_rows_after: sb.unkeyed,
    duplicate_keys,
    end_before: sa.end,
    end_after: sb.end,
    uncomputed_keys_before: sa.uncomputed,
    uncomputed_keys_after: sb.uncomputed,
    error_keys_before: sa.error_keys,
    error_keys_after: sb.error_keys,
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
