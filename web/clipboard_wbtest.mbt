///|
test "tsv_of と parse_tsv: Excel の囲み方で書き、読み戻すと同じ行になる" {
  // (名前, 行, タブ区切り)
  let cases : Array[(String, Array[Array[String]], String)] = [
    ("1 つのセル", [["a"]], "a\r\n"),
    ("2 行 2 列", [["1", "2"], ["x", ""]], "1\t2\r\nx\t\r\n"),
    ("タブと改行を含む", [["a\tb", "c\nd"]], "\"a\tb\"\t\"c\nd\"\r\n"),
    ("\" を含む", [["say \"hi\""]], "\"say \"\"hi\"\"\"\r\n"),
  ]
  for c in cases {
    assert_eq(tsv_of(c.1), c.2, msg=c.0)
    assert_eq(parse_tsv(c.2), c.1, msg=c.0)
  }
}

///|
test "parse_tsv: ほかのアプリの書き方も読む" {
  // (名前, 文字, 行)
  let cases : Array[(String, String, Array[Array[String]])] = [
    ("最後の改行が無い", "a\tb", [["a", "b"]]),
    ("LF だけの改行", "a\nb\n", [["a"], ["b"]]),
    ("空の行を挟む", "a\r\n\r\nb", [["a"], [""], ["b"]]),
    ("空の文字", "", []),
    ("途中の \" はそのまま", "5\"\t6", [["5\"", "6"]]),
  ]
  for c in cases {
    assert_eq(parse_tsv(c.1), c.2, msg=c.0)
  }
}

///|
test "html_of: data-xcel に元の場所を入れ、clip_of_json で読み戻せる" {
  let clip : Clip = {
    path: "/b/book.xlsx",
    sheet: "S \"1\"",
    range: { r0: 1, c0: 0, r1: 2, c1: 1, },
    cut: true,
    id: 3,
    client: "",
    version: Some(7),
  }
  let html = html_of([["<a>", "&"]], Some(clip))
  assert_true(html.contains("<td>&lt;a&gt;</td><td>&amp;</td>"))
  assert_true(!html.contains("\"S \"1\"\""))
  assert_eq(clip_of_json(clip.to_json()), Some(clip))
  // 版の無い古い data-xcel は、版を確かめずに読む
  let old = { ..clip, version: None, }
  assert_eq(clip_of_json(old.to_json()), Some(old))
  assert_eq(clip_of_json(@json.parse("{\"xcel\":2}")), None)
  assert_true(!html_of([["a"]], None).contains("data-xcel"))
}

///|
test "paste_area: 選んだ範囲が中身の整数倍なら敷き詰め、違えば左上から中身の大きさ" {
  // (名前, 中身の行, 列, 選んだ範囲, 期待)
  let cases : Array[(String, Int32, Int32, Merge, Merge)] = [
    (
      "1 セルを範囲に",
      1,
      1,
      { r0: 2, c0: 2, r1: 4, c1: 3, },
      { r0: 2, c0: 2, r1: 4, c1: 3, },
    ),
    (
      "2x1 を 4x2 に",
      2,
      1,
      { r0: 0, c0: 0, r1: 3, c1: 1, },
      { r0: 0, c0: 0, r1: 3, c1: 1, },
    ),
    (
      "2x2 を 1 セルに",
      2,
      2,
      { r0: 5, c0: 1, r1: 5, c1: 1, },
      { r0: 5, c0: 1, r1: 6, c1: 2, },
    ),
    (
      "2x2 を 3x2 に（倍でない）",
      2,
      2,
      { r0: 0, c0: 0, r1: 2, c1: 1, },
      { r0: 0, c0: 0, r1: 1, c1: 1, },
    ),
  ]
  for c in cases {
    assert_eq(paste_area(c.1, c.2, c.3), c.4, msg=c.0)
  }
}

///|
test "paste_writes: 式は貼った位置へずらし、書式は同じブックのときだけ写す" {
  let src : PasteSource = {
    origin: rc(0, 0),
    rows: [
      [Cell(Formula("A2+$B$1"), 7), Cell(Value(Number(1.0)), 0)],
      [Cell(Formula("SUM(A1:A1)"), 3), Cell(Value(Text("x")), 2)],
    ],
    styles: true,
    shift: true,
  }
  let w = paste_writes(
    src,
    { r0: 2, c0: 1, r1: 3, c1: 2, },
    Date1900,
    today=None,
  )
  assert_eq(w.map(x => (x.at.to_a1(), x.entry, x.style)), [
    ("B3", Formula("B4+$B$1"), Some(Set(7))),
    ("C3", Value(Number(1.0)), Some(Set(0))),
    ("B4", Formula("SUM(B3:B3)"), Some(Set(3))),
    ("C4", Value(Text("x")), Some(Set(2))),
  ])
  // 別のブック（styles が偽）は書式を当てない。上へずらしてシートの外へ出た参照は #REF!
  let w = paste_writes(
    { ..src, origin: rc(5, 0), styles: false, },
    { r0: 0, c0: 0, r1: 0, c1: 0, },
    Date1900,
    today=None,
  )
  assert_eq(w.map(x => (x.entry, x.style)), [(Formula("#REF!+$B$1"), None)])
  // 切り取り（shift が偽）は式をずらさない
  let w = paste_writes(
    { ..src, shift: false, },
    { r0: 2, c0: 1, r1: 2, c1: 1, },
    Date1900,
    today=None,
  )
  assert_eq(w.map(x => x.entry), [Formula("A2+$B$1")])
}

///|
test "paste_writes: タブ区切りは打ったときと同じに読み、欠けたセルは空にする" {
  let src : PasteSource = {
    origin: rc(0, 0),
    rows: [[Typed("12"), Typed("=A1*2")], [Typed("abc")]],
    styles: false,
    shift: false,
  }
  let w = paste_writes(
    src,
    { r0: 0, c0: 0, r1: 1, c1: 1, },
    Date1900,
    today=None,
  )
  assert_eq(w.map(x => (x.at.to_a1(), x.entry)), [
    ("A1", Value(Number(12.0))),
    ("B1", Formula("A1*2")),
    ("A2", Value(Text("abc"))),
    ("B2", Value(Empty)),
  ])
}

///|
test "paste_kind: 同じブックは読み直して写し、切り取りはこの画面のまだ貼っていない範囲だけ" {
  let clip = (path : String, cut : Bool, id : Int32, client : String) => {
    let c : Clip = {
      path,
      sheet: "S",
      range: { r0: 0, c0: 0, r1: 0, c1: 0, },
      cut,
      id,
      client,
      version: None,
    }
    c
  }
  // (名前, 貼る中身, 開いているファイル, この画面の範囲, 期待)
  let cases : Array[(String, Clip?, String, Clip?, String)] = [
    ("data-xcel が無い", None, "/b.xlsx", None, "text"),
    (
      "別のブック",
      Some(clip("/a.xlsx", false, 1, "me")),
      "/b.xlsx",
      None,
      "text",
    ),
    (
      "別の画面の同じブックのコピー",
      Some(clip("/b.xlsx", false, 1, "other")),
      "/b.xlsx",
      None,
      "book",
    ),
    (
      "古い data-xcel（client が無い）",
      Some(clip("/b.xlsx", false, 1, "")),
      "/b.xlsx",
      None,
      "book",
    ),
    (
      "この画面のコピーの点線が残っている",
      Some(clip("/b.xlsx", false, 1, "me")),
      "/b.xlsx",
      Some(clip("/b.xlsx", false, 1, "me")),
      "book",
    ),
    (
      "この画面のコピーで、点線を捨てた後（行が足された）",
      Some(clip("/b.xlsx", false, 1, "me")),
      "/b.xlsx",
      None,
      "text",
    ),
    (
      "この画面で切り取ったまま",
      Some(clip("/b.xlsx", true, 2, "me")),
      "/b.xlsx",
      Some(clip("/b.xlsx", true, 2, "me")),
      "book",
    ),
    (
      "切り取りを貼った後",
      Some(clip("/b.xlsx", true, 2, "me")),
      "/b.xlsx",
      None,
      "refuse",
    ),
    (
      "別の画面で切り取った",
      Some(clip("/b.xlsx", true, 2, "me")),
      "/b.xlsx",
      Some(clip("/b.xlsx", false, 3, "me")),
      "refuse",
    ),
    ("--demo どうし", Some(clip("", false, 1, "me")), "", None, "text"),
  ]
  for c in cases {
    let got = match paste_kind(c.1, c.2, c.3, "me") {
      FromBook(_) => "book"
      FromText => "text"
      Refuse(_) => "refuse"
    }
    assert_eq(got, c.4, msg=c.0)
  }
}

///|
test "paste_refusal: シートの端、上限、結合の一部で断る" {
  let merges : Array[Merge] = [{ r0: 10, c0: 0, r1: 11, c1: 1, }]
  // (名前, 範囲, 元のセルの数, 断るか)
  let cases : Array[(String, Merge, Int64, Bool)] = [
    ("ふつう", { r0: 0, c0: 0, r1: 1, c1: 1, }, 0L, false),
    ("結合を全部含む", { r0: 10, c0: 0, r1: 12, c1: 2, }, 0L, false),
    ("結合の一部", { r0: 11, c0: 1, r1: 12, c1: 2, }, 0L, true),
    (
      "シートの端を越える",
      { r0: @core.MAX_ROWS - 1, c0: 0, r1: @core.MAX_ROWS, c1: 0, },
      0L,
      true,
    ),
    ("上限ちょうど", { r0: 0, c0: 5, r1: 65535, c1: 5, }, 0L, false),
    ("上限を 1 つ越える", { r0: 0, c0: 5, r1: 65536, c1: 5, }, 1L, true),
  ]
  for c in cases {
    assert_eq(paste_refusal(c.1, c.2, merges) is Some(_), c.3, msg=c.0)
  }
}

///|
test "paste_refusal: 上限を越えた理由で直し方を出し分ける" {
  let area : Merge = { r0: 0, c0: 0, r1: 65536, c1: 0, }
  // (名前, 元のセルの数, 文に含む)
  let cases : Array[(String, Int64, String)] = [
    ("1 セルを敷き詰めた", 1L, "貼る範囲を小さく選び直す"),
    ("元が大きい", 65537L, "範囲を分けてコピーし直す"),
  ]
  for c in cases {
    guard paste_refusal(area, c.1, []) is Some(why) else { fail(c.0) }
    assert_true(why.contains(c.2), msg=c.0 + ": " + why)
  }
}

///|
test "range_rows: GET /api/range の rows を、写す元と表示の文字に読む" {
  let j = @json.parse(
    "{\"rows\":[[{\"formula\":\"A1+1\",\"text\":\"2\",\"style\":3},{\"value\":null,\"text\":\"\",\"style\":0}]]}",
  )
  guard range_rows(j) is Some((cells, texts)) else { fail("読めない") }
  assert_eq(texts, [["2", ""]])
  assert_eq(cells.length(), 1)
  assert_true(cells[0][0] is Cell(Formula("A1+1"), 3))
  assert_true(cells[0][1] is Cell(Value(Empty), 0))
  assert_eq(range_rows(@json.parse("{}")), None)
}

///|
test "in_merge_body: 結合の左上でない、結合の中のセル" {
  let merges : Array[Merge] = [{ r0: 7, c0: 1, r1: 8, c1: 3, }]
  // (番地, 期待)
  let cases : Array[(String, Bool)] = [
    ("B8", false),
    ("C8", true),
    ("D9", true),
    ("A8", false),
    ("E9", false),
  ]
  for c in cases {
    assert_eq(
      in_merge_body(merges, @core.CellRef::parse(c.0).unwrap()),
      c.1,
      msg=c.0,
    )
  }
}

///|
test "move_of_cut: 選んだ範囲の左上へ、元の大きさで動かす本文と先の範囲" {
  let clip : Clip = {
    path: "/b.xlsx",
    sheet: "Data",
    range: { r0: 1, c0: 0, r1: 2, c1: 1, },
    cut: true,
    id: 1,
    client: "",
    version: None,
  }
  // (名前, 貼るシート, 選んだ範囲, 先の範囲の期待)
  let cases : Array[(String, String, Merge, Merge)] = [
    (
      "同じシート、1 つのセルを選ぶ",
      "Data",
      { r0: 5, c0: 3, r1: 5, c1: 3, },
      { r0: 5, c0: 3, r1: 6, c1: 4, },
    ),
    (
      "別のシート、広く選んでも敷き詰めない",
      "Calc",
      { r0: 0, c0: 0, r1: 9, c1: 9, },
      { r0: 0, c0: 0, r1: 1, c1: 1, },
    ),
  ]
  for c in cases {
    let (body, dest) = move_of_cut(clip, c.1, c.2, 7)
    assert_eq(body.mv.from_sheet, "Data", msg=c.0)
    assert_eq(body.mv.from.to_a1(), "A2:B3", msg=c.0)
    assert_eq(body.mv.to_sheet, c.1, msg=c.0)
    assert_eq(body.mv.to, { row: c.2.r0, col: c.2.c0, }, msg=c.0)
    assert_eq(body.base, Some(7), msg=c.0)
    assert_eq(dest, c.3, msg=c.0)
  }
}

///|
test "clip_after_event: 番地のずれる編集で範囲を捨て、ほかの event では残す" {
  let clip : Clip = {
    path: "/b/book.xlsx",
    sheet: "S",
    range: { r0: 1, c0: 0, r1: 2, c1: 1, },
    cut: true,
    id: 1,
    client: "",
    version: None,
  }
  // (event, 残るか)
  let cases : Array[(@view.ChangeKind, Bool)] = [
    (Lines, false),
    (Move, false),
    (Sheets, false),
    (Sort, false),
    (CellValues, true),
    (Format, true),
    (Size, true),
    (Merge, true),
    (Rules, true),
    (Hidden, true),
    (AutoFilter, true),
    (Fix, true),
    (Replace, true),
    // 固定は番地を変えない
    (Freeze, true),
  ]
  // 画面が聞く版を上げる event は、どれも上の表にある
  for event in @view.sse_events {
    guard event is Changed(kind) else { continue }
    assert_true(cases.iter().any(c => c.0 == kind), msg=event.name())
  }
  for c in cases {
    let want = if c.1 { Some(clip) } else { None }
    let shifts = c.0.shifts_addresses()
    assert_eq(clip_after_event(Some(clip), shifts), want, msg=c.0.event_name())
    assert_eq(clip_after_event(None, shifts), None, msg=c.0.event_name())
  }
  // シートの event のうち並べ替えは番地を変えないので残す
  let moved : @view.Change = Sheets({
    version: 2,
    edit: Move(name="S", from=0, to=1),
    sheets: ["T", "S"],
    changed: 0,
    comments_removed: [],
    layout: None,
    undoable: true,
  })
  assert_eq(clip_after_event(Some(clip), moved.shifts_addresses()), Some(clip))
}
