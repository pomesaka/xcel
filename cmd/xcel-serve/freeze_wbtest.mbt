///|
test "POST /api/freeze: 固定を当てて版を 1 上げ、同じ指定は版を上げず、返事の undo を送ると元に戻る" {
  let s = write_state()
  let e = Edits::new()
  let z = s.book.sheet("Zeta").unwrap()
  let body = "{\"sheet\":\"Zeta\",\"freeze\":{\"rows\":2,\"cols\":1}}"
  let (status, reply, changed) = parts_of(handle_freeze(s, e, body), e)
  assert_eq((status, changed, e.version.now), (200, true, 1))
  assert_eq(z.freeze(), Some({ rows: 2, cols: 1, }))
  assert_eq(
    reply.stringify(),
    "{\"version\":1,\"sheet\":\"Zeta\",\"freeze\":{\"rows\":2,\"cols\":1},\"before\":null,\"undo\":{\"sheet\":\"Zeta\",\"freeze\":null,\"expect\":{\"rows\":2,\"cols\":1}}}",
  )
  // 画面が読む型（@view.FreezeReply）で、同じ JSON に読み戻せる
  assert_eq(@view.FreezeReply::of_json(reply).map(r => r.to_json()), Ok(reply))
  // 同じ指定を送り直しても、版は上がらず流さない
  let (status, _, changed) = parts_of(handle_freeze(s, e, body), e)
  assert_eq((status, changed, e.version.now), (200, false, 1))
  // undo を送ると外れる
  let (status, _, changed) = parts_of(
    handle_freeze(s, e, get(reply, "undo").stringify()),
    e,
  )
  assert_eq((status, changed, e.version.now), (200, true, 2))
  assert_eq(z.freeze(), None)
  // 人の変更の記録には入れない
  assert_eq(e.human.cells.length(), 0)
}

///|
test "POST /api/freeze: 誤った要求は断り、何も変えない" {
  // (本文, 状態の番号)
  let cases : Array[(String, Int32)] = [
    ("{", 400),
    ("{\"sheet\":\"Zeta\"}", 400),
    ("{\"sheet\":\"Zeta\",\"freeze\":{\"rows\":0,\"cols\":0}}", 400),
    ("{\"sheet\":\"Zeta\",\"freeze\":{\"rows\":-1,\"cols\":0}}", 400),
    ("{\"sheet\":\"Zeta\",\"freeze\":{\"rows\":1}}", 400),
    ("{\"sheet\":\"Zeta\",\"freeze\":{\"rows\":1048576,\"cols\":0}}", 400),
    ("{\"sheet\":\"Zeta\",\"freeze\":{\"rows\":0,\"cols\":16384}}", 400),
    ("{\"sheet\":\"Nope\",\"freeze\":{\"rows\":1,\"cols\":0}}", 404),
    ("{\"sheet\":\"Zeta\",\"freeze\":{\"rows\":1,\"cols\":0},\"base\":5}", 400),
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    let (status, reply, changed) = parts_of(handle_freeze(s, e, c.0), e)
    // 断りの文は直し方を書いた日本語で、内部の値の表現（OutOfBounds など）を出さない
    assert_false(
      get(reply, "error").stringify().contains("OutOfBounds"),
      msg=c.0,
    )
    assert_eq((status, changed, e.version.now), (c.1, false, 0), msg=c.0)
    assert_eq(s.book.sheet("Zeta").unwrap().freeze(), None, msg=c.0)
  }
}

///|
test "POST /api/freeze: expect が今の固定と違えば 409 で断り、同じか省けば当てる" {
  // (名前, 前から置く固定, expect の JSON（None は省く）, 状態の番号)
  let cases : Array[(String, @core.Freeze?, String?, Int32)] = [
    (
      "読んだとおり",
      Some({ rows: 1, cols: 0, }),
      Some("{\"rows\":1,\"cols\":0}"),
      200,
    ),
    ("省けば比べない", Some({ rows: 1, cols: 0, }), None, 200),
    (
      "無いと読んだが、ほかで付いた",
      Some({ rows: 1, cols: 0, }),
      Some("null"),
      409,
    ),
    (
      "ほかで数が変わった",
      Some({ rows: 1, cols: 0, }),
      Some("{\"rows\":3,\"cols\":0}"),
      409,
    ),
    ("無いと読んで、無い", None, Some("null"), 200),
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    let z = s.book.sheet("Zeta").unwrap()
    z.set_freeze(c.1).unwrap()
    let expect = match c.2 {
      Some(x) => ",\"expect\":\{x}"
      None => ""
    }
    let (status, _, _) = parts_of(
      handle_freeze(
        s,
        e,
        "{\"sheet\":\"Zeta\",\"freeze\":{\"rows\":2,\"cols\":2}\{expect}}",
      ),
      e,
    )
    assert_eq(status, c.3, msg=c.0)
    let want = if status == 409 { c.1 } else { Some({ rows: 2, cols: 2, }) }
    assert_eq(z.freeze(), want, msg=c.0)
  }
}
