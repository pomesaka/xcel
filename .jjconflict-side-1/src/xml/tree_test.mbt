///|
test "root は宣言やコメントの後の根の要素" {
  let doc = @xml.parse("<?xml version=\"1.0\"?>\n<!-- c --><r/>")
  assert_eq(doc.root().name, "r")
}

///|
test "elements は子の要素だけを順に、find は直下の最初の一致" {
  let root = @xml.parse("<r>t<a i=\"1\"/><!-- c --><b/><a i=\"2\"><x/></a></r>").root()
  assert_eq(root.elements().map(e => e.name).to_array(), ["a", "b", "a"])
  assert_eq(root.find("a").map(e => e.attr("i")), Some(Some("1")))
  assert_true(root.find("x") is None)
  assert_true(root.find("c") is None)
}

///|
test "名前は修飾名のまま持ち、接頭辞を解決しない" {
  let e = @xml.parse("<x:a xmlns:x=\"u\"><y:a/><a/></x:a>").root()
  assert_eq(e.name, "x:a")
  assert_eq(e.elements().map(c => c.name).to_array(), ["y:a", "a"])
  assert_true(e.find("a") is Some(_))
  assert_eq(e.find("y:a").map(c => c.name), Some("y:a"))
}

///|
test "属性は修飾名で引き、書かれた順に並ぶ" {
  let e = @xml.parse("<a z=\"0\" r:id=\"1\" id=\"2\" x:id=\"3\"/>").root()
  assert_eq(e.attrs.map(a => a.name), ["z", "r:id", "id", "x:id"])
  assert_eq(e.attr("r:id"), Some("1"))
  assert_eq(e.attr("id"), Some("2"))
  assert_eq(e.attr("x:id"), Some("3"))
  assert_true(e.attr("y") is None)
}

///|
test "text は子孫の文字データと CDATA を文書の順につなぐ" {
  let e = @xml.parse(
    "<si><r><t>a&amp;</t></r><!-- c --><r><t><![CDATA[<b>]]></t></r>c</si>",
  ).root()
  assert_eq(e.text(), "a&<b>c")
}
