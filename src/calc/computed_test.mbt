///|
test "開いたときの計算で値を変えたセルにだけ、計算した印が付く" {
  // (名前, セル, 印の付くセル)
  let cases : Array[(String, Array[(String, Spec)], Array[String])] = [
    (
      "値の無い式と、その下流",
      [("A1", V(n(2.0))), ("B1", F("A1*3", Empty)), ("C1", F("B1+1", Empty))],
      ["B1", "C1"],
    ),
    (
      "保存された値のある式は計算しない",
      [("A1", V(n(2.0))), ("B1", F("A1*3", n(99.0)))],
      [],
    ),
    (
      "揮発性の式は保存された値と違えば付き、その下流も付く",
      [("A1", F("TODAY()", n(1.0))), ("B1", F("A1+1", n(2.0)))],
      ["A1", "B1"],
    ),
    (
      "揮発性の式が保存された値と同じなら付かない",
      [("A1", F("TODAY()", n(45000.0))), ("B1", F("A1+1", n(45001.0)))],
      [],
    ),
  ]
  for c in cases {
    let calc = @calc.Calc::new(book_of(c.1), today=45000)
    calc.recalc_missing() |> ignore
    assert_eq(calc.computed_cells(), keys(c.2), msg=c.0)
    for k in keys(c.2) {
      assert_true(calc.computed(k.sheet, k.at), msg=c.0)
    }
  }
}

///|
test "書き込みの下流で値が変わったセルに付き、定数を書いたセルから外れる" {
  let book = book_of([
    ("A1", V(n(1.0))),
    ("B1", F("A1+1", n(2.0))),
    ("C1", F("IF(A1>0,7,8)", n(7.0))),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_missing() |> ignore
  assert_eq(calc.computed_cells(), [])
  // C1 は値が同じ 7 のままなので付かない
  set_value(calc, "A1", n(5.0)) |> ignore
  assert_eq(calc.computed_cells(), keys(["B1"]))
  // 書いた式のセル自身も、計算で値が入れば付く
  set_formula(calc, "D1", "A1*2") |> ignore
  assert_eq(calc.computed_cells(), keys(["B1", "D1"]))
  // 定数を書くと、そのセルの値は書き手の値なので外れる
  set_value(calc, "B1", n(0.0)) |> ignore
  assert_eq(calc.computed_cells(), keys(["D1"]))
  // シートの名前は大文字と小文字を問わず引ける
  assert_true(calc.computed("SHEET1", key("D1").at))
  assert_false(calc.computed("Nope", key("D1").at))
}

///|
test "計算した印は、行の編集、範囲の移動、並べ替えでセルについていく" {
  let book = book_of([
    ("A1", V(n(3.0))),
    ("B1", F("A1+1", Empty)),
    ("A2", V(n(1.0))),
    ("B2", F("A2+1", n(2.0))),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_missing() |> ignore
  assert_eq(calc.computed_cells(), keys(["B1"]))
  calc
  .edit_lines("Sheet1", Insert(axis=Rows, at=0, count=1, across=Whole))
  .unwrap()
  |> ignore
  assert_eq(calc.computed_cells(), keys(["B2"]))
  // 3 行目と 2 行目を入れ替える（A の昇順）
  let o : @core.RowOrder = {
    sheet: "Sheet1",
    range: { start: key("A2").at, end: key("B3").at, },
    rows: [2, 1],
  }
  calc.sort_rows(o).unwrap() |> ignore
  assert_eq(calc.computed_cells(), keys(["B3"]))
  calc.move_range(sheet1_move("A2:B3", "D5")).unwrap() |> ignore
  assert_eq(calc.computed_cells(), keys(["E6"]))
  // 印のセルの列を消すと、印も消える
  calc
  .edit_lines("Sheet1", Delete(axis=Cols, at=4, count=1, across=Whole))
  .unwrap()
  |> ignore
  assert_eq(calc.computed_cells(), [])
}

///|
test "keep_computed は前の印を引き継ぎ、無いシートの印を捨てる" {
  let calc = @calc.Calc::new(book_of([("A1", V(n(1.0)))]), today=0)
  calc.keep_computed(keys(["Sheet2!B2", "Gone!A1", "A1"]))
  assert_eq(calc.computed_cells(), keys(["A1", "Sheet2!B2"]))
}
