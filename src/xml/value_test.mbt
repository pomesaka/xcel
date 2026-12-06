///|
test "unescape_text: 参照を戻し、改行を \\n にそろえる" {
  let cases : Array[(String, String)] = [
    ("&amp;&lt;&gt;&quot;&apos;", "&<>\"'"),
    ("&#65;&#x41;&#x1F600;", "AA😀"),
    ("&amp;lt;", "&lt;"),
    ("a\r\nb", "a\nb"),
    ("a\rb", "a\nb"),
    ("a\r\r\nb", "a\n\nb"),
    ("a&#13;\nb", "a\r\nb"),
    ("a\tb\nc", "a\tb\nc"),
    ("plain", "plain"),
  ]
  for c in cases {
    let (raw, want) = c
    assert_eq(@xml.unescape_text(raw), want)
  }
}

///|
test "属性の値: 書かれたままのタブと改行は空白、参照は残す（木でも Reader でも同じ）" {
  let cases : Array[(String, String)] = [
    ("a\tb", "a b"),
    ("a\nb", "a b"),
    ("a\r\nb", "a b"),
    ("a&#9;&#10;&#13;b", "a\t\n\rb"),
    ("&quot;x&apos;", "\"x'"),
  ]
  for c in cases {
    let (raw, want) = c
    let src = "<a x=\"\{raw}\"/>"
    assert_eq(@xml.parse(src).root().attr("x"), Some(want))
    guard @xml.Reader(@utf8.encode(src)).next() is Some(StartTag(tag)) else {
      fail("expected a start tag")
    }
    assert_eq(tag.attrs()[0].value(), want)
  }
}

///|
test "Text::value と Attr::value は参照を戻す" {
  let doc = @xml.parse("<a x=\"1&amp;2\ny\">3&lt;4\r\n</a>")
  let root = doc.root()
  assert_eq(root.attrs[0].value(), "1&2 y")
  assert_eq(root.attr("x"), Some("1&2 y"))
  guard root.children[0] is Text(t) else { fail("expected text") }
  assert_eq(t.value(), "3<4\n")
  assert_eq(t.raw(), "3&lt;4\r\n")
}

///|
test "書くときの綴りを固定し、読み戻すと元の値に戻る" {
  let text_cases : Array[(String, String)] = [
    ("a&b<c>d", "a&amp;b&lt;c&gt;d"),
    ("\t\n\r", "\t\n&#13;"),
    ("\"'", "\"'"),
    ("]]>", "]]&gt;"),
    ("plain", "plain"),
  ]
  for c in text_cases {
    let (value, want) = c
    let t = @xml.Text::of(value)
    assert_eq(t.raw(), want)
    assert_eq(t.value(), value)
  }
  let attr_cases : Array[(String, String, String)] = [
    ("<a x=\"\"/>", "a&b<c>d", "<a x=\"a&amp;b&lt;c&gt;d\"/>"),
    ("<a x=\"\"/>", "\t\n\r", "<a x=\"&#9;&#10;&#13;\"/>"),
    ("<a x=\"\"/>", "\"'", "<a x=\"&quot;'\"/>"),
    ("<a x=''/>", "\"'", "<a x='\"&apos;'/>"),
    ("<a/>", "\"'", "<a x=\"&quot;'\"/>"),
  ]
  for c in attr_cases {
    let (src, value, want) = c
    let doc = @xml.parse(src)
    doc.root().set_attr("x", value)
    assert_eq(doc.to_string(), want)
    assert_eq(@xml.parse(want).root().attr("x"), Some(value))
  }
}
