///|
test "書いたセルから、参照の種類ごとに依存がつながる" {
  // (式, 書くセル, 書く値, 期待する式の値)
  let cases : Array[(String, String, Double, Double)] = [
    ("A1*2", "A1", 5.0, 10.0),
    ("SUM(A1:A3)", "A3", 5.0, 5.0),
    ("SUM(A1:A3)", "A1", 5.0, 5.0),
    ("SUM(A:A)", "A500", 5.0, 5.0),
    ("SUM(2:2)", "XFD2", 5.0, 5.0),
    ("Sheet2!A1+1", "Sheet2!A1", 5.0, 6.0),
    ("'sheet2'!A1+1", "Sheet2!A1", 5.0, 6.0),
    ("SUM(範囲)", "A2", 5.0, 5.0),
    ("INDEX(A1:A3,2)", "A2", 5.0, 5.0),
    // `:` でつないだ範囲は、間のセルも読む
    ("SUM(A1:B1:A3)", "A2", 5.0, 5.0),
    ("SUM(A1:INDEX(B:B,3))", "A2", 5.0, 5.0),
  ]
  for c in cases {
    let (f, at, v, want) = c
    let book = book_of([("Z1", F(f, Empty))], names=[
      ("範囲", None, "Sheet1!$A$1:$A$2"),
    ])
    let calc = @calc.Calc::new(book, today=0)
    calc.recalc_all() |> ignore
    let r = set_value(calc, at, n(v))
    assert_eq(value(book, "Z1"), n(want), msg=f)
    assert_eq(r.changed, keys(["Z1"]), msg=f)
  }
}

///|
test "下流でない式は計算し直さない" {
  // 古い値（-1）を残した式を置き、計算されないことを値で見る
  let cases : Array[(String, String)] = [
    ("SUM(A1:A3)", "A4"),
    ("SUM(A1:A3)", "B1"),
    ("A1", "Sheet2!A1"),
    ("Sheet2!A1", "A1"),
  ]
  for c in cases {
    let (f, at) = c
    let book = book_of([("Z1", F(f, n(-1.0)))])
    let calc = @calc.Calc::new(book, today=0)
    let r = set_value(calc, at, n(5.0))
    assert_eq(r.changed, [], msg=f + " " + at)
    assert_eq(value(book, "Z1"), n(-1.0), msg=f + " " + at)
  }
}

///|
test "推移的な下流まで計算する" {
  let book = book_of([
    ("A1", V(n(1.0))),
    ("B1", F("A1+1", Empty)),
    ("C1", F("B1+1", Empty)),
    ("Sheet2!A1", F("Sheet1!C1+1", Empty)),
    ("D1", F("Sheet2!A1+1", Empty)),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  let r = set_value(calc, "A1", n(10.0))
  assert_eq(r.changed, keys(["B1", "C1", "D1", "Sheet2!A1"]))
  assert_eq(value(book, "D1"), n(14.0))
}

///|
test "式を書くと依存を付け替える" {
  let book = book_of([
    ("A1", V(n(1.0))),
    ("C1", V(n(3.0))),
    ("B1", F("A1", Empty)),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  let r = set_formula(calc, "B1", "C1*2")
  assert_eq(r.changed, keys(["B1"]))
  assert_eq(value(book, "B1"), n(6.0))
  assert_eq(set_value(calc, "A1", n(100.0)).changed, [])
  set_value(calc, "C1", n(4.0)) |> ignore
  assert_eq(value(book, "B1"), n(8.0))
  // 式を値で上書きすると、下流は新しい値で計算される
  set_formula(calc, "D1", "B1+1") |> ignore
  set_value(calc, "B1", n(50.0)) |> ignore
  assert_eq(value(book, "D1"), n(51.0))
  assert_eq(set_value(calc, "C1", n(9.0)).changed, [])
}

///|
test "set_cell の誤り" {
  let book = book_of([("A1", V(n(1.0)))])
  let calc = @calc.Calc::new(book, today=0)
  assert_eq(
    calc.set_cell("無い", { row: 0, col: 0, }, @core.Cell::of_value(n(1.0))),
    Err(NoSheet("無い")),
  )
  let r = calc.set_cell(
    "Sheet1",
    { row: @core.MAX_ROWS, col: 0, },
    @core.Cell::of_value(n(1.0)),
  )
  assert_true(r is Err(Model(OutOfBounds(_))))
  assert_eq(value(book, "A1"), n(1.0))
}
