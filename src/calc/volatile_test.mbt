///|
test "揮発性の関数を含む式は、どのセルを書いても下流まで計算する" {
  let book = book_of(
    [
      ("A2", V(n(1.0))),
      ("B1", F("OFFSET(A1,1,0)+TODAY()*0", Empty)),
      ("C1", F("B1+1", Empty)),
      ("D1", F("A2*1", n(-1.0))),
      ("E1", F("揮発", Empty)),
    ],
    names=[("揮発", None, "TODAY()")],
  )
  let calc = @calc.Calc::new(book, today=46000)
  calc.recalc_all() |> ignore
  let r = set_value(calc, "A2", n(7.0))
  assert_eq(value(book, "B1"), n(7.0))
  assert_eq(value(book, "C1"), n(8.0))
  assert_true(r.changed.contains(key("C1")))
  // 揮発性でない D1 に古い値を置き直し、無関係の Z9 を書く。D1 は計算されず古い値が残る
  book
  .sheet("Sheet1")
  .unwrap()
  .set(key("D1").at, {
    value: n(-1.0),
    formula: Some(@core.Formula::normal("A2*1")),
    style: 0,
  })
  .unwrap()
  let r2 = set_value(calc, "Z9", n(1.0))
  assert_eq(r2.changed, [])
  assert_eq(value(book, "D1"), n(-1.0))
  assert_eq(value(book, "E1"), n(46000.0))
}

///|
test "OFFSET に揮発性の関数が混ざると、範囲の外を書いても計算する" {
  let book = book_of([
    ("A2", V(n(1.0))),
    ("B1", F("OFFSET(A1,1,0)+TODAY()*0", Empty)),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  stale(book, "B1")
  set_value(calc, "Z9", n(1.0)) |> ignore
  assert_eq(value(book, "B1"), n(1.0))
}

///|
test "まだ評価していない OFFSET の式は、どこを書いても計算し、その後は範囲に従う" {
  let book = book_of([
    ("A1", V(n(1.0))),
    ("Z1", F("SUM(OFFSET(A1,0,0,2,1))", n(-1.0))),
  ])
  let calc = @calc.Calc::new(book, today=0)
  set_value(calc, "Z9", n(1.0)) |> ignore
  assert_eq(value(book, "Z1"), n(1.0))
  stale(book, "Z1")
  set_value(calc, "Z9", n(2.0)) |> ignore
  assert_eq(value(book, "Z1"), n(-1.0))
}
