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
  let (_, report, _) = calc.move_range(mv).unwrap()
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

///|
test "乱数の移動を元に戻すと、名前と式が移動の前と同じで、続く書き込みも全部の計算し直しと同じ値になる" {
  let mut applied = 0
  for seed in 1..<=60 {
    let rng = { state: seed.to_uint64() + 9000UL, }
    let specs = (0).until(72).map(i => (addr(i), row_spec(rng, i))).collect()
    let book = book_of(specs, names=[
      ("top", None, "Sheet1!$A$1:$B$2"),
      ("one", None, "Sheet1!$C$3"),
    ])
    book
    .setup_writer()
    .set(
      book.sheet("Sheet2").unwrap(),
      key("F6").at,
      @core.Cell::new(Empty, formula=@core.Formula::normal("SUM(top)+one")),
    )
    .unwrap()
    let calc = @calc.Calc::new(book, today=0)
    calc.recalc_all() |> ignore
    let names = book.defined_names()
    let formulas = () => {
      all_cells(book).filter_map(c => c.2.formula.map(f => (c.0, c.1, f)))
    }
    let before = formulas()
    let mv = random_move(rng)
    let what = "seed=\{seed} \{mv.from_sheet}!\{mv.from.to_a1()} → \{mv.to_sheet}!\{mv.to.to_a1()}"
    guard calc.move_range(mv) is Ok((_, report, moved)) else { continue }
    applied += 1
    let (_, _, skipped) = calc.undo_move(moved).unwrap()
    assert_eq(skipped, [], msg=what)
    assert_eq(book.defined_names(), names, msg=what)
    // 上書きしたセルと、移動が綴りを変えた普通の式は、サーバーが restore で戻す。ほかの式は移動の前と同じ
    let by_server = (c : (String, String, @core.Formula)) => {
      let at = key(c.0 + "!" + c.1).at
      mv.overwritten(c.0, at) ||
      report.rewritten
      .iter()
      .any(r => r.before_sheet == c.0 && r.before_at == at)
    }
    assert_eq(
      formulas().filter(c => !by_server(c)),
      before.filter(c => !by_server(c)),
      msg=what,
    )
    if !calc.circular().is_empty() {
      continue
    }
    assert_eq(all_values(book), fresh_values(book), msg=what)
    for _ in 0..<3 {
      let i = rng.next(72)
      match row_spec(rng, i) {
        V(v) => set_value(calc, addr(i), v) |> ignore
        F(f, _) => set_formula(calc, addr(i), f) |> ignore
      }
      if !calc.circular().is_empty() {
        break
      }
      assert_eq(
        all_values(book),
        fresh_values(book),
        msg="\{what} set \{addr(i)}",
      )
    }
  }
  assert_true(applied > 30, msg="当たった移動 \{applied}")
}

///|
/// 移動の元に戻すの土台。A1=1、A2=2、C1=30。名前 nm は A1:A2、r は C1。E5=SUM(nm)、E6=r+0。
/// G1:G2 は配列数式 =A1:A2*1、H1 の条件付き書式と入力規則の式は A1:A2 を読む。
fn undo_move_calc_book() -> @core.Workbook {
  let book = book_of(
    [
      ("A1", V(n(1.0))),
      ("A2", V(n(2.0))),
      ("C1", V(n(30.0))),
      ("E5", F("SUM(nm)", n(3.0))),
      ("E6", F("r+0", n(30.0))),
    ],
    names=[("nm", None, "Sheet1!$A$1:$A$2"), ("r", None, "Sheet1!$C$1")],
  )
  let s = book.sheet("Sheet1").unwrap()
  let g1 = key("G1").at
  book
  .setup_writer()
  .set(
    s,
    g1,
    @core.Cell::new(n(1.0), formula={
      text: "A1:A2*1",
      kind: Array(@core.Range::parse("G1:G2").unwrap()),
    }),
  )
  .unwrap()
  book.setup_writer().set(s, key("G2").at, @core.Cell::new(n(2.0))).unwrap()
  let h1 = @core.Range::parse("H1").unwrap()
  s
  .add_conditional_format({
    ranges: [h1],
    rules: [
      {
        kind: Expression("SUM($A$1:$A$2)>0"),
        priority: 1,
        stop_if_true: false,
        dxf: None,
      },
    ],
  })
  .unwrap()
  s
  .add_validation({
    ranges: [h1],
    kind: Custom("SUM($A$1:$A$2)>0"),
    allow_blank: true,
    show_dropdown: false,
    error_style: Stop,
    show_prompt: false,
    show_error: false,
    prompt: None,
    error: None,
  })
  .unwrap()
  book
}

///|
test "undo_move は、#REF! にした名前と伸びた参照を、名前、規則、配列数式で元の綴りに戻し、読む式を計算し直す" {
  let book = undo_move_calc_book()
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  let s = book.sheet("Sheet1").unwrap()
  let texts = () => {
    (
      book.defined_names().map(d => d.formula),
      s.get(key("G1").at).bind(c => c.formula).map(f => f.text),
      s.conditional_formats().map(c => c.rules[0].kind),
      s.validations().map(v => v.kind),
    )
  }
  let before = texts()
  // A1 を C1 へ: A1:A2 の端の A1 が動いて A1:C2 に伸び、上書きした C1 を指す r は #REF!
  let (_, _, moved) = calc.move_range(sheet1_move("A1", "C1")).unwrap()
  assert_eq(book.defined_names().map(d => d.formula), [
    "Sheet1!$A$1:$C$2", "#REF!",
  ])
  assert_eq(value(book, "E6"), Error(Ref))
  assert_true(texts() != before)
  let (_, _, skipped) = calc.undo_move(moved).unwrap()
  assert_eq(skipped, [])
  assert_eq(texts(), before)
  // C1 の中身はサーバーが restore で書き戻す。ここでは空なので、r を読む E6 は 0
  assert_eq(value(book, "E6"), n(0.0))
  assert_eq(value(book, "E5"), n(3.0))
  assert_eq(value(book, "G2"), n(2.0))
  set_value(calc, "A2", n(5.0)) |> ignore
  assert_eq(value(book, "E5"), n(6.0))
  assert_eq(value(book, "G2"), n(5.0))
}

///|
test "undo_move は、移動の後に変えた名前を戻さず Names で返す" {
  let book = undo_move_calc_book()
  // Calc の前に、ほかのシートを指す名前を置く。移動の後にそのシートを消して、名前の綴りを変える
  book.add_sheet(@core.SheetDraft::new("Other")).unwrap() |> ignore
  book
  .add_defined_name({
    name: "extra",
    local_sheet: None,
    formula: "Other!$A$1",
    hidden: false,
  })
  .unwrap()
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  let (_, _, moved) = calc.move_range(sheet1_move("A1", "C1")).unwrap()
  calc.apply(Sheet(Delete(name="Other"))).unwrap() |> ignore
  let (_, _, skipped) = calc.undo_move(moved).unwrap()
  assert_eq(skipped, [Names])
  assert_eq(book.defined_names().map(d => d.formula), [
    "Sheet1!$A$1:$C$2", "#REF!", "#REF!",
  ])
}

///|
test "undo_move は、移動の後に動いたセルを指して書いた式を打ち消さず、逆向きの移動についていかせる" {
  let book = undo_move_calc_book()
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  let (_, _, moved) = calc.move_range(sheet1_move("A1", "D1")).unwrap()
  // 移動の後に D1（動いた A1 の 1）を指す式を書く
  set_formula(calc, "F9", "D1+100") |> ignore
  assert_eq(value(book, "F9"), n(101.0))
  let (_, _, skipped) = calc.undo_move(moved).unwrap()
  assert_eq(skipped, [])
  let f9 = book.sheet("Sheet1").unwrap().get(key("F9").at).unwrap()
  assert_eq(f9.formula.map(f => f.text), Some("A1+100"))
  assert_eq(f9.value, n(101.0))
  // 移動の前からある名前の綴りは戻る
  assert_eq(book.defined_names().map(d => d.formula), [
    "Sheet1!$A$1:$A$2", "Sheet1!$C$1",
  ])
}

///|
/// ブックの全部の式の（シート, 番地, 綴り）。
fn formula_texts(book : @core.Workbook) -> Array[String] {
  let out = []
  for s in book.sheets() {
    for p in s.cells() {
      if p.1.formula is Some(f) {
        let kind = match f.kind {
          Normal => ""
          Array(r) => "array " + r.to_a1()
          Spill(r) => "spill " + r.to_a1()
        }
        out.push("\{s.name()}!\{p.0.to_a1()} \{f.text} \{kind}")
      }
    }
  }
  out
}

///|
test "move_range が依存の逆引きで絞って書き換えた式は、全部のセルを見た移動と同じ綴りになる" {
  for seed in 1..<=60 {
    let rng = { state: seed.to_uint64() + 7000UL, }
    let specs = (0).until(72).map(i => (addr(i), row_spec(rng, i))).collect()
    // 名前を通して読む式と、計算しない式（実装していない関数）も混ぜる
    specs.push(("Sheet2!H1", F("SUM(nm)+NOSUCHFN(Sheet1!C3)", Empty)))
    specs.push(("Sheet2!H2", F("SUM(Sheet1!B2:E5)+Sheet1!F6", Empty)))
    let names = [("nm", None, "Sheet1!$A$1:$B$2")]
    let book = book_of(specs, names~)
    let twin = book_of(specs, names~)
    let calc = @calc.Calc::new(book, today=0)
    calc.recalc_all() |> ignore
    for step in 0..<10 {
      let mv = random_move(rng)
      let got = calc.move_range(mv) is Ok(_)
      let want = twin.setup_writer().apply_move(mv, @formula.move_rewrite(mv))
        is Ok(_)
      let what = "seed=\{seed} step=\{step} \{mv.from_sheet}!\{mv.from.to_a1()} → \{mv.to_sheet}!\{mv.to.to_a1()}"
      assert_eq(got, want, msg=what)
      assert_eq(formula_texts(book), formula_texts(twin), msg=what)
      assert_eq(book.defined_names(), twin.defined_names(), msg=what)
    }
  }
}

///|
test "動いた式が自分の番地を指していても、移動を元に戻すと元の綴りに戻る" {
  let book = book_of([
    ("A1", V(n(1.0))),
    ("A2", F("OFFSET(A2,-1,0)+1", Empty)),
    ("A3", F("A2+ROW(A3)", Empty)),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  let (_, _, moved) = calc.move_range(sheet1_move("A2:A3", "C5")).unwrap()
  let text = (at : String) => {
    book
    .sheet("Sheet1")
    .unwrap()
    .get(@core.CellRef::parse(at).unwrap())
    .unwrap().formula.unwrap().text
  }
  assert_eq(text("C5"), "OFFSET(C5,-1,0)+1")
  calc.undo_move(moved).unwrap() |> ignore
  assert_eq(text("A2"), "OFFSET(A2,-1,0)+1")
  assert_eq(text("A3"), "A2+ROW(A3)")
}

///|
test "元と先が重なる移動で、動くこぼれる式と、上書きで消えるこぼれる式のこぼした値を片付ける" {
  // (こぼれる式, 値, 移動, 移動の後に見るセルと値)
  let cases : Array[
    (
      (String, String),
      Array[(String, @core.Value)],
      @core.RangeMove,
      Array[(String, @core.Value)],
    ),
  ] = [
    // 持ち主ごと A1:B2 を B2 へ。こぼした値は一緒に動き、元に残らない
    (
      ("A1", "_xlfn.SEQUENCE(2,2)"),
      [],
      sheet1_move("A1:B2", "B2"),
      [
        ("A1", Empty),
        ("B1", Empty),
        ("A2", Empty),
        ("B2", n(1.0)),
        ("C2", n(2.0)),
        ("B3", n(3.0)),
        ("C3", n(4.0)),
      ],
    ),
    // B2:C3 を A1 へ。先の A1 にある持ち主は消え、先の範囲の外のこぼした値（A3）を空にする
    (
      ("A1", "_xlfn.SEQUENCE(3)"),
      [("B3", n(7.0)), ("C3", n(8.0))],
      sheet1_move("B2:C3", "A1"),
      [
        ("A1", Empty),
        ("A2", n(7.0)),
        ("A3", Empty),
        ("B2", n(8.0)),
        ("B3", Empty),
        ("C3", Empty),
      ],
    ),
  ]
  for i, c in cases {
    let book = book_of(c.1.map(p => (p.0, V(p.1))))
    let calc = @calc.Calc::new(book, today=0)
    let at = key(c.0.0).at
    calc
    .set_cell(
      "Sheet1",
      at,
      @core.Cell::new(Empty, formula=@core.Formula::spill(c.0.1, at)),
    )
    .unwrap()
    |> ignore
    match calc.move_range(c.2) {
      Ok(_) => ()
      Err(Model(SplitsArray(_, r))) => fail("\{i} SplitsArray \{r.to_a1()}")
      Err(_) => fail("\{i} 断った")
    }
    for w in c.3 {
      assert_eq(value(book, w.0), w.1, msg="\{i} \{w.0}")
    }
  }
  // 上書きで消える持ち主のこぼした範囲は、元の範囲に一部だけ掛かると移動を断る。それで片付けが元の範囲を
  // 外しても外さなくても同じになる（元の範囲のセルは移動で空く）
  let book = book_of([("B3", V(n(7.0)))])
  let calc = @calc.Calc::new(book, today=0)
  let at = key("A2").at
  calc
  .set_cell(
    "Sheet1",
    at,
    @core.Cell::new(
      Empty,
      formula=@core.Formula::spill("_xlfn.SEQUENCE(1,3)", at),
    ),
  )
  .unwrap()
  |> ignore
  assert_true(
    calc.move_range(sheet1_move("B2:C3", "A1")) is Err(Model(SplitsArray(_, _))),
  )
}

///|
/// こぼれる式の持ち主の外から、こぼした範囲へセルを動かす。set_cell でこぼした範囲へ書いたときと同じく、値を置けば
/// 持ち主は #SPILL! になり、置いた値は残る。空のセルを動かしたなら、こぼし直す。元に戻すと、移動の前に戻る。
/// 並べ替えは、2 つ以上のセルのこぼす範囲に掛かる範囲を断る（core の apply_row_order の SplitsArray）ので、ここに当たらない
test "move_range で、こぼした範囲へ動かした値は残り、持ち主は #SPILL! になる。元に戻すとこぼし直す" {
  // D1 と E1 に SEQUENCE(3)（D1:D3、E1:E3 にこぼす）、G1 に SEQUENCE(2)*10（G1:G2 にこぼす）。
  // (動かす元のシート, 元の範囲, 動かした後のセルの値, 元に戻せるか)。元に戻せるなら、見るセルが全部移動の前に戻る
  let cases : Array[(String, String, Array[(String, @core.Value)], Bool)] = [
    (
      "Sheet1",
      "H5",
      [("D1", Error(Spill)), ("D2", n(9.0)), ("D3", Empty), ("H5", Empty)],
      true,
    ),
    (
      "Sheet2",
      "H5",
      [
        ("D1", Error(Spill)),
        ("D2", n(9.0)),
        ("D3", Empty),
        ("Sheet2!H5", Empty),
      ],
      true,
    ),
    // 式のセル。置いた式は消さずに計算する
    (
      "Sheet1",
      "H7",
      [("D1", Error(Spill)), ("D2", n(2.0)), ("D3", Empty), ("H7", Empty)],
      true,
    ),
    // 2 つの持ち主を同時に塞ぐ
    (
      "Sheet1",
      "H5:I5",
      [
        ("D1", Error(Spill)),
        ("E1", Error(Spill)),
        ("D2", n(9.0)),
        ("E2", n(8.0)),
        ("D3", Empty),
        ("E3", Empty),
      ],
      true,
    ),
    // こぼれる式の持ち主ごと動かし、ほかの持ち主の範囲を塞ぐ。動いた式は先でこぼし直す
    (
      "Sheet1",
      "G1:G2",
      [("D1", Error(Spill)), ("D2", n(10.0)), ("D3", n(20.0)), ("G1", Empty)],
      true,
    ),
    // 空のセル。範囲を譲った後に、塞ぐものが無いのでこぼし直す。
    // FIXME: 元に戻すと、こぼし直した D2 を H6 へ戻す移動が、こぼす範囲の一部だけを動かす形になり SplitsArray で断る。
    //   Excel は元に戻せる。移動の控えが、先の範囲がこぼした値になったことを知らないため。直したらこの行を true にする
    ("Sheet1", "H6", [("D1", n(1.0)), ("D2", n(2.0)), ("D3", n(3.0))], false),
  ]
  let watched = [
    "D1", "D2", "D3", "E1", "E2", "E3", "G1", "G2", "H5", "I5", "H6", "H7", "Sheet2!H5",
  ]
  for c in cases {
    let (from_sheet, from, want, undoable) = c
    let book = book_of([
      ("H5", V(n(9.0))),
      ("I5", V(n(8.0))),
      ("H7", F("1+1", n(2.0))),
      ("Sheet2!H5", V(n(9.0))),
    ])
    let calc = @calc.Calc::new(book, today=0)
    for
      p in [
        ("D1", "_xlfn.SEQUENCE(3)"),
        ("E1", "_xlfn.SEQUENCE(3)"),
        ("G1", "_xlfn.SEQUENCE(2)*10"),
      ] {
      let at = key(p.0).at
      calc
      .set_cell(
        "Sheet1",
        at,
        @core.Cell::new(Empty, formula=@core.Formula::spill(p.1, at)),
      )
      .unwrap()
      |> ignore
    }
    let source = "\{from_sheet}!\{from}"
    let snapshot = () => watched.map(r => (r, value(book, r)))
    let before = snapshot()
    let (_, _, moved) = calc
      .move_range({ ..sheet1_move(from, "D2"), from_sheet, })
      .unwrap()
    assert_eq(want.map(p => (p.0, value(book, p.0))), want, msg=source)
    let u = calc.undo_move(moved)
    if !undoable {
      assert_true(u is Err(Model(SplitsArray(_, _))), msg=source)
      continue
    }
    assert_true(u is Ok(_), msg=source)
    assert_eq(snapshot(), before, msg=source)
  }
}

///|
/// 移動で値は変わらず式になったセルを、範囲で読む式。範囲の一部の上書きでは綴りが変わらない（1 つのセルを指す参照は
/// #REF! に書き換わるので計算し直される）。直に読む式も、名前と評価で決まる参照を通して読む式も計算し直す。
test "move_range は、値の変わらないまま中身が入れ替わったセルを読む式を計算し直す" {
  // (E1 の式, 移動の後の E1)
  let cases : Array[(String, @core.Value)] = [
    ("ISFORMULA(A2:A3)", Bool(true)),
    ("FORMULATEXT(A2:A3)", Text("=1+1")),
    ("ISFORMULA(nm)", Bool(true)),
    ("ISFORMULA(OFFSET(A1,1,0))", Bool(true)),
    ("ISFORMULA(INDIRECT(\"A2\"))", Bool(true)),
    ("SUM(OFFSET(A1,0,0,3,1))", n(6.0)),
  ]
  for c in cases {
    let book = book_of(
      [
        ("A1", V(n(1.0))),
        ("A2", V(n(2.0))),
        ("A3", V(n(3.0))),
        ("C3", F("1+1", n(2.0))),
        ("E1", F(c.0, Empty)),
      ],
      names=[("nm", None, "Sheet1!$A$2:$A$3")],
    )
    let calc = @calc.Calc::new(book, today=0)
    calc.recalc_all() |> ignore
    calc.move_range(sheet1_move("C3", "A2")).unwrap() |> ignore
    assert_eq(value(book, "E1"), c.1, msg=c.0)
  }
}

///|
/// 名前の指す先が動くと、名前を通して読む式の依存も変わる（Calc::finish は登録し直しでなく作り直す）。
test "move_range で名前の指す先が動くと、名前を通して読む式は動いた先の書き込みで計算し直す" {
  let book = book_of([("B1", V(n(5.0))), ("D1", F("nm*2", n(0.0)))], names=[
    ("nm", None, "Sheet1!$B$1"),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  calc.move_range(sheet1_move("B1", "E1")).unwrap() |> ignore
  assert_eq(value(book, "D1"), n(10.0))
  set_value(calc, "E1", n(7.0)) |> ignore
  assert_eq(value(book, "D1"), n(14.0))
}
