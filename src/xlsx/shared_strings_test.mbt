///|
test "共有文字列: リッチテキストをつなぎ、ふりがなを除き、_xHHHH_ を戻す" {
  let cases : Array[(String, String)] = [
    ("<si><t>abc</t></si>", "abc"),
    ("<si><r><t>ab</t></r><r><rPr><b/></rPr><t>cd</t></r></si>", "abcd"),
    (
      "<si><t>漢字</t><rPh sb=\"0\" eb=\"2\"><t>カンジ</t></rPh><phoneticPr fontId=\"1\"/></si>",
      "漢字",
    ),
    ("<si><t>a_x000D_b</t></si>", "a\rb"),
    ("<si><t>_x005F_x0041_</t></si>", "_x0041_"),
    ("<si><t>_x00G1_</t></si>", "_x00G1_"),
    ("<si><t xml:space=\"preserve\">  a  </t></si>", "  a  "),
  ]
  for c in cases {
    let book = open_sheet(
      "<row r=\"1\"><c r=\"A1\" t=\"s\"><v>0</v></c></row>",
      strings=c.0,
    )
    assert_eq(cell_at(book, "A1").map(c => c.value), Some(Text(c.1)), msg=c.0)
  }
  // inlineStr も同じ規則で読む
  let book = open_sheet(
    "<row r=\"1\"><c r=\"A1\" t=\"inlineStr\"><is><r><t>a</t></r><r><t>b_x0009_</t></r><rPh><t>x</t></rPh></is></c></row>",
  )
  assert_eq(cell_at(book, "A1").map(c => c.value), Some(Text("ab\t")))
}

///|
test "共有文字列の番号: 件数 - 1 は読め、件数と同じ番号は断る" {
  let strings = "<si><t>a</t></si><si><t>b</t></si>"
  let ok = open_sheet(
    "<row r=\"1\"><c r=\"A1\" t=\"s\"><v>1</v></c></row>",
    strings~,
  )
  assert_eq(cell_at(ok, "A1").map(c => c.value), Some(Text("b")))
  assert_eq(
    xlsx_error_part(() => {
      open_sheet(
        "<row r=\"1\"><c r=\"A1\" t=\"s\"><v>2</v></c></row>",
        strings~,
      )
      |> ignore
    }),
    Some("xl/worksheets/sheet1.xml"),
  )
}
