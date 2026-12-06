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

///|
/// オートフィルターの範囲の中で隠れた行は、フィルターで隠れた行として SUBTOTAL の 9 でも除く。範囲の外で隠れた行は
/// 手で隠した行で、9 では数え、109 では除く。配列数式の範囲のセルは、持ち主の式を持つとみなす。
test "SUBTOTAL は、オートフィルターで隠れた行をどの番号でも除く" {
  let book = book_of([
    ("A1", V(Text("見出し"))),
    ("A2", V(n(1.0))),
    ("A3", V(n(2.0))),
    ("A4", V(n(4.0))),
    ("A5", V(n(8.0))),
    ("B1", F("SUBTOTAL(9,A2:A5)", Empty)),
    ("B2", F("SUBTOTAL(109,A2:A5)", Empty)),
  ])
  let sheet = book.sheet("Sheet1").unwrap()
  sheet
  .set_auto_filter(Some({ range: @core.Range::parse("A1:A4").unwrap(), }))
  .unwrap()
  let hide : @core.RowInfo = {
    height: None,
    hidden: true,
    style: None,
    outline_level: 0,
    collapsed: false,
  }
  // 行 3（値 2）はフィルターの範囲の中、行 5（値 8）は外
  sheet.set_row_info(2, Some(hide)).unwrap()
  sheet.set_row_info(4, Some(hide)).unwrap()
  let calc = @calc.Calc::new(book, today=46000)
  calc.recalc_all() |> ignore
  assert_eq(value(book, "B1"), n(13.0))
  assert_eq(value(book, "B2"), n(5.0))
}
