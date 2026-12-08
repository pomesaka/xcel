///|
test "SuggestView::refresh: Esc の後は出さず、同じ一覧なら選んだ番号を残し、違えば先頭" {
  let prev : Suggest = { start: 1, names: ["ROUND", "ROW"], active: 1, }
  // (名前, 前, 今の候補, 期待)
  let cases : Array[(String, SuggestView, (Int32, Array[String])?, SuggestView)] = [
    (
      "同じ一覧なら選んだ番号を残す",
      Shown(prev),
      Some((1, ["ROUND", "ROW"])),
      Shown({ start: 1, names: ["ROUND", "ROW"], active: 1, }),
    ),
    (
      "一覧が変われば先頭",
      Shown(prev),
      Some((1, ["ROUND"])),
      Shown({ start: 1, names: ["ROUND"], active: 0, }),
    ),
    (
      "前が無ければ先頭",
      Off,
      Some((4, ["SUM"])),
      Shown({ start: 4, names: ["SUM"], active: 0, }),
    ),
    ("Esc の後は出さない", Hidden, Some((1, ["ROUND", "ROW"])), Hidden),
    ("候補が無ければ出さない", Shown(prev), None, Off),
  ]
  for c in cases {
    assert_eq(c.1.refresh(c.2), c.3, msg=c.0)
  }
}

///|
test "Suggest::step: ↑↓ で動き、端を越えたら反対の端へ回る" {
  let s = (active : Int32) => {
    let x : Suggest = { start: 1, names: ["A", "B", "C"], active, }
    x
  }
  // (選んでいる番号, 向き, 期待)
  let cases : Array[(Int32, Int32, Int32)] = [
    (0, 1, 1),
    (2, 1, 0),
    (1, -1, 0),
    (0, -1, 2),
  ]
  for c in cases {
    assert_eq(s(c.0).step(c.1).active, c.2, msg="\{c.0} \{c.1}")
  }
}
