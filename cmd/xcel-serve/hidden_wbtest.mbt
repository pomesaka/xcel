///|
test "POST /api/rows/hidden と /api/cols/hidden: 隠れを替え、版を 1 上げ、替える前の隠れをまとめて返す" {
  let s = write_state()
  let e = Edits::new()
  let z = s.book.sheet("Zeta").unwrap()
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  // A1 は 1。D1 は見える行だけの合計
  s.calc.set_cell("Zeta", at("A2"), @core.Cell::of_value(Number(2.0))) |> ignore
  s.calc.set_cell("Zeta", at("D1"), {
    value: Empty,
    formula: Some(@core.Formula::normal("SUBTOTAL(109,A1:A2)")),
    style: 0,
  })
  |> ignore
  z.set_row_hidden(2, 2, true).unwrap()
  let (status, reply, changed) = handle_hidden(
    s,
    e,
    Rows,
    "{\"sheet\":\"Zeta\",\"at\":1,\"count\":2,\"hidden\":true}",
  )
  assert_eq((status, changed, e.version), (200, true, 1))
  assert_eq(get(reply, "axis"), "rows")
  assert_eq(get(reply, "hidden"), true)
  assert_eq(get(reply, "before"), [
    { "at": 1, "count": 1, "hidden": false },
    { "at": 2, "count": 1, "hidden": true },
  ])
  // A2 を隠したので D1 が 3 から 1 に変わる
  assert_eq(get(reply, "changed"), 1)
  assert_eq(z.get(at("D1")).map(c => c.value), Some(Number(1.0)))
  assert_eq([0, 1, 2, 3].map(r => z.row_hidden(r)), [false, true, true, false])
  // 同じ隠れをもう一度送ると、版は上がらず、流さない
  let (status, _, changed) = handle_hidden(
    s,
    e,
    Rows,
    "{\"sheet\":\"Zeta\",\"at\":1,\"count\":2,\"hidden\":true}",
  )
  assert_eq((status, changed, e.version), (200, false, 1))
  // 元に戻す: before を 1 つずつ送ると、元の隠れと値に戻る
  for b in [(1, false), (2, true)] {
    let (status, _, _) = handle_hidden(
      s,
      e,
      Rows,
      "{\"sheet\":\"Zeta\",\"at\":\{b.0},\"count\":1,\"hidden\":\{b.1}}",
    )
    assert_eq(status, 200)
  }
  assert_eq([1, 2].map(r => z.row_hidden(r)), [false, true])
  assert_eq(z.get(at("D1")).map(c => c.value), Some(Number(3.0)))
  // 列。値は変わらない
  let (status, reply, changed) = handle_hidden(
    s,
    e,
    Cols,
    "{\"sheet\":\"Zeta\",\"at\":0,\"hidden\":true}",
  )
  assert_eq((status, changed, get(reply, "changed")), (200, true, 0))
  assert_true(z.column_hidden(0))
}

///|
test "POST /api/rows/hidden と /api/cols/hidden: 誤った要求は断り、何も変えない" {
  // (軸, 本文, 状態の番号)
  let cases : Array[(@core.Axis, String, Int32)] = [
    (Rows, "{", 400),
    (Rows, "{\"sheet\":\"Zeta\",\"at\":0}", 400),
    (Rows, "{\"sheet\":\"Zeta\",\"at\":0,\"hidden\":1}", 400),
    (Rows, "{\"sheet\":\"Zeta\",\"at\":0,\"hidden\":\"true\"}", 400),
    (Cols, "{\"sheet\":\"Zeta\",\"at\":-1,\"hidden\":true}", 400),
    (Cols, "{\"sheet\":\"Zeta\",\"at\":0,\"count\":0,\"hidden\":true}", 400),
    (Cols, "{\"sheet\":\"Zeta\",\"at\":16383,\"count\":2,\"hidden\":true}", 400),
    (Rows, "{\"sheet\":\"Zeta\",\"at\":0,\"count\":65537,\"hidden\":true}", 400),
    (Rows, "{\"sheet\":\"Nope\",\"at\":0,\"hidden\":true}", 404),
    (Rows, "{\"sheet\":\"Zeta\",\"at\":0,\"hidden\":true,\"base\":5}", 400),
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    let (status, _, changed) = handle_hidden(s, e, c.0, c.1)
    assert_eq((status, changed, e.version), (c.2, false, 0), msg=c.1)
    let z = s.book.sheet("Zeta").unwrap()
    assert_eq((z.row_hidden(0), z.column_hidden(0)), (false, false), msg=c.1)
  }
}
