///|
test "SheetOpen::still: 控えを取った後に、開き直すか今のシートの名前が変わったら、同じ開き方でない" {
  // (名前, 控えの後に開き直した回数, 今のシートの名前, 同じ開き方か)
  let cases : Array[(String, Int32, String?, Bool)] = [
    ("そのまま", 0, Some("S"), true),
    ("開き直した", 1, Some("S"), false),
    ("名前が変わった", 0, Some("T"), false),
    ("シートが無い", 0, None, false),
  ]
  for c in cases {
    let o = SheetOpen::new()
    let m = o.mark("S")
    o.seq += c.1
    assert_eq(o.still(m, c.2), c.3, msg=c.0)
  }
}
