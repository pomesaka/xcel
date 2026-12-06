///|
test "link_move: 行き先のシートを大文字小文字を区別せずにタブから探す" {
  let names = ["Data", "空白 入り", "Calc"]
  let cases : Array[(String?, LinkMove)] = [
    (None, Here),
    (Some("data"), Here),
    (Some("Calc"), Open(2)),
    (Some("calc"), Open(2)),
    (Some("空白 入り"), Open(1)),
    (Some("Hidden"), Missing),
  ]
  for c in cases {
    assert_eq(link_move(names, "Data", c.0), c.1, msg=@debug.to_string(c.0))
  }
}

///|
test "google_label: /api/cell の google を、数式バーの右に出す文字にする" {
  let cases : Array[(Json?, String)] = [
    (
      Some({ "formula": Json::string("FOO(A1)") }),
      "Google の元の式: =FOO(A1)",
    ),
    (Some({ "array_part": true }), "Google の配列の結果の一部"),
    (None, ""),
  ]
  for c in cases {
    assert_eq(google_label(c.0), c.1)
  }
}
