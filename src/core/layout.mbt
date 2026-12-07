///|
/// 1 枚のシートの、セルの外の並び。番地を変える編集が丸ごと作り直し、元に戻すが単位（LayoutPart）ごとに書き戻す。
/// 欄ごとに分けて扱う（読む、当てる、比べる、写す）のはこのファイルだけにする。欄を足したら、LayoutPart に構成子を足し、
/// layout_parts に入れ、set_layout で当てる（入れ忘れと当て忘れは layout_wbtest.mbt が止める）。
#derive(Eq, Debug)
pub(all) struct SheetLayout {
  merges : Array[Range]
  freeze : Freeze?
  auto_filter : AutoFilter?
  tables : Array[Table]
  conditional_formats : Array[ConditionalFormat]
  validations : Array[DataValidation]
  columns : Array[ColumnInfo]
}

///|
/// 今の並びの写し。並びの配列は写すが、要素（表、規則）の中の配列はシートと共有するので、要素は置き換えて変える。
fn Sheet::layout(self : Sheet) -> SheetLayout {
  {
    merges: self.merges.copy(),
    freeze: self.freeze,
    auto_filter: self.auto_filter,
    tables: self.tables.copy(),
    conditional_formats: self.conditional_formats.copy(),
    validations: self.validations.copy(),
    columns: self.columns.copy(),
  }
}

///|
/// 並びを l にする。確かめずに置くので、渡すのは編集の計画か控えが作った並びだけにする。
/// l の配列の中身を写す。l とシートは配列を共有しないので、控えや計画の並びをそのまま渡してよい。
fn Sheet::set_layout(self : Sheet, l : SheetLayout) -> Unit {
  replace(self.merges, l.merges)
  self.freeze = l.freeze
  self.auto_filter = l.auto_filter
  replace(self.tables, l.tables)
  replace(self.conditional_formats, l.conditional_formats)
  replace(self.validations, l.validations)
  replace(self.columns, l.columns)
}

///|
/// into の中身を from にする。同じ配列なら何もしない（clear してから足すと消える）。
fn[T] replace(into : Array[T], from : Array[T]) -> Unit {
  if physical_equal(into, from) {
    return
  }
  into.clear()
  into.append(from)
}

///|
/// 削除と移動の控えの書き戻す単位。書き戻さなかった単位を返すのに使う。
#derive(Eq, Debug)
pub(all) enum LayoutPart {
  Merges
  Freeze
  AutoFilter
  Tables
  ConditionalFormats
  Validations
  Columns
}

///|
/// 書き戻す単位の全部。
let layout_parts : Array[LayoutPart] = [
  Merges,
  Freeze,
  AutoFilter,
  Tables,
  ConditionalFormats,
  Validations,
  Columns,
]

///|
pub fn LayoutPart::name(self : LayoutPart) -> String {
  match self {
    Merges => "merges"
    Freeze => "freeze"
    AutoFilter => "auto_filter"
    Tables => "tables"
    ConditionalFormats => "conditional_formats"
    Validations => "validations"
    Columns => "columns"
  }
}

///|
/// 2 つの並びで、この単位が同じか。
fn LayoutPart::same(
  self : LayoutPart,
  a : SheetLayout,
  b : SheetLayout,
) -> Bool {
  match self {
    Merges => a.merges == b.merges
    Freeze => a.freeze == b.freeze
    AutoFilter => a.auto_filter == b.auto_filter
    Tables => a.tables == b.tables
    ConditionalFormats => a.conditional_formats == b.conditional_formats
    Validations => a.validations == b.validations
    Columns => a.columns == b.columns
  }
}

///|
/// into の、この単位だけを from のものにした並び。
fn LayoutPart::take(
  self : LayoutPart,
  from : SheetLayout,
  into : SheetLayout,
) -> SheetLayout {
  match self {
    Merges => { ..into, merges: from.merges, }
    Freeze => { ..into, freeze: from.freeze, }
    AutoFilter => { ..into, auto_filter: from.auto_filter, }
    Tables => { ..into, tables: from.tables, }
    ConditionalFormats =>
      { ..into, conditional_formats: from.conditional_formats, }
    Validations => { ..into, validations: from.validations, }
    Columns => { ..into, columns: from.columns, }
  }
}
