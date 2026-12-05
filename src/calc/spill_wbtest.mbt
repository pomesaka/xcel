///|
test "spill_plan: 結果の大きさで範囲を決め、前の範囲の外が塞がれていれば持ち主だけ" {
  let r = (a1 : String) => @core.Range::parse(a1).unwrap()
  let at = (a1 : String) => @core.CellRef::parse(a1).unwrap()
  let last_row = @core.CellRef::{ row: @core.MAX_ROWS - 1, col: 0, }
  // (説明, 持ち主, 前の範囲, 高さ, 幅, 塞ぐセル, 範囲, want, 塞がれたか)
  let cases : Array[
    (
      String,
      @core.CellRef,
      String,
      Int32,
      Int32,
      Array[String],
      String,
      String,
      Bool,
    ),
  ] = [
    (
      "空いていればこぼす",
      at("B2"),
      "B2",
      2,
      3,
      [],
      "B2:D3",
      "B2:D3",
      false,
    ),
    (
      "1×1 は持ち主だけ",
      at("B2"),
      "B2:B5",
      1,
      1,
      ["B3"],
      "B2",
      "B2",
      false,
    ),
    (
      "範囲の最後のセルが塞ぐ",
      at("B2"),
      "B2",
      3,
      1,
      ["B4"],
      "B2",
      "B2:B4",
      true,
    ),
    (
      "範囲のすぐ外は塞がない",
      at("B2"),
      "B2",
      3,
      1,
      ["B5", "C2"],
      "B2:B4",
      "B2:B4",
      false,
    ),
    (
      "前の範囲の中の値は塞がない",
      at("B2"),
      "B2:B4",
      3,
      1,
      ["B3", "B4"],
      "B2:B4",
      "B2:B4",
      false,
    ),
    (
      "前の範囲の外へ伸びる所が塞ぐ",
      at("B2"),
      "B2:B3",
      3,
      1,
      ["B4"],
      "B2",
      "B2:B4",
      true,
    ),
  ]
  for c in cases {
    let (label, owner, old, h, w, blocks, range, want, blocked) = c
    let plan = spill_plan(owner, r(old), h, w, a => {
      blocks.iter().any(b => at(b) == a)
    })
    assert_eq(plan.range.to_a1(), range, msg=label)
    assert_eq(plan.want.to_a1(), want, msg=label)
    assert_eq(plan.blocked, blocked, msg=label)
  }
  // シートの端を越えれば塞がれた扱いで、want も持ち主だけ
  let plan = spill_plan(last_row, { start: last_row, end: last_row, }, 2, 1, _ => {
    false
  })
  assert_eq(plan.blocked, true)
  assert_eq(plan.want, { start: last_row, end: last_row, })
}
