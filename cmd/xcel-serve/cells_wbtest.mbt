///|
test "セルの挿入の返事は行と列の口と同じ形で across を持ち、undo を /api/rows/delete に送ると戻る" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let (status, reply, changed) = parts_of(
    handle_cells(
      s,
      e,
      cs,
      Insert,
      "{\"sheet\":\"Zeta\",\"range\":\"A1\",\"shift\":\"down\"}",
      writer=Agent,
    ),
    e,
  )
  assert_eq(status, 200)
  assert_true(changed)
  assert_eq(reply, {
    "version": 1,
    "sheet": "Zeta",
    "edit": {
      "axis": "rows",
      "kind": "insert",
      "at": 0,
      "count": 1,
      "across": { "first": 0, "last": 0 },
    },
    "changed": 0,
    "comments_removed": [],
    "circular": [],
    "undo": {
      "sheet": "Zeta",
      "at": 0,
      "count": 1,
      "across": { "first": 0, "last": 0 },
      "base": 1,
    },
    "same_rows": [1],
  })
  // 帯の中の A1 だけが下へ。帯の外の B1 は動かず、読む先がずれる
  assert_eq(entry_at(s, "Zeta", "A2"), Value(Number(1.0)))
  assert_eq(entry_at(s, "Zeta", "B1"), Formula("A2+1"))
  assert_eq(entry_at(s, "Alpha", "A1"), Formula("Zeta!A2*10"))
  let del = (at, count) => {
    @core.LineEdit::Delete(axis=Rows, at~, count~, across=Whole)
  }
  let (status, _, _) = parts_of(
    handle_rows(s, e, cs, del, get(reply, "undo").stringify(), writer=Agent),
    e,
  )
  assert_eq(status, 200)
  assert_eq(entry_at(s, "Zeta", "A1"), Value(Number(1.0)))
  assert_eq(entry_at(s, "Zeta", "B1"), Formula("A1+1"))
}

///|
test "セルの削除の undo を /api/rows/insert に送ると、消えたセルと #REF! にした式が戻る" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let (status, reply, _) = parts_of(
    handle_cells(
      s,
      e,
      cs,
      Delete,
      "{\"sheet\":\"Zeta\",\"range\":\"A1\",\"shift\":\"up\"}",
      writer=Agent,
    ),
    e,
  )
  assert_eq(status, 200)
  assert_eq(entry_at(s, "Zeta", "B1"), Formula("#REF!+1"))
  let ins = (at, count) => {
    @core.LineEdit::Insert(axis=Rows, at~, count~, across=Whole)
  }
  let (status, back, _) = parts_of(
    handle_rows(s, e, cs, ins, get(reply, "undo").stringify(), writer=Agent),
    e,
  )
  assert_eq(status, 200, msg=back.stringify())
  assert_eq(entry_at(s, "Zeta", "A1"), Value(Number(1.0)))
  assert_eq(entry_at(s, "Zeta", "B1"), Formula("A1+1"))
}

///|
test "断るセルの挿入と削除は、ブックも版も記録も変えない" {
  // (挿入か削除か, 本文, 状態の番号)
  let cases : Array[(@view.LineOp, String, Int32)] = [
    // 配列数式 C1:C2 の 1 行目だけを右へずらす
    (Insert, "{\"sheet\":\"Zeta\",\"range\":\"A1\",\"shift\":\"right\"}", 409),
    (Insert, "{\"sheet\":\"Zeta\",\"range\":\"A1\",\"shift\":\"up\"}", 400),
    (Delete, "{\"sheet\":\"Zeta\",\"range\":\"A1\",\"shift\":\"down\"}", 400),
    (
      Insert,
      "{\"sheet\":\"Zeta\",\"range\":\"A1\",\"shift\":\"sideways\"}",
      400,
    ),
    (Insert, "{\"sheet\":\"Zeta\",\"range\":\"A1\"}", 400),
    (Insert, "{\"sheet\":\"Zeta\",\"range\":\"nope\",\"shift\":\"down\"}", 400),
    (Insert, "{\"sheet\":\"Nope\",\"range\":\"A1\",\"shift\":\"down\"}", 404),
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    let cs = @comment.Comments::new()
    let (status, reply, changed) = parts_of(
      handle_cells(s, e, cs, c.0, c.1, writer=Agent),
      e,
    )
    assert_eq(status, c.2, msg=c.1)
    assert_false(changed)
    assert_true(get(reply, "error") is String(_), msg=c.1)
    assert_eq(e.version.now, 0)
    assert_eq(entry_at(s, "Zeta", "A1"), Value(Number(1.0)))
  }
}

///|
test "セルの挿入の後は、前の版の base の書き込みを 409 で断り、undo で戻した後は通す" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let (_, reply, _) = parts_of(
    handle_cells(
      s,
      e,
      cs,
      Insert,
      "{\"sheet\":\"Zeta\",\"range\":\"A1:A2\",\"shift\":\"down\"}",
      writer=Agent,
    ),
    e,
  )
  let body = "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A9\",\"value\":2}],\"base\":0}"
  assert_eq(send(s, e, body).0, 409)
  let del = (at, count) => {
    @core.LineEdit::Delete(axis=Rows, at~, count~, across=Whole)
  }
  assert_eq(
    parts_of(
      handle_rows(s, e, cs, del, get(reply, "undo").stringify(), writer=Agent),
      e,
    ).0,
    200,
  )
  assert_eq(send(s, e, body).0, 200)
}

///|
test "エージェントのセルの削除も、範囲が全部消える未解決のコメントがあれば断り、drop_comments で消す" {
  let (s, cs) = undo_state()
  let e = Edits::new()
  let body = "{\"sheet\":\"Zeta\",\"range\":\"A5\",\"shift\":\"up\"}"
  let (status, reply, _) = parts_of(
    handle_cells(s, e, cs, Delete, body, writer=Agent),
    e,
  )
  assert_eq(status, 409)
  assert_eq(reply, open_comments_refused([cs.get("c1").unwrap()]).to_json())
  assert_eq(e.version.now, 0)
  let body = "{\"sheet\":\"Zeta\",\"range\":\"A5\",\"shift\":\"up\",\"drop_comments\":true}"
  let (status, reply, _) = parts_of(
    handle_cells(s, e, cs, Delete, body, writer=Agent),
    e,
  )
  assert_eq(status, 200)
  assert_eq(get(reply, "comments_removed"), ["c1"])
}
