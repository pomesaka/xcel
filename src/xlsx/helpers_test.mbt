///|
fn open_parts(parts : Array[(String, String)]) -> @xlsx.Book raise {
  @xlsx.Book::open(@testbook.build(parts))
}

///|
/// 最小のブックのシートを、sheetData の中身と、その後ろの要素で差し替えて開く。
/// strings は sst の中身、styles は styleSheet の中身、metadata は metadata.xml の全文。
fn open_sheet(
  rows : String,
  after~ : String = "",
  strings? : String,
  styles? : String,
  metadata? : String,
) -> @xlsx.Book raise {
  open_parts(
    @testbook.with_part(
      @testbook.minimal_parts(shared_strings?=strings, styles?, metadata?),
      "xl/worksheets/sheet1.xml",
      Some(@testbook.sheet_xml(rows, after~)),
    ),
  )
}

///|
fn first_sheet(book : @xlsx.Book) -> @core.Sheet raise {
  guard book.workbook.sheet_at(0) is Some(s) else { fail("no sheet") }
  s
}

///|
fn cell_at(book : @xlsx.Book, a1 : String) -> @core.Cell? raise {
  guard @core.CellRef::parse(a1) is Some(at) else { fail("bad ref \{a1}") }
  first_sheet(book).get(at)
}

///|
/// f が XlsxError を出せば、その part。出さなければ None。
fn xlsx_error_part(f : () -> Unit raise) -> String? {
  f() catch {
    @xlsx.XlsxError(part~, ..) => return Some(part)
    _ => return Some("<other error>")
  }
  None
}

///|
fn ref_(a1 : String) -> @core.CellRef {
  @core.CellRef::parse(a1).unwrap()
}

///|
fn range_(a1 : String) -> @core.Range {
  @core.Range::parse(a1).unwrap()
}
