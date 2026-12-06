///|
fn array_formula(f : String, range : String) -> @core.Cell {
  @core.Cell::new(Empty, formula={
    text: f,
    kind: Array(@core.Range::parse(range).unwrap()),
  })
}

///|
test "配列数式は範囲のセルに値を配り、下流もつながる" {
  let book = book_of([
    ("A1", V(n(1.0))),
    ("A2", V(n(2.0))),
    ("A3", V(n(3.0))),
    ("C1", F("B2+B3", Empty)),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc
  .set_cell("Sheet1", key("B1").at, array_formula("A1:A3*10", "B1:B3"))
  .unwrap()
  |> ignore
  // (セル, 期待)
  let cases = [
    ("B1", n(10.0)),
    ("B2", n(20.0)),
    ("B3", n(30.0)),
    ("C1", n(50.0)),
  ]
  for c in cases {
    assert_eq(value(book, c.0), c.1, msg=c.0)
  }
  let r = set_value(calc, "A3", n(4.0))
  assert_eq(value(book, "B3"), n(40.0))
  assert_eq(value(book, "C1"), n(60.0))
  assert_eq(r.changed, keys(["C1", "B3"]))
  // 結果より広い範囲は #N/A、1 つの値は広げる
  calc
  .set_cell("Sheet1", key("D1").at, array_formula("{1,2}", "D1:F1"))
  .unwrap()
  |> ignore
  assert_eq(value(book, "F1"), Error(NA))
  calc
  .set_cell("Sheet1", key("G1").at, array_formula("SUM(A1:A3*2)", "G1:G2"))
  .unwrap()
  |> ignore
  assert_eq(value(book, "G2"), n(14.0))
}

///|
test "配列数式の範囲の一部は書けず、持ち主を書くと配列数式ごと置き換える" {
  let book = book_of([
    ("A1", V(n(1.0))),
    ("A2", V(n(2.0))),
    ("C1", F("B2+1", Empty)),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc
  .set_cell("Sheet1", key("B1").at, array_formula("A1:A2", "B1:B2"))
  .unwrap()
  |> ignore
  assert_eq(value(book, "C1"), n(3.0))
  // 根拠: Excel は配列数式の一部を変えると「配列の一部を変更することはできません」で断る
  assert_eq(
    calc.set_cell("Sheet1", key("B2").at, @core.Cell::new(n(9.0))),
    Err(PartOfArray(key("B1"))),
  )
  assert_eq(value(book, "B2"), n(2.0))
  let r = set_value(calc, "B1", n(5.0))
  assert_eq(value(book, "B2"), Empty)
  assert_eq(value(book, "C1"), n(1.0))
  // 空にした範囲のセルも、値が変わったので changed に入る
  assert_eq(r.changed, keys(["C1", "B2"]))
  // 範囲が外れたので、B2 は書ける
  assert_true(set_value(calc, "B2", n(9.0)).changed == keys(["C1"]))
}

///|
test "配列数式の OFFSET の範囲を書くと計算し、範囲の外なら計算しない" {
  let book = book_of([("A1", V(n(1.0))), ("A2", V(n(2.0))), ("A3", V(n(3.0)))])
  let calc = @calc.Calc::new(book, today=0)
  calc
  .set_cell(
    "Sheet1",
    key("B1").at,
    array_formula("OFFSET(A1,0,0,3,1)*10", "B1:B3"),
  )
  .unwrap()
  |> ignore
  assert_eq(value(book, "B3"), n(30.0))
  let r = set_value(calc, "A3", n(4.0))
  assert_eq(r.changed, keys(["B3"]))
  assert_eq(value(book, "B3"), n(40.0))
  assert_eq(set_value(calc, "A4", n(9.0)).changed, [])
  // 1 つの値を読む引数に渡した OFFSET の範囲（持ち上げ）も、書けば計算し直す
  calc
  .set_cell(
    "Sheet1",
    key("C1").at,
    array_formula("ABS(OFFSET(A1,0,0,3,1))", "C1:C3"),
  )
  .unwrap()
  |> ignore
  assert_eq(value(book, "C3"), n(4.0))
  set_value(calc, "A3", n(-5.0)) |> ignore
  assert_eq(value(book, "C3"), n(5.0))
}

///|
/// 配列数式の範囲のセルは、持ち主の式を持つとみなす（ISFORMULA と FORMULATEXT、SUBTOTAL の入れ子の判定）。
/// こぼれる式のこぼした値のセルは式を持たない。
test "ISFORMULA は配列数式の範囲のセルを真に、こぼした値のセルを偽にする" {
  let book = book_of([
    ("A1", V(n(1.0))),
    ("A2", V(n(2.0))),
    ("D1", F("ISFORMULA(B2)", Empty)),
    ("D2", F("FORMULATEXT(B2)", Empty)),
    ("D3", F("ISFORMULA(C2)", Empty)),
    ("D4", F("ISFORMULA(C1)", Empty)),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc
  .set_cell("Sheet1", key("B1").at, array_formula("A1:A2*10", "B1:B2"))
  .unwrap()
  |> ignore
  calc
  .set_cell(
    "Sheet1",
    key("C1").at,
    @core.Cell::new(
      Empty,
      formula=@core.Formula::spill("A1:A2+1", key("C1").at),
    ),
  )
  .unwrap()
  |> ignore
  calc.recalc_all() |> ignore
  assert_eq(value(book, "C2"), n(3.0))
  assert_eq(value(book, "D1"), Bool(true))
  assert_eq(value(book, "D2"), Text("=A1:A2*10"))
  assert_eq(value(book, "D3"), Bool(false))
  assert_eq(value(book, "D4"), Bool(true))
}
