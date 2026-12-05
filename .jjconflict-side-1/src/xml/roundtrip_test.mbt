///|
/// 読んで何も変えずに書くと、元と同じになるはずの文書。reader_test でも使う。
let roundtrip_cases : Array[String] = [
  "<a/>", "<a></a>", "<a />", "<a  x = \"1\"  y='2' />", "<a x='1' y=\"2\"></a >",
  "<a\n\tx=\"1\"\r\n>t</a\n>", "<a x=\"a&#10;b\" y=\"a\nb\">&#x41;A&#65;&amp;&lt;&gt;&quot;&apos;</a>",
  "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\r\n<a>\r\n<b>x\r\ny</b>\r\n</a>\r\n",
  "<a><![CDATA[<b>&amp;]]]]><!-- c --><?pi data?><?pi?></a>", "<!DOCTYPE a [<!ELEMENT a ANY><!ATTLIST a x CDATA \"]>\">]><a/>",
  "<x:a xmlns:x=\"urn:x\" mc:Ignorable=\"x14ac\" x14ac:dyDescent=\"0.25\"><x:b/></x:a>",
  "<a><t xml:space=\"preserve\">  空白  </t></a>", "<a b=\"😀\">😀日本語</a>",
  "\n<!-- before -->\n<a/>\n<!-- after -->\n<?pi after?>\n", "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\r\n<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"><sheetData><row r=\"1\" spans=\"1:3\"><c r=\"A1\" s=\"3\" t=\"s\"><v>0</v></c><c r=\"B1\"><f t=\"shared\" ref=\"B1:B9\" si=\"0\">A1&amp;\"x\"</f><v>1</v></c></row></sheetData></worksheet>",
]

///|
test "読んで何も変えずに書くと、元と同じになる" {
  for src in roundtrip_cases {
    assert_eq(@xml.parse(src).to_string(), src)
    let bytes = @utf8.encode(src)
    assert_eq(@xml.parse_bytes(bytes).to_bytes(), bytes)
  }
}

///|
test "BOM を覚えておき、書き戻すときに付ける" {
  let body = @utf8.encode("<a>\u{FEFF}</a>")
  let with_bom = @utf8.encode("<a>\u{FEFF}</a>", bom=true)
  let doc = @xml.parse_bytes(with_bom)
  assert_true(doc.bom)
  assert_eq(doc.to_bytes(), with_bom)
  // 文の途中の U+FEFF は BOM でなく文字
  assert_eq(doc.root().text(), "\u{FEFF}")
  let plain = @xml.parse_bytes(body)
  assert_false(plain.bom)
  assert_eq(plain.to_bytes(), body)
  // 文字列で渡しても、先頭の U+FEFF は BOM として扱う
  let from_string = @xml.parse("\u{FEFF}<?xml version=\"1.0\"?><a/>")
  assert_true(from_string.bom)
  assert_eq(from_string.to_string(), "<?xml version=\"1.0\"?><a/>")
}
