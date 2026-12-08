///|
test "note_json: メモは 1 件で日時を持たず、スレッドは返信を後ろに並べる" {
  let memo : @core.Note = Memo({ author: "x", at: None, text: "n", })
  assert_eq(@view.note_json(memo), {
    "kind": "memo",
    "entries": [{ "author": "x", "text": "n" }],
  })
  let thread : @core.Note = Thread([
    { author: "a", at: Some("t1"), text: "q", },
    { author: "b", at: Some("t2"), text: "r", },
  ])
  assert_eq(@view.note_json(thread), {
    "kind": "thread",
    "entries": [
      { "author": "a", "text": "q", "at": "t1" },
      { "author": "b", "text": "r", "at": "t2" },
    ],
  })
}

///|
test "notes_json: 範囲の中のメモだけを、ref を付けて並べる" {
  let s = @core.SheetDraft::new("S")
  let memo : @core.Note = Memo({ author: "x", at: None, text: "n", })
  s.set({ row: 0, col: 0, }, @core.Cell::new(Number(1.0), note=memo)).unwrap()
  s.set({ row: 4, col: 4, }, @core.Cell::new(Empty, note=memo)).unwrap()
  s.set({ row: 1, col: 0, }, @core.Cell::new(Number(2.0))).unwrap()
  let refs = (j : Json) => {
    guard j is Array(a) else { return [] }
    a.map(x => {
      match x {
        Object({ "ref": String(r), .. }) => r
        _ => ""
      }
    })
  }
  assert_eq(refs(@view.notes_json(s.sheet())), ["A1", "E5"])
  assert_eq(
    refs(
      @view.notes_json(s.sheet(), range=@core.Range::parse("A1:B2").unwrap()),
    ),
    ["A1"],
  )
}
