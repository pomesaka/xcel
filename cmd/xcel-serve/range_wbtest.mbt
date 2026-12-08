///|
test "range_reply: base の後に番地のずれる編集があれば 409、新しすぎれば 400、無ければ読む" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let zeta = s.book.sheet("Zeta").unwrap()
  let _ = parts_of(
    handle_rows(
      s,
      e,
      cs,
      (at, count) => Insert(axis=Rows, at~, count~, across=Whole),
      "{\"sheet\":\"zeta\",\"at\":0,\"count\":1}",
      writer=Agent,
    ),
    e,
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

///|
test "edge_reply: 読めない番地と向きは 400" {
  let s = write_state()
  let zeta = s.book.sheet("Zeta").unwrap()
  // (名前, at, dir)
  let cases : Array[(String, String, String)] = [
    ("at が無い", "", "down"),
    ("読めない番地", "A0", "down"),
    ("dir が無い", "A1", ""),
    ("大文字の向き", "A1", "Down"),
    ("知らない向き", "A1", "x"),
  ]
  for c in cases {
    let (status, j) = edge_reply(zeta, c.1, c.2)
    assert_eq(status, 400, msg=c.0)
    assert_true(j is Object(o) && o.get("error") is Some(String(_)), msg=c.0)
  }
}

///|
test "edge_reply: 保存していない書き込みを見て、値の端を返す" {
  let s = write_state()
  let e = Edits::new()
  let (status, _, _) = send(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A10\",\"value\":5}]}",
  )
  assert_eq(status, 200)
  let zeta = s.book.sheet("Zeta").unwrap()
  // B1 は A1 の右の式。A1 と A10 の間は空
  // (at, dir, 期待)
  let cases : Array[(String, String, String)] = [
    ("a1", "down", "A10"),
    ("A10", "up", "A1"),
    ("A10", "right", "XFD10"),
    ("B1", "left", "A1"),
  ]
  for c in cases {
    assert_eq(
      edge_reply(zeta, c.0, c.1),
      (200, { "at": c.2 }),
      msg="\{c.0} \{c.1}",
    )
  }
}

///|
test "fill_down_reply: 下へ埋める範囲か null。読めない範囲は 400" {
  let s = write_state()
  let e = Edits::new()
  let (status, _, _) = send(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A2\",\"value\":5},{\"at\":\"A3\",\"value\":6}]}",
  )
  assert_eq(status, 200)
  let zeta = s.book.sheet("Zeta").unwrap()
  // B1 は A1 の右の式、C1:C2 は配列数式。書いて保存していない A2:A3 も見る
  assert_eq(fill_down_reply(zeta, "b1"), (200, { "range": "B2:B3" }))
  assert_eq(fill_down_reply(zeta, "F1"), (200, { "range": Json::null() }))
  let (status, j) = fill_down_reply(zeta, "A0")
  assert_eq(status, 400)
  assert_true(j is Object(o) && o.get("error") is Some(String(_)))
}
