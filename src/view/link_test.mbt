///|
test "link_target: http、https、mailto とブックの中の番地だけを開く" {
  let r = (s : String) => @core.Range::parse(s).unwrap()
  let cases : Array[(String, @view.LinkTarget)] = [
    ("https://example.com/a?b=1", Web("https://example.com/a?b=1")),
    ("http://example.com", Web("http://example.com")),
    ("HTTPS://EXAMPLE.COM", Web("HTTPS://EXAMPLE.COM")),
    ("mailto:a@example.com", Web("mailto:a@example.com")),
    ("#Sheet2!B3", InBook(sheet=Some("Sheet2"), range=r("B3"))),
    (
      "#'My ''Sheet'''!$a$1:c4",
      InBook(sheet=Some("My 'Sheet'"), range=r("A1:C4")),
    ),
    ("#'a!b'!C1", InBook(sheet=Some("a!b"), range=r("C1"))),
    ("#D5", InBook(sheet=None, range=r("D5"))),
  ]
  for c in cases {
    assert_eq(@view.link_target(c.0), c.1, msg=c.0)
  }
  // 開かない行き先は、理由を付けて断る
  let refused = [
    "javascript:alert(1)", "file:///etc/passwd", "ftp://example.com", "data:text/html,x",
    "report.xlsx", "C:\\a\\b.xlsx", "", "#Total", "#!A1", "#Sheet2!", "[Book.xlsx]Sheet1!A1",
  ]
  for s in refused {
    assert_true(@view.link_target(s) is Refused(_), msg=s)
  }
}
