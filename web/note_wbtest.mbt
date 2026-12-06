///|
test "note_to_show: 載せたセルのメモが届いていればそれ、無ければ打つ先のセルのメモ" {
  let sel : NoteAt = { at: (1, 1), note: Json::string("sel"), }
  let hover = Json::string("hover")
  // (名前, 打つ先のメモ, 載せたセル, 期待のセル)
  let cases : Array[
    (String, NoteAt?, ((Int32, Int32), Json?)?, (Int32, Int32)?),
  ] = [
    ("載せていない", Some(sel), None, Some((1, 1))),
    (
      "載せたセルが届いた",
      Some(sel),
      Some(((2, 2), Some(hover))),
      Some((2, 2)),
    ),
    (
      "載せたセルを取っている間は打つ先",
      Some(sel),
      Some(((2, 2), None)),
      Some((1, 1)),
    ),
    ("どちらも無い", None, None, None),
    ("載せたセルだけ", None, Some(((3, 3), Some(hover))), Some((3, 3))),
  ]
  for c in cases {
    assert_eq(note_to_show(c.1, c.2).map(n => n.at), c.3, msg=c.0)
  }
}
