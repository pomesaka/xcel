///|
fn cr(s : String) -> @core.CellRef {
  @core.CellRef::parse(s).unwrap()
}

///|
test "共有の式をずらすと $ の無い行と列だけが動く" {
  // (式, 基準のセル, 行き先のセル, 期待)
  let cases = [
    ("A1", "A1", "B2", "B2"),
    ("$A1", "A1", "B2", "$A2"),
    ("A$1", "A1", "B2", "B$1"),
    ("$A$1", "A1", "B2", "$A$1"),
    ("$A1:B$2", "A1", "B2", "$A2:C$2"),
    ("Sheet2!A1", "A1", "A3", "Sheet2!A3"),
    ("SUM(A1,1)", "A1", "C1", "SUM(C1,1)"),
    ("X+\"A1\"+{1,2}", "A1", "C3", "X+\"A1\"+{1,2}"),
    ("C3", "C3", "B2", "B2"),
    ("A:C", "A1", "B2", "B:D"),
    ("$A:C", "A1", "B2", "$A:D"),
    ("1:3", "A1", "B2", "2:4"),
    ("1:$3", "A1", "B2", "2:$3"),
    ("A1:C3 B:B", "A1", "B2", "B2:D4 C:C"),
    // 3D 参照も同じに動き、シートの外へ出れば #REF!
    ("Sheet1:Sheet3!A1", "A1", "B2", "Sheet1:Sheet3!B2"),
    ("Sheet1:Sheet3!$A1:B$2", "A1", "B2", "Sheet1:Sheet3!$A2:C$2"),
    ("Sheet1:Sheet3!A:C", "A1", "B2", "Sheet1:Sheet3!B:D"),
    ("Sheet1:Sheet3!A1", "B2", "A1", "#REF!"),
    // シートの外へ出た参照は #REF!
    ("A1", "B2", "A1", "#REF!"),
    ("B1", "B2", "B1", "#REF!"),
    ("B3", "B2", "A1", "A2"),
    ("XFD1", "A1", "B1", "#REF!"),
    ("A1048576", "A1", "A2", "#REF!"),
    // 範囲は片端だけ出ても全体が #REF!
    ("A1:B2", "B2", "A2", "#REF!"),
    ("SUM(Sheet2!A1)", "B1", "A1", "SUM(#REF!)"),
    // 範囲の和の中もずらす
    ("SUM((A1,$B$1:C2))", "A1", "B2", "SUM((B2,$B$1:D3))"),
    ("(A1,B2)", "B2", "A1", "(#REF!,A1)"),
    // 端を切る参照は TRIMRANGE の呼び出しに読み、中の範囲がずれる
    ("A1.:.B2", "A1", "B2", "_xlfn.TRIMRANGE(B2:C3,3,3)"),
    ("$A:.C", "A1", "B2", "_xlfn.TRIMRANGE($A:D,2,2)"),
    ("1.:3", "A1", "B2", "_xlfn.TRIMRANGE(2:4,1,1)"),
    ("A1:.B2", "B2", "A2", "_xlfn.TRIMRANGE(#REF!,2,2)"),
  ]
  for c in cases {
    let (f, from, to, want) = c
    assert_eq(
      @formula.shift_formula(f, cr(from), cr(to)),
      want,
      msg=f + " " + to,
    )
  }
}

///|
test "ずらして戻すと元の式になる" {
  let cases = [
    "$A1:B$2+C3", "SUM(A:C,2:3)", "OFFSET(Sheet2!B2,1,1)", "SUM($A1.:.B$5,C:.C)",
    "SUM(A1:C3 $B:$B)",
  ]
  for f in cases {
    let e = @formula.parse(f)
    assert_eq(e.shift(0, 0), e)
    assert_eq(e.shift(3, 2).shift(-3, -2), e, msg=f)
  }
}
