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

///|
test "link_target: ブックのフォルダからの相対パスで、拡張子が .md か .html のものは File" {
  let cases : Array[(String, @view.LinkTarget)] = [
    ("notes/x/y.md", File("notes/x/y.md", fragment=None)),
    ("a.MD", File("a.MD", fragment=None)),
    ("doc/index.html", File("doc/index.html", fragment=None)),
    ("doc/old.htm", File("doc/old.htm", fragment=None)),
    // %xx は戻してから決める
    ("notes/%E3%83%A1%E3%83%A2.md", File("notes/メモ.md", fragment=None)),
    ("notes/a%20b.md", File("notes/a b.md", fragment=None)),
    // URL の path なので + は空白にしない
    ("notes/C++.md", File("notes/C++.md", fragment=None)),
    // 部品の Target と location の両方を持つ行き先。# の後ろは HTML の中の場所で、%23 はファイル名の #
    ("page.html#frag", File("page.html", fragment=Some("frag"))),
    ("a%23b.html#x#y", File("a#b.html", fragment=Some("x#y"))),
  ]
  for c in cases {
    assert_eq(@view.link_target(c.0), c.1, msg=c.0)
  }
  // ブックのフォルダの外を指すか、隠しファイルか、拡張子の違うものは断る
  let outside = [
    "../up.md", "notes/../../up.md", "/etc/x.md", "\\\\host\\x.md", "notes\\x.md",
    "notes/%2e%2e/%2e%2e/x.md", "./x.md", "notes//x.md", ".hidden/x.md", "notes/.x.md",
    "a%00.md", "a%0A.md",
  ]
  for s in outside {
    assert_true(@view.link_target(s) is Refused(_), msg=s)
  }
  guard @view.link_target("../up.md") is Refused(why) else { fail("開いた") }
  assert_true(
    why.contains("ブックのフォルダの外は開けない"),
    msg=why,
  )
  for s in ["notes/x.txt", "x.md.exe", "x.xlsx"] {
    assert_true(@view.link_target(s) is Refused(_), msg=s)
  }
}

///|
test "text_link: 値の文字の全体が http か https の URL か、開けるファイルの相対パスのときだけリンクにする" {
  let cases : Array[(String, String?)] = [
    ("https://example.com/a", Some("https://example.com/a")),
    ("  http://example.com  ", Some("http://example.com")),
    ("notes/x.md", Some("notes/x.md")),
    // 文中の URL、mailto、ブックの中、開けないものは拾わない
    ("see https://example.com", None),
    ("https://example.com/a b", None),
    ("mailto:a@example.com", None),
    ("#Sheet2!A1", None),
    ("../x.md", None),
    ("javascript:alert(1)", None),
    ("hello", None),
    ("", None),
  ]
  for c in cases {
    assert_eq(@view.text_link(c.0), c.1, msg=c.0)
  }
}

///|
test "cell_link: HYPERLINK の式、ハイパーリンクの部品、値の文字の順に最初のもの" {
  let cases : Array[(String?, String?, String?, String?)] = [
    (Some("#A1"), Some("https://p"), Some("https://t"), Some("#A1")),
    (None, Some("https://p"), Some("https://t"), Some("https://p")),
    (None, None, Some("https://t"), Some("https://t")),
    (None, None, Some("plain"), None),
    (None, None, None, None),
  ]
  for c in cases {
    assert_eq(
      @view.cell_link(formula=c.0, part=c.1, text=c.2),
      c.3,
      msg=[c.0, c.1, c.2].map(x => x.unwrap_or("-")).join(" "),
    )
  }
}

///|
test "file_url: File のパスを、区画ごとに %xx に逃がした /files/ の path にし、link_target で同じパスに戻る" {
  for
    path in [
      "notes/x/y.md", "notes/メモ 1.md", "a#b?c.html", "100%.md", "C++.md",
    ] {
    let url = @view.file_url(path)
    assert_true(url.has_prefix("/files/"), msg=url)
    assert_false(
      url.contains(" ") || url.contains("#") || url.contains("?"),
      msg=url,
    )
    assert_eq(
      @view.link_target(url[7:].to_owned()),
      File(path, fragment=None),
      msg=url,
    )
  }
}

///|
test "file_url: fragment は # の後ろにそのまま付ける" {
  assert_eq(
    @view.file_url("doc/a b.html", fragment="sec-1"),
    "/files/doc/a%20b.html#sec-1",
  )
  assert_eq(@view.file_url("doc/a.html"), "/files/doc/a.html")
}

///|
test "file_path_refusal: 隠しファイルは、フォルダの外と別の文で断る" {
  let why = @view.file_path_refusal("notes/.x.md").unwrap()
  assert_true(why.has_prefix(". で始まる名前（.x.md）"), msg=why)
  let why = @view.file_path_refusal("notes/../x.md").unwrap()
  assert_true(why.has_prefix("ブックのフォルダの外"), msg=why)
}
