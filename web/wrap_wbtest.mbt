///|
test "wrap_lines: 改行で段に分け、幅に収まるだけを 1 行にする" {
  // 1 文字を幅 1 として測る
  let measure = fn(s : String) { s.length().to_double() }
  // (名前, 文字, 幅, 期待する行)
  let cases : Array[(String, String, Double, Array[String])] = [
    ("収まれば 1 行", "abc", 5.0, ["abc"]),
    ("改行で分ける", "ab\ncd", 5.0, ["ab", "cd"]),
    ("空の段も 1 行", "a\n\nb", 5.0, ["a", "", "b"]),
    ("空の文字は空の 1 行", "", 5.0, [""]),
    (
      "空白の無い文は文字の境で分ける",
      "あいうえおか",
      2.0,
      ["あい", "うえ", "おか"],
    ),
    ("空白の後ろで分ける", "ab cd", 4.0, ["ab ", "cd"]),
    ("最後の空白で分ける", "a b cd e", 5.0, ["a b ", "cd e"]),
    (
      "空白の無い長い語は文字で分ける",
      "abcdef gh",
      3.0,
      ["abc", "def", " gh"],
    ),
    ("1 文字が幅を超えても 1 行に 1 文字", "ab", 0.5, ["a", "b"]),
  ]
  for c in cases {
    assert_eq(wrap_lines(c.1, c.2, measure), c.3, msg=c.0)
  }
}
