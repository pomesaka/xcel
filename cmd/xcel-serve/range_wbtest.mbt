///|
test "range_reply: base の後に番地のずれる編集があれば 409、新しすぎれば 400、無ければ読む" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let zeta = s.book.sheet("Zeta").unwrap()
  let _ = handle_rows(
    s,
    e,
    cs,
    (at, count) => Insert(axis=Rows, at~, count~),
    "{\"sheet\":\"zeta\",\"at\":0,\"count\":1}",
  )
  // (名前, base, 状態)
  let cases : Array[(String, String, Int32)] = [
    ("base が無い", "", 200),
    ("挿入の後に読んだ", "1", 200),
    ("挿入の前に読んだ", "0", 409),
    ("今の版より新しい", "2", 400),
    ("数でない", "x", 400),
    ("負の数", "-1", 400),
  ]
  for c in cases {
    assert_eq(range_reply(s, e, zeta, "A1:B2", c.1).0, c.2, msg=c.0)
  }
}

///|
test "region_reply: 番地から値の続く範囲と見出しの推しを返し、読めない番地は 400" {
  let s = write_state()
  let zeta = s.book.sheet("Zeta").unwrap()
  let (status, j) = region_reply(zeta, "a1")
  assert_eq(status, 200)
  assert_eq(j.stringify().contains("\"range\":\"A1:"), true)
  assert_eq(region_reply(zeta, "").0, 400)
  assert_eq(region_reply(zeta, "A0").0, 400)
}
