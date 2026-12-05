///|
test "recalc_all は全部の式を計算し、値の変わった式だけを changed に載せる" {
  let book = book_of([
    ("A1", V(n(1.0))),
    ("B1", F("A1+1", n(0.0))),
    ("C1", F("A1*1", n(1.0))),
    ("D1", F("1/0", n(0.0))),
    ("Sheet2!A1", F("Sheet1!B1*10", n(0.0))),
  ])
  let calc = @calc.Calc::new(book, today=46000)
  // new だけでは計算しない
  assert_eq(value(book, "B1"), n(0.0))
  let r = calc.recalc_all()
  assert_eq(r.changed, keys(["B1", "D1", "Sheet2!A1"]))
  assert_eq(r.circular, [])
  assert_eq(r.skipped, [])
  let cases = [
    ("A1", n(1.0)),
    ("B1", n(2.0)),
    ("C1", n(1.0)),
    ("D1", @core.Value::Error(Div0)),
    ("Sheet2!A1", n(20.0)),
  ]
  for c in cases {
    assert_eq(value(book, c.0), c.1, msg=c.0)
  }
  // 揮発性の関数が無ければ、2 回目は何も変わらない
  assert_eq(calc.recalc_all().changed, [])
}

///|
test "依存の順に計算する（式の並び順に依らない）" {
  let cases : Array[(Array[(String, Spec)], String, @core.Value)] = [
    (
      [
        ("C1", F("B1+1", Empty)),
        ("B1", F("A1+1", Empty)),
        ("A1", F("1", Empty)),
      ],
      "C1",
      n(3.0),
    ),
    (
      [
        ("D1", F("B1+C1", Empty)),
        ("B1", F("A1", Empty)),
        ("C1", F("A1*2", Empty)),
        ("A1", V(n(5.0))),
      ],
      "D1",
      n(15.0),
    ),
    // 下の行を先に読む式
    (
      [("A1", F("A3+1", Empty)), ("A2", V(n(1.0))), ("A3", F("A2*2", Empty))],
      "A1",
      n(3.0),
    ),
  ]
  for c in cases {
    let book = book_of(c.0)
    @calc.Calc::new(book, today=0).recalc_all() |> ignore
    assert_eq(value(book, c.1), c.2)
  }
}

///|
test "TODAY は呼ぶ側の日付を使う" {
  let book = book_of([("A1", F("TODAY()", Empty))])
  @calc.Calc::new(book, today=46000).recalc_all() |> ignore
  assert_eq(value(book, "A1"), n(46000.0))
}

///|
test "長い鎖も計算できる" {
  // 20,000 段の鎖。行の順に計算すると読む先がまだ計算されていない、上の行が下の行を読む向きも置く
  // （js はスタックが浅く、再帰でたどると数千段で溢れた）
  let depth = 20000
  // (鎖の向き, 鎖の根のセル, 末端のセル)
  let cases = [
    ("下向き", "A1", "A\{depth}"),
    ("上向き", "A\{depth}", "A1"),
  ]
  for c in cases {
    let (name, root, tail) = c
    let cells = [(root, V(n(1.0)))]
    for i = 2; i <= depth; i = i + 1 {
      let (at, prev) = if name == "下向き" {
        ("A\{i}", "A\{i - 1}")
      } else {
        ("A\{depth - i + 1}", "A\{depth - i + 2}")
      }
      cells.push((at, F(prev + "+1", Empty)))
    }
    let book = book_of(cells)
    let calc = @calc.Calc::new(book, today=0)
    calc.recalc_all() |> ignore
    assert_eq(value(book, tail), n(depth.to_double()), msg=name)
    let r = set_value(calc, root, n(2.0))
    assert_eq(r.changed.length(), depth - 1, msg=name)
    assert_eq(value(book, tail), n((depth + 1).to_double()), msg=name)
  }
}
