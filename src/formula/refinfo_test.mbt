///|
/// 参照と環境の情報の関数（文書の例と、文書に書かれた振る舞い。2026-12-06 に読んだ）。
test "HYPERLINK、AREAS、TRIMRANGE、PERCENTOF、INFO" {
  check_table(
    [
      (
        "HYPERLINK(\"http://example.com/a.xlsx\",\"Click for report\")",
        t("Click for report"),
      ),
      (
        "HYPERLINK(\"http://example.com/a.xlsx\")",
        t("http://example.com/a.xlsx"),
      ),
      ("HYPERLINK(\"x\",H9)", n(7.0)),
      ("HYPERLINK(\"x\",1/0)", err(Div0)),
      ("AREAS(B2:D4)", n(1.0)),
      ("AREAS(B2)", n(1.0)),
      ("AREAS(1)", err(Value)),
      // B2:C3 にだけ値がある A1:E6
      ("ROWS(TRIMRANGE(A1:E6))", n(2.0)),
      ("COLUMNS(TRIMRANGE(A1:E6))", n(2.0)),
      ("SUM(TRIMRANGE(A1:E6))", n(10.0)),
      ("ROW(TRIMRANGE(A1:E6))", n(2.0)),
      ("ROWS(TRIMRANGE(A1:E6,1))", n(5.0)),
      ("ROWS(TRIMRANGE(A1:E6,2))", n(3.0)),
      ("ROWS(TRIMRANGE(A1:E6,0,3))", n(6.0)),
      ("COLUMNS(TRIMRANGE(A1:E6,0,1))", n(4.0)),
      ("COLUMNS(TRIMRANGE(A1:E6,3,2))", n(3.0)),
      ("ROWS(TRIMRANGE({\"\",1;\"\",2}))", n(2.0)),
      ("TRIMRANGE(A1:E6,4)", err(Value)),
      ("TRIMRANGE(G1:H2)", err(Calc)),
      // 端を切る参照は TRIMRANGE(範囲,k,k) と同じ（.: は 1、:. は 2、.:. は 3）
      ("ROWS(A1.:.E6)", n(2.0)),
      ("ROWS(A1:.E6)", n(3.0)),
      ("ROWS(A1.:E6)", n(5.0)),
      ("COLUMNS(A1:.E6)", n(3.0)),
      ("SUM(A1.:.E6)", n(10.0)),
      ("ROW(A1.:.E6)", n(2.0)),
      ("ROW(A1:.E6)", n(1.0)),
      ("ROWS(E6.:.A1)", n(2.0)),
      ("ROWS(B:.B)", n(3.0)),
      ("COLUMNS(2.:.2)", n(2.0)),
      ("ROWS(Sheet2!A1:.A9)", n(4.0)),
      ("G1.:.H2", err(Calc)),
      ("PERCENTOF(B2:B3,B2:C3)", n(0.4)),
      ("PERCENTOF(B2,G1:G2)", err(Div0)),
      ("INFO(\"numfile\")", n(2.0)),
      ("INFO(\"recalc\")", t("Automatic")),
      ("INFO(\"system\")", t("xcel")),
      ("INFO(\"memavail\")", err(NA)),
      ("INFO(\"nosuch\")", err(Value)),
    ],
    env_of([
      ("B2", n(1.0)),
      ("C2", n(2.0)),
      ("B3", n(3.0)),
      ("C3", n(4.0)),
      ("H9", n(7.0)),
      ("Sheet2!A4", n(1.0)),
    ]),
  )
}

///|
/// 範囲の和 `(A1:B2,C3)`。根拠は AREAS と INDEX の文書の例と、INDEX の文書「和の範囲はどれも 1 つのシートに」。
test "範囲の和を AREAS、INDEX、集計の関数が受け、ほかの使い方は #VALUE!" {
  check_table(
    [
      ("AREAS((B2:D4,E5,F6:I9))", n(3.0)),
      ("AREAS(((B2,C2),D2))", n(3.0)),
      ("AREAS((B2,Sheet2!C2))", err(Value)),
      ("AREAS((B2,1))", err(Value)),
      ("AREAS((B2,1/0))", err(Div0)),
      ("ISREF((B2,C2))", b(true)),
      // 文書の例 =INDEX((A1:C6, A8:C11), 2, 2, 2) は B9
      ("INDEX((A1:C6, A8:C11), 2, 2, 2)", n(9.0)),
      ("INDEX((A1:C6, A8:C11), 2, 2)", n(2.0)),
      ("INDEX((A1:C6, A8:C11), 2, 2, 3)", err(Ref)),
      ("INDEX((A1:C6, A8:C11), 2, 2, 0)", err(Ref)),
      ("INDEX(A1:C6, 2, 2, 1)", n(2.0)),
      ("INDEX(A1:C6, 2, 2, 2)", err(Ref)),
      ("INDEX(1/0, 1, 1, 2)", err(Div0)),
      ("ROWS(INDEX((A1:C6, A8:C11), 0, 1, 2))", n(4.0)),
      ("SUM((B2,B9),B2)", n(13.0)),
      ("COUNT((A1:C6,A8:C11))", n(2.0)),
      ("MAX((B2,B9))", n(9.0)),
      ("SUBTOTAL(9,(B2,B9))", n(11.0)),
      ("(B2,B9)", err(Value)),
      ("(B2,B9)+1", err(Value)),
      ("ROWS((B2,B9))", err(Value)),
      ("SUM((B2,Sheet2!B9))", err(Value)),
      ("INDEX((B2,Sheet2!B9),1,1,1)", err(Value)),
      ("SUM((B2,1))", err(Value)),
      ("AREAS((B2,#REF!))", err(Ref)),
      // 重なりは除かない
      ("AREAS((B2,B2))", n(2.0)),
      ("SUM((B2,B2))", n(4.0)),
      ("SUM((Sheet1!B2,B9))", n(11.0)),
      ("COUNT((B2:B3,B9))", n(2.0)),
      // 評価して参照になる要素と、範囲を指す名前
      ("AREAS((B2,OFFSET(B2,1,0)))", n(2.0)),
      ("AREAS((Rng,B2))", n(2.0)),
      ("SUM((Rng,B2))", n(11.0)),
    ],
    env_of([("B2", n(2.0)), ("B3", t("x")), ("B9", n(9.0))], at="C2", names=[
      ("Rng", "B9:B10"),
    ]),
  )
}

///|
/// HYPERLINK の行き先は、式のいちばん外の HYPERLINK の第 1 引数を評価した文字。
test "hyperlink_target: いちばん外の HYPERLINK の第 1 引数" {
  let env = env_of([
    ("A1", t("https://example.com/r")),
    ("A2", n(42.0)),
    ("A3", err(NA)),
  ])
  let cases : Array[(String, String?)] = [
    (
      "HYPERLINK(\"https://example.com\",\"開く\")",
      Some("https://example.com"),
    ),
    ("HYPERLINK(\"#Sheet2!B3\")", Some("#Sheet2!B3")),
    ("(HYPERLINK(A1))", Some("https://example.com/r")),
    (
      "HYPERLINK(\"mailto:\"&\"a@example.com\",\"x\")",
      Some("mailto:a@example.com"),
    ),
    ("HYPERLINK(A2)", Some("42")),
    // 行き先がエラーか空、引数の数の違い、外側が HYPERLINK でない式
    ("HYPERLINK(A3,\"x\")", None),
    ("HYPERLINK(B9,\"x\")", None),
    ("HYPERLINK(\"a\",\"b\",\"c\")", None),
    ("IF(TRUE,HYPERLINK(\"https://example.com\"))", None),
    ("A1", None),
  ]
  for c in cases {
    assert_eq(@formula.hyperlink_target(@formula.parse(c.0), env), c.1, msg=c.0)
  }
}

///|
test "is_hyperlink: いちばん外（括弧は外す）が引数の数の合う HYPERLINK の呼び出しか" {
  let cases : Array[(String, Bool)] = [
    ("HYPERLINK(\"https://example.com\",\"表示\")", true),
    ("hyperlink(\"#S!A1\")", true),
    ("((HYPERLINK(A1)))", true),
    // 行き先が空でも、式の形はリンク
    ("HYPERLINK(\"\")", true),
    ("HYPERLINK()", false),
    ("HYPERLINK(\"a\",\"b\",\"c\")", false),
    ("IF(TRUE,HYPERLINK(\"a\"))", false),
    ("HYPERLINK(\"a\")&\"x\"", false),
    ("SUM(A1)", false),
  ]
  for c in cases {
    assert_eq(@formula.is_hyperlink(@formula.parse(c.0)), c.1, msg=c.0)
  }
}
