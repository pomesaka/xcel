///|
test "定義された名前は大文字小文字を区別せず、シートに限った名前を先に使う" {
  // (名前の一覧, 式のあるセル, 式, 期待)
  let cases : Array[
    (Array[(String, Int32?, String)], String, String, @core.Value),
  ] = [
    ([("Rate", None, "2")], "A1", "rate*10", n(20.0)),
    ([("Rate", None, "2")], "A1", "RATE*10", n(20.0)),
    ([("率", None, "1"), ("率", Some(0), "2")], "A1", "率", n(2.0)),
    ([("率", None, "1"), ("率", Some(0), "2")], "Sheet2!A1", "率", n(1.0)),
    ([("率", Some(1), "2")], "A1", "率", Error(Name)),
    ([("率", Some(1), "2")], "Sheet2!A1", "率", n(2.0)),
  ]
  for c in cases {
    let (names, at, f, want) = c
    let book = book_of([(at, F(f, Empty))], names~)
    @calc.Calc::new(book, today=0).recalc_all() |> ignore
    assert_eq(value(book, at), want, msg=f + " @" + at)
  }
}

///|
test "LET の名前は定義された名前の依存にならず、値の式が読むセルを書けば計算し直す" {
  // x は B1 を読む定義された名前。LET の x はそれを隠すので、B1 を書いても A2 は計算し直さない
  let book = book_of([("A1", V(n(2.0))), ("B1", V(n(5.0)))], names=[
    ("x", None, "Sheet1!$B$1"),
  ])
  let calc = @calc.Calc::new(book, today=0)
  set_formula(calc, "A2", "LET(x,A1,y,x*10,y+x)") |> ignore
  set_formula(calc, "A3", "LET(a,1,a)+x") |> ignore
  assert_eq(value(book, "A2"), n(22.0))
  assert_eq(value(book, "A3"), n(6.0))
  let r = set_value(calc, "A1", n(3.0))
  assert_eq(value(book, "A2"), n(33.0))
  assert_eq(r.changed, keys(["A2"]))
  let r = set_value(calc, "B1", n(7.0))
  assert_eq(value(book, "A3"), n(8.0))
  assert_eq(r.changed, keys(["A3"]))
}

///|
test "名前の LAMBDA を呼ぶ式は計算し、本体が読むセルを書けば計算し直す。名前の式が読めないか未実装の関数を使えば計算しない" {
  let book = book_of(
    [
      ("A1", V(n(104.0))),
      ("B1", V(n(5.0))),
      ("C1", F("TOCELSIUS(A1)", n(0.0))),
      ("C2", F("ADDB(1)", n(0.0))),
      ("C3", F("BROKEN(1)", n(7.0))),
      ("C4", F("WEB(1)", n(8.0))),
      ("C5", F("LET(f,LAMBDA(x,x*2),f(A1))", n(0.0))),
      // 値として使う名前の中の実装していない関数も数える
      ("C6", F("W&\"\"", n(9.0))),
    ],
    names=[
      ("TOCELSIUS", None, "_xlfn.LAMBDA(_xlpm.temp,(5/9)*(_xlpm.Temp-32))"),
      ("ADDB", None, "LAMBDA(x,x+Sheet1!$B$1)"),
      ("BROKEN", None, "LAMBDA(x,"),
      ("WEB", None, "LAMBDA(x,WEBSERVICE(x))"),
      ("W", None, "WEBSERVICE(\"x\")"),
    ],
  )
  let calc = @calc.Calc::new(book, today=0)
  let r = calc.recalc_all()
  assert_eq(value(book, "C1"), n(40.0))
  assert_eq(value(book, "C2"), n(6.0))
  assert_eq(value(book, "C5"), n(208.0))
  // 読めない名前は呼ぶ名前のまま、名前の中の未実装の関数はその名前で知らせ、保存された値を残す
  assert_eq(r.skipped, [
    (key("C3"), UnreadableName(["BROKEN"])),
    (key("C4"), Unimplemented(["WEBSERVICE"])),
    (key("C6"), Unimplemented(["WEBSERVICE"])),
  ])
  assert_eq(value(book, "C3"), n(7.0))
  // 本体が読むセルを書けば、名前を呼ぶ式も計算し直す
  let r = set_value(calc, "B1", n(10.0))
  assert_eq(value(book, "C2"), n(11.0))
  assert_eq(r.changed, keys(["C2"]))
  let r = set_value(calc, "A1", n(32.0))
  assert_eq(value(book, "C1"), n(0.0))
  assert_eq(r.changed, keys(["C1", "C5"]))
}

///|
test "括弧の無い和の名前（印刷範囲）は範囲の和として計算し、中のセルを書けば計算し直す" {
  let book = book_of(
    [
      ("A1", V(n(3.0))),
      ("B2", V(n(4.0))),
      ("D1", V(n(5.0))),
      ("C1", F("SUM(_xlnm.Print_Area)", n(0.0))),
      ("C2", F("AREAS(_xlnm.Print_Area)", n(0.0))),
    ],
    names=[("_xlnm.Print_Area", Some(0), "Sheet1!$A$1:$B$2,Sheet1!$D$1")],
  )
  let calc = @calc.Calc::new(book, today=0)
  let r = calc.recalc_all()
  assert_eq(r.skipped, [])
  assert_eq(value(book, "C1"), n(12.0))
  assert_eq(value(book, "C2"), n(2.0))
  let r = set_value(calc, "D1", n(10.0))
  assert_eq(value(book, "C1"), n(17.0))
  assert_true(r.changed.contains(key("C1")))
  // 名前の外のセルを書いても、計算し直さず、古いとも見ない
  let r = set_value(calc, "Z9", n(1.0))
  assert_eq(r.changed, [])
  assert_eq(r.stale, [])
}

///|
/// 読めない名前は、使わない式の計算を止めず、使う式だけが計算しない式になる。
test "読めない名前は、それを使う式だけを計算しない" {
  let book = book_of(
    [
      ("A1", V(n(3.0))),
      ("B1", F("Rate*A1", n(0.0))),
      ("C1", F("ROWS(Cross)", n(7.0))),
      ("D1", F("A1+1", n(0.0))),
    ],
    names=[("Cross", Some(0), "Sheet1!$A$1:$B$2 {1}"), ("Rate", None, "2")],
  )
  let calc = @calc.Calc::new(book, today=0)
  let r = calc.recalc_all()
  assert_eq(value(book, "B1"), n(6.0))
  assert_eq(value(book, "D1"), n(4.0))
  assert_eq(value(book, "C1"), n(7.0))
  assert_eq(r.skipped.map(s => s.0), [key("C1")])
  let r = set_value(calc, "A1", n(5.0))
  assert_eq(value(book, "B1"), n(10.0))
  assert_eq(value(book, "C1"), n(7.0))
  assert_eq(r.changed, keys(["B1", "D1"]))
  // 名前の中の参照が分からないので、どのセルを書いても C1 は古いかもしれない（保存で Excel に計算し直させる）
  assert_eq(r.stale.map(s => s.0), [key("C1")])
  let r = set_value(calc, "Z9", n(1.0))
  assert_eq(r.stale.map(s => s.0), [key("C1")])
}

///|
test "括弧の無い和の名前があっても、行の編集と範囲の移動は通り、和の中の範囲をそれぞれ書き換える" {
  let names = [("_xlnm.Print_Area", Some(0), "Sheet1!$A$1:$B$2,Sheet1!$D$1")]
  let cells = [
    ("A1", V(n(3.0))),
    ("B2", V(n(4.0))),
    ("D1", V(n(5.0))),
    ("F1", F("SUM(_xlnm.Print_Area)", n(0.0))),
  ]
  let formula = (book : @core.Workbook) => book.defined_names()[0].formula
  // 行の挿入: 和の中の範囲がどれも下へずれ、値は同じ
  let book = book_of(cells, names~)
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  calc
  .edit_lines("Sheet1", Insert(axis=Rows, at=0, count=1, across=Whole))
  .unwrap()
  |> ignore
  assert_eq(formula(book), "Sheet1!$A$2:$B$3,Sheet1!$D$2")
  assert_eq(value(book, "F2"), n(12.0))
  // 別のシートの編集は、名前を変えない
  calc
  .edit_lines("Sheet2", Insert(axis=Rows, at=0, count=1, across=Whole))
  .unwrap()
  |> ignore
  assert_eq(formula(book), "Sheet1!$A$2:$B$3,Sheet1!$D$2")
  // 列の削除で和の 1 つが全部消えれば、その要素だけが #REF!
  calc
  .edit_lines("Sheet1", Delete(axis=Cols, at=3, count=1, across=Whole))
  .unwrap()
  |> ignore
  assert_eq(formula(book), "Sheet1!$A$2:$B$3,#REF!")
  // 範囲の移動: D1 を G5 へ動かすと、和の中の D1 だけが動く
  let book = book_of(cells, names~)
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  calc
  .move_range({
    from_sheet: "Sheet1",
    from: { start: { row: 0, col: 3, }, end: { row: 0, col: 3, }, },
    to_sheet: "Sheet1",
    to: { row: 4, col: 6, },
  })
  .unwrap()
  |> ignore
  assert_eq(formula(book), "Sheet1!$A$1:$B$2,Sheet1!$G$5")
  assert_eq(value(book, "F1"), n(12.0))
}

///|
/// 名前の中の参照が書き換わっても、名前を使う式の綴りは変わらない。消えたセルや上書きされたセルを読んでいた式も
/// 計算し直す（保存された値 999 が残らない）。
test "行の編集と範囲の移動で名前の綴りが変われば、その名前を（ほかの名前を通しても）使う式を計算し直す" {
  let del_d : @core.LineEdit = Delete(axis=Cols, at=3, count=1, across=Whole)
  // (説明, 名前の一覧, 編集, 編集の後に見るセル, 期待)
  let cases : Array[
    (
      String,
      Array[(String, Int32?, String)],
      (@calc.Calc) -> Unit,
      String,
      @core.Value,
    ),
  ] = [
    (
      "名前の範囲の列を消す",
      [("N", None, "Sheet1!$D$1")],
      calc => calc.edit_lines("Sheet1", del_d).unwrap() |> ignore,
      "E1",
      Error(Ref),
    ),
    (
      "括弧の無い和の名前",
      [("N", Some(0), "Sheet1!$A$1:$B$2,Sheet1!$D$1")],
      calc => calc.edit_lines("Sheet1", del_d).unwrap() |> ignore,
      "E1",
      Error(Ref),
    ),
    (
      "ほかの名前を通して使う",
      [("M", None, "Sheet1!$D$1"), ("N", None, "M*2")],
      calc => calc.edit_lines("Sheet1", del_d).unwrap() |> ignore,
      "E1",
      Error(Ref),
    ),
    (
      "名前で呼ぶ LAMBDA の中の参照",
      [("ADDD", None, "_xlfn.LAMBDA(_xlpm.x,Sheet1!$D$1+_xlpm.x)")],
      calc => calc.edit_lines("Sheet1", del_d).unwrap() |> ignore,
      "E1",
      Error(Ref),
    ),
    (
      "名前の範囲の一部の列を消す（範囲が縮む）",
      [("N", None, "Sheet1!$A$1:$D$1")],
      calc => calc.edit_lines("Sheet1", del_d).unwrap() |> ignore,
      "E1",
      n(3.0),
    ),
    (
      "名前の指すセルを上書きする移動",
      [("N", None, "Sheet1!$D$1")],
      calc => {
        calc
        .move_range({
          from_sheet: "Sheet1",
          from: { start: { row: 0, col: 0, }, end: { row: 0, col: 0, }, },
          to_sheet: "Sheet1",
          to: { row: 0, col: 3, },
        })
        .unwrap()
        |> ignore
      },
      "F1",
      Error(Ref),
    ),
  ]
  for c in cases {
    let uses = if c.1[0].0 == "ADDD" { "ADDD(0)" } else { "SUM(N)" }
    let book = book_of(
      [
        ("A1", V(n(3.0))),
        ("A2", V(n(4.0))),
        ("D1", V(n(5.0))),
        ("F1", F(uses, n(999.0))),
      ],
      names=c.1,
    )
    let calc = @calc.Calc::new(book, today=0)
    calc.recalc_all() |> ignore
    (c.2)(calc)
    assert_eq(value(book, c.3), c.4, msg=c.0)
  }
}

///|
test "交差の名前を計算し、重なりのセルを書けば計算し直し、重なりの外を書いても計算し直さない" {
  let book = book_of(
    [("A1", V(n(3.0))), ("C1", F("ROWS(Cross)+SUM(Cross)", n(0.0)))],
    names=[("Cross", None, "Sheet1!$A$1:$B$2 Sheet1!$A$1")],
  )
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  assert_eq(value(book, "C1"), n(4.0))
  let r = set_value(calc, "A1", n(5.0))
  assert_eq(r.changed, keys(["C1"]))
  assert_eq(value(book, "C1"), n(6.0))
  let r = set_value(calc, "B2", n(9.0))
  assert_eq(r.changed, [])
}
