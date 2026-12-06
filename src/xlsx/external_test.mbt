///|
/// externalReferences が externalLink1.xml（外部のブック）と externalLink2.xml（DDE）を指すブックの部品。
fn external_parts(link1 : String) -> Array[(String, String)] {
  let ns = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
  let main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
  let parts = @testbook.minimal_parts()
  let parts = @testbook.with_part(
    parts,
    "xl/workbook.xml",
    Some(
      @testbook.workbook_xml(
        "<sheets><sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/></sheets>" +
        "<externalReferences><externalReference r:id=\"rId8\"/><externalReference r:id=\"rId9\"/></externalReferences>",
      ),
    ),
  )
  let parts = @testbook.with_part(
    parts,
    "xl/_rels/workbook.xml.rels",
    Some(
      "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
      "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
      "<Relationship Id=\"rId1\" Type=\"\{ns}/worksheet\" Target=\"worksheets/sheet1.xml\"/>" +
      "<Relationship Id=\"rId8\" Type=\"\{ns}/externalLink\" Target=\"externalLinks/externalLink1.xml\"/>" +
      "<Relationship Id=\"rId9\" Type=\"\{ns}/externalLink\" Target=\"externalLinks/externalLink2.xml\"/>" +
      "</Relationships>",
    ),
  )
  let parts = @testbook.with_part(
    parts,
    "xl/externalLinks/externalLink1.xml",
    Some("<externalLink xmlns=\"\{main}\">\{link1}</externalLink>"),
  )
  @testbook.with_part(
    parts,
    "xl/externalLinks/externalLink2.xml",
    Some(
      "<externalLink xmlns=\"\{main}\"><ddeLink ddeService=\"x\" ddeTopic=\"y\"/></externalLink>",
    ),
  )
}

///|
test "externalLink の外部のブックのシート名、名前、控えの値を読み、外部のブックでない参照も番号を占める" {
  let link = "<externalBook><sheetNames><sheetName val=\"Data\"/><sheetName val=\"Gone\"/></sheetNames>" +
    "<definedNames><definedName name=\"Rate\" refersTo=\"='Data'!$B$2\"/>" +
    "<definedName name=\"Here\" refersTo=\"='Data'!$A$1\" sheetId=\"0\"/><definedName name=\"Empty\"/></definedNames>" +
    "<sheetDataSet><sheetData sheetId=\"0\"><row r=\"1\"><cell r=\"A1\" t=\"str\"><v>x</v></cell></row>" +
    "<row r=\"2\"><cell r=\"B2\"><v>1.5</v></cell><cell r=\"C2\" t=\"b\"><v>1</v></cell><cell r=\"D2\" t=\"e\"><v>#N/A</v></cell></row></sheetData>" +
    "<sheetData sheetId=\"1\" refreshError=\"1\"><row r=\"1\"><cell r=\"A1\"><v>9</v></cell></row></sheetData></sheetDataSet></externalBook>"
  let bytes = @testbook.build(external_parts(link))
  let wb = @xlsx.Book::open(bytes).workbook
  let book = wb.external(1).unwrap()
  assert_eq(book.sheets, ["Data", "Gone"])
  let at = (a1 : String) => @core.CellRef::parse(a1).unwrap()
  // 控えの値の t ごとの読み方（控えに無いセルとシートの扱いは core の ExternalBook::value のテスト）
  // (シート, 番地, 値)
  let cases : Array[(String, String, @core.Value?)] = [
    ("Data", "A1", Some(Text("x"))),
    ("Data", "B2", Some(Number(1.5))),
    ("Data", "C2", Some(Bool(true))),
    ("Data", "D2", Some(Error(NA))),
    ("Gone", "A1", Some(Number(9.0))),
  ]
  for c in cases {
    assert_eq(book.value(c.0, at(c.1)), c.2, msg="\{c.0}!\{c.1}")
  }
  assert_eq(book.cells.map(c => c.refresh_error), [false, true])
  assert_eq(book.names, [
    { name: "Rate", sheet: None, refers_to: "'Data'!$B$2", },
    { name: "Here", sheet: Some(0), refers_to: "'Data'!$A$1", },
    { name: "Empty", sheet: None, refers_to: "", },
  ])
  // DDE の参照は外部のブックでないが、2 番を占める
  assert_eq(wb.external(2), None)
  assert_eq(wb.external(3), None)
  // 保存しても externalLink の部品は元のまま
  let saved = @zip.read_all(@xlsx.Book::open(bytes).save())
  let original = @zip.read_all(bytes)
  for
    p in [
      "xl/externalLinks/externalLink1.xml", "xl/externalLinks/externalLink2.xml",
    ] {
    assert_eq(
      saved.get(p).map(v => v.to_owned()),
      original.get(p).map(v => v.to_owned()),
      msg=p,
    )
  }
}

///|
test "sheetName に val の無い externalLink は、その外部のブックを読まず、警告に出す" {
  let link = "<externalBook><sheetNames><sheetName/></sheetNames></externalBook>"
  let book = @xlsx.Book::open(@testbook.build(external_parts(link)))
  assert_eq(book.workbook.external(1), None)
  assert_true(
    book.warnings().iter().any(w => w.contains("sheetName without a val")),
  )
}
