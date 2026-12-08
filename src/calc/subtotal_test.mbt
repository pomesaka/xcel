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
  .setup_writer()
  .set_row_info(
    book.sheet("Sheet1").unwrap(),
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
  book
  .setup_writer()
  .set_auto_filter(
    sheet,
    Some({
      range: @core.Range::parse("A1:A4").unwrap(),
      columns: [{ col: 0, criterion: Kept("<top10 val=\"1\"/>"), }],
    }),
  )
  .unwrap()
  let hide : @core.RowInfo = {
    height: None,
    hidden: true,
    style: None,
    outline_level: 0,
    collapsed: false,
  }
  // 行 3（値 2）はフィルターの範囲の中、行 5（値 8）は外
  book.setup_writer().set_row_info(sheet, 2, Some(hide)).unwrap()
  book.setup_writer().set_row_info(sheet, 4, Some(hide)).unwrap()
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

///|
test "Calc::set_hidden_spans: 1 つでもシートの外なら何も隠さず、通れば全部の範囲を隠して読む式を 1 回で計算し直す" {
  let book = book_of([
    ("A1", V(n(1.0))),
    ("A2", V(n(2.0))),
    ("A3", V(n(4.0))),
    ("A4", V(n(8.0))),
    ("B1", F("SUBTOTAL(109,A1:A4)", Empty)),
  ])
  let calc = @calc.Calc::new(book, today=46000)
  calc.recalc_all() |> ignore
  let sheet = book.sheet("Sheet1").unwrap()
  assert_true(
    calc.set_hidden_spans("Sheet1", Rows, [(0, 0), (2, @core.MAX_ROWS)], true)
    is Err(Model(OutOfBounds(_))),
  )
  assert_eq(sheet.row_hidden(0), false)
  assert_eq(value(book, "B1"), n(15.0))
  // 重なる範囲を渡しても、読む式は 1 つで、変わった値は 1 つ
  let report = calc
    .set_hidden_spans("Sheet1", Rows, [(0, 0), (2, 3), (3, 3)], true)
    .unwrap()
  assert_eq([0, 1, 2, 3].map(r => sheet.row_hidden(r)), [
    true, false, true, true,
  ])
  assert_eq((value(book, "B1"), report.changed.length()), (n(2.0), 1))
}

///|
/// 見出し A1、値 A2:A5 = 1, 2, 4, 8。B1 は SUBTOTAL(9)、B2 は SUBTOTAL(109)、C1 は B2 の下流。
fn filter_book() -> @core.Workbook {
  book_of([
    ("A1", V(Text("n"))),
    ("A2", V(n(1.0))),
    ("A3", V(n(2.0))),
    ("A4", V(n(4.0))),
    ("A5", V(n(8.0))),
    ("B1", F("SUBTOTAL(9,A2:A5)", Empty)),
    ("B2", F("SUBTOTAL(109,A2:A5)", Empty)),
    ("C1", F("B2*10", Empty)),
  ])
}

///|
fn gt(x : String) -> @core.FilterColumn {
  { col: 0, criterion: Custom(all=false, conds=[{ op: Gt, value: x, }]), }
}

///|
fn rows_hidden(book : @core.Workbook) -> Array[Bool] {
  let s = book.sheet("Sheet1").unwrap()
  [1, 2, 3, 4].map(r => s.row_hidden(r))
}

///|
test "set_auto_filter: 条件を当てて行の隠れを作り直し、SUBTOTAL を計算し直す" {
  let a1a5 = @core.Range::parse("A1:A5").unwrap()
  // (名前, 前に置くフィルター, 当てるフィルター, 隠れ, B1, B2, 隠れを変えた行と前の隠れ)
  let cases : Array[
    (
      String,
      @core.AutoFilter?,
      @core.AutoFilter?,
      Array[Bool],
      Double,
      Double,
      Array[(Int32, Bool)],
    ),
  ] = [
    (
      "条件を当てると、満たさない行を隠し、9 でも 109 でも除く",
      None,
      Some({ range: a1a5, columns: [gt("1")], }),
      [true, false, false, false],
      14.0,
      14.0,
      [(1, false)],
    ),
    (
      "条件を替えると、前に隠した行も作り直す",
      Some({ range: a1a5, columns: [gt("1")], }),
      Some({ range: a1a5, columns: [gt("3")], }),
      [true, true, false, false],
      12.0,
      12.0,
      [(2, false)],
    ),
    (
      "外すと、前の範囲の行を全部見せる",
      Some({ range: a1a5, columns: [gt("3")], }),
      None,
      [false, false, false, false],
      15.0,
      15.0,
      [(1, true), (2, true)],
    ),
    (
      "範囲を縮めると、外れた行は見せる",
      Some({ range: a1a5, columns: [gt("3")], }),
      Some({ range: @core.Range::parse("A1:A3").unwrap(), columns: [gt("1")], }),
      [true, false, false, false],
      14.0,
      14.0,
      [(2, true)],
    ),
  ]
  for c in cases {
    let book = filter_book()
    let calc = @calc.Calc::new(book, today=46000)
    calc.recalc_all() |> ignore
    if c.1 is Some(_) {
      calc.set_auto_filter("Sheet1", c.1).unwrap() |> ignore
    }
    let (_, changed) = calc.set_auto_filter("Sheet1", c.2).unwrap()
    assert_eq((c.0, rows_hidden(book)), (c.0, c.3))
    assert_eq((c.0, book.sheet("Sheet1").unwrap().auto_filter()), (c.0, c.2))
    assert_eq((c.0, value(book, "B1")), (c.0, n(c.4)))
    assert_eq((c.0, value(book, "B2")), (c.0, n(c.5)))
    assert_eq((c.0, value(book, "C1")), (c.0, n(c.5 * 10.0)))
    assert_eq((c.0, changed), (c.0, c.6))
  }
}

///|
/// フィルターの範囲を外すと、手で隠した行の扱いになり、SUBTOTAL の 9 は数え直す。
test "set_auto_filter: rows を渡すと条件を当てずにその隠れを置く（元に戻す）" {
  let book = filter_book()
  let calc = @calc.Calc::new(book, today=46000)
  calc.recalc_all() |> ignore
  let a1a5 = @core.Range::parse("A1:A5").unwrap()
  let kept : @core.AutoFilter = {
    range: a1a5,
    columns: [{ col: 0, criterion: Kept("<top10 val=\"1\"/>"), }],
  }
  calc.set_auto_filter("Sheet1", Some(kept), rows=[(1, 3, true)]).unwrap()
  |> ignore
  assert_eq(rows_hidden(book), [true, true, true, false])
  assert_eq(value(book, "B1"), n(8.0))
  // Kept を持つフィルターに条件を当て直すのは断り、何も変えない
  let r = calc.set_auto_filter(
    "Sheet1",
    Some({ range: a1a5, columns: [gt("0")], }),
  )
  assert_true(r is Err(KeptFilter(_)))
  assert_eq(book.sheet("Sheet1").unwrap().auto_filter(), Some(kept))
  assert_eq(rows_hidden(book), [true, true, true, false])
  // 範囲だけを替えても断る（Kept の条件の隠れを作り直すことになる）
  let r = calc.set_auto_filter("Sheet1", Some({ ..kept, columns: [], }))
  assert_true(r is Err(KeptFilter(_)))
  // 外すのは受ける
  calc.set_auto_filter("Sheet1", None).unwrap() |> ignore
  assert_eq(rows_hidden(book), [false, false, false, false])
  assert_eq(value(book, "B1"), n(15.0))
  // 隠れた行を残してフィルターだけを外すと、手で隠した行になり、9 では数える
  calc.set_auto_filter("Sheet1", Some(kept), rows=[(1, 1, true)]).unwrap()
  |> ignore
  assert_eq(value(book, "B1"), n(14.0))
  calc.set_auto_filter("Sheet1", None, rows=[]).unwrap() |> ignore
  assert_eq(rows_hidden(book), [true, false, false, false])
  assert_eq(value(book, "B1"), n(15.0))
  assert_eq(value(book, "B2"), n(14.0))
  assert_true(calc.set_auto_filter("Nope", None) is Err(NoSheet(_)))
  // rows の範囲がシートの外か逆さなら断り、何も変えない
  for bad in [(-1, 0, true), (3, 2, true), (0, @core.MAX_ROWS, true)] {
    assert_true(
      calc.set_auto_filter("Sheet1", Some(kept), rows=[bad]) is Err(Model(_)),
    )
  }
  assert_eq(book.sheet("Sheet1").unwrap().auto_filter(), None)
}

///|
/// 表 A1:A6（見出し 1、集計 1）のブック。オートフィルターは filter（無ければ付けない）で、conditions なら
/// 1 列目に条件（解釈しない条件）を持つ。表の外の A7 にも値を置く。
/// 値は 1 から 32 の 2 の累乗で、隠した行が合計から分かる。SUBTOTAL はほかのシートから読む。
fn table_filter_book(
  filter : String?,
  conditions~ : Bool = true,
) -> @core.Workbook {
  let book = book_of([
    ("A1", V(Text("a"))),
    ("A2", V(n(1.0))),
    ("A3", V(n(2.0))),
    ("A4", V(n(4.0))),
    ("A5", V(n(8.0))),
    ("A6", V(n(16.0))),
    ("A7", V(n(32.0))),
    ("Sheet2!A1", F("SUBTOTAL(9,Sheet1!A1:A7)", Empty)),
    ("Sheet2!A2", F("SUBTOTAL(109,Sheet1!A1:A7)", Empty)),
  ])
  book
  .add_table("Sheet1", {
    name: "T",
    range: @core.Range::parse("A1:A6").unwrap(),
    header_rows: 1,
    totals_rows: 1,
    columns: [{ name: "a", calculated: None, totals_formula: None, }],
    auto_filter: filter.map(f => @core.AutoFilter::{
      range: @core.Range::parse(f).unwrap(),
      columns: if conditions {
        [{ col: 0, criterion: Kept("<top10 val=\"1\"/>"), }]
      } else {
        []
      },
    }),
  })
  .unwrap()
  book
}

///|
fn hide_row(book : @core.Workbook, row : Int32) -> Unit {
  book
  .setup_writer()
  .set_row_info(
    book.sheet("Sheet1").unwrap(),
    row,
    Some({
      height: None,
      hidden: true,
      style: None,
      outline_level: 0,
      collapsed: false,
    }),
  )
  .unwrap()
}

///|
/// 表のオートフィルターの範囲（見出しを除く）の中で隠れた行は、フィルターで隠れた行として 9 でも除く。
/// 範囲の外（集計の行、表の外）と、オートフィルターの無い表か条件の無いオートフィルターの表で隠れた行は手で隠した行で、
/// 9 では数える。
test "SUBTOTAL は、表のオートフィルターで隠れた行をどの番号でも除く" {
  // (what, 表のオートフィルター, 隠す行（0 から）, SUBTOTAL(9), SUBTOTAL(109))
  let cases : Array[(String, String?, Int32, Double, Double)] = [
    ("データの最後の行（範囲の境）", Some("A1:A5"), 4, 55.0, 55.0),
    (
      "集計の行（表の中でオートフィルターの外）",
      Some("A1:A5"),
      5,
      63.0,
      47.0,
    ),
    ("表の外の行", Some("A1:A5"), 6, 63.0, 31.0),
    ("オートフィルターの無い表", None, 2, 63.0, 61.0),
    ("見出しだけのオートフィルター", Some("A1:A1"), 2, 63.0, 61.0),
  ]
  for c in cases {
    let (what, filter, row, nine, hundred) = c
    let book = table_filter_book(filter)
    hide_row(book, row)
    let calc = @calc.Calc::new(book, today=46000)
    calc.recalc_all() |> ignore
    assert_eq(value(book, "Sheet2!A1"), n(nine), msg=what)
    assert_eq(value(book, "Sheet2!A2"), n(hundred), msg=what)
  } // 条件の無いオートフィルター（▼ だけ）は行を隠さないので、その範囲で隠れた行は手で隠した行
  let book = table_filter_book(Some("A1:A5"), conditions=false)
  hide_row(book, 4)
  let calc = @calc.Calc::new(book, today=46000)
  calc.recalc_all() |> ignore
  assert_eq(value(book, "Sheet2!A1"), n(63.0))
  assert_eq(value(book, "Sheet2!A2"), n(55.0))
}

///|
/// 行の編集で表と一緒に動いた表のオートフィルターで、隠れた行をフィルターで隠れた行として除く。
test "SUBTOTAL は、行の挿入で動いた表のオートフィルターで隠れた行を除く" {
  let book = table_filter_book(Some("A1:A5"))
  hide_row(book, 4)
  let calc = @calc.Calc::new(book, today=46000)
  calc.recalc_all() |> ignore
  calc
  .edit_lines("Sheet1", Insert(axis=Rows, at=0, count=2, across=Whole))
  .unwrap()
  |> ignore
  assert_eq(value(book, "Sheet2!A1"), n(55.0))
}
