///|
/// 再計算が SHEET と SHEETS に、ブックのシートの並びを渡す（Env の sheet_names）。
test "SHEET と SHEETS は、ブックのシートの並びと数を読む" {
  let book = book_of([
    ("A1", F("SHEETS()", Empty)),
    ("A2", F("SHEET(\"sheet2\")", Empty)),
    ("Sheet2!A1", F("SHEET()", Empty)),
    ("Sheet2!A2", F("SHEET(Sheet1!B1)", Empty)),
  ])
  let calc = @calc.Calc::new(book, today=46000)
  calc.recalc_all() |> ignore
  assert_eq(value(book, "A1"), n(2.0))
  assert_eq(value(book, "A2"), n(2.0))
  assert_eq(value(book, "Sheet2!A1"), n(2.0))
  assert_eq(value(book, "Sheet2!A2"), n(1.0))
}

///|
/// 3D 参照の式と、3D 参照を指す名前を通す式のブック。Sheet1〜Sheet4 の A1 は 1、2、3、4。
fn cube_book() -> @core.Workbook {
  book_of(
    [
      ("A1", V(n(1.0))),
      ("Sheet2!A1", V(n(2.0))),
      ("Sheet3!A1", V(n(3.0))),
      ("Sheet4!A1", V(n(4.0))),
      ("B1", F("SUM(Sheet2:Sheet4!A1)", Empty)),
      ("B2", F("SUM(Sheet4:Sheet2!A1)", Empty)),
      ("B3", F("SUM(My3D)", Empty)),
      ("B4", F("SUM(Sheet1!A1)", Empty)),
      ("B5", F("SUM(Sheet4:Sheet4!A1)", Empty)),
    ],
    names=[("My3D", None, "Sheet2:Sheet4!A1")],
    sheets=["Sheet1", "Sheet2", "Sheet3", "Sheet4"],
  )
}

///|
test "3D 参照の式は、間か端のシートのセルを書けば計算し直し、並びの外のシートでは計算し直さない" {
  let book = cube_book()
  let calc = @calc.Calc::new(book, today=46000)
  calc.recalc_all() |> ignore
  for k in ["B1", "B2", "B3"] {
    assert_eq(value(book, k), n(9.0), msg=k)
  }
  // (書くセル, 計算し直す式)
  let cases = [
    ("Sheet3!A1", ["B1", "B2", "B3"]),
    ("Sheet4!A1", ["B1", "B2", "B3", "B5"]),
    ("A1", ["B4"]),
  ]
  for c in cases {
    let r = set_value(calc, c.0, n(100.0))
    assert_eq(r.changed, keys(c.1), msg=c.0)
  }
  assert_eq(value(book, "B1"), n(202.0))
}

///|
test "sheet_readers は、シートを間か端に含む 3D 参照の式（名前を通すものも）を返し、含まない式を返さない" {
  let book = cube_book()
  let calc = @calc.Calc::new(book, today=46000)
  assert_eq(calc.sheet_readers("sheet3"), keys(["B1", "B2", "B3"]))
  assert_eq(calc.sheet_readers("Sheet4"), keys(["B1", "B2", "B3", "B5"]))
  assert_eq(calc.sheet_readers("Nope"), [])
}

///|
/// Calc::apply のシートの編集は、式を書き換え、消したシートを読む式（#REF! にした式、3D 参照、名前の定義を通す式）と
/// その下流だけを計算し直す。名前の変更は値を変えない。
test "Calc::apply のシートの編集は、消したシートを読む式とその下流を計算し直す" {
  let cells : Array[(String, Spec)] = [
    ("Zeta!A1", V(n(1.0))),
    ("Alpha!A1", F("Zeta!A1*10", Empty)),
    ("B!A1", V(n(5.0))),
    ("C!A1", V(n(7.0))),
    ("Zeta!D1", F("SUM(Alpha:C!A1)", Empty)),
    ("Alpha!B1", F("top+1", Empty)),
    ("Alpha!B2", F("twice", Empty)),
    ("Alpha!B3", F("SUM(B!A1:A3)", Empty)),
    ("Alpha!A2", F("A1+Zeta!A1", Empty)),
  ]
  let names = [("top", None, "Zeta!$A$1"), ("twice", None, "top*2")]
  let sheets = ["Zeta", "Alpha", "B", "C"]
  let r : @core.Value = Error(Ref)
  // (シートの編集, 見るセル, そのセルの値, その行の編集すべての Report.changed の数の和)。Zeta!D1 は Alpha、B、C の
  // A1 の和。changed は値の変わったセルの数で、Zeta の削除では Alpha!A1、A2、B1、B2（A2 は A1 と Zeta!A1 の両方を読む）
  let cases : Array[
    (Array[@core.SheetEdit], Array[(String, @core.Value)], Int32),
  ] = [
    (
      [Rename(from="zeta", to="Zed")],
      [
        ("Alpha!A1", n(10.0)),
        ("Alpha!A2", n(11.0)),
        ("Alpha!B2", n(2.0)),
        ("Zed!D1", n(22.0)),
      ],
      0,
    ),
    (
      [Delete(name="Zeta")],
      [
        ("Alpha!A1", r),
        ("Alpha!A2", r),
        ("Alpha!B1", r),
        ("Alpha!B2", r),
        ("Alpha!B3", n(5.0)),
      ],
      4,
    ),
    ([Delete(name="B")], [("Alpha!B3", r), ("Zeta!D1", n(17.0))], 2),
    // 消した後に同じ名前で足したシートは、#REF! にした式に戻らず、3D 参照の並びの外（末尾）に入る
    (
      [Rename(from="B", to="Bee"), Delete(name="Bee"), Add(name="B")],
      [("Alpha!B3", r), ("Zeta!D1", n(17.0))],
      2,
    ),
  ]
  for i, c in cases {
    let (edits, expected, changed) = c
    let book = book_of(cells, names~, sheets~)
    let calc = @calc.Calc::new(book, today=0)
    calc.recalc_all() |> ignore
    let mut counted = 0
    for e in edits {
      counted += calc.apply(Sheet(e)).unwrap().0.changed.length()
    }
    assert_eq(counted, changed, msg="\{i}")
    for x in expected {
      assert_eq(value(book, x.0), x.1, msg="\{i} \{x.0}")
    }
  }
}

///|
test "Calc::apply のシートの並べ替えは、並びの変わる 3D 参照の式とその下流だけを計算し直す" {
  // (名前, 移すシート, 元の位置, 先の位置, B1 の値, B1 の綴り, 計算し直して値の変わる式)
  let cases : Array[
    (String, String, Int32, Int32, Double, String, Array[String]),
  ] = [
    (
      "間のシートを並びの外へ出す",
      "Sheet3",
      2,
      0,
      6.0,
      "SUM(Sheet2:Sheet4!A1)",
      ["B1", "B2", "B3"],
    ),
    (
      "外のシートを間へ入れる",
      "Sheet1",
      0,
      2,
      10.0,
      "SUM(Sheet2:Sheet4!A1)",
      ["B1", "B2", "B3"],
    ),
    (
      "端の順を変えずに端を動かす",
      "Sheet2",
      1,
      0,
      10.0,
      "SUM(Sheet2:Sheet4!A1)",
      ["B1", "B2", "B3"],
    ),
    // 端を入れ替えると、動かした端を隣のシートに替える（Microsoft の 3-D 参照の文書の Move an endpoint の節）
    (
      "端をもう一方の端の向こうへ動かす",
      "Sheet4",
      3,
      1,
      5.0,
      "SUM(Sheet2:Sheet3!A1)",
      ["B1"],
    ),
  ]
  for c in cases {
    let (what, name, from, to, b1, text, changed) = c
    let book = cube_book()
    let calc = @calc.Calc::new(book, today=46000)
    calc.recalc_all() |> ignore
    let (r, _) = calc.apply(Sheet(Move(name~, from~, to~))).unwrap()
    assert_eq(value(book, "B1"), n(b1), msg=what)
    assert_eq(formula_text(book, "B1"), Some(text), msg=what)
    // 3D 参照を読まない B4 は計算し直さない
    let got = r.changed.filter(k => changed.map(key).contains(k))
    assert_eq(got.length(), changed.length(), msg=what)
    assert_true(!r.changed.contains(key("B4")), msg=what)
  }
}

///|
test "Calc::apply のシートの並べ替えの後は、今の並びで依存を作り直し、逆の並べ替えで値が戻る" {
  let book = cube_book()
  let calc = @calc.Calc::new(book, today=46000)
  calc.recalc_all() |> ignore
  // Sheet3 を並びの外へ出す。出したシートを書いても B1 は計算し直さず、残ったシートを書けば計算し直す
  calc.apply(Sheet(Move(name="Sheet3", from=2, to=0))).unwrap() |> ignore
  assert_eq(value(book, "B1"), n(6.0))
  assert_true(
    !set_value(calc, "Sheet3!A1", n(30.0)).changed.contains(key("B1")),
  )
  assert_true(set_value(calc, "Sheet2!A1", n(20.0)).changed.contains(key("B1")))
  assert_eq(value(book, "B1"), n(24.0))
  // 元の位置へ戻すと、Sheet3 がまた並びに入る
  calc.apply(Sheet(Move(name="Sheet3", from=0, to=2))).unwrap() |> ignore
  assert_eq(value(book, "B1"), n(54.0))
}

///|
test "Calc::apply のシートの並べ替えは、SHEET と SHEETS の式を計算し直す" {
  let book = book_of(
    [
      ("A2", F("SHEET(\"sheet3\")", Empty)),
      ("Sheet3!A1", F("SHEET()", Empty)),
      ("A3", F("SHEETS(Sheet1:Sheet2!A1)", Empty)),
      ("A4", F("1+1", Empty)),
    ],
    sheets=["Sheet1", "Sheet2", "Sheet3"],
  )
  let calc = @calc.Calc::new(book, today=46000)
  calc.recalc_all() |> ignore
  assert_eq(value(book, "A2"), n(3.0))
  assert_eq(value(book, "A3"), n(2.0))
  let (r, _) = calc.apply(Sheet(Move(name="Sheet3", from=2, to=1))).unwrap()
  assert_eq(value(book, "A2"), n(2.0))
  assert_eq(value(book, "Sheet3!A1"), n(2.0))
  // Sheet3 が Sheet1 と Sheet2 の間に入ったので、3D 参照の並びは 3 枚
  assert_eq(value(book, "A3"), n(3.0))
  assert_true(!r.changed.contains(key("A4")))
}

///|
test "Calc::apply のシートの並べ替えは、並びの外の位置を断り、ブックを変えない" {
  for to in [-1, 4, 100] {
    let book = cube_book()
    let calc = @calc.Calc::new(book, today=46000)
    calc.recalc_all() |> ignore
    assert_true(
      calc.apply(Sheet(Move(name="Sheet2", from=1, to~)))
      is Err(Model(SheetPositionOutOfRange(_))),
      msg="\{to}",
    )
    assert_eq(book.sheets().map(s => s.name()), [
      "Sheet1", "Sheet2", "Sheet3", "Sheet4",
    ])
  }
}

///|
test "Calc::apply のシートの並べ替えは、3D 参照の端を入れ替えたときだけ綴りを書き換えたと報告する" {
  // (移すシート, 元の位置, 先の位置, 書き換えたか)
  let cases : Array[(String, Int32, Int32, Bool)] = [
    ("Sheet3", 2, 0, false),
    ("Sheet1", 0, 3, false),
    ("Sheet4", 3, 1, true),
  ]
  for c in cases {
    let (name, from, to, want) = c
    let book = cube_book()
    let calc = @calc.Calc::new(book, today=46000)
    calc.recalc_all() |> ignore
    let (_, done) = calc.apply(Sheet(Move(name~, from~, to~))).unwrap()
    assert_eq(done.report.rewrote, want, msg="\{name} \{from}->\{to}")
  }
}

///|
test "Calc::apply のシートの追加と削除は、SHEET と SHEETS の式を計算し直す" {
  let book = book_of(
    [
      ("A1", F("SHEETS()", Empty)),
      ("A2", F("SHEET(\"sheet3\")", Empty)),
      ("Sheet3!A1", F("SHEET()", Empty)),
      ("A3", F("1+1", Empty)),
      ("A4", F("SHEET(\"Sheet4\")", Empty)),
    ],
    sheets=["Sheet1", "Sheet2", "Sheet3"],
  )
  let calc = @calc.Calc::new(book, today=46000)
  calc.recalc_all() |> ignore
  assert_eq(value(book, "A1"), n(3.0))
  assert_true(value(book, "A4") is Error(_))
  let (r, _) = calc.apply(Sheet(Add(name="Sheet4"))).unwrap()
  assert_eq(value(book, "A1"), n(4.0))
  // 足したシートを文字で指す SHEET も、#N/A から番号になる
  assert_eq(value(book, "A4"), n(4.0))
  assert_true(!r.changed.contains(key("A3")))
  let (r, _) = calc.apply(Sheet(Delete(name="Sheet2"))).unwrap()
  assert_true(!r.changed.contains(key("A3")))
  assert_eq(value(book, "A1"), n(3.0))
  assert_eq(value(book, "A2"), n(2.0))
  assert_eq(value(book, "Sheet3!A1"), n(2.0))
}
