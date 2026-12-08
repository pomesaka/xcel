///|
test "percent_encode: keep の文字を残し、ほかは UTF-8 のバイトごとに逃がし、対の無いサロゲートは U+FFFD" {
  let lone = String::from_array([Int32::unsafe_to_char(0xD800)])
  let alnum = (c : Char) => c.is_ascii_alphabetic() || c.is_ascii_digit()
  // (値, 逃がした形)
  let cases : Array[(String, String)] = [
    ("aZ09", "aZ09"),
    ("a b/", "a%20b%2F"),
    ("é", "%C3%A9"),
    ("あ", "%E3%81%82"),
    ("😀", "%F0%9F%98%80"),
    ("a" + lone + "b", "a%EF%BF%BDb"),
    (String::from_array([Int32::unsafe_to_char(0xDC00)]), "%EF%BF%BD"),
  ]
  for c in cases {
    assert_eq(@core.percent_encode(c.0, alnum), c.1, msg=c.1)
  }
  // ASCII でない文字は、keep が真でも逃がす
  assert_eq(@core.percent_encode("aé", _ => true), "a%C3%A9")
}
