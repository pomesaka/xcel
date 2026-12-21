///|
/// こぼれる式を書く。渡す範囲は持ち主だけで、計算が決め直す。
fn set_spill(calc : @calc.Calc, s : String, f : String) -> @calc.Report {
  let k = key(s)
  calc
  .set_cell(
    k.sheet,
    k.at,
    @core.Cell::new(Empty, formula={
      text: f,
      kind: Spill({ start: k.at, end: k.at, }),
    }),
  )
  .unwrap()
}

///|
/// 持ち主のセルの、こぼした範囲。
fn spill_range(book : @core.Workbook, s : String) -> String {
  let k = key(s)
  match book.sheet(k.sheet).unwrap().get(k.at) {
    Some({ formula: Some({ kind: Spill(r), .. }), .. }) => r.to_a1()
    _ => "(こぼれる式でない)"
  }
}

///|
fn check_values(
  book : @core.Workbook,
  cases : Array[(String, @core.Value)],
  label : String,
) -> Unit raise {
  for c in cases {
    assert_eq(value(book, c.0), c.1, msg="\{label}: \{c.0}")
  }
}

///|
test "こぼれる式は、結果の大きさで範囲を決めてこぼし、空は 0 にする" {
  // (式, こぼした範囲, 期待する値)
  let cases : Array[(String, String, Array[(String, @core.Value)])] = [
    (
      "SEQUENCE(2,3)",
      "C1:E2",
      [("C1", n(1.0)), ("E1", n(3.0)), ("C2", n(4.0)), ("E2", n(6.0))],
    ),
    // 範囲の参照は、その大きさでこぼす。空のセルは 0
    ("A1:A3", "C1:C3", [("C1", n(1.0)), ("C2", n(0.0)), ("C3", n(3.0))]),
    ("{1,2;3,4}", "C1:D2", [("D1", n(2.0)), ("C2", n(3.0))]),
    // 単一の値とエラー値は持ち主だけ
    ("A1+1", "C1", [("C1", n(2.0))]),
    ("1/0", "C1", [("C1", Error(Div0))]),
    ("FILTER(A1:A3,A1:A3>5)", "C1", [("C1", Error(Calc))]),
    // 1 つの値を読む引数に範囲を渡すと、要素ごとに計算してこぼす（持ち上げ）
    ("ABS(A1:A3)", "C1:C3", [("C1", n(1.0)), ("C2", n(0.0)), ("C3", n(3.0))]),
  ]
  for c in cases {
    let book = book_of([("A1", V(n(1.0))), ("A3", V(n(3.0)))])
    let calc = @calc.Calc::new(book, today=0)
    set_spill(calc, "C1", c.0) |> ignore
    assert_eq(spill_range(book, "C1"), c.1, msg=c.0)
    check_values(book, c.2, c.0)
  }
}

///|
test "範囲が変われば、前の範囲の外のセルを空にし、そのセルを読む式も計算し直す" {
  let book = book_of([("A1", V(n(3.0))), ("D1", F("C3+100", Empty))])
  let calc = @calc.Calc::new(book, today=0)
  set_spill(calc, "C1", "SEQUENCE(A1)") |> ignore
  assert_eq(value(book, "D1"), n(103.0))
  // (A1 に書く数, 範囲, C3, D1)
  let cases : Array[(Double, String, @core.Value, @core.Value)] = [
    (1.0, "C1", Empty, n(100.0)),
    (3.0, "C1:C3", n(3.0), n(103.0)),
    // 結果がエラーなら持ち主だけ
    (-1.0, "C1", Empty, n(100.0)),
    (2.0, "C1:C2", Empty, n(100.0)),
  ]
  for c in cases {
    let r = set_value(calc, "A1", n(c.0))
    let label = "A1=\{c.0}"
    assert_eq(spill_range(book, "C1"), c.1, msg=label)
    assert_eq(value(book, "C3"), c.2, msg=label)
    assert_eq(value(book, "D1"), c.3, msg=label)
    // 値の変わったセルを読む式は changed に入る
    assert_eq(r.changed.contains(key("D1")), c.0 != 2.0, msg=label)
  }
  let r = set_value(calc, "A1", n(3.0))
  assert_eq(r.changed, keys(["D1", "C3"]))
}

///|
test "塞がれていれば #SPILL! で、ほかにこぼさず、塞いだ値は残す" {
  // (塞ぐセル, 塞ぐ中身)
  let cases : Array[(String, Spec)] = [
    ("C3", V(n(9.0))),
    ("C2", V(@core.Value::Text("x"))),
    ("C3", F("1+1", n(2.0))),
  ]
  for c in cases {
    let book = book_of([c])
    let calc = @calc.Calc::new(book, today=0)
    set_spill(calc, "C1", "SEQUENCE(3)") |> ignore
    assert_eq(value(book, "C1"), Error(Spill), msg=c.0)
    assert_eq(spill_range(book, "C1"), "C1", msg=c.0)
    let other = if c.0 == "C2" { "C3" } else { "C2" }
    assert_eq(value(book, other), Empty, msg=c.0)
    assert_eq(value(book, c.0) != Empty, true, msg=c.0)
  }
  // シートの端を越えても #SPILL!
  let book = book_of([])
  let calc = @calc.Calc::new(book, today=0)
  set_spill(calc, "A1048576", "SEQUENCE(2)") |> ignore
  assert_eq(value(book, "A1048576"), Error(Spill))
}

///|
test "こぼれたセルに書いても断らず、持ち主は #SPILL!。空に戻すと再びこぼす" {
  // (書く中身, 説明)
  let cases : Array[(@core.Cell, String)] = [
    (@core.Cell::new(n(7.0)), "値"),
    (@core.Cell::new(Empty, formula=@core.Formula::normal("1+6")), "式"),
  ]
  for c in cases {
    let book = book_of([("D1", F("C3+100", Empty))])
    let calc = @calc.Calc::new(book, today=0)
    set_spill(calc, "C1", "SEQUENCE(3)") |> ignore
    assert_eq(
      calc.set_cell("Sheet1", key("C2").at, c.0) is Ok(_),
      true,
      msg=c.1,
    )
    // 持ち主のセルの範囲も、持ち主だけに縮む（保存と read が古い範囲を出さない）
    assert_eq(spill_range(book, "C1"), "C1", msg=c.1)
    check_values(
      book,
      [("C1", Error(Spill)), ("C2", n(7.0)), ("C3", Empty), ("D1", n(100.0))],
      c.1,
    )
    set_value(calc, "C2", Empty) |> ignore
    assert_eq(spill_range(book, "C1"), "C1:C3", msg=c.1)
    check_values(
      book,
      [("C1", n(1.0)), ("C2", n(2.0)), ("C3", n(3.0)), ("D1", n(103.0))],
      c.1,
    )
  }
}

///|
test "別のこぼれる式に塞がれた式は、塞いだ側が縮むと再びこぼす" {
  let book = book_of([("D1", V(n(5.0)))])
  let calc = @calc.Calc::new(book, today=0)
  set_spill(calc, "B1", "SEQUENCE(D1)") |> ignore
  set_spill(calc, "A4", "SEQUENCE(1,2)") |> ignore
  assert_eq(value(book, "A4"), Error(Spill))
  assert_eq(value(book, "B4"), n(4.0))
  set_value(calc, "D1", n(2.0)) |> ignore
  assert_eq(spill_range(book, "B1"), "B1:B2")
  assert_eq(spill_range(book, "A4"), "A4:B4")
  check_values(
    book,
    [("A4", n(1.0)), ("B4", n(2.0)), ("B5", Empty)],
    "縮んだ後",
  )
  // 逆に、先にこぼした式が塞ぐ
  set_value(calc, "D1", n(5.0)) |> ignore
  assert_eq(value(book, "B1"), Error(Spill))
  assert_eq(value(book, "B4"), n(2.0))
}

///|
test "持ち主を置き換えると、前にこぼした値は消える" {
  // (置き換える中身, 残る範囲の値)
  let cases : Array[(Spec, Array[(String, @core.Value)])] = [
    (V(n(9.0)), [("C1", n(9.0)), ("C2", Empty), ("C3", Empty)]),
    (V(Empty), [("C1", Empty), ("C2", Empty), ("C3", Empty)]),
    (F("1+1", Empty), [("C1", n(2.0)), ("C2", Empty), ("C3", Empty)]),
  ]
  for i, c in cases {
    let book = book_of([("D1", F("C3+100", Empty))])
    let calc = @calc.Calc::new(book, today=0)
    set_spill(calc, "C1", "SEQUENCE(3)") |> ignore
    match c.0 {
      V(v) => set_value(calc, "C1", v) |> ignore
      F(f, _) => set_formula(calc, "C1", f) |> ignore
    }
    check_values(book, [..c.1, ("D1", n(100.0))], "置き換え \{i}")
  }
  // 評価しない式（実装していない関数）のこぼれる式で置き換えても、前の値は消え、範囲は持ち主だけ
  let book = book_of([])
  let calc = @calc.Calc::new(book, today=0)
  set_spill(calc, "C1", "SEQUENCE(3)") |> ignore
  set_spill(calc, "C1", "WEBSERVICE(1)") |> ignore
  check_values(book, [("C2", Empty), ("C3", Empty)], "評価しない式")
  assert_eq(spill_range(book, "C1"), "C1")
  // 小さいこぼれる式で置き換える
  let book = book_of([])
  let calc = @calc.Calc::new(book, today=0)
  set_spill(calc, "C1", "SEQUENCE(3)") |> ignore
  set_spill(calc, "C1", "SEQUENCE(2)") |> ignore
  check_values(book, [("C2", n(2.0)), ("C3", Empty)], "小さい式")
}

///|
test "こぼれたセルを読む式は、持ち主を先に計算してから読む" {
  let book = book_of([("A1", V(n(2.0))), ("A2", F("C2*10", Empty))])
  let calc = @calc.Calc::new(book, today=0)
  set_spill(calc, "C1", "SEQUENCE(3,1,A1)") |> ignore
  // 2 段にこぼす
  set_spill(calc, "E1", "C1:C3*2") |> ignore
  check_values(book, [("A2", n(30.0)), ("E3", n(8.0))], "書いた後")
  set_value(calc, "A1", n(10.0)) |> ignore
  check_values(
    book,
    [("A2", n(110.0)), ("E3", n(24.0))],
    "入力を変えた後",
  )
  calc.recalc_all() |> ignore
  check_values(book, [("A2", n(110.0)), ("E3", n(24.0))], "recalc_all")
}

///|
test "開いたときは、値のあるこぼれる式を残し、値の無い式だけをこぼす" {
  let book = book_of([("A1", V(n(2.0)))])
  let sheet = book.sheet("Sheet1").unwrap()
  let put = (s : String, f : String, r : String, v : @core.Value) => {
    book
    .setup_writer()
    .set(
      sheet,
      key(s).at,
      @core.Cell::new(v, formula={
        text: f,
        kind: Spill(@core.Range::parse(r).unwrap()),
      }),
    )
    .unwrap()
  }
  // 保存された値は、xcel の計算と違っても残す
  put("C1", "SEQUENCE(A1)", "C1:C2", n(5.0))
  book.setup_writer().set(sheet, key("C2").at, @core.Cell::new(n(6.0))).unwrap()
  // 値の無い式はこぼす
  put("E1", "SEQUENCE(A1,1,10)", "E1", Empty)
  let calc = @calc.Calc::new(book, today=0)
  let r = calc.recalc_missing()
  assert_eq(r.changed, keys(["E1", "E2"]))
  assert_eq(spill_range(book, "E1"), "E1:E2")
  check_values(
    book,
    [("C1", n(5.0)), ("C2", n(6.0)), ("E1", n(10.0)), ("E2", n(11.0))],
    "開いた後",
  )
  // 開いた後に入力を書けば、保存された範囲も決め直す
  set_value(calc, "A1", n(3.0)) |> ignore
  assert_eq(spill_range(book, "C1"), "C1:C3")
  check_values(
    book,
    [("C1", n(1.0)), ("C3", n(3.0)), ("E3", n(12.0))],
    "書いた後",
  )
}

///|
test "行と列の編集: 範囲の外ならずらし、範囲の中なら計算し直し、持ち主が消えればこぼした値も消す" {
  // (説明, 軸, 挿入か, 位置, 数, 持ち主, 範囲, 期待する値)
  let cases : Array[
    (
      String,
      @core.Axis,
      Bool,
      Int32,
      String,
      String,
      Array[(String, @core.Value)],
    ),
  ] = [
    (
      "上に行を足す",
      Rows,
      true,
      0,
      "B3",
      "B3:B5",
      [("B3", n(1.0)), ("B5", n(3.0)), ("B2", Empty)],
    ),
    (
      "中に行を足す",
      Rows,
      true,
      2,
      "B2",
      "B2:B4",
      [("B3", n(2.0)), ("B4", n(3.0)), ("B5", Empty)],
    ),
    (
      "中の行を消す",
      Rows,
      false,
      2,
      "B2",
      "B2:B4",
      [("B3", n(2.0)), ("B4", n(3.0))],
    ),
    (
      "範囲の直後に行を足す",
      Rows,
      true,
      4,
      "B2",
      "B2:B4",
      [("B4", n(3.0)), ("B5", Empty)],
    ),
    (
      "持ち主の行を消す",
      Rows,
      false,
      1,
      "",
      "",
      [("B2", Empty), ("B3", Empty)],
    ),
    (
      "左に列を足す",
      Cols,
      true,
      0,
      "C2",
      "C2:E2",
      [("C2", n(1.0)), ("E2", n(3.0)), ("B2", Empty)],
    ),
    (
      "中に列を足す",
      Cols,
      true,
      2,
      "B2",
      "B2:D2",
      [("C2", n(2.0)), ("D2", n(3.0)), ("E2", Empty)],
    ),
    (
      "中の列を消す",
      Cols,
      false,
      2,
      "B2",
      "B2:D2",
      [("C2", n(2.0)), ("D2", n(3.0))],
    ),
    (
      "範囲の直後に列を足す",
      Cols,
      true,
      4,
      "B2",
      "B2:D2",
      [("D2", n(3.0)), ("E2", Empty)],
    ),
    (
      "持ち主の列を消す",
      Cols,
      false,
      1,
      "",
      "",
      [("B2", Empty), ("C2", Empty)],
    ),
  ]
  for c in cases {
    let (label, axis, insert, at, owner, range, want) = c
    let book = book_of([])
    let calc = @calc.Calc::new(book, today=0)
    let f = if axis is Rows { "SEQUENCE(3)" } else { "SEQUENCE(1,3)" }
    set_spill(calc, "B2", f) |> ignore
    let edit : @core.LineEdit = if insert {
      Insert(axis~, at~, count=1, across=Whole)
    } else {
      Delete(axis~, at~, count=1, across=Whole)
    }
    calc.edit_lines("Sheet1", edit).unwrap() |> ignore
    if owner != "" {
      assert_eq(spill_range(book, owner), range, msg=label)
      assert_eq(value(book, owner), n(1.0), msg=label)
    }
    check_values(book, want, label)
  }
}

///|
test "行の編集で作り直した後も、塞いでいたセルを空ければこぼし直す" {
  let book = book_of([("C3", V(n(9.0)))])
  let calc = @calc.Calc::new(book, today=0)
  set_spill(calc, "C1", "SEQUENCE(3)") |> ignore
  assert_eq(value(book, "C1"), Error(Spill))
  calc
  .edit_lines("Sheet1", Insert(axis=Rows, at=9, count=1, across=Whole))
  .unwrap()
  |> ignore
  set_value(calc, "C3", Empty) |> ignore
  assert_eq(spill_range(book, "C1"), "C1:C3")
  assert_eq(value(book, "C3"), n(3.0))
}

///|
test "持ち主を同じ結果の式で置き換えても、こぼれたセルは changed に入らない" {
  let book = book_of([])
  let calc = @calc.Calc::new(book, today=0)
  set_spill(calc, "C1", "SEQUENCE(3)") |> ignore
  // 持ち主は、普通の式を書いたときと同じく入る
  let r = set_spill(calc, "C1", "SEQUENCE(3,1,1,1)")
  assert_eq(r.changed, keys(["C1"]))
  // 小さくすれば、空にしたセルが入る
  let r = set_spill(calc, "C1", "SEQUENCE(2)")
  assert_eq(r.changed, keys(["C1", "C3"]))
}

///|
test "持ち主が自分のこぼす範囲を読む式は、循環参照として知らせる" {
  let book = book_of([])
  let calc = @calc.Calc::new(book, today=0)
  let r = set_spill(calc, "L1", "SEQUENCE(L2+2)")
  assert_true(r.circular.contains(key("L1")), msg="\{r.circular.length()}")
}

///|
test "結果の大きさの範囲に結合のセルがあれば #SPILL! にし、結合が外れればこぼす" {
  // (結合, 式, 範囲, C1 の値)
  let cases : Array[(String, String, String, @core.Value)] = [
    // 範囲の中の結合（Microsoft の "Spilled array formulas cannot spill into merged cells."）
    ("C2:D2", "SEQUENCE(3)", "C1", Error(Spill)),
    // 持ち主のセル自身が結合に入る
    ("C1:D1", "SEQUENCE(3)", "C1", Error(Spill)),
    // 範囲のすぐ外の結合は塞がない
    ("C4:D4", "SEQUENCE(3)", "C1:C3", n(1.0)),
    // 結果が 1 つのセルなら、持ち主が結合に入っていてもこぼさないので #SPILL! にしない
    ("C1:D1", "1+1", "C1", n(2.0)),
  ]
  for c in cases {
    let book = book_of([])
    book
    .setup_writer()
    .add_merge(book.sheet("Sheet1").unwrap(), @core.Range::parse(c.0).unwrap())
    .unwrap()
    let calc = @calc.Calc::new(book, today=0)
    set_spill(calc, "C1", c.1) |> ignore
    let label = "\{c.0} \{c.1}"
    assert_eq(spill_range(book, "C1"), c.2, msg=label)
    assert_eq(value(book, "C1"), c.3, msg=label)
  }
  // 結合の範囲を変えたら、持ち主を計算し直すと結果に合わせてこぼす
  let book = book_of([("A1", V(n(3.0)))])
  let sheet = book.sheet("Sheet1").unwrap()
  book
  .setup_writer()
  .add_merge(sheet, @core.Range::parse("C3:D3").unwrap())
  .unwrap()
  let calc = @calc.Calc::new(book, today=0)
  set_spill(calc, "C1", "SEQUENCE(A1)") |> ignore
  assert_eq(value(book, "C1"), Error(Spill))
  calc
  .set_cell(
    "Sheet1",
    @core.CellRef::parse("A1").unwrap(),
    @core.Cell::new(n(2.0)),
  )
  .unwrap()
  |> ignore
  assert_eq(spill_range(book, "C1"), "C1:C2")
  assert_eq(value(book, "C2"), n(2.0))
}

///|
test "互いのこぼれたセルを読んで範囲を押し合う式は、計算の中で循環参照として見つけ、押し合いを解けば外す" {
  // A1 は C1 に値があれば A2 へこぼし、B1 は A2 が空なら C1 へこぼす。A2 が埋まると C1 が空き、A2 が空くと C1 が埋まる。
  // こぼれたセルを読むのは持ち主を読むことなので、A1 → C1（B1）→ A2（A1）の輪として、範囲の決め直しの回数の限りより先に止まる
  let book = book_of([])
  let calc = @calc.Calc::new(book, today=0)
  set_spill(calc, "A1", "SEQUENCE(IF(ISBLANK(C1),1,2))") |> ignore
  let r = set_spill(calc, "B1", "SEQUENCE(1,IF(ISBLANK(A2),2,1))")
  assert_eq(r.circular, keys(["A1", "B1"]))
  assert_eq(calc.circular(), keys(["A1", "B1"]))
  let r = set_spill(calc, "B1", "SEQUENCE(1,1)")
  assert_eq(r.circular, [])
  assert_eq(calc.circular(), [])
  assert_eq(spill_range(book, "A1"), "A1")
}

///|
test "A1# を読む式は、こぼれる範囲が変わるたびに計算し直す" {
  let book = book_of([("A1", V(n(3.0)))])
  let calc = @calc.Calc::new(book, today=0)
  set_spill(calc, "C1", "SEQUENCE(A1)") |> ignore
  // 持ち主より前の行に書いた式も、持ち主を先に計算してから範囲を読む
  set_formula(calc, "B1", "SUM(C1#)") |> ignore
  set_spill(calc, "E1", "C1#*10") |> ignore
  assert_eq(value(book, "B1"), n(6.0))
  assert_eq(spill_range(book, "E1"), "E1:E3")
  // (説明, 書くセル, 書く値, B1, E1 の範囲)
  let cases : Array[(String, String, @core.Value, @core.Value, String)] = [
    ("広げる", "A1", n(4.0), n(10.0), "E1:E4"),
    ("1 つの値に縮める", "A1", n(1.0), n(1.0), "E1"),
    ("広げ直す", "A1", n(2.0), n(3.0), "E1:E2"),
    ("塞ぐと #REF!", "C2", n(9.0), Error(Ref), "E1"),
    ("塞ぎを外せば戻る", "C2", Empty, n(3.0), "E1:E2"),
  ]
  for c in cases {
    let (label, at, v, b1, e_range) = c
    set_value(calc, at, v) |> ignore
    assert_eq(value(book, "B1"), b1, msg=label)
    assert_eq(spill_range(book, "E1"), e_range, msg=label)
  }
  // こぼれる式でないセルを指せば #REF!
  set_formula(calc, "B2", "SUM(A1#)") |> ignore
  assert_eq(value(book, "B2"), Error(Ref))
}

///|
test "A1# を読む式は、行の編集の後も持ち主を指す" {
  // 読む式は編集しないシートに置く
  let cases : Array[(String, @core.LineEdit, String, @core.Value)] = [
    (
      "持ち主の上に行を足す",
      Insert(axis=Rows, at=0, count=1, across=Whole),
      "SUM(_xlfn.ANCHORARRAY(Sheet1!A2))",
      n(6.0),
    ),
    (
      "範囲の中に行を足す",
      Insert(axis=Rows, at=1, count=1, across=Whole),
      "SUM(Sheet1!A1#)",
      n(6.0),
    ),
    (
      "持ち主の行を消す",
      Delete(axis=Rows, at=0, count=1, across=Whole),
      "SUM(_xlfn.ANCHORARRAY(#REF!))",
      Error(Ref),
    ),
    (
      "持ち主の前に列を足す",
      Insert(axis=Cols, at=0, count=1, across=Whole),
      "SUM(_xlfn.ANCHORARRAY(Sheet1!B1))",
      n(6.0),
    ),
  ]
  for c in cases {
    let (label, edit, formula, want) = c
    let book = book_of([])
    let calc = @calc.Calc::new(book, today=0)
    set_spill(calc, "A1", "SEQUENCE(3)") |> ignore
    set_formula(calc, "Sheet2!A1", "SUM(Sheet1!A1#)") |> ignore
    calc.edit_lines("Sheet1", edit).unwrap() |> ignore
    let got = match book.sheet("Sheet2").unwrap().get(key("A1").at) {
      Some({ formula: Some(f), .. }) => f.text
      _ => ""
    }
    assert_eq(got, formula, msg=label)
    assert_eq(value(book, "Sheet2!A1"), want, msg=label)
  }
}

///|
test "形を変える関数と TEXTSPLIT の結果をこぼし、空のセルは 0、足りない所は #N/A にする" {
  let book = book_of([("A1", V(n(1.0))), ("A3", V(n(3.0)))])
  let calc = @calc.Calc::new(book, today=0)
  // (持ち主, 式, こぼした範囲, 期待する値)
  let cases : Array[(String, String, String, Array[(String, @core.Value)])] = [
    (
      "C1",
      "TEXTSPLIT(\"a,b\",\",\")",
      "C1:D1",
      [("C1", Text("a")), ("D1", Text("b"))],
    ),
    (
      "C3",
      "HSTACK(A1:A3,{9})",
      "C3:D5",
      [("C4", n(0.0)), ("D3", n(9.0)), ("D4", Error(NA))],
    ),
    ("F1", "SUM(TAKE(C3#,-1))", "F1", [("F1", Error(NA))]),
    ("F2", "SUM(TAKE(C3#,-1,1))", "F2", [("F2", n(3.0))]),
  ]
  for c in cases {
    set_spill(calc, c.0, c.1) |> ignore
    assert_eq(spill_range(book, c.0), c.2, msg=c.1)
    check_values(book, c.3, c.1)
  }
}

///|
test "結果の大きさの範囲にファイルの表のセルがあれば #SPILL! にし、表の見出しのセルを書き換えない" {
  // (式を置く番地, 式, 範囲, 持ち主の値)。表は C3:D5（見出しは C3:D3）
  let cases : Array[(String, String, String, @core.Value)] = [
    // 表の外から表の見出しへこぼれる
    ("C1", "SEQUENCE(3)", "C1", Error(Spill)),
    // 表の中の持ち主（Microsoft の "Spilled array formulas aren't supported in Excel tables."）
    ("C4", "SEQUENCE(2)", "C4", Error(Spill)),
    // 表のすぐ上で止まる範囲は塞がない
    ("C1", "SEQUENCE(2)", "C1:C2", n(1.0)),
    // 結果が 1 つのセルなら、表の中でもこぼさないので #SPILL! にしない
    ("C4", "1+1", "C4", n(2.0)),
  ]
  for c in cases {
    let book = book_of([("C3", V(Text("a"))), ("D3", V(Text("b")))])
    book
    .add_table("Sheet1", {
      name: "T1",
      range: @core.Range::parse("C3:D5").unwrap(),
      header_rows: 1,
      totals_rows: 0,
      columns: [
        { name: "a", calculated: None, totals_formula: None, },
        { name: "b", calculated: None, totals_formula: None, },
      ],
      auto_filter: None,
    })
    .unwrap()
    let calc = @calc.Calc::new(book, today=0)
    set_spill(calc, c.0, c.1) |> ignore
    let label = "\{c.0} \{c.1}"
    assert_eq(spill_range(book, c.0), c.2, msg=label)
    assert_eq(value(book, c.0), c.3, msg=label)
    assert_eq(value(book, "C3"), Text("a"), msg=label)
  }
}

///|
test "Calc::merge: こぼした範囲か左上でないセルの中身に掛かる結合は MergeBlocked で断り、何も変えない" {
  let book = book_of([("F2", V(n(1.0))), ("F1", V(n(2.0)))])
  let calc = @calc.Calc::new(book, today=0)
  set_spill(calc, "C1", "SEQUENCE(3)") |> ignore
  // (範囲, 塞ぐ種類, 塞ぐセル)
  let cases : Array[(String, @core.MergeBlockKind, Array[String])] = [
    ("C3:D3", ArrayFormula, ["C1"]),
    ("E1:F2", Filled, ["F1", "F2"]),
  ]
  calc.merge("Sheet1", @core.Range::parse("A5:B5").unwrap()).unwrap() |> ignore
  // 既にある結合と重なり、中身にも塞がれるなら、先に重なりで断る
  assert_true(
    calc.merge("Sheet1", @core.Range::parse("B3:C5").unwrap())
    is Err(Model(OverlappingMerge(_, _))),
  )
  for c in cases {
    match calc.merge("Sheet1", @core.Range::parse(c.0).unwrap()) {
      Err(MergeBlocked(b)) =>
        assert_eq((b.kind, b.cells.map(x => x.to_a1())), (c.1, c.2), msg=c.0)
      _ => fail(c.0)
    }
  }
  assert_eq(book.sheet("Sheet1").unwrap().merges().map(m => m.to_a1()), [
    "A5:B5",
  ])
  assert_eq(spill_range(book, "C1"), "C1:C3")
  // 左上だけに値があれば結合する
  assert_true(
    calc.merge("Sheet1", @core.Range::parse("F1:G1").unwrap()) is Ok(_),
  )
}

///|
test "Calc::unmerge: 外した結合に塞がれていたこぼれる式がこぼし直し、掛からない解除では何も変えない" {
  let book = book_of([])
  let w = book.setup_writer()
  let sheet = book.sheet("Sheet1").unwrap()
  w.add_merge(sheet, @core.Range::parse("C2:D2").unwrap()).unwrap()
  w.add_merge(sheet, @core.Range::parse("C3:D3").unwrap()).unwrap()
  let calc = @calc.Calc::new(book, today=0)
  set_spill(calc, "C1", "SEQUENCE(3)") |> ignore
  assert_eq(value(book, "C1"), Error(Spill))
  let (r, removed) = calc
    .unmerge("Sheet1", @core.Range::parse("F1").unwrap())
    .unwrap()
  assert_eq((removed, r.changed.length()), ([], 0))
  // 2 つの結合を一度に外す。同じ持ち主が 2 つの結合に掛かっても、変わったセルは 1 度だけ数える
  let (r, removed) = calc
    .unmerge("Sheet1", @core.Range::parse("D2:D3").unwrap())
    .unwrap()
  assert_eq(removed.map(m => m.to_a1()), ["C2:D2", "C3:D3"])
  assert_eq(spill_range(book, "C1"), "C1:C3")
  assert_eq(value(book, "C3"), n(3.0))
  assert_eq(r.changed.length(), 3)
}

///|
test "Calc::merge と unmerge: 重なる結合と無いシートは断り、何も変えない" {
  let book = book_of([])
  let calc = @calc.Calc::new(book, today=0)
  calc.merge("Sheet1", @core.Range::parse("F1:G1").unwrap()).unwrap() |> ignore
  assert_true(
    calc.merge("Sheet1", @core.Range::parse("G1:H1").unwrap()) is Err(Model(_)),
  )
  let r = @core.Range::parse("A1:B1").unwrap()
  assert_true(calc.merge("Nope", r) is Err(NoSheet(_)))
  assert_true(calc.unmerge("Nope", r) is Err(NoSheet(_)))
  assert_eq(book.sheet("Sheet1").unwrap().merges().map(m => m.to_a1()), [
    "F1:G1",
  ])
}

///|
/// 書いた式がこぼれても、範囲が決まったなら循環参照と言わない。主に守るのは、こぼれた所を読む式が無いとき
/// （範囲の変わったセルを読み直す式が無く、範囲が決まらなかったと取り違えていた）。読む式があるときも同じ。
test "書いた式がこぼれても、範囲が決まれば circular に入れない" {
  // (名前, 前から置くセル)
  let cases : Array[(String, Array[(String, Spec)])] = [
    ("こぼれた所を読む式が無い", []),
    ("こぼれた所を読む式がある", [("B1", F("A2*10", Empty))]),
  ]
  for c in cases {
    let book = book_of(c.1)
    let calc = @calc.Calc::new(book, today=0)
    let r = set_spill(calc, "A1", "SEQUENCE(3)")
    assert_eq(value(book, "A3"), n(3.0), msg=c.0)
    assert_eq(r.circular, [], msg=c.0)
    assert_eq(calc.circular(), [], msg=c.0)
  }
}
