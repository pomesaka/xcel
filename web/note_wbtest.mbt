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

///|
test "merge_origin: 結合の中は左上のセル、外はそのセル" {
  let ms : Array[Merge] = [{ r0: 5, c0: 1, r1: 6, c1: 2, }]
  // (名前, セル, 期待)
  let cases : Array[(String, (Int32, Int32), (Int32, Int32))] = [
    ("左上", (5, 1), (5, 1)),
    ("結合の右下", (6, 2), (5, 1)),
    ("結合の右上", (5, 2), (5, 1)),
    ("結合の外", (7, 2), (7, 2)),
  ]
  for c in cases {
    assert_eq(merge_origin(ms, c.1.0, c.1.1), c.2, msg=c.0)
  }
}
