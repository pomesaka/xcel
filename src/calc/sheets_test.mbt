///|
/// 再計算が SHEET と SHEETS に、ブックのシートの並びを渡す（Env の sheet_names）。
test "SHEET と SHEETS は、ブックのシートの並びと数を読む" {
  let book = book_of([
    ("A1", F("SHEETS()", Empty)),
    ("A2", F("SHEET(\"sheet2\")", Empty)),
    ("Sheet2!A1", F("SHEET()", Empty)),
    ("Sheet2!A2", F("SHEET(Sheet1!B1)", Empty)),
  ])
  let calc = @calc.Calc::new(book, today=46000)
  calc.recalc_all() |> ignore
  assert_eq(value(book, "A1"), n(2.0))
  assert_eq(value(book, "A2"), n(2.0))
  assert_eq(value(book, "Sheet2!A1"), n(2.0))
  assert_eq(value(book, "Sheet2!A2"), n(1.0))
}

///|
/// 3D 参照の式と、3D 参照を指す名前を通す式のブック。Sheet1〜Sheet4 の A1 は 1、2、3、4。
fn cube_book() -> @core.Workbook {
  book_of(
    [
      ("A1", V(n(1.0))),
      ("Sheet2!A1", V(n(2.0))),
      ("Sheet3!A1", V(n(3.0))),
      ("Sheet4!A1", V(n(4.0))),
      ("B1", F("SUM(Sheet2:Sheet4!A1)", Empty)),
      ("B2", F("SUM(Sheet4:Sheet2!A1)", Empty)),
      ("B3", F("SUM(My3D)", Empty)),
      ("B4", F("SUM(Sheet1!A1)", Empty)),
      ("B5", F("SUM(Sheet4:Sheet4!A1)", Empty)),
    ],
    names=[("My3D", None, "Sheet2:Sheet4!A1")],
    sheets=["Sheet1", "Sheet2", "Sheet3", "Sheet4"],
  )
}

///|
test "3D 参照の式は、間か端のシートのセルを書けば計算し直し、並びの外のシートでは計算し直さない" {
  let book = cube_book()
  let calc = @calc.Calc::new(book, today=46000)
  calc.recalc_all() |> ignore
  for k in ["B1", "B2", "B3"] {
    assert_eq(value(book, k), n(9.0), msg=k)
  }
  // (書くセル, 計算し直す式)
  let cases = [
    ("Sheet3!A1", ["B1", "B2", "B3"]),
    ("Sheet4!A1", ["B1", "B2", "B3", "B5"]),
    ("A1", ["B4"]),
  ]
  for c in cases {
    let r = set_value(calc, c.0, n(100.0))
    assert_eq(r.changed, keys(c.1), msg=c.0)
  }
  assert_eq(value(book, "B1"), n(202.0))
}

///|
test "sheet_readers は、シートを間か端に含む 3D 参照の式（名前を通すものも）を返し、含まない式を返さない" {
  let book = cube_book()
  let calc = @calc.Calc::new(book, today=46000)
  assert_eq(calc.sheet_readers("sheet3"), keys(["B1", "B2", "B3"]))
  assert_eq(calc.sheet_readers("Sheet4"), keys(["B1", "B2", "B3", "B5"]))
  assert_eq(calc.sheet_readers("Nope"), [])
}
