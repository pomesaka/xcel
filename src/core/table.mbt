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
  /// 表のオートフィルター（xlsx の table の子の autoFilter）。シートのオートフィルターと同じ型で、別に持つ。
  /// 範囲は表の中で、行と列の編集では Table::after_edit が表と一緒に動かす。部品に autoFilter が無いか、
  /// ref の無い autoFilter（ref は省ける属性）なら None。
  /// 今読むのは範囲だけ（SUBTOTAL の行の見え方、Sheet::filtered_row）。条件（columns）は、画面の ▼ と絞り込みの
  /// 書き換えを足すときのために持つ。保存は部品の filterColumn を書き直し、この columns からは書かない
  auto_filter : AutoFilter?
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
/// 表の形の決まり（範囲、見出しと集計の行の数、列の数と名前、オートフィルターの範囲が表の中）に合わなければ、その理由。
fn Table::shape_error(self : Table) -> String? {
  if self.name.is_empty() {
    return Some("名前が空")
  }
  if self.auto_filter is Some(af) &&
    !(self.range.contains(af.range.start) && self.range.contains(af.range.end)) {
    return Some(
      "オートフィルターの範囲 \{af.range.to_a1()} が表の範囲 \{self.range.to_a1()} の外に出る",
    )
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
/// Calc が書き込み口を取った後に呼ぶと止める（add_sheet と同じ）。Calc は表の名前を指す式の読む先を、式を載せるときに
/// 決めるので、後から足すと古いまま残る。
pub fn Workbook::add_table(
  self : Workbook,
  sheet : String,
  t : Table,
) -> Result[Unit, ModelError] {
  guard !self.writer_claimed else {
    abort(
      "Calc が書き込み口を持つブックに、表（\{t.name}）を足そうとした。表は Calc を作る前に足す",
    )
  }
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
/// 表を 1 つの行か列の編集で動かす。断るなら理由。モデル（CellWriter::apply_line_edit）と xlsx の確かめと保存（placed.mbt）が通す。
///
/// - 行の挿入: 中（見出しの次の行から最後の行まで）に入れると伸びる。見出しの行の位置と上は表ごとずれ、最後の行の次は変えない
/// - 行の削除: データの行だけなら縮む。見出しか集計の行を含むか、データの行が全部消えるなら断る
/// - 列の挿入: 中（左端の次の列から右端まで）に入れると、その位置に列（new_column_names）が入る。左端の位置と左は表ごとずれる
/// - 列の削除: 消す列を表から外す。表の列が全部消えるなら断る
/// - 帯の編集（セルの挿入と削除）は、表のセルを動かすなら断る。Excel も「テーブル内のセルを移動しようとしている」で断る
///
/// 計算列と集計の式の綴りは、行の編集の計画（Sheet::plan_lines）が Table::calculated_base を基準に書き換える。
/// FIXME: 見出しか集計の行の削除、データの行と列の全部の削除、表を丸ごと含む帯の編集は、Excel は受ける（未検証）。今は断る
///
/// 表のオートフィルターは、範囲を Table::inner_after で、条件の列を filter_col_after で動かす（xlsx の保存が部品の
/// autoFilter を書き直すのと同じ決まり）。オートフィルターの範囲が全部消える編集（表より狭いオートフィルターの列を
/// 全部消す）は断る。シートのオートフィルター（AutoFilter::after_edit）は消して通すが、表の部品は保存（save_table）が
/// 同じ編集を「the range … would be deleted」で断るので、編集の時点でそろえて断る。
pub fn Table::after_edit(self : Table, e : LineEdit) -> Result[Table, String] {
  let moved = match self.after_edit_shape(e) {
    Ok(t) => t
    Err(m) => return Err(m)
  }
  guard self.auto_filter is Some(af) else { return Ok(moved) }
  let edits = [e]
  guard self.inner_after(moved.range, af.range, edits[:]) is Some(range) else {
    return Err(
      "the auto filter \{af.range.to_a1()} of the table \{self.name} would be deleted",
    )
  }
  let columns = af.columns.filter_map(c => {
    filter_col_after(af.range, range, edits[:], c.col).map(col => { ..c, col, })
  })
  Ok({ ..moved, auto_filter: Some({ range, columns, }), })
}

///|
/// 表の計算列の式（最初のデータの行のセルに置いた式の綴り。Excel が保存したブックの calculatedColumnFormula が
/// そう書かれている）を、行の編集の後にどの行から見た式にするか。
priv enum CalculatedBase {
  /// 新しい最初のデータの行は、編集の前にもあった行。値は、その行の編集の前の位置と元の最初のデータの行の差
  Before(Int32)
  /// 新しい最初のデータの行は、編集で足した行。値は、動いた元の最初のデータの行から新しい最初のデータの行への差
  Inserted(Int32)
}

///|
/// t は編集の前、x は編集の後（Table::after_edit）の表。edit は表のシートの行を動かす編集。
/// FIXME: 最初のデータの行への挿入（Inserted）は、データの行より上を相対で指す参照（前の行との差など）が、
/// 元の最初のデータの行から見た位置のまま足した行へ写る。Excel が計算列の式をどう直すかは文書で確かめられなかった
fn Table::calculated_base(
  t : Table,
  x : Table,
  edit : LineEdit,
) -> CalculatedBase {
  guard edit.axis() is Rows && edit.across() is Whole else { return Before(0) }
  let old_first = t.range.start.row + t.header_rows
  let new_first = x.range.start.row + x.header_rows
  match edit.cell_before({ row: new_first, col: x.range.start.col, }) {
    Some(c) => Before(c.row - old_first)
    None => Inserted(new_first - edit.index(old_first).unwrap_or(old_first))
  }
}

///|
/// 行の編集が、計算列の式を読む基準の行（最初のデータの行）を動かすか。xlsx の保存が、モデルに入らなかった表
/// （計算列の式をモデルから書けない）への編集を断るのに使う。after は編集の後（Table::after_edit）の表。
pub fn Table::moves_calculated_base(
  self : Table,
  after : Table,
  edit : LineEdit,
) -> Bool {
  !(self.calculated_base(after, edit) is Before(0))
}

///|
/// 表の中の範囲（オートフィルター、xlsx の sortState と sortCondition の ref）が移る先。new は表の範囲の編集の後。
/// 決まりは inner_range_after。
pub fn Table::inner_after(
  self : Table,
  new : Range,
  inner : Range,
  edits : ArrayView[LineEdit],
) -> Range? {
  inner_range_after(
    self.range,
    new,
    inner,
    edits,
    header_rows=self.header_rows,
    totals_rows=self.totals_rows,
  )
}

///|
/// 見出しと集計の行を持つ範囲（表、シートのオートフィルター）の中の範囲が移る先。old と new は外の範囲の編集の前と後。
/// 行の端が外の範囲の境（最初の行、最初のデータの行、最後のデータの行、最後の行）にあれば、新しい境に合わせる。
/// ほかは range_after。
/// WHY: 表は集計の行の位置への挿入で伸び、最初のデータの行への挿入で見出しの下に行が入るが、range_after は
/// 範囲の端への挿入で伸ばさない。中の範囲を range_after だけで動かすと、足した行が絞り込みと並べ替えの外に出る
pub fn inner_range_after(
  old : Range,
  new : Range,
  inner : Range,
  edits : ArrayView[LineEdit],
  header_rows~ : Int32,
  totals_rows~ : Int32,
) -> Range? {
  guard range_after(edits, inner) is Some(base) else { return None }
  let data_first = (r : Range) => r.start.row + header_rows
  let data_last = (r : Range) => r.end.row - totals_rows
  let first = if inner.start.row == old.start.row {
    new.start.row
  } else if inner.start.row == data_first(old) {
    data_first(new)
  } else {
    base.start.row
  }
  let last = if inner.end.row == old.end.row {
    new.end.row
  } else if inner.end.row == data_last(old) {
    data_last(new)
  } else {
    base.end.row
  }
  Some({
    start: { ..base.start, row: first, },
    end: { ..base.end, row: last, },
  })
}

///|
/// 表の範囲と列を 1 つの行か列の編集で動かす（Table::after_edit の、オートフィルターを除く部分）。
fn Table::after_edit_shape(self : Table, e : LineEdit) -> Result[Table, String] {
  let range = self.range
  let name = self.name
  if e.across() is Band(..) {
    return if e.below().overlaps(range) {
      Err("shifting cells of the table \{name} is not supported")
    } else {
      Ok(self)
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
/// 行と列の編集で動かした表 after（編集の前の表 before と同じ並び）の、足した列（前の表に無い名前の列）の
/// 見出しのセルに名前を書く。
/// 見出しのセルの文字と列の名前は同じでなければならない（[MS-OI29500] 18.5.1.3）。
fn Sheet::write_added_headers(
  self : Sheet,
  before : Array[Table],
  after : Array[Table],
) -> Unit {
  for i, t in after {
    guard t.header_rows > 0 else { continue }
    let old = before[i]
    for k, c in t.columns {
      if old.column_index(c.name) is Some(_) {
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
}

///|
/// 表の列の名前の変更。表の見出しのセルを書き換えると起きる（Sheet::write_table_header）。
#derive(Eq, Debug)
pub(all) struct ColumnRename {
  table : String
  from : String
  to : String
}

///|
/// 表の見出しのセルに書く中身を、列の名前の決まりに合わせて返す。見出しの文字が変わるなら、列の名前の変更も返す
/// （呼ぶ側が Workbook::rename_table_column で当てる。名指す式の綴りも直すため、ここでは表を変えない）。
/// 見出しのセルでなければ cell のまま。
/// 見出しのセルの文字と列の名前は同じでなければならない（[MS-OI29500] 18.5.1.3）ので、見出しには文字を書く。
/// 空なら Column1… の使っていない名前、ほかの列と同じ名前（大文字と小文字を問わない）なら末尾に 2、3… を足した名前にする。
/// 式は断る（見出しの文字が計算で変わると、列の名前とずれるため）。
/// FIXME: Excel が見出しを空か重なる名前にしたときに付ける名前と、見出しの式の扱いを確かめていない
fn Sheet::write_table_header(
  self : Sheet,
  at : CellRef,
  cell : Cell,
) -> Result[(Cell, ColumnRename?), ModelError] {
  for t in self.tables {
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
    let current = t.columns[k].name
    let others = t.columns.filter(c => c.name != current)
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
    let rename = if name == current {
      None
    } else {
      Some({ table: t.name, from: current, to: name, })
    }
    return Ok((cell.with_value(Text(name)), rename))
  }
  Ok((cell, None))
}

///|
/// 行が、条件のあるオートフィルター（シートのか、シートの表の）の、見出しの次の行から最後の行の中にあるか。
/// 隠れたこの行を、SUBTOTAL と AGGREGATE がフィルターで隠れた行とみなす（@calc の行の見え方）。
/// 条件の無いオートフィルター（▼ だけの表）は行を隠さないので、その範囲で隠れた行は手で隠した行とみなす。
/// 根拠: ConditionalFormattingSamples.xlsx（Apache POI のテストデータ）で、条件の無い表の範囲の隠れた行を、
/// Excel が保存した SUBTOTAL(9, …) は数え、条件のある表の範囲の隠れた行は数えない。
pub fn Sheet::filtered_row(self : Sheet, row : Int32) -> Bool {
  let in_body = (f : AutoFilter?) => {
    f.filter(af => !af.columns.is_empty()).bind(af => af.body_rows())
    is Some((first, last)) &&
    row >= first &&
    row <= last
  }
  in_body(self.auto_filter) ||
  self.tables.iter().any(t => in_body(t.auto_filter))
}

///|
/// 表の列の名前の変更か列の削除で、構造化参照の綴りを書き換える関数の組（@formula.column_rewrite が作る）。
/// 名前を省いた構造化参照（`[@a]`）は式のセルを含む表を指すので、式の場所で使い分ける（MoveRewrite と同じ組）。
/// どれも、書き換えられない式（読めない式と、列の削除で消える列を名指す式）は None を返す。
pub(all) struct ColumnRewrite {
  /// 列の表の中のセルの式と、その表の計算列と集計の式。名前を省いた参照もこの表を指す
  inside : FormulaRewrite
  /// ほかのセルの式と、ほかの表の計算列と集計の式。名前を省いた参照はこの表を指さない
  outside : FormulaRewrite
  /// 場所で決められない式（条件付き書式、入力規則、定義された名前）。式は当てるセルごとに表が変わりうるので、
  /// 名前を省いた参照が列と同じ名前を名指すなら、どの表かを決められないので書き換えずに断る
  unplaced : FormulaRewrite
}

///|
/// 表の列の名前を変え、その列を名指す構造化参照の綴りをブック中で書き換える（シートの名前の変更
/// CellWriter::apply_sheet_edit の Rename の写し）。見出しの行があれば、見出しのセルの文字も新しい名前にする。
/// rewrite は @formula.column_rewrite(table, from, Some(to)) で作る。式は場所で選んで書き換える（ColumnRewrite）。
/// 断るのは、表か列が無い、名前が空か表のほかの列と重なる（大文字と小文字を問わない）、書き換えられない式がある、とき。
/// 断るときはブックを変えない。返すのは綴りの変わった式のセル。
/// 保存は表の部品の列の名前と式をモデルから書くので、シートの編集と違い、編集を記録しない。
fn Workbook::rename_table_column(
  self : Workbook,
  table : String,
  from : String,
  to : String,
  rewrite : ColumnRewrite,
) -> Result[Array[(String, CellRef)], ModelError] {
  guard self.find_table(table) is Some(st) &&
    self.sheet(st.sheet) is Some(sheet) else {
    return Err(InvalidTable(table, "表が無い"))
  }
  let t = st.table
  guard t.column_index(from) is Some(k) else {
    return Err(InvalidTable(t.name, "列 \{from} が無い"))
  }
  if to.is_empty() {
    return Err(InvalidTable(t.name, "列の名前が空"))
  }
  match t.column_index(to) {
    Some(i) if i != k =>
      return Err(InvalidTable(t.name, "列の名前 \{to} が重なる"))
    _ => ()
  }
  if t.columns[k].name == to {
    return Ok([])
  }
  let lower = t.name.to_lower()
  let placed = column_placed(st, rewrite)
  let rewritten = match self.rewrite_all(rewrite.unplaced, None, placed~) {
    Ok(r) => r
    Err(UnreadableFormula(at, f)) =>
      return Err(
        InvalidTable(
          t.name,
          "\{at} の式 =\{f} を書き換えられないので、列の名前を変えられない（読めないか、名前を省いた構造化参照がどの表を指すか決められない）",
        ),
      )
    Err(e) => return Err(e)
  }
  // rewrite_all は表の列の名前を変えないので、ここで変え、見出しのセルにも書く
  guard sheet.tables.search_by(u => u.name.to_lower() == lower) is Some(ti) else {
    return Ok(rewritten)
  }
  let now = sheet.tables[ti]
  let columns = now.columns.copy()
  columns[k] = { ..columns[k], name: to, }
  sheet.tables[ti] = { ..now, columns, }
  if now.header_rows > 0 {
    let at = { row: now.range.start.row, col: now.range.start.col + k, }
    let cell = match sheet.get(at) {
      Some(x) => x.with_value(Text(to))
      None => Cell::new(Text(to))
    }
    sheet.set(at, cell) |> ignore
  }
  Ok(rewritten)
}

///|
/// 表の列を名指す式の書き換え（ColumnRewrite）を、式の場所で選ぶ形にする。表の中のセルと表の式は inside、
/// ほかのセルとほかの表の式は outside。条件付き書式、入力規則、名前の定義は、呼ぶ側が unplaced を渡す。
fn column_placed(st : SheetTable, rewrite : ColumnRewrite) -> PlacedRewrite {
  let lower = st.table.name.to_lower()
  let home = st.sheet.to_lower()
  {
    cell: (s, at) => {
      if s.to_lower() == home && st.table.range.contains(at) {
        rewrite.inside
      } else {
        rewrite.outside
      }
    },
    table: u => {
      if u.name.to_lower() == lower {
        rewrite.inside
      } else {
        rewrite.outside
      }
    },
  }
}

///|
/// 列の削除（行と列の編集の、列を丸ごと消す Delete）で表から外れる列を、名指す式があれば断る。ブックは変えない。
/// rewrite は表と列の名前から @formula.column_rewrite(表, 列, None) を作る関数で、名指す式と読めない式で None を返す。
/// 行と列の編集の前に呼ぶ（Calc::edit_lines）。
/// FIXME: Excel は消した列を名指す構造化参照を #REF! にすると考えられるが、文書で確かめられなかったので断る
pub fn Workbook::check_column_deletes(
  self : Workbook,
  sheet : String,
  edit : LineEdit,
  rewrite : (String, String) -> ColumnRewrite,
) -> Result[Unit, ModelError] {
  guard edit is Delete(axis=Cols, at~, count~, across=Whole) else {
    return Ok(())
  }
  guard self.sheet(sheet) is Some(s) else { return Ok(()) }
  for t in s.tables {
    for i, c in t.columns {
      let col = t.range.start.col + i
      guard col >= at && col < at + count else { continue }
      let rw = rewrite(t.name, c.name)
      let placed = column_placed({ sheet: s.name(), table: t, }, rw)
      match self.plan_rewrite_all(rw.unplaced, None, placed~) {
        Ok(_) => ()
        Err(UnreadableFormula(place, f)) =>
          return Err(
            InvalidTable(
              t.name,
              "列 \{c.name} を消すと、\{place} の式 =\{f} が指す先を失う（読めない式でも断る）",
            ),
          )
        Err(e) => return Err(e)
      }
    }
  }
  Ok(())
}

///|
/// 行の挿入で表に足したデータの行の、計算列のセルに式を書く。式は計算列の式（最初のデータの行から見た綴り）を
/// その行へ shift でずらしたもの。書式は挿入が写したものを残す。書いたセルを返す。編集を当てた後に呼ぶ。
/// 表の中への挿入だけが表のデータの行を足す（Table::after_edit）ので、足した行が編集の後の表のデータの行にあれば書く。
/// FIXME: 計算列に、計算列の式と違う式か値の例外のセルがあっても書く。Excel が例外のある列の足した行に
/// 計算列の式を入れるかは文書で確かめていない
/// FIXME: 計算列を書く段を EditPlan に入れ、commit を断らない形にする（公開の薄い関数を消すときに一緒に）。
/// 今の Err には、計画を通った挿入からは届かない（計画が同じ綴りを同じ読み方で先に読んで断る）
fn Workbook::fill_calculated_rows(
  self : Workbook,
  sheet : String,
  edit : LineEdit,
  shift : FormulaShift,
) -> Result[Array[CellRef], ModelError] {
  guard edit is Insert(axis=Rows, at~, count~, across=Whole) else {
    return Ok([])
  }
  guard self.sheet(sheet) is Some(s) else { return Err(NoSheet(sheet)) }
  // 読めない式があれば何も書かずに断るので、式を全部作ってから書く
  let planned : Array[(CellRef, String)] = []
  for t in s.tables {
    guard t.data_rows() is Some((first, last)) else { continue }
    let from = @cmp.maximum(at, first)
    let to = @cmp.minimum(at + count - 1, last)
    for k, c in t.columns {
      guard c.calculated is Some(text) else { continue }
      let col = t.range.start.col + k
      for row = from; row <= to; row = row + 1 {
        guard shift(text, row - first, 0) is Some(f) else {
          return Err(
            UnreadableFormula("表 \{t.name} の計算列の式", text),
          )
        }
        planned.push(({ row, col, }, f))
      }
    }
  }
  let written = []
  for p in planned {
    let (at, text) = p
    let formula = Some({ text, kind: Normal, })
    let cell = match s.get(at) {
      Some(x) => x.with_value(Empty).with_formula(formula)
      None => Cell::new(Empty).with_formula(formula)
    }
    match s.set(at, cell) {
      Ok(_) => written.push(at)
      Err(e) => return Err(e)
    }
  }
  Ok(written)
}
