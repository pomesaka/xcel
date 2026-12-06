///|
/// 名前の管理に LAMBDA を置いたブック。S の A1 は 104、B1 は `TOCELSIUS(A1)`（保存された値 40）、
/// C1 は `ADDB(1)`（B5 を足す。保存された値 6）、B5 は 5。
fn lambda_parts() -> Array[(String, String)] {
  let parts = @testbook.minimal_parts()
  let parts = @testbook.with_part(
    parts,
    "xl/worksheets/sheet1.xml",
    Some(
      @testbook.sheet_xml(
        "<row r=\"1\"><c r=\"A1\"><v>104</v></c><c r=\"B1\"><f>TOCELSIUS(A1)</f><v>40</v></c>" +
        "<c r=\"C1\"><f>ADDB(1)</f><v>6</v></c></row>" +
        "<row r=\"5\"><c r=\"B5\"><v>5</v></c></row>",
      ),
    ),
  )
  @testbook.with_part(
    parts,
    "xl/workbook.xml",
    Some(
      @testbook.workbook_xml(
        "<sheets><sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/></sheets><definedNames>" +
        "<definedName name=\"ADDB\">_xlfn.LAMBDA(_xlpm.x,_xlpm.x+S!$B$5)</definedName>" +
        "<definedName name=\"TOCELSIUS\">_xlfn.LAMBDA(_xlpm.temp,(5/9)*(_xlpm.Temp-32))</definedName>" +
        "</definedNames>",
      ),
    ),
  )
}

///|
test "名前の LAMBDA を使う式を計算して保存しても、名前の綴りは変わらない" {
  let book = @xlsx.Book::open(@testbook.build(lambda_parts()))
  let calc = @calc.Calc::new(book.workbook, today=0)
  let at = (s : String) => @core.CellRef::parse(s).unwrap()
  // 根拠: LAMBDA の文書の例 ToCelsius（86 は 30）
  calc.set_cell("S", at("A1"), @core.Cell::new(Number(86.0))).unwrap() |> ignore
  let out = unzip(book.save())
  let wb = out.get("xl/workbook.xml").unwrap()
  assert_true(
    wb.contains(
      "<definedName name=\"TOCELSIUS\">_xlfn.LAMBDA(_xlpm.temp,(5/9)*(_xlpm.Temp-32))</definedName>",
    ),
    msg=wb,
  )
  assert_true(
    wb.contains(
      "<definedName name=\"ADDB\">_xlfn.LAMBDA(_xlpm.x,_xlpm.x+S!$B$5)</definedName>",
    ),
    msg=wb,
  )
  let sheet = out.get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(sheet.contains("<f>TOCELSIUS(A1)</f><v>30</v>"), msg=sheet)
}

///|
test "行の挿入で名前の LAMBDA の参照をずらすと、_xlfn. と _xlpm. を付けて書く" {
  let book = @xlsx.Book::open(@testbook.build(lambda_parts()))
  let calc = @calc.Calc::new(book.workbook, today=0)
  calc.edit_lines("S", Insert(axis=Rows, at=1, count=1, across=Whole)).unwrap()
  |> ignore
  let wb = unzip(book.save()).get("xl/workbook.xml").unwrap()
  assert_true(
    wb.contains(
      "<definedName name=\"ADDB\">_xlfn.LAMBDA(_xlpm.x,_xlpm.x+S!$B$6)</definedName>",
    ),
    msg=wb,
  )
  // 参照の変わらない名前は元の綴りのまま
  assert_true(
    wb.contains(
      "<definedName name=\"TOCELSIUS\">_xlfn.LAMBDA(_xlpm.temp,(5/9)*(_xlpm.Temp-32))</definedName>",
    ),
    msg=wb,
  )
}
