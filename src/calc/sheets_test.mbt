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
