///|
/// Excel の表（ListObject、xlsx の xl/tables/tableN.xml）。シートが持ち、オートフィルターと同じく行と列の編集で範囲がずれる。
/// 式は、表の名前と列の名前で範囲を指す（構造化参照 `T1[列]`）。
///
/// 根拠: [MS-OI29500] 18.5.1.2 table と 18.5.1.3 tableColumn
/// （https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/bd61087c-09d4-4789-acf1-b7ee8234a373 、
/// https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/8f4f8ebc-a085-4cef-bec9-6d6a40066513 、2026-12-06 に読んだ）。
/// 表の名前（displayName）はブックの中で一意で、定義された名前と重ならない。列の名前は表の中で一意。
/// 名前は大文字と小文字を区別しない（Using structured references with Excel tables）。
/// FIXME: 行と列の編集（Workbook::apply_line_edit）で、まだ表の範囲と列をずらさない。xlsx の保存は placed.mbt が部品に当て直す
#derive(Eq, Debug)
pub(all) struct Table {
  /// 式で使う名前（xlsx の displayName）
  name : String
  /// 見出しと集計の行を含む範囲（xlsx の ref）
  range : Range
  /// 見出しの行の数（headerRowCount）。0 か 1
  header_rows : Int32
  /// 集計の行の数（totalsRowCount）。0 か 1
  totals_rows : Int32
  /// 左から順の列。数は範囲の列の数と同じ
  columns : Array[TableColumn]
}

///|
/// 表の列（xlsx の tableColumn）。
#derive(Eq, Debug)
pub(all) struct TableColumn {
  /// 列の名前。見出しの行があれば、見出しのセルの文字と同じ（[MS-OI29500] 18.5.1.3）
  name : String
  /// 計算列の式（calculatedColumnFormula）。`=` を付けないファイルの綴り
  calculated : String?
}

///|
/// 表と、それがあるシートの名前。式の評価が表の名前かセルの位置から引く（@formula.Env）。
#derive(Eq, Debug)
pub(all) struct SheetTable {
  sheet : String
  table : Table
}

///|
/// データの行（見出しと集計の行を除く）の範囲。データの行が無ければ None。
pub fn Table::data_rows(self : Table) -> (Int32, Int32)? {
  let first = self.range.start.row + self.header_rows
  let last = self.range.end.row - self.totals_rows
  if first <= last {
    Some((first, last))
  } else {
    None
  }
}

///|
/// 列の名前の位置（0 から、表の左の列から数える）。大文字と小文字を区別しない。
pub fn Table::column_index(self : Table, name : String) -> Int32? {
  let lower = name.to_lower()
  for i, c in self.columns {
    if c.name.to_lower() == lower {
      return Some(i)
    }
  }
  None
}

///|
/// 表の形の決まり（範囲、見出しと集計の行の数、列の数と名前）に合わなければ、その理由。
fn Table::shape_error(self : Table) -> String? {
  if self.name.is_empty() {
    return Some("名前が空")
  }
  if self.header_rows < 0 || self.header_rows > 1 {
    return Some("見出しの行の数 \{self.header_rows} は 0 か 1")
  }
  if self.totals_rows < 0 || self.totals_rows > 1 {
    return Some("集計の行の数 \{self.totals_rows} は 0 か 1")
  }
  let rows = self.range.end.row - self.range.start.row + 1
  if rows < self.header_rows + self.totals_rows + 1 {
    return Some("範囲 \{self.range.to_a1()} にデータの行が無い")
  }
  let width = self.range.end.col - self.range.start.col + 1
  if self.columns.length() != width {
    return Some(
      "列の数 \{self.columns.length()} が範囲 \{self.range.to_a1()} の幅 \{width} と違う",
    )
  }
  for i, c in self.columns {
    if c.name.is_empty() {
      return Some("\{i + 1} 番目の列の名前が空")
    }
    if self.column_index(c.name) != Some(i) {
      return Some("列の名前 \{c.name} が重なる")
    }
  }
  None
}

///|
/// 表をシートに足す。断るのは、シートが無い、範囲がシートの外、形の決まり（Table::shape_error）に合わない、
/// 名前がほかの表か定義された名前と重なる、範囲がそのシートのほかの表と重なる、とき。
pub fn Workbook::add_table(
  self : Workbook,
  sheet : String,
  t : Table,
) -> Result[Unit, ModelError] {
  guard self.sheet(sheet) is Some(s) else { return Err(NoSheet(sheet)) }
  match check_range(t.range) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  if t.shape_error() is Some(why) {
    return Err(InvalidTable(t.name, why))
  }
  if self.find_table(t.name) is Some(_) {
    return Err(InvalidTable(t.name, "同じ名前の表がある"))
  }
  let lower = t.name.to_lower()
  if self.defined_names.iter().any(d => d.name.to_lower() == lower) {
    return Err(
      InvalidTable(t.name, "同じ名前の定義された名前がある"),
    )
  }
  for o in s.tables {
    if o.range.overlaps(t.range) {
      return Err(
        InvalidTable(
          t.name,
          "範囲がほかの表 \{o.name} の \{o.range.to_a1()} と重なる",
        ),
      )
    }
  }
  s.tables.push(t)
  Ok(())
}

///|
/// シートの表を、足した順に返す。
pub fn Sheet::tables(self : Sheet) -> Array[Table] {
  self.tables.copy()
}

///|
/// 名前で表を引く。大文字と小文字を区別しない。
pub fn Workbook::find_table(self : Workbook, name : String) -> SheetTable? {
  let lower = name.to_lower()
  for s in self.sheets {
    for t in s.tables {
      if t.name.to_lower() == lower {
        return Some({ sheet: s.name(), table: t, })
      }
    }
  }
  None
}

///|
/// セルを含む表。表の名前を省いた構造化参照（`[列]`）が、式のあるセルの表を引くのに使う。
pub fn Workbook::table_at(
  self : Workbook,
  sheet : String,
  at : CellRef,
) -> SheetTable? {
  guard self.sheet(sheet) is Some(s) else { return None }
  let cell = { start: at, end: at, }
  for t in s.tables {
    if t.range.overlaps(cell) {
      return Some({ sheet: s.name(), table: t, })
    }
  }
  None
}
