///|
test "定義された名前は大文字小文字を区別せず、シートに限った名前を先に使う" {
  // (名前の一覧, 式のあるセル, 式, 期待)
  let cases : Array[
    (Array[(String, Int32?, String)], String, String, @core.Value),
  ] = [
    ([("Rate", None, "2")], "A1", "rate*10", n(20.0)),
    ([("Rate", None, "2")], "A1", "RATE*10", n(20.0)),
    ([("率", None, "1"), ("率", Some(0), "2")], "A1", "率", n(2.0)),
    ([("率", None, "1"), ("率", Some(0), "2")], "Sheet2!A1", "率", n(1.0)),
    ([("率", Some(1), "2")], "A1", "率", Error(Name)),
    ([("率", Some(1), "2")], "Sheet2!A1", "率", n(2.0)),
  ]
  for c in cases {
    let (names, at, f, want) = c
    let book = book_of([(at, F(f, Empty))], names~)
    @calc.Calc::new(book, today=0).recalc_all() |> ignore
    assert_eq(value(book, at), want, msg=f + " @" + at)
  }
}
