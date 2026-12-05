///|
test "line_edit_rewrite は編集したシートを指す参照をずらし、変わらない式は元の綴りのまま返す" {
  let ins : @core.LineEdit = Insert(axis=Rows, at=4, count=1)
  let del : @core.LineEdit = Delete(axis=Rows, at=4, count=1)
  let top : @core.LineEdit = Insert(axis=Rows, at=0, count=1)
  // (編集したシート, 編集, 式, 式のあるシート, 相対の行の数, 結果)
  let cases : Array[(String, @core.LineEdit, String, String, Int32, String?)] = [
    ("Sheet1", ins, "A5", "Sheet1", 0, Some("A6")),
    ("Sheet1", ins, "$A$5", "Sheet1", 0, Some("$A$6")),
    ("Sheet1", ins, "A4", "Sheet1", 0, Some("A4")),
    ("Sheet1", ins, "A3:A5", "Sheet1", 0, Some("A3:A6")),
    ("Sheet1", ins, "A5:A3", "Sheet1", 0, Some("A6:A3")),
    ("Sheet1", ins, "A:A", "Sheet1", 0, Some("A:A")),
    ("Sheet1", ins, "3:5", "Sheet1", 0, Some("3:6")),
    ("Sheet1", ins, "5:5", "Sheet1", 0, Some("6:6")),
    ("Sheet1", ins, "A5", "Sheet2", 0, Some("A5")),
    ("Sheet1", ins, "Sheet1!A5", "Sheet2", 0, Some("Sheet1!A6")),
    ("Sheet1", ins, "sheet1!A5", "Sheet2", 0, Some("sheet1!A6")),
    ("Sheet 1", ins, "'Sheet 1'!A5", "Sheet2", 0, Some("'Sheet 1'!A6")),
    ("Sheet1", ins, "Sheet2!A5", "Sheet1", 0, Some("Sheet2!A5")),
    // 変わらない式は、空白や小文字も元のまま
    ("Sheet1", ins, "sum( a1 ,  b2 )", "Sheet1", 0, Some("sum( a1 ,  b2 )")),
    ("Sheet1", del, "A5", "Sheet1", 0, Some("#REF!")),
    ("Sheet1", del, "A6", "Sheet1", 0, Some("A5")),
    ("Sheet1", del, "A4:A6", "Sheet1", 0, Some("A4:A5")),
    ("Sheet1", del, "A5:A5", "Sheet1", 0, Some("#REF!")),
    ("Sheet1", del, "5:5", "Sheet1", 0, Some("#REF!")),
    ("Sheet1", del, "SUM(A5,1)", "Sheet1", 0, Some("SUM(#REF!,1)")),
    ("Sheet1", top, "A1048576", "Sheet1", 0, Some("#REF!")),
    ("Sheet1", top, "A1:A1048576", "Sheet1", 0, Some("A2:A1048576")),
    // 条件付き書式: 範囲の左上が 1 行下へ動いたものとして読み直してから、ずらす
    ("Sheet1", Delete(axis=Rows, at=2, count=1), "B1", "Sheet1", 1, Some("B2")),
    (
      "Sheet1",
      Delete(axis=Rows, at=2, count=1),
      "$B$1",
      "Sheet1",
      1,
      Some("$B$1"),
    ),
    (
      "Sheet1",
      Delete(axis=Rows, at=1, count=1),
      "A2",
      "Sheet1",
      0,
      Some("#REF!"),
    ),
    // 読めない式
    ("Sheet1", ins, "SUM(", "Sheet1", 0, None),
  ]
  for c in cases {
    let f = @formula.line_edit_rewrite(c.0, c.1)
    assert_eq(f(c.2, c.3, c.4, 0), c.5, msg="\{c.2} on \{c.3}")
  }
  // 左上が 4 行下、1 列左の範囲に替わったとき: B1 を A5 から見た式に直し（A5）、2 行を消して A3
  let f = @formula.line_edit_rewrite("Sheet1", Delete(axis=Rows, at=0, count=2))
  assert_eq(f("B1", "Sheet1", 4, -1), Some("A3"))
  assert_eq(f("$B$5", "Sheet1", 4, -1), Some("$B$3"))
}

///|
test "depends_on_position は ROW() と COLUMN()、揮発性の関数を見分ける" {
  let cases : Array[(String, Bool)] = [
    ("ROW()", true),
    ("COLUMN()+1", true),
    ("ROW(A1)", false),
    ("NOW()", true),
    ("OFFSET(A1,1,0)", false),
    ("$B$1*2", false),
    ("SUM(A1:A3)", false),
  ]
  for c in cases {
    assert_eq(@formula.parse(c.0).depends_on_position(), c.1, msg=c.0)
  }
}
