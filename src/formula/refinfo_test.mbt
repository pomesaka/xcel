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
    ]),
  )
}
