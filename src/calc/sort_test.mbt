///|
/// 乱数の行の並べ替え。シートは Sheet1 か Sheet2、範囲は 6×6 の中の長方形、並びは乱数の置換。
fn random_order(rng : Rng) -> @core.RowOrder {
  let sheet = if rng.next(3) == 0 { "Sheet2" } else { "Sheet1" }
  let r0 = rng.next(6)
  let c0 = rng.next(6)
  let r1 = r0 + rng.next(6 - r0)
  let c1 = c0 + rng.next(6 - c0)
  let rows = Array::makei(r1 - r0 + 1, i => r0 + i)
  for i = rows.length() - 1; i > 0; i = i - 1 {
    let j = rng.next(i + 1)
    let t = rows[i]
    rows[i] = rows[j]
    rows[j] = t
  }
  {
    sheet,
    range: { start: { row: r0, col: c0, }, end: { row: r1, col: c1, }, },
    rows,
  }
}

///|
test "並べ替えと書き込みを重ねても、要る式だけの計算は全部の計算し直しと同じ値になる" {
  for seed in 1..<=60 {
    let rng = { state: seed.to_uint64() + 3000UL, }
    let specs = (0).until(72).map(i => (addr(i), row_spec(rng, i))).collect()
    let book = book_of(specs)
    let calc = @calc.Calc::new(book, today=0)
    calc.recalc_all() |> ignore
    for step in 0..<10 {
      let what = if rng.next(2) == 0 {
        let o = random_order(rng)
        calc.sort_rows(o).unwrap() |> ignore
        "sort \{o.sheet}!\{o.range.to_a1()} \{o.rows.map(r => (r + 1).to_string()).join(",")}"
      } else {
        let i = rng.next(72)
        match row_spec(rng, i) {
          V(v) => set_value(calc, addr(i), v) |> ignore
          F(f, _) => set_formula(calc, addr(i), f) |> ignore
        }
        "set \{addr(i)}"
      }
      // 並べ替えは読む順を崩すので循環参照ができうる。循環の値の決め方は、差分の計算と全部の計算で違いうるので比べない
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
test "sort_rows は動いた式と範囲を読む式とその下流を計算し直し、ほかは残す" {
  // 保存された値（999 など）をわざと違えておき、計算し直さなかったセルは値が残ることで見る
  let book = book_of([
    ("A1", V(n(3.0))),
    ("A2", V(n(1.0))),
    ("A3", V(n(2.0))),
    ("B1", F("ROW()", n(1.0))),
    ("B2", F("A2*10", n(10.0))),
    // 範囲の外から範囲を読む。綴りは変わらず、値は入れ替わった中身になる
    ("D1", F("A2", n(1.0))),
    ("D2", F("SUM(A1:A3)", n(6.0))),
    ("D3", F("D1+100", n(101.0))),
    // 範囲と関わらない
    ("E1", F("F1*0+5", n(777.0))),
  ])
  let calc = @calc.Calc::new(book, today=0)
  // A1:B3 を 2、3、1 行目の順に（A の昇順）
  let o : @core.RowOrder = {
    sheet: "Sheet1",
    range: { start: key("A1").at, end: key("B3").at, },
    rows: [1, 2, 0],
  }
  let (_, report) = calc.sort_rows(o).unwrap()
  // (セル, 値)
  let cases : Array[(String, @core.Value)] = [
    ("A1", n(1.0)),
    ("A2", n(2.0)),
    ("A3", n(3.0)),
    ("B1", n(10.0)),
    ("B3", n(3.0)),
    ("D1", n(2.0)),
    ("D2", n(6.0)),
    ("D3", n(102.0)),
    ("E1", n(777.0)),
  ]
  for c in cases {
    assert_eq(value(book, c.0), c.1, msg=c.0)
  }
  let formula = (s : String) => {
    let k = key(s)
    book.sheet(k.sheet).unwrap().get(k.at).unwrap().formula.unwrap().text
  }
  assert_eq(formula("B1"), "A1*10")
  assert_eq(formula("B3"), "ROW()")
  assert_eq(formula("D1"), "A2")
  assert_eq(report.rewritten.length(), 1)
}

///|
test "sort_rows を断るときは、値も式も変えない" {
  let book = book_of([("A1", V(n(1.0))), ("A2", V(n(2.0)))])
  let calc = @calc.Calc::new(book, today=0)
  let at = key("C1").at
  calc
  .set_cell(
    "Sheet1",
    at,
    @core.Cell::new(Empty, formula=@core.Formula::spill("$A$1:$A$2*2", at)),
  )
  .unwrap()
  |> ignore
  let before = all_values(book)
  let o : @core.RowOrder = {
    sheet: "Sheet1",
    range: { start: key("A1").at, end: key("C2").at, },
    rows: [1, 0],
  }
  assert_true(calc.sort_rows(o) is Err(Model(SplitsArray(_, _))))
  assert_eq(all_values(book), before)
  assert_true(calc.sort_rows({ ..o, sheet: "Nope", }) is Err(NoSheet(_)))
}
