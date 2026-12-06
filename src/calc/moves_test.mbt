///|
/// 乱数の範囲の移動。シートは Sheet1 か Sheet2、元は 6×6 の中の長方形、先は 8×8 の中。
fn random_move(rng : Rng) -> @core.RangeMove {
  let sheet = (k : Int32) => if k == 0 { "Sheet2" } else { "Sheet1" }
  let r0 = rng.next(6)
  let c0 = rng.next(6)
  let r1 = r0 + rng.next(6 - r0)
  let c1 = c0 + rng.next(6 - c0)
  {
    from_sheet: sheet(rng.next(3)),
    from: { start: { row: r0, col: c0, }, end: { row: r1, col: c1, }, },
    to_sheet: sheet(rng.next(3)),
    to: { row: rng.next(8), col: rng.next(8), },
  }
}

///|
test "範囲の移動と書き込みを重ねても、要る式だけの計算は全部の計算し直しと同じ値になる" {
  for seed in 1..<=60 {
    let rng = { state: seed.to_uint64() + 2000UL, }
    let specs = (0).until(72).map(i => (addr(i), row_spec(rng, i))).collect()
    let book = book_of(specs)
    let calc = @calc.Calc::new(book, today=0)
    calc.recalc_all() |> ignore
    for step in 0..<10 {
      let what = if rng.next(2) == 0 {
        let mv = random_move(rng)
        calc.move_range(mv).unwrap() |> ignore
        "move \{mv.from_sheet}!\{mv.from.to_a1()} → \{mv.to_sheet}!\{mv.to.to_a1()}"
      } else {
        let i = rng.next(72)
        match row_spec(rng, i) {
          V(v) => set_value(calc, addr(i), v) |> ignore
          F(f, _) => set_formula(calc, addr(i), f) |> ignore
        }
        "set \{addr(i)}"
      }
      // 移動は読む順を崩すので循環参照ができうる。循環の値の決め方は、差分の計算と全部の計算で違いうるので比べない
      if !calc.circular().is_empty() {
        break
      }
      assert_eq(
        all_values(book),
        fresh_values(book),
        msg="seed=\{seed} step=\{step} \{what}",
      )
    }
  }
}

///|
test "move_range は動いたセルと上書きしたセルを読む式を計算し直し、ほかは残す" {
  // 保存された値（999 など）をわざと違えておき、計算し直さなかったセルは値が残ることで見る
  let book = book_of([
    ("A1", V(n(1.0))),
    ("A2", V(n(2.0))),
    ("C1", V(n(30.0))),
    ("B1", F("A1*10", n(10.0))),
    // 移した先（C1）を読む。上書きされて #REF! になる
    ("D1", F("C1+1", n(31.0))),
    // 列全体を読む。綴りは変わらないが、A 列の中身が動いた
    ("E1", F("SUM(A:A)", n(3.0))),
    ("E2", F("SUM(C:C)", n(999.0))),
    // 動いたセルと関わらない
    ("F1", F("A2*0+5", n(777.0))),
    ("Sheet2!A1", F("Sheet1!A1+0", n(555.0))),
  ])
  let calc = @calc.Calc::new(book, today=0)
  // A1 を C1 へ
  let mv : @core.RangeMove = {
    from_sheet: "Sheet1",
    from: { start: { row: 0, col: 0, }, end: { row: 0, col: 0, }, },
    to_sheet: "Sheet1",
    to: { row: 0, col: 2, },
  }
  let (_, report) = calc.move_range(mv).unwrap()
  // (セル, 値)
  let cases : Array[(String, @core.Value)] = [
    ("A1", Empty),
    ("C1", n(1.0)),
    ("B1", n(10.0)),
    ("D1", Error(Ref)),
    ("E1", n(2.0)),
    ("E2", n(1.0)),
    ("F1", n(777.0)),
    ("Sheet2!A1", n(1.0)),
  ]
  for c in cases {
    assert_eq(value(book, c.0), c.1, msg=c.0)
  }
  let formula = (s : String) => {
    let k = key(s)
    book.sheet(k.sheet).unwrap().get(k.at).unwrap().formula.unwrap().text
  }
  assert_eq(formula("B1"), "C1*10")
  assert_eq(formula("D1"), "#REF!+1")
  assert_eq(formula("Sheet2!A1"), "Sheet1!C1+0")
  assert_eq(report.changed.length(), 2)
}

///|
test "move_range はこぼれる式を動かして、先でこぼし直す" {
  let book = book_of([("A1", V(n(1.0))), ("A2", V(n(2.0))), ("A3", V(n(3.0)))])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  let at = key("C1").at
  calc
  .set_cell(
    "Sheet1",
    at,
    @core.Cell::new(Empty, formula=@core.Formula::spill("$A$1:$A$3*2", at)),
  )
  .unwrap()
  |> ignore
  assert_eq(value(book, "C3"), n(6.0))
  // C1 だけを E1 へ。前にこぼした C2:C3 は空になり、E1:E3 にこぼし直す
  let mv : @core.RangeMove = {
    from_sheet: "Sheet1",
    from: { start: at, end: at, },
    to_sheet: "Sheet1",
    to: key("E1").at,
  }
  calc.move_range(mv).unwrap() |> ignore
  let cases : Array[(String, @core.Value)] = [
    ("C1", Empty),
    ("C2", Empty),
    ("C3", Empty),
    ("E1", n(2.0)),
    ("E3", n(6.0)),
  ]
  for c in cases {
    assert_eq(value(book, c.0), c.1, msg=c.0)
  }
  // こぼれた値のセルだけを動かすのは断る
  let part : @core.RangeMove = {
    ..mv,
    from: { start: key("E2").at, end: key("E2").at, },
    to: key("G1").at,
  }
  assert_true(calc.move_range(part) is Err(Model(SplitsArray(_, _))))
}

///|
/// Sheet1 の中の移動。
fn sheet1_move(from : String, to : String) -> @core.RangeMove {
  {
    from_sheet: "Sheet1",
    from: @core.Range::parse(from).unwrap(),
    to_sheet: "Sheet1",
    to: @core.CellRef::parse(to).unwrap(),
  }
}

///|
test "move_range は、上書きで消えたこぼれる式のこぼした値を空にし、空いたセルに塞がれていた式をこぼし直す" {
  // (D1 の外のセル, 移動, 移動の後に見るセルと値)
  let cases : Array[
    (String, @core.Value, @core.RangeMove, Array[(String, @core.Value)]),
  ] = [
    // A1 を D1 へ: SEQUENCE の持ち主が消えるので、D2:D5 は残さない
    (
      "A1",
      n(7.0),
      sheet1_move("A1", "D1"),
      [("D1", n(7.0)), ("D2", Empty), ("D5", Empty)],
    ),
    // D3 が塞いで #SPILL!。D3 を H3 へ動かすとこぼれる
    (
      "D3",
      n(9.0),
      sheet1_move("D3", "H3"),
      [("D1", n(1.0)), ("D3", n(3.0)), ("H3", n(9.0))],
    ),
  ]
  for c in cases {
    let book = book_of([(c.0, V(c.1))])
    let calc = @calc.Calc::new(book, today=0)
    let at = key("D1").at
    calc
    .set_cell(
      "Sheet1",
      at,
      @core.Cell::new(
        Empty,
        formula=@core.Formula::spill("_xlfn.SEQUENCE(5)", at),
      ),
    )
    .unwrap()
    |> ignore
    calc.move_range(c.2).unwrap() |> ignore
    for w in c.3 {
      assert_eq(value(book, w.0), w.1, msg="\{c.0} \{w.0}")
    }
  }
}

///|
test "move_range は、上書きで #REF! になった名前を読む式を計算し直す" {
  let book = book_of(
    [("A1", V(n(1.0))), ("C1", V(n(30.0))), ("E1", F("nm+0", n(30.0)))],
    names=[("nm", None, "Sheet1!$C$1")],
  )
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  calc.move_range(sheet1_move("A1", "C1")).unwrap() |> ignore
  assert_eq(value(book, "E1"), Error(Ref))
}
