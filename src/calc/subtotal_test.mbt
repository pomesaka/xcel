///|
/// 再計算が SUBTOTAL に、ブックの行の非表示とセルの式を渡す（Env の row_hidden と cell_formula）。
test "SUBTOTAL は、ブックの隠れた行と、範囲の中の小計の式のセルを除く" {
  let book = book_of([
    ("A1", V(n(1.0))),
    ("A2", V(n(2.0))),
    ("A3", F("SUBTOTAL(9,A1:A2)", Empty)),
    ("A4", V(n(4.0))),
    ("B1", F("SUBTOTAL(9,A1:A4)", Empty)),
    ("B2", F("SUBTOTAL(109,A1:A4)", Empty)),
    ("Sheet2!A1", F("SUBTOTAL(109,Sheet1!A1:A4)", Empty)),
  ])
  book
  .sheet("Sheet1")
  .unwrap()
  .set_row_info(
    1,
    Some({
      height: None,
      hidden: true,
      style: None,
      outline_level: 0,
      collapsed: false,
    }),
  )
  .unwrap()
  let calc = @calc.Calc::new(book, today=46000)
  calc.recalc_all() |> ignore
  assert_eq(value(book, "A3"), n(3.0))
  assert_eq(value(book, "B1"), n(7.0))
  assert_eq(value(book, "B2"), n(5.0))
  assert_eq(value(book, "Sheet2!A1"), n(5.0))
}
