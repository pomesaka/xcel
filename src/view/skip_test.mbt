///|
test "CellSkip: サーバーが書いた形と同じ JSON を書き、同じ値に読み戻す" {
  let a1 = @core.CellRef::parse("A1").unwrap()
  let now = @view.Entry::Value(Number(3))
  // (行, 理由, JSON)
  let cases : Array[(String, @view.SkipReason, Json)] = [
    (
      "ほかで変わった",
      Changed,
      { "at": "A1", "why": "changed", "now": { "value": 3 } },
    ),
    (
      "書式が変わった",
      StyleChanged(style_now=4),
      { "at": "A1", "why": "changed", "now": { "value": 3 }, "style_now": 4 },
    ),
    (
      "結合の中",
      Merged(merge=@core.Range::parse("A1:B2").unwrap()),
      { "at": "A1", "why": "merged", "now": { "value": 3 }, "merge": "A1:B2" },
    ),
    (
      "配列数式の範囲",
      InArray(owner=@core.CellRef::parse("C3").unwrap()),
      { "at": "A1", "why": "array", "now": { "value": 3 }, "owner": "C3" },
    ),
    (
      "断った",
      Rejected(message="m"),
      { "at": "A1", "why": "invalid", "now": { "value": 3 }, "message": "m" },
    ),
  ]
  for c in cases {
    let s : @view.CellSkip = { at: a1, now, why: c.1, }
    assert_eq(s.to_json(), c.2, msg=c.0)
    assert_eq(@view.CellSkip::of_json(c.2), Ok(s), msg=c.0)
  }
}

///|
test "StyleSkip: 書式の番号を now に書き、読み戻す" {
  let s : @view.StyleSkip = {
    at: @core.CellRef::parse("B2").unwrap(),
    style_now: 5,
  }
  let j : Json = { "at": "B2", "why": "changed", "now": 5 }
  assert_eq(s.to_json(), j)
  assert_eq(@view.StyleSkip::of_json(j), Ok(s))
}

///|
test "CellSkip::of_json: 読めない項目は失敗にする" {
  // (行, 項目)
  let cases : Array[(String, Json)] = [
    ("知らない理由", { "at": "A1", "why": "x", "now": {} }),
    ("番地でない", { "at": "?", "why": "changed", "now": {} }),
    (
      "style_now が番号でない",
      { "at": "A1", "why": "changed", "now": { "value": 1 }, "style_now": "x" },
    ),
    (
      "書式の番号を中身として読まない",
      { "at": "A1", "why": "changed", "now": 5 },
    ),
    (
      "結合の範囲が無い",
      { "at": "A1", "why": "merged", "now": { "value": 1 } },
    ),
  ]
  for c in cases {
    assert_true(@view.CellSkip::of_json(c.1) is Err(_), msg=c.0)
  }
}

///|
test "StyleSkip::of_json: changed でない理由は書式の skipped として読まない" {
  assert_true(
    @view.StyleSkip::of_json({ "at": "B2", "why": "merged", "now": 5 })
    is Err(_),
  )
}
