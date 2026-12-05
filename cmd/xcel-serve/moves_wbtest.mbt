///|
fn send_move(
  s : State,
  e : Edits,
  cs : @comment.Comments,
  body : Json,
) -> (Int32, Json, Bool) {
  handle_move(s, e, cs, body.stringify())
}

///|
/// 返事の undo に client を付けた本文（画面が元に戻すときに送る形）。
fn undo_of(reply : Json) -> Json {
  guard get(reply, "undo") is Object(o) else { abort("undo が無い") }
  let b = o.copy()
  b["client"] = Json::string("web")
  Json::object(b)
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
    "undo": { "sheet": "Zeta", "from": "E1:E2", "to": "A1", "expect": [] },
  })
  assert_eq(entry_at(s, "Zeta", "A1"), Value(Empty))
  assert_eq(entry_at(s, "Zeta", "E1"), Value(Number(1.0)))
  assert_eq(entry_at(s, "Zeta", "B1"), Formula("E1+1"))
  assert_eq(entry_at(s, "Alpha", "A1"), Formula("Zeta!E1*10"))
  assert_eq(shown(s, "Alpha", "A1"), "10")
  // 範囲ごと動いた配列数式の参照も動く
  assert_eq(entry_at(s, "Zeta", "C1"), Formula("E1:E2"))
  assert_eq(cs.get("c1").map(c => c.range.to_a1()), Some("E1"))
  assert_eq((e.version, e.rows_version), (1, 1))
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
  let (status, undone, _) = send_move(s, e, cs, undo_of(moved))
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
  let (status, _, _) = send_move(s, e, cs, undo_of(undone))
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
  let (status, _, _) = send_move(s, e, cs, undo_of(moved))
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
  let (status, undone, _) = send_move(s, e, cs, undo_of(moved))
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
    assert_eq(e.version, 0)
    assert_eq(entry_at(s, "Zeta", "A1"), Value(Number(1.0)))
    assert_eq(entry_at(s, "Zeta", "B1"), Formula("A1+1"))
  }
  let s = write_state()
  let (status, _, _) = handle_move(
    s,
    Edits::new(),
    @comment.Comments::new(),
    "not json",
  )
  assert_eq(status, 400)
}

///|
test "人の move は、元と先のセルを人の変更の記録に入れる" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let (status, _, _) = send_move(s, e, cs, {
    "sheet": "Zeta",
    "from": "A1",
    "to": "E2",
    "client": "web",
  })
  assert_eq(status, 200)
  let changes = get(changes_json(s, e, false), "changes")
  guard changes is Array(list) else { fail("changes が配列でない") }
  assert_eq(list.map(c => get(c, "at")), ["A1", "E2"])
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
  assert_eq((e.version, e.rows_version), (0, 0))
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
  let version = e.version
  let (status, _, changed) = send_move(s, e, cs, undo_of(moved))
  assert_eq(status, 409)
  assert_false(changed)
  assert_eq(e.version, version)
  assert_eq(entry_at(s, "Zeta", "A1"), Value(Number(99.0)))
  assert_eq(entry_at(s, "Zeta", "E1"), Value(Number(1.0)))
}

///|
test "move の undo は、上書きした書式だけのセルの書式を戻し、上書きした配列数式のセルは書かない" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let z = s.book.sheet("Zeta").unwrap()
  let h1 = @core.CellRef::parse("H1").unwrap()
  let style = s.book.styles.with_num_fmt(0, 14)
  z.set(h1, { value: Empty, formula: None, style, }) |> ignore
  let (_, moved, _) = send_move(s, e, cs, {
    "sheet": "Zeta",
    "from": "A1:A2",
    "to": "H1",
  })
  let (status, _, _) = send_move(s, e, cs, undo_of(moved))
  assert_eq(status, 200)
  assert_true(style != 0)
  assert_eq(z.get(h1).map(c => c.style), Some(style))
  // C1:C2 の配列数式を F1:F2 で上書きして戻す。restore は配列数式を書けないので、C2 に定数を置かない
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
  let (status, _, _) = send_move(s, e, cs, undo_of(moved))
  assert_eq(status, 200)
  assert_eq(entry_at(s, "Zeta", "C2"), Value(Empty))
  assert_eq(entry_at(s, "Zeta", "F1"), Value(Number(5.0)))
}
