///|
test "line_edit_rewrite は編集したシートを指す参照をずらし、変わらない式は元の綴りのまま返す" {
  let ins : @core.LineEdit = Insert(axis=Rows, at=4, count=1, across=Whole)
  let del : @core.LineEdit = Delete(axis=Rows, at=4, count=1, across=Whole)
  let top : @core.LineEdit = Insert(axis=Rows, at=0, count=1, across=Whole)
  // (編集したシート, 編集, 式, 式のあるシート, 相対の行の数, 結果)
  let cases : Array[(String, @core.LineEdit, String, String, Int32, String?)] = [
    ("Sheet1", ins, "A5", "Sheet1", 0, Some("A6")),
    // 構造化参照は綴りのまま通す
    (
      "Sheet1",
      ins,
      "SUM(Sales[a])+[@b]+A5",
      "Sheet1",
      0,
      Some("SUM(Sales[a])+[[#This Row],[b]]+A6"),
    ),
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
    // 3D 参照は、並びの 1 枚の行を足しても消しても動かさない（FIXME の決め）。1 枚の参照はずれる
    (
      "Sheet2",
      ins,
      "SUM(Sheet1:Sheet3!A5)+Sheet2!A5",
      "Sheet1",
      0,
      Some("SUM(Sheet1:Sheet3!A5)+Sheet2!A6"),
    ),
    (
      "Sheet2",
      del,
      "SUM(Sheet1:Sheet3!A5)",
      "Sheet1",
      0,
      Some("SUM(Sheet1:Sheet3!A5)"),
    ),
    // 変わらない式は、空白や小文字も元のまま
    ("Sheet1", ins, "sum( a1 ,  b2 )", "Sheet1", 0, Some("sum( a1 ,  b2 )")),
    ("Sheet1", del, "A5", "Sheet1", 0, Some("#REF!")),
    ("Sheet1", del, "A6", "Sheet1", 0, Some("A5")),
    ("Sheet1", del, "A4:A6", "Sheet1", 0, Some("A4:A5")),
    ("Sheet1", del, "A5:A5", "Sheet1", 0, Some("#REF!")),
    ("Sheet1", del, "5:5", "Sheet1", 0, Some("#REF!")),
    ("Sheet1", del, "SUM(A5,1)", "Sheet1", 0, Some("SUM(#REF!,1)")),
    // 交差の両側は、ふつうの参照と同じにずれる
    ("Sheet1", ins, "SUM(A3:C5 B:B)", "Sheet1", 0, Some("SUM(A3:C6 B:B)")),
    ("Sheet1", del, "A5 B:B", "Sheet1", 0, Some("#REF! B:B")),
    // 範囲の和の中の参照も、範囲ごとにずらす
    ("Sheet1", ins, "SUM((A3:A5,B5))", "Sheet1", 0, Some("SUM((A3:A6,B6))")),
    // 端を切る参照は TRIMRANGE の呼び出しとして中の範囲がずれ、xlsx から読んだ綴りも TRIMRANGE で書き直る
    ("Sheet1", ins, "A3.:.A5", "Sheet1", 0, Some("_xlfn.TRIMRANGE(A3:A6,3,3)")),
    ("Sheet1", ins, "3:.5", "Sheet1", 0, Some("_xlfn.TRIMRANGE(3:6,2,2)")),
    ("Sheet1", ins, "A.:A", "Sheet1", 0, Some("A.:A")),
    ("Sheet1", ins, "sum( a1:.a3 )", "Sheet2", 0, Some("sum( a1:.a3 )")),
    ("Sheet1", del, "A4.:A6", "Sheet1", 0, Some("_xlfn.TRIMRANGE(A4:A5,1,1)")),
    ("Sheet1", del, "A5:.A5", "Sheet1", 0, Some("_xlfn.TRIMRANGE(#REF!,2,2)")),
    ("Sheet1", del, "SUM((A4:A6,B5))", "Sheet1", 0, Some("SUM((A4:A5,#REF!))")),
    // こぼれた範囲の参照は、持ち主のセルの参照としてずれ、xlsx の綴りに直る
    ("Sheet1", ins, "SUM(A5#)", "Sheet1", 0, Some("SUM(_xlfn.ANCHORARRAY(A6))")),
    ("Sheet1", ins, "SUM(A3#)", "Sheet1", 0, Some("SUM(A3#)")),
    (
      "Sheet1",
      del,
      "SUM(A5#)",
      "Sheet1",
      0,
      Some("SUM(_xlfn.ANCHORARRAY(#REF!))"),
    ),
    ("Sheet1", top, "A1048576", "Sheet1", 0, Some("#REF!")),
    ("Sheet1", top, "A1:A1048576", "Sheet1", 0, Some("A2:A1048576")),
    // 条件付き書式: 範囲の左上が 1 行下へ動いたものとして読み直してから、ずらす
    (
      "Sheet1",
      Delete(axis=Rows, at=2, count=1, across=Whole),
      "B1",
      "Sheet1",
      1,
      Some("B2"),
    ),
    (
      "Sheet1",
      Delete(axis=Rows, at=2, count=1, across=Whole),
      "$B$1",
      "Sheet1",
      1,
      Some("$B$1"),
    ),
    (
      "Sheet1",
      Delete(axis=Rows, at=1, count=1, across=Whole),
      "A2",
      "Sheet1",
      0,
      Some("#REF!"),
    ),
    // 括弧の無い和（定義された名前の式）は、和の中の範囲をそれぞれずらし、括弧の無い綴りのまま
    (
      "Sheet1",
      ins,
      "Sheet1!$A$1:$B$5,Sheet1!$D$5",
      "",
      0,
      Some("Sheet1!$A$1:$B$6,Sheet1!$D$6"),
    ),
    (
      "Sheet1",
      del,
      "Sheet1!$A$1:$B$5,Sheet1!$D$5",
      "",
      0,
      Some("Sheet1!$A$1:$B$4,#REF!"),
    ),
    ("Sheet1", ins, "Sheet2!A5,Sheet2!B5", "", 0, Some("Sheet2!A5,Sheet2!B5")),
    // 括弧で囲んだ和は括弧ごと残る
    (
      "Sheet1",
      ins,
      "(Sheet1!A5,Sheet1!B1)",
      "",
      0,
      Some("(Sheet1!A6,Sheet1!B1)"),
    ),
    // 読めない式
    ("Sheet1", ins, "SUM(", "Sheet1", 0, None),
    ("Sheet1", ins, "A1,", "Sheet1", 0, None),
  ]
  for c in cases {
    let f = @formula.line_edit_rewrite(c.0, c.1)
    assert_eq(f(c.2, c.3, c.4, 0), c.5, msg="\{c.2} on \{c.3}")
  }
  // 左上が 4 行下、1 列左の範囲に替わったとき: B1 を A5 から見た式に直し（A5）、2 行を消して A3
  let f = @formula.line_edit_rewrite(
    "Sheet1",
    Delete(axis=Rows, at=0, count=2, across=Whole),
  )
  assert_eq(f("B1", "Sheet1", 4, -1), Some("A3"))
  assert_eq(f("$B$5", "Sheet1", 4, -1), Some("$B$3"))
}

///|
test "列の編集は参照を列でずらし、列全体の参照を動かし、行全体の参照は変えない" {
  let ins : @core.LineEdit = Insert(axis=Cols, at=2, count=1, across=Whole)
  let del : @core.LineEdit = Delete(axis=Cols, at=2, count=1, across=Whole)
  let left : @core.LineEdit = Insert(axis=Cols, at=0, count=1, across=Whole)
  // (編集, 式, 式のあるシート, 結果)
  let cases : Array[(@core.LineEdit, String, String, String)] = [
    (ins, "C5", "S", "D5"),
    (ins, "$C$5", "S", "$D$5"),
    (ins, "B5", "S", "B5"),
    (ins, "A1:C1", "S", "A1:D1"),
    (ins, "C1:A1", "S", "D1:A1"),
    (ins, "C:E", "S", "D:F"),
    (ins, "C.:.E", "S", "_xlfn.TRIMRANGE(D:F,3,3)"),
    (ins, "A1:.C1", "S", "_xlfn.TRIMRANGE(A1:D1,2,2)"),
    (ins, "$C:$C", "S", "$D:$D"),
    (ins, "A:B", "S", "A:B"),
    (ins, "SUM(A1:C3 B:B)", "S", "SUM(A1:D3 B:B)"),
    (ins, "3:5", "S", "3:5"),
    (ins, "C5", "T", "C5"),
    (ins, "S!C5", "T", "S!D5"),
    (del, "C5", "S", "#REF!"),
    (del, "D5", "S", "C5"),
    (del, "B1:D1", "S", "B1:C1"),
    (del, "C:C", "S", "#REF!"),
    (del, "B:D", "S", "B:C"),
    (del, "SUM(C1,1)", "S", "SUM(#REF!,1)"),
    (left, "XFD1", "S", "#REF!"),
    (left, "A1:XFD1", "S", "B1:XFD1"),
    (left, "sum( a1 ,  b2 )", "T", "sum( a1 ,  b2 )"),
  ]
  for c in cases {
    let f = @formula.line_edit_rewrite("S", c.0)
    assert_eq(f(c.1, c.2, 0, 0), Some(c.3), msg="\{c.1} on \{c.2}")
  }
  // 条件付き書式: 左上が 1 列右へ動いたものとして読み直してから、ずらす
  let f = @formula.line_edit_rewrite(
    "S",
    Delete(axis=Cols, at=2, count=1, across=Whole),
  )
  assert_eq(f("A2", "S", 0, 1), Some("B2"))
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

///|
test "帯の編集は、帯の中の単独のセルと、直交の幅が全部帯の中の範囲だけをずらす" {
  // 行の帯 B..C（0 から数えて 1..2）、5 行目の前に 1 行
  let ins : @core.LineEdit = Insert(
    axis=Rows,
    at=4,
    count=1,
    across=Band(first=1, last=2),
  )
  let del : @core.LineEdit = Delete(
    axis=Rows,
    at=4,
    count=1,
    across=Band(first=1, last=2),
  )
  // 列の帯 2..3 行目（0 から数えて 1..2）、B 列の前に 1 列
  let right : @core.LineEdit = Insert(
    axis=Cols,
    at=1,
    count=1,
    across=Band(first=1, last=2),
  )
  // 全部の列を覆う帯は、行全体の参照も動かす
  let full : @core.LineEdit = Insert(
    axis=Rows,
    at=4,
    count=1,
    across=Band(first=0, last=@core.MAX_COLS - 1),
  )
  // (編集, 式, 式のあるシート, 結果)
  let cases : Array[(@core.LineEdit, String, String, String)] = [
    (ins, "B5", "S", "B6"),
    (ins, "$C$5", "S", "$C$6"),
    (ins, "A5", "S", "A5"),
    (ins, "D5", "S", "D5"),
    (ins, "B4", "S", "B4"),
    (ins, "B3:C5", "S", "B3:C6"),
    (ins, "C5:B3", "S", "C6:B3"),
    (ins, "A3:C5", "S", "A3:C5"),
    (ins, "D3:D5", "S", "D3:D5"),
    (ins, "3:5", "S", "3:5"),
    (ins, "B:B", "S", "B:B"),
    (ins, "S!B5", "T", "S!B6"),
    (ins, "B5", "T", "B5"),
    (del, "B5", "S", "#REF!"),
    (del, "B3:C6", "S", "B3:C5"),
    (del, "B5:C5", "S", "#REF!"),
    (del, "A5", "S", "A5"),
    (right, "B2", "S", "C2"),
    (right, "B4", "S", "B4"),
    (right, "B2:C4", "S", "B2:C4"),
    (right, "B2:C3", "S", "C2:D3"),
    (right, "B:B", "S", "B:B"),
    (full, "3:5", "S", "3:6"),
    (full, "A5", "S", "A6"),
  ]
  for c in cases {
    let f = @formula.line_edit_rewrite("S", c.0)
    assert_eq(f(c.1, c.2, 0, 0), Some(c.3), msg="\{c.1} on \{c.2}")
  }
}
