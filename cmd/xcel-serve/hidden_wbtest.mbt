///|
test "POST /api/rows/hidden と /api/cols/hidden: 隠れを替え、版を 1 上げ、替える前の隠れをまとめて返す" {
  let s = write_state()
  let e = Edits::new()
  let z = s.book.sheet("Zeta").unwrap()
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  // A1 は 1。D1 は見える行だけの合計
  s.calc.set_cell("Zeta", at("A2"), @core.Cell::new(Number(2.0))) |> ignore
  s.calc.set_cell(
    "Zeta",
    at("D1"),
    @core.Cell::new(Empty, formula=@core.Formula::normal("SUBTOTAL(109,A1:A2)")),
  )
  |> ignore
  s.calc.set_hidden("Zeta", Rows, 2, 2, true).unwrap() |> ignore
  let (status, reply, changed) = parts_of(
    handle_hidden(
      s,
      e,
      Rows,
      "{\"sheet\":\"Zeta\",\"at\":1,\"count\":2,\"hidden\":true}",
    ),
    e,
  )
  assert_eq((status, changed, e.version.now), (200, true, 1))
  // 画面が読む型（@view.HiddenReply）で、同じ JSON に読み戻せる
  assert_eq(@view.HiddenReply::of_json(reply).map(r => r.to_json()), Ok(reply))
  assert_eq(get(reply, "axis"), "rows")
  assert_eq(get(reply, "hidden"), true)
  assert_eq(get(reply, "before"), [
    { "at": 1, "count": 1, "hidden": false, "expect": true },
    { "at": 2, "count": 1, "hidden": true, "expect": true },
  ])
  // A2 を隠したので D1 が 3 から 1 に変わる
  assert_eq(get(reply, "changed"), 1)
  assert_eq(z.get(at("D1")).map(c => c.value), Some(Number(1.0)))
  assert_eq([0, 1, 2, 3].map(r => z.row_hidden(r)), [false, true, true, false])
  // 同じ隠れをもう一度送ると、版は上がらず、流さない
  let (status, _, changed) = parts_of(
    handle_hidden(
      s,
      e,
      Rows,
      "{\"sheet\":\"Zeta\",\"at\":1,\"count\":2,\"hidden\":true}",
    ),
    e,
  )
  assert_eq((status, changed, e.version.now), (200, false, 1))
  // 元に戻す: before を 1 つずつ送ると、元の隠れと値に戻る
  for b in [(1, false), (2, true)] {
    let (status, _, _) = parts_of(
      handle_hidden(
        s,
        e,
        Rows,
        "{\"sheet\":\"Zeta\",\"at\":\{b.0},\"count\":1,\"hidden\":\{b.1}}",
      ),
      e,
    )
    assert_eq(status, 200)
  }
  assert_eq([1, 2].map(r => z.row_hidden(r)), [false, true])
  assert_eq(z.get(at("D1")).map(c => c.value), Some(Number(3.0)))
  // 列。値は変わらない
  let (status, reply, changed) = parts_of(
    handle_hidden(s, e, Cols, "{\"sheet\":\"Zeta\",\"at\":0,\"hidden\":true}"),
    e,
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
    let (status, _, changed) = parts_of(handle_hidden(s, e, c.0, c.1), e)
    assert_eq((status, changed, e.version.now), (c.2, false, 0), msg=c.1)
    let z = s.book.sheet("Zeta").unwrap()
    assert_eq((z.row_hidden(0), z.column_hidden(0)), (false, false), msg=c.1)
  }
}

///|
test "POST /api/rows/hidden: 元に戻すは、書いた後にほかで見せた行を飛ばし、skipped に今の隠れを返す" {
  let s = write_state()
  let e = Edits::new()
  let z = s.book.sheet("Zeta").unwrap()
  // H9 は 1 から 4 行目の見えている値を足す。元に戻すが見せる 2 つの範囲の両方を読む
  send(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A2\",\"value\":2},{\"at\":\"A3\",\"value\":4},{\"at\":\"A4\",\"value\":8},{\"at\":\"H9\",\"formula\":\"SUBTOTAL(109,A1:A4)\"}]}",
  )
  |> ignore
  let (_, reply, _) = parts_of(
    handle_hidden(
      s,
      e,
      Rows,
      "{\"sheet\":\"Zeta\",\"at\":1,\"count\":3,\"hidden\":true}",
    ),
    e,
  )
  // 書いた後に、ほかの書き手が 3 行目を見せる
  s.calc.set_hidden("Zeta", Rows, 2, 2, false).unwrap() |> ignore
  guard get(reply, "before") is Array([Object(b)]) else { fail("before") }
  b["sheet"] = Json::string("Zeta")
  let (status, undo, _) = parts_of(
    handle_hidden(s, e, Rows, Json::object(b).stringify()),
    e,
  )
  assert_eq(status, 200)
  assert_eq([1, 2, 3].map(r => z.row_hidden(r)), [false, false, false])
  assert_eq(get(undo, "skipped"), [{ "at": 2, "count": 1, "hidden": false }])
  // 2 つの範囲を 1 回で計算し直すので、H9 は 1 度だけ数える
  assert_eq((shown(s, "Zeta", "H9"), get(undo, "changed")), ("15", 1))
  assert_eq(get(undo, "before"), [
    { "at": 1, "count": 1, "hidden": true, "expect": false },
    { "at": 3, "count": 1, "hidden": true, "expect": false },
  ])
}
