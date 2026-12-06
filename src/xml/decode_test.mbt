///|
test "strip_bom: 先頭の UTF-8 の BOM だけを外す" {
  let cases : Array[(Bytes, Bool, Bytes)] = [
    (b"abc", false, b"abc"),
    (b"\xEF\xBB\xBF", true, b""),
    (b"\xEF\xBB\xBFa", true, b"a"),
    (b"\xEF\xBB", false, b"\xEF\xBB"),
  ]
  for c in cases {
    let (bytes, bom, rest) = c
    let (got_bom, got) = @xml.strip_bom(bytes)
    assert_eq((got_bom, got.to_owned()), (bom, rest))
  }
}

///|
test "parse_bytes: 正しい UTF-8 の文字は、文字データと名前と属性で読める" {
  let src = "<éあ😀 x=\"éあ😀\">éあ😀<!--éあ😀--></éあ😀>"
  let root = @xml.parse_bytes(@utf8.encode(src)).root()
  assert_eq(root.name, "éあ😀")
  assert_eq(root.attr("x"), Some("éあ😀"))
  assert_eq(root.text(), "éあ😀")
}

///|
test "parse_bytes: 不正な UTF-8 は、どの部分にあっても XmlError で、offset はその位置" {
  let bad : Array[Bytes] = [
    b"\x80", b"\xE3\x81", b"\xC0\x80", b"\xED\xA0\x80", b"\xF4\x90\x80\x80",
  ]
  for b in bad {
    // 文字データ、属性の値、名前、コメント、CDATA の中に入れる
    let docs : Array[(Bytes, Bytes)] = [
      (b"<a>", b"</a>"),
      (b"<a x=\"", b"\"/>"),
      (b"<a", b"/>"),
      (b"<a><!--", b"--></a>"),
      (b"<a><![CDATA[", b"]]></a>"),
    ]
    for d in docs {
      let buf = Buffer()
      buf.write_bytesview(d.0)
      buf.write_bytesview(b)
      buf.write_bytesview(d.1)
      let bytes = buf.to_bytes()
      let at = error_offset(() => @xml.parse_bytes(bytes) |> ignore)
      assert_true(at is Some(_), msg="\{bytes}")
      // 名前の中の不正な列は、名前の終わりで止まり、次の字句の誤りとして見つかる
      if d.0 != b"<a" {
        assert_eq(at, Some(d.0.length()), msg="\{bytes}")
      }
    }
  }
}

///|
test "parse_bytes: 不正な UTF-8 の offset は BOM を含めたバイト位置" {
  let bytes = b"\xEF\xBB\xBF<a>\x80</a>"
  assert_eq(error_offset(() => @xml.parse_bytes(bytes) |> ignore), Some(6))
}
