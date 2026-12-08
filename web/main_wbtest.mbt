///|
test "SheetOpen::still: 控えを取った後に、開き直すか今のシートの名前が変わったら、同じ開き方でない" {
  // (控えの後に開き直した回数, 今のシートの名前, 同じ開き方か)
  let cases : Array[(Int32, String?, Bool)] = [
    (0, Some("S"), true),
    (1, Some("S"), false),
    (0, Some("T"), false),
    (0, None, false),
  ]
  for i, c in cases {
    let o = SheetOpen::new()
    let m = o.mark("S")
    o.seq += c.0
    assert_eq(o.still(m, c.1), c.2, msg="case \{i}")
  }
}
