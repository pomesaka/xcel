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
