///|
test "set_attr は位置と引用符を保って値を変え、無ければ末尾に足す" {
  let cases : Array[(String, String, String, String)] = [
    ("<a x=\"1\"  y = '2' z=\"3\"/>", "y", "9", "<a x=\"1\"  y = '9' z=\"3\"/>"),
    (
      "<a x='1'/>", "x", "'\"&<>\t\n\r", "<a x='&apos;\"&amp;&lt;&gt;&#9;&#10;&#13;'/>",
    ),
    ("<a/>", "x", "1", "<a x=\"1\"/>"),
    ("<a />", "x", "1", "<a x=\"1\" />"),
    ("<a y=\"2\"></a>", "x", "\"", "<a y=\"2\" x=\"&quot;\"></a>"),
  ]
  for c in cases {
    let (src, name, value, want) = c
    let doc = @xml.parse(src)
    doc.root().set_attr(name, value)
    assert_eq(doc.to_string(), want)
    assert_eq(@xml.parse(want).root().attr(name), Some(value))
  }
}

///|
test "remove_attr は前の空白ごと消し、無ければ false" {
  let cases : Array[(String, String, Bool, String)] = [
    ("<a x=\"1\" y=\"2\" z=\"3\"/>", "x", true, "<a y=\"2\" z=\"3\"/>"),
    ("<a x=\"1\" y=\"2\" z=\"3\"/>", "y", true, "<a x=\"1\" z=\"3\"/>"),
    ("<a x=\"1\" y=\"2\" z=\"3\"/>", "z", true, "<a x=\"1\" y=\"2\"/>"),
    ("<a x=\"1\"/>", "x", true, "<a/>"),
    ("<a x=\"1\"/>", "w", false, "<a x=\"1\"/>"),
  ]
  for c in cases {
    let (src, name, removed, want) = c
    let doc = @xml.parse(src)
    assert_eq(doc.root().remove_attr(name), removed)
    assert_eq(doc.to_string(), want)
  }
}

///|
test "Text::set で書いた値は、読み戻すと同じ" {
  let cases : Array[(String, String)] = [
    ("a<b&c>", "a&lt;b&amp;c&gt;"),
    ("]]>", "]]&gt;"),
    ("a\r\nb", "a&#13;\nb"),
    ("", ""),
  ]
  for c in cases {
    let (value, raw) = c
    let doc = @xml.parse("<a>x</a>")
    guard doc.root().children[0] is Text(t) else { fail("expected text") }
    t.set(value)
    assert_eq(doc.to_string(), "<a>\{raw}</a>")
    assert_eq(@xml.parse(doc.to_string()).root().text(), value)
  }
}

///|
test "Element(name) は子が無ければ空要素、子を足せば終了タグ付き" {
  let c = @xml.Element::new("c")
  assert_eq(c.to_string(), "<c/>")
  let v = @xml.Element::new("v")
  c.children.push(@xml.Node::element(v))
  assert_eq(c.to_string(), "<c><v/></c>")
  v.children.push(@xml.Node::text(@xml.Text::of("1<2")))
  assert_eq(c.to_string(), "<c><v>1&lt;2</v></c>")
  let doc = @xml.Document(c)
  assert_eq(
    doc.to_string(),
    "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n<c><v>1&lt;2</v></c>",
  )
  assert_eq(@xml.parse(doc.to_string()).to_string(), doc.to_string())
}

///|
test "読んだ木に要素を足すと、ほかの部分は元のまま" {
  let src = "<r>\r\n  <a x='1' />\r\n  <b ></b >\r\n</r>"
  let doc = @xml.parse(src)
  let root = doc.root()
  guard root.find("a") is Some(a) else { fail("no a") }
  a.children.push(@xml.Node::element(@xml.Element::new("n")))
  assert_eq(
    doc.to_string(),
    "<r>\r\n  <a x='1' ><n/></a>\r\n  <b ></b >\r\n</r>",
  )
}

///|
test "書いた後に読めないものは、組み立てるときに断る" {
  let cases : Array[(String, () -> Unit raise @xml.XmlError)] = [
    ("名前に空白", () => @xml.Element::new("a b") |> ignore),
    ("名前が数字で始まる", () => @xml.Element::new("1a") |> ignore),
    ("空の名前", () => @xml.Element::new("") |> ignore),
    (
      "属性の名前に空白",
      () => @xml.Element::new("a").set_attr("x y", "1"),
    ),
    (
      "属性の値に制御文字",
      () => @xml.Element::new("a").set_attr("x", "\u{1}"),
    ),
    ("文字に制御文字", () => @xml.Text::of("a\u{1}") |> ignore),
    ("文字に U+FFFF", () => @xml.Text::of("\u{FFFF}") |> ignore),
    ("CDATA に ]]>", () => @xml.Node::cdata("a]]>b") |> ignore),
    ("コメントに --", () => @xml.Node::comment("a--b") |> ignore),
    ("コメントが - で終わる", () => @xml.Node::comment("a-") |> ignore),
  ]
  for c in cases {
    let (label, f) = c
    assert_true(error_offset(f) is Some(_), msg=label)
  }
  // 断ったときは何も変えない
  let doc = @xml.parse("<a x='1'>t</a>")
  assert_true(error_offset(() => doc.root().set_attr("x", "\u{1}")) is Some(_))
  guard doc.root().children[0] is Text(t) else { fail("expected text") }
  assert_true(error_offset(() => t.set("\u{1}")) is Some(_))
  assert_eq(doc.to_string(), "<a x='1'>t</a>")
  // 通るもの
  let e = @xml.Element::new("x14ac:dy")
  e.children.push(@xml.Node::cdata("<&]]")) |> ignore
  e.children.push(@xml.Node::comment(" c ")) |> ignore
  assert_eq(e.to_string(), "<x14ac:dy><![CDATA[<&]]]]><!-- c --></x14ac:dy>")
}
