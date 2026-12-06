///|
/// f が XmlError を出せば、その offset。出さなければ None。
fn error_offset(f : () -> Unit raise @xml.XmlError) -> Int32? {
  f() catch {
    XmlError(offset~, ..) => return Some(offset)
  }
  None
}

///|
/// Reader で最後まで読む。
fn read_all(src : String) -> Unit raise @xml.XmlError {
  let r = @xml.Reader(@utf8.encode(src))
  while r.next() is Some(_) {

  }
}

///|
/// 整形式でない入力と、誤りの字句の始まりの位置。
let malformed_cases : Array[(String, Int32)] = [
  ("<a></b>", 3),
  ("<a>", 3),
  ("<a><b></a>", 6),
  ("<a x=\"1\" x=\"2\"/>", 9),
  ("<a x=\"<\"/>", 6),
  ("<a>&nbsp;</a>", 3),
  ("<a>& b</a>", 3),
  ("<a>&#0;</a>", 3),
  ("<a>&#xD800;</a>", 3),
  ("<a>&#X41;</a>", 3),
  ("", 0),
  ("<!-- c -->", 10),
  ("<a/><b/>", 4),
  ("<a/>x", 4),
  ("<a>\u{01}</a>", 3),
  ("<a>]]></a>", 3),
  ("<a><!-- a -- b --></a>", 10),
  ("<a><!-- a ---></a>", 10),
  (" <?xml version=\"1.0\"?><a/>", 1),
  ("<a/><?xml version=\"1.0\"?>", 4),
  ("<a x=1/>", 5),
  ("<a x=\"1\"y=\"2\"/>", 8),
  ("<1a/>", 1),
  ("<a><![CDATA[x</a>", 12),
  ("&amp;<a/>", 0),
  ("<a/>&#65;", 4),
  ("<!DOCTYPE a><!DOCTYPE b><a/>", 12),
  ("<!DOCTYPEa><a/>", 9),
  ("<a>\u{FFFE}</a>", 3),
  ("<a x=\"\u{FFFF}\"/>", 6),
  ("<!--\u{1}--><a/>", 4),
  ("<a><![CDATA[\u{1}]]></a>", 12),
  ("<?p \u{1}?><a/>", 4),
]

///|
test "整形式でないものは XmlError で断り、offset は誤りの字句を指す" {
  for c in malformed_cases {
    let (src, offset) = c
    assert_eq(error_offset(() => read_all(src)), Some(offset), msg=src)
  }
}

///|
test "parse は Reader の誤りをそのまま返し、BOM の分だけ offset をずらす" {
  assert_eq(error_offset(() => @xml.parse("<a></b>") |> ignore), Some(3))
  assert_eq(
    error_offset(() => @xml.parse("\u{FEFF}<a></b>") |> ignore),
    Some(4),
  )
}

///|
test "境界: 根の外の空白、xml で始まる処理命令、> だけの文字、タブと改行は通る" {
  let ok = [
    " \t\r\n<a/>\n", "<?xml-stylesheet href=\"x\"?><a/>", "<a>></a>", "<a>\t\n\r</a>",
    "<a>]]</a>", "<a>]></a>",
  ]
  for src in ok {
    assert_eq(@xml.parse(src).to_string(), src)
  }
}

///|
test "parse_bytes の offset はバイト位置" {
  // あ は UTF-8 で3バイト、UTF-16 で1つ
  let src = "<a>あ</b>"
  assert_eq(error_offset(() => @xml.parse(src) |> ignore), Some(4))
  assert_eq(
    error_offset(() => @xml.parse_bytes(@utf8.encode(src)) |> ignore),
    Some(6),
  )
  assert_eq(
    error_offset(() => @xml.parse_bytes(@utf8.encode(src, bom=true)) |> ignore),
    Some(9),
  )
}
