///|
test "形にしてから同じ位置に戻すと元の式になる" {
  let cases : Array[(String, Int32, Int32)] = [
    ("A1+B2", 5, 3),
    // 上と左を指す相対の参照（ずれが負になる）
    ("A1*2", 100, 20),
    ("$A$1+A$1+$A1", 7, 7),
    ("SUM(A:A,1:3,$C:$C)", 10, 4),
    ("Sheet2!B2:C3&\"x\"", 0, 0),
    ("'S 1:S 3'!A1", 2, 2),
    ("IF(A1>0,{1,2;3,4},Name1)", 9, 1),
    ("(A1:B2,C3)", 4, 4),
    ("LAMBDA(x,[y],x+A1)(B1)", 3, 5),
    // 外部の参照とシートで絞った名前は書かれたまま持つ
    ("[1]Sheet1!A1+B1", 3, 2),
    ("Sheet1!Rate*A1", 4, 1),
  ]
  for c in cases {
    let (text, row, col) = c
    let at : @core.CellRef = { row, col, }
    let e = @formula.parse(text)
    assert_eq(@formula.FormulaShape::of(e, at).at(at), e)
  }
}

///|
test "置き場は、ずらして同じになる式を 1 つの形にまとめ、違う式は分ける" {
  let cases : Array[(String, Int32, Int32, String, Int32, Int32, Bool)] = [
    // 下へ写した式
    ("A1+B1", 0, 2, "A2+B2", 1, 2, true),
    // 絶対の参照は動かない
    ("$A$1+B1", 0, 2, "$A$1+B2", 1, 2, true),
    ("$A$1+B1", 0, 2, "$A$2+B2", 1, 2, false),
    // 上を指す式
    ("C9-C8", 8, 3, "C20-C19", 19, 3, true),
    // 同じ綴りでも位置が違えば別の形
    ("A1", 0, 1, "A1", 1, 1, false),
    ("SUM(A:A)", 0, 1, "SUM(B:B)", 0, 2, true),
    ("SUM($A:$A)", 0, 1, "SUM($A:$A)", 0, 2, true),
    ("SUM(A1)", 0, 1, "COUNT(A1)", 0, 1, false),
    // 外部の参照は綴りまで同じときだけ同じ形
    ("[1]S!A1+B1", 0, 2, "[1]S!A1+B2", 1, 2, true),
    ("[1]S!A1", 0, 1, "[1]S!A2", 1, 1, false),
    ("Sheet1!Rate*A1", 0, 1, "Sheet1!Rate*A2", 1, 1, true),
  ]
  for c in cases {
    let (t1, r1, c1, t2, r2, c2, same) = c
    let table = @formula.ShapeTable::new()
    let f1 = table.intern(@formula.parse(t1), { row: r1, col: c1, })
    let f2 = table.intern(@formula.parse(t2), { row: r2, col: c2, })
    assert_eq(physical_equal(f1, f2), same, msg="\{t1} と \{t2}")
    assert_eq(table.length(), if same { 1 } else { 2 }, msg="\{t1} と \{t2}")
  }
}
