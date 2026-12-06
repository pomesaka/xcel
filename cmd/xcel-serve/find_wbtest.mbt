///|
fn find_of(s : State, params : Array[(String, String)]) -> (Int32, Json) {
  find_reply(s, s.book.sheet("Zeta"), Map::from_array(params))
}

///|
fn found_ats(j : Json) -> Array[String] {
  guard j is Object(o) && o.get("hits") is Some(Array(hits)) else { return [] }
  hits.map(h => {
    guard h is Object(c) && c.get("at") is Some(String(a)) else { return "" }
    a
  })
}

///|
test "find_reply: 無いシートは 404、引数の誤りは 400" {
  let s = write_state()
  // (名前, シート, 引数, 状態)
  let cases : Array[(String, String, Array[(String, String)], Int32)] = [
    ("無いシート", "Nope", [("q", "1")], 404),
    ("q が無い", "Zeta", [], 400),
    ("in の誤り", "Zeta", [("q", "1"), ("in", "bogus")], 400),
    ("case の誤り", "Zeta", [("q", "1"), ("case", "2")], 400),
  ]
  for c in cases {
    let (status, j) = find_reply(s, s.book.sheet(c.1), Map::from_array(c.2))
    assert_eq(status, c.3, msg=c.0)
    assert_true(j is Object(o) && o.get("error") is Some(String(_)), msg=c.0)
  }
}

///|
test "find_reply: 保存していない書き込みと、再計算の後の値で探す" {
  let s = write_state()
  let e = Edits::new()
  let (status, _, _) = handle_set(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":5},{\"at\":\"E1\",\"formula\":\"SEQUENCE(3)\"}]}",
  )
  assert_eq(status, 200)
  let (status, j) = find_of(s, [("q", "5"), ("whole", "1")])
  assert_eq(status, 200)
  assert_eq(j, {
    "hits": [
      { "at": "A1", "row": 0, "col": 0, "text": "5", "input": "5" },
      // C1 は配列数式 {=A1:A2} の左上
      { "at": "C1", "row": 0, "col": 2, "text": "5", "input": "=A1:A2" },
    ],
    "truncated": false,
  })
  // (名前, 引数, 合うセル)
  let cases : Array[(String, Array[(String, String)], Array[String])] = [
    ("再計算した B1", [("q", "6"), ("whole", "1")], ["B1"]),
    ("書く前の値は出ない", [("q", "1"), ("whole", "1")], ["E1"]),
    (
      "式はこぼした持ち主だけ",
      [("q", "SEQUENCE"), ("in", "formulas")],
      ["E1"],
    ),
    (
      "こぼれた値は Values で出る",
      [("q", "3"), ("whole", "1")],
      ["E3"],
    ),
    (
      "こぼれた先の数式バーは空",
      [("q", "3"), ("whole", "1"), ("in", "formulas")],
      [],
    ),
  ]
  for c in cases {
    assert_eq(found_ats(find_of(s, c.1).1), c.2, msg=c.0)
  }
}

///|
test "find_reply: 合うセルは @view.cell_write_limit 件までで、超えれば truncated" {
  let wb = @core.Workbook::new()
  let z = @core.Sheet::new("Zeta")
  for i in 0..<=@view.cell_write_limit {
    z.set({ row: i, col: 0, }, @core.Cell::of_value(Text("x"))) |> ignore
  }
  wb.add_sheet(z) |> ignore
  let s = State::new("t.xlsx", Built(wb), 46024.0)
  let (_, j) = find_of(s, [("q", "x")])
  assert_eq(found_ats(j).length(), @view.cell_write_limit)
  assert_true(j is Object(o) && o.get("truncated") is Some(True))
}
