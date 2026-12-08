///|
/// 2 シートの 4×4 のセルの i 番目（0〜31）。
fn gc_key(i : Int32) -> CellKey {
  let sheet = if i >= 16 { "Sheet2" } else { "Sheet1" }
  let j = i % 16
  { sheet, at: { row: j / 4, col: j % 4, }, }
}

///|
fn gc_ref(i : Int32) -> String {
  let k = gc_key(i)
  k.sheet + "!" + k.at.to_a1()
}

///|
/// 循環を作りやすい中身。値、参照、範囲、評価で決まる参照（高さを別のセルの値で決める OFFSET）、こぼれる式。
fn gc_cell(seed : UInt64, i : Int32) -> @core.Cell {
  let rng = gc_rng(seed)
  let r = () => gc_ref(gc_next(rng, 32))
  let at = gc_key(i).at
  match gc_next(rng, 7) {
    0 => @core.Cell::new(Number(gc_next(rng, 4).to_double()))
    1 => @core.Cell::new(Empty)
    2 => @core.Cell::new(Empty, formula=@core.Formula::normal("SUM(\{r()})+1"))
    3 =>
      @core.Cell::new(
        Empty,
        formula=@core.Formula::normal("SUM(\{r()},\{r()})"),
      )
    4 => {
      // 同じシートの縦の範囲
      let k = gc_key(gc_next(rng, 32))
      let end = { ..k.at, row: k.at.row + gc_next(rng, 4 - k.at.row), }
      @core.Cell::new(
        Empty,
        formula=@core.Formula::normal(
          "SUM(\{k.sheet}!\{k.at.to_a1()}:\{end.to_a1()})",
        ),
      )
    }
    5 =>
      @core.Cell::new(
        Empty,
        formula=@core.Formula::normal(
          "SUM(OFFSET(\{r()},0,0,MOD(\{r()},3)+1,1))",
        ),
      )
    _ =>
      @core.Cell::new(Empty, formula={
        text: "SEQUENCE(MOD(\{r()},3)+1)",
        kind: Spill({ start: at, end: at, }),
      })
  }
}

///|
fn gc_rng(seed : UInt64) -> Ref[UInt64] {
  { val: seed, }
}

///|
fn gc_next(rng : Ref[UInt64], n : Int32) -> Int32 {
  rng.val = rng.val * 6364136223846793005UL + 1442695040888963407UL
  ((rng.val >> 33).to_int() & 0x7fffffff) % n
}

///|
/// 循環の成分を、並べ方によらず比べられる形にする。
fn gc_normal(comps : Array[Array[CellKey]]) -> Array[String] {
  let out = comps.map(c => {
    let names = c.map(k => k.sheet + "!" + k.at.to_a1())
    names.sort_by((a, b) => a.lexical_compare(b))
    names.join(",")
  })
  out.sort_by((a, b) => a.lexical_compare(b))
  out
}

///|
test "書き込み、式を消す、評価で決まる参照の変化、こぼれる範囲の変化、行の編集、範囲の移動を重ねても、循環の控えは全部の式をたどった答えと同じ" {
  for seed in 1..<=80 {
    let rng = gc_rng(seed.to_uint64() + 7000UL)
    let book = @core.Workbook::new()
    for s in ["Sheet1", "Sheet2"] {
      book.add_sheet(@core.SheetDraft::new(s)).unwrap() |> ignore
    }
    for i in 0..<32 {
      let k = gc_key(i)
      book
      .setup_writer()
      .set(
        book.sheet(k.sheet).unwrap(),
        k.at,
        gc_cell(rng.val + i.to_uint64(), i),
      )
      .unwrap()
    }
    let calc = Calc::new(book, today=0)
    calc.recalc_missing() |> ignore
    for step in 0..<15 {
      let what = match gc_next(rng, 8) {
        0 => {
          let sheet = if gc_next(rng, 2) == 0 { "Sheet1" } else { "Sheet2" }
          let axis : @core.Axis = if gc_next(rng, 2) == 0 { Rows } else { Cols }
          let at = gc_next(rng, 4)
          let edit : @core.LineEdit = if gc_next(rng, 2) == 0 {
            Insert(axis~, at~, count=1, across=Whole)
          } else {
            Delete(axis~, at~, count=1, across=Whole)
          }
          calc.edit_lines(sheet, edit).unwrap() |> ignore
          "lines"
        }
        1 => {
          let from = gc_key(gc_next(rng, 32))
          let to = gc_key(gc_next(rng, 32))
          let mv : @core.RangeMove = {
            from_sheet: from.sheet,
            from: { start: from.at, end: from.at, },
            to_sheet: to.sheet,
            to: to.at,
          }
          // 配列数式の一部を動かすような断られる移動は、何も変えない
          calc.move_range(mv) |> ignore
          "move"
        }
        _ => {
          let i = gc_next(rng, 32)
          let k = gc_key(i)
          // こぼれた範囲の一部への書き込みなど、断られる書き込みは何も変えない
          calc.set_cell(k.sheet, k.at, gc_cell(rng.val, i)) |> ignore
          "set \{k.sheet}!\{k.at.to_a1()}"
        }
      }
      let got = gc_normal(calc.graph_cycles().comps.values().collect())
      let want = gc_normal(calc.cycles_from(calc.formulas.keys().collect()))
      assert_eq(got, want, msg="seed=\{seed} step=\{step} \{what}")
    }
  }
}

///|
test "こぼれる範囲が値の書き込みで広がって循環ができると、循環の控えに入り、縮むと外れる" {
  let book = @core.Workbook::new()
  book.add_sheet(@core.SheetDraft::new("Sheet1")).unwrap() |> ignore
  let s = book.sheet("Sheet1").unwrap()
  let at = (a1 : String) => @core.CellRef::parse(a1).unwrap()
  // A1 は D1 の数だけ下へこぼし、B1 の値から数え始める。B1 は A2 を読むので、A1 が A2 までこぼすと循環になる
  book
  .setup_writer()
  .set(
    s,
    at("A1"),
    @core.Cell::new(Empty, formula={
      text: "SEQUENCE(D1,1,B1)",
      kind: Spill({ start: at("A1"), end: at("A1"), }),
    }),
  )
  .unwrap()
  book
  .setup_writer()
  .set(
    s,
    at("B1"),
    @core.Cell::new(Empty, formula=@core.Formula::normal("A2+1")),
  )
  .unwrap()
  book.setup_writer().set(s, at("D1"), @core.Cell::new(Number(1.0))).unwrap()
  let calc = Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  let cycles = () => gc_normal(calc.graph_cycles().comps.values().collect())
  assert_eq(cycles(), [])
  calc.set_cell("Sheet1", at("D1"), @core.Cell::new(Number(2.0))).unwrap()
  |> ignore
  assert_eq(cycles(), ["Sheet1!A1,Sheet1!B1"])
  calc.set_cell("Sheet1", at("D1"), @core.Cell::new(Number(1.0))).unwrap()
  |> ignore
  assert_eq(
    cycles(),
    gc_normal(calc.cycles_from(calc.formulas.keys().collect())),
  )
}
