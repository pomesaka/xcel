///|
test "Restored: サーバーが書いた restored を同じ値に読む" {
  let a1 = @core.CellRef::parse("A1").unwrap()
  let r : @view.Restored = {
    written: [
      (
        "S",
        {
          at: a1,
          before: Value(Empty),
          after: Value(Number(1)),
          style_before: None,
          style_after: None,
          before_kind: None,
        },
      ),
    ],
    skipped: [
      Cell(sheet="S", skip={ at: a1, now: Value(Number(4)), why: Changed, }),
      Cell(sheet="S", skip={
        at: a1,
        now: Value(Empty),
        why: Rejected(message="r"),
      }),
      Sheet(sheet="H", message="m"),
      Part(sheet=Some("S"), part="merges"),
      Part(sheet=None, part="names"),
      Formula(sheet="S", at=a1),
    ],
  }
  assert_eq(@view.Restored::of_json(r.to_json()), Ok(r))
}

///|
test "RestoreSkip::of_json: どの形にも当たらない項目は失敗にする" {
  // (行, 項目)
  let cases : Array[(String, Json)] = [
    ("空", {}),
    (
      "シートを書けなかったのに理由が無い",
      { "sheet": "S", "why": "invalid" },
    ),
    ("式の番地が読めない", { "sheet": "S", "at": "?" }),
  ]
  for c in cases {
    assert_true(@view.RestoreSkip::of_json(c.1) is Err(_), msg=c.0)
  }
}

///|
test "MoveReply と SortReply: 動かさなかった返事（undo が null）も読める" {
  let m : @view.MoveReply = {
    version: 3,
    sheet: "S",
    from: @core.Range::parse("A1:A2").unwrap(),
    to_sheet: "S",
    to: @core.Range::parse("A1:A2").unwrap(),
    changed: 0,
    restored: @view.Restored::empty(),
    comments_moved: [],
    circular: Json::null(),
    undo: None,
    layout: None,
  }
  assert_eq(@view.MoveReply::of_json(m.to_json()), Ok(m))
  let s : @view.SortReply = {
    version: 3,
    sheet: "S",
    range: @core.Range::parse("A1:B3").unwrap(),
    moved: 0,
    changed: 0,
    restored: @view.Restored::empty(),
    comments_moved: ["c1"],
    circular: Json::null(),
    undo: None,
    layout: Some({ version: 3, same: [0, 3], }),
  }
  assert_eq(@view.SortReply::of_json(s.to_json()), Ok(s))
  assert_true(@view.SortReply::of_json({ "version": 3 }) is Err(_))
}
