///|
test "decode_utf8: 正しい列は BOM の有無と文字列を返す" {
  let cases : Array[(Bytes, Bool, String)] = [
    (b"abc", false, "abc"),
    (b"\xC3\xA9\xE3\x81\x82\xF0\x9F\x98\x80", false, "éあ😀"),
    (b"\xEF\xBB\xBF", true, ""),
    (b"\xEF\xBB\xBFa", true, "a"),
  ]
  for c in cases {
    let (bytes, bom, s) = c
    assert_eq(@xml.decode_utf8(bytes), (bom, s))
  }
}

///|
test "decode_utf8: 不正な列は XmlError" {
  let cases : Array[Bytes] = [
    b"\x80", b"\xE3\x81", b"\xC0\x80", b"\xED\xA0\x80", b"\xF4\x90\x80\x80",
  ]
  for bytes in cases {
    assert_true(
      error_offset(() => @xml.decode_utf8(bytes) |> ignore) is Some(_),
    )
  }
}

///|
test "decode_utf8 と parse_bytes: 不正な UTF-8 の offset は BOM を含めたバイト位置" {
  let bytes = b"\xEF\xBB\xBF<a>\x80</a>"
  assert_eq(error_offset(() => @xml.decode_utf8(bytes) |> ignore), Some(6))
  assert_eq(error_offset(() => @xml.parse_bytes(bytes) |> ignore), Some(6))
}
