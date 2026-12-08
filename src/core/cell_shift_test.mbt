///|
/// セルの挿入と削除（帯の編集）をシートに当てる。
fn shift(s : @core.SheetDraft, range : String, dir : @core.CellShift) -> Unit {
  s
  .apply_line_edit(
    s.sheet().name(),
    @core.LineEdit::cells(rng(range), dir),
    keep_formulas,
  )
  .unwrap()
}

///|
/// 値のあるセルを「番地=値」で、番地の順に。
fn values(s : @core.Sheet) -> Array[String] {
  let out = s
    .cells()
    .filter(p => p.1.value != Empty)
    .map(p => {
      guard p.1.value is Number(n) else { return "\{p.0.to_a1()}=?" }
      "\{p.0.to_a1()}=\{n.to_int()}"
    })
    .collect()
  out.sort_by((a, b) => a.lexical_compare(b))
  out
}

///|
/// A3=1 B3=2 C3=3 D3=4 B5=5 C1=6、行 4（0 から数えて 3）は高さ 30、固定は 3 行と 2 列。
fn shift_sheet() -> @core.SheetDraft {
  let s = @core.SheetDraft::new("S")
  for p in [("A3", 1), ("B3", 2), ("C3", 3), ("D3", 4), ("B5", 5), ("C1", 6)] {
    s.set(at(p.0), @core.Cell::new(Number(p.1.to_double()))).unwrap()
  }
  s
  .set_row_info(
    3,
    Some({
      height: Some(Custom(30.0)),
      hidden: false,
      style: None,
      outline_level: 0,
      collapsed: false,
    }),
  )
  .unwrap()
  s.sheet().set_freeze(Some({ rows: 3, cols: 2, })).unwrap()
  s
}

///|
test "帯の中のセルだけが軸に沿って動き、帯の外のセル、行の情報、固定は動かない" {
  let cases : Array[(String, @core.CellShift, Array[String])] = [
    // 列 B:C の 3 行目から下が 1 行下へ。帯の端の列 B と C は動き、A と D は動かない
    ("B3:C3", Down, ["A3=1", "B4=2", "B6=5", "C1=6", "C4=3", "D3=4"]),
    // B3 と C3 は消え、B5 は B4 へ
    ("B3:C3", Up, ["A3=1", "B4=5", "C1=6", "D3=4"]),
    // 行 3..5 の B から右が 1 列右へ。C1 は帯の外
    ("B3:B5", Right, ["A3=1", "C1=6", "C3=2", "C5=5", "D3=3", "E3=4"]),
    ("B3:B5", Left, ["A3=1", "B3=3", "C1=6", "C3=4"]),
  ]
  for c in cases {
    let s = shift_sheet()
    shift(s, c.0, c.1)
    assert_eq(values(s.sheet()), c.2, msg="\{c.0} \{@debug.to_string(c.1)}")
    assert_eq(
      s.sheet().row_info(3).bind(i => i.height),
      Some(Custom(30.0)),
      msg="\{c.0} \{@debug.to_string(c.1)} height",
    )
    assert_eq(
      s.sheet().row_info(4),
      None,
      msg="\{c.0} \{@debug.to_string(c.1)} row 5",
    )
    assert_eq(
      s.sheet().freeze(),
      Some({ rows: 3, cols: 2, }),
      msg="\{c.0} \{@debug.to_string(c.1)} freeze",
    )
  }
}

///|
test "結合と規則の範囲は、全部が帯の中なら動き、一部だけ掛かる sqref は分かれ、帯の外は変わらない" {
  let s = @core.SheetDraft::new("S")
  s.sheet().add_merge(rng("B4:C5")).unwrap()
  s.sheet().add_merge(rng("E3:E4")).unwrap()
  // 一部だけ帯に掛かるが、動く所より上だけの結合は通る
  s.sheet().add_merge(rng("A1:B2")).unwrap()
  s
  .sheet()
  .add_conditional_format({
    ranges: [rng("A1:C3")],
    rules: [
      { kind: Expression("A1>0"), priority: 1, stop_if_true: false, dxf: None, },
    ],
  })
  .unwrap()
  fn dv(r : String) -> @core.DataValidation {
    {
      ranges: [rng(r)],
      kind: List("\"a,b\""),
      allow_blank: true,
      show_dropdown: true,
      error_style: Stop,
      show_prompt: false,
      show_error: false,
      prompt: None,
      error: None,
    }
  }
  s.sheet().add_validation(dv("C5:C8")).unwrap()
  s.sheet().add_validation(dv("A3:B3")).unwrap()
  s.sheet().add_validation(dv("F5:F8")).unwrap()
  shift(s, "B3:C3", Down)
  assert_eq(s.sheet().merges().map(r => r.to_a1()), ["B5:C6", "E3:E4", "A1:B2"])
  // 帯の中の部分 B1:C3 は 3 行目をまたいで伸び、帯の外の A1:A3 は残る
  assert_eq(
    s.sheet().conditional_formats().map(f => f.ranges.map(r => r.to_a1())),
    [["B1:C4", "A1:A3"]],
  )
  assert_eq(s.sheet().validations().map(v => v.ranges.map(r => r.to_a1())), [
    ["C6:C9"],
    ["B4", "A3"],
    ["F5:F8"],
  ])
}

///|
test "結合、配列数式、こぼれる式、オートフィルターが帯を一部だけ含み動く所に掛かると、断ってブックを変えない" {
  // 帯は列 B:C、3 行目から
  let cases : Array[(String, (@core.SheetDraft) -> Unit, String)] = [
    ("merge", s => s.sheet().add_merge(rng("A3:B4")).unwrap(), "SplitsMerge"),
    (
      "array",
      s => {
        s
        .set(
          at("A3"),
          @core.Cell::new(Number(1.0), formula={
            text: "Z1:Z2",
            kind: Array(rng("A3:B4")),
          }),
        )
        .unwrap()
      },
      "SplitsArray",
    ),
    (
      "spill",
      s => {
        s
        .set(
          at("A3"),
          @core.Cell::new(Number(1.0), formula={
            text: "Z1:AA2",
            kind: Spill(rng("A3:B4")),
          }),
        )
        .unwrap()
      },
      "SplitsSpill",
    ),
    (
      "filter",
      s => {
        s.set_auto_filter(Some({ range: rng("A1:D10"), columns: [], })).unwrap()
      },
      "SplitsFilter",
    ),
    // オートフィルターは帯にすっぽり入っても断る（隠れた行が動かないため）
    (
      "filter inside",
      s => {
        s.set_auto_filter(Some({ range: rng("B1:C10"), columns: [], })).unwrap()
      },
      "SplitsFilter",
    ),
    // 帯にすっぽり入る結合とこぼれる式は通る
    ("merge inside", s => s.sheet().add_merge(rng("B4:C5")).unwrap(), "ok"),
    (
      "spill inside",
      s => {
        s
        .set(
          at("B4"),
          @core.Cell::new(Number(1.0), formula={
            text: "Z1:AA2",
            kind: Spill(rng("B4:C5")),
          }),
        )
        .unwrap()
      },
      "ok",
    ),
  ]
  for c in cases {
    let book = @core.Workbook::new()
    let draft = @core.SheetDraft::new("S")
    draft.set(at("C3"), @core.Cell::new(Number(9.0))).unwrap()
    (c.1)(draft)
    let s = book.add_sheet(draft).unwrap()
    let before = sheet_view(s)
    let r = book
      .setup_writer()
      .apply_line_edit(
        "S",
        @core.LineEdit::cells(rng("B3:C3"), Down),
        keep_formulas,
      )
    let kind = match r {
      Ok(_) => "ok"
      Err(SplitsMerge(_)) => "SplitsMerge"
      Err(SplitsArray(_)) => "SplitsArray"
      Err(SplitsSpill(_)) => "SplitsSpill"
      Err(SplitsFilter(_)) => "SplitsFilter"
      Err(e) => @debug.to_string(e)
    }
    assert_eq(kind, c.2, msg=c.0)
    if kind != "ok" {
      assert_eq(sheet_view(s), before, msg=c.0)
      assert_eq(book.line_edits(), [], msg=c.0)
    }
  }
}

///|
test "帯の挿入で値のあるセルがシートの端の外へ出ると断り、書式だけなら消え、帯の外は断らない" {
  let last = @core.MAX_ROWS - 1
  let cases : Array[(@core.CellRef, @core.Cell, String, @core.CellShift, Bool)] = [
    ({ row: last, col: 1, }, @core.Cell::new(Number(1.0)), "B1", Down, false),
    ({ row: last, col: 1, }, @core.Cell::new(Empty, style=3), "B1", Down, true),
    ({ row: last, col: 0, }, @core.Cell::new(Number(1.0)), "B1", Down, true),
    (
      { row: 0, col: @core.MAX_COLS - 1, },
      @core.Cell::new(Number(1.0)),
      "A1",
      Right,
      false,
    ),
  ]
  for i, c in cases {
    let s = @core.SheetDraft::new("S")
    s.set(c.0, c.1).unwrap()
    let r = s.apply_line_edit(
      "S",
      @core.LineEdit::cells(rng(c.2), c.3),
      keep_formulas,
    )
    assert_eq(r is Ok(_), c.4, msg="\{i}")
    if r is Err(e) {
      assert_true(e is OutOfBounds(_), msg="\{i}")
    }
  }
}

///|
test "帯の挿入で足したセルは、上か左のセルの書式を写し、値と式は写さない" {
  let s = @core.SheetDraft::new("S")
  s.set(at("B2"), @core.Cell::new(Number(7.0), style=2)).unwrap()
  // 帯の外の A2 の書式は写さない
  s.set(at("A2"), @core.Cell::new(Empty, style=3)).unwrap()
  shift(s, "B3:C4", Down)
  assert_eq(s.sheet().get(at("B3")), Some(@core.Cell::new(Empty, style=2)))
  assert_eq(s.sheet().get(at("B4")), Some(@core.Cell::new(Empty, style=2)))
  assert_eq(s.sheet().get(at("C3")), None)
  assert_eq(s.sheet().get(at("A3")), None)
  // 1 行目に足すときは、動いた後の下のセル（元の B1）を写す
  let s = @core.SheetDraft::new("S")
  s.set(at("B1"), @core.Cell::new(Number(1.0), style=4)).unwrap()
  shift(s, "B1", Down)
  assert_eq(s.sheet().get(at("B1")), Some(@core.Cell::new(Empty, style=4)))
  assert_eq(s.sheet().get(at("B2")).map(c => c.value), Some(Number(1.0)))
  // 右へずらすときは左のセル
  let s = @core.SheetDraft::new("S")
  s.set(at("A3"), @core.Cell::new(Empty, style=5)).unwrap()
  s.set(at("A4"), @core.Cell::new(Empty, style=6)).unwrap()
  shift(s, "B3:C3", Right)
  assert_eq(s.sheet().get(at("B3")), Some(@core.Cell::new(Empty, style=5)))
  assert_eq(s.sheet().get(at("C3")), Some(@core.Cell::new(Empty, style=5)))
  assert_eq(s.sheet().get(at("B4")), None)
}

///|
test "帯の挿入を同じ帯の削除で戻すと、分けた条件付き書式の範囲が 1 つに戻る" {
  // (規則の範囲, 帯の範囲, 挿入の向き, 削除の向き)
  let cases : Array[(String, String, @core.CellShift, @core.CellShift)] = [
    ("P5:P556", "A300", Right, Left),
    ("P5:P556", "A300:A301", Right, Left),
    ("O5:P556", "O300", Down, Up),
  ]
  for c in cases {
    let s = @core.SheetDraft::new("S")
    s
    .sheet()
    .add_conditional_format({
      ranges: [rng(c.0)],
      rules: [
        {
          kind: Expression("P5>0"),
          priority: 1,
          stop_if_true: false,
          dxf: None,
        },
      ],
    })
    .unwrap()
    shift(s, c.1, c.2)
    assert_true(
      s.sheet().conditional_formats()[0].ranges.length() > 1,
      msg="split \{c.1}",
    )
    shift(s, c.1, c.3)
    assert_eq(
      s.sheet().conditional_formats().map(f => f.ranges.map(r => r.to_a1())),
      [[c.0]],
      msg=c.1,
    )
  }
}
