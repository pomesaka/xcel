///|
/// 置き換えのテストのブック。Zeta の A3=文字 foo1、A4=文字 xfoo、A5=文字 foo（範囲の外）、D1==A3&"!"、
/// E1==A4&"foo"（式の値に foo がある）。
fn replace_state() -> State {
  let s = write_state()
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  let put = (a : String, cell : @core.Cell) => {
    s.calc.set_cell("Zeta", at(a), cell) |> ignore
  }
  put("A3", @core.Cell::new(Text("foo1")))
  put("A4", @core.Cell::new(Text("xfoo")))
  put("A9", @core.Cell::new(Text("foo")))
  put("D1", @core.Cell::new(Empty, formula=@core.Formula::normal("A3&\"!\"")))
  put("E1", @core.Cell::new(Empty, formula=@core.Formula::normal("A4&\"foo\"")))
  s
}

///|
/// 返事は、画面が読む @view.ReplaceReply で読み戻して同じになることも確かめる。
fn replace_send(
  s : State,
  e : Edits,
  body : String,
) -> (Int32, Json, Bool) raise {
  let (status, reply, changed) = parts_of(
    handle_replace(s, e, body, writer=Agent),
    e,
  )
  if status == 200 {
    assert_eq(
      @view.ReplaceReply::of_json(reply).map(r => r.to_json()),
      Ok(reply),
    )
  }
  (status, reply, changed)
}

///|
test "POST /api/replace: 範囲の文字のセルを 1 つの版で置き換え、値を読む式も計算し直す" {
  let s = replace_state()
  let e = Edits::new()
  let (status, reply, changed) = replace_send(
    s, e, "{\"sheet\":\"Zeta\",\"range\":\"A1:E8\",\"find\":\"foo\",\"replacement\":\"bar\"}",
  )
  assert_eq(status, 200, msg=reply.stringify())
  assert_true(changed)
  assert_eq(e.version.now, 1)
  assert_eq(get(reply, "dry_run"), Json::boolean(false))
  // D1 と E1 は式の値に foo があり、置き換えずに skipped に入る
  assert_eq(get(reply, "matched"), Json::number(4.0))
  assert_eq(get(reply, "replacements"), Json::number(2.0))
  assert_eq(get(reply, "replaced"), [
    { "at": "A3", "before": "foo1", "after": "bar1", "count": 1 },
    { "at": "A4", "before": "xfoo", "after": "xbar", "count": 1 },
  ])
  assert_eq(get(reply, "skipped"), [
    { "at": "D1", "why": "formula", "now": { "formula": "A3&\"!\"" } },
    { "at": "E1", "why": "formula", "now": { "formula": "A4&\"foo\"" } },
  ])
  assert_eq(entry_at(s, "Zeta", "A3"), Value(Text("bar1")))
  assert_eq(entry_at(s, "Zeta", "A9"), Value(Text("foo")))
  assert_eq(shown(s, "Zeta", "D1"), "bar1!")
  assert_eq(shown(s, "Zeta", "E1"), "xbarfoo")
  let cells = get(reply, "cells").stringify()
  assert_true(cells.contains("\"D1\""), msg=cells)
  // エージェントの書き込みとして記録に入る
  let (agent, _) = logs_of(s, e, "")
  assert_true(agent.contains("\"A3\""), msg=agent)
  // 返事の before を set で書き戻すと元に戻る
  let (status, _, _) = send(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A3\",\"value\":\"foo1\"}]}",
  )
  assert_eq(status, 200)
  assert_eq(shown(s, "Zeta", "D1"), "foo1!")
}

///|
test "POST /api/replace: 数に読める文字になっても文字のまま、空になったら空のセル" {
  let s = replace_state()
  let e = Edits::new()
  let (status, _, _) = replace_send(
    s, e, "{\"sheet\":\"Zeta\",\"range\":\"A3:A4\",\"find\":\"foo\",\"replacement\":\"\"}",
  )
  assert_eq(status, 200)
  assert_eq(entry_at(s, "Zeta", "A3"), Value(Text("1")))
  assert_eq(entry_at(s, "Zeta", "A4"), Value(Text("x")))
  let (status, _, _) = replace_send(
    s, e, "{\"sheet\":\"Zeta\",\"range\":\"A4\",\"find\":\"x\",\"replacement\":\"\"}",
  )
  assert_eq(status, 200)
  assert_eq(entry_at(s, "Zeta", "A4"), Value(Empty))
}

///|
test "POST /api/replace: dry_run と当たらないときは版もブックも変えず、dry_run は当てたときと同じ置き換えを返す" {
  let s = replace_state()
  let e = Edits::new()
  let body = "{\"sheet\":\"Zeta\",\"range\":\"A1:E8\",\"find\":\"foo\",\"replacement\":\"bar\""
  let (status, dry, changed) = replace_send(s, e, body + ",\"dry_run\":true}")
  assert_eq((status, changed, e.version.now), (200, false, 0))
  assert_eq(get(dry, "dry_run"), Json::boolean(true))
  assert_eq(get(dry, "cells"), [])
  assert_eq(entry_at(s, "Zeta", "A3"), Value(Text("foo1")))
  let (_, none, changed) = replace_send(
    s, e, "{\"sheet\":\"Zeta\",\"range\":\"A1:E8\",\"find\":\"zzz\",\"replacement\":\"bar\"}",
  )
  assert_eq((changed, e.version.now), (false, 0))
  assert_eq(get(none, "replaced"), [])
  assert_eq(get(none, "matched"), Json::number(0.0))
  let (_, applied, _) = replace_send(s, e, body + "}")
  assert_eq(get(applied, "replaced"), get(dry, "replaced"))
  assert_eq(get(applied, "skipped"), get(dry, "skipped"))
}

///|
test "POST /api/replace: 結合の左上でないセルは置き換えずに in_merge で残し、dry_run も同じに答える" {
  let s = replace_state()
  let e = Edits::new()
  let (status, _, _) = parts_of(
    handle_merge(s, e, Merge, "{\"sheet\":\"Zeta\",\"range\":\"A6:B6\"}"),
    e,
  )
  assert_eq(status, 200)
  s.calc.set_cell(
    "Zeta",
    @core.CellRef::parse("B6").unwrap(),
    @core.Cell::new(Text("foo")),
  )
  |> ignore
  let before = e.version.now
  let body = "{\"sheet\":\"Zeta\",\"range\":\"A3:B6\",\"find\":\"foo\",\"replacement\":\"bar\""
  let (_, dry, _) = replace_send(s, e, body + ",\"dry_run\":true}")
  let (status, reply, _) = replace_send(s, e, body + "}")
  assert_eq(status, 200, msg=reply.stringify())
  assert_eq(e.version.now, before + 1)
  assert_eq(get(reply, "replaced"), get(dry, "replaced"))
  assert_eq(get(reply, "skipped"), get(dry, "skipped"))
  assert_eq(get(reply, "skipped"), [
    { "at": "B6", "why": "in_merge", "now": { "value": "foo" } },
  ])
  assert_eq(entry_at(s, "Zeta", "A3"), Value(Text("bar1")))
  assert_eq(entry_at(s, "Zeta", "B6"), Value(Text("foo")))
  // 置き換えるセルが無ければ版を上げない
  let (status, reply, changed) = replace_send(
    s, e, "{\"sheet\":\"Zeta\",\"range\":\"B6\",\"find\":\"foo\",\"replacement\":\"bar\"}",
  )
  assert_eq((status, changed, e.version.now), (200, false, before + 1))
  assert_eq(get(reply, "replaced"), [])
}

///|
test "POST /api/replace: 断るときは何も変えない" {
  let cases : Array[(String, String, Int32)] = [
    (
      "知らないシート", "{\"sheet\":\"Nope\",\"range\":\"A1\",\"find\":\"foo\",\"replacement\":\"bar\"}",
      404,
    ),
    (
      "探す語が空", "{\"sheet\":\"Zeta\",\"range\":\"A1:E8\",\"find\":\"\",\"replacement\":\"bar\"}",
      400,
    ),
    (
      "範囲が読めない", "{\"sheet\":\"Zeta\",\"range\":\"x\",\"find\":\"foo\",\"replacement\":\"bar\"}",
      400,
    ),
    (
      "新しすぎる base", "{\"sheet\":\"Zeta\",\"range\":\"A1:E8\",\"find\":\"foo\",\"replacement\":\"bar\",\"base\":9}",
      400,
    ),
  ]
  for c in cases {
    let s = replace_state()
    let e = Edits::new()
    let (status, _, changed) = replace_send(s, e, c.1)
    assert_eq((status, changed, e.version.now), (c.2, false, 0), msg=c.0)
    assert_eq(entry_at(s, "Zeta", "A3"), Value(Text("foo1")), msg=c.0)
  }
}

///|
test "POST /api/replace: 置き換えるセルが cell_write_limit を超えたら、dry_run でも断る" {
  let s = write_state()
  let e = Edits::new()
  let n = @view.cell_write_limit + 1
  for i in 0..<n {
    s.calc.set_cell("Zeta", { row: i, col: 5, }, @core.Cell::new(Text("a")))
    |> ignore
  }
  for dry in ["true", "false"] {
    let (status, reply, _) = replace_send(
      s,
      e,
      "{\"sheet\":\"Zeta\",\"range\":\"F1:F\{n}\",\"find\":\"a\",\"replacement\":\"b\",\"dry_run\":\{dry}}",
    )
    assert_eq((status, e.version.now), (400, 0), msg=dry)
    assert_true(get(reply, "error") is String(_), msg=dry)
  }
}
