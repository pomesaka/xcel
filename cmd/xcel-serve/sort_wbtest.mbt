///|
/// 並べ替えの試しのブック。Data の A1:C4 は見出しと 3 行（名前、点、点の 10 倍の式）、E1 は範囲の外から B3 を読む。
/// Top の A1:B2 は、2 行目の B2 が 1 つ上の行を読み、上へ動くと #REF! になる。
fn sort_state() -> State {
  let wb = @core.Workbook::new()
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  let d = @core.SheetDraft::new("Data")
  let rows : Array[(String, Double)] = [("c", 3.0), ("a", 1.0), ("b", 2.0)]
  d.set(at("A1"), @core.Cell::new(Text("name"))) |> ignore
  d.set(at("B1"), @core.Cell::new(Text("score"))) |> ignore
  for i, r in rows {
    let row = i + 2
    d.set(at("A\{row}"), @core.Cell::new(Text(r.0))) |> ignore
    d.set(at("B\{row}"), @core.Cell::new(Number(r.1))) |> ignore
    d.set(
      at("C\{row}"),
      @core.Cell::new(Empty, formula=@core.Formula::normal("B\{row}*10")),
    )
    |> ignore
  }
  d.set(at("E1"), @core.Cell::new(Empty, formula=@core.Formula::normal("B3")))
  |> ignore
  let t = @core.SheetDraft::new("Top")
  t.set(at("A1"), @core.Cell::new(Number(2.0))) |> ignore
  t.set(at("A2"), @core.Cell::new(Number(1.0))) |> ignore
  t.set(at("B2"), @core.Cell::new(Empty, formula=@core.Formula::normal("A1+0")))
  |> ignore
  wb.add_sheet(d) |> ignore
  wb.add_sheet(t) |> ignore
  let s = State::new("t.xlsx", Built(wb), 46024.0)
  s.calc.recalc_all() |> ignore
  s
}

///|
fn send_sort(
  s : State,
  e : Edits,
  cs : @comment.Comments,
  body : Json,
  writer~ : Writer = Agent,
) -> (Int32, Json, Bool) {
  let (status, reply, changed) = post_sort(s, e, cs, body.stringify(), writer~)
  // 通った返事は、画面が読む型（@view.SortReply）で読めること
  if status == 200 && @view.SortReply::of_json(reply) is Err(m) {
    abort("SortReply で読めない: " + m)
  }
  (status, reply, changed)
}

///|
/// Data の A2:C4 の中身。
fn data_rows(s : State) -> Array[@view.Entry] {
  let out = []
  for row in 2..<=4 {
    for col in ["A", "B", "C"] {
      out.push(entry_at(s, "Data", "\{col}\{row}"))
    }
  }
  out
}

///|
test "sort は鍵で並べ、見出しを除き、1 つの版で番地の並びの版も上げ、返事に undo を付ける" {
  let s = sort_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let _ = cs.add(
    sheet="Data",
    range=@core.Range::parse("A3:B3").unwrap(),
    text="t",
    at="t1",
  )
  let (status, reply, changed) = send_sort(s, e, cs, {
    "sheet": "data",
    "range": "a1:c4",
    "keys": [{ "col": "B", "order": "asc" }],
    "header": true,
  })
  assert_eq(status, 200)
  assert_true(changed)
  assert_eq(reply, {
    "version": 1,
    "sheet": "Data",
    "range": "A2:C4",
    "moved": 3,
    "changed": get(reply, "changed"),
    "restored": { "written": [], "skipped": [] },
    "comments_moved": ["c1"],
    "circular": [],
    "undo": {
      "sheet": "Data",
      "range": "A2:C4",
      "rows": [4, 2, 3],
      "base": 1,
      "undoes": 1,
    },
    "same_rows": [1],
  })
  assert_eq(data_rows(s), [
    Value(Text("a")),
    Value(Number(1.0)),
    Formula("B2*10"),
    Value(Text("b")),
    Value(Number(2.0)),
    Formula("B3*10"),
    Value(Text("c")),
    Value(Number(3.0)),
    Formula("B4*10"),
  ])
  assert_eq(entry_at(s, "Data", "A1"), Value(Text("name")))
  // 範囲の外の式は綴りを変えず、入れ替わった中身を読む
  assert_eq(entry_at(s, "Data", "E1"), Formula("B3"))
  assert_eq(shown(s, "Data", "E1"), "2")
  assert_eq(shown(s, "Data", "C4"), "30")
  assert_eq(cs.get("c1").map(c => c.range.to_a1()), Some("A2:B2"))
  assert_eq((e.version.now, e.layout.version), (1, 1))
  // 降順と 2 つの鍵
  let (status, _, _) = send_sort(s, e, cs, {
    "sheet": "Data",
    "range": "A2:C4",
    "keys": [{ "col": "C", "order": "desc" }, { "col": "A" }],
  })
  assert_eq(status, 200)
  assert_eq(entry_at(s, "Data", "A2"), Value(Text("c")))
  assert_eq(entry_at(s, "Data", "A4"), Value(Text("a")))
}

///|
test "sort の undo は逆の並びと #REF! にした式を戻し、undo の返事の undo でやり直す" {
  let s = sort_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  // Top の A1:B2 を A の昇順に: 2 行目が 1 行目へ動き、B の A1+0 は 1 つ上の行を指して #REF! になる
  let (status, sorted, _) = send_sort(s, e, cs, {
    "sheet": "Top",
    "range": "A1:B2",
    "keys": [{ "col": "A" }],
  })
  assert_eq(status, 200)
  let after = () => {
    [
      entry_at(s, "Top", "A1"),
      entry_at(s, "Top", "B1"),
      entry_at(s, "Top", "A2"),
      entry_at(s, "Top", "B2"),
    ]
  }
  let sorted_state = after()
  assert_eq(sorted_state, [
    Value(Number(1.0)),
    Formula("#REF!+0"),
    Value(Number(2.0)),
    Value(Empty),
  ])
  let (status, undone, _) = send_sort(
    s,
    e,
    cs,
    undo_of(sorted),
    writer=Human(client="web"),
  )
  assert_eq(status, 200)
  assert_eq(after(), [
    Value(Number(2.0)),
    Value(Empty),
    Value(Number(1.0)),
    Formula("A1+0"),
  ])
  assert_eq(shown(s, "Top", "B2"), "2")
  // 並べ替えと restore は 1 つの版
  assert_eq(get(undone, "version"), Json::number(2.0))
  assert_eq((e.version.now, e.layout.version), (2, 2))
  let (status, _, _) = send_sort(
    s,
    e,
    cs,
    undo_of(undone),
    writer=Human(client="web"),
  )
  assert_eq(status, 200)
  assert_eq(after(), sorted_state)
}

///|
test "sort の undo は、後に行の編集か並べ替えがあれば 409 で断り、セルの書き込みだけなら通す" {
  let body : Json = {
    "sheet": "Data",
    "range": "A2:C4",
    "keys": [{ "col": "B" }],
  }
  // 行の挿入の後
  let s = sort_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let (_, sorted, _) = send_sort(s, e, cs, body)
  assert_eq(
    send_rows(s, e, cs, "insert", "{\"sheet\":\"Top\",\"at\":5}").0,
    200,
  )
  let before = data_rows(s)
  let version = e.version.now
  let (status, _, changed) = send_sort(
    s,
    e,
    cs,
    undo_of(sorted),
    writer=Human(client="web"),
  )
  assert_eq(status, 409)
  assert_false(changed)
  assert_eq((data_rows(s), e.version.now), (before, version))
  // 別の並べ替えの後
  let s = sort_state()
  let e = Edits::new()
  let (_, sorted, _) = send_sort(s, e, cs, body)
  assert_eq(
    send_sort(s, e, cs, {
      "sheet": "Data",
      "range": "A2:C4",
      "keys": [{ "col": "B", "order": "desc" }],
    }).0,
    200,
  )
  assert_eq(
    send_sort(s, e, cs, undo_of(sorted), writer=Human(client="web")).0,
    409,
  )
  // セルの書き込みだけなら通り、書いたセルは行と一緒に戻る
  let s = sort_state()
  let e = Edits::new()
  let (_, sorted, _) = send_sort(s, e, cs, body)
  // 並べた後の 2 行目（元の 3 行目の a）の A を書き換える
  assert_eq(
    send(
      s, e, "{\"sheet\":\"Data\",\"cells\":[{\"at\":\"A2\",\"value\":\"z\"}]}",
    ).0,
    200,
  )
  assert_eq(
    send_sort(s, e, cs, undo_of(sorted), writer=Human(client="web")).0,
    200,
  )
  assert_eq(entry_at(s, "Data", "A3"), Value(Text("z")))
  assert_eq(entry_at(s, "Data", "B3"), Value(Number(1.0)))
}

///|
test "並びの変わらない sort は何も変えず、版を上げず、流さない" {
  // (本文, 前に隠す行（0 から）)
  let cases : Array[(Json, Int32?)] = [
    // 並べ済み
    (
      {
        "sheet": "Data",
        "range": "A2:C4",
        "keys": [{ "col": "A", "order": "desc" }],
      },
      None,
    ),
    // 見出しの行だけ
    (
      {
        "sheet": "Data",
        "range": "A1:C1",
        "keys": [{ "col": "A" }],
        "header": true,
      },
      None,
    ),
    // 隠れた 2 行目（c）だけが乱れていて、見える a と b は並び済み
    ({ "sheet": "Data", "range": "A2:C4", "keys": [{ "col": "A" }] }, Some(1)),
  ]
  for c in cases {
    let s = sort_state()
    let e = Edits::new()
    if c.0 is Object(o) &&
      o.get("keys") is Some(_) &&
      c.1 is None &&
      o.get("header") is None {
      // 並べ済みにしてから送る
      assert_eq(
        send_sort(s, Edits::new(), @comment.Comments::new(), c.0).0,
        200,
      )
    }
    if c.1 is Some(row) {
      s.calc.set_hidden("Data", Rows, row, row, true).unwrap() |> ignore
      // a を 3 行目、b を 4 行目に並べておく
      send(
        s,
        Edits::new(),
        "{\"sheet\":\"Data\",\"cells\":[{\"at\":\"A3\",\"value\":\"a\"},{\"at\":\"A4\",\"value\":\"b\"}]}",
      )
      |> ignore
    }
    let (status, reply, changed) = send_sort(
      s,
      e,
      @comment.Comments::new(),
      c.0,
    )
    assert_eq(status, 200, msg=c.0.stringify())
    assert_false(changed, msg=c.0.stringify())
    assert_eq(get(reply, "undo"), Json::null())
    assert_eq((e.version.now, e.layout.version), (0, 0))
  }
}

///|
test "sort は断るとき何も変えず、版も上げない" {
  let keys : Json = [{ "col": "A" }]
  // (本文, 状態の番号)
  let cases : Array[(Json, Int32)] = [
    ({ "sheet": "Data", "range": "A2:C4", "keys": [] }, 400),
    ({ "sheet": "Data", "range": "A2:C4", "keys": [{ "col": "D" }] }, 400),
    (
      {
        "sheet": "Data",
        "range": "A2:C4",
        "keys": [{ "col": "A" }, { "col": "a" }],
      },
      400,
    ),
    (
      {
        "sheet": "Data",
        "range": "A2:C4",
        "keys": [{ "col": "A", "order": "up" }],
      },
      400,
    ),
    ({ "sheet": "Data", "range": "A2:C4", "rows": [2, 2, 3] }, 400),
    (
      { "sheet": "Data", "range": "A2:C4", "rows": [2, 3, 4], "keys": keys },
      400,
    ),
    ({ "sheet": "Data", "range": "A2:", "keys": keys }, 400),
    (
      { "sheet": "Data", "range": "A2:C4", "rows": [2, 3, 4], "header": true },
      400,
    ),
    (
      {
        "sheet": "Data",
        "range": "A2:C4",
        "rows": [2, 3, 4],
        "case_sensitive": false,
      },
      400,
    ),
    (
      {
        "sheet": "Data",
        "range": "A2:C4",
        "keys": keys,
        "restore": [{ "sheet": "Data", "at": "A2", "value": 1 }],
      },
      400,
    ),
    ({ "sheet": "Data", "range": "A2:C4", "keys": keys, "base": 3 }, 400),
    ({ "sheet": "Nope", "range": "A2:C4", "keys": keys }, 404),
    ({ "sheet": "Data", "range": "A2:F4", "keys": keys }, 409),
  ]
  let too_many : Array[Json] = (0)
    .until(65)
    .map(i => ({ "col": @core.col_to_letters(i) } : Json))
    .collect()
  cases.push(
    ({ "sheet": "Data", "range": "A2:CZ4", "keys": Json::array(too_many) }, 400),
  )
  for c in cases {
    let s = sort_state()
    // 409 の行: F3 にこぼれる式を置いて F3:F4 にこぼし、範囲 A2:F4 に掛ける
    let f3 = @core.CellRef::parse("F3").unwrap()
    s.calc
    .set_cell(
      "Data",
      f3,
      @core.Cell::new(Empty, formula=@core.Formula::spill("{1;2}", f3)),
    )
    .unwrap()
    |> ignore
    let e = Edits::new()
    let before = data_rows(s)
    let (status, _, changed) = send_sort(s, e, @comment.Comments::new(), c.0)
    assert_eq(status, c.1, msg=c.0.stringify())
    assert_false(changed)
    assert_eq(e.version.now, 0)
    assert_eq(data_rows(s), before)
  }
}

///|
test "人の sort は、中身の変わったセルだけを人の変更の記録に入れる" {
  let s = sort_state()
  let e = Edits::new()
  // 3 行目と 4 行目の B を同じにする。入れ替わっても B は同じ値で、C の式は行と一緒にずれて同じ綴り
  send(
    s,
    Edits::new(),
    "{\"sheet\":\"Data\",\"cells\":[{\"at\":\"B4\",\"value\":1}]}",
  )
  |> ignore
  // 2 行目（c）は動かない。3 行目（a）と 4 行目（b）を b、a の順に
  let (status, _, _) = send_sort(
    s,
    e,
    @comment.Comments::new(),
    { "sheet": "Data", "range": "A2:C4", "rows": [2, 4, 3] },
    writer=Human(client="web"),
  )
  assert_eq(status, 200)
  let changes = get(changes_json(s, e, e.human, false), "changes")
  guard changes is Array(list) else { fail("changes が配列でない") }
  assert_eq(list.map(c => get(c, "at")), ["A3", "A4"])
}

///|
test "保存で書き戻せない並べ替えは、ファイルのブックではモデルに当てる前に断る" {
  let bytes = @testbook.build(
    @testbook.with_part(
      @testbook.minimal_parts(),
      "xl/worksheets/sheet1.xml",
      Some(
        @testbook.sheet_xml(
          "<row r=\"1\"><c r=\"A1\"><v>2</v></c></row><row r=\"2\"><c r=\"A2\"><v>1</v></c></row>",
          after="<hyperlinks><hyperlink ref=\"A2\" location=\"A1\"/></hyperlinks>",
        ),
      ),
    ),
  )
  let book = @xlsx.Book::open(bytes) catch { err => abort("\{err}") }
  let s = State::new("b.xlsx", File(path="/w/b.xlsx", book~), 46024)
  let e = Edits::new()
  let name = s.book.sheet_at(0).unwrap().name()
  let (status, _, changed) = send_sort(s, e, @comment.Comments::new(), {
    "sheet": name,
    "range": "A1:A2",
    "keys": [{ "col": "A" }],
  })
  assert_eq(status, 409)
  assert_false(changed)
  assert_eq(entry_at(s, name, "A1"), Value(Number(2.0)))
}

///|
test "sort: undo の restore のシートを違う綴りで書いても、ブックの綴りで記録し、それを元に戻すと記録も戻る" {
  let s = sort_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let web : Writer = Human(client="web")
  let body : Json = {
    "sheet": "Data",
    "range": "A2:C4",
    "keys": [{ "col": "B" }],
  }
  let (_, sorted, _) = send_sort(s, e, cs, body, writer=web)
  // 元に戻す本文に、綴りの違うシートの restore を足す
  guard undo_of(sorted) is Object(undo) else { abort("undo が無い") }
  undo["restore"] = [
    { "sheet": "data", "at": "G1", "value": 5 },
    { "sheet": "DATA", "at": "G2", "value": 6 },
  ]
  let (status, undone, _) = send_sort(s, e, cs, Json::object(undo), writer=web)
  assert_eq(status, 200, msg=undone.stringify())
  assert_eq(entry_at(s, "Data", "G2"), Value(Number(6.0)))
  let g1 : @calc.CellKey = {
    sheet: "Data",
    at: @core.CellRef::parse("G1").unwrap(),
  }
  assert_true(e.human.cells.contains(g1))
  let (back, back_reply, _) = send_sort(s, e, cs, undo_of(undone), writer=web)
  assert_eq(back, 200, msg=back_reply.stringify())
  // 元に戻す前の記録（G1 は無い）を、ブックの綴りの鍵で書き戻す
  assert_false(e.human.cells.contains(g1))
}

///|
/// 元に戻す本文の restore が 2 つのシートにまたがっても、どちらのシートの書き込みも、元に戻す並べ替えの 1 つの版で記録する。
test "sort: 2 つのシートにまたがる restore も、編集の版で記録する" {
  let s = sort_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let web : Writer = Human(client="web")
  let restore : Json = [
    { "sheet": "Data", "at": "G1", "value": 5 },
    { "sheet": "Top", "at": "G1", "value": 6 },
  ]
  let body : Json = {
    "sheet": "Data",
    "range": "A2:C4",
    "keys": [{ "col": "B" }],
  }
  let (_, sorted, _) = send_sort(s, e, cs, body, writer=web)
  guard undo_of(sorted) is Object(undo) else { abort("undo が無い") }
  undo["restore"] = restore
  let (status, reply, _) = send_sort(s, e, cs, Json::object(undo), writer=web)
  assert_eq(status, 200, msg=reply.stringify())
  assert_eq(e.version.now, 2)
  let versions = ["Data", "Top"].map(name => {
    let key : @calc.CellKey = {
      sheet: name,
      at: @core.CellRef::parse("G1").unwrap(),
    }
    e.human.cells.get(key).map(t => t.version)
  })
  assert_eq(versions, [Some(2), Some(2)])
  assert_true(e.kept_versions(KeptRecords).iter().all(v => v <= 2))
}
