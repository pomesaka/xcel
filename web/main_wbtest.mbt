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

///|
test "SheetOpen::begin_reload と reload_landed: 今のシートの形だけを取り直し、待つ間に移るか取り直したら入れない" {
  // (名前, 取り直すシート, 頼んだときの今のシート, 頼んだ後に開き直した回数, 続けて取り直したか, 返事のときの今のシート, 入れるか)
  let cases : Array[(String, String, String, Int32, Bool, String, Bool?)] = [
    ("今のシート", "S", "S", 0, false, "S", Some(true)),
    (
      "送ったときのシートが今のシートでない",
      "S",
      "T",
      0,
      false,
      "T",
      None,
    ),
    ("待つ間に開き直した", "S", "S", 1, false, "S", Some(false)),
    ("待つ間に名前が変わった", "S", "S", 0, false, "S2", Some(false)),
    (
      "後からもう一度取り直した",
      "S",
      "S",
      0,
      true,
      "S",
      Some(false),
    ),
  ]
  for c in cases {
    let o = SheetOpen::new()
    let got = o
      .begin_reload(c.1, c.2)
      .map(m => {
        o.seq += c.3
        if c.4 {
          let _ = o.begin_reload(c.1, c.2)
        }
        o.reload_landed(m, c.5)
      })
    assert_eq(got, c.6, msg=c.0)
  }
}

///|
test "Tabs::open_failed: 開くのに失敗したら表示しているシートに戻し、そのシートの形を取り直せる" {
  // (名前, 表示しているシート, 失敗した後の今のシート)
  let cases : Array[(String, String?, String)] = [
    ("表示しているシートがある", Some("S"), "S"),
    ("最初に開くのに失敗した", None, ""),
  ]
  for c in cases {
    let t = Tabs::new()
    t.tab = "T"
    t.open_failed(c.1)
    assert_eq(t.tab, c.2, msg=c.0)
  }
  // 戻した後は、表示しているシートの形を取り直せる（戻さないと、開けなかったシートを今のシートとして断る）
  let t = Tabs::new()
  t.tab = "T"
  t.open_failed(Some("S"))
  assert_true(SheetOpen::new().begin_reload("S", t.tab) is Some(_))
}
