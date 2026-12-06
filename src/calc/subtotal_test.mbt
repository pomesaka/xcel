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

///|
/// Calc::set_hidden で行の隠れを変えると、その行を読む SUBTOTAL と AGGREGATE（ほかのシートから読む式、
/// 名前の中で呼ぶ式も）と、その下流だけを計算し直す。列を隠しても値は変わらない。
test "set_hidden は、変えた行を読む SUBTOTAL と AGGREGATE と下流を計算し直す" {
  // (名前, 隠す向き, 最初, 最後, 隠すか, 値の変わるセルと値, 変わらないセル)
  let cases : Array[
    (
      String,
      @core.Axis,
      Int32,
      Int32,
      Bool,
      Array[(String, Double)],
      Array[String],
    ),
  ] = [
    (
      "行 2 を隠すと、109 と AGGREGATE と下流と、ほかのシートと名前の式が変わる",
      Rows,
      1,
      1,
      true,
      [
        ("B2", 5.0),
        ("B3", 5.0),
        ("C1", 10.0),
        ("Sheet2!A1", 5.0),
        ("B4", 5.0),
        ("D1", 5.0),
      ],
      ["B1", "B5"],
    ),
    (
      "範囲の外の行を隠しても、何も変わらない",
      Rows,
      9,
      9,
      true,
      [],
      ["B1", "B2", "B3", "C1", "Sheet2!A1", "B4", "B5", "D1"],
    ),
    (
      "列を隠しても、何も変わらない",
      Cols,
      0,
      0,
      true,
      [],
      ["B1", "B2", "B3", "C1", "Sheet2!A1", "B4", "B5", "D1"],
    ),
  ]
  for c in cases {
    let book = book_of(
      [
        ("A1", V(n(1.0))),
        ("A2", V(n(2.0))),
        ("A3", V(n(4.0))),
        ("B1", F("SUBTOTAL(9,A1:A3)", Empty)),
        ("B2", F("SUBTOTAL(109,A1:A3)", Empty)),
        ("B3", F("AGGREGATE(9,5,A1:A3)", Empty)),
        ("C1", F("B2*2", Empty)),
        ("Sheet2!A1", F("SUBTOTAL(109,Sheet1!A1:A3)", Empty)),
        ("B4", F("visible_sum", Empty)),
        ("B5", F("SUM(A1:A3)", Empty)),
        // 評価で決まる参照（OFFSET）越しに隠した行を読む
        ("D1", F("SUBTOTAL(109,OFFSET(A1,0,0,3,1))", Empty)),
      ],
      names=[("visible_sum", None, "SUBTOTAL(109,Sheet1!$A$1:$A$3)")],
    )
    let calc = @calc.Calc::new(book, today=46000)
    calc.recalc_all() |> ignore
    let before = c.6.map(a => value(book, a))
    let report = calc.set_hidden("Sheet1", c.1, c.2, c.3, c.4).unwrap()
    for v in c.5 {
      assert_eq((c.0, v.0, value(book, v.0)), (c.0, v.0, n(v.1)))
    }
    assert_eq((c.0, c.6.map(a => value(book, a))), (c.0, before))
    assert_eq((c.0, report.changed.length()), (c.0, c.5.length()))
  }
}

///|
test "set_hidden: 行と列の隠れをシートに置き、知らないシートと範囲の外を断る" {
  let book = book_of([("A1", V(n(1.0)))])
  let calc = @calc.Calc::new(book, today=46000)
  let sheet = book.sheet("Sheet1").unwrap()
  calc.set_hidden("Sheet1", Rows, 2, 4, true).unwrap() |> ignore
  calc.set_hidden("Sheet1", Cols, 1, 2, true).unwrap() |> ignore
  assert_eq([1, 2, 3, 4, 5].map(r => sheet.row_hidden(r)), [
    false, true, true, true, false,
  ])
  assert_eq([0, 1, 2, 3].map(col => sheet.column_hidden(col)), [
    false, true, true, false,
  ])
  calc.set_hidden("Sheet1", Rows, 3, 3, false).unwrap() |> ignore
  assert_eq(sheet.row_hidden(3), false)
  assert_true(calc.set_hidden("Nope", Rows, 0, 0, true) is Err(NoSheet(_)))
  assert_true(calc.set_hidden("Sheet1", Rows, 2, 1, true) is Err(Model(_)))
}
