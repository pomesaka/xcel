///|
test "sheet_rewrite: 指すシートの名前を書き換え、消したシートは #REF! にし、ほかは綴りのまま" {
  // (式, 元の名前, 新しい名前, 期待)
  let cases : Array[(String, String, String?, String?)] = [
    ("Old!A1+1", "Old", Some("New"), Some("New!A1+1")),
    ("SUM(old!A1:B2)", "OLD", Some("New"), Some("SUM(New!A1:B2)")),
    ("Old!A1+1", "Old", Some("My Sheet"), Some("'My Sheet'!A1+1")),
    ("'My Sheet'!$A$1", "my sheet", Some("X"), Some("X!$A$1")),
    ("Other!A1 +  A2", "Old", Some("New"), Some("Other!A1 +  A2")),
    ("A1+Old!B:B", "Old", None, Some("A1+#REF!")),
    ("Old!A1", "Old", None, Some("#REF!")),
    // 範囲の和の中も書き換える
    (
      "AREAS((Old!A1,Old!B2))",
      "Old",
      Some("New"),
      Some("AREAS((New!A1,New!B2))"),
    ),
    ("SUM((Old!A1,B1))", "Old", None, Some("SUM((#REF!,B1))")),
    // 括弧の無い和（定義された名前の式）は、括弧の無い綴りのまま
    (
      "Old!$A$1:$B$2,Old!$D$1",
      "Old",
      Some("My Sheet"),
      Some("'My Sheet'!$A$1:$B$2,'My Sheet'!$D$1"),
    ),
    ("Old!$A$1,Other!$D$1", "Old", None, Some("#REF!,Other!$D$1")),
    // 端を切る参照も
    (
      "SUM(Old!A1:.B2)",
      "Old",
      Some("New"),
      Some("SUM(_xlfn.TRIMRANGE(New!A1:B2,2,2))"),
    ),
    (
      "SUM(Old!A1:.B2)",
      "Old",
      Some("My Sheet"),
      Some("SUM(_xlfn.TRIMRANGE('My Sheet'!A1:B2,2,2))"),
    ),
    ("Old!A1.:.B2", "Old", None, Some("_xlfn.TRIMRANGE(#REF!,3,3)")),
    ("(", "Old", Some("New"), None),
  ]
  for c in cases {
    assert_eq(
      @formula.sheet_rewrite(c.1, c.2, sheets=["Home", c.1])(c.0, "Home", 0, 0),
      c.3,
      msg=c.0,
    )
  }
}
