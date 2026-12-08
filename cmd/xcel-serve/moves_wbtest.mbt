///|
fn send_move(
  s : State,
  e : Edits,
  cs : @comment.Comments,
  body : Json,
  writer~ : Writer = Agent,
) -> (Int32, Json, Bool) {
  let (status, reply, changed) = post_move(s, e, cs, body.stringify(), writer~)
  // 通った返事は、画面が読む型（@view.MoveReply）で読めること
  if status == 200 && @view.MoveReply::of_json(reply) is Err(m) {
    abort("MoveReply で読めない: " + m)
  }
  (status, reply, changed)
}

///|
/// 返事の undo（画面が元に戻すときに送る本文）。
fn undo_of(reply : Json) -> Json {
  let undo = get(reply, "undo")
  guard undo is Object(_) else { abort("undo が無い") }
  undo
}

///|
test "move は同じシートの範囲を 1 つの版で動かし、指す式を書き換え、返事に undo を付ける" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let _ = cs.add(
    sheet="Zeta",
    range=@core.Range::parse("A1").unwrap(),
    text="t",
    at="t1",
  )
  let (status, reply, changed) = send_move(s, e, cs, {
    "sheet": "zeta",
    "from": "a1:a2",
    "to": "E1",
  })
  assert_eq(status, 200)
  assert_true(changed)
  assert_eq(reply, {
    "version": 1,
    "sheet": "Zeta",
    "from": "A1:A2",
    "to_sheet": "Zeta",
    "to": "E1:E2",
    "changed": get(reply, "changed"),
    "restored": { "written": [], "skipped": [] },
    "comments_moved": ["c1"],
    "circular": [],
    "undo": {
      "sheet": "Zeta",
      "from": "E1:E2",
      "to": "A1",
      "expect": [],
      "moved": 1,
      "base": 1,
      "undoes": 1,
    },
    "same_rows": [1],
  })
  assert_eq(entry_at(s, "Zeta", "A1"), Value(Empty))
  assert_eq(entry_at(s, "Zeta", "E1"), Value(Number(1.0)))
  assert_eq(entry_at(s, "Zeta", "B1"), Formula("E1+1"))
  assert_eq(entry_at(s, "Alpha", "A1"), Formula("Zeta!E1*10"))
  assert_eq(shown(s, "Alpha", "A1"), "10")
  // 範囲ごと動いた配列数式の参照も動く
  assert_eq(entry_at(s, "Zeta", "C1"), Formula("E1:E2"))
  assert_eq(cs.get("c1").map(c => c.range.to_a1()), Some("E1"))
  assert_eq((e.version.now, e.layout.version), (1, 1))
}

///|
test "move の undo は、上書きしたセルと #REF! にした式を戻し、undo の返事の undo でやり直す" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let body = "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"D1\",\"value\":7}]}"
  assert_eq(send(s, e, body).0, 200)
  let body = "{\"sheet\":\"Alpha\",\"cells\":[{\"at\":\"B1\",\"formula\":\"Zeta!D1+1\"}]}"
  assert_eq(send(s, e, body).0, 200)
  // A1:A2 を D1 へ: D1 の 7 は上書きで消え、それを読む Alpha!B1 は #REF! になる
  let (status, moved, _) = send_move(s, e, cs, {
    "sheet": "Zeta",
    "from": "A1:A2",
    "to": "D1",
  })
  assert_eq(status, 200)
  let after = () => {
    [
      entry_at(s, "Zeta", "A1"),
      entry_at(s, "Zeta", "D1"),
      entry_at(s, "Zeta", "B1"),
      entry_at(s, "Alpha", "B1"),
    ]
  }
  let moved_state = after()
  assert_eq(moved_state, [
    Value(Empty),
    Value(Number(1.0)),
    Formula("D1+1"),
    Formula("#REF!+1"),
  ])
  let (status, undone, _) = send_move(
    s,
    e,
    cs,
    undo_of(moved),
    writer=Human(client="web"),
  )
  assert_eq(status, 200)
  assert_eq(after(), [
    Value(Number(1.0)),
    Value(Number(7.0)),
    Formula("A1+1"),
    Formula("Zeta!D1+1"),
  ])
  assert_eq(shown(s, "Alpha", "B1"), "8")
  // 移動と restore は 1 つの版
  assert_eq(get(undone, "version"), Json::number(4.0))
  let (status, _, _) = send_move(
    s,
    e,
    cs,
    undo_of(undone),
    writer=Human(client="web"),
  )
  assert_eq(status, 200)
  assert_eq(after(), moved_state)
}

///|
test "別のシートへの move は、動いた式に元のシートの名前を付け、undo で元の綴りに戻す" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let (status, moved, _) = send_move(s, e, cs, {
    "sheet": "Zeta",
    "from": "B1",
    "to_sheet": "Alpha",
    "to": "C3",
  })
  assert_eq(status, 200)
  assert_eq(entry_at(s, "Alpha", "C3"), Formula("Zeta!A1+1"))
  assert_eq(shown(s, "Alpha", "C3"), "2")
  assert_eq(entry_at(s, "Zeta", "B1"), Value(Empty))
  let (status, _, _) = send_move(
    s,
    e,
    cs,
    undo_of(moved),
    writer=Human(client="web"),
  )
  assert_eq(status, 200)
  assert_eq(entry_at(s, "Zeta", "B1"), Formula("A1+1"))
  assert_eq(entry_at(s, "Alpha", "C3"), Value(Empty))
}

///|
test "move の undo は、間にほかで変わったセルを戻さず skipped で返す" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  assert_eq(
    send(s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"D1\",\"value\":7}]}").0,
    200,
  )
  assert_eq(
    send(
      s, e, "{\"sheet\":\"Alpha\",\"cells\":[{\"at\":\"B1\",\"formula\":\"Zeta!D1+1\"}]}",
    ).0,
    200,
  )
  let (_, moved, _) = send_move(s, e, cs, {
    "sheet": "Zeta",
    "from": "A1:A2",
    "to": "D1",
  })
  // #REF! になった式を、元に戻す前に書き直す
  assert_eq(
    send(s, e, "{\"sheet\":\"Alpha\",\"cells\":[{\"at\":\"B1\",\"value\":5}]}").0,
    200,
  )
  let (status, undone, _) = send_move(
    s,
    e,
    cs,
    undo_of(moved),
    writer=Human(client="web"),
  )
  assert_eq(status, 200)
  assert_eq(entry_at(s, "Alpha", "B1"), Value(Number(5.0)))
  assert_eq(entry_at(s, "Zeta", "D1"), Value(Number(7.0)))
  let restored = get(undone, "restored")
  assert_eq(get(restored, "skipped"), [
    { "at": "B1", "why": "changed", "now": { "value": 5 }, "sheet": "Alpha" },
  ])
}

///|
test "move は断るとき何も変えず、版も上げない" {
  // (本文, 状態の番号)
  let cases : Array[(Json, Int32)] = [
    ({ "sheet": "Zeta", "from": "C2", "to": "E5" }, 409),
    ({ "sheet": "Zeta", "from": "A1", "to": "C2" }, 409),
    ({ "sheet": "Nope", "from": "A1", "to": "E5" }, 404),
    ({ "sheet": "Zeta", "from": "A1", "to_sheet": "Nope", "to": "E5" }, 404),
    ({ "sheet": "Zeta", "from": "A1:", "to": "E5" }, 400),
    ({ "sheet": "Zeta", "from": "A1:A2", "to": "A1048576" }, 400),
    ({ "sheet": "Zeta", "from": "A1", "to": "E5", "base": 3 }, 400),
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    let cs = @comment.Comments::new()
    let (status, _, changed) = send_move(s, e, cs, c.0)
    assert_eq(status, c.1, msg=c.0.stringify())
    assert_false(changed)
    assert_eq(e.version.now, 0)
    assert_eq(entry_at(s, "Zeta", "A1"), Value(Number(1.0)))
    assert_eq(entry_at(s, "Zeta", "B1"), Formula("A1+1"))
  }
}

///|
test "人の move は、元と先のセルと、動いたセルを指していて綴りの変わったほかのセルの式を人の変更の記録に入れる" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let (status, reply, _) = send_move(
    s,
    e,
    cs,
    { "sheet": "Zeta", "from": "A1", "to": "E2" },
    writer=Human(client="web"),
  )
  assert_eq(status, 200)
  let changes = get(changes_json(s, e, e.human, false), "changes")
  guard changes is Array(list) else { fail("changes が配列でない") }
  assert_eq(
    list.map(c => {
      (get(c, "sheet"), get(c, "at"), get(c, "before"), get(c, "after"))
    }),
    [
      ("Zeta", "A1", { "value": 1 }, { "value": null }),
      ("Zeta", "B1", { "formula": "A1+1" }, { "formula": "E2+1" }),
      ("Zeta", "C1", { "formula": "A1:A2" }, { "formula": "A2:E2" }),
      ("Zeta", "E2", { "value": null }, { "value": 1 }),
      ("Alpha", "A1", { "formula": "Zeta!A1*10" }, { "formula": "Zeta!E2*10" }),
    ],
  )
  // 元に戻すと、どれも動かす前の中身に戻り、一覧から消える
  assert_eq(
    send_move(s, e, cs, undo_of(reply), writer=Human(client="web")).0,
    200,
  )
  assert_eq(get(changes_json(s, e, e.human, false), "changes"), [])
}

///|
test "エージェントの move では、綴りの変わったほかのセルの式を人の変更の記録に入れない" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let (status, _, _) = send_move(s, e, cs, {
    "sheet": "Zeta",
    "from": "A1",
    "to": "E2",
  })
  assert_eq(status, 200)
  assert_eq(get(changes_json(s, e, e.human, false), "changes"), [])
}

///|
test "元と同じ所への move は何も変えず、版を上げず、流さない" {
  let s = write_state()
  let e = Edits::new()
  let (status, reply, changed) = send_move(s, e, @comment.Comments::new(), {
    "sheet": "Zeta",
    "from": "A1:B1",
    "to": "A1",
  })
  assert_eq(status, 200)
  assert_false(changed)
  assert_eq(get(reply, "undo"), Json::null())
  assert_eq((e.version.now, e.layout.version), (0, 0))
}

///|
test "move の undo は、移動で空いたセルに後から書いた中身があれば、動かさずに 409 で断る" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let (_, moved, _) = send_move(s, e, cs, {
    "sheet": "Zeta",
    "from": "A1:A2",
    "to": "E1",
  })
  assert_eq(get(get(moved, "undo"), "expect"), [])
  assert_eq(
    send(s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":99}]}").0,
    200,
  )
  let version = e.version.now
  let (status, _, changed) = send_move(
    s,
    e,
    cs,
    undo_of(moved),
    writer=Human(client="web"),
  )
  assert_eq(status, 409)
  assert_false(changed)
  assert_eq(e.version.now, version)
  assert_eq(entry_at(s, "Zeta", "A1"), Value(Number(99.0)))
  assert_eq(entry_at(s, "Zeta", "E1"), Value(Number(1.0)))
}

///|
test "move の undo は、上書きした書式だけのセルの書式を戻し、上書きした配列数式は restore でなく控えで戻す" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let z = s.book.sheet("Zeta").unwrap()
  let h1 = @core.CellRef::parse("H1").unwrap()
  let style = s.book.styles.with_num_fmt(0, 14).value
  s.calc.set_cell("Zeta", h1, @core.Cell::new(Empty, style~)) |> ignore
  let (_, moved, _) = send_move(s, e, cs, {
    "sheet": "Zeta",
    "from": "A1:A2",
    "to": "H1",
  })
  let (status, _, _) = send_move(
    s,
    e,
    cs,
    undo_of(moved),
    writer=Human(client="web"),
  )
  assert_eq(status, 200)
  assert_true(style != 0)
  assert_eq(z.get(h1).map(c => c.style), Some(style))
  // C1:C2 の配列数式を F1:F2 で上書きして戻す。restore は配列数式を書けないので、控えで範囲ごと置き直す
  assert_eq(
    send(s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"F1\",\"value\":5}]}").0,
    200,
  )
  let (_, moved, _) = send_move(s, e, cs, {
    "sheet": "Zeta",
    "from": "F1:F2",
    "to": "C1",
  })
  guard get(moved, "undo") is Object(u) else { fail("undo が無い") }
  assert_false(u.contains("restore"))
  let (status, _, _) = send_move(
    s,
    e,
    cs,
    undo_of(moved),
    writer=Human(client="web"),
  )
  assert_eq(status, 200)
  assert_eq(
    z.get(@core.CellRef::parse("C1").unwrap()).bind(c => c.formula),
    Some({ text: "A1:A2", kind: Array(@core.Range::parse("C1:C2").unwrap()), }),
  )
  assert_eq(entry_at(s, "Zeta", "F1"), Value(Number(5.0)))
}

///|
/// Zeta の A1:A5 に 1..5、A7 に =SUM(A1:A5)、A4:B4 の結合、C1:C2 の配列数式 =A1:A2。
/// Alpha!A1 に =Zeta!A5*10、名前 nm は Zeta!$A$5。
/// setup は、Calc を作る前にブックを組み足す。
fn move_undo_state(setup~ : (@core.Workbook) -> Unit = _ => ()) -> State {
  let wb = @core.Workbook::new()
  let z = @core.SheetDraft::new("Zeta")
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  for i in 1..<=5 {
    z.set(at("A\{i}"), @core.Cell::new(Number(i.to_double()))) |> ignore
  }
  z.set(
    at("A7"),
    @core.Cell::new(Empty, formula=@core.Formula::normal("SUM(A1:A5)")),
  )
  |> ignore
  z.set(
    at("C1"),
    @core.Cell::new(Empty, formula={
      text: "A1:A2",
      kind: Array(@core.Range::parse("C1:C2").unwrap()),
    }),
  )
  |> ignore
  z.add_merge(@core.Range::parse("A4:B4").unwrap()).unwrap()
  let a = @core.SheetDraft::new("Alpha")
  a.set(
    at("A1"),
    @core.Cell::new(Empty, formula=@core.Formula::normal("Zeta!A5*10")),
  )
  |> ignore
  wb.add_sheet(z) |> ignore
  wb.add_sheet(a) |> ignore
  wb.add_defined_name({
    name: "nm",
    local_sheet: None,
    formula: "Zeta!$A$5",
    hidden: false,
  })
  |> ignore
  setup(wb)
  let s = State::new("t.xlsx", Built(wb), 46024.0)
  s.calc.recalc_all() |> ignore
  s
}

///|
test "移動の undo は控えで結合、配列数式、名前も戻し、やり直しの undo でもう一度戻せる" {
  let s = move_undo_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let z = s.book.sheet("Zeta").unwrap()
  let view = () => {
    (
      z.merges().map(r => r.to_a1()),
      entry_at(s, "Zeta", "C1"),
      s.book.defined_names().map(d => d.formula),
      entry_at(s, "Zeta", "A5"),
      entry_at(s, "Alpha", "A1"),
      value_at(s, "Alpha", "A1"),
    )
  }
  let before = view()
  // 空の E1:G5 を A1 へ: A1:C5 の値、結合 A4:B4、配列数式 C1:C2 が消え、A5 を指す名前と式が #REF!
  let (status, moved, _) = send_move(s, e, cs, {
    "sheet": "Zeta",
    "from": "E1:G5",
    "to": "A1",
  })
  assert_eq(status, 200)
  assert_eq(get(get(moved, "undo"), "moved"), 1)
  assert_eq(z.merges(), [])
  assert_eq(s.book.defined_names().map(d => d.formula), ["#REF!"])
  let (status, back, _) = send_move(
    s,
    e,
    cs,
    undo_of(moved),
    writer=Human(client="web"),
  )
  assert_eq(status, 200)
  assert_eq(get(get(back, "restored"), "skipped"), [])
  assert_eq(view(), before)
  // やり直しは普通の移動。その undo は新しい控えを指す
  assert_eq(get(get(back, "undo"), "moved"), Json::null())
  let (status, redone, _) = send_move(
    s,
    e,
    cs,
    undo_of(back),
    writer=Human(client="web"),
  )
  assert_eq(status, 200)
  assert_eq(z.merges(), [])
  assert_eq(get(get(redone, "undo"), "moved"), 3)
  let (status, _, _) = send_move(
    s,
    e,
    cs,
    undo_of(redone),
    writer=Human(client="web"),
  )
  assert_eq(status, 200)
  assert_eq(view(), before)
}

///|
test "移動の後にほかで変えた部分は戻さず、restored.skipped に入れる" {
  // (名前, 移動, 移動の後にする変更, skipped に足す項目, Calc の前の組み立て)
  let cases : Array[
    (String, Json, (State) -> Unit, Json, (@core.Workbook) -> Unit),
  ] = [
    (
      "結合",
      { "sheet": "Zeta", "from": "E1:G5", "to": "A1" },
      s => {
        s.calc.merge("Zeta", @core.Range::parse("H1:H2").unwrap()).unwrap()
        |> ignore
      },
      { "sheet": "Zeta", "part": "merges" },
      _ => (),
    ),
    (
      "名前",
      { "sheet": "Zeta", "from": "E1:G5", "to": "A1" },
      // 名前だけが指すシート Other を消すと、その名前が #REF! になる
      s => s.calc.apply(Sheet(Delete(name="Other"))).unwrap() |> ignore,
      { "part": "names" },
      wb => {
        wb.add_sheet(@core.SheetDraft::new("Other")).unwrap() |> ignore
        wb
        .add_defined_name({
          name: "extra",
          local_sheet: None,
          formula: "Other!$A$1",
          hidden: false,
        })
        .unwrap()
      },
    ),
    (
      "配列数式",
      // A1:A2 を E1 へ: C1:C2 の式が E1:E2 になる
      { "sheet": "Zeta", "from": "A1:A2", "to": "E1" },
      s => {
        let z = s.book.sheet("Zeta").unwrap()
        let c1 = @core.CellRef::parse("C1").unwrap()
        let cell = z.get(c1).unwrap()
        s.calc
        .set_cell(
          "Zeta",
          c1,
          cell.with_formula(
            Some({
              text: "E1:E2*2",
              kind: Array(@core.Range::parse("C1:C2").unwrap()),
            }),
          ),
        )
        .unwrap()
        |> ignore
      },
      { "sheet": "Zeta", "at": "C1" },
      _ => (),
    ),
  ]
  for c in cases {
    let s = move_undo_state(setup=c.4)
    let e = Edits::new()
    let cs = @comment.Comments::new()
    let (_, moved, _) = send_move(s, e, cs, c.1)
    (c.2)(s)
    let (status, back, _) = send_move(
      s,
      e,
      cs,
      undo_of(moved),
      writer=Human(client="web"),
    )
    assert_eq(status, 200, msg=c.0)
    guard get(get(back, "restored"), "skipped") is Array(list) else {
      fail(c.0)
    }
    assert_true(list.contains(c.3), msg=c.0)
  }
}

///|
test "移動の控えが無い版と、使い終えた控えの undo は 409、控えと合わない本文は 400 で、何も変えない" {
  let s = move_undo_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let (_, moved, _) = send_move(s, e, cs, {
    "sheet": "Zeta",
    "from": "E1:G5",
    "to": "A1",
  })
  let undo = undo_of(moved)
  guard undo is Object(u) else { fail("undo が無い") }
  // (名前, 本文, 状態の番号)
  let with_ = (k : String, v : Json) => {
    let o = u.copy()
    o[k] = v
    Json::object(o)
  }
  let cases : Array[(String, Json, Int32)] = [
    ("シートが違う", with_("sheet", "Alpha"), 400),
    ("from が違う", with_("from", "E1:G4"), 400),
    ("to が違う", with_("to", "A2"), 400),
    ("控えの無い版", with_("moved", 7), 409),
  ]
  for c in cases {
    let version = e.version.now
    let (status, _, _) = send_move(s, e, cs, c.1, writer=Human(client="web"))
    assert_eq(status, c.2, msg=c.0)
    assert_eq(e.version.now, version, msg=c.0)
    assert_eq(e.kept_versions(KeptMove).length(), 1, msg=c.0)
  }
  assert_eq(send_move(s, e, cs, undo, writer=Human(client="web")).0, 200)
  assert_eq(e.kept_versions(KeptMove).length(), 0)
  assert_eq(send_move(s, e, cs, undo, writer=Human(client="web")).0, 409)
}

///|
test "移動の口は控えを Edits::keep で積み、移動の控えは KEPT_FOR_UNDO 件まで持ち、古いものから捨てる" {
  let s = move_undo_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  for i in 0..<(KEPT_FOR_UNDO + 1) {
    let (from, to) = if i % 2 == 0 { ("E1", "F1") } else { ("F1", "E1") }
    assert_eq(
      send_move(s, e, cs, { "sheet": "Zeta", "from": from, "to": to }).0,
      200,
    )
  }
  let moves = e.kept_versions(KeptMove)
  assert_eq(moves.length(), KEPT_FOR_UNDO)
  assert_eq(moves[0], 2)
  assert_eq(moves[KEPT_FOR_UNDO - 1], KEPT_FOR_UNDO + 1)
}

///|
test "移動の後に行の編集、ほかの移動、並べ替え、シートの編集があれば、移動の undo は 409 で何も変えない" {
  // (名前, 移動の後にする番地のずれる編集)
  let cases : Array[(String, (State, Edits, @comment.Comments) -> Int32)] = [
    (
      "行の挿入",
      (s, e, cs) => {
        send_rows(s, e, cs, "insert", "{\"sheet\":\"Zeta\",\"at\":0}").0
      },
    ),
    (
      "ほかの移動",
      (s, e, cs) => {
        send_move(s, e, cs, { "sheet": "Zeta", "from": "H1", "to": "H5" }).0
      },
    ),
    (
      "並べ替え",
      (s, e, cs) => {
        send_sort(s, e, cs, {
          "sheet": "Zeta",
          "range": "E1:E2",
          "keys": [{ "col": "E", "order": "desc" }],
        }).0
      },
    ),
    (
      "シートを足す",
      (s, e, cs) => {
        parts_of(handle_sheet(s, e, cs, AddSheet, "{\"name\":\"Beta\"}"), e).0
      },
    ),
  ]
  for c in cases {
    let s = move_undo_state()
    let e = Edits::new()
    let cs = @comment.Comments::new()
    let (_, moved, _) = send_move(s, e, cs, {
      "sheet": "Zeta",
      "from": "A1:A2",
      "to": "E1",
    })
    assert_eq((c.1)(s, e, cs), 200, msg=c.0)
    let version = e.version.now
    let (status, _, _) = send_move(
      s,
      e,
      cs,
      undo_of(moved),
      writer=Human(client="web"),
    )
    assert_eq(status, 409, msg=c.0)
    assert_eq(e.version.now, version, msg=c.0)
    assert_eq(entry_at(s, "Zeta", "A1"), Value(Empty), msg=c.0)
  }
  // セルの書き込みだけなら通る
  let s = move_undo_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let (_, moved, _) = send_move(s, e, cs, {
    "sheet": "Zeta",
    "from": "A1:A2",
    "to": "E1",
  })
  assert_eq(
    send(s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"H9\",\"value\":1}]}").0,
    200,
  )
  assert_eq(
    send_move(s, e, cs, undo_of(moved), writer=Human(client="web")).0,
    200,
  )
}

///|
test "続けた移動を新しい順に元に戻せ、やり直しの後もまた元に戻せる" {
  let s = move_undo_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let z = s.book.sheet("Zeta").unwrap()
  let view = () => {
    (
      z.cells().map(p => p.0.to_a1()).collect(),
      z.merges().map(r => r.to_a1()),
      s.book.defined_names().map(d => d.formula),
    )
  }
  let before = view()
  let (_, x, _) = send_move(s, e, cs, {
    "sheet": "Zeta",
    "from": "A1:A2",
    "to": "E1",
  })
  let after_x = view()
  let (_, y, _) = send_move(s, e, cs, {
    "sheet": "Zeta",
    "from": "E1:G5",
    "to": "A1",
  })
  let (status, back_y, _) = send_move(
    s,
    e,
    cs,
    undo_of(y),
    writer=Human(client="web"),
  )
  assert_eq(status, 200)
  assert_eq(view(), after_x)
  // y のやり直しと、その元に戻す
  let (status, redo_y, _) = send_move(
    s,
    e,
    cs,
    undo_of(back_y),
    writer=Human(client="web"),
  )
  assert_eq(status, 200)
  assert_eq(
    send_move(s, e, cs, undo_of(redo_y), writer=Human(client="web")).0,
    200,
  )
  assert_eq(view(), after_x)
  let (status, back_x, _) = send_move(
    s,
    e,
    cs,
    undo_of(x),
    writer=Human(client="web"),
  )
  assert_eq(status, 200)
  assert_eq(get(get(back_x, "restored"), "skipped"), [])
  assert_eq(view(), before)
}

///|
test "エージェントの move と set は、人の変更の記録を動かすか外す" {
  // (エージェントの操作, 期待の changes の番地と after)
  let cases : Array[(String, Json, Array[(String, String)])] = [
    // 人が書いた E5 を動かすと、記録は先の番地 E9 へ移る
    (
      "move",
      { "sheet": "Zeta", "from": "E5", "to": "E9" },
      [("E9", "{\"value\":\"h\"}")],
    ),
    // 人が書いたセルを上書きする move は、その記録を外す
    ("move", { "sheet": "Zeta", "from": "E9", "to": "E5" }, []),
    // 人が書いたセルに set で書くと、同じ値でも記録を外す
    ("set", { "sheet": "Zeta", "cells": [{ "at": "E5", "value": "h" }] }, []),
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    let cs = @comment.Comments::new()
    let _ = send(
      s,
      e,
      "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"E5\",\"value\":\"h\"}]}",
      writer=Human(client="web"),
    )
    if c.0 == "move" && get(c.1, "to") == Json::string("E5") {
      // 上書きされる側の E9 にエージェントが先に何か置いておく
      let _ = send(
        s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"E9\",\"value\":1}]}",
      )
    }
    let status = if c.0 == "move" {
      send_move(s, e, cs, c.1).0
    } else {
      send(s, e, c.1.stringify()).0
    }
    assert_eq(status, 200, msg=c.1.stringify())
    let changes = get(changes_json(s, e, e.human, false), "changes")
    guard changes is Array(list) else { fail("changes が配列でない") }
    assert_eq(
      list.map(x => {
        (
          get(x, "at").stringify().trim(chars="\"").to_owned(),
          get(x, "after").stringify(),
        )
      }),
      c.2,
      msg=c.1.stringify() + " " + changes.stringify(),
    )
  }
}

///|
test "移動の undo を断るかは移動の控え（KeptMove）で決まり、間の人の値の書き込みは数えない。書き込みが記録の控えを押し出しても 200 で戻る" {
  // (名前, 移動と undo の間に人が値を書く回数, undo の後に記録の控えに移動の版が残っていたか)
  let cases : Array[(String, Int32, Bool)] = [
    ("間に書き込みが無い", 0, true),
    ("記録の控えを押し出すだけ書く", KEPT_FOR_UNDO + 1, false),
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    let cs = @comment.Comments::new()
    let (status, reply, _) = send_move(
      s,
      e,
      cs,
      { "sheet": "Zeta", "from": "D1", "to": "F1" },
      writer=Human(client="web"),
    )
    assert_eq(status, 200, msg=c.0)
    let moved = e.version.now
    for i in 0..<c.1 {
      set_as(s, e, "web", "H1", (i + 100).to_string()) |> ignore
    }
    assert_eq(e.kept_versions(KeptRecords).contains(moved), c.2, msg=c.0)
    assert_true(e.kept_versions(KeptMove).contains(moved), msg=c.0)
    assert_eq(
      send_move(s, e, cs, undo_of(reply), writer=Human(client="web")).0,
      200,
      msg=c.0,
    )
  }
}

///|
/// 移動で動かなかったコメント（先の範囲にもとからあったもの）は、元に戻しても動かない。動いたコメントは元へ戻る。
test "move の undo は、移動で動いたコメントを元の位置へ戻し、先にもとからあったコメントは動かさない" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let at = (a1 : String) => @core.Range::parse(a1).unwrap()
  // c1 は動かす範囲に、c2 は先の範囲にもとからある
  let _ = cs.add(sheet="Zeta", range=at("A1"), text="動く", at="t1")
  let _ = cs.add(sheet="Zeta", range=at("E1"), text="動かない", at="t2")
  let (status, moved, _) = send_move(s, e, cs, {
    "sheet": "Zeta",
    "from": "A1:A2",
    "to": "E1",
  })
  assert_eq(status, 200)
  assert_eq(get(moved, "comments_moved"), ["c1"])
  let place = (id : String) => cs.get(id).map(c => c.range.to_a1())
  assert_eq((place("c1"), place("c2")), (Some("E1"), Some("E1")))
  let (status, back, _) = send_move(s, e, cs, undo_of(moved))
  assert_eq(status, 200)
  assert_eq(get(back, "comments_moved"), ["c1"])
  assert_eq((place("c1"), place("c2")), (Some("A1"), Some("E1")))
}

///|
/// 移動の前と後に保存してから元に戻すと、ディスクの xlsx の中身は移動の後の番地にある。ファイルに書く番地（返事の変えた
/// 範囲も）は、次に保存するまで移動の後の番地のまま。
test "move の後に保存して元に戻すと、コメントと返事の変えた範囲は、次の保存までディスクの番地で書く" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let at = (a1 : String) => @core.Range::parse(a1).unwrap()
  let _ = cs.add(sheet="Zeta", range=at("A1"), text="見て", at="t1")
  let _ = cs.say(
    "c1",
    Claude(at="t2", text="直した", changed=[
      @comment.ChangedRange::new("Zeta", at("A2")),
    ]),
  )
  pretend_saved(s, cs)
  let (status, moved, _) = send_move(s, e, cs, {
    "sheet": "Zeta",
    "from": "A1:A2",
    "to": "E1",
  })
  assert_eq(status, 200)
  pretend_saved(s, cs)
  assert_eq(file_place_of_c1(s, cs), ("E1", "E2"))
  let (status, _, _) = send_move(s, e, cs, undo_of(moved))
  assert_eq(status, 200)
  assert_eq(file_place_of_c1(s, cs), ("E1", "E2"))
  pretend_saved(s, cs)
  assert_eq(file_place_of_c1(s, cs), ("A1", "A2"))
}

///|
test "move: POST /api/set の件数の上限を超えるセルを上書きした移動も、返事の undo を送り返せば元に戻る" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  // D1:D(n) に数を書く。set は 1 回に cell_write_limit セルまでなので 2 回に分ける
  let n = @view.cell_write_limit + 4
  let half = n / 2
  for part in [(0, half), (half, n)] {
    let cells : Array[Json] = Array::makei(part.1 - part.0, i => {
      let row = part.0 + i + 1
      { "at": Json::string("D\{row}"), "value": Json::number(row.to_double()) }
    })
    let (status, _, _) = send(
      s,
      e,
      ({ "sheet": "Zeta", "cells": Json::array(cells) } : Json).stringify(),
    )
    assert_eq(status, 200)
  }
  // 空の E 列を D 列へ動かし、n セルを上書きする
  let (status, reply, _) = send_move(s, e, cs, {
    "sheet": "Zeta",
    "from": "E1:E\{n}",
    "to": "D1",
  })
  assert_eq(status, 200, msg=get(reply, "error").stringify())
  assert_eq(entry_at(s, "Zeta", "D\{n}"), Value(Empty))
  guard get(get(reply, "undo"), "restore") is Array(restore) else {
    abort("undo に restore が無い")
  }
  assert_true(restore.length() > @view.cell_write_limit)
  let (back, back_reply, _) = send_move(s, e, cs, get(reply, "undo"))
  assert_eq(back, 200, msg=get(back_reply, "error").stringify())
  assert_eq(entry_at(s, "Zeta", "D1"), Value(Number(1.0)))
  assert_eq(entry_at(s, "Zeta", "D\{n}"), Value(Number(n.to_double())))
}

///|
test "move: restore の同じセルを、大文字と小文字だけ違うシートの綴りで 2 回書く本文は、何も書かずに 400" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let (status, reply, changed) = send_move(s, e, cs, {
    "sheet": "Zeta",
    "from": "E1",
    "to": "F1",
    "restore": [
      { "sheet": "Zeta", "at": "G1", "value": 5 },
      { "sheet": "zeta", "at": "G1", "value": 6 },
    ],
  })
  assert_eq(status, 400, msg=reply.stringify())
  assert_false(changed)
  assert_eq(e.version.now, 0)
  assert_eq(entry_at(s, "Zeta", "G1"), Value(Empty))
}

///|
test "move: restore のシートを違う綴りで書いても、ブックの綴りで記録し、元に戻すと移動の前の記録に戻る" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let web : Writer = Human(client="web")
  let (status, reply, _) = send_move(
    s,
    e,
    cs,
    {
      "sheet": "Zeta",
      "from": "E1",
      "to": "F1",
      "restore": [
        { "sheet": "zeta", "at": "G1", "value": 5 },
        { "sheet": "ZETA", "at": "G2", "value": 6 },
      ],
    },
    writer=web,
  )
  assert_eq(status, 200, msg=reply.stringify())
  assert_eq(e.version.now, 1)
  assert_eq(entry_at(s, "Zeta", "G2"), Value(Number(6.0)))
  let g1 : @calc.CellKey = {
    sheet: "Zeta",
    at: @core.CellRef::parse("G1").unwrap(),
  }
  assert_true(e.human.cells.contains(g1))
  let (back, back_reply, _) = send_move(
    s,
    e,
    cs,
    get(reply, "undo"),
    writer=web,
  )
  assert_eq(back, 200, msg=back_reply.stringify())
  // 移動の前の記録（G1 は無い）を、ブックの綴りの鍵で書き戻す
  assert_false(e.human.cells.contains(g1))
}

///|
/// restore が 2 つのシートにまたがっても、どちらのシートの書き込みも、この編集の 1 つの版で記録する。版はちょうど 1 つ上がる。
test "move: 2 つのシートにまたがる restore も、編集の版で記録する" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let web : Writer = Human(client="web")
  let restore : Json = [
    { "sheet": "Zeta", "at": "G1", "value": 5 },
    { "sheet": "Alpha", "at": "G1", "value": 6 },
  ]
  let (status, reply, _) = send_move(
    s,
    e,
    cs,
    { "sheet": "Zeta", "from": "E1", "to": "F1", "restore": restore },
    writer=web,
  )
  assert_eq(status, 200, msg=reply.stringify())
  assert_eq(e.version.now, 1)
  let versions = ["Zeta", "Alpha"].map(name => {
    let key : @calc.CellKey = {
      sheet: name,
      at: @core.CellRef::parse("G1").unwrap(),
    }
    e.human.cells.get(key).map(t => t.version)
  })
  assert_eq(versions, [Some(1), Some(1)])
  assert_true(e.kept_versions(KeptRecords).iter().all(v => v <= 1))
}

///|
test "保存で書き戻せない移動は、ファイルのブックではモデルに当てる前に断る" {
  let bytes = @testbook.build(
    @testbook.with_part(
      @testbook.minimal_parts(),
      "xl/worksheets/sheet1.xml",
      Some(
        @testbook.sheet_xml(
          "<row r=\"1\"><c r=\"A1\"><v>2</v></c></row>",
          after="<hyperlinks><hyperlink ref=\"A1\" location=\"B1\"/></hyperlinks>",
        ),
      ),
    ),
  )
  let book = @xlsx.Book::open(bytes) catch { err => abort("\{err}") }
  let s = State::new("b.xlsx", File(path="/w/b.xlsx", book~), 46024)
  let e = Edits::new()
  let name = s.book.sheet_at(0).unwrap().name()
  let (status, reply, changed) = send_move(s, e, @comment.Comments::new(), {
    "sheet": name,
    "from": "A1",
    "to": "C1",
  })
  assert_eq(status, 409)
  assert_false(changed)
  guard get(reply, "error") is String(message) else { fail("error が無い") }
  assert_true(
    message.has_prefix("保存で書き戻せない移動なので断る"),
    msg=message,
  )
  assert_eq(entry_at(s, name, "A1"), Value(Number(2.0)))
  assert_eq(e.version.now, 0)
}
