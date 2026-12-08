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
test "cell_skips_of_reply: 欄が無ければ空、読めない返事は空でなく失敗にする" {
  // (行, 返事, 読めるか, 件数)
  let cases : Array[(String, Json, Bool, Int32)] = [
    ("欄が無い", { "version": 1 }, true, 0),
    ("空", { "skipped": [] }, true, 0),
    (
      "1 件",
      {
        "skipped": [{ "at": "A1", "why": "changed", "now": { "value": null } }],
      },
      true,
      1,
    ),
    ("返事でない", Json::null(), false, 0),
    ("並びでない", { "skipped": {} }, false, 0),
    (
      "知らない理由",
      { "skipped": [{ "at": "A1", "why": "x", "now": {} }] },
      false,
      0,
    ),
    (
      "番地でない",
      { "skipped": [{ "at": "?", "why": "changed", "now": {} }] },
      false,
      0,
    ),
    (
      "style_now が番号でない",
      {
        "skipped": [
          {
            "at": "A1",
            "why": "changed",
            "now": { "value": 1 },
            "style_now": "x",
          },
        ],
      },
      false,
      0,
    ),
    (
      "書式の番号を中身として読まない",
      { "skipped": [{ "at": "A1", "why": "changed", "now": 5 }] },
      false,
      0,
    ),
  ]
  for c in cases {
    match @view.cell_skips_of_reply(c.1) {
      Ok(list) => {
        assert_true(c.2, msg=c.0)
        assert_eq(list.length(), c.3, msg=c.0)
      }
      Err(_) => assert_false(c.2, msg=c.0)
    }
  }
}

///|
test "StyleSkip::of_json: changed でない理由は書式の skipped として読まない" {
  assert_true(
    @view.StyleSkip::of_json({ "at": "B2", "why": "merged", "now": 5 })
    is Err(_),
  )
}
