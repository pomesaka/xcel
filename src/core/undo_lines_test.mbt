///|
/// 比べるためのシートの写し（セル、行の情報、結合、規則、オートフィルター、固定）。
fn sheet_view(s : @core.Sheet) -> String {
  @debug.to_string(
    (
      s.cells().collect(),
      s.rows_with_info(),
      s.merges(),
      s.conditional_formats(),
      s.validations(),
      s.auto_filter(),
      s.freeze(),
    ),
  )
}

///|
test "乱数の行か列の削除を元に戻すと、シートが削除の前と同じで、戻さなかった部分が無い" {
  let mut state = 2026UL
  let next = (n : Int32) => {
    state = state * 6364136223846793005UL + 1442695040888963407UL
    ((state >> 33).to_int() & 0x7fffffff) % n
  }
  for i in 0..<300 {
    let wb = @core.Workbook::new()
    wb.add_sheet(edit_sheet()) |> ignore
    let before = sheet_view(wb.sheet("S").unwrap())
    let at = next(12)
    let count = 1 + next(4)
    let edit : @core.LineEdit = if next(2) == 0 {
      Delete(axis=Rows, at~, count~, across=Whole)
    } else {
      Delete(axis=Cols, at~, count~, across=Whole)
    }
    let (_, d) = wb.delete_lines("S", edit, keep_formulas).unwrap()
    let (_, skipped) = wb.undo_delete(d.unwrap(), keep_formulas).unwrap()
    assert_eq(skipped, [], msg="\{i} \{label(edit)}")
    assert_eq(
      sheet_view(wb.sheet("S").unwrap()),
      before,
      msg="\{i} \{label(edit)}",
    )
  }
}

///|
test "削除の後に変えた単位は戻さず、NotRestored で返し、ほかの単位は戻す" {
  let wb = @core.Workbook::new()
  wb.add_sheet(edit_sheet()) |> ignore
  let s = wb.sheet("S").unwrap()
  // 3 行目から 5 行目を消すと、結合 A3:B5 と D3:D4 が消え、入力規則 C5:C8 が縮む
  let (_, d) = wb.delete_lines("S", del(2, 3), keep_formulas).unwrap()
  s.add_merge(rng("F1:F2")).unwrap()
  let (_, skipped) = wb.undo_delete(d.unwrap(), keep_formulas).unwrap()
  assert_eq(skipped, [Layout("S", Merges)])
  assert_eq(s.merges().map(r => r.to_a1()), ["F1:F2"])
  assert_eq(s.validations().map(v => v.ranges.map(r => r.to_a1())), [["C5:C8"]])
}

///|
test "delete_lines は削除だけ控えを返し、restoring_edit は同じ所への挿入" {
  let wb = @core.Workbook::new()
  wb.add_sheet(edit_sheet()) |> ignore
  let (_, none) = wb.delete_lines("S", ins(2, 1), keep_formulas).unwrap()
  assert_true(none is None)
  let (_, d) = wb
    .delete_lines(
      "s",
      Delete(axis=Cols, at=1, count=2, across=Whole),
      keep_formulas,
    )
    .unwrap()
  let d = d.unwrap()
  assert_eq(d.sheet(), "S")
  assert_eq(d.restoring_edit(), Insert(axis=Cols, at=1, count=2, across=Whole))
}
