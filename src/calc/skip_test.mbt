///|
test "評価できない式は値を残して skipped に載せ、下流は保存された値で計算する" {
  let book = book_of([
    ("A1", F("WEBSERVICE(1,B:B,C:C)", n(3.0))),
    ("A2", F("SUM(", n(4.0))),
    ("A3", F("A1+A2", Empty)),
  ])
  let r = @calc.Calc::new(book, today=0).recalc_all()
  assert_eq(value(book, "A1"), n(3.0))
  assert_eq(value(book, "A2"), n(4.0))
  assert_eq(value(book, "A3"), n(7.0))
  assert_eq(r.skipped.length(), 2)
  assert_eq(r.skipped[0], (key("A1"), Unimplemented(["WEBSERVICE"])))
  assert_true(r.skipped[1] is (k, Unparsable(_)) && k == key("A2"))
  assert_eq(r.changed, keys(["A3"]))
  // recalc_all は全部の式を計算し直すはずなので、計算できない式は全部 stale に入る
  assert_eq(r.stale.length(), 2)
  assert_eq(r.stale[0], (key("A1"), Unimplemented(["WEBSERVICE"])))
  assert_true(r.stale[1] is (k, Unparsable(_)) && k == key("A2"))
}

///|
fn stale_keys(r : @calc.Report) -> Array[@calc.CellKey] {
  r.stale.map(e => e.0)
}

///|
test "set_cell の stale は、書いたセルの下流にある計算できない式で、シート、行、列の順" {
  let cells = [
    ("B1", V(n(1.0))),
    // 計算できない式（WEBSERVICE は実装していない）が範囲 B1:B3 を読む
    ("S1", F("WEBSERVICE(1,B1:B3,B1:B3)", n(1.0))),
    // 計算できない式を読む、計算できない式
    ("S2", F("WEBSERVICE(1,S1,S1)", n(1.0))),
    // 計算できない式を読む計算できる式と、それを読む計算できない式
    ("K1", F("S1+1", n(2.0))),
    ("S3", F("WEBSERVICE(1,K1,K1)", n(1.0))),
    // 別のシートから読む
    ("Sheet2!S1", F("WEBSERVICE(1,Sheet1!F1:F2,Sheet1!F1:F2)", n(1.0))),
    // 名前の中の参照を読む
    ("N1", F("WEBSERVICE(1,率,率)", n(1.0))),
    // 順を確かめる 3 つ（H1 を読む）
    ("Sheet2!A1", F("WEBSERVICE(1,Sheet1!H1,Sheet1!H1)", n(1.0))),
    ("D2", F("WEBSERVICE(1,H1,H1)", n(1.0))),
    ("E1", F("WEBSERVICE(1,H1,H1)", n(1.0))),
  ]
  // (書くセル, 期待する stale)
  let cases : Array[(String, Array[String])] = [
    // 範囲の端。下流の計算できない式も、計算できる式を経由した先も入る
    ("B3", ["S1", "S2", "S3"]),
    // 範囲の 1 つ外
    ("B4", []),
    // 同じ番地の別シート
    ("Sheet2!B1", []),
    ("F1", ["Sheet2!S1"]),
    ("G1", ["N1"]),
    // シートが先、次に行、次に列
    ("H1", ["E1", "D2", "Sheet2!A1"]),
  ]
  for c in cases {
    let book = book_of(cells, names=[("率", None, "Sheet1!$G$1")])
    let calc = @calc.Calc::new(book, today=0)
    let r = set_value(calc, c.0, n(5.0))
    assert_eq(
      stale_keys(r),
      keys(c.1),
      msg=c.0 +
        " got=\{stale_keys(r).map(k => k.sheet + "!" + k.at.to_a1()).join(",")}",
    )
  }
}

///|
test "計算できない式の先の計算できる式は、値が変わらないので計算し直さない" {
  // 保存された値の食い違い（K1 は S1+1 なのに -1）で、計算し直したかを見分ける
  let book = book_of([
    ("S1", F("WEBSERVICE(1,B1:B3,B1:B3)", n(1.0))),
    ("K1", F("S1+1", n(-1.0))),
    ("S3", F("WEBSERVICE(1,K1,K1)", n(1.0))),
  ])
  let calc = @calc.Calc::new(book, today=0)
  let r = set_value(calc, "B3", n(5.0))
  assert_eq(value(book, "K1"), n(-1.0))
  assert_eq(r.changed, [])
  assert_eq(stale_keys(r), keys(["S1", "S3"]))
}

///|
test "読む先の分からない計算できない式は、どのセルを書いても stale に入る" {
  // (名前, 式, 期待する stale)
  let cases : Array[(String, String, Array[String])] = [
    ("読めない式", "SUM(", ["A1"]),
    ("揮発性の関数", "WEBSERVICE(TODAY(),B1:B3,B1:B3)", ["A1"]),
    (
      "評価で決まる参照",
      "WEBSERVICE(1,OFFSET(B1,0,0,3,1),B1:B3)",
      ["A1"],
    ),
    (
      "評価で決まる参照を持つ名前",
      "WEBSERVICE(1,伸びる,伸びる)",
      ["A1"],
    ),
    ("普通の参照だけ", "WEBSERVICE(1,B1:B3,B1:B3)", []),
  ]
  for c in cases {
    let book = book_of([("A1", F(c.1, n(1.0)))], names=[
      ("伸びる", None, "OFFSET(Sheet1!$B$1,0,0,3,1)"),
    ])
    let calc = @calc.Calc::new(book, today=0)
    let r = set_value(calc, "Z9", n(5.0))
    assert_eq(stale_keys(r), keys(c.2), msg=c.0)
  }
}

///|
test "書いたセル自体が計算できない式なら、stale に入る" {
  // (書く式, 期待する stale)
  let cases : Array[(String, Array[String])] = [
    ("WEBSERVICE(1,B1,B1)", ["Z1"]),
    ("SUM(", ["Z1"]),
    ("B1+1", []),
  ]
  for c in cases {
    let calc = @calc.Calc::new(book_of([]), today=0)
    assert_eq(stale_keys(set_formula(calc, "Z1", c.0)), keys(c.1), msg=c.0)
  }
}

///|
test "計算できない式を、計算できる式か値で上書きすると、skipped と stale から外れる" {
  // (上書きの名前, 上書きする)
  let cases : Array[(String, (@calc.Calc) -> @calc.Report)] = [
    ("計算できる式", calc => set_formula(calc, "S1", "B1+1")),
    ("値", calc => set_value(calc, "S1", n(3.0))),
  ]
  for c in cases {
    let book = book_of([
      ("S1", F("WEBSERVICE(1,B1,B1)", n(1.0))),
      ("S2", F("WEBSERVICE(1,S1,S1)", n(1.0))),
    ])
    let r = (c.1)(@calc.Calc::new(book, today=0))
    assert_eq(stale_keys(r), keys(["S2"]), msg=c.0)
    assert_false(r.skipped.map(e => e.0).contains(key("S1")), msg=c.0)
  }
}

///|
test "計算できない式を、別のセルを読む式に書き換えると、前に読んでいたセルの下流から外れる" {
  let book = book_of([("S1", F("WEBSERVICE(1,B1,B1)", n(1.0)))])
  let calc = @calc.Calc::new(book, today=0)
  set_formula(calc, "S1", "WEBSERVICE(1,C1,C1)") |> ignore
  assert_eq(stale_keys(set_value(calc, "B1", n(5.0))), [])
  assert_eq(stale_keys(set_value(calc, "C1", n(5.0))), keys(["S1"]))
}

///|
test "式の限りを超える式は、読めない式として値を残し、接頭辞を除いて限りの内なら計算する" {
  // 括弧を 4,000 段重ねた式。限りが無ければ、読むときにスタックが溢れる
  let deep = "(".repeat(4000) + "1" + ")".repeat(4000)
  // 接頭辞を除いて 8,192 文字。接頭辞を数えれば長さの限りを超える
  let text = "a".repeat(8192 - 16)
  let long = "_xlfn.LET(_xlpm.x,\"" + text + "\",LEN(_xlpm.x))"
  let book = book_of([("A1", F(deep, n(7.0))), ("A2", F(long, n(0.0)))])
  let r = @calc.Calc::new(book, today=0).recalc_all()
  assert_eq(value(book, "A1"), n(7.0))
  assert_true(r.skipped is [(k, Unparsable(_))] && k == key("A1"))
  assert_eq(value(book, "A2"), n(text.length().to_double()))
}
