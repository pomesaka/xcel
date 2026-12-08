///|
/// 検索の表に置く中身。値、表の中の別のセルを読む式（計算で値の変わる鍵）、検索の結果を読む式、空。
fn ci_cell(rng : Ref[UInt64], row : Int32) -> @core.Cell {
  match gc_next(rng, 7) {
    // 検索の結果を読む。検索と循環になると、計算の中で索引を作った後に表のセルが書かれる
    6 =>
      @core.Cell::new(
        Empty,
        formula=@core.Formula::normal("G\{gc_next(rng, 4) + 1}+1"),
      )
    0 => @core.Cell::new(Number(gc_next(rng, 5).to_double()))
    1 => @core.Cell::new(Text(["a", "A", "b", "1"][gc_next(rng, 4)]))
    2 => @core.Cell::new(Empty)
    3 =>
      @core.Cell::new(
        Empty,
        formula=@core.Formula::normal("MOD(E\{gc_next(rng, 6) + 1}+\{row},5)"),
      )
    4 =>
      @core.Cell::new(
        Empty,
        formula=@core.Formula::normal("B\{gc_next(rng, 6) + 1}*2"),
      )
    _ => @core.Cell::new(Bool(gc_next(rng, 2) == 0))
  }
}

///|
/// 検索の式（VLOOKUP、HLOOKUP、INDEX と MATCH、XLOOKUP、XMATCH）。A1:B6 の 1 列目か、A8:F8 の 1 行目を完全一致で探す。探す値は値のセル E1:E6 か、ほかの検索の結果。
fn ci_lookup(rng : Ref[UInt64]) -> @core.Cell {
  let key = [
      "E\{gc_next(rng, 6) + 1}",
      "\"a\"",
      "TRUE",
      "G\{gc_next(rng, 4) + 1}",
    ][gc_next(rng, 4)]
  let f = match gc_next(rng, 5) {
    0 => "IFERROR(VLOOKUP(\{key},$A$1:$B$6,2,FALSE),-1)"
    1 => "IFERROR(HLOOKUP(\{key},$A$8:$F$9,2,FALSE),-1)"
    2 => "IFERROR(INDEX($B$1:$B$6,MATCH(\{key},$A$1:$A$6,0)),-1)"
    3 => "XLOOKUP(\{key},$A$8:$F$8,$A$9:$F$9,-1)"
    _ => "IFERROR(XMATCH(\{key},$A$1:$A$6),-1)"
  }
  @core.Cell::new(Empty, formula=@core.Formula::normal(f))
}

///|
fn ci_book(seed : UInt64) -> @core.Workbook {
  let rng = gc_rng(seed)
  let book = @core.Workbook::new()
  book.add_sheet(@core.SheetDraft::new("Sheet1")).unwrap() |> ignore
  let s = book.sheet("Sheet1").unwrap()
  let at = (a1 : String) => @core.CellRef::parse(a1).unwrap()
  for r in 1..<=6 {
    book.setup_writer().set(s, at("A\{r}"), ci_cell(rng, r)).unwrap()
    book.setup_writer().set(s, at("B\{r}"), ci_cell(rng, r)).unwrap()
    book
    .setup_writer()
    .set(s, at("E\{r}"), @core.Cell::new(Number(gc_next(rng, 5).to_double())))
    .unwrap()
  }
  for c in ["A", "B", "C", "D", "E", "F"] {
    book.setup_writer().set(s, at("\{c}8"), ci_cell(rng, 8)).unwrap()
    book.setup_writer().set(s, at("\{c}9"), ci_cell(rng, 9)).unwrap()
  }
  for r in 1..<=4 {
    book.setup_writer().set(s, at("G\{r}"), ci_lookup(rng)).unwrap()
  }
  book
}

///|
fn ci_values(book : @core.Workbook) -> Array[(String, @core.Value)] {
  let s = book.sheet("Sheet1").unwrap()
  s.cells().map(e => (e.0.to_a1(), e.1.value)).collect()
}

///|
test "完全一致の検索は、索引あり・なしで、書き込みを重ねても同じ値になる" {
  for seed in 1..<=120 {
    let with_index = ci_book(seed.to_uint64())
    let without = ci_book(seed.to_uint64())
    let a = Calc::new(with_index, today=0)
    let b = Calc::new(without, today=0)
    b.column_indexes.val = false
    a.recalc_all() |> ignore
    b.recalc_all() |> ignore
    assert_eq(ci_values(with_index), ci_values(without), msg="seed=\{seed}")
    let rng = gc_rng(seed.to_uint64() + 99UL)
    for step in 0..<12 {
      let cells = ["A", "B", "E", "G", "C", "D", "F"]
      let col = cells[gc_next(rng, cells.length())]
      let row = if col == "G" {
        gc_next(rng, 4) + 1
      } else if col is ("C" | "D" | "F") {
        8 + gc_next(rng, 2)
      } else {
        gc_next(rng, 6) + 1
      }
      let at = @core.CellRef::parse("\{col}\{row}").unwrap()
      let state = rng.val
      let cell = if col == "G" { ci_lookup(rng) } else { ci_cell(rng, row) }
      rng.val = state
      let cell2 = if col == "G" { ci_lookup(rng) } else { ci_cell(rng, row) }
      a.set_cell("Sheet1", at, cell) |> ignore
      b.set_cell("Sheet1", at, cell2) |> ignore
      assert_eq(
        ci_values(with_index),
        ci_values(without),
        msg="seed=\{seed} step=\{step} \{at.to_a1()}",
      )
    }
  }
}
