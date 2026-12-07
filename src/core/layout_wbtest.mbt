///|
test "layout_parts の全部の単位を take すると全部の欄が写り、set_layout は全部の欄を当てる" {
  let r : Range = { start: { row: 0, col: 0, }, end: { row: 1, col: 1, }, }
  let empty : SheetLayout = {
    merges: [],
    freeze: None,
    auto_filter: None,
    tables: [],
    conditional_formats: [],
    validations: [],
    columns: [],
  }
  // 全部の欄が empty と違う並び。欄を足したら、ここにも empty と違う値を入れる
  let full : SheetLayout = {
    merges: [r],
    freeze: Some({ rows: 1, cols: 0, }),
    auto_filter: Some({ range: r, columns: [], }),
    tables: [
      {
        name: "T",
        range: r,
        header_rows: 1,
        totals_rows: 0,
        columns: [],
        auto_filter: None,
      },
    ],
    conditional_formats: [
      {
        ranges: [r],
        rules: [
          {
            kind: Expression("TRUE"),
            priority: 1,
            stop_if_true: false,
            dxf: None,
          },
        ],
      },
    ],
    validations: [
      {
        ranges: [r],
        kind: AnyValue,
        allow_blank: true,
        show_dropdown: true,
        error_style: Stop,
        show_prompt: false,
        show_error: false,
        prompt: None,
        error: None,
      },
    ],
    columns: [
      {
        min: 0,
        max: 0,
        width: Some(10.0),
        hidden: false,
        style: None,
        outline_level: 0,
        collapsed: false,
      },
    ],
  }
  let mut out = empty
  for part in layout_parts {
    assert_false(part.same(empty, full))
    out = part.take(full, out)
  }
  assert_eq(out, full)
  // set_layout が全部の欄を当てる
  let s = Sheet::new("S")
  s.set_layout(full)
  assert_eq(s.layout(), full)
  s.set_layout(empty)
  assert_eq(s.layout(), empty)
}

///|
test "set_layout にシートの今の配列を渡しても消えない" {
  let s = Sheet::new("S")
  s
  .add_merge({ start: { row: 0, col: 0, }, end: { row: 1, col: 1, }, })
  .unwrap()
  let before = s.layout()
  s.set_layout({ ..before, merges: s.merges, })
  assert_eq(s.layout(), before)
}
