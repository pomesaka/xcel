///|
test "is_marker: 開き括弧、番号（数字 1〜2 字か丸の付いた数字 1 字）、閉じ括弧、点の順の形で、4 字までの図形の文字" {
  let cases : Array[(String, Bool)] = [
    ("2", true),
    ("12", true),
    (" 8\n", true),
    ("(3)", true),
    ("10.", true),
    ("（１）", true),
    ("⑤", true),
    ("⑳", true),
    ("❶", true),
    ("123", false),
    ("(12).", false),
    ("①②", false),
    ("1①", false),
    ("A", false),
    ("DB", false),
    ("2a", false),
    ("()", false),
    ("", false),
    ("ステップ1", false),
    // 4 字の境、全角の点、閉じ括弧だけ、括弧の片方、点が中や前にある文字、括弧で囲んだ丸数字
    ("(12)", true),
    ("１．", true),
    ("3)", true),
    ("(3", false),
    ("1.2", false),
    ("１.５", false),
    (".3", false),
    ("(3).", true),
    ("(①)", true),
    // 丸数字の各範囲の端
    ("①", true),
    ("㉑", true),
    ("㉟", true),
    ("㊱", true),
    ("㊿", true),
    ("❿", true),
    ("➀", true),
    ("➓", true),
    // 範囲のすぐ外（⑳の次、㉟と㊱の間、➓の次）と、範囲に入れていない⓪
    ("⑴", false),
    ("㊀", false),
    ("➔", false),
    ("⓪", false),
    (".", false),
    ("  ", false),
    ("1 2", false),
  ]
  for c in cases {
    assert_eq(
      is_marker(
        Shape(geom=Some("ellipse"), text=c.0, fill=None, line=None, media=None),
      ),
      c.1,
      msg=c.0,
    )
  }
  // 図形でなければ番号と見ない
  assert_eq(is_marker(Picture(media=None)), false)
}
