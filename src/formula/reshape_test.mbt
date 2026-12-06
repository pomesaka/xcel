///|
/// 行の並びから、左上を at に置いたセルを作る。空の文字は空のセル。
fn grid_cells(
  at : String,
  rows : Array[Array[@core.Value]],
) -> Array[(String, @core.Value)] {
  let (prefix, a1) = match at.split("!").map(p => p.to_owned()).collect() {
    [sh, a] => (sh + "!", a)
    _ => ("", at)
  }
  let base = @core.CellRef::parse(a1).unwrap()
  let out = []
  for i, row in rows {
    for j, v in row {
      if v is Empty {
        continue
      }
      let at : @core.CellRef = { row: base.row + i, col: base.col + j, }
      out.push((prefix + at.to_a1(), v))
    }
  }
  out
}

///|
fn texts(ss : Array[String]) -> Array[@core.Value] {
  ss.map(s => if s == "" { Empty } else { t(s) })
}

///|
fn nums(xs : Array[Double]) -> Array[@core.Value] {
  xs.map(n)
}

///|
test "VSTACK と HSTACK は並べ、足りない所を #N/A で埋める" {
  // 根拠: VSTACK と HSTACK の文書の例。例 3 は Sheet2 に置く
  let cells = [
    ..grid_cells("A2", [texts(["A", "B", "C"]), texts(["D", "E", "F"])]),
    ..grid_cells("E2", [texts(["AA", "BB", "CC"]), texts(["DD", "EE", "FF"])]),
    ..grid_cells("Sheet2!A2", [nums([1, 2]), nums([3, 4]), nums([5, 6])]),
    ..grid_cells("Sheet2!C2", [texts(["A", "B"]), texts(["C", "D"])]),
    ..grid_cells("Sheet2!E2", [texts(["X", "Y"])]),
    ..grid_cells("Sheet2!H2", [texts(["A", "B", "C"]), texts(["D", "E", "F"])]),
    ("Sheet2!K2", e(Value)),
    ..grid_cells("Sheet2!M2", [texts(["A", "B"]), texts(["D", "E"])]),
    ..grid_cells("Sheet2!O2", [[t("C"), e(Value)], [t("F"), Empty]]),
  ]
  let env = env_of(cells)
  let na = e(NA)
  let cases : Array[(String, Array[Array[@core.Value]])] = [
    (
      "VSTACK(A2:C3,E2:G3)",
      [
        texts(["A", "B", "C"]),
        texts(["D", "E", "F"]),
        texts(["AA", "BB", "CC"]),
        texts(["DD", "EE", "FF"]),
      ],
    ),
    (
      "HSTACK(A2:C3,E2:G3)",
      [
        texts(["A", "B", "C", "AA", "BB", "CC"]),
        texts(["D", "E", "F", "DD", "EE", "FF"]),
      ],
    ),
    (
      "VSTACK(Sheet2!A2:B4,Sheet2!C2:D3,Sheet2!E2:F2)",
      [
        nums([1, 2]),
        nums([3, 4]),
        nums([5, 6]),
        texts(["A", "B"]),
        texts(["C", "D"]),
        texts(["X", "Y"]),
      ],
    ),
    (
      "HSTACK(Sheet2!A2:B4,Sheet2!C2:D3,Sheet2!E2:F2)",
      [
        [n(1), n(2), t("A"), t("B"), t("X"), t("Y")],
        [n(3), n(4), t("C"), t("D"), na, na],
        [n(5), n(6), na, na, na, na],
      ],
    ),
    (
      "VSTACK(Sheet2!A2:B4,Sheet2!H2:J3,Sheet2!K2)",
      [
        [n(1), n(2), na],
        [n(3), n(4), na],
        [n(5), n(6), na],
        texts(["A", "B", "C"]),
        texts(["D", "E", "F"]),
        [e(Value), na, na],
      ],
    ),
    // 空のセルは空のまま返す（こぼすときに 0 になる）
    (
      "HSTACK(Sheet2!A2:B4,Sheet2!M2:N3,Sheet2!O2:P3)",
      [
        [n(1), n(2), t("A"), t("B"), t("C"), e(Value)],
        [n(3), n(4), t("D"), t("E"), t("F"), Empty],
        [n(5), n(6), na, na, na, na],
      ],
    ),
    ("VSTACK(1,2)", [[n(1)], [n(2)]]),
    ("HSTACK({1;2},\"x\")", [[n(1), t("x")], [n(2), na]]),
  ]
  for c in cases {
    assert_eq(ev_rows(c.0, env), c.1, msg=c.0)
  }
}

///|
test "TAKE と DROP は先頭か末尾から行と列を取るか除く" {
  // 根拠: TAKE と DROP の文書の例（A2:C4 に 1 から 9）
  let env = env_of(
    grid_cells("A2", [nums([1, 2, 3]), nums([4, 5, 6]), nums([7, 8, 9])]),
  )
  let cases : Array[(String, Array[Array[@core.Value]])] = [
    ("TAKE(A2:C4,2)", [nums([1, 2, 3]), nums([4, 5, 6])]),
    ("TAKE(A2:C4,,2)", [nums([1, 2]), nums([4, 5]), nums([7, 8])]),
    ("TAKE(A2:C4,-2)", [nums([4, 5, 6]), nums([7, 8, 9])]),
    ("TAKE(A2:C4,2,2)", [nums([1, 2]), nums([4, 5])]),
    ("TAKE(A2:C4,-1,-1)", [nums([9])]),
    ("TAKE(A2:C4,5)", [nums([1, 2, 3]), nums([4, 5, 6]), nums([7, 8, 9])]),
    ("TAKE(A2:C4,0)", [[e(Calc)]]),
    ("TAKE(A2:C4,1,0)", [[e(Calc)]]),
    // 空のセルは 0
    ("TAKE(A2:C4,Z1)", [[e(Calc)]]),
    ("DROP(A2:C4,2)", [nums([7, 8, 9])]),
    ("DROP(A2:C4,,2)", [nums([3]), nums([6]), nums([9])]),
    ("DROP(A2:C4,-2)", [nums([1, 2, 3])]),
    ("DROP(A2:C4,2,2)", [nums([9])]),
    ("DROP(A2:C4,1.9)", [nums([4, 5, 6]), nums([7, 8, 9])]),
    ("DROP(A2:C4,3)", [[e(Calc)]]),
    ("DROP(A2:C4,-5)", [[e(Calc)]]),
    // 0 はその向きで何も除かない（TAKE の 0 は #CALC!）
    ("DROP(A2:C4,0)", [nums([1, 2, 3]), nums([4, 5, 6]), nums([7, 8, 9])]),
    ("DROP(A2:C4,0,2)", [nums([3]), nums([6]), nums([9])]),
    ("DROP(A2:C4,Z1)", [nums([1, 2, 3]), nums([4, 5, 6]), nums([7, 8, 9])]),
  ]
  for c in cases {
    assert_eq(ev_rows(c.0, env), c.1, msg=c.0)
  }
}

///|
test "CHOOSECOLS と CHOOSEROWS は番号の行と列を選ぶ" {
  // 根拠: CHOOSECOLS と CHOOSEROWS の文書の例
  let five = Array::makei(6, i => {
    Array::makei(5, j => n((i * 5 + j + 1).to_double()))
  })
  let four = [
    nums([1, 2, 13, 14]),
    nums([3, 4, 15, 16]),
    nums([5, 6, 17, 18]),
    nums([7, 8, 19, 20]),
    nums([9, 10, 21, 22]),
    nums([11, 12, 23, 24]),
  ]
  let two = Array::makei(6, i => {
    nums([(i * 2 + 1).to_double(), (i * 2 + 2).to_double()])
  })
  let env = env_of(
    [
      ..grid_cells("A2", five),
      ..grid_cells("Sheet2!A2", four),
      ..grid_cells("Sheet2!H2", two),
    ],
  )
  let cases : Array[(String, Array[Array[@core.Value]])] = [
    ("CHOOSECOLS(A2:E7,1,3,5,1)", five.map(r => [r[0], r[2], r[4], r[0]])),
    ("CHOOSECOLS(Sheet2!A2:D7,3,4)", four.map(r => [r[2], r[3]])),
    ("CHOOSECOLS(Sheet2!A2:D7,-1,-2)", four.map(r => [r[3], r[2]])),
    ("CHOOSECOLS(Sheet2!A2:D7,5)", [[e(Value)]]),
    ("CHOOSECOLS(Sheet2!A2:D7,-5)", [[e(Value)]]),
    ("CHOOSECOLS(Sheet2!A2:D7,0)", [[e(Value)]]),
    ("CHOOSEROWS(Sheet2!H2:I7,1,3,5,1)", [two[0], two[2], two[4], two[0]]),
    ("CHOOSEROWS(Sheet2!H2:I7,{1,3},5,1)", [two[0], two[2], two[4], two[0]]),
    ("CHOOSEROWS(Sheet2!H2:I7,-1,-2)", [two[5], two[4]]),
    ("CHOOSEROWS(Sheet2!H2:I7,7)", [[e(Value)]]),
  ]
  for c in cases {
    assert_eq(ev_rows(c.0, env), c.1, msg=c.0)
  }
}

///|
test "TOCOL と TOROW は 1 列か 1 行に並べ、ignore で空とエラーを除く" {
  // 根拠: TOCOL と TOROW の文書の例。Sheet2 は C4 と D4 を空にしたもの
  let names = [
    texts(["Ben", "Peter", "Mary", "Sam"]),
    texts(["John", "Hillary", "Jenny", "James"]),
    texts(["Agnes", "Harry", "Felicity", "Joe"]),
  ]
  let holes = [names[0], names[1], texts(["Agnes", "Harry", "", ""])]
  let env = env_of(
    [
      ..grid_cells("A2", names),
      ..grid_cells("Sheet2!A2", holes),
      ..grid_cells("Sheet2!F2", [[n(1), e(NA)], [Empty, n(2)]]),
    ],
  )
  let flat = (g : Array[Array[@core.Value]]) => {
    g.iter().flat_map(r => r.iter()).collect()
  }
  let by_col = texts([
    "Ben", "John", "Agnes", "Peter", "Hillary", "Harry", "Mary", "Jenny", "Sam",
    "James",
  ])
  let cases : Array[(String, Array[Array[@core.Value]])] = [
    ("TOCOL(A2:D4)", flat(names).map(v => [v])),
    ("TOROW(A2:D4)", [flat(names)]),
    ("TOCOL(Sheet2!A2:D4)", flat(holes).map(v => [v])),
    (
      "TOCOL(Sheet2!A2:D4,1)",
      flat(holes).filter(v => !(v is Empty)).map(v => [v]),
    ),
    ("TOCOL(Sheet2!A2:D4,1,TRUE)", by_col.map(v => [v])),
    ("TOROW(Sheet2!A2:D4,1,TRUE)", [by_col]),
    ("TOCOL(Sheet2!F2:G3,2)", [[n(1)], [Empty], [n(2)]]),
    ("TOCOL(Sheet2!F2:G3,3)", [[n(1)], [n(2)]]),
    ("TOCOL(Sheet2!F3,1)", [[e(Calc)]]),
    ("TOCOL(A2:D4,4)", [[e(Value)]]),
  ]
  for c in cases {
    assert_eq(ev_rows(c.0, env), c.1, msg=c.0)
  }
}

///|
test "WRAPROWS と WRAPCOLS は折り返し、足りない所を pad_with で埋める" {
  // 根拠: WRAPROWS と WRAPCOLS の文書の例（A2:G2 に A から G）
  let env = env_of(
    grid_cells("A2", [texts(["A", "B", "C", "D", "E", "F", "G"])]),
  )
  let na = e(NA)
  let cases : Array[(String, Array[Array[@core.Value]])] = [
    (
      "WRAPROWS(A2:G2,3)",
      [texts(["A", "B", "C"]), texts(["D", "E", "F"]), [t("G"), na, na]],
    ),
    (
      "WRAPROWS(A2:G2,3,\"x\")",
      [texts(["A", "B", "C"]), texts(["D", "E", "F"]), texts(["G", "x", "x"])],
    ),
    (
      "WRAPCOLS(A2:F2,3)",
      [texts(["A", "D"]), texts(["B", "E"]), texts(["C", "F"])],
    ),
    (
      "WRAPCOLS(A2:G2,3,\"x\")",
      [texts(["A", "D", "G"]), texts(["B", "E", "x"]), texts(["C", "F", "x"])],
    ),
    ("WRAPROWS({1;2;3;4},2)", [nums([1, 2]), nums([3, 4])]),
    ("WRAPROWS({1,2,3},5)", [[n(1), n(2), n(3), na, na]]),
    ("WRAPROWS(A2:G2,0)", [[e(Num)]]),
    ("WRAPROWS({1,2;3,4},2)", [[e(Value)]]),
  ]
  for c in cases {
    assert_eq(ev_rows(c.0, env), c.1, msg=c.0)
  }
}

///|
test "EXPAND は広げて pad_with で埋め、元より小さければ #VALUE!" {
  // 根拠: EXPAND の文書の例（A2:B3 に 1 から 4）
  let env = env_of(grid_cells("A2", [nums([1, 2]), nums([3, 4])]))
  let na = e(NA)
  let dash = t("-")
  let cases : Array[(String, Array[Array[@core.Value]])] = [
    ("EXPAND(A2:B3,3,3)", [[n(1), n(2), na], [n(3), n(4), na], [na, na, na]]),
    (
      "EXPAND(A2,3,3,\"-\")",
      [[n(1), dash, dash], [dash, dash, dash], [dash, dash, dash]],
    ),
    ("EXPAND(A2:B3,,3)", [[n(1), n(2), na], [n(3), n(4), na]]),
    ("EXPAND(A2:B3,3)", [nums([1, 2]), nums([3, 4]), [na, na]]),
    ("EXPAND(A2:B3,2,2)", [nums([1, 2]), nums([3, 4])]),
    ("EXPAND(A2:B3,1)", [[e(Value)]]),
    ("EXPAND(A2:B3,2,1)", [[e(Value)]]),
    ("EXPAND(1,1048577)", [[e(Num)]]),
  ]
  for c in cases {
    assert_eq(ev_rows(c.0, env), c.1, msg=c.0)
  }
}

///|
test "形を変える関数の結果は、ほかの関数の引数になる" {
  let env = env_of([])
  let cases : Array[(String, @core.Value)] = [
    ("ROWS(VSTACK({1;2},{3}))", n(3)),
    ("SUM(TAKE({1,2;3,4},-1))", n(7)),
    ("COUNTA(TEXTSPLIT(\"a,b,c\",\",\"))", n(3)),
  ]
  for c in cases {
    assert_eq(ev(c.0, env), c.1, msg=c.0)
  }
}
