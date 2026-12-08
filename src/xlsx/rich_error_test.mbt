///|
/// リッチな値でエラーを持つ部品（metadata.xml の valueMetadata、rdrichvalue.xml、rdrichvaluestructure.xml）を足した
/// 最小のブックの部品。vm の番号と errorType は次のとおり。値は作り物。
/// - vm 1: errorType 13、vm 2: errorType 8、vm 3: errorType 2、vm 4: 表に無い 99
/// - vm 5: errorType 13 だが、errorType が 2 番目の鍵の構造（argument が先）
/// - vm 6: _error でない構造の値
fn rich_error_parts(rows : String) -> Array[(String, String)] {
  let decl = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
  let rd = "http://schemas.microsoft.com/office/spreadsheetml/2017/richdata"
  let rel = "http://schemas.microsoft.com/office/2017/06/relationships"
  let bk = (i : Int32) => {
    "<bk><extLst><ext uri=\"{3e2802c4-a4d2-4d8b-9148-e3be6c30e623}\"><xlrd:rvb i=\"\{i}\"/></ext></extLst></bk>"
  }
  let metadata = decl +
    "<metadata xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:xlrd=\"\{rd}\">" +
    "<metadataTypes count=\"1\"><metadataType name=\"XLRICHVALUE\" minSupportedVersion=\"120000\" copy=\"1\" pasteAll=\"1\" pasteValues=\"1\" merge=\"1\" splitFirst=\"1\" rowColShift=\"1\" clearFormats=\"1\" clearComments=\"1\" assign=\"1\" coerce=\"1\"/></metadataTypes>" +
    "<futureMetadata name=\"XLRICHVALUE\" count=\"6\">\{bk(0)}\{bk(1)}\{bk(2)}\{bk(3)}\{bk(4)}\{bk(5)}</futureMetadata>" +
    "<valueMetadata count=\"6\"><bk><rc t=\"1\" v=\"0\"/></bk><bk><rc t=\"1\" v=\"1\"/></bk><bk><rc t=\"1\" v=\"2\"/></bk>" +
    "<bk><rc t=\"1\" v=\"3\"/></bk><bk><rc t=\"1\" v=\"4\"/></bk><bk><rc t=\"1\" v=\"5\"/></bk></valueMetadata>" +
    "</metadata>"
  let values = decl +
    "<rvData xmlns=\"\{rd}\" count=\"6\">" +
    "<rv s=\"0\"><v>13</v><v>1</v></rv><rv s=\"0\"><v>8</v><v>1</v></rv><rv s=\"0\"><v>2</v><v>3</v></rv>" +
    "<rv s=\"0\"><v>99</v><v>0</v></rv><rv s=\"1\"><v>x</v><v>13</v><v>1</v></rv><rv s=\"2\"><v>13</v></rv>" +
    "</rvData>"
  let structures = decl +
    "<rvStructures xmlns=\"\{rd}\" count=\"3\">" +
    "<s t=\"_error\"><k n=\"errorType\" t=\"i\"/><k n=\"subType\" t=\"i\"/></s>" +
    "<s t=\"_error\"><k n=\"argument\" t=\"s\"/><k n=\"errorType\" t=\"i\"/><k n=\"subType\" t=\"i\"/></s>" +
    "<s t=\"_other\"><k n=\"errorType\" t=\"i\"/></s>" +
    "</rvStructures>"
  let parts = @testbook.with_metadata(@testbook.minimal_parts(), metadata)
  let rels = parts
    .iter()
    .filter(p => p.0 == "xl/_rels/workbook.xml.rels")
    .map(p => p.1)
    .head()
    .unwrap()
  let parts = @testbook.with_part(
    parts,
    "xl/_rels/workbook.xml.rels",
    Some(
      rels.replace(
        old="</Relationships>",
        new="<Relationship Id=\"rId60\" Type=\"\{rel}/rdRichValue\" Target=\"richData/rdrichvalue.xml\"/>" +
          "<Relationship Id=\"rId61\" Type=\"\{rel}/rdRichValueStructure\" Target=\"richData/rdrichvaluestructure.xml\"/>" +
          "</Relationships>",
      ),
    ),
  )
  let parts = @testbook.with_part(
    parts,
    "xl/richData/rdrichvalue.xml",
    Some(values),
  )
  let parts = @testbook.with_part(
    parts,
    "xl/richData/rdrichvaluestructure.xml",
    Some(structures),
  )
  @testbook.with_part(
    parts,
    "xl/worksheets/sheet1.xml",
    Some(@testbook.sheet_xml(rows)),
  )
}

///|
let rich_error_rows : String = "<row r=\"1\">" +
  "<c r=\"A1\" t=\"e\" vm=\"1\"><f>1</f><v>#VALUE!</v></c>" +
  "<c r=\"B1\" t=\"e\" vm=\"2\"><v>#VALUE!</v></c>" +
  "<c r=\"C1\" t=\"e\" vm=\"3\"><v>#VALUE!</v></c>" +
  "<c r=\"D1\" t=\"e\" vm=\"4\"><v>#VALUE!</v></c>" +
  "<c r=\"E1\" t=\"e\" vm=\"5\"><v>#VALUE!</v></c>" +
  "<c r=\"F1\" t=\"e\" vm=\"6\"><v>#VALUE!</v></c>" +
  "<c r=\"G1\" t=\"e\" vm=\"1\"><v>#N/A</v></c>" +
  "<c r=\"H1\" t=\"e\"><v>#VALUE!</v></c>" +
  "<c r=\"I1\" t=\"e\" vm=\"9\"><v>#VALUE!</v></c>" +
  "<c r=\"J1\"><v>1</v></c>" +
  "</row>"

///|
test "vm がエラーのリッチな値を指す #VALUE! は、errorType のエラーとして読む" {
  let book = @xlsx.Book::open(
    @testbook.build(rich_error_parts(rich_error_rows)),
  )
  let cases : Array[(String, @core.Value)] = [
    ("A1", Error(Calc)),
    ("B1", Error(Spill)),
    ("C1", Error(Value)),
    // 表に無い errorType は <v> のまま
    ("D1", Error(Value)),
    // errorType の位置は構造の鍵の順で決める
    ("E1", Error(Calc)),
    // _error でない構造は見ない
    ("F1", Error(Value)),
    // <v> が #VALUE! でなければ <v> のまま
    ("G1", Error(NA)),
    ("H1", Error(Value)),
    // 指す先の無い vm
    ("I1", Error(Value)),
  ]
  for c in cases {
    assert_eq(cell_at(book, c.0).map(x => x.value), Some(c.1), msg=c.0)
  }
}

///|
test "リッチな値のエラーを読んだブックは、何も変えずに保存すると元と同じバイト列" {
  let bytes = @testbook.build(rich_error_parts(rich_error_rows))
  assert_eq(@xlsx.Book::open(bytes).save(), bytes)
}

///|
test "ほかのセルを変えて保存しても、リッチな値のエラーのセルは元の <c> のまま" {
  let book = @xlsx.Book::open(
    @testbook.build(rich_error_parts(rich_error_rows)),
  )
  book.workbook
  .setup_writer()
  .set(first_sheet(book), ref_("J1"), @core.Cell::new(Number(2.0)))
  .unwrap()
  let out = book.save()
  let sheet = unzip(out).get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(
    sheet.contains("<c r=\"A1\" t=\"e\" vm=\"1\"><f>1</f><v>#VALUE!</v></c>"),
  )
  assert_true(sheet.contains("<c r=\"B1\" t=\"e\" vm=\"2\"><v>#VALUE!</v></c>"))
  let reopened = @xlsx.Book::open(out)
  assert_eq(cell_at(reopened, "A1").map(x => x.value), Some(Error(Calc)))
  assert_eq(cell_at(reopened, "J1").map(x => x.value), Some(Number(2.0)))
}
