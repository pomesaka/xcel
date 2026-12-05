///|
test "循環参照を見つけ、値を変えずに circular に載せる" {
  // (セル, 循環に入る期待のセル)
  let cases : Array[(Array[(String, Spec)], Array[String])] = [
    ([("A1", F("A1+1", n(7.0)))], ["A1"]),
    ([("A1", F("B1", n(7.0))), ("B1", F("A1", n(7.0)))], ["A1", "B1"]),
    ([("A2", F("SUM(A1:A3)", n(7.0)))], ["A2"]),
    ([("A1", F("自分", n(7.0)))], ["A1"]),
    ([("A3", F("SUM(OFFSET(A1,0,0,3,1))", n(7.0)))], ["A3"]),
    (
      [("A1", F("Sheet2!A1", n(7.0))), ("Sheet2!A1", F("Sheet1!A1", n(7.0)))],
      ["A1", "Sheet2!A1"],
    ),
  ]
  for c in cases {
    let cells = c.0.copy()
    // 循環と関係の無い式も計算されることを見る
    cells.push(("Z1", F("1+1", Empty)))
    let book = book_of(cells, names=[("自分", None, "Sheet1!$A$1")])
    let r = @calc.Calc::new(book, today=0).recalc_all()
    assert_eq(r.circular, keys(c.1), msg=c.1.join(","))
    for k in c.1 {
      assert_eq(value(book, k), n(7.0), msg=k)
    }
    assert_eq(value(book, "Z1"), n(2.0))
  }
}

///|
test "書いて循環ができる、消える" {
  let book = book_of([("A1", V(n(1.0))), ("B1", F("A1+1", Empty))])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  let r = set_formula(calc, "A1", "B1+1")
  assert_eq(r.circular, keys(["A1", "B1"]))
  let r = set_value(calc, "A1", n(5.0))
  assert_eq(r.circular, [])
  assert_eq(value(book, "B1"), n(6.0))
}

///|
test "評価で決まった範囲が自分を含むと循環になり、外れると計算する" {
  let book = book_of([
    ("A1", V(n(1.0))),
    ("B1", V(n(2.0))),
    ("A3", F("SUM(OFFSET(A1,0,0,B1,1))", Empty)),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  assert_eq(value(book, "A3"), n(1.0))
  let r = set_value(calc, "B1", n(3.0))
  assert_eq(r.circular, keys(["A3"]))
  assert_eq(value(book, "A3"), n(1.0))
  let r = set_value(calc, "B1", n(1.0))
  assert_eq(r.circular, [])
  set_value(calc, "A1", n(4.0)) |> ignore
  assert_eq(value(book, "A3"), n(4.0))
}
