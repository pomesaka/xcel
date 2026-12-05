///|
test "開始タグの属性を書き換える" {
  let cases : Array[(String, String, Array[(String, String?)], String)] = [
    (
      "置き換え",
      "<c r=\"A1\" s=\"1\">",
      [("s", Some("2"))],
      "<c r=\"A1\" s=\"2\">",
    ),
    ("足す", "<c r=\"A1\"/>", [("s", Some("2"))], "<c r=\"A1\" s=\"2\"/>"),
    (
      "外す",
      "<c r=\"A1\" t=\"s\" s=\"1\">",
      [("t", None)],
      "<c r=\"A1\" s=\"1\">",
    ),
    (
      "= の前後の空白と単引用符を残す",
      "<x count = '1'\n a=\"b\" >",
      [("count", Some("2"))],
      "<x count = '2'\n a=\"b\" >",
    ),
    (
      "ほかの属性の値の中は見ない",
      "<x a=' count=\"1\"' count=\"3\">",
      [("count", Some("4"))],
      "<x a=' count=\"1\"' count=\"4\">",
    ),
    (
      "値を引用符に合わせて逃がす",
      "<x a='1'>",
      [("a", Some("it's <&>"))],
      "<x a='it&apos;s &lt;&amp;&gt;'>",
    ),
    (
      "接頭辞の付いた名前",
      "<x:c r=\"A1\" x:t=\"s\">",
      [("x:t", None)],
      "<x:c r=\"A1\">",
    ),
    (
      "無い属性を外しても変わらない",
      "<c r=\"A1\">",
      [("vm", None)],
      "<c r=\"A1\">",
    ),
  ]
  for c in cases {
    assert_eq(@xml.edit_start_tag(c.1, c.2), c.3, msg=c.0)
  }
  let bad = Some(@xml.edit_start_tag("</c>", [])) catch { _ => None }
  assert_eq(bad, None)
}
