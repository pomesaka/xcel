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
    assert_eq(@url.percent_encode(c.0, alnum), c.1, msg=c.1)
  }
  // ASCII でない文字は、keep が真でも逃がす
  assert_eq(@url.percent_encode("aé", _ => true), "a%C3%A9")
}

///|
test "percent_decode: + と % を残さない keep で逃がした値を、同じ値に戻す" {
  // 画面とサーバーの取り決め（Route::url の逃がし方）は src/view の route_test が確かめる
  let alnum = (c : Char) => c.is_ascii_alphabetic() || c.is_ascii_digit()
  let v = "a+b 50% /あ😀"
  assert_eq(@url.percent_decode(@url.percent_encode(v, alnum)), v)
}

///|
test "percent_decode: ほかの道具の書き方（+ の空白、小文字の 16 進）も戻し、%xx の形でない % は残す" {
  // (逃がした形, 戻した値)
  let cases : Array[(String, String)] = [
    ("a+b", "a b"),
    ("%e3%81%82", "あ"),
    ("50%", "50%"),
    ("%zz", "%zz"),
    ("%4", "%4"),
    ("%41", "A"),
    ("%FF", "\u{FFFD}"),
    ("%EF%BF%BD", "\u{FFFD}"),
    // % の後が 16 進でなければ、% だけを残して次の文字から読む
    ("%%41", "%A"),
  ]
  for c in cases {
    assert_eq(@url.percent_decode(c.0), c.1, msg=c.0)
  }
}

///|
test "percent_decode: form を偽にすると + を空白にしない（URL の path の読み方）" {
  assert_eq(@url.percent_decode("C++%20x.md", form=false), "C++ x.md")
  assert_eq(@url.percent_decode("C++%20x.md"), "C   x.md")
}
