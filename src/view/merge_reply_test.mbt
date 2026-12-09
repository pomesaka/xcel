///|
test "MergeReply: 結合と解除の返事を同じ値に読み、どちらとも読めない返事は失敗にする" {
  let range = @core.Range::parse("B2:D4").unwrap()
  let cases : Array[@view.MergeReply] = [
    { version: 2, sheet: "S", change: Merged(range), changed: 0, },
    { version: 2, sheet: "S", change: Removed([range]), changed: 1, },
    { version: 2, sheet: "S", change: Removed([]), changed: 0, },
  ]
  for c in cases {
    assert_eq(@view.MergeReply::of_json(c.to_json()), Ok(c))
  }
  // (行, 返事)
  let bad : Array[(String, Json)] = [
    ("どちらも無い", { "version": 2, "sheet": "S", "changed": 0 }),
    (
      "両方ある",
      {
        "version": 2,
        "sheet": "S",
        "changed": 0,
        "merged": "B2:D4",
        "removed": [],
      },
    ),
    (
      "範囲が読めない",
      { "version": 2, "sheet": "S", "changed": 0, "merged": "?" },
    ),
  ]
  for c in bad {
    assert_true(@view.MergeReply::of_json(c.1) is Err(_), msg=c.0)
  }
}
