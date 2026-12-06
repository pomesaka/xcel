///|
/// 組を作りやすい範囲の候補。1 セル、塊の中、塊の境をまたぐ、列の長い範囲（tall）、列の多い範囲（wide）。
let rg_ranges : Array[@core.Range] = [
  { start: { row: 0, col: 0, }, end: { row: 0, col: 0, }, },
  { start: { row: 0, col: 1, }, end: { row: 0, col: 1, }, },
  { start: { row: 64, col: 1, }, end: { row: 64, col: 1, }, },
  { start: { row: 0, col: 0, }, end: { row: 3, col: 2, }, },
  { start: { row: 60, col: 0, }, end: { row: 70, col: 1, }, },
  { start: { row: 0, col: 1, }, end: { row: 99999, col: 1, }, },
  { start: { row: 0, col: 0, }, end: { row: 99999, col: 2, }, },
  { start: { row: 0, col: 0, }, end: { row: 10, col: 1100, }, },
  { start: { row: 5, col: 2, }, end: { row: 200, col: 1500, }, },
]

///|
/// 引くセル。
let rg_cells : Array[@core.CellRef] = [
  { row: 0, col: 0, },
  { row: 0, col: 1, },
  { row: 63, col: 1, },
  { row: 64, col: 1, },
  { row: 65, col: 2, },
  { row: 99999, col: 1, },
  { row: 5, col: 1050, },
  { row: 70, col: 0, },
]

///|
fn rg_target(i : Int32) -> CellKey {
  { sheet: "Sheet1", at: { row: 1000 + i, col: 3, }, }
}

///|
fn rg_name(k : CellKey) -> String {
  k.at.to_a1()
}

///|
fn rg_sorted(xs : Array[String]) -> Array[String] {
  xs.sort_by((a, b) => a.lexical_compare(b))
  xs
}

///|
/// 組にしない逆引き（範囲と式の組の並び）と比べる。
fn rg_check(
  calc : Calc,
  index : Map[String, SheetIndex],
  reference : Array[(@core.Range, CellKey)],
) -> Unit raise {
  // 1 セルを引くと、そのセルを含む範囲の式が、範囲の数だけ返る
  for at in rg_cells {
    let got = []
    dependents_in(index, { sheet: "Sheet1", at, }, k => got.push(rg_name(k)))
    let want = reference.filter(p => p.0.contains(at)).map(p => rg_name(p.1))
    assert_eq(rg_sorted(got), rg_sorted(want))
  }
  // 1 回のたどりでは、組を 1 回だけ開く。返るのは、どれかのセルを含む範囲の式を、範囲ごとに 1 回
  let walk = calc.walk()
  let got = []
  for at in rg_cells {
    dependents_in(
      index,
      { sheet: "Sheet1", at, },
      k => got.push(rg_name(k)),
      walk~,
    )
  }
  let want = reference
    .filter(p => rg_cells.iter().any(at => p.0.contains(at)))
    .map(p => rg_name(p.1))
  assert_eq(rg_sorted(got), rg_sorted(want))
  // 範囲と重なる範囲の式
  for q in rg_ranges {
    let got = []
    dependents_in_range(index, "Sheet1", q, k => got.push(rg_name(k)))
    let want = reference.filter(p => p.0.overlaps(q)).map(p => rg_name(p.1))
    assert_eq(rg_sorted(got), rg_sorted(want))
  }
}

///|
test "逆引きの組に足し引きした答えは、組にしない逆引きと同じ" {
  let calc = Calc::new(@core.Workbook::new(), today=0)
  for seed in 1UL..<41UL {
    let rng = gc_rng(seed)
    let index : Map[String, SheetIndex] = { "Sheet1": SheetIndex::new() }
    let reference : Array[(@core.Range, CellKey)] = []
    for _ in 0..<200 {
      if reference.length() > 0 && gc_next(rng, 3) == 0 {
        // 式を外す。式が読む範囲を 1 つずつ外す（Calc::unindex と同じ）
        let target = reference[gc_next(rng, reference.length())].1
        let ranges = reference
          .filter(p => p.1 == target)
          .map(p => ("Sheet1", p.0))
        index_remove(index, target, ranges)
        reference.retain(p => p.1 != target)
      } else {
        let r = rg_ranges[gc_next(rng, rg_ranges.length())]
        let target = rg_target(gc_next(rng, 6))
        index_add(index, "Sheet1", r, target)
        reference.push((r, target))
      }
      rg_check(calc, index, reference)
    }
    // 全部を外すと、組は 1 つも残らない
    let targets = reference.map(p => p.1)
    for t in targets {
      index_remove(
        index,
        t,
        reference.filter(p => p.1 == t).map(p => ("Sheet1", p.0)),
      )
      reference.retain(p => p.1 != t)
    }
    let ix = index["Sheet1"]
    assert_eq(ix.cells.length(), 0)
    assert_eq(ix.ranges.length(), 0)
    assert_true(ix.wide.is_empty())
    assert_true(ix.blocks.values().all(l => l.is_empty()))
    assert_true(ix.tall.values().all(l => l.is_empty()))
  }
}
