///|
test "note_to_show: 載せたセルのメモが届いていればそれ、無ければ打つ先のセルのメモ" {
  let sel : NoteAt = { at: rc(1, 2), note: Json::string("sel"), }
  let hover = Json::string("hover")
  // (名前, 打つ先のメモ, 載せたセル, 期待のセル)
  let cases : Array[(String, NoteAt?, (@core.CellRef, Json?)?, @core.CellRef?)] = [
    ("載せていない", Some(sel), None, Some(rc(1, 2))),
    (
      "載せたセルが届いた",
      Some(sel),
      Some((rc(2, 3), Some(hover))),
      Some(rc(2, 3)),
    ),
    (
      "載せたセルを取っている間は打つ先",
      Some(sel),
      Some((rc(2, 3), None)),
      Some(rc(1, 2)),
    ),
    ("どちらも無い", None, None, None),
    (
      "載せたセルだけ",
      None,
      Some((rc(3, 4), Some(hover))),
      Some(rc(3, 4)),
    ),
  ]
  for c in cases {
    assert_eq(note_to_show(c.1, c.2).map(n => n.at), c.3, msg=c.0)
  }
}

///|
test "merge_origin: 結合の中は左上のセル、外はそのセル" {
  let ms : Array[Merge] = [{ r0: 5, c0: 1, r1: 6, c1: 2, }]
  // (名前, セル, 期待)
  let cases : Array[(String, @core.CellRef, @core.CellRef)] = [
    ("左上", rc(5, 1), rc(5, 1)),
    ("結合の右下", rc(6, 2), rc(5, 1)),
    ("結合の右上", rc(5, 2), rc(5, 1)),
    ("結合の外", rc(7, 2), rc(7, 2)),
  ]
  for c in cases {
    assert_eq(merge_origin(ms, c.1), c.2, msg=c.0)
  }
}
