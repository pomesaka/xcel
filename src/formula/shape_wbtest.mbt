///|
test "綴りに直して読み直すと違う木になる形は、控えて当てない" {
  // 負の数の定数は、綴りに直すと `-1` になり、読み直すと Unary(Neg, 1) になる（構文解析は負の数の定数を作らない）
  let a1 : CellAddr = { row: 0, col: 0, row_abs: false, col_abs: false, }
  let e = Binary(Add, Number(-1.0), Cell(None, a1))
  let table = ShapeTable::new()
  let f = table.intern(e, { row: 0, col: 0, })
  let at : @core.CellRef = { row: 1, col: 0, }
  let text = f.at(at).to_formula()
  assert_true(parse(text) != f.at(at), msg=text)
  assert_true(f.reprint is Unchecked)
  assert_true(table.guess(text, at) is None)
  assert_true(f.reprint is Differs)
  // 控えた後は、読み直さずに当てない
  assert_true(table.guess(text, at) is None)
  assert_true(f.reprint is Differs)
}

///|
test "当てた形は、読み直した木が同じと控え、上の行がシートの外へ出る位置では当てない" {
  let table = ShapeTable::new()
  // A1 を指す式を B2 に置いた形。上の行と左の列を指す
  let f = table.intern(parse("A1+1"), { row: 1, col: 1, })
  assert_true(table.guess("A2+1", { row: 2, col: 1, }) is Some(_))
  assert_true(f.reprint is Same)
  // B1 では、相対の参照が 0 行目より上を指すので当てない
  assert_true(table.guess("A1+1", { row: 0, col: 1, }) is None)
}
