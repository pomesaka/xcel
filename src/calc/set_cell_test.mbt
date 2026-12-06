///|
test "書いたセルから、参照の種類ごとに依存がつながる" {
  // (式, 書くセル, 書く値, 期待する式の値)
  let cases : Array[(String, String, Double, Double)] = [
    ("A1*2", "A1", 5.0, 10.0),
    ("SUM(A1:A3)", "A3", 5.0, 5.0),
    ("SUM(A1:A3)", "A1", 5.0, 5.0),
    ("SUM(A:A)", "A500", 5.0, 5.0),
    ("SUM(2:2)", "XFD2", 5.0, 5.0),
    ("Sheet2!A1+1", "Sheet2!A1", 5.0, 6.0),
    ("'sheet2'!A1+1", "Sheet2!A1", 5.0, 6.0),
    ("SUM(範囲)", "A2", 5.0, 5.0),
    ("INDEX(A1:A3,2)", "A2", 5.0, 5.0),
    // `:` でつないだ範囲は、間のセルも読む
    ("SUM(A1:B1:A3)", "A2", 5.0, 5.0),
    ("SUM(A1:INDEX(B:B,3))", "A2", 5.0, 5.0),
    // 評価で決まった範囲（式に書かれた参照の外）
    ("SUM(OFFSET(A1,0,0,3,1))", "A3", 5.0, 5.0),
    ("SUM(OFFSET(Sheet2!A1,0,0,3,1))", "Sheet2!A3", 5.0, 5.0),
    ("SUM(OFFSET(sheet2!A1,0,0,3,1))", "Sheet2!A3", 5.0, 5.0),
    ("SUM(動的)", "A3", 5.0, 5.0),
    // 端を切る参照は、切る前の範囲のどこを書いても計算し直す（今の切った結果の外でも）
    ("ROWS(A1:.A10)", "A5", 5.0, 5.0),
    ("SUM(A:.A)", "A500", 5.0, 5.0),
    ("ROWS(Sheet2!A1.:.A9)", "Sheet2!A3", 5.0, 1.0),
  ]
  for c in cases {
    let (f, at, v, want) = c
    let book = book_of([("Z1", F(f, Empty))], names=[
      ("範囲", None, "Sheet1!$A$1:$A$2"),
      ("動的", None, "OFFSET(Sheet1!$A$1,0,0,3,1)"),
    ])
    let calc = @calc.Calc::new(book, today=0)
    calc.recalc_all() |> ignore
    let r = set_value(calc, at, n(v))
    assert_eq(value(book, "Z1"), n(want), msg=f)
    assert_eq(r.changed, keys(["Z1"]), msg=f)
  }
}

///|
test "下流でない式は計算し直さない" {
  // 古い値（-1）を残した式を置き、計算されないことを値で見る
  let cases : Array[(String, String)] = [
    ("SUM(A1:A3)", "A4"),
    ("SUM(A1:A3)", "B1"),
    ("A1", "Sheet2!A1"),
    ("Sheet2!A1", "A1"),
  ]
  for c in cases {
    let (f, at) = c
    let book = book_of([("Z1", F(f, n(-1.0)))])
    let calc = @calc.Calc::new(book, today=0)
    let r = set_value(calc, at, n(5.0))
    assert_eq(r.changed, [], msg=f + " " + at)
    assert_eq(value(book, "Z1"), n(-1.0), msg=f + " " + at)
  }
}

///|
test "推移的な下流まで計算する" {
  let book = book_of([
    ("A1", V(n(1.0))),
    ("B1", F("A1+1", Empty)),
    ("C1", F("B1+1", Empty)),
    ("Sheet2!A1", F("Sheet1!C1+1", Empty)),
    ("D1", F("Sheet2!A1+1", Empty)),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  let r = set_value(calc, "A1", n(10.0))
  assert_eq(r.changed, keys(["B1", "C1", "D1", "Sheet2!A1"]))
  assert_eq(value(book, "D1"), n(14.0))
}

///|
test "式を書くと依存を付け替える" {
  let book = book_of([
    ("A1", V(n(1.0))),
    ("C1", V(n(3.0))),
    ("B1", F("A1", Empty)),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  let r = set_formula(calc, "B1", "C1*2")
  assert_eq(r.changed, keys(["B1"]))
  assert_eq(value(book, "B1"), n(6.0))
  assert_eq(set_value(calc, "A1", n(100.0)).changed, [])
  set_value(calc, "C1", n(4.0)) |> ignore
  assert_eq(value(book, "B1"), n(8.0))
  // 式を値で上書きすると、下流は新しい値で計算される
  set_formula(calc, "D1", "B1+1") |> ignore
  set_value(calc, "B1", n(50.0)) |> ignore
  assert_eq(value(book, "D1"), n(51.0))
  assert_eq(set_value(calc, "C1", n(9.0)).changed, [])
}

///|
test "set_cell の誤り" {
  let book = book_of([("A1", V(n(1.0)))])
  let calc = @calc.Calc::new(book, today=0)
  assert_eq(
    calc.set_cell("無い", { row: 0, col: 0, }, @core.Cell::new(n(1.0))),
    Err(NoSheet("無い")),
  )
  let r = calc.set_cell(
    "Sheet1",
    { row: @core.MAX_ROWS, col: 0, },
    @core.Cell::new(n(1.0)),
  )
  assert_true(r is Err(Model(OutOfBounds(_))))
  assert_eq(value(book, "A1"), n(1.0))
}

///|
/// 計算した後に、式のセルへ古い値（-1）を置き直す。計算されなければ -1 が残る。
fn stale(book : @core.Workbook, at : String) -> Unit {
  let k = key(at)
  let sheet = book.sheet(k.sheet).unwrap()
  let c = sheet.get(k.at).unwrap()
  sheet.set(k.at, c.with_value(n(-1.0))).unwrap()
}

///|
test "書いたセルが評価で決まった範囲の外なら、計算しない" {
  // (式, 書くセル)
  let cases : Array[(String, String)] = [
    ("SUM(OFFSET(A1,0,0,3,1))", "A4"),
    ("SUM(OFFSET(A1,0,0,3,1))", "Sheet2!A3"),
    // B1 が 0 なので OFFSET の枝を通らない
    ("IF(B1>0,SUM(OFFSET(A1,0,0,3,1)),0)", "A2"),
    ("IFERROR(OFFSET(A1,-1,0),0)", "A2"),
  ]
  for c in cases {
    let (f, at) = c
    let book = book_of([("B1", V(n(0.0))), ("Z1", F(f, Empty))])
    let calc = @calc.Calc::new(book, today=0)
    calc.recalc_all() |> ignore
    stale(book, "Z1")
    let r = set_value(calc, at, n(5.0))
    assert_eq(r.changed, [], msg=f + " " + at)
    assert_eq(value(book, "Z1"), n(-1.0), msg=f + " " + at)
  }
}

///|
test "引数が変わると評価で決まった範囲を覚え直し、古い範囲を忘れる" {
  let book = book_of([
    ("B1", V(n(3.0))),
    ("C1", V(n(1.0))),
    ("Z1", F("SUM(OFFSET(A1,0,0,B1,1))", Empty)),
    ("Y1", F("IF(C1>0,SUM(OFFSET(A1,0,0,2,1)),0)", Empty)),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  // 範囲が A1:A2 に縮むと、A3 を書いても Z1 は計算しない
  set_value(calc, "B1", n(2.0)) |> ignore
  stale(book, "Z1")
  set_value(calc, "A3", n(5.0)) |> ignore
  assert_eq(value(book, "Z1"), n(-1.0))
  // 範囲が A1:A4 に広がると、A4 を書けば計算する
  set_value(calc, "B1", n(4.0)) |> ignore
  assert_eq(value(book, "Z1"), n(5.0))
  set_value(calc, "A4", n(1.0)) |> ignore
  assert_eq(value(book, "Z1"), n(6.0))
  // IF の枝が OFFSET を通らなくなると、範囲を忘れる。通るようになると覚え直す
  set_value(calc, "C1", n(0.0)) |> ignore
  stale(book, "Y1")
  set_value(calc, "A2", n(1.0)) |> ignore
  assert_eq(value(book, "Y1"), n(-1.0))
  set_value(calc, "C1", n(1.0)) |> ignore
  assert_eq(value(book, "Y1"), n(1.0))
  set_value(calc, "A1", n(2.0)) |> ignore
  assert_eq(value(book, "Y1"), n(3.0))
  // 式を書き換えると、前の式の範囲を忘れる
  set_formula(calc, "Z1", "SUM(OFFSET(C1,0,0,3,1))") |> ignore
  stale(book, "Z1")
  set_value(calc, "A2", n(7.0)) |> ignore
  assert_eq(value(book, "Z1"), n(-1.0))
}

///|
test "同じ書き込みで計算し直したセルを、評価で決まった範囲が読む" {
  // 範囲は変わらず、範囲の中の式が変わる
  let book = book_of([
    ("A1", V(n(1.0))),
    ("B2", F("A1*10", Empty)),
    ("Z1", F("SUM(OFFSET(B1,0,0,3,1))", Empty)),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  set_value(calc, "A1", n(2.0)) |> ignore
  assert_eq(value(book, "Z1"), n(20.0))
  // 範囲が広がり、前の範囲（B1:B2）に無い B3 を読むようになる。B3 も同じ書き込みで変わる
  let book = book_of([
    ("A1", V(n(2.0))),
    ("B3", F("A1*10", Empty)),
    ("Z1", F("SUM(OFFSET(B1,0,0,A1,1))", Empty)),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  assert_eq(value(book, "Z1"), n(0.0))
  set_value(calc, "A1", n(3.0)) |> ignore
  assert_eq(value(book, "B3"), n(30.0))
  assert_eq(value(book, "Z1"), n(30.0))
}

///|
test "端を切る参照は、端のセルを空にすると縮んだ範囲で計算し直す" {
  let book = book_of([
    ("A2", V(n(1.0))),
    ("A5", V(n(1.0))),
    ("Z1", F("ROWS(A1:.A10)", Empty)),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  assert_eq(value(book, "Z1"), n(5.0))
  set_value(calc, "A5", Empty) |> ignore
  assert_eq(value(book, "Z1"), n(2.0))
  set_value(calc, "A2", Empty) |> ignore
  assert_eq(value(book, "Z1"), Error(Calc))
}

///|
test "シートで絞った名前 Sheet2!名前 は、そのシートに限った名前を引き、指す先を書けば計算し直す" {
  // 同じ名前の、Sheet1 に限った名前（A1）と Sheet2 に限った名前（A2）
  let book = book_of(
    [
      ("A1", V(n(1.0))),
      ("A2", V(n(2.0))),
      ("Z1", F("Sheet2!率*10", Empty)),
      ("Z2", F("率*10", Empty)),
      ("Z3", F("sheet2!率+Nope!率", Empty)),
    ],
    names=[("率", Some(0), "Sheet1!$A$1"), ("率", Some(1), "Sheet1!$A$2")],
  )
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  assert_eq(value(book, "Z1"), n(20.0))
  assert_eq(value(book, "Z2"), n(10.0))
  // 無いシートで絞った名前は #NAME?
  assert_eq(value(book, "Z3"), @core.Value::Error(Name))
  let r = set_value(calc, "A2", n(5.0))
  assert_eq(value(book, "Z1"), n(50.0))
  assert_true(r.changed.contains(key("Z1")))
  assert_true(!r.changed.contains(key("Z2")))
}
