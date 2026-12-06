///|
test "読んだ式を元の綴りに戻す" {
  let cases = [
    ("=$A1:B$2", "$A1:B$2"),
    ("'It''s'!A1", "'It''s'!A1"),
    ("'My Sheet'!A:C", "'My Sheet'!A:C"),
    ("Sheet1!$1:$3", "Sheet1!$1:$3"),
    // シートで絞った名前
    ("Defines!NR_To_A1*2", "Defines!NR_To_A1*2"),
    ("'My Sheet'!率", "'My Sheet'!率"),
    // 自分のブックの名前 [0]!名前 は、名前だけで書く
    ("IF(A1=42,[0]!NR_Global_B2,-1)", "IF(A1=42,NR_Global_B2,-1)"),
    // 外部のブックの参照
    ("[1]Sheet1!$A$1+[1]Sheet1!$A$2", "[1]Sheet1!$A$1+[1]Sheet1!$A$2"),
    ("SUM([2]Data!A1:B3)", "SUM([2]Data!A1:B3)"),
    (
      "SUM([2]Data!$A$1:B3,'[2]My Sheet'!A:B)", "SUM([2]Data!$A$1:B3,'[2]My Sheet'!A:B)",
    ),
    ("'[1]My Sheet'!A1", "'[1]My Sheet'!A1"),
    ("[1]!LUCANET(\"Ist\")", "[1]!LUCANET(\"Ist\")"),
    ("[1]Defines!NR_To_A1", "[1]Defines!NR_To_A1"),
    ("[0]Sheet1!A1", "Sheet1!A1"),
    // 3D 参照。シートの名前が引用を要れば、両端をまとめて引用する。両端が同じなら 1 つのセルを A1 と書く
    ("Sheet1:Sheet3!A1", "Sheet1:Sheet3!A1"),
    // 交差は空白 1 つで書く
    ("SUM(B7:D7   C6:C8)", "SUM(B7:D7 C6:C8)"),
    ("(A1:B2,C3:D4) B:C", "(A1:B2,C3:D4) B:C"),
    ("SUM(Sheet1:Sheet3!A1:B2)", "SUM(Sheet1:Sheet3!A1:B2)"),
    ("Sheet1:Sheet3!A:A", "Sheet1:Sheet3!A:A"),
    ("Sheet1:Sheet3!1:2", "Sheet1:Sheet3!1:2"),
    ("Sheet1:Sheet3!$A$1:B$2", "Sheet1:Sheet3!$A$1:B$2"),
    ("'A b:C d'!B2:B5", "'A b:C d'!B2:B5"),
    ("'Sheet1:My S'!A1", "'Sheet1:My S'!A1"),
    ("'It''s:B'!A1", "'It''s:B'!A1"),
    ("'Sheet1:Sheet3'!A1", "Sheet1:Sheet3!A1"),
    ("Sheet2:Sheet2!A1", "Sheet2:Sheet2!A1"),
    ("sheet1:SHEET3!a1", "sheet1:SHEET3!A1"),
    // 1 つ目がセルの番地なら 3D 参照でなく、範囲の演算子
    ("SUM(A1:Sheet2!B2)", "SUM(A1:Sheet2!B2)"),
    ("IF(A1,,2)", "IF(A1,,2)"),
    ("(1+2)*3", "(1+2)*3"),
    ("50%", "50%"),
    ("--A1", "--A1"),
    ("\"a\"\"b\"", "\"a\"\"b\""),
    ("{1,2;3,4}", "{1,2;3,4}"),
    ("{-1,\"x\",TRUE,#N/A}", "{-1,\"x\",TRUE,#N/A}"),
    ("#N/A", "#N/A"),
    (" 1 + 2 ", "1+2"),
    ("sum(a1)", "SUM(A1)"),
    ("_xlfn.TEXTJOIN(\",\",TRUE,A1:A3)", "_xlfn.TEXTJOIN(\",\",TRUE,A1:A3)"),
    ("TEXTJOIN(\",\",TRUE,A1)", "_xlfn.TEXTJOIN(\",\",TRUE,A1)"),
    ("_xlfn.FUTUREFN(1)", "_xlfn.FUTUREFN(1)"),
    // 実装していない関数は、読んだ綴りのまま書く（大文字に揃えない）
    ("myFunc(1)+Webservice(A1)", "myFunc(1)+Webservice(A1)"),
    ("_xlfn.futureFn(1)", "_xlfn.futureFn(1)"),
    // Google の書き出しの包み。DUMMYFUNCTION は __xludf. を付けて書く
    (
      "IFERROR(__xludf.DUMMYFUNCTION(\"=GOOGLEFINANCE(\"\"X\"\")\"),5)", "IFERROR(__xludf.DUMMYFUNCTION(\"=GOOGLEFINANCE(\"\"X\"\")\"),5)",
    ),
    ("__XLUDF.dummyfunction(\"x\")", "__xludf.DUMMYFUNCTION(\"x\")"),
    // 新しい関数の接頭辞。シートの式だけの関数は _xlws. も付く
    ("SEQUENCE(2)", "_xlfn.SEQUENCE(2)"),
    ("sort(A1:A3)", "_xlfn._xlws.SORT(A1:A3)"),
    ("_xlfn._xlws.FILTER(A1:A3,A1:A3>0)", "_xlfn._xlws.FILTER(A1:A3,A1:A3>0)"),
    (
      "_xlfn.UNIQUE(A1:A3)+_xlfn.SINGLE(A1)", "_xlfn.UNIQUE(A1:A3)+_xlfn.SINGLE(A1)",
    ),
    ("1.5E-07", "1.5E-07"),
    ("1E+20", "100000000000000000000"),
    ("0.1", "0.1"),
    ("A1:OFFSET(A1,1,1)", "A1:OFFSET(A1,1,1)"),
    ("-2^2", "-2^2"),
    ("1-(2-3)", "1-(2-3)"),
    ("OFFSET($A$1,0,0,COUNTA($A:$A),1)", "OFFSET($A$1,0,0,COUNTA($A:$A),1)"),
    // こぼれた範囲の参照は、xlsx の綴りで書く
    ("SUM(A1#)", "SUM(_xlfn.ANCHORARRAY(A1))"),
    ("'My Sheet'!$B$3#*2", "_xlfn.ANCHORARRAY('My Sheet'!$B$3)*2"),
    ("_xlfn.ANCHORARRAY(A1)", "_xlfn.ANCHORARRAY(A1)"),
    // 端を切る参照は TRIMRANGE の呼び出しで書く（打った綴りは残らない）
    ("a1.:.e10", "_xlfn.TRIMRANGE(A1:E10,3,3)"),
    ("SUM(A1:.A3)*2", "SUM(_xlfn.TRIMRANGE(A1:A3,2,2))*2"),
    ("'My Sheet'!$A.:$A", "_xlfn.TRIMRANGE('My Sheet'!$A:$A,1,1)"),
    ("Sheet2!1.:.3", "_xlfn.TRIMRANGE(Sheet2!1:3,3,3)"),
    ("TRIMRANGE(A1:E10)", "_xlfn.TRIMRANGE(A1:E10)"),
    (
      "LAMBDA(x,[y],[z],IF(ISOMITTED(z),y,z))(1)", "_xlfn.LAMBDA(_xlpm.x,_xlop.y,_xlop.z,IF(_xlfn.ISOMITTED(_xlpm.z),_xlpm.y,_xlpm.z))(1)",
    ),
    // 範囲の和は括弧ごと戻る
    ("areas((B2:D4, E5,F6:I9))", "AREAS((B2:D4,E5,F6:I9))"),
    ("SUM(((A1,B1),Sheet2!C1:C2))", "SUM(((A1,B1),Sheet2!C1:C2))"),
    ("SUM((A1),B1)", "SUM((A1),B1)"),
  ]
  for c in cases {
    let got = @formula.parse(c.0).to_formula()
    assert_eq(got, c.1, msg=c.0)
  }
}

///|
test "組み立てた式に、優先順位から要る括弧を足す" {
  let one : @formula.Expr = Number(1.0)
  let two : @formula.Expr = Number(2.0)
  let cell = (c : Int32) => {
    @formula.Expr::Cell(None, {
      row: 0,
      col: c,
      row_abs: false,
      col_abs: false,
    })
  }
  let (a1, b1, c1) = (cell(0), cell(1), cell(2))
  let cases : Array[(@formula.Expr, String)] = [
    (Binary(Mul, Binary(Add, one, two), two), "(1+2)*2"),
    (Binary(Sub, one, Binary(Sub, one, two)), "1-(1-2)"),
    (Binary(Pow, two, Binary(Pow, two, two)), "2^(2^2)"),
    (Unary(Neg, Binary(Add, one, two)), "-(1+2)"),
    (Percent(Binary(Add, one, two)), "(1+2)%"),
    (Binary(Concat, Binary(Eq, one, two), one), "(1=2)&1"),
    (Binary(Range, Binary(Intersect, a1, b1), c1), "(A1 B1):C1"),
    (Binary(Intersect, a1, Binary(Intersect, b1, c1)), "A1 (B1 C1)"),
    (Binary(Intersect, Unary(Neg, a1), b1), "(-A1) B1"),
    (Unary(Neg, Binary(Intersect, a1, b1)), "-A1 B1"),
    (Binary(Intersect, Binary(Add, a1, b1), c1), "(A1+B1) C1"),
  ]
  for c in cases {
    assert_eq(c.0.to_formula(), c.1, msg=c.1)
  }
}

///|
test "シート名を要るときだけ引用する" {
  let a1 : @formula.CellAddr = {
    row: 0,
    col: 0,
    row_abs: false,
    col_abs: false,
  }
  let cases = [
    ("Sheet1", "Sheet1!A1"),
    ("Data_2.x", "Data_2.x!A1"),
    ("My Sheet", "'My Sheet'!A1"),
    ("シート", "'シート'!A1"),
    ("2024", "'2024'!A1"),
    ("A1", "'A1'!A1"),
    ("TRUE", "'TRUE'!A1"),
    ("It's", "'It''s'!A1"),
  ]
  for c in cases {
    let e : @formula.Expr = Cell(Some(c.0), a1)
    let s = e.to_formula()
    assert_eq(s, c.1)
    // 書いた綴りを読み直すと同じ式になる
    assert_eq(@formula.parse(s), e)
  }
}

///|
test "読んで書いて読むと同じ式になる" {
  let cases = [
    "IF(AND(A1>=DATE(2026,1,1),A1<=EOMONTH(A1,0)),\"x\",\"\")", "SUM('A b:C d'!B2:B5,Sheet1:Sheet3!$1:$2)",
    "COUNTIF('Sheet 2'!$A:$A,\"<>\"&B$4)", "NETWORKDAYS($C5,$D5,祝日)", "SUM(Sheet2!A1:B3)*-1%",
    "TEXTJOIN(\",\",TRUE,IF(A1:A3=\"\",\"\",A1:A3))", "{1,2;3,4}*2^-1", "MATCH(\"a*\",A:A,0)+ROW()",
    "SUM(A1:C3 B:B)*-A1 B1%",
  ]
  for src in cases {
    let e = @formula.parse(src)
    assert_eq(@formula.parse(e.to_formula()), e, msg=src)
  }
}

///|
test "LET が束縛した名前には _xlpm. を付けて書き、ほかの名前はそのまま" {
  let cases = [
    ("LET(x,1,x+1)", "_xlfn.LET(_xlpm.x,1,_xlpm.x+1)"),
    ("_xlfn.LET(_xlpm.x,1,_xlpm.x+1)", "_xlfn.LET(_xlpm.x,1,_xlpm.x+1)"),
    ("LET(X,1,x+Rate)", "_xlfn.LET(_xlpm.X,1,_xlpm.x+Rate)"),
    // 値の式からは、その組の名前は見えない
    ("LET(x,x,x)", "_xlfn.LET(_xlpm.x,x,_xlpm.x)"),
    (
      "LET(x,1,y,x*2,LET(z,y,x+z))", "_xlfn.LET(_xlpm.x,1,_xlpm.y,_xlpm.x*2,_xlfn.LET(_xlpm.z,_xlpm.y,_xlpm.x+_xlpm.z))",
    ),
    // LET の外の同じ綴りは束縛されていない
    ("LET(x,1,x)+x", "_xlfn.LET(_xlpm.x,1,_xlpm.x)+x"),
  ]
  for c in cases {
    assert_eq(@formula.parse(c.0).to_formula(), c.1, msg=c.0)
  }
}

///|
test "quoted_sheet_name: 名前を '…' で囲み、中の ' を '' にする" {
  let cases : Array[(String, String)] = [
    ("Sheet1", "'Sheet1'"),
    ("見積 1", "'見積 1'"),
    ("O'Neil", "'O''Neil'"),
    ("", "''"),
  ]
  for c in cases {
    assert_eq(@formula.quoted_sheet_name(c.0), c.1, msg=c.0)
  }
}
