///|
test "条件付き書式の式を、基準のセルから評価するセルへずらして評価する" {
  let book = book_of([
    ("A1", V(n(5.0))),
    ("A2", V(n(1.0))),
    ("B1", F("A1*2", Empty)),
    ("Sheet2!A1", V(n(9.0))),
  ])
  let calc = @calc.Calc::new(book, today=46000)
  calc.recalc_all() |> ignore
  let ev = calc.cf_evaluator("Sheet1")
  let cr = (s : String) => @core.CellRef::parse(s).unwrap()
  // (式, 基準, 評価するセル, 期待)
  let cases : Array[(String, String, String, Result[@core.Value, String])] = [
    ("A1>3", "A1", "A1", Ok(Bool(true))),
    ("A1>3", "A1", "A2", Ok(Bool(false))),
    ("$A1>3", "A1", "C1", Ok(Bool(true))),
    // 計算済みの式の値を読む
    ("B1=10", "A1", "A1", Ok(Bool(true))),
    ("Sheet2!A1", "A1", "A1", Ok(n(9.0))),
    ("TODAY()", "A1", "A1", Ok(n(46000.0))),
    ("1/0", "A1", "A1", Ok(Error(Div0))),
  ]
  for c in cases {
    let (f, origin, at, want) = c
    assert_eq((ev.eval)(f, cr(origin), cr(at)), want, msg=f + " @" + at)
  }
  // 評価できない式は Err
  assert_true((ev.eval)("WEBSERVICE(1,A:A,B:B)", cr("A1"), cr("A1")) is Err(_))
  assert_true((ev.eval)("SUM(", cr("A1"), cr("A1")) is Err(_))
  assert_true(
    (calc.cf_evaluator("無い").eval)("1", cr("A1"), cr("A1")) is Err(_),
  )
}

///|
test "入力規則の選択肢の式を値の並びにする" {
  let book = book_of(
    [
      ("Sheet2!A1", V(Text("a"))),
      ("Sheet2!A2", V(Text("b"))),
      ("Sheet2!B1", V(Text("x"))),
      ("Sheet2!A3", V(Text("c"))),
    ],
    names=[("一覧", None, "Sheet2!$A$1:$A$2")],
  )
  let calc = @calc.Calc::new(book, today=0)
  let ev = calc.validation_evaluator("Sheet1")
  let origin = @core.CellRef::parse("C3").unwrap()
  let t = (s : String) => @core.Value::Text(s)
  // (式, 期待)
  let cases : Array[(String, Result[Array[@core.Value], String])] = [
    ("Sheet2!$A$1:$A$2", Ok([t("a"), t("b")])),
    ("Sheet2!$A$1:$B$1", Ok([t("a"), t("x")])),
    ("一覧", Ok([t("a"), t("b")])),
    (
      "OFFSET(Sheet2!$A$1,0,0,COUNTA(Sheet2!$A:$A),1)",
      Ok([t("a"), t("b"), t("c")]),
    ),
    ("Sheet2!$A:$A", Ok([t("a"), t("b"), t("c")])),
    ("{1,2}", Ok([n(1.0), n(2.0)])),
  ]
  for c in cases {
    assert_eq((ev.expand)(c.0, origin), c.1, msg=c.0)
  }
  assert_true((ev.expand)("FOO.BAR(", origin) is Err(_))
  // 独自の式の規則
  assert_eq(
    (ev.eval)("ISERROR(DATEVALUE(\"2026/1/1\"))", origin, origin),
    Ok(Bool(false)),
  )
}

///|
/// 能力の確かめのブックの custom の規則と同じ形（値は作り物）。規則を掛けたセル自身を読み、日付の文字か、
/// 日付の形式のセルの数なら受ける。sqref の範囲は 2 つで、式は並びの左上（O5）を基準に書かれる。
test "入力規則の式を、評価するセルが打った値を持つとして評価する。ブックは書き換えない" {
  let book = book_of([
    ("O7", V(n(1.0))),
    ("O8", V(n(1.0))),
    ("Q5", F("O8*2", n(2.0))),
    ("A1", V(Text("x"))),
    ("A2", V(Text("y"))),
  ])
  book.styles.cell_formats.push(
    @core.CellFormat::new(num_fmt_id=14, font_id=0, fill_id=0),
  )
  let date_style = book.styles.cell_formats.length() - 1
  let sheet = book.sheet("Sheet1").unwrap()
  let o7 = @core.CellRef::parse("O7").unwrap()
  book
  .setup_writer()
  .set(sheet, o7, sheet.get(o7).unwrap().with_style(date_style))
  .unwrap()
  let calc = @calc.Calc::new(book, today=46000)
  calc.recalc_all() |> ignore
  let cr = (s : String) => @core.CellRef::parse(s).unwrap()
  let rule = "OR(NOT(ISERROR(DATEVALUE(O5))),AND(ISNUMBER(O5),LEFT(CELL(\"format\",O5))=\"D\"))"
  // (式, 基準, 評価するセル, 打った値, 期待)
  let cases : Array[(String, String, String, @core.Value, @core.Value)] = [
    (rule, "O5", "O8", Text("2026/1/2"), Bool(true)),
    (rule, "O5", "O8", Text("abc"), Bool(false)),
    // 数は、セルの形式が日付のときだけ受ける
    (rule, "O5", "O7", n(46024.0), Bool(true)),
    (rule, "O5", "O8", n(46024.0), Bool(false)),
    // 範囲を読む式も、打ったセルは打った値で読む（使っている範囲の外のセルでも）
    ("COUNTIF($A$1:$A$9,A1)=1", "A1", "A9", Text("x"), Bool(false)),
    ("COUNTIF($A$1:$A$9,A1)=1", "A1", "A9", Text("z"), Bool(true)),
    // 打ったセルを読む式（Q5 = O8*2）の値は、今の値のまま
    ("$Q$5", "O5", "O8", n(100.0), n(2.0)),
  ]
  for c in cases {
    let (f, origin, at, input, want) = c
    let ev = calc.validation_evaluator("Sheet1", input={
      at: cr(at),
      value: input,
      num_fmt: None,
    })
    assert_eq((ev.eval)(f, cr(origin), cr(at)), Ok(want), msg="\{at} \{f}")
  }
  // 別のシートの同じ番地は差し替えない
  let ev = calc.validation_evaluator("Sheet1", input={
    at: cr("O8"),
    value: n(9.0),
    num_fmt: None,
  })
  assert_eq((ev.eval)("Sheet2!O8", cr("A1"), cr("A1")), Ok(n(0.0)))
  assert_eq((ev.eval)("Sheet1!O8", cr("A1"), cr("A1")), Ok(n(9.0)))
  // 選択肢の展開も、打った値で読む
  assert_eq((ev.expand)("$O$7:$O$8", cr("A1")), Ok([n(1.0), n(9.0)]))
  // 日付と打った数（打った形の形式 14）は、標準のセルでは日付の形式として CELL("format") が読む。
  // 形式の付いたセルでは、書き込みと同じく打った形の形式を当てない
  let typed = (at : String, fmt : @core.NumFmtSpec?) => {
    let ev = calc.validation_evaluator("Sheet1", input={
      at: cr(at),
      value: n(46024.0),
      num_fmt: fmt,
    })
    (ev.eval)("CELL(\"format\",\{at})", cr(at), cr(at))
  }
  assert_eq(typed("O8", Some(Builtin(14))), Ok(Text("D4")))
  // 書式の文字（$ を打った形）も同じ。ブックの numFmts には足さない
  assert_eq(typed("O8", Some(Code("\"$\"#,##0"))), Ok(Text("C0")))
  assert_eq(book.styles.num_fmt_code(164), None)
  assert_eq(typed("O8", None), Ok(Text("G")))
  assert_eq(sheet.get(cr("O8")).unwrap().style, 0)
  // 確かめるだけで書かない
  assert_eq(sheet.get(cr("O8")).unwrap().value, n(1.0))
}

///|
test "hyperlink_target: セルの HYPERLINK の式の行き先を、計算済みの値で評価する" {
  let book = book_of([
    ("A1", V(Text("https://example.com/"))),
    ("B1", F("HYPERLINK(A1&\"q\",\"開く\")", Empty)),
    ("B2", F("HYPERLINK(\"#Sheet2!A1\")", Empty)),
    ("B3", F("A1", Empty)),
    ("B4", V(Text("https://example.com/"))),
  ])
  let calc = @calc.Calc::new(book, today=46000)
  calc.recalc_all() |> ignore
  let cr = (s : String) => @core.CellRef::parse(s).unwrap()
  let cases : Array[(String, String, String?)] = [
    ("Sheet1", "B1", Some("https://example.com/q")),
    ("sheet1", "B2", Some("#Sheet2!A1")),
    ("Sheet1", "B3", None),
    // 文字だけのセルと空のセルはリンクでない
    ("Sheet1", "B4", None),
    ("Sheet1", "Z9", None),
    ("無い", "B1", None),
  ]
  for c in cases {
    assert_eq(calc.hyperlink_target(c.0, cr(c.1)), c.2, msg=c.0 + "!" + c.1)
  }
}
