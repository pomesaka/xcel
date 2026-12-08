///|
/// 再計算は、ブックのセルの読みを PHONETIC に渡し、読みのセルを書き換えると計算し直す。
test "PHONETIC はブックのセルの読みを返し、文字を書き換えると文字になる" {
  let book = book_of([
    ("B1", F("PHONETIC(A1)", Empty)),
    ("C1", F("PHONETIC(Sheet2!A1)", Empty)),
  ])
  book
  .setup_writer()
  .set(
    book.sheet("Sheet1").unwrap(),
    key("A1").at,
    @core.Cell::new(Text("漢字"), phonetic="カンジ"),
  )
  .unwrap()
  book
  .setup_writer()
  .set(
    book.sheet("Sheet2").unwrap(),
    key("A1").at,
    @core.Cell::new(Text("東"), phonetic="ヒガシ"),
  )
  .unwrap()
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  assert_eq(value(book, "B1"), Text("カンジ"))
  assert_eq(value(book, "C1"), Text("ヒガシ"))
  calc.set_cell("Sheet1", key("A1").at, @core.Cell::new(Text("新"))).unwrap()
  |> ignore
  assert_eq(value(book, "B1"), Text("新"))
}
