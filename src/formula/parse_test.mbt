///|
fn a(
  row : Int32,
  col : Int32,
  row_abs~ : Bool = false,
  col_abs~ : Bool = false,
) -> @formula.CellAddr {
  { row, col, row_abs, col_abs, }
}

///|
fn l(index : Int32, abs~ : Bool = false) -> @formula.LineRef {
  { index, abs, }
}

///|
/// 端を切る参照を読んだ式。mode は TRIMRANGE の trim_rows と trim_cols（.: は 1、:. は 2、.:. は 3）
fn tr(mode : Double, area : @formula.Expr) -> @formula.Expr {
  Call("TRIMRANGE", [area, Number(mode), Number(mode)])
}

///|
test "値と参照の字句を読む" {
  let cases : Array[(String, @formula.Expr)] = [
    ("1.5", Number(1.5)),
    (".5", Number(0.5)),
    ("1E3", Number(1000.0)),
    ("1e-3", Number(0.001)),
    ("\"a\"\"b\"", Text("a\"b")),
    ("\"\"", Text("")),
    ("TRUE", Bool(true)),
    ("false", Bool(false)),
    ("#N/A", Error(NA)),
    ("#DIV/0!", Error(Div0)),
    ("#REF!", Error(Ref)),
    ("A1", Cell(None, a(0, 0))),
    ("$A1", Cell(None, a(0, 0, col_abs=true))),
    ("A$1", Cell(None, a(0, 0, row_abs=true))),
    ("$B$3", Cell(None, a(2, 1, row_abs=true, col_abs=true))),
    ("b3", Cell(None, a(2, 1))),
    ("XFD1048576", Cell(None, a(1048575, 16383))),
    ("XFE1", Name("XFE1")),
    ("A1:B2", Area(None, Cells(a(0, 0), a(1, 1)))),
    ("A:C", Area(None, Cols(l(0), l(2)))),
    ("$A:C", Area(None, Cols(l(0, abs=true), l(2)))),
    ("1:3", Area(None, Rows(l(0), l(2)))),
    // 端を切る参照は TRIMRANGE(範囲,n,n) の呼び出しに読む
    ("A1.:.E10", tr(3, Area(None, Cells(a(0, 0), a(9, 4))))),
    ("A1:.E10", tr(2, Area(None, Cells(a(0, 0), a(9, 4))))),
    ("A1.:E10", tr(1, Area(None, Cells(a(0, 0), a(9, 4))))),
    (
      "$A$1.:.$E$10",
      tr(
        3,
        Area(
          None,
          Cells(
            a(0, 0, row_abs=true, col_abs=true),
            a(9, 4, row_abs=true, col_abs=true),
          ),
        ),
      ),
    ),
    ("a1:.b2", tr(2, Area(None, Cells(a(0, 0), a(1, 1))))),
    ("A:.A", tr(2, Area(None, Cols(l(0), l(0))))),
    ("1.:.3", tr(3, Area(None, Rows(l(0), l(2))))),
    // ファイルの綴りも同じ式
    ("_xlfn.TRIMRANGE(A1:E10,3,3)", tr(3, Area(None, Cells(a(0, 0), a(9, 4))))),
    // `.` を含む名前と関数は前と同じに読む
    ("Tax.Rate", Name("Tax.Rate")),
    (
      "STDEV.S(A1:.A3)",
      Call("STDEV.S", [tr(2, Area(None, Cells(a(0, 0), a(2, 0))))]),
    ),
    ("Sheet2!A1:.B5", tr(2, Area(Some("Sheet2"), Cells(a(0, 0), a(4, 1))))),
    (
      "'My Sheet'!A1.:.B5",
      tr(3, Area(Some("My Sheet"), Cells(a(0, 0), a(4, 1)))),
    ),
    ("Data_2.x!A1.:.B2", tr(3, Area(Some("Data_2.x"), Cells(a(0, 0), a(1, 1))))),
    ("$2:$2", Area(None, Rows(l(1, abs=true), l(1, abs=true)))),
    ("Sheet1!A1", Cell(Some("Sheet1"), a(0, 0))),
    ("'My Sheet'!A1:B2", Area(Some("My Sheet"), Cells(a(0, 0), a(1, 1)))),
    ("'It''s'!A1", Cell(Some("It's"), a(0, 0))),
    ("'シート'!A:C", Area(Some("シート"), Cols(l(0), l(2)))),
    ("シート!B2", Cell(Some("シート"), a(1, 1))),
    ("Sheet1!1:2", Area(Some("Sheet1"), Rows(l(0), l(1)))),
    ("売上", Name("売上")),
    ("_xlnm._FilterDatabase", Name("_xlnm._FilterDatabase")),
  ]
  for c in cases {
    let (src, want) = c
    let got = @formula.parse(src) catch {
      @formula.ParseError(pos~, message~) => fail("\{src}: \{pos} \{message}")
    }
    assert_eq(got, want, msg=src)
  }
}

///|
test "先頭の = と空白を許す" {
  let cases = [
    ("=1", "1"),
    ("SUM( A1 , 2 )", "SUM(A1,2)"),
    (" 1 + 2 ", "1+2"),
    ("=\n1+\n2", "1+2"),
    // 演算子、`,`、`)` の前後の空白は、交差にしない
    (" A1 + B1 & C1 = 1 ", "A1+B1&C1=1"),
    ("( A1 : B2 , C3 ) ", "(A1:B2,C3)"),
    ("- A1 % ", "-A1%"),
  ]
  for c in cases {
    assert_eq(@formula.parse(c.0), @formula.parse(c.1), msg=c.0)
  }
}

///|
test "演算子の優先順位と結合" {
  let one : @formula.Expr = Number(1.0)
  let two : @formula.Expr = Number(2.0)
  let three : @formula.Expr = Number(3.0)
  let cases : Array[(String, @formula.Expr)] = [
    // 根拠: 演算子の文書の優先順位の表で、否定は ^ より上（-2^2 は (-2)^2）
    ("-2^2", Binary(Pow, Unary(Neg, two), two)),
    // 同じ順位は左から（2^3^2 は (2^3)^2）
    ("2^3^2", Binary(Pow, Binary(Pow, two, three), two)),
    ("1+2*3", Binary(Add, one, Binary(Mul, two, three))),
    ("1-2-3", Binary(Sub, Binary(Sub, one, two), three)),
    ("1+2&3", Binary(Concat, Binary(Add, one, two), three)),
    ("1&2=\"12\"", Binary(Eq, Binary(Concat, one, two), Text("12"))),
    ("50%^2", Binary(Pow, Percent(Number(50.0)), two)),
    ("-A1:B2", Unary(Neg, Area(None, Cells(a(0, 0), a(1, 1))))),
    ("1<=2", Binary(Le, one, two)),
    ("1<>2", Binary(Ne, one, two)),
    ("1>=2", Binary(Ge, one, two)),
    ("1<2", Binary(Lt, one, two)),
    ("(1+2)*3", Binary(Mul, Paren(Binary(Add, one, two)), three)),
    ("--1", Unary(Neg, Unary(Neg, one))),
    (
      "A1:OFFSET(A1,1,1)",
      Binary(
        Range,
        Cell(None, a(0, 0)),
        Call("OFFSET", [Cell(None, a(0, 0)), one, one]),
      ),
    ),
    // 参照の演算子は `:`、空白、`,` の順に強く、どれも単項の `-` と `%` より強い。空白は左から結合する
    (
      "A1:OFFSET(A1,1,1) B2",
      Binary(
        Intersect,
        Binary(
          Range,
          Cell(None, a(0, 0)),
          Call("OFFSET", [Cell(None, a(0, 0)), one, one]),
        ),
        Cell(None, a(1, 1)),
      ),
    ),
    (
      "A1 B1 C1",
      Binary(
        Intersect,
        Binary(Intersect, Cell(None, a(0, 0)), Cell(None, a(0, 1))),
        Cell(None, a(0, 2)),
      ),
    ),
    (
      "A1 B1:C2",
      Binary(
        Intersect,
        Cell(None, a(0, 0)),
        Area(None, Cells(a(0, 1), a(1, 2))),
      ),
    ),
    (
      "-A1 B1",
      Unary(Neg, Binary(Intersect, Cell(None, a(0, 0)), Cell(None, a(0, 1)))),
    ),
    (
      "A1 B1%",
      Percent(Binary(Intersect, Cell(None, a(0, 0)), Cell(None, a(0, 1)))),
    ),
    (
      "(A1,B1 C1)",
      Union([
        Cell(None, a(0, 0)),
        Binary(Intersect, Cell(None, a(0, 1)), Cell(None, a(0, 2))),
      ]),
    ),
    (
      "A1 (B1:C2)",
      Binary(
        Intersect,
        Cell(None, a(0, 0)),
        Paren(Area(None, Cells(a(0, 1), a(1, 2)))),
      ),
    ),
    (
      "#REF! B:B",
      Binary(
        Intersect,
        Error(Ref),
        Area(None, Cols({ index: 1, abs: false, }, { index: 1, abs: false, })),
      ),
    ),
  ]
  for c in cases {
    assert_eq(@formula.parse(c.0), c.1, msg=c.0)
  }
}

///|
test "関数の呼び出しと省略した引数" {
  let cases : Array[(String, @formula.Expr)] = [
    ("IF(A1,,2)", Call("IF", [Cell(None, a(0, 0)), Missing, Number(2.0)])),
    // 括弧の中の `,` だけが和。関数の引数の `,` は区切り
    ("(A1,B1)", Union([Cell(None, a(0, 0)), Cell(None, a(0, 1))])),
    (
      "SUM((A1,B1),A1)",
      Call("SUM", [
        Union([Cell(None, a(0, 0)), Cell(None, a(0, 1))]),
        Cell(None, a(0, 0)),
      ]),
    ),
    (
      "SUM((A1),B1)",
      Call("SUM", [Paren(Cell(None, a(0, 0))), Cell(None, a(0, 1))]),
    ),
    (
      "((A1,B1),C1)",
      Union([
        Union([Cell(None, a(0, 0)), Cell(None, a(0, 1))]),
        Cell(None, a(0, 2)),
      ]),
    ),
    ("TODAY()", Call("TODAY", [])),
    ("F(,)", Call("F", [Missing, Missing])),
    ("sum(1)", Call("SUM", [Number(1.0)])),
    (
      "_xlfn.TEXTJOIN(\",\",TRUE,A1)",
      Call("TEXTJOIN", [Text(","), Bool(true), Cell(None, a(0, 0))]),
    ),
    ("_xlfn.FUTUREFN(1)", Call("_xlfn.FUTUREFN", [Number(1.0)])),
    (
      "{1,2;3,4}",
      ArrayConst([[Number(1.0), Number(2.0)], [Number(3.0), Number(4.0)]]),
    ),
    (
      "{-1,\"a\",TRUE,#N/A}",
      ArrayConst([[Number(-1.0), Text("a"), Bool(true), Error(NA)]]),
    ),
  ]
  for c in cases {
    assert_eq(@formula.parse(c.0), c.1, msg=c.0)
  }
}

///|
test "読めない式を断る" {
  let cases = [
    "1+", "(1", "SUM(1", "\"abc", "#FOO!", "A1 \"b\"", "A1 {1}", "\"b\" A1", "{1} A1",
    "(A1,)", "(,A1)", "{1,A1}", "{1,2;3}", "LAMBDA(x,[y])", "LAMBDA([y])", "SUM([y])",
    "[y]+1", "LAMBDA(x,[y]+1,1)", "LAMBDA(x,[],1)", "LAMBDA(x,[y,1)", "SUM(_xlop.y)",
    "LAMBDA(x,_xlop.y)", "A1.:.OFFSET(A1,1,1)", "A1:.INDEX(B:B,3)", "A1.:.", "A1:..B2",
    ".:A1", "", "=", "Sheet1!", "'Sheet1'A1", "1..2", "A1:",
    // 3D 参照の後に書けるのは A1 の形の参照だけ（[MS-XLSX] の sheet-range-reference）
     "Sheet1:Sheet3!#REF!",
    // シート名の後に書けるエラー値は #REF! だけ。#REF! の後に番地は続けられない（FIXME は Parser::reference_after_sheet）
     "Sheet1!#N/A", "#REF!$A$1", "Sheet1:Sheet3!A1#", "Sheet1:Sheet3!A1.:.B2", "'A:B:C'!A1",
    "':B'!A1",
  ]
  for src in cases {
    let ok = try {
      @formula.parse(src) |> ignore
      true
    } catch {
      _ => false
    }
    assert_true(!ok, msg=src)
  }
}

///|
test "読めない位置を返す" {
  let r : Result[@formula.Expr, Error] = Ok(@formula.parse("1+)")) catch {
    e => Err(e)
  }
  match r {
    Err(@formula.ParseError(pos~, ..)) => assert_eq(pos, 2)
    _ => fail("ParseError が要る")
  }
}

///|
test "parse_name は括弧の無い和を読み、括弧の無い綴りに戻す" {
  let s1 = (r : String) => @formula.parse(r)
  // (名前の式, 読んだ items, 書き戻す綴り)
  let cases : Array[(String, Array[@formula.Expr], String)] = [
    (
      "Sheet1!$A$1:$B$2,Sheet1!$D$1",
      [s1("Sheet1!$A$1:$B$2"), s1("Sheet1!$D$1")],
      "Sheet1!$A$1:$B$2,Sheet1!$D$1",
    ),
    (
      "='My Sheet'!$A:$A, 'My Sheet'!$1:$1",
      [s1("'My Sheet'!$A:$A"), s1("'My Sheet'!$1:$1")],
      "'My Sheet'!$A:$A,'My Sheet'!$1:$1",
    ),
    // parse が読める式は 1 つ
    ("Sheet1!$A$1", [s1("Sheet1!$A$1")], "Sheet1!$A$1"),
    ("SUM(A1,B1)", [s1("SUM(A1,B1)")], "SUM(A1,B1)"),
    ("(A1,B1)", [s1("(A1,B1)")], "(A1,B1)"),
  ]
  for c in cases {
    let got = @formula.parse_name(c.0) catch {
      @formula.ParseError(pos~, message~) => fail("\{c.0}: \{pos} \{message}")
    }
    assert_eq(got.items, c.1, msg=c.0)
    assert_eq(got.to_formula(), c.2, msg=c.0)
  }
}

///|
test "parse_name の expr は、1 つならその式、2 つ以上なら範囲の和" {
  let one = @formula.parse_name("Sheet1!A1")
  assert_eq(one.expr(), @formula.parse("Sheet1!A1"))
  let two = @formula.parse_name("Sheet1!A1,Sheet1!B2:C3")
  assert_eq(two.expr(), @formula.parse("(Sheet1!A1,Sheet1!B2:C3)"))
}

///|
test "括弧の無い和は parse_name だけが読み、parse は断る" {
  // (式, parse が読めるか, parse_name が読めるか)
  let cases : Array[(String, Bool, Bool)] = [
    ("A1,B1", false, true),
    ("A1,", false, false),
    (",A1", false, false),
    ("A1,,B1", false, false),
    ("A1 B1", true, true),
    ("A1 B1,C1", false, true),
  ]
  for c in cases {
    let p = try {
      @formula.parse(c.0) |> ignore
      true
    } catch {
      _ => false
    }
    let n = try {
      @formula.parse_name(c.0) |> ignore
      true
    } catch {
      _ => false
    }
    assert_eq((p, n), (c.1, c.2), msg=c.0)
  }
}

///|
test "シート名の後の #REF! は、シートを書かない #REF! として読む" {
  for src in ["Sheet1!#REF!", "'My S'!#REF!", "sheet1!#ref!"] {
    assert_eq(@formula.parse(src), Error(Ref), msg=src)
  }
}
