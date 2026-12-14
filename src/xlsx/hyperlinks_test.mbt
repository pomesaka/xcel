///|
/// シート S に、外の URL（関係の Target）、相対パス、ブックの中の行き先、両方を持つリンク、範囲のリンクを置いたブック。
fn link_book() -> @xlsx.Book raise {
  let rel_ns = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
  let sheet = @testbook.sheet_xml(
    "<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>",
    after="<hyperlinks>" +
      "<hyperlink ref=\"A1\" r:id=\"rId1\"/>" +
      "<hyperlink ref=\"B2\" r:id=\"rId2\"/>" +
      "<hyperlink ref=\"C3\" location=\"S!A1\" display=\"x\"/>" +
      "<hyperlink ref=\"D4\" r:id=\"rId1\" location=\"top\"/>" +
      "<hyperlink ref=\"E5:F9\" r:id=\"rId2\"/>" +
      "<hyperlink ref=\"G1\" r:id=\"rId9\"/>" +
      "</hyperlinks>",
  )
  let rels = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\r\n" +
    "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
    "<Relationship Id=\"rId1\" Type=\"\{rel_ns}/hyperlink\" Target=\"https://example.com/a\" TargetMode=\"External\"/>" +
    "<Relationship Id=\"rId2\" Type=\"\{rel_ns}/hyperlink\" Target=\"notes/x.md\" TargetMode=\"External\"/>" +
    "</Relationships>"
  let parts = @testbook.minimal_parts()
  let parts = @testbook.with_part(
    parts,
    "xl/worksheets/sheet1.xml",
    Some(sheet),
  )
  let parts = @testbook.with_part(
    parts,
    "xl/worksheets/_rels/sheet1.xml.rels",
    Some(rels),
  )
  @xlsx.Book::open(@testbook.build(parts))
}

///|
fn link(at : String, target : String) -> @xlsx.Hyperlink {
  { range: @core.Range::parse(at).unwrap(), target, }
}

///|
test "Book::hyperlinks: 関係の Target と location を行き先にし、範囲は広げない。関係の無いリンクは除く" {
  let book = link_book()
  assert_eq(book.hyperlinks("S"), [
    link("A1", "https://example.com/a"),
    link("B2", "notes/x.md"),
    link("C3", "#S!A1"),
    link("D4", "https://example.com/a#top"),
    link("E5:F9", "notes/x.md"),
  ])
  assert_eq(book.hyperlinks("無い"), [])
}

///|
test "Book::hyperlinks: 記録した行の編集とシートの名前の変更を当てた、今の範囲と行き先" {
  let book = link_book()
  let calc = @calc.Calc::new(book.workbook, today=0)
  calc.edit_lines("S", Insert(axis=Rows, at=0, count=2, across=Whole)).unwrap()
  |> ignore
  calc.apply(Sheet(Rename(from="S", to="R"))).unwrap() |> ignore
  calc.apply(Sheet(Add(name="New"))).unwrap() |> ignore
  assert_eq(book.hyperlinks("R"), [
    link("A3", "https://example.com/a"),
    link("B4", "notes/x.md"),
    link("C5", "#R!A1"),
    link("D6", "https://example.com/a#top"),
    link("E7:F11", "notes/x.md"),
  ])
  // 保存が書く位置と行き先も同じ
  let saved = @xlsx.Book::open(book.save())
  assert_eq(saved.hyperlinks("R"), book.hyperlinks("R"))
  // 足したシートには無い
  assert_eq(book.hyperlinks("New"), [])
}
