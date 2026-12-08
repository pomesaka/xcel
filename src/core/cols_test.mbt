///|
fn cins(at : Int32, count : Int32) -> @core.LineEdit {
  Insert(axis=Cols, at~, count~, across=Whole)
}

///|
fn cdel(at : Int32, count : Int32) -> @core.LineEdit {
  Delete(axis=Cols, at~, count~, across=Whole)
}

///|
fn flip(c : @core.CellRef) -> @core.CellRef {
  { row: c.col, col: c.row, }
}

///|
fn flip_range(r : @core.Range) -> @core.Range {
  { start: flip(r.start), end: flip(r.end), }
}

///|
/// 行と列を入れ替えたシート。セル、結合、規則の範囲、オートフィルター、固定を写す。
/// 行の情報と列の情報は形が違うので写さない。
fn flip_sheet(src : @core.Sheet) -> @core.SheetDraft {
  let s = @core.SheetDraft::new(src.name())
  for p in src.cells() {
    s.set(flip(p.0), p.1).unwrap()
  }
  for m in src.merges() {
    s.sheet().add_merge(flip_range(m)).unwrap()
  }
  for f in src.conditional_formats() {
    s
    .sheet()
    .add_conditional_format({ ..f, ranges: f.ranges.map(flip_range), })
    .unwrap()
  }
  for v in src.validations() {
    s
    .sheet()
    .add_validation({ ..v, ranges: v.ranges.map(flip_range), })
    .unwrap()
  }
  s
  .set_auto_filter(
    src.auto_filter().map(f => { ..f, range: flip_range(f.range), }),
  )
  .unwrap()
  s
  .sheet()
  .set_freeze(src.freeze().map(f => { rows: f.cols, cols: f.rows, }))
  .unwrap()
  s
}

///|
/// 2 枚のシートの、セル、結合、規則の範囲、オートフィルター、固定が同じか。
fn assert_same_sheet(
  got : @core.Sheet,
  want : @core.Sheet,
  msg : String,
) -> Unit raise {
  let cells = (s : @core.Sheet) => {
    let out = s.cells().map(p => (p.0.to_a1(), p.1)).collect()
    out.sort_by_key(p => p.0)
    out
  }
  let merges = (s : @core.Sheet) => {
    let out = s.merges().map(r => r.to_a1())
    out.sort()
    out
  }
  let cfs = (s : @core.Sheet) => {
    s.conditional_formats().map(f => f.ranges.map(r => r.to_a1()))
  }
  let dvs = (s : @core.Sheet) => {
    s.validations().map(v => v.ranges.map(r => r.to_a1()))
  }
  assert_eq(cells(got), cells(want), msg="\{msg} cells")
  assert_eq(merges(got), merges(want), msg="\{msg} merges")
  assert_eq(cfs(got), cfs(want), msg="\{msg} cf")
  assert_eq(dvs(got), dvs(want), msg="\{msg} dv")
  assert_eq(
    got.auto_filter().map(f => f.range.to_a1()),
    want.auto_filter().map(f => f.range.to_a1()),
    msg="\{msg} af",
  )
  assert_eq(got.freeze(), want.freeze(), msg="\{msg} freeze")
}

///|
test "列の編集は、行と列を入れ替えたシートへの行の編集を入れ替え直したものと同じに動かす" {
  // edit_sheet を入れ替えると、列 C（2）が書式 2 だけ、列 D（3）は行の情報の代わりに何も持たない
  let edits : Array[(Int32, Int32, Bool)] = [
    (0, 1, true),
    (3, 1, true),
    (3, 2, true),
    (5, 2, true),
    (3, 2, false),
    (0, 10, false),
    (4, 1, false),
    (0, 1, false),
  ]
  for e in edits {
    let (at, count, insert) = e
    let (row_edit, col_edit) = if insert {
      (ins(at, count), cins(at, count))
    } else {
      (del(at, count), cdel(at, count))
    }
    let rows = edit_sheet()
    rows.apply_line_edit("S", row_edit, keep_formulas).unwrap()
    let cols = flip_sheet(edit_sheet().sheet())
    cols.apply_line_edit("S", col_edit, keep_formulas).unwrap()
    assert_same_sheet(
      cols.sheet(),
      flip_sheet(rows.sheet()).sheet(),
      label(col_edit),
    )
  }
}

///|
test "column_spans は列の情報の範囲を伸び縮みさせ、挿入した列に手前の列の情報を写す" {
  // (範囲, 編集, 期待する (source, min, max, copied))
  let cases : Array[
    (Array[(Int32, Int32)], @core.LineEdit, Array[(Int32, Int32, Int32, Bool)]),
  ] = [
    // 手前の列（B=1）の情報を、足した列 C:D に写す
    (
      [(1, 1), (4, 6)],
      cins(2, 2),
      [(0, 1, 1, false), (0, 2, 3, true), (1, 6, 8, false)],
    ),
    // 手前の列の範囲が伸びて足した列を覆うときは写さない
    ([(1, 3)], cins(2, 1), [(0, 1, 4, false)]),
    // 手前の列に情報が無ければ写さない
    ([(4, 6)], cins(2, 1), [(0, 5, 7, false)]),
    // at が 0 なら、動いた後の次の列（元の A）の情報を写す
    ([(0, 0)], cins(0, 1), [(0, 0, 0, true), (0, 1, 1, false)]),
    ([(1, 1), (3, 5)], cdel(1, 3), [(1, 1, 2, false)]),
    ([(1, 1)], cdel(1, 1), []),
    // at が 0 で写すのは元の列 0。動いた後の位置にある範囲ではない
    (
      [(0, 0), (2, 2)],
      cins(0, 2),
      [(0, 0, 1, true), (0, 2, 2, false), (1, 4, 4, false)],
    ),
    ([(@core.MAX_COLS - 1, @core.MAX_COLS - 1)], cins(0, 1), []),
    // 端で切る
    (
      [(@core.MAX_COLS - 2, @core.MAX_COLS - 1)],
      cins(0, 1),
      [(0, @core.MAX_COLS - 1, @core.MAX_COLS - 1, false)],
    ),
  ]
  for c in cases {
    let got = @core.column_spans(c.0, c.1).map(s => {
      (s.source, s.min, s.max, s.copied)
    })
    assert_eq(got, c.2, msg="\{label(c.1)} \{c.0.length()}")
  }
}

///|
test "列の挿入は、手前の列の情報とセルの書式を写し、隠すと畳みの印と値は写さない" {
  let s = @core.SheetDraft::new("S")
  s
  .add_columns({
    min: 1,
    max: 1,
    width: Some(20.0),
    hidden: true,
    style: Some(4),
    outline_level: 1,
    collapsed: true,
  })
  .unwrap()
  s.set(at("B2"), @core.Cell::new(Number(1.0), style=3)).unwrap()
  s.set(at("B3"), @core.Cell::new(Number(2.0))).unwrap()
  s.apply_line_edit("S", cins(2, 1), keep_formulas).unwrap()
  assert_eq(
    s.sheet().column_info(2),
    Some({
      min: 2,
      max: 2,
      width: Some(20.0),
      hidden: false,
      style: Some(4),
      outline_level: 1,
      collapsed: false,
    }),
  )
  assert_eq(s.sheet().column_info(1).map(c => c.hidden), Some(true))
  assert_eq(s.sheet().get(at("C2")), Some(@core.Cell::new(Empty, style=3)))
  assert_eq(s.sheet().get(at("C3")), None)
  // 列を消すと、列の情報も消える
  s.apply_line_edit("S", cdel(1, 2), keep_formulas).unwrap()
  assert_eq(s.sheet().columns(), [])
  assert_eq(s.sheet().cells().count(), 0)
}

///|
test "列の挿入で端の外へ出るセルは、値があれば断る。列の check は MAX_COLS で決める" {
  let last : @core.CellRef = { row: 0, col: @core.MAX_COLS - 1, }
  let s = @core.SheetDraft::new("S")
  s.set(last, @core.Cell::new(Number(1.0))).unwrap()
  assert_true(
    s.apply_line_edit("S", cins(0, 1), keep_formulas) is Err(OutOfBounds(_)),
  )
  let cases : Array[(@core.LineEdit, Bool)] = [
    (cins(@core.MAX_COLS - 1, 1), true),
    (cins(@core.MAX_COLS, 1), false),
    (cdel(@core.MAX_COLS - 1, 2), false),
    // 行なら通る位置でも、列の上限の外なら断る
    (cins(@core.MAX_COLS + 5, 1), false),
  ]
  for c in cases {
    assert_eq(c.0.check() is Ok(_), c.1, msg=label(c.0))
  }
}

///|
test "列の編集の below は at から右の全部、cell と cell_before は列だけを動かす" {
  assert_eq(cins(3, 2).below().to_a1(), "D1:XFD1048576")
  assert_eq(cins(3, 2).cell(at("E7")), Some(at("G7")))
  assert_eq(cins(3, 2).cell(at("C7")), Some(at("C7")))
  assert_eq(cdel(3, 2).cell(at("E7")), None)
  assert_eq(cins(3, 2).cell_before(at("D7")), None)
  assert_eq(cins(3, 2).cell_before(at("G7")), Some(at("E7")))
  assert_eq(cdel(1, 1).range(rng("B2:D5")), Some(rng("B2:C5")))
  assert_eq(cdel(1, 1).range_before(rng("B2:C5")), (rng("C2:D5"), false))
  assert_eq(
    @core.whole_index_after([ins(0, 1), cins(0, 2)][:], Cols, 1),
    Some(3),
  )
  assert_eq(
    @core.cell_after([ins(0, 1), cins(0, 2)][:], at("B1")),
    Some(at("D2")),
  )
}

///|
test "列の splits は横の配列数式の範囲の一部だけを動かす編集を見分ける" {
  // (範囲, 編集, 分けるか)
  let cases : Array[(String, @core.LineEdit, Bool)] = [
    ("A1:C1", cins(1, 1), true),
    ("A1:C1", cdel(0, 1), true),
    ("A1:C1", cins(0, 1), false),
    ("A1:C1", cins(3, 1), false),
    ("A1:C1", cdel(0, 3), false),
    ("A3:A5", cins(0, 1), false),
  ]
  for c in cases {
    assert_eq(c.1.splits(rng(c.0)), c.2, msg="\{c.0} \{label(c.1)}")
  }
}
