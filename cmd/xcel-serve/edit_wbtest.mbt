///|
test "change_event: 返事に書いた画面の client を足し、CLI は空にする" {
  // (client, 期待の data)
  let cases : Array[(String, Json)] = [
    ("c1", { "version": 3, "sheet": "S", "client": "c1", "agent_writes": 2 }),
    ("", { "version": 3, "sheet": "S", "client": "", "agent_writes": 2 }),
  ]
  for c in cases {
    let ev = change_event(
      Format,
      { "version": 3, "sheet": "S" },
      Writer::of_header(Some(c.0)),
      agent_writes=2,
    )
    assert_true(ev.has_prefix("event: format\ndata: "), msg=ev)
    assert_true(ev.has_suffix("\n\n"), msg=ev)
    let data = @json.parse(
      ev["event: format\ndata: ".length():ev.length() - 2].to_owned(),
    ) catch {
      _ => abort(ev)
    }
    assert_eq(data, c.1)
  }
}

///|
test "CellRef の derive(Compare) は行、列の順に比べる（触ったセルと記録の並べ順が頼る）" {
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  let cells = [at("B2"), at("A3"), at("C1"), at("A2"), at("A1")]
  cells.sort()
  assert_eq(cells.map(c => c.to_a1()), ["A1", "C1", "A2", "B2", "A3"])
}

///|
test "Skip::fields: 書かなかった理由ごとの skipped の 1 件（欄の順も見る）" {
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  let now : @view.Entry = Value(Number(4.0))
  let cases : Array[(Skip, String)] = [
    (
      NotExpected(now~),
      "{\"at\":\"B2\",\"why\":\"changed\",\"now\":{\"value\":4}}",
    ),
    (
      StyleChanged(now~, style_now=3),
      "{\"at\":\"B2\",\"why\":\"changed\",\"now\":{\"value\":4},\"style_now\":3}",
    ),
    (
      Merged(now~, merge=@core.Range::parse("A1:C3").unwrap()),
      "{\"at\":\"B2\",\"why\":\"merged\",\"now\":{\"value\":4},\"merge\":\"A1:C3\"}",
    ),
    (
      InArray(now~, owner=at("A1")),
      "{\"at\":\"B2\",\"why\":\"array\",\"now\":{\"value\":4},\"owner\":\"A1\"}",
    ),
    (
      Rejected(now~, message="style 9 が書式の表に無い"),
      "{\"at\":\"B2\",\"why\":\"invalid\",\"now\":{\"value\":4},\"message\":\"style 9 が書式の表に無い\"}",
    ),
  ]
  for c in cases {
    assert_eq(Json::object(c.0.fields(at("B2"))).stringify(), c.1)
  }
}

///|
test "body_of_bytes: 本文は UTF-8 で読み、読めなければ断る（壊れたバイトを U+FFFD にしない）" {
  let cases : Array[(String, Bytes, Result[String, String])] = [
    ("空", b"", Ok("")),
    ("ASCII", b"{\"a\":1}", Ok("{\"a\":1}")),
    ("日本語", @utf8.encode("値"), Ok("値")),
    ("UTF-8 でない", b"\xff\xfe", Err("本文を UTF-8 で読めない")),
    (
      "途中で切れた 3 バイトの字",
      b"\xe5\x80",
      Err("本文を UTF-8 で読めない"),
    ),
  ]
  for c in cases {
    assert_eq((c.0, body_of_bytes(c.1)), (c.0, c.2))
  }
}

///|
test "restored_lists: 書いたセルと書かなかったセルに sheet を足し、丸ごと書けなかったシートは invalid の 1 件" {
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  let ok : SetResult = {
    sheet: "S",
    written: [
      {
        at: at("A1"),
        before: Value(Empty),
        after: Value(Number(1.0)),
        style_before: None,
        style_after: None,
        before_kind: None,
      },
    ],
    skipped: [(at("B2"), NotExpected(now=Value(Number(4.0))))],
    cells: [],
    renamed: [],
    bumped: None,
  }
  let (written, skipped) = restored_lists([
    ("S", Ok(ok)),
    (
      "H",
      Err(
        "A9: 式を読めない（式が途中で終わっている）: =SUM(",
      ),
    ),
  ])
  assert_eq(
    Json::array(written).stringify(),
    "[{\"at\":\"A1\",\"before\":{\"value\":null},\"after\":{\"value\":1},\"sheet\":\"S\"}]",
  )
  assert_eq(
    Json::array(skipped).stringify(),
    "[{\"at\":\"B2\",\"why\":\"changed\",\"now\":{\"value\":4},\"sheet\":\"S\"},{\"sheet\":\"H\",\"why\":\"invalid\",\"message\":\"A9: 式を読めない（式が途中で終わっている）: =SUM(\"}]",
  )
}
