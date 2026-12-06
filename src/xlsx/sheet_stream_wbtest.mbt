///|
/// 塊の境を多くまたぐ大きさのシート（約 200KB）。セルの値の種類、共有の式、文字の参照と UTF-8 の多バイトの文字、
/// sheetData の後ろの大きな子（mergeCells、dataValidations）を持つ。部品の頭に BOM を付ける。
fn big_sheet_book() -> Bytes {
  let rows = StringBuilder()
  for r in 1..<=1500 {
    rows.write_string(
      "<row r=\"\{r}\"><c r=\"A\{r}\"><v>\{r}.5</v></c>" +
      "<c r=\"B\{r}\" t=\"inlineStr\"><is><t>あ&amp;\{r}😀</t></is></c>" +
      (if r == 1 {
        "<c r=\"C1\"><f t=\"shared\" ref=\"C1:C1500\" si=\"0\">A1*2</f><v>3</v></c>"
      } else {
        "<c r=\"C\{r}\"><f t=\"shared\" si=\"0\"/><v>\{r * 2 + 1}</v></c>"
      }) +
      "<c r=\"D\{r}\" s=\"1\"/><c r=\"E\{r}\" t=\"str\"><f>\"x\"&amp;A\{r}</f><v>x\{r}</v></c></row>",
    )
  }
  let merges = StringBuilder()
  for r in 1..<=1500 {
    merges.write_string("<mergeCell ref=\"F\{r}:G\{r}\"/>")
  }
  let validations = StringBuilder()
  for r in 1..<=300 {
    validations.write_string(
      "<dataValidation type=\"whole\" operator=\"between\" sqref=\"H\{r}\"><formula1>1</formula1><formula2>\{r}</formula2></dataValidation>",
    )
  }
  let after = "<mergeCells count=\"1500\">\{merges}</mergeCells>" +
    "<dataValidations count=\"300\">\{validations}</dataValidations>"
  @testbook.build(
    @testbook.with_part(
      @testbook.minimal_parts(),
      "xl/worksheets/sheet1.xml",
      Some("\u{FEFF}" + @testbook.sheet_xml(rows.to_string(), after~)),
    ),
  )
}

///|
/// 比べるための、シートの読んだ中身。
fn sheet_summary(
  book : Book,
) -> (
  Array[(@core.CellRef, @core.Cell)],
  Array[@core.Range],
  Array[@core.DataValidation],
) raise {
  guard book.workbook.sheet_at(0) is Some(s) else { raise fail("", "no sheet") }
  (s.cells().to_array(), s.merges(), s.validations())
}

///|
test "シートの部品を塊に分けて展開しながら読んでも、丸ごとの 1 つの塊で読んだときと同じに読む" {
  let bytes = big_sheet_book()
  // 1MB の塊は、この部品を 1 つの塊で読む
  let whole = sheet_summary(
    Book::open_package(Package::open(bytes, chunk_bytes=1024 * 1024)),
  )
  assert_eq(
    (whole.0.length(), whole.1.length(), whole.2.length()),
    (7500, 1500, 300),
  )
  for size in [97, 4096, CHUNK_BYTES] {
    let got = sheet_summary(
      Book::open_package(Package::open(bytes, chunk_bytes=size)),
    )
    assert_true(got == whole, msg="chunk_bytes=\{size}")
  }
}

///|
test "塊に分けて読んでも、壊れたシートは開くときに断る" {
  let cases = [
    @testbook.sheet_xml("<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>") + "<x/>",
    @testbook.sheet_xml("<row r=\"1\"><c r=\"A1\"><v>1</v></row>"),
  ]
  for xml in cases {
    let bytes = @testbook.build(
      @testbook.with_part(
        @testbook.minimal_parts(),
        "xl/worksheets/sheet1.xml",
        Some(xml),
      ),
    )
    for size in [7, CHUNK_BYTES] {
      let got = Some(Book::open_package(Package::open(bytes, chunk_bytes=size))) catch {
        XlsxError(part~, ..) => {
          assert_eq(part, "xl/worksheets/sheet1.xml", msg=xml)
          None
        }
      }
      assert_true(got is None, msg="\{size}: \{xml}")
    }
  }
}
