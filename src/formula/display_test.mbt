///|
/// 画面の綴り: 接頭辞を外し、文字列と引用したシート名と構造化参照の中は変えない。
test "display_formula" {
  let cases = [
    ("_xlfn.XLOOKUP(A1,B:B,C:C)", "XLOOKUP(A1,B:B,C:C)"),
    ("_xlfn._xlws.SORT(A1:A3)", "SORT(A1:A3)"),
    ("_xlfn.LET(_xlpm.x,1,_xlpm.x+1)", "LET(x,1,x+1)"),
    // 省ける引数の宣言は [y]
    ("_xlfn.LAMBDA(_xlpm.x,_xlop.y,_xlpm.y)(1)", "LAMBDA(x,[y],y)(1)"),
    ("\"_xlop.y\"&A1", "\"_xlop.y\"&A1"),
    ("\"_xlfn.X\"&A1", "\"_xlfn.X\"&A1"),
    ("'_xlfn.S'!A1", "'_xlfn.S'!A1"),
    ("'it''s _xlfn.'!A1+_xlfn.DAYS(1,2)", "'it''s _xlfn.'!A1+DAYS(1,2)"),
    ("\"a\"\"_xlfn.\"&_xlfn.CONCAT(A1)", "\"a\"\"_xlfn.\"&CONCAT(A1)"),
    ("SUM(A1:A3)", "SUM(A1:A3)"),
    ("_XLFN.DAYS(1,2)", "DAYS(1,2)"), // 大文字も外す
    ("SUM(T[['#a]])+_xlfn.DAYS(1,2)", "SUM(T[['#a]])+DAYS(1,2)"), // 構造化参照の中の ' は逃がしの印
    (
      "T[[#This Row],[x]]&_xlfn.CONCAT(\"'\")", "T[[#This Row],[x]]&CONCAT(\"'\")",
    ),
    // こぼれた範囲の参照と暗黙の交差は、Excel の画面と同じ x# と @x にする
    ("SUM(_xlfn.ANCHORARRAY(A1))", "SUM(A1#)"),
    ("_xlfn.ANCHORARRAY('my sheet'!B2)+1", "'my sheet'!B2#+1"),
    ("_xlfn.SINGLE(A1:A3)*2", "@A1:A3*2"),
    ("_xlfn.SINGLE(_xlfn.XLOOKUP(1,A:A,B:B))", "@XLOOKUP(1,A:A,B:B)"),
    ("_xlfn.SINGLE(A1+1)", "SINGLE(A1+1)"),
    ("_xlfn.ANCHORARRAY(_xlfn.ANCHORARRAY(A1))", "ANCHORARRAY(A1#)"),
    ("\"_xlfn.ANCHORARRAY(A1)\"", "\"_xlfn.ANCHORARRAY(A1)\""),
  ]
  for case in cases {
    let (f, want) = case
    assert_eq(@formula.display_formula(f), want)
  }
}

///|
/// 字句に分けてつなげば、元の文字に戻る。
test "formula_pieces はつなげば元に戻る" {
  for
    f in [
      "SUM( A1 , 'a''b'!B2)", "\"x\"\"y\"&T[['#a]]", "{1,2;3,4}", "'unclosed", "\"open",
    ] {
    let joined = @formula.formula_pieces(f).map(p => p.text()).join("")
    assert_eq(joined, f)
  }
}
