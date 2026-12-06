///|
/// 検索/行列の関数の、Microsoft の文書の Examples。URL は関数ごとにコメントに書く。
/// 次の関数は、Examples の結果が画像か説明の文だけで値が書かれていないので入れていない:
/// CHOOSECOLS、CHOOSEROWS、COLUMN、DROP、EXPAND、FILTER、HSTACK、SORT、SORTBY、TAKE、TOCOL、TOROW、
/// TRANSPOSE、TRIMRANGE、UNIQUE、VLOOKUP、VSTACK、WRAPCOLS、WRAPROWS、XLOOKUP。
test "文書の例: 検索/行列" {
  check_doc_examples([
    // ADDRESS: https://support.microsoft.com/en-us/excel/functions/address-function
    doc("ADDRESS", "=ADDRESS(2,3)", Exact(t("$C$2"))),
    doc("ADDRESS", "=ADDRESS(2,3,2)", Exact(t("C$2"))),
    doc("ADDRESS", "=ADDRESS(2,3,2,FALSE)", Exact(t("R2C[3]"))),
    doc(
      "ADDRESS",
      "=ADDRESS(2,3,1,FALSE,\"[Book1]Sheet1\")",
      Exact(t("'[Book1]Sheet1'!R2C3")),
    ),
    doc(
      "ADDRESS",
      "=ADDRESS(2,3,1,FALSE,\"EXCEL SHEET\")",
      Exact(t("'EXCEL SHEET'!R2C3")),
    ),
    // AREAS: https://support.microsoft.com/en-us/excel/functions/areas-function
    doc("AREAS", "=AREAS(B2:D4)", Exact(n(1))),
    doc("AREAS", "=AREAS((B2:D4,E5,F6:I9))", Exact(n(3))),
    doc("AREAS", "=AREAS(B2:D4 B2)", Exact(n(1))),
    // CHOOSE: https://support.microsoft.com/en-us/excel/functions/choose-function
    doc("CHOOSE", "=CHOOSE(2,A2,A3,A4,A5)", Exact(t("2nd")), cells=nails()),
    doc("CHOOSE", "=CHOOSE(4,B2,B3,B4,B5)", Exact(t("Bolts")), cells=nails()),
    doc("CHOOSE", "=CHOOSE(3,\"Wide\",115,\"world\",8)", Exact(t("world"))),
    doc("CHOOSE", "=SUM(A2:CHOOSE(2,A3,A4,A5))", Exact(n(80)), cells=[
      ("A2", n(23)),
      ("A3", n(45)),
      ("A4", n(12)),
      ("A5", n(10)),
    ]),
    // COLUMNS: https://support.microsoft.com/en-us/excel/functions/columns-function
    doc("COLUMNS", "=COLUMNS(C1:E4)", Exact(n(3))),
    doc("COLUMNS", "=COLUMNS({1,2,3;4,5,6})", Exact(n(3))),
    // FORMULATEXT: https://support.microsoft.com/en-us/excel/functions/formulatext-function
    // C2 の式が、=TODAY() を持つ A2 の式を文字で返す。A2 の値は doc の既定の今日
    doc(
      "FORMULATEXT",
      "=FORMULATEXT(A2)",
      Exact(t("=TODAY()")),
      at="C2",
      cells=[("A2", n(46000))],
      formulas=[("A2", "=TODAY()")],
    ),
    // HLOOKUP: https://support.microsoft.com/en-us/excel/functions/hlookup-function
    doc(
      "HLOOKUP",
      "=HLOOKUP(\"Axles\", A1:C4, 2, TRUE)",
      Exact(n(4)),
      cells=axles(),
    ),
    doc(
      "HLOOKUP",
      "=HLOOKUP(\"Bearings\", A1:C4, 3, FALSE)",
      Exact(n(7)),
      cells=axles(),
    ),
    doc(
      "HLOOKUP",
      "=HLOOKUP(\"B\", A1:C4, 3, TRUE)",
      Exact(n(5)),
      cells=axles(),
    ),
    doc("HLOOKUP", "=HLOOKUP(\"Bolts\", A1:C4, 4)", Exact(n(11)), cells=axles()),
    doc(
      "HLOOKUP",
      "=HLOOKUP(3, {1,2,3;\"a\",\"b\",\"c\";\"d\",\"e\",\"f\"}, 2, TRUE)",
      Exact(t("c")),
    ),
    // HYPERLINK: https://support.microsoft.com/en-us/excel/functions/hyperlink-function
    // 文書の Result は飛び先の説明で、セルに見える値は friendly_name。friendly_name を文字で渡した行だけ
    doc(
      "HYPERLINK",
      "=HYPERLINK(\"http://example.microsoft.com/report/budget report.xlsx\", \"Click for report\")",
      Exact(t("Click for report")),
    ),
    doc(
      "HYPERLINK",
      "=HYPERLINK(\"[Book1.xlsx]Sheet1!A10\",\"Go to Sheet1 > A10\")",
      Exact(t("Go to Sheet1 > A10")),
    ),
    doc(
      "HYPERLINK",
      "=HYPERLINK(\"[Book1.xlsx]January!A10\",\"Go to January > A10\")",
      Exact(t("Go to January > A10")),
    ),
    // INDEX: https://support.microsoft.com/en-us/excel/functions/index-function
    doc("INDEX", "=INDEX(A2:B3,2,2)", Exact(t("Pears")), cells=[
      ("A2", t("Apples")),
      ("B2", t("Lemons")),
      ("A3", t("Bananas")),
      ("B3", t("Pears")),
    ]),
    doc("INDEX", "=INDEX(A2:B3,2,1)", Exact(t("Bananas")), cells=[
      ("A2", t("Apples")),
      ("B2", t("Lemons")),
      ("A3", t("Bananas")),
      ("B3", t("Pears")),
    ]),
    // 文書の次の行（行 2、列 2 で 4）は式の欄が空なので入れていない
    doc("INDEX", "=INDEX({1,2;3,4},0,2)", Exact(n(2))),
    // 参照の形の例の表は、結果（B9 が 1.25、列 C の和が 216）から、2〜10 行に続けて置いたと読んだ
    doc("INDEX", "=INDEX(A2:C6, 2, 3)", Exact(n(38)), cells=fruit()),
    doc(
      "INDEX",
      "=INDEX((A1:C6, A8:C11), 2, 2, 2)",
      Exact(n(1.25)),
      cells=fruit(),
    ),
    doc("INDEX", "=SUM(INDEX(A1:C11, 0, 3, 1))", Exact(n(216)), cells=fruit()),
    doc("INDEX", "=SUM(B2:INDEX(A2:C6, 5, 2))", Rounded(2.42, 2), cells=fruit()),
    // INDIRECT: https://support.microsoft.com/en-us/excel/functions/indirect-function
    doc("INDIRECT", "=INDIRECT(A2)", Exact(n(1.333)), cells=indirect()),
    doc("INDIRECT", "=INDIRECT(A3)", Exact(n(45)), cells=indirect()),
    // B4 に定義した名前 George を、A4 の文字 "George" が指す
    doc("INDIRECT", "=INDIRECT(A4)", Exact(n(10)), cells=indirect(), names=[
      ("George", "Sheet1!$B$4"),
    ]),
    doc("INDIRECT", "=INDIRECT(\"B\"&A5)", Exact(n(62)), cells=indirect()),
    // LOOKUP: https://support.microsoft.com/en-us/excel/functions/lookup-function
    doc(
      "LOOKUP",
      "=LOOKUP(4.19, A2:A6, B2:B6)",
      Exact(t("orange")),
      cells=frequency(),
    ),
    doc(
      "LOOKUP",
      "=LOOKUP(5.75, A2:A6, B2:B6)",
      Exact(t("yellow")),
      cells=frequency(),
    ),
    doc(
      "LOOKUP",
      "=LOOKUP(7.66, A2:A6, B2:B6)",
      Exact(t("blue")),
      cells=frequency(),
    ),
    doc("LOOKUP", "=LOOKUP(0, A2:A6, B2:B6)", Exact(err(NA)), cells=frequency()),
    // MATCH: https://support.microsoft.com/en-us/excel/functions/match-function
    doc("MATCH", "=MATCH(39,B2:B5,1)", Exact(n(2)), cells=counts()),
    doc("MATCH", "=MATCH(41,B2:B5,0)", Exact(n(4)), cells=counts()),
    doc("MATCH", "=MATCH(40,B2:B5,-1)", Exact(err(NA)), cells=counts()),
    // OFFSET: https://support.microsoft.com/en-us/excel/functions/offset-function
    doc("OFFSET", "=OFFSET(D3,3,-2,1,1)", Exact(n(4)), cells=offset()),
    doc(
      "OFFSET",
      "=SUM(OFFSET(D3:F5,3,-2, 3, 3))",
      Exact(n(34)),
      cells=offset(),
    ),
    doc("OFFSET", "=OFFSET(D3, -3, -3)", Exact(err(Ref)), cells=offset()),
    // ROW: https://support.microsoft.com/en-us/excel/functions/row-function
    // =ROW() の式のセルは書かれていない。表を A1 に貼ると見出しが 1 行目で、この式は 2 行目に来る（結果も 2）ので A2 に置いた
    doc("ROW", "=ROW()", Exact(n(2)), at="A2"),
    doc("ROW", "=ROW(C10)", Exact(n(10))),
    // ROWS: https://support.microsoft.com/en-us/excel/functions/rows-function
    doc("ROWS", "=ROWS(C1:E4)", Exact(n(4))),
    doc("ROWS", "=ROWS({1,2,3;4,5,6})", Exact(n(2))),
    // XMATCH: https://support.microsoft.com/en-us/excel/functions/xmatch-function
    // 表が画像の 3 つは入れず、本文に結果を書いた 2 つだけ
    doc("XMATCH", "=XMATCH(4,{5,4,3,2,1})", Exact(n(2))),
    doc("XMATCH", "=XMATCH(4.5,{5,4,3,2,1},1)", Exact(n(1))),
  ])
}

///|
/// CHOOSE の文書の例 1 の表。
fn nails() -> Array[(String, @core.Value)] {
  [
    ("A2", t("1st")),
    ("B2", t("Nails")),
    ("A3", t("2nd")),
    ("B3", t("Screws")),
    ("A4", t("3rd")),
    ("B4", t("Nuts")),
    ("A5", t("Finished")),
    ("B5", t("Bolts")),
  ]
}

///|
/// HLOOKUP の文書の例の表。
fn axles() -> Array[(String, @core.Value)] {
  [
    ("A1", t("Axles")),
    ("B1", t("Bearings")),
    ("C1", t("Bolts")),
    ("A2", n(4)),
    ("B2", n(4)),
    ("C2", n(9)),
    ("A3", n(5)),
    ("B3", n(7)),
    ("C3", n(10)),
    ("A4", n(6)),
    ("B4", n(8)),
    ("C4", n(11)),
  ]
}

///|
/// INDEX の参照の形の例の表。
fn fruit() -> Array[(String, @core.Value)] {
  let rows : Array[(String, Double, Double)] = [
    ("Apples", 0.69, 40),
    ("Bananas", 0.34, 38),
    ("Lemons", 0.55, 15),
    ("Oranges", 0.25, 25),
    ("Pears", 0.59, 40),
    ("Almonds", 2.80, 10),
    ("Cashews", 3.55, 16),
    ("Peanuts", 1.25, 20),
    ("Walnuts", 1.75, 12),
  ]
  let out = [("A1", t("Fruit")), ("B1", t("Price")), ("C1", t("Count"))]
  for i, r in rows {
    let row = (i + 2).to_string()
    out.push(("A" + row, t(r.0)))
    out.push(("B" + row, n(r.1)))
    out.push(("C" + row, n(r.2)))
  }
  out
}

///|
/// INDIRECT の文書の例の表。
fn indirect() -> Array[(String, @core.Value)] {
  [
    ("A2", t("B2")),
    ("B2", n(1.333)),
    ("A3", t("B3")),
    ("B3", n(45)),
    ("A4", t("George")),
    ("B4", n(10)),
    ("A5", n(5)),
    ("B5", n(62)),
  ]
}

///|
/// LOOKUP の文書のベクトルの形の例の表。
fn frequency() -> Array[(String, @core.Value)] {
  [
    ("A2", n(4.14)),
    ("B2", t("red")),
    ("A3", n(4.19)),
    ("B3", t("orange")),
    ("A4", n(5.17)),
    ("B4", t("yellow")),
    ("A5", n(5.77)),
    ("B5", t("green")),
    ("A6", n(6.39)),
    ("B6", t("blue")),
  ]
}

///|
/// MATCH の文書の例の表。
fn counts() -> Array[(String, @core.Value)] {
  [
    ("A2", t("Bananas")),
    ("B2", n(25)),
    ("A3", t("Oranges")),
    ("B3", n(38)),
    ("A4", t("Apples")),
    ("B4", n(40)),
    ("A5", t("Pears")),
    ("B5", n(41)),
  ]
}

///|
/// OFFSET の文書の例の表。文書の「=OFFSET(D3,3,-2,1,1) は B6 の値」から、B6:C8 に置いた。
fn offset() -> Array[(String, @core.Value)] {
  [
    ("B6", n(4)),
    ("C6", n(10)),
    ("B7", n(8)),
    ("C7", n(3)),
    ("B8", n(3)),
    ("C8", n(6)),
  ]
}
