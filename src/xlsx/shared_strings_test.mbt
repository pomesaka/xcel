///|
test "共有文字列: リッチテキストをつなぎ、ふりがなは読みに分け、_xHHHH_ を戻す" {
  let cases : Array[(String, String, String?)] = [
    ("<si><t>abc</t></si>", "abc", None),
    ("<si><r><t>ab</t></r><r><rPr><b/></rPr><t>cd</t></r></si>", "abcd", None),
    (
      "<si><t>漢字</t><rPh sb=\"0\" eb=\"2\"><t>カンジ</t></rPh><phoneticPr fontId=\"1\"/></si>",
      "漢字",
      Some("カンジ"),
    ),
    // 読みが何個もあれば、つないで 1 つにする
    (
      "<si><t>東京都</t><rPh sb=\"0\" eb=\"2\"><t>トウキョウ</t></rPh><rPh sb=\"2\" eb=\"3\"><t>ト</t></rPh></si>",
      "東京都",
      Some("トウキョウト"),
    ),
    // 書式付きの文字の読みも、文字に混ぜずに分ける
    (
      "<si><r><t>山</t></r><r><rPr><b/></rPr><t>田</t></r><rPh sb=\"0\" eb=\"2\"><t>ヤマ_x0041_</t></rPh></si>",
      "山田",
      Some("ヤマA"),
    ),
    ("<si><t>空</t><rPh sb=\"0\" eb=\"1\"><t></t></rPh></si>", "空", Some("")),
    ("<si><t>a_x000D_b</t></si>", "a\rb", None),
    ("<si><t>_x005F_x0041_</t></si>", "_x0041_", None),
    ("<si><t>_x00G1_</t></si>", "_x00G1_", None),
    ("<si><t xml:space=\"preserve\">  a  </t></si>", "  a  ", None),
  ]
  for c in cases {
    let book = open_sheet(
      "<row r=\"1\"><c r=\"A1\" t=\"s\"><v>0</v></c></row>",
      strings=c.0,
    )
    assert_eq(
      cell_at(book, "A1").map(c => (c.value, c.phonetic)),
      Some((Text(c.1), c.2)),
      msg=c.0,
    )
  }
  // inlineStr も同じ規則で読む
  let book = open_sheet(
    "<row r=\"1\"><c r=\"A1\" t=\"inlineStr\"><is><r><t>a</t></r><r><t>b_x0009_</t></r><rPh><t>x</t></rPh></is></c></row>",
  )
  assert_eq(
    cell_at(book, "A1").map(c => (c.value, c.phonetic)),
    Some((Text("ab\t"), Some("x"))),
  )
  // 式のセルは、共有文字列を指していても読みを持たない
  let book = open_sheet(
    "<row r=\"1\"><c r=\"A1\" t=\"s\"><f>\"x\"</f><v>0</v></c></row>",
    strings="<si><t>x</t><rPh sb=\"0\" eb=\"1\"><t>エックス</t></rPh></si>",
  )
  assert_eq(cell_at(book, "A1").bind(c => c.phonetic), None)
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

///|
test "共有文字列の番号: 前後の空白は除いて読む" {
  let strings = "<si><t>a</t></si><si><t>b</t></si>"
  for v in ["1 ", " 1", "\n1\t"] {
    let book = open_sheet(
      "<row r=\"1\"><c r=\"A1\" t=\"s\"><v>\{v}</v></c></row>",
      strings~,
    )
    assert_eq(cell_at(book, "A1").map(c => c.value), Some(Text("b")), msg=v)
  }
}
