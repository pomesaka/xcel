///|
/// 返事の形（POST /api/set の written）。
fn reply_of(cells : Array[(String, String, String)]) -> Json {
  let written = cells.map(c => {
    let j : Json = {
      "at": Json::string(c.0),
      "before": @json.parse(c.1),
      "after": @json.parse(c.2),
    }
    j
  }) catch {
    _ => []
  }
  {
    "version": 7,
    "sheet": "S",
    "circular": null,
    "written": Json::array(written),
    "skipped": [],
  }
}

///|
test "revert_request: before を after の expect 付きで、書き込みの版を undoes に入れて送る。やり直しも同じ形" {
  let step = step_of_reply(
    SetApi,
    reply_of([
      ("A1", "{\"value\":1}", "{\"formula\":\"B1\"}"),
      ("A2", "{\"value\":null}", "{\"value\":\"x\"}"),
    ]),
  ).unwrap()
  assert_eq(
    revert_request(step).stringify(),
    "{\"sheet\":\"S\",\"cells\":[{\"at\":\"A1\",\"value\":1,\"expect\":{\"formula\":\"B1\"}},{\"at\":\"A2\",\"value\":null,\"expect\":{\"value\":\"x\"}}],\"undoes\":7}",
  )
  // 戻した返事（before と after が入れ替わる）を戻すと、やり直しになる
  let undone = step_of_reply(
    SetApi,
    reply_of([("A1", "{\"formula\":\"B1\"}", "{\"value\":1}")]),
  ).unwrap()
  assert_eq(
    revert_request(undone).stringify(),
    "{\"sheet\":\"S\",\"cells\":[{\"at\":\"A1\",\"formula\":\"B1\",\"expect\":{\"value\":1}}],\"undoes\":7}",
  )
  assert_true(step_of_reply(SetApi, reply_of([])) is None)
}

///|
test "History: 新しく書くとやり直しの列を消し、やり直しでは消さない" {
  let step = (at : String) => {
    write_of(
      "S",
      [
        {
          at: @core.CellRef::parse(at).unwrap(),
          before: Value(Empty),
          after: Value(Empty),
          style_before: None,
          style_after: None,
          before_kind: None,
        },
      ],
      fit=[],
    )
  }
  let h : History = { undo: [], redo: [], }
  h.wrote(step("A1"))
  h.undone(h.undo.pop().unwrap())
  assert_eq(h.redo.length(), 1)
  h.redone(h.redo.pop().unwrap())
  assert_eq((h.undo.length(), h.redo.length()), (1, 0))
  h.undone(h.undo.pop().unwrap())
  h.wrote(step("B1"))
  assert_eq((h.undo.length(), h.redo.length()), (1, 0))
}

///|
test "history_buttons: 帯の元に戻すとやり直すは、それぞれの列に歩があれば押せる" {
  let step = Step::Format(sheet="S", restyled=[])
  let h : History = { undo: [], redo: [], }
  assert_eq(history_buttons(h), (false, false))
  h.wrote(step)
  assert_eq(history_buttons(h), (true, false))
  h.undone(h.undo.pop().unwrap())
  assert_eq(history_buttons(h), (false, true))
  h.wrote(step)
  // 新しく書くとやり直しの列は消える
  assert_eq(history_buttons(h), (true, false))
}

///|
test "cell_skips_text: 書かなかったセルを理由ごとにまとめる" {
  let a = (s : String) => @core.CellRef::parse(s).unwrap()
  let skip = (at : String, why : @view.SkipReason) => {
    let k : @view.CellSkip = { at: a(at), now: Value(Empty), why, }
    k
  }
  let changed = (at : String, now : @view.Entry) => {
    let k : @view.CellSkip = { at: a(at), now, why: Changed, }
    k
  }
  let merged = (at : String) => {
    skip(at, Merged(merge=@core.Range::parse("A1:D9").unwrap()))
  }
  // (名前, 書かなかったセル, 文)
  let cases : Array[(String, Array[@view.CellSkip], String?)] = [
    ("無い", [], None),
    (
      "ほかで変わったセルは今の中身を言う",
      [changed("B3", Formula("A1+2")), changed("C3", Value(Empty))],
      Some(
        "ほかで変わったので、変えなかったセル: B3（今は =A1+2）、C3（今は 空）",
      ),
    ),
    (
      "書式が変わったセルも、ほかで変わったセル",
      [skip("A1", StyleChanged(style_now=3))],
      Some(
        "ほかで変わったので、変えなかったセル: A1（今は 空）",
      ),
    ),
    (
      "3 セルまでは全部挙げる",
      [merged("A1"), merged("A2"), merged("A3")],
      Some(
        "結合したセルの中なので、書かなかったセル: A1、A2、A3",
      ),
    ),
    (
      "4 セルからは 3 セルと残りの数",
      [merged("A1"), merged("A2"), merged("A3"), merged("A4")],
      Some(
        "結合したセルの中なので、書かなかったセル: A1、A2、A3 ほか 1 セル",
      ),
    ),
    (
      "理由が混ざる",
      [
        merged("C8"),
        changed("A1", Value(Empty)),
        skip("E1", InArray(owner=a("E1"))),
      ],
      Some(
        "ほかで変わったので、変えなかったセル: A1（今は 空）。結合したセルの中なので、書かなかったセル: C8。配列数式の範囲なので、書かなかったセル: E1",
      ),
    ),
    (
      "今の中身がエラー値なら、その綴りを言う",
      [changed("A1", Value(Error(NA)))],
      Some(
        "ほかで変わったので、変えなかったセル: A1（今は #N/A）",
      ),
    ),
    (
      "断ったセルは message を添える",
      [skip("A1", Rejected(message="style 9 が書式の表に無い"))],
      Some("書けなかったセル: A1（style 9 が書式の表に無い）"),
    ),
  ]
  for c in cases {
    assert_eq(cell_skips_text(c.1), c.2, msg=c.0)
  }
}

///|
test "skipped_text: 口ごとの返事の形で読み、読めなければ読めなかったと言う" {
  // (名前, 口, 返事, 帯の文)
  let cases : Array[(String, Api, Json, String?)] = [
    (
      "値の書き込みに無い",
      SetApi,
      { "version": 2, "sheet": "S", "circular": null, "skipped": [] },
      None,
    ),
    (
      "値の書き込み",
      SetApi,
      {
        "version": 2,
        "sheet": "S",
        "circular": null,
        "skipped": [
          {
            "at": "A1",
            "why": "array",
            "now": { "value": null },
            "owner": "A1",
          },
        ],
      },
      Some("配列数式の範囲なので、書かなかったセル: A1"),
    ),
    (
      "書式の書き込みは now を書式の番号として読む",
      FormatApi,
      {
        "version": 2,
        "sheet": "S",
        "skipped": [{ "at": "B2", "why": "changed", "now": 5 }],
      },
      Some(
        "ほかで書式が変わったので、変えなかったセル: B2",
      ),
    ),
    (
      "読めない返事",
      SetApi,
      Json::null(),
      Some(
        "書き込みの返事を読めなかった（返事がオブジェクトでない）ので、この操作は元に戻せない。xcel-serve と画面を同じ版でビルドし直す",
      ),
    ),
    (
      "書式の書き込みで、now が書式の番号でない",
      FormatApi,
      {
        "version": 2,
        "sheet": "S",
        "skipped": [{ "at": "B2", "why": "changed", "now": { "value": 1 } }],
      },
      Some(
        "書き込みの返事を読めなかった（書式の skipped の項目を読めない）ので、この操作は元に戻せない。xcel-serve と画面を同じ版でビルドし直す",
      ),
    ),
    (
      "並べ替えの書き戻さなかったセルと部品",
      SortApi,
      {
        "version": 7,
        "sheet": "S",
        "range": "A2:B4",
        "moved": 2,
        "changed": 0,
        "restored": {
          "written": [],
          "skipped": [
            {
              "sheet": "S",
              "at": "A3",
              "why": "changed",
              "now": { "value": 1 },
            },
            { "part": "names" },
            { "sheet": "H", "why": "invalid", "message": "m" },
          ],
        },
        "comments_moved": [],
        "circular": null,
        "undo": null,
      },
      Some(
        "S: ほかで変わったので、変えなかったセル: A3（今は 1）。書き戻せなかったシート: H（m）。その後にほかで変わった 1 か所（結合、規則、名前、式など）は書き戻さなかった",
      ),
    ),
  ]
  for c in cases {
    assert_eq(skipped_text(c.1, c.2), c.3, msg=c.0)
  }
}

///|
fn step_at(sheet : String, rows : Array[Int32]) -> Step {
  write_of(
    sheet,
    rows.map(r => {
      at: { row: r, col: 0, },
      before: Value(Empty),
      after: Value(Empty),
      style_before: None,
      style_after: None,
      before_kind: None,
    }),
    fit=[],
  )
}

///|
/// 1 歩ごとの (シート, 変えたセルの行)。
fn step_rows(list : Array[Step]) -> Array[(String, Array[Int32])] {
  list.map(s => {
    match s {
      Write(w) => (w.sheet, w.written.map(x => x.at.row))
      Format(sheet~, restyled~) => (sheet, restyled.map(r => r.at.row))
      Move(b) => (b.mv.from_sheet, [b.mv.from.start.row])
      Filter(sheet~, ..) => (sheet, [])
      Sort(b) => (b.sheet, [b.range.start.row])
      Lines(l) => (l.sheet, [])
      SheetMove(sheet~, ..) => (sheet, [])
      Freeze(b) => (b.sheet, [])
    }
  })
}

///|
test "History::shift_lines: 同じシートの番地をずらし、消えた行を書いた 1 歩は捨てる" {
  // 元に戻すの列は、S の 2 行目と 3 行目、S の 4 行目、T の 3 行目を書いた 3 歩。やり直すの列は S の 1 行目
  // (名前, 編集, 元に戻すの列の期待, やり直すの列の期待, 捨てた歩の数)
  let cases : Array[
    (
      String,
      @core.LineEdit,
      Array[(String, Array[Int32])],
      Array[(String, Array[Int32])],
      Int32,
    ),
  ] = [
    (
      "3 行目に 3 行足すと、3 行目から下が 3 つ下がる",
      Insert(axis=Rows, at=2, count=3, across=Whole),
      [("S", [1, 5]), ("S", [6]), ("T", [2])],
      [("S", [0])],
      0,
    ),
    (
      "3 行目から 2 行消すと、そこを書いた 1 歩は一部でも捨てる",
      Delete(axis=Rows, at=2, count=2, across=Whole),
      [("T", [2])],
      [("S", [0])],
      2,
    ),
    (
      "1 行目を消すと、下の行が上がり、1 行目を書いたやり直しは捨てる",
      Delete(axis=Rows, at=0, count=1, across=Whole),
      [("S", [0, 1]), ("S", [2]), ("T", [2])],
      [],
      1,
    ),
  ]
  for c in cases {
    let h : History = {
      undo: [step_at("S", [1, 2]), step_at("S", [3]), step_at("T", [2])],
      redo: [step_at("S", [0])],
    }
    assert_eq(h.shift_lines("S", c.1), c.4, msg=c.0)
    assert_eq(step_rows(h.undo), c.2, msg=c.0)
    assert_eq(step_rows(h.redo), c.3, msg=c.0)
  }
}

///|
test "History::shift_lines: 戻す中身の式の参照も書き換える。ほかのシートの式も、編集したシートを指していれば" {
  let w = fn(
    row : Int32,
    before : @view.Entry,
    after : @view.Entry,
  ) -> @view.Written {
    {
      at: { row, col: 0, },
      before,
      after,
      style_before: None,
      style_after: None,
      before_kind: None,
    }
  }
  let h : History = {
    undo: [
      // S の A5 の =A1 を 3 に変えた
      write_of("S", [w(4, Formula("A1"), Value(Number(3.0)))], fit=[]),
      // T の A1 に =S!A2 を書いた
      write_of("T", [w(0, Value(Empty), Formula("S!A2"))], fit=[]),
      // T の A2 の =A1 は T の中だけを指す
      write_of("T", [w(1, Formula("A1"), Value(Empty))], fit=[]),
    ],
    redo: [],
  }
  h.shift_lines("S", Insert(axis=Rows, at=0, count=1, across=Whole)) |> ignore
  let got = h.undo.map(s => {
    let x = written_of(s)[0]
    (sheet_of(s), x.at.row, x.before, x.after)
  })
  assert_eq(got, [
    ("S", 5, Formula("A2"), Value(Number(3.0))),
    ("T", 0, Value(Empty), Formula("S!A3")),
    ("T", 1, Formula("A1"), Value(Empty)),
  ])
}

///|
test "History::shift_lines: 列の編集は列をずらし、消えた列を書いた 1 歩は捨てる" {
  let w = fn(col : Int32) -> @view.Written {
    {
      at: { row: 0, col, },
      before: Formula("A1"),
      after: Value(Empty),
      style_before: None,
      style_after: None,
      before_kind: None,
    }
  }
  let h : History = {
    undo: [
      write_of("S", [w(2)], fit=[]),
      write_of("S", [w(1)], fit=[]),
      write_of("T", [w(1)], fit=[]),
    ],
    redo: [],
  }
  assert_eq(
    h.shift_lines("S", Delete(axis=Cols, at=1, count=1, across=Whole)),
    1,
  )
  let got = h.undo.map(s => {
    let x = written_of(s)[0]
    (sheet_of(s), x.at.col, x.before)
  })
  // S の C1 は B1 へ。B1 を書いた 1 歩は消える。T は T の A1 を指す式なので変わらない
  assert_eq(got, [("S", 1, Formula("A1")), ("T", 1, Formula("A1"))])
}

///|
/// 書き込みの 1 歩の written。書式の 1 歩なら空。
fn written_of(s : Step) -> Array[@view.Written] {
  match s {
    Write(w) => w.written
    Format(..)
    | Move(_)
    | Filter(..)
    | Sort(_)
    | Lines(_)
    | SheetMove(..)
    | Freeze(_) => []
  }
}

///|
test "書式の 1 歩: 返事から作り、restore で戻し、戻した返事はやり直しになる" {
  let parse = (s : String) => @json.parse(s) catch { _ => Json::null() }
  let reply = parse(
    "{\"version\":3,\"sheet\":\"S\",\"range\":\"A1:B1\",\"formatted\":[{\"at\":\"A1\",\"style_before\":0,\"style_after\":5},{\"at\":\"B1\",\"style_before\":2,\"style_after\":6}],\"skipped\":[],\"cells\":[]}",
  )
  let step = step_of_reply(FormatApi, reply).unwrap()
  assert_eq(step.api().route(), Format)
  assert_eq(
    revert_request(step).stringify(),
    "{\"sheet\":\"S\",\"restore\":[{\"at\":\"A1\",\"style\":0,\"expect\":5},{\"at\":\"B1\",\"style\":2,\"expect\":6}]}",
  )
  // 戻した返事（前と後が入れ替わる）から作った 1 歩を戻すと、やり直しになる
  let undone = step_of_reply(
    FormatApi,
    parse(
      "{\"version\":4,\"sheet\":\"S\",\"formatted\":[{\"at\":\"A1\",\"style_before\":5,\"style_after\":0}]}",
    ),
  ).unwrap()
  assert_eq(
    revert_request(undone).stringify(),
    "{\"sheet\":\"S\",\"restore\":[{\"at\":\"A1\",\"style\":5,\"expect\":0}]}",
  )
  // (名前, 返事) 1 歩にならない返事
  let cases : Array[(String, String)] = [
    (
      "何も変わらない", "{\"version\":4,\"sheet\":\"S\",\"formatted\":[]}",
    ),
    (
      "skipped だけが読めない返事も、半端な歩を積まない", "{\"version\":4,\"sheet\":\"S\",\"formatted\":[{\"at\":\"A1\",\"style_before\":0,\"style_after\":1}],\"skipped\":[{\"at\":\"A1\"}]}",
    ),
  ]
  for c in cases {
    assert_true(step_of_reply(FormatApi, parse(c.1)) is None, msg=c.0)
  }
}

///|
test "History::shift_lines: 書式の 1 歩も番地をずらし、消えた行を含む 1 歩は捨てる" {
  let f = (sheet : String, rows : Array[Int32]) => {
    Step::Format(
      sheet~,
      restyled=rows.map(r => { at: { row: r, col: 0, }, before: 0, after: 1, }),
    )
  }
  let h : History = {
    undo: [f("S", [1, 2]), step_at("S", [3]), f("S", [5]), f("T", [2])],
    redo: [],
  }
  assert_eq(
    h.shift_lines("S", Delete(axis=Rows, at=2, count=1, across=Whole)),
    1,
  )
  assert_eq(step_rows(h.undo), [("S", [2]), ("S", [4]), ("T", [2])])
  assert_true(h.undo[1] is Format(..))
}

///|
/// 1 歩のシート。
fn sheet_of(s : Step) -> String {
  match s {
    Write(w) => w.sheet
    Format(sheet~, ..) | Filter(sheet~, ..) | SheetMove(sheet~, ..) => sheet
    Move(b) => b.mv.from_sheet
    Sort(b) => b.sheet
    Lines(l) => l.sheet
    Freeze(b) => b.sheet
  }
}

///|
test "dropped_steps_text: 捨てた歩があるときだけ帯に知らせる" {
  assert_eq(dropped_steps_text(0), None)
  assert_eq(
    dropped_steps_text(3),
    Some(
      "ほかで行、列、範囲かシートが動いたので、その前に行った 3 件の操作を元に戻せなくなった",
    ),
  )
}

///|
/// 移動の返事。undo は S の D1:D2 を A1 へ戻す本文で、D1 を上書きする前の中身を expect に持つ。
fn move_reply(undo : String) -> Json {
  @json.parse(
    "{\"version\":4,\"sheet\":\"S\",\"from\":\"A1:A2\",\"to_sheet\":\"S\",\"to\":\"D1:D2\",\"changed\":2,\"restored\":{\"written\":[],\"skipped\":[]},\"comments_moved\":[],\"circular\":null,\"undo\":" +
    undo +
    "}",
  ) catch {
    _ => Json::null()
  }
}

///|
test "移動の 1 歩: 返事の undo から作り、戻すときはそのまま送る" {
  let undo = "{\"sheet\":\"S\",\"from\":\"D1:D2\",\"to\":\"A1\",\"expect\":[{\"at\":\"A1\",\"value\":7}],\"moved\":4}"
  guard step_of_reply(MoveApi, move_reply(undo)) is Some(Move(b) as step) else {
    fail("移動の 1 歩にならなかった")
  }
  assert_eq(b.mv.from.to_a1(), "D1:D2")
  assert_eq(b.mv.to.to_a1(), "A1")
  let sent = revert_request(step)
  guard @view.parse_move_body(sent) is Ok(back) else {
    fail("送る本文を読めなかった")
  }
  assert_eq(back, b)
  assert_eq(sent.stringify().contains("\"expect\""), true)
  assert_eq(back.moved, Some(4))
  // やり直しの返事（MoveBackApi で送った返事）からも 1 歩になる
  assert_eq(step_of_reply(MoveBackApi, move_reply(undo)) is Some(Move(_)), true)
}

///|
test "移動の 1 歩: 元と同じ所への移動（undo が null）は積まない" {
  assert_eq(step_of_reply(MoveApi, move_reply("null")) is None, true)
}

///|
test "移動の断り: 動かすときと戻すときで文を分け、サーバーの理由を付ける" {
  assert_eq(
    MoveApi.fail_text(409, "理由"),
    "動かせなかった（409）: 理由。もう一度切り取ってから貼る",
  )
  assert_eq(
    MoveBackApi.fail_text(409, "理由"),
    "移動を戻せなかった（409）: 理由",
  )
  // 移動の 1 歩は、戻すときに MoveBackApi で送る
  assert_eq(move_step("S").api() is MoveBackApi, true)
}

///|
/// S の A1 を T の B1 へ動かした 1 歩を戻す本文（restore で R に書く）。
fn move_step(restore_sheet : String) -> Step {
  Move({
    mv: {
      from_sheet: "T",
      from: { start: { row: 0, col: 1, }, end: { row: 0, col: 1, }, },
      to_sheet: "S",
      to: { row: 0, col: 0, },
    },
    restore: [
      (
        restore_sheet,
        {
          at: { row: 0, col: 0, },
          entry: Value(Empty),
          expect: None,
          style: None,
          kind: None,
        },
      ),
    ],
    expect: None,
    moved: None,
    base: None,
    undoes: None,
  })
}

///|
test "移動の 1 歩: 行かシートの編集が触れるシートなら捨て、触れなければ残す" {
  // (名前, restore のシート, 編集, 残るか)
  let line : @core.LineEdit = Insert(axis=Rows, at=0, count=1, across=Whole)
  let cases : Array[(String, String, (History) -> Int32, Bool)] = [
    ("行: 元のシート", "S", h => h.shift_lines("T", line), false),
    ("行: 先のシート", "S", h => h.shift_lines("S", line), false),
    ("行: restore のシート", "R", h => h.shift_lines("R", line), false),
    ("行: 関わらないシート", "S", h => h.shift_lines("U", line), true),
    (
      "名前の変更: 先のシート",
      "S",
      h => h.apply_sheet_edit(Rename(from="S", to="S2"), sheets=[]),
      false,
    ),
    (
      "削除: 元のシート",
      "S",
      h => h.apply_sheet_edit(Delete(name="T"), sheets=[]),
      false,
    ),
    (
      "名前の変更: 関わらないシート",
      "S",
      h => h.apply_sheet_edit(Rename(from="U", to="U2"), sheets=[]),
      true,
    ),
    ("足す", "S", h => h.apply_sheet_edit(Add(name="S"), sheets=[]), true),
  ]
  for c in cases {
    let h : History = { undo: [move_step(c.1)], redo: [move_step(c.1)], }
    let dropped = (c.2)(h)
    assert_eq(h.undo.length() == 1, c.3, msg=c.0)
    assert_eq(h.redo.length() == 1, c.3, msg=c.0)
    assert_eq(dropped, if c.3 { 0 } else { 2 }, msg=c.0)
  }
}

///|
test "フィルターの 1 歩: 返事の before に sheet を足して戻し、変わらない送り直しは積まない" {
  let reply : Json = {
    "version": 4,
    "sheet": "S",
    "filter": {
      "range": "A1:B9",
      "columns": [{ "col": "A", "values": ["x"], "blank": false }],
    },
    "rows": [{ "at": 2, "count": 1, "hidden": true }],
    "before": {
      "filter": null,
      "rows": [{ "at": 2, "count": 1, "hidden": false }],
    },
    "changed": 0,
    "circular": null,
  }
  let step = step_of_reply(FilterApi, reply).unwrap()
  assert_eq(step.api().route(), AutoFilter)
  assert_eq(revert_request(step), {
    "filter": null,
    "rows": [{ "at": 2, "count": 1, "hidden": false }],
    "sheet": "S",
  })
  let same : Json = {
    "version": 4,
    "sheet": "S",
    "filter": null,
    "rows": [],
    "before": { "filter": null, "rows": [] },
    "changed": 0,
    "circular": null,
  }
  assert_true(step_of_reply(FilterApi, same) is None)
}

///|
test "固定の 1 歩: 返事の undo をそのまま送り、同じ固定の送り直しは積まない" {
  let reply : Json = {
    "version": 4,
    "sheet": "S",
    "freeze": { "rows": 2, "cols": 0 },
    "before": null,
    "undo": { "sheet": "S", "freeze": null, "expect": { "rows": 2, "cols": 0 } },
  }
  let step = step_of_reply(FreezeApi, reply).unwrap()
  assert_eq(step.api().route(), Freeze)
  assert_eq(revert_request(step), {
    "sheet": "S",
    "freeze": null,
    "expect": { "rows": 2, "cols": 0 },
  })
  // 戻した返事から作る歩は、やり直しの本文になる
  let back : Json = {
    "version": 5,
    "sheet": "S",
    "freeze": null,
    "before": { "rows": 2, "cols": 0 },
    "undo": { "sheet": "S", "freeze": { "rows": 2, "cols": 0 }, "expect": null },
  }
  assert_eq(revert_request(step_of_reply(FreezeApi, back).unwrap()), {
    "sheet": "S",
    "freeze": { "rows": 2, "cols": 0 },
    "expect": null,
  })
  let same : Json = {
    "version": 4,
    "sheet": "S",
    "freeze": { "rows": 2, "cols": 0 },
    "before": { "rows": 2, "cols": 0 },
    "undo": {
      "sheet": "S",
      "freeze": { "rows": 2, "cols": 0 },
      "expect": { "rows": 2, "cols": 0 },
    },
  }
  assert_true(step_of_reply(FreezeApi, same) is None)
  // 409（ほかで固定が変わった）は、画面の人が取れる操作が無いので、サーバーの文でなく今の状態を言う
  assert_eq(
    FreezeApi.fail_text(
      409, "固定が読んだ後に変わった。今の固定を読み直して送る",
    ),
    "ほかで固定が変わったので、固定を変えなかった。今の固定を表示している",
  )
  assert_eq(
    FreezeApi.fail_text(400, "x"),
    "固定を変えられなかった（400）: x",
  )
}

///|
test "並べ替えの 1 歩: 返事の undo をそのまま送り、undo が null なら積まない" {
  let undo : Json = {
    "sheet": "S",
    "range": "A2:B4",
    "rows": [3, 2, 4],
    "base": 7,
  }
  let reply = (undo : Json) => {
    let j : Json = {
      "version": 7,
      "sheet": "S",
      "range": "A2:B4",
      "moved": 2,
      "changed": 0,
      "restored": { "written": [], "skipped": [] },
      "comments_moved": [],
      "circular": null,
      "undo": undo,
    }
    j
  }
  let step = step_of_reply(SortApi, reply(undo)).unwrap()
  assert_eq(step.api().route(), Sort)
  assert_eq(revert_request(step), {
    "sheet": "S",
    "range": "A2:B4",
    "rows": [3, 2, 4],
    "base": 7,
  })
  assert_true(step_of_reply(SortApi, reply(Json::null())) is None)
}

///|
/// テストの行と列の挿入と削除の返事。シートは S。
fn edited_reply(
  version : Int32,
  edit : @core.LineEdit,
  undo : @view.RowsBody?,
  undo_blocked? : String,
  restored? : @view.LinesRestored,
) -> LineReply {
  Edited({
    version,
    sheet: "S",
    edit,
    changed: 0,
    comments_removed: [],
    circular: Json::null(),
    undo,
    undo_blocked,
    restored,
    layout: { version, same: [version], },
  })
}

///|
/// テストの隠すの返事。シートは S、本文の hidden は hidden。
fn hid_reply(
  version : Int32,
  hidden : Bool,
  before : Array[@view.HiddenSpan],
) -> LineReply {
  Hid({
    version,
    sheet: "S",
    axis: Rows,
    at: 0,
    count: 1,
    hidden,
    before,
    skipped: [],
    changed: 0,
    circular: Json::null(),
  })
}

///|
test "line_step_of_reply: 挿入と削除は返事の undo を逆の口へ、隠すは before を 1 つずつ、大きさは before の並びを 1 つの本文で戻し、戻せない削除は歩にしない" {
  let ins = line_step_of_reply(
    @view.Route::Lines(Rows, Insert),
    { "sheet": "S", "at": 2, "count": 3 },
    edited_reply(
      5,
      Insert(axis=Rows, at=2, count=3, across=Whole),
      Some({
        sheet: "S",
        edit: Delete(axis=Rows, at=2, count=3, across=Whole),
        base: Some(5),
        deleted: None,
        drop_comments: false,
      }),
    ),
  ).unwrap()
  assert_eq(ins.undo, [
    (
      @view.Route::Lines(Rows, Delete),
      { "sheet": "S", "at": 2, "count": 3, "base": 5 },
    ),
  ])
  assert_eq(ins.redo, [
    (
      @view.Route::Lines(Rows, Insert),
      { "sheet": "S", "at": 2, "count": 3, "base": 5 },
    ),
  ])
  let del = line_step_of_reply(
    @view.Route::Lines(Cols, Delete),
    { "sheet": "S", "at": 1, "count": 2 },
    edited_reply(
      7,
      Delete(axis=Cols, at=1, count=2, across=Whole),
      Some({
        sheet: "S",
        edit: Insert(axis=Cols, at=1, count=2, across=Whole),
        base: Some(7),
        deleted: Some(7),
        drop_comments: false,
      }),
    ),
  ).unwrap()
  assert_eq(del.undo, [
    (
      @view.Route::Lines(Cols, Insert),
      { "sheet": "S", "at": 1, "count": 2, "base": 7, "deleted": 7 },
    ),
  ])
  assert_eq(del.redo, [
    (
      @view.Route::Lines(Cols, Delete),
      { "sheet": "S", "at": 1, "count": 2, "base": 7 },
    ),
  ])
  let blocked = line_step_of_reply(
    @view.Route::Lines(Rows, Delete),
    { "sheet": "S", "at": 2 },
    edited_reply(5, Delete(axis=Rows, at=2, count=1, across=Whole), None),
  )
  assert_true(blocked is None)
  let hid = line_step_of_reply(
    @view.Route::Hidden(Rows),
    { "sheet": "S", "at": 1, "count": 3, "hidden": true },
    hid_reply(6, true, [
      { at: 1, count: 1, hidden: false, },
      { at: 2, count: 2, hidden: true, },
    ]),
  ).unwrap()
  assert_eq(hid.undo.map(p => p.1), [
    {
      "at": 1,
      "count": 1,
      "hidden": false,
      "expect": true,
      "sheet": "S",
      "base": 6,
    },
    {
      "at": 2,
      "count": 2,
      "hidden": true,
      "expect": true,
      "sheet": "S",
      "base": 6,
    },
  ])
  assert_true(
    line_step_of_reply(@view.Route::Hidden(Rows), {}, hid_reply(6, true, []))
    is None,
  )
  let widths : Json = {
    "sheet": "S",
    "widths": [{ "at": 4, "count": 1, "width": 8 }, { "at": 0, "width": 15 }],
  }
  let sized = (version : Int32) => {
    LineReply::Sized({
      version,
      sheet: "S",
      axis: Cols,
      single: None,
      before: [
        {
          at: 4,
          count: 1,
          to: { size: Some(20), expect: Some(Some(8)), fit: false, },
        },
        {
          at: 0,
          count: 1,
          to: { size: None, expect: Some(Some(15)), fit: false, },
        },
      ],
      skipped: [],
    })
  }
  let size = line_step_of_reply(@view.Route::Size(Cols), widths, sized(8)).unwrap()
  assert_eq(size.undo, [
    (
      @view.Route::Size(Cols),
      {
        "sheet": "S",
        "widths": [
          { "at": 4, "count": 1, "width": 20, "expect": 8 },
          { "at": 0, "count": 1, "width": null, "expect": 15 },
        ],
        "base": 8,
      },
    ),
  ])
  // 版が本文の base から上がらない（同じ幅の書き直し）なら歩にしない
  assert_true(
    line_step_of_reply(
      @view.Route::Size(Cols),
      { "sheet": "S", "widths": [{ "at": 4, "width": 20 }], "base": 8 },
      sized(8),
    )
    is None,
  )
  assert_eq(size.redo, [
    (
      @view.Route::Size(Cols),
      {
        "sheet": "S",
        "widths": [
          { "at": 4, "count": 1, "width": 8 },
          { "at": 0, "width": 15 },
        ],
        "base": 8,
      },
    ),
  ])
}

///|
test "next_line_step: 挿入と削除は最後の返事の undo を逆の本文にし、ほかは base を替え、やり直した削除が戻せなければ None" {
  let step : LineStep = {
    sheet: "S",
    undo: [
      (
        @view.Route::Lines(Rows, Insert),
        { "sheet": "S", "at": 2, "count": 1, "base": 5, "deleted": 5 },
      ),
    ],
    redo: [
      (
        @view.Route::Lines(Rows, Delete),
        { "sheet": "S", "at": 2, "count": 1, "base": 5 },
      ),
    ],
    layout: 5,
  }
  let hid : LineStep = {
    sheet: "S",
    undo: [
      (
        @view.Route::Hidden(Rows),
        { "sheet": "S", "at": 1, "hidden": false, "base": 3 },
      ),
    ],
    redo: [
      (
        @view.Route::Hidden(Rows),
        { "sheet": "S", "at": 1, "hidden": true, "base": 3 },
      ),
    ],
    layout: 3,
  }
  // (名前, 歩, undo か, 最後の返事の版, 最後の返事, 次の歩の (undo, redo))
  let cases : Array[
    (
      String,
      LineStep,
      Bool,
      Int32,
      LineReply,
      (Array[(@view.Route, Json)], Array[(@view.Route, Json)])?,
    ),
  ] = [
    (
      "削除を戻すと、redo は挿入の返事の undo（削除）",
      step,
      true,
      6,
      edited_reply(
        6,
        Insert(axis=Rows, at=2, count=1, across=Whole),
        Some({
          sheet: "S",
          edit: Delete(axis=Rows, at=2, count=1, across=Whole),
          base: Some(6),
          deleted: None,
          drop_comments: false,
        }),
      ),
      Some(
        (
          [
            (
              @view.Route::Lines(Rows, Insert),
              { "sheet": "S", "at": 2, "count": 1, "base": 6, "deleted": 5 },
            ),
          ],
          [
            (
              @view.Route::Lines(Rows, Delete),
              { "sheet": "S", "at": 2, "count": 1, "base": 6 },
            ),
          ],
        ),
      ),
    ),
    (
      "削除をやり直すと、undo は新しい控えの版を指す",
      step,
      false,
      7,
      edited_reply(
        7,
        Delete(axis=Rows, at=2, count=1, across=Whole),
        Some({
          sheet: "S",
          edit: Insert(axis=Rows, at=2, count=1, across=Whole),
          base: Some(7),
          deleted: Some(7),
          drop_comments: false,
        }),
      ),
      Some(
        (
          [
            (
              @view.Route::Lines(Rows, Insert),
              { "sheet": "S", "at": 2, "count": 1, "base": 7, "deleted": 7 },
            ),
          ],
          [
            (
              @view.Route::Lines(Rows, Delete),
              { "sheet": "S", "at": 2, "count": 1, "base": 7 },
            ),
          ],
        ),
      ),
    ),
    (
      "やり直した削除が戻せなければ積まない",
      step,
      false,
      7,
      edited_reply(7, Delete(axis=Rows, at=2, count=1, across=Whole), None),
      None,
    ),
    (
      "隠すは base を替える",
      hid,
      true,
      4,
      hid_reply(4, false, []),
      Some(
        (
          [
            (
              @view.Route::Hidden(Rows),
              { "sheet": "S", "at": 1, "hidden": false, "base": 4 },
            ),
          ],
          [
            (
              @view.Route::Hidden(Rows),
              { "sheet": "S", "at": 1, "hidden": true, "base": 4 },
            ),
          ],
        ),
      ),
    ),
    (
      "隠すをやり直しても、両方の base を替える",
      hid,
      false,
      5,
      hid_reply(5, true, []),
      Some(
        (
          [
            (
              @view.Route::Hidden(Rows),
              { "sheet": "S", "at": 1, "hidden": false, "base": 5 },
            ),
          ],
          [
            (
              @view.Route::Hidden(Rows),
              { "sheet": "S", "at": 1, "hidden": true, "base": 5 },
            ),
          ],
        ),
      ),
    ),
  ]
  for c in cases {
    assert_eq(
      next_line_step(c.1, c.2, c.3, c.4).map(s => (s.undo, s.redo)),
      c.5,
      msg=c.0,
    )
  }
}

///|
test "delete_blocked と restore_skipped_text: undo が null の削除だけ戻せない、書き戻さなかった数を伝える" {
  let del : @core.LineEdit = Delete(axis=Cols, at=0, count=1, across=Whole)
  let ins : @core.LineEdit = Insert(axis=Cols, at=0, count=1, across=Whole)
  let back : @view.RowsBody = {
    sheet: "S",
    edit: ins,
    base: Some(1),
    deleted: Some(1),
    drop_comments: false,
  }
  assert_eq(
    delete_blocked(edited_reply(1, del, None, undo_blocked="表に掛かる")),
    Some("この削除は元に戻せない（表に掛かる）"),
  )
  assert_eq(
    delete_blocked(edited_reply(1, del, None)),
    Some("この削除は元に戻せない"),
  )
  assert_eq(delete_blocked(edited_reply(1, ins, None)), None)
  assert_eq(delete_blocked(edited_reply(1, del, Some(back))), None)
  assert_eq(
    restore_skipped_text(
      edited_reply(1, ins, None, restored={ comments: [], skipped: [], }),
    ),
    None,
  )
  assert_eq(
    restore_skipped_text(
      edited_reply(1, ins, None, restored={
        comments: [],
        skipped: [
          Part(sheet=None, part="names"),
          Formula(sheet="S", at=@core.CellRef::parse("A1").unwrap()),
        ],
      }),
    ),
    Some(
      "削除を元に戻したが、削除の後にほかで変わった 2 か所（結合、規則、名前、式など）は書き戻さなかった",
    ),
  )
}

///|
test "行と列の 1 歩: 行の編集では捨てず（送るときに pop_sendable が決める）、シートの編集では捨てる" {
  let line : @core.LineEdit = Insert(axis=Rows, at=0, count=1, across=Whole)
  let step = () => {
    Step::Lines({
      sheet: "S",
      undo: [
        (
          @view.Route::Lines(Rows, Delete),
          { "sheet": "S", "at": 0, "count": 1, "base": 5 },
        ),
      ],
      redo: [
        (
          @view.Route::Lines(Rows, Insert),
          { "sheet": "S", "at": 0, "count": 1, "base": 5 },
        ),
      ],
      layout: 5,
    })
  }
  // (名前, 編集, 残るか)
  let cases : Array[(String, (History) -> Int32, Bool)] = [
    ("同じシートの行の編集", h => h.shift_lines("S", line), true),
    ("ほかのシートの行の編集", h => h.shift_lines("T", line), true),
    // シートの編集は、どのシートのどの編集でも捨てる。代表に、ほかのシートの名前の変更
    (
      "ほかのシートの名前の変更",
      h => h.apply_sheet_edit(Rename(from="U", to="U2"), sheets=[]),
      false,
    ),
    // 並べ替えは番地を変えないので、行と列の歩を残す
    (
      "シートの並べ替え",
      h => h.apply_sheet_edit(Move(name="S", from=0, to=1), sheets=["S", "T"]),
      true,
    ),
  ]
  for c in cases {
    let h : History = { undo: [step()], redo: [step()], }
    let dropped = (c.1)(h)
    assert_eq(h.undo.length() == 1, c.2, msg=c.0)
    assert_eq(dropped, if c.2 { 0 } else { 2 }, msg=c.0)
  }
}

///|
test "pop_sendable: 並びの版が same_rows にあるか、最後の event より後の歩を送り、ほかは捨てる" {
  let lines = (made : Int32) => {
    Step::Lines({ sheet: "S", undo: [], redo: [], layout: made, })
  }
  let sorted = (base : Int32?) => {
    Step::Sort({
      sheet: "S",
      range: @core.Range::parse("A1:B3").unwrap(),
      how: Rows([2, 1, 3]),
      restore: [],
      base,
      undoes: None,
    })
  }
  let moved = (base : Int32?) => {
    match move_step("S") {
      Move(b) => Step::Move({ ..b, base, })
      s => s
    }
  }
  // (名前, 歩, 版 5 で same_rows [5, 2] の event の後に送れるか)
  let cases : Array[(String, Step, Bool)] = [
    ("この版の行の歩", lines(5), true),
    ("event より後に届いた返事の行の歩", lines(6), true),
    // 上の歩を元に戻して、番地がこの歩を作ったときの並びに戻った
    ("same_rows にある前の版の行の歩", lines(2), true),
    ("same_rows に無い前の版の行の歩", lines(4), false),
    ("same_rows にある版の並べ替え", sorted(Some(2)), true),
    ("same_rows に無い版の並べ替え", sorted(Some(4)), false),
    ("版の無い並べ替え", sorted(None), true),
    ("same_rows にある版の移動", moved(Some(2)), true),
    ("same_rows に無い版の移動", moved(Some(4)), false),
    ("版の無い移動", moved(None), true),
    ("書き込み", write_of("S", [], fit=[]), true),
  ]
  for c in cases {
    for undo in [true, false] {
      // 送れない歩の下に、送れる書き込みを積む。捨てた後に、その書き込みを取り出す
      let below = write_of("T", [], fit=[])
      let h : History = if undo {
        { undo: [below, c.1], redo: [], }
      } else {
        { undo: [], redo: [below, c.1], }
      }
      let (step, dropped) = h.pop_sendable(if undo { Undo } else { Redo }, {
        version: 5,
        same: [5, 2],
      })
      let msg = "\{c.0} \{undo}"
      // 送れる歩なら、その歩を取り出して下の書き込みが残る。送れなければ捨てて、下の書き込みを取り出す
      let rest = h.undo.length() + h.redo.length()
      assert_eq((step is Some(_), rest), (true, if c.2 { 1 } else { 0 }), msg~)
      assert_eq(dropped, if c.2 { 0 } else { 1 }, msg~)
    }
  }
}

///|
/// 行 row を、既定の高さ（null）から 25.5 に伸ばした fit。
fn grown_fit(row : Int32) -> RowFit {
  {
    row,
    undo: { size: None, expect: Some(Some(25.5)), fit: false, },
    redo: { size: Some(25.5), expect: None, fit: true, },
  }
}

///|
test "row_fits_of_reply と with_fit: 伸ばした行ごとに戻す大きさと進める大きさを読み、伸ばさなかった行は入れない" {
  let body = @view.SizeBody::single(
    "S",
    Rows,
    { at: 3, count: 1, to: { size: Some(25.5), expect: None, fit: true, }, },
    Some(8),
  )
  let reply = (before : Json) => {
    let j : Json = {
      "version": 9,
      "sheet": "S",
      "before": before,
      "skipped": [],
    }
    j
  }
  // (名前, 返事, 伸ばした行)
  let cases : Array[(String, Json, Array[RowFit])] = [
    (
      "既定の行を伸ばした",
      reply([{ "at": 3, "count": 1, "height": null, "expect": 25.5 }]),
      [grown_fit(3)],
    ),
    (
      "中身に合わせた行を伸ばした。戻すと中身に合わせた高さに戻す",
      reply([{ "at": 3, "count": 1, "height": 15, "expect": 25.5, "fit": true }]),
      [
        {
          ..grown_fit(3),
          undo: { size: Some(15.0), expect: Some(Some(25.5)), fit: true, },
        },
      ],
    ),
    (
      "手で決めた高さの行なので、サーバーが飛ばした",
      {
        "version": 8,
        "sheet": "S",
        "before": [],
        "skipped": [{ "at": 3, "count": 1, "height": 40, "why": "custom" }],
      },
      [],
    ),
    (
      "もう同じ高さだった。ほかの書き手で版は上がっている",
      reply([
        { "at": 3, "count": 1, "height": 25.5, "expect": 25.5, "fit": true },
      ]),
      [],
    ),
  ]
  for c in cases {
    assert_eq(row_fits_of_reply(body, c.1), c.2, msg=c.0)
    let step = with_fit(step_at("S", [3]), body, c.1)
    assert_eq(written_of(step).map(w => w.at.row), [3], msg=c.0)
    assert_true(step is Write({ fit, .. }) && fit == c.2, msg=c.0)
  }
  // 値の書き込みでない歩には付けない
  let lines = Step::Lines({ sheet: "S", undo: [], redo: [], layout: 1, })
  assert_true(with_fit(lines, body, cases[0].1) is Lines(_))
}

///|
test "shift_fits: 行全体の編集で fit の行をずらし、fit の行が消えたら None。帯と列の編集では動かさない" {
  let fits = [grown_fit(3), grown_fit(6)]
  let rows = (r : Array[RowFit]?) => r.map(r => r.map(f => f.row))
  // (名前, 編集, 後の行)
  let cases : Array[(String, @core.LineEdit, Array[Int32]?)] = [
    (
      "上に 2 行入れた",
      Insert(axis=Rows, at=3, count=2, across=Whole),
      Some([5, 8]),
    ),
    (
      "すぐ下に入れた",
      Insert(axis=Rows, at=4, count=1, across=Whole),
      Some([3, 7]),
    ),
    (
      "上の行を消した",
      Delete(axis=Rows, at=0, count=2, across=Whole),
      Some([1, 4]),
    ),
    (
      "fit の行を消した",
      Delete(axis=Rows, at=3, count=1, across=Whole),
      None,
    ),
    (
      "2 行のうち 1 行を消した",
      Delete(axis=Rows, at=6, count=1, across=Whole),
      None,
    ),
    (
      "帯の行の挿入は行の高さを動かさない",
      Insert(axis=Rows, at=0, count=1, across=Band(first=0, last=2)),
      Some([3, 6]),
    ),
    (
      "列の挿入",
      Insert(axis=Cols, at=0, count=1, across=Whole),
      Some([3, 6]),
    ),
  ]
  for c in cases {
    assert_eq(rows(shift_fits(fits, c.1)), c.2, msg=c.0)
  }
  // 挿入の後に同じ所を消すと、元の行に戻る
  let rng = @random.Rand::chacha8(seed=b"xcel-row-fit-shift-seed-32-byte!")
  for _ in 0..<200 {
    let at = rng.uint(limit=10).reinterpret_as_int()
    let count = rng.uint(limit=3).reinterpret_as_int() + 1
    let across : @core.Across = if rng.uint(limit=2) == 0 {
      Whole
    } else {
      Band(first=0, last=3)
    }
    let ins = shift_fits(fits, Insert(axis=Rows, at~, count~, across~))
    let back = ins.bind(f => {
      shift_fits(f, Delete(axis=Rows, at~, count~, across~))
    })
    assert_eq(back, Some(fits), msg="at=\{at} count=\{count}")
  }
}

///|
test "fit_body: 今の行の番号と今の並びの版で、元に戻すかやり直すの本文を組む" {
  // (名前, fit, 向き, 本文)
  let cases : Array[(String, Array[RowFit], Revert, Json)] = [
    (
      "元に戻す",
      [grown_fit(3)],
      Undo,
      {
        "sheet": "S",
        "at": 3,
        "count": 1,
        "height": null,
        "expect": 25.5,
        "base": 12,
      },
    ),
    (
      "やり直す",
      [grown_fit(3)],
      Redo,
      {
        "sheet": "S",
        "at": 3,
        "count": 1,
        "height": 25.5,
        "fit": true,
        "base": 12,
      },
    ),
    (
      "複数の行は行の順に並べる",
      [grown_fit(6), grown_fit(5)],
      Redo,
      {
        "sheet": "S",
        "heights": [
          { "at": 5, "count": 1, "height": 25.5, "fit": true },
          { "at": 6, "count": 1, "height": 25.5, "fit": true },
        ],
        "base": 12,
      },
    ),
  ]
  for c in cases {
    assert_eq(fit_body("S", c.1, c.2, 12).to_json(), c.3, msg=c.0)
  }
}

///|
test "値と高さの 1 歩: 行とシートの編集で高さを書いたセルと同じく扱い、並びが古くても高さ付きで送る" {
  let both = () => {
    write_of("S", written_of(step_at("S", [3])), fit=[grown_fit(3)])
  }
  let fit_rows = (s : Step?) => {
    match s {
      Some(Write(w)) => Some((w.sheet, w.fit.map(f => f.row)))
      _ => None
    }
  }
  // (名前, 出来事, 捨てた数, 残った歩のシートと fit の行, 書いたセルの行)
  let cases : Array[
    (
      String,
      (History) -> Int32,
      Int32,
      (String, Array[Int32])?,
      Array[(String, Array[Int32])],
    ),
  ] = [
    (
      "ほかのシートの行の挿入では変えない",
      h => h.shift_lines("T", Insert(axis=Rows, at=0, count=1, across=Whole)),
      0,
      Some(("S", [3])),
      [("S", [3])],
    ),
    (
      "同じシートの上の行の挿入で、セルと高さをずらす",
      h => h.shift_lines("S", Insert(axis=Rows, at=0, count=1, across=Whole)),
      0,
      Some(("S", [4])),
      [("S", [4])],
    ),
    (
      "帯の挿入はセルだけをずらす",
      h => {
        h.shift_lines(
          "S",
          Insert(axis=Rows, at=0, count=1, across=Band(first=0, last=5)),
        )
      },
      0,
      Some(("S", [3])),
      [("S", [4])],
    ),
    (
      "書いた行の削除で捨てる",
      h => h.shift_lines("S", Delete(axis=Rows, at=3, count=1, across=Whole)),
      1,
      None,
      [],
    ),
    (
      "シートの名前の変更で、高さも残す",
      h => h.apply_sheet_edit(Rename(from="S", to="R"), sheets=["S"]),
      0,
      Some(("R", [3])),
      [("R", [3])],
    ),
    (
      "シートの削除で捨てる",
      h => h.apply_sheet_edit(Delete(name="S"), sheets=["S", "T"]),
      1,
      None,
      [],
    ),
  ]
  for c in cases {
    let h : History = { undo: [both()], redo: [], }
    assert_eq((c.1)(h), c.2, msg=c.0)
    assert_eq(step_rows(h.undo), c.4, msg=c.0)
    // 作った版（4）は same_rows に無い。値の歩は並びの版を持たないので、高さ付きで送る
    let (step, dropped) = h.pop_sendable(Undo, { version: 6, same: [6], })
    assert_eq((fit_rows(step), dropped), (c.3, 0), msg=c.0)
  }
}

///|
test "History::replace: 元に戻すの列の同じ歩を差し替え、その後に積んだ歩の順を保つ" {
  let first = step_at("S", [1])
  let second = step_at("S", [2])
  let h : History = { undo: [first, second], redo: [], }
  h.replace(first, step_at("S", [7]))
  assert_eq(step_rows(h.undo), [("S", [7]), ("S", [2])])
  // 列に無い歩（その間に捨てた）は何もしない
  h.replace(step_at("S", [7]), step_at("S", [9]))
  assert_eq(step_rows(h.undo), [("S", [7]), ("S", [2])])
}

///|
test "shift_lines: 版を持つ移動と並べ替えの歩は残し（送るときに pop_sendable が決める）、版の無い移動は触れれば捨てる" {
  let lines = (layout : Int32) => {
    Step::Lines({ sheet: "S", undo: [], redo: [], layout, })
  }
  let sorted = (base : Int32?) => {
    Step::Sort({
      sheet: "S",
      range: @core.Range::parse("A1:B3").unwrap(),
      how: Rows([2, 1, 3]),
      restore: [],
      base,
      undoes: None,
    })
  }
  let moved = (base : Int32?) => {
    match move_step("S") {
      Move(b) => Step::Move({ ..b, base, })
      s => s
    }
  }
  let line : @core.LineEdit = Insert(axis=Rows, at=0, count=1, across=Whole)
  // (名前, 歩, 同じシートの行の編集の後に残るか)
  let cases : Array[(String, Step, Bool)] = [
    ("行の歩", lines(2), true),
    ("版のある並べ替え", sorted(Some(2)), true),
    ("版のある移動", moved(Some(2)), true),
    // 版を持たない移動（画面が作る revert_request）は、編集したシートに触れれば捨てる
    ("版の無い移動", moved(None), false),
  ]
  for c in cases {
    let h : History = { undo: [c.1], redo: [], }
    h.shift_lines("S", line) |> ignore
    assert_eq(h.undo.length() == 1, c.2, msg=c.0)
  }
}

///|
/// 書き込みの 1 歩（版は 0）。
fn write_of(
  sheet : String,
  written : Array[@view.Written],
  fit~ : Array[RowFit],
) -> Step {
  Write({ sheet, written, version: 0, fit, })
}

///|
test "LineReply::read: 送った口で読む型を決め、行と列でない口は読まない" {
  let lines = edited_reply(
    2,
    Insert(axis=Rows, at=0, count=1, across=Whole),
    Some({
      sheet: "S",
      edit: Delete(axis=Rows, at=0, count=1, across=Whole),
      base: Some(2),
      deleted: None,
      drop_comments: false,
    }),
  )
  guard lines is Edited(l) else { fail("挿入の返事") }
  let hid = hid_reply(2, true, [])
  guard hid is Hid(h) else { fail("隠すの返事") }
  let size : @view.SizeReply = {
    version: 2,
    sheet: "S",
    axis: Rows,
    single: None,
    before: [],
    skipped: [],
  }
  // (行, 口, 返事, 読めるか)
  let cases : Array[(String, @view.Route, Json, Bool)] = [
    ("大きさ", Size(Rows), size.to_json(), true),
    ("隠す", Hidden(Rows), h.to_json(), true),
    ("行の挿入", Lines(Rows, Insert), l.to_json(), true),
    ("セルの挿入", ShiftCells(Insert), l.to_json(), true),
    ("隠すの口に大きさの返事", Hidden(Rows), size.to_json(), false),
    ("行と列でない口", Set, l.to_json(), false),
  ]
  for c in cases {
    assert_eq(LineReply::read(c.1, c.2) is Ok(_), c.3, msg=c.0)
  }
}

///|
test "line_reply_note: 捨てた歩の知らせを先に、戻せない削除か書き戻さなかったセルを後につなぐ" {
  let del : @core.LineEdit = Delete(axis=Rows, at=2, count=1, across=Whole)
  let ins : @core.LineEdit = Insert(axis=Rows, at=2, count=1, across=Whole)
  let blocked = Ok(edited_reply(3, del, None))
  let restored = Ok(
    edited_reply(3, ins, None, restored={
      comments: [],
      skipped: [Part(sheet=None, part="names")],
    }),
  )
  let skipped_note = "削除を元に戻したが、削除の後にほかで変わった 1 か所（結合、規則、名前、式など）は書き戻さなかった"
  // (行, 捨てた歩, 返事, 帯の知らせ)
  let cases : Array[(String, String?, Result[LineReply, String], String?)] = [
    (
      "捨てた歩あり、やり直した削除が戻せない",
      Some("D"),
      blocked,
      Some("D。この削除は元に戻せない"),
    ),
    (
      "捨てた歩なし、書き戻さなかったセル",
      None,
      restored,
      Some(skipped_note),
    ),
    ("どちらも無し", None, Ok(hid_reply(3, true, [])), None),
    (
      "読めない返事",
      Some("D"),
      Err("version が無い"),
      Some(
        "D。書き込みの返事を読めなかった（version が無い）ので、続けて元に戻すかやり直すことはできない。xcel-serve と画面を同じ版でビルドし直す",
      ),
    ),
  ]
  for c in cases {
    assert_eq(line_reply_note(c.1, c.2), c.3, msg=c.0)
  }
}

///|
test "FitReverted::lists: 2 段の送りの結果ごとに、反対の列に積む歩と元の列に戻す歩を決める" {
  let w : WriteStep = {
    sheet: "S",
    written: written_of(step_at("S", [3])),
    version: 4,
    fit: [grown_fit(3)],
  }
  let back = write_of("S", written_of(step_at("S", [3])), fit=[])
  let with_fit = write_of("S", written_of(step_at("S", [3])), fit=[grown_fit(3)])
  let heights = Step::Lines(fit_line_step("S", [grown_fit(3)], 6))
  // (名前, 結果, 今の並びが取り出したときと同じか, 反対の列に積む, 元の列に戻す)
  let cases : Array[(String, FitReverted, Bool, Array[Step], Array[Step])] = [
    (
      "初めの送りが断られたら、歩をそのまま戻す",
      Refused,
      true,
      [],
      [Write(w)],
    ),
    (
      "元に戻すで値だけが断られたら、値の歩を戻し、戻した高さだけの歩を積む",
      HeightsOnly,
      true,
      [heights],
      [Write({ ..w, fit: [], })],
    ),
    (
      "やり直すで高さだけが断られたら、値の歩だけを積む",
      ValueOnly(back),
      true,
      [back],
      [],
    ),
    (
      "両方通ったら、値の歩に高さを付けて積む",
      Both(back),
      true,
      [with_fit],
      [],
    ),
    (
      "送っている間に行が動いたら、高さを付けない",
      Both(back),
      false,
      [back],
      [],
    ),
  ]
  // Step は比べられないので、種類、シート、書いたセルの行、fit の行、送る本文の組で比べる
  let show = (list : Array[Step]) => {
    list.map(st => {
      match st {
        Write(w) =>
          (
            "Write",
            w.sheet,
            w.written.map(x => x.at.row),
            w.fit.map(f => f.row),
            [],
          )
        Lines(l) =>
          (
            "Lines",
            l.sheet,
            [],
            [],
            (l.undo + l.redo).map(u => u.1.stringify()),
          )
        _ => ("other", "", [], [], [])
      }
    })
  }
  for c in cases {
    let (pushed, kept) = c.1.lists(w, 6, same=c.2)
    assert_eq((show(pushed), show(kept)), (show(c.3), show(c.4)), msg=c.0)
  }
}

///|
test "layout_after_event: 古い event は覚えず、新しい event の並びを今の並びにする" {
  let now : @view.RowsLayout = { version: 5, same: [5, 2], }
  // (名前, 届いた並び, 次)
  let cases : Array[(String, @view.RowsLayout, @view.RowsLayout)] = [
    (
      "後の event",
      { version: 7, same: [7, 5], },
      { version: 7, same: [7, 5], },
    ),
    (
      "同じ版の event",
      { version: 5, same: [5], },
      { version: 5, same: [5], },
    ),
    ("古い event は覚えない", { version: 4, same: [4], }, now),
  ]
  for c in cases {
    assert_eq(layout_after_event(now, c.1), c.2, msg=c.0)
  }
}

///|
test "シートの並べ替えの 1 歩: 返事から作り、元の位置へ戻す本文を送り、同じ位置の返事は積まない" {
  let reply = (from : Int32, to : Int32, undoable : Bool) => {
    @view.SheetReply::{
      version: 4,
      edit: Move(name="S", from~, to~),
      sheets: ["S", "T"],
      changed: 0,
      comments_removed: [],
      layout: None,
      undoable,
    }.to_json()
  }
  guard step_of_reply(SheetMoveApi, reply(1, 0, true)) is Some(step) else {
    fail("歩にならない")
  }
  assert_true(step is SheetMove(sheet="S", from=1, to=0))
  assert_eq(
    revert_request(step),
    @view.SheetBody::Move(sheet="S", to=1, base=None).to_json(),
  )
  assert_true(step.api() is SheetMoveApi)
  assert_true(step_of_reply(SheetMoveApi, reply(0, 0, true)) is None)
  // 3D 参照の端を書き換えた並べ替えは、逆の並べ替えで元に戻らないので積まない
  assert_true(step_of_reply(SheetMoveApi, reply(1, 0, false)) is None)
  assert_true(skipped_text(SheetMoveApi, reply(1, 0, false)) is Some(_))
  assert_true(skipped_text(SheetMoveApi, reply(1, 0, true)) is None)
  // 並べ替えた歩は、後で同じシートの名前を変えると新しい名前で戻す
  let h : History = { undo: [step], redo: [], }
  h.apply_sheet_edit(Rename(from="S", to="R"), sheets=["R", "T"]) |> ignore
  assert_true(h.undo is [SheetMove(sheet="R", from=1, to=0)])
}

///|
test "sheet_drop_index: タブの間に落とした所から、全部の並びの移した後の位置を決め、動かなければ None" {
  let all = ["A", "h1", "B", "C", "h2", "D"]
  let visible = ["A", "B", "C", "D"]
  // (名前, 動かすタブ, 落とす隙間, 位置)
  let cases : Array[(String, Int32, Int32, Int32?)] = [
    ("先頭へ", 3, 0, Some(0)),
    ("最後へ", 0, 4, Some(5)),
    // 隠したシートは前の見えるタブとの前後を保ち、落としたシートは前の見えるタブのすぐ後に入る
    ("C を A の後ろへ（h1 より前）", 2, 1, Some(1)),
    ("A を B の後ろへ（h1 は B の前に残る）", 0, 2, Some(2)),
    ("A を C の後ろへ（h2 より前）", 0, 3, Some(3)),
    // 自分の両隣の隙間は動かない
    ("B を自分の前へ", 1, 1, None),
    ("B を自分の後ろへ", 1, 2, None),
    ("A を先頭へ", 0, 0, None),
    ("無いタブ", 9, 0, None),
  ]
  for c in cases {
    let (what, moving, slot, want) = c
    assert_eq(sheet_drop_index(all, visible, moving, slot), want, msg=what)
  }
  // 先頭が隠したシートなら、先頭へ落とすと最初の見えるタブのすぐ前（隠したシートの後ろ）
  assert_eq(sheet_drop_index(["h", "A", "B"], ["A", "B"], 1, 0), Some(1))
}

///|
test "History::apply_sheet_edit: 並べ替えの歩の戻す位置を、ほかの削除と並べ替えに合わせてずらし、自分の並べ替えでは動かさない" {
  // 歩: S を 3 から 0 へ移した（今の並び S A h B C）
  let before = ["S", "A", "h", "B", "C"]
  // (名前, 編集, 編集の前の並び, 後の歩の from と to)
  let cases : Array[(String, @core.SheetEdit, Array[String], (Int32, Int32))] = [
    ("前のシートを消す", Delete(name="A"), before, (2, 0)),
    ("後ろのシートを消す", Delete(name="C"), before, (3, 0)),
    (
      "末尾を消して戻す位置が外に出る",
      Delete(name="C"),
      ["S", "A", "B", "C"],
      (2, 0),
    ),
    (
      "ほかのシートを先頭へ",
      Move(name="C", from=4, to=0),
      before,
      (4, 1),
    ),
    ("S 自身を後ろへ", Move(name="S", from=0, to=2), before, (3, 2)),
    ("足す", Add(name="N"), before, (3, 0)),
    // 歩を積んだ後に、その並べ替えの event が届いた（編集の前の並びでは S が 3 にある）
    (
      "自分の並べ替えの event",
      Move(name="S", from=3, to=0),
      ["A", "h", "B", "S", "C"],
      (3, 0),
    ),
  ]
  for c in cases {
    let (what, edit, sheets, want) = c
    let h : History = { undo: [SheetMove(sheet="S", from=3, to=0)], redo: [], }
    h.apply_sheet_edit(edit, sheets~) |> ignore
    guard h.undo is [SheetMove(from~, to~, ..)] else { fail(what) }
    assert_eq((from, to), want, msg=what)
  }
}

///|
test "History::apply_sheet_edit: 並べ替えでは、隠したシートも数えた並びで 3D 参照の端を書き換える" {
  // 並び A h B C。B を先頭へ移すと、A:B の端が入れ替わり、端の B を内側の隣 h に替える
  let x : @view.Written = {
    at: { row: 0, col: 0, },
    before: Formula("SUM(A:B!A1)"),
    after: Value(Number(1.0)),
    style_before: None,
    style_after: None,
    before_kind: None,
  }
  let h : History = { undo: [write_of("C", [x], fit=[])], redo: [], }
  h.apply_sheet_edit(Move(name="B", from=2, to=0), sheets=["A", "h", "B", "C"])
  |> ignore
  assert_eq(written_of(h.undo[0]).map(w => w.before), [Formula("SUM(A:h!A1)")])
}
