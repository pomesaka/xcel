///|
/// Excel の表（ListObject、xlsx の xl/tables/tableN.xml）。シートが持ち、オートフィルターと同じく行と列の編集で範囲がずれる。
/// 式は、表の名前と列の名前で範囲を指す（構造化参照 `Sales[列]`。表の名前は、セルの番地に読める綴り（T1 など）にできない）。
///
/// 根拠: [MS-OI29500] 18.5.1.2 table と 18.5.1.3 tableColumn
/// （https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/bd61087c-09d4-4789-acf1-b7ee8234a373 、
/// https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/8f4f8ebc-a085-4cef-bec9-6d6a40066513 、2026-12-06 に読んだ）。
/// 表の名前（displayName）はブックの中で一意で、定義された名前と重ならない。列の名前は表の中で一意。
/// 名前は大文字と小文字を区別しない（Using structured references with Excel tables）。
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
  /// 集計の行の式（totalsRowFormula）。`=` を付けないファイルの綴り
  totals_formula : String?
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
/// 構造化参照の表。名前があればその名前の表（find_table。どのシートでもよい）、名前を省いた形（`[列]`）なら、
/// 式のあるセル（sheet の at）を含む表（table_at）。式を計算する所（calc）と、指す先を確かめる所（view の check）が
/// 同じ決まりで引くよう、ここに寄せる。
pub fn Workbook::table_for(
  self : Workbook,
  name : String?,
  sheet : String,
  at : CellRef,
) -> SheetTable? {
  match name {
    Some(n) => self.find_table(n)
    None => self.table_at(sheet, at)
  }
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

///|
/// 足す列の名前を count 個。Column1、Column2… のうち、taken と大文字と小文字を問わず重ならない番号を小さい順に。
/// 根拠: 表を作ったときの既定の見出しが「Column1, Column2」（Overview of Excel tables）。
/// FIXME: Excel が表の中に挿入した列に付ける名前を確かめていない
fn new_column_names(taken : Array[TableColumn], count : Int32) -> Array[String] {
  let lower : Map[String, Unit] = Map([])
  for c in taken {
    lower[c.name.to_lower()] = ()
  }
  let out = []
  let mut n = 1
  while out.length() < count {
    let name = "Column\{n}"
    if !lower.contains(name.to_lower()) {
      out.push(name)
    }
    n += 1
  }
  out
}

///|
/// 表を 1 つの行か列の編集で動かす。断るなら理由。モデル（Workbook::apply_line_edit）と xlsx の確かめと保存（placed.mbt）が通す。
///
/// - 行の挿入: 中（見出しの次の行から最後の行まで）に入れると伸びる。見出しの行の位置と上は表ごとずれ、最後の行の次は変えない
/// - 行の削除: データの行だけなら縮む。見出しか集計の行を含むか、データの行が全部消えるなら断る
/// - 列の挿入: 中（左端の次の列から右端まで）に入れると、その位置に列（new_column_names）が入る。左端の位置と左は表ごとずれる
/// - 列の削除: 消す列を表から外す。表の列が全部消えるなら断る
/// - 帯の編集（セルの挿入と削除）は、表のセルを動かすなら断る。Excel も「テーブル内のセルを移動しようとしている」で断る
///
/// 計算列か集計の式があれば、最初のデータの行への挿入と、その行を含む削除も断る。式の A1 の参照を、Excel がどの行を基準に
/// 読むかを確かめていないため。FIXME: Excel が最初のデータの行の挿入と削除で calculatedColumnFormula をどう書くかを確かめる。
/// FIXME: 見出しか集計の行の削除、データの行と列の全部の削除、表を丸ごと含む帯の編集は、Excel は受ける（未検証）。今は断る
pub fn Table::after_edit(self : Table, e : LineEdit) -> Result[Table, String] {
  let range = self.range
  let name = self.name
  if e.across() is Band(..) {
    return if e.below().overlaps(range) {
      Err("shifting cells of the table \{name} is not supported")
    } else {
      Ok(self)
    }
  }
  let has_formulas = self.columns
    .iter()
    .any(c => c.calculated is Some(_) || c.totals_formula is Some(_))
  if has_formulas && e.axis() is Rows {
    let first = range.start.row + self.header_rows
    let touches = match e {
      Insert(at~, ..) => self.header_rows > 0 && at == first
      Delete(at~, count~, ..) => at <= first && first <= at + count - 1
    }
    if touches {
      return Err(
        "inserting or deleting the first data row of the table \{name} with a calculated column or totals formula is not supported",
      )
    }
  }
  let past_edge = Err("the table \{name} would go past the edge of the sheet")
  // 挿入で表の端の行か列がシートの外へ出るなら断る（LineEdit::range は端で止めて縮めるので、ここで見る）
  if e is Insert(axis~, ..) {
    let end = match axis {
      Rows => range.end.row
      Cols => range.end.col
    }
    if e.index(end) is None {
      return past_edge
    }
  }
  match e {
    Insert(axis=Rows, ..) =>
      match e.range(range) {
        Some(r) if r.end.row - r.start.row >= range.end.row - range.start.row =>
          Ok({ ..self, range: r, })
        _ => past_edge
      }
    Delete(axis=Rows, at~, count~, ..) => {
      let (first, last) = (range.start.row, range.end.row)
      let gone_last = at + count - 1
      let gone = (a : Int32, b : Int32) => a <= b && a <= gone_last && b >= at
      if gone(first, first + self.header_rows - 1) ||
        gone(last - self.totals_rows + 1, last) {
        return Err(
          "deleting the header or totals row of the table \{name} is not supported",
        )
      }
      match e.range(range) {
        Some(r) if r.end.row - r.start.row + 1 >
          self.header_rows + self.totals_rows => Ok({ ..self, range: r, })
        _ =>
          Err("deleting every data row of the table \{name} is not supported")
      }
    }
    Insert(axis=Cols, at~, count~, ..) => {
      guard e.range(range) is Some(r) &&
        r.end.col - r.start.col >= range.end.col - range.start.col else {
        return past_edge
      }
      if !e.splits(range) {
        return Ok({ ..self, range: r, })
      }
      let columns = self.columns.copy()
      let pos = at - range.start.col
      for i, name in new_column_names(self.columns, count) {
        columns.insert(pos + i, {
          name,
          calculated: None,
          totals_formula: None,
        })
      }
      Ok({ ..self, range: r, columns, })
    }
    Delete(axis=Cols, at~, count~, ..) => {
      let gone_last = at + count - 1
      if range.start.col > gone_last || range.end.col < at {
        return match e.range(range) {
          Some(r) => Ok({ ..self, range: r, })
          None => past_edge
        }
      }
      guard e.range(range) is Some(r) else {
        return Err(
          "deleting every column of the table \{name} is not supported",
        )
      }
      let columns = []
      for i, c in self.columns {
        let col = range.start.col + i
        if col < at || col > gone_last {
          columns.push(c)
        }
      }
      Ok({ ..self, range: r, columns, })
    }
  }
}

///|
/// 行と列の編集で動かした表に入れ替え、足した列（前の表に無い名前の列）の見出しのセルに名前を書く。
/// 見出しのセルの文字と列の名前は同じでなければならない（[MS-OI29500] 18.5.1.3）。
fn Sheet::set_tables_after_edit(self : Sheet, tables : Array[Table]) -> Unit {
  for i, t in tables {
    guard t.header_rows > 0 else { continue }
    let before = self.tables[i]
    for k, c in t.columns {
      if before.column_index(c.name) is Some(_) {
        continue
      }
      let at = { row: t.range.start.row, col: t.range.start.col + k, }
      // 足した列のセルは挿入で空になっている。範囲は編集の確かめ（after_edit）でシートの中
      let cell = match self.get(at) {
        Some(x) => x.with_value(Text(c.name))
        None => Cell::new(Text(c.name))
      }
      self.set(at, cell) |> ignore
    }
  }
  self.tables.clear()
  self.tables.append(tables)
}

///|
/// 表の見出しのセルに書く中身を、列の名前の決まりに合わせて返し、表の列の名前を変える。見出しのセルでなければ cell のまま。
/// 見出しのセルの文字と列の名前は同じでなければならない（[MS-OI29500] 18.5.1.3）ので、見出しには文字を書く。
/// 空なら Column1… の使っていない名前、ほかの列と同じ名前（大文字と小文字を問わない）なら末尾に 2、3… を足した名前にする。
/// 式は断る（見出しの文字が計算で変わると、列の名前とずれるため）。
/// FIXME: Excel が見出しを空か重なる名前にしたときに付ける名前と、見出しの式の扱いを確かめていない
/// FIXME: 列の名前を名指す構造化参照の綴りを、新しい名前に直していない（Excel は直す。未確認）
pub fn Sheet::write_table_header(
  self : Sheet,
  at : CellRef,
  cell : Cell,
) -> Result[Cell, ModelError] {
  for ti, t in self.tables {
    guard t.header_rows > 0 &&
      at.row == t.range.start.row &&
      at.col >= t.range.start.col &&
      at.col <= t.range.end.col else {
      continue
    }
    if cell.formula is Some(_) {
      return Err(
        InvalidTable(
          t.name,
          "見出しのセル \{at.to_a1()} に式は書けない",
        ),
      )
    }
    let k = at.col - t.range.start.col
    let others = t.columns.filter(c => c.name != t.columns[k].name)
    let wanted = match cell.value {
      Text(s) => s
      Empty => ""
      Number(n) => general_number(n)
      Bool(b) => if b { "TRUE" } else { "FALSE" }
      Error(e) => e.to_excel()
    }
    let taken = (n : String) => {
      let lower = n.to_lower()
      others.iter().any(c => c.name.to_lower() == lower)
    }
    let name = if wanted.is_empty() {
      new_column_names(others, 1)[0]
    } else if taken(wanted) {
      let mut n = 2
      while taken("\{wanted}\{n}") {
        n += 1
      }
      "\{wanted}\{n}"
    } else {
      wanted
    }
    let columns = t.columns.copy()
    columns[k] = { ..columns[k], name, }
    self.tables[ti] = { ..t, columns, }
    return Ok(cell.with_value(Text(name)))
  }
  Ok(cell)
}
