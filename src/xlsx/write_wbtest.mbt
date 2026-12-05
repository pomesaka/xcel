///|
test "encode_xstring は decode_xstring で元に戻る" {
  let cases : Array[(String, String, String)] = [
    ("逃がす文字が無い", "abc", "abc"),
    ("制御文字", "a\u{1}b", "a_x0001_b"),
    ("タブと改行は残す", "a\tb\nc", "a\tb\nc"),
    ("文字としての _xHHHH_", "_x0041_", "_x005F_x0041_"),
    ("末尾で 1 文字足りない", "_x004", "_x004"),
    ("16 進でない", "_x00G1_", "_x00G1_"),
  ]
  for c in cases {
    assert_eq(encode_xstring(c.1), c.2, msg=c.0)
    assert_eq(decode_xstring(c.2), c.1, msg=c.0)
  }
}

///|
test "number_text" {
  let cases : Array[(Double, String)] = [
    (1.0, "1"),
    (-0.0, "0"),
    (0.1, "0.1"),
    (999999999999999.0, "999999999999999"),
    (1.0e15, "1000000000000000"),
    (-1.0e-7, "-1e-7"),
  ]
  for c in cases {
    assert_eq(number_text("p", { row: 0, col: 0, }, c.0), c.1, msg=c.1)
  }
  let bad = Some(number_text("p", { row: 0, col: 0, }, 0.0 / 0.0)) catch {
    _ => None
  }
  assert_eq(bad, None)
}

///|
test "open_close と as_empty" {
  assert_eq(open_close("<x:row r=\"1\"/>"), ("<x:row r=\"1\">", "</x:row>"))
  assert_eq(open_close("<row r=\"1\" />"), ("<row r=\"1\">", "</row>"))
  assert_eq(open_close("<sheetData>"), ("<sheetData>", "</sheetData>"))
  assert_eq(as_empty("<c r=\"A1\" s=\"1\">"), "<c r=\"A1\" s=\"1\"/>")
  assert_eq(as_empty("<c r=\"A1\"/>"), "<c r=\"A1\"/>")
}
