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

///|
test "長い鎖を範囲で読む式があっても、読む先から計算する" {
  // B の上向きの鎖の頭（B20000）を、rank が先の A1 が書いたセルから読む。C1 は鎖の全部を範囲で読む。
  // C1 を鎖より先に計算すると、B1 から再帰で鎖をたどり、js のスタックが溢れる
  let depth = 20000
  let cells = [
    ("D1", V(n(1.0))),
    ("A1", F("D1", Empty)),
    ("B\{depth}", F("A1+1", Empty)),
    ("C1", F("SUM(B1:B\{depth})", Empty)),
  ]
  for i = depth - 1; i >= 1; i = i - 1 {
    cells.push(("B\{i}", F("B\{i + 1}+1", Empty)))
  }
  let book = book_of(cells)
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  set_value(calc, "D1", n(2.0)) |> ignore
  assert_eq(value(book, "B1"), n((depth + 2).to_double()))
  let sum = (depth * (depth + 1) / 2 + 2 * depth).to_double()
  assert_eq(value(book, "C1"), n(sum))
}

///|
test "recalc_missing の stale は、計算できない式のうち保存された値の無いもの" {
  let book = book_of([
    ("A1", F("WEBSERVICE(1,B1,B1)", Empty)),
    ("A2", F("SUM(", Empty)),
    ("A3", F("WEBSERVICE(1,B1,B1)", n(1.0))),
    ("A4", F("WEBSERVICE(TODAY(),B1,B1)", n(1.0))),
    ("A5", F("WEBSERVICE(1,B1,B1)", Error(NA))),
  ])
  let r = @calc.Calc::new(book, today=0).recalc_missing()
  assert_eq(r.stale.map(e => e.0), keys(["A1", "A2"]))
  assert_eq(r.skipped.length(), 5)
}

///|
test "recalc_missing は保存された値を残し、値の無い式だけを計算する" {
  let book = book_of([
    ("A1", V(n(1.0))),
    // 保存された値は、xcel で計算した値（2）と違っても残す
    ("B1", F("A1+1", n(9.0))),
    // 値の無い式は計算する。値の無い式を読む式も、読む先を先に計算する
    ("C1", F("D1*2", Empty)),
    ("D1", F("A1+10", Empty)),
    // 値の無い式の下流でも、保存された値があれば計算し直さない
    ("E1", F("D1+1", n(-1.0))),
    // Excel が揮発性とする関数（INDIRECT、OFFSET）を使う式は、Excel と同じく計算し直す。値が同じなら changed に入らない
    ("F1", F("INDIRECT(\"A1\")", n(1.0))),
    ("G1", F("OFFSET(A1,0,0)+5", n(1.0))),
  ])
  let calc = @calc.Calc::new(book, today=46000)
  let r = calc.recalc_missing()
  assert_eq(r.changed, keys(["C1", "D1", "G1"]))
  let cases = [
    ("B1", n(9.0)),
    ("C1", n(22.0)),
    ("D1", n(11.0)),
    ("E1", n(-1.0)),
    ("F1", n(1.0)),
    ("G1", n(6.0)),
  ]
  for c in cases {
    assert_eq(value(book, c.0), c.1, msg=c.0)
  }
  // 書いたセルの下流は、保存された値の上で計算する
  set_value(calc, "A1", n(2.0)) |> ignore
  assert_eq(value(book, "B1"), n(3.0))
  assert_eq(value(book, "E1"), n(13.0))
}

///|
test "recalc_missing は値の無い配列数式の範囲を埋める" {
  let book = book_of([("A1", V(n(1.0))), ("A2", V(n(2.0)))])
  book
  .setup_writer()
  .set(
    book.sheet("Sheet1").unwrap(),
    key("B1").at,
    array_formula("A1:A2*10", "B1:B2"),
  )
  .unwrap()
  let r = @calc.Calc::new(book, today=0).recalc_missing()
  assert_eq(r.changed, keys(["B1", "B2"]))
  assert_eq(value(book, "B2"), n(20.0))
}

///|
test "recalc_missing は OFFSET の式を計算し直し、その後は範囲の中を書いたときだけ計算する" {
  let book = book_of([
    ("A1", V(n(1.0))),
    ("A2", V(n(2.0))),
    ("Z1", F("SUM(OFFSET(A1,0,0,2,1))", n(-1.0))),
  ])
  let calc = @calc.Calc::new(book, today=0)
  assert_eq(calc.recalc_missing().changed, keys(["Z1"]))
  assert_eq(value(book, "Z1"), n(3.0))
  let r = set_value(calc, "A3", n(5.0))
  assert_eq(r.changed, [])
  set_value(calc, "A2", n(5.0)) |> ignore
  assert_eq(value(book, "Z1"), n(6.0))
}

///|
test "recalc_missing は、Excel が揮発性とする関数を使う式（TODAY、NOW、それを使う名前）とその下流を、保存された値があっても計算し直す" {
  let book = book_of(
    [
      ("A1", F("TODAY()", n(1.0))),
      ("A2", F("NOW()", n(1.0))),
      ("A3", F("今日+1", n(1.0))),
      // 下流
      ("B1", F("A1-45990", n(-1.0))),
      ("B2", F("B1*2", n(-1.0))),
      // 下流の計算できない式は、値が古いまま残るので stale に入る
      ("B3", F("WEBSERVICE(B1)", n(1.0))),
      // 揮発性の関数に関わらない式は残す
      ("C1", F("1+1", n(9.0))),
      // 計算できない式の先の式は、値の変わらない式を読むので計算し直さない
      ("C2", F("B3+1", n(-1.0))),
      // 値の無い式を挟んでも、その先までたどる
      ("D1", F("A1+1", Empty)),
      ("D2", F("D1+1", n(-1.0))),
      // ほかのシートの下流
      ("Sheet2!A1", F("Sheet1!A1+2", n(-1.0))),
    ],
    names=[("今日", None, "TODAY()")],
  )
  let r = @calc.Calc::new(book, today=46000, now=46000.25).recalc_missing()
  assert_eq(
    r.changed,
    keys(["A1", "B1", "D1", "A2", "B2", "D2", "A3", "Sheet2!A1"]),
  )
  assert_eq(r.stale.map(e => e.0), keys(["B3"]))
  let cases = [
    ("A1", n(46000.0)),
    ("A2", n(46000.25)),
    ("A3", n(46001.0)),
    ("B1", n(10.0)),
    ("B2", n(20.0)),
    ("B3", n(1.0)),
    ("C1", n(9.0)),
    ("C2", n(-1.0)),
    ("D1", n(46001.0)),
    ("D2", n(46002.0)),
    ("Sheet2!A1", n(46002.0)),
  ]
  for c in cases {
    assert_eq(value(book, c.0), c.1, msg=c.0)
  }
}

///|
test "needs_recalc_on_open は、値の無い式か、Excel が揮発性とする関数を使いそうな式か名前があれば true" {
  let cases : Array[
    (String, Array[(String, Spec)], Array[(String, Int32?, String)], Bool),
  ] = [
    ("値だけ", [("A1", V(n(1.0)))], [], false),
    ("保存された値のある式", [("A1", F("1+1", n(2.0)))], [], false),
    ("値の無い式", [("A1", F("1+1", Empty))], [], true),
    (
      "保存された値のある TODAY",
      [("A1", F("today()+1", n(2.0)))],
      [],
      true,
    ),
    (
      "名前の中の NOW",
      [("A1", F("x", n(2.0)))],
      [("x", None, "NOW()")],
      true,
    ),
    ("OFFSET", [("A1", F("SUM(OFFSET(B1,0,0))", n(2.0)))], [], true),
    ("INDIRECT", [("A1", F("INDIRECT(\"B1\")", n(2.0)))], [], true),
    ("RAND", [("A1", F("RAND()", n(0.5)))], [], true),
    // INDEX は Excel では揮発性でない
    ("INDEX", [("A1", F("INDEX(B1:B2,1)", n(2.0)))], [], false),
  ]
  for c in cases {
    assert_eq(@calc.needs_recalc_on_open(book_of(c.1, names=c.2)), c.3, msg=c.0)
  }
}

///|
/// 逆引きは列を 64 行ずつの塊に分け、塊の多い範囲は列ごと、列の多い範囲はまとめて持つ。
/// どの持ち方の範囲も、範囲の中のどのセルを書いても下流になり、外を書いても下流にならない。
test "範囲を読む式は、逆引きの持ち方によらず、範囲の中のセルを書けば計算し直す" {
  let cases : Array[(String, String, String)] = [
    // (式, 中のセル, 外のセル)
    ("SUM(B60:B70)", "B64", "B71"), // 塊の境目（64 行目と 65 行目）をまたぐ
    ("SUM(B60:B70)", "B65", "B59"),
    ("SUM(C1:C100000)", "C99999", "D5"), // 長い範囲は列ごと
    ("SUM(C:C)", "C70000", "D5"),
    ("SUM(5:5)", "XFD5", "A6"), // 列の多い範囲はまとめて
    ("SUM((B1,C5:C6))", "C6", "C7"), // 範囲の和の 2 つ目
    ("SUM(B1:D3 C:C)", "C2", "B2"), // 交差は重なりだけを読む
  ]
  for c in cases {
    let (f, inside, outside) = c
    let calc = @calc.Calc::new(book_of([("A1", F(f, Empty))]), today=0)
    calc.recalc_all() |> ignore
    let r = set_value(calc, inside, n(5.0))
    assert_eq(r.changed, keys(["A1"]), msg="\{f} \{inside}")
    let r = set_value(calc, outside, n(7.0))
    assert_eq(r.changed, [], msg="\{f} \{outside}")
  }
}
