///|
test "change_event: 返事に書いた画面の client を足し、CLI は空にする" {
  let reply : @view.MergeReply = {
    version: 3,
    sheet: "S",
    change: Removed([]),
    changed: 0,
  }
  // (client, 期待の client)
  let cases : Array[(String?, String)] = [(Some("c1"), "c1"), (None, "")]
  for c in cases {
    let ev = change_event(Merge(reply), Writer::of_header(c.0), agent_writes=2)
    assert_true(ev.has_prefix("event: merge\ndata: "), msg=ev)
    assert_true(ev.has_suffix("\n\n"), msg=ev)
    let data = @json.parse(
      ev["event: merge\ndata: ".length():ev.length() - 2].to_owned(),
    ) catch {
      _ => abort(ev)
    }
    assert_eq(get(data, "client"), Json::string(c.1))
    assert_eq(get(data, "agent_writes"), 2)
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
    skipped: [{ at: at("B2"), now: Value(Number(4.0)), why: Changed, }],
    cells: [],
    renamed: [],
    hints: [],
    bumped: None,
  }
  let restored = restored_lists([
    ("S", Ok(ok)),
    (
      "H",
      Err(
        "A9: 式を読めない（式が途中で終わっている）: =SUM(",
      ),
    ),
  ])
  guard restored.to_json()
    is Object({ "written": written, "skipped": skipped, .. }) else {
    fail("restored の形")
  }
  assert_eq(
    written.stringify(),
    "[{\"at\":\"A1\",\"before\":{\"value\":null},\"after\":{\"value\":1},\"sheet\":\"S\"}]",
  )
  assert_eq(
    skipped.stringify(),
    "[{\"at\":\"B2\",\"why\":\"changed\",\"now\":{\"value\":4},\"sheet\":\"S\"},{\"sheet\":\"H\",\"why\":\"invalid\",\"message\":\"A9: 式を読めない（式が途中で終わっている）: =SUM(\"}]",
  )
}
