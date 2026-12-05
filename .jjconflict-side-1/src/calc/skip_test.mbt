///|
test "評価できない式は値を残して skipped に載せ、下流は保存された値で計算する" {
  let book = book_of([
    ("A1", F("XLOOKUP(1,B:B,C:C)", n(3.0))),
    ("A2", F("SUM(", n(4.0))),
    ("A3", F("A1+A2", Empty)),
  ])
  let r = @calc.Calc::new(book, today=0).recalc_all()
  assert_eq(value(book, "A1"), n(3.0))
  assert_eq(value(book, "A2"), n(4.0))
  assert_eq(value(book, "A3"), n(7.0))
  assert_eq(r.skipped.length(), 2)
  assert_eq(r.skipped[0], (key("A1"), Unimplemented(["XLOOKUP"])))
  assert_true(r.skipped[1] is (k, Unparsable(_)) && k == key("A2"))
  assert_eq(r.changed, keys(["A3"]))
}
