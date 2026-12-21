///|
fn at(a1 : String) -> @core.CellRef {
  @core.CellRef::parse(a1).unwrap()
}

///|
fn rng(a1 : String) -> @core.Range {
  @core.Range::parse(a1).unwrap()
}

///|
test "セルを置いて、行と列の順に読む" {
  let s = @core.SheetDraft::new("S")
  // わざと順を崩して置く。
  for a1 in ["C2", "A1", "B2", "A3", "B1"] {
    assert_eq(s.set(at(a1), @core.Cell::new(Text(a1))), Ok(()))
  }
  let got = s.sheet().cells().map(fn(p) { p.0.to_a1() }).collect()
  assert_eq(got, ["A1", "B1", "B2", "C2", "A3"])
  assert_eq(s.sheet().get(at("B2")).map(fn(c) { c.value }), Some(Text("B2")))
  assert_eq(s.sheet().get(at("D9")), None)
  assert_eq(s.sheet().used_range().map(fn(r) { r.to_a1() }), Some("A1:C3"))
  assert_eq(s.sheet().cell_count(), 5)
  s.remove(at("A3"))
  assert_eq(s.sheet().used_range().map(fn(r) { r.to_a1() }), Some("A1:C2"))
  assert_eq(s.sheet().row_cells(1).map(fn(p) { p.0 }), [1, 2])
}

///|
test "行の中で、前、間、後ろに置き、置き換え、消しても列の順を保つ" {
  let s = @core.SheetDraft::new("S")
  // (操作, 列, 値)。値が None なら消す
  let ops : Array[(Int32, Int32?)] = [
    (5, Some(5)),
    (1, Some(1)),
    (3, Some(3)),
    (7, Some(7)),
    (3, Some(30)),
    (0, Some(0)),
    (5, None),
    (9, None),
  ]
  for op in ops {
    let at : @core.CellRef = { row: 4, col: op.0, }
    match op.1 {
      Some(v) => s.set(at, @core.Cell::new(Number(v.to_double()))).unwrap()
      None => s.remove(at)
    }
  }
  assert_eq(s.sheet().row_cells(4).map(fn(p) { (p.0, p.1.value) }), [
    (0, Number(0.0)),
    (1, Number(1.0)),
    (3, Number(30.0)),
    (7, Number(7.0)),
  ])
  assert_eq(s.sheet().get({ row: 4, col: 5, }), None)
  assert_eq(
    s.sheet().get({ row: 4, col: 3, }).map(fn(c) { c.value }),
    Some(Number(30.0)),
  )
  assert_eq(s.sheet().used_range().map(fn(r) { r.to_a1() }), Some("A5:H5"))
}

///|
test "範囲の外のセルを断る" {
  let s = @core.SheetDraft::new("S")
  let cases : Array[@core.CellRef] = [
    { row: -1, col: 0, },
    { row: 0, col: -1, },
    { row: @core.MAX_ROWS, col: 0, },
    { row: 0, col: @core.MAX_COLS, },
  ]
  for c in cases {
    assert_true(s.set(c, @core.Cell::new(Empty)) is Err(OutOfBounds(_)))
  }
  assert_eq(s.sheet().used_range(), None)
}

///|
test "書式だけのセルを持つ" {
  let s = @core.SheetDraft::new("S")
  let cell : @core.Cell = @core.Cell::new(Empty, style=3)
  assert_eq(s.set(at("B2"), cell), Ok(()))
  assert_eq(s.sheet().get(at("B2")), Some(cell))
}

///|
test "行の情報と高さ" {
  let s = @core.SheetDraft::new("S")
  s.sheet().set_default_row_height(18.0)
  assert_eq(
    s.set_row_info(
      2,
      Some({
        height: Some(Custom(30.0)),
        hidden: false,
        style: None,
        outline_level: 0,
        collapsed: false,
      }),
    ),
    Ok(()),
  )
  assert_eq(
    s.set_row_info(
      4,
      Some({
        height: None,
        hidden: true,
        style: None,
        outline_level: 1,
        collapsed: true,
      }),
    ),
    Ok(()),
  )
  let cases = [(0, 18.0), (2, 30.0), (4, 18.0)]
  for case in cases {
    let (row, want) = case
    assert_eq(s.sheet().row_height(row), want)
  }
  assert_eq(s.sheet().rows_with_info().map(fn(p) { p.0 }), [2, 4])
  // 情報だけの行は、セルの範囲に数えない。
  assert_eq(s.sheet().used_range(), None)
  assert_eq(s.set_row_info(2, None), Ok(()))
  assert_eq(s.sheet().rows_with_info().map(fn(p) { p.0 }), [4])
  assert_true(s.set_row_info(-1, None) is Err(OutOfBounds(_)))
}

///|
test "列の情報と幅" {
  let s = @core.SheetDraft::new("S")
  let col = fn(min, max, w) -> @core.ColumnInfo {
    {
      min,
      max,
      width: w,
      hidden: false,
      style: None,
      outline_level: 0,
      collapsed: false,
    }
  }
  assert_eq(s.add_columns(col(5, 699, Some(2.5))), Ok(()))
  assert_eq(s.add_columns(col(0, 0, Some(12.0))), Ok(()))
  assert_eq(s.add_columns(col(2, 3, None)), Ok(()))
  assert_eq(s.sheet().columns().map(fn(c) { c.min }), [0, 2, 5])
  let cases : Array[(Int32, Double?)] = [
    (0, Some(12.0)),
    (1, None),
    (2, None),
    (5, Some(2.5)),
    (699, Some(2.5)),
    (700, None),
  ]
  for case in cases {
    let (c, want) = case
    assert_eq(s.sheet().column_width(c), want)
  }
  s.sheet().set_default_col_width(Some(9.0))
  assert_eq(s.sheet().column_width(1), Some(9.0))
  // 重なる列の情報と、逆向きの範囲は断る。
  assert_eq(s.add_columns(col(3, 6, None)), Err(OverlappingColumns(3, 6)))
  assert_true(s.add_columns(col(9, 8, None)) is Err(OutOfBounds(_)))
}

///|
test "結合" {
  let s = @core.SheetDraft::new("S")
  assert_eq(s.add_merge(rng("A1:B2")), Ok(()))
  assert_eq(s.add_merge(rng("D1:F1")), Ok(()))
  let cases : Array[(String, String?)] = [
    ("A1", Some("A1:B2")),
    ("B2", Some("A1:B2")),
    ("E1", Some("D1:F1")),
    ("C1", None),
  ]
  for case in cases {
    let (a1, want) = case
    assert_eq(s.sheet().merge_at(at(a1)).map(fn(r) { r.to_a1() }), want)
  }
  assert_eq(
    s.add_merge(rng("B2:C3")),
    Err(OverlappingMerge(rng("B2:C3"), rng("A1:B2"))),
  )
  // 1 セルの結合は受ける（ほかの道具が書くことがある）。
  assert_eq(s.add_merge(rng("H8")), Ok(()))
  s.remove_merge(rng("H8"))
  s.remove_merge(rng("A1:B2"))
  assert_eq(s.sheet().merges(), [rng("D1:F1")])
}

///|
test "Sheet::merge_blocker: 範囲に掛かる、広がった配列数式とこぼれる式と、左上でないセルの中身（1 セルの式を含む）が、編集としての結合を塞ぐ" {
  let s = @core.SheetDraft::new("S")
  s.set(at("A1"), @core.Cell::new(Number(1.0))) |> ignore
  s.set(at("A3"), @core.Cell::new(Number(3.0))) |> ignore
  s.set(at("B5"), @core.Cell::new(Empty, formula=@core.Formula::normal("A1")))
  |> ignore
  s.set(
    at("D1"),
    @core.Cell::new(Number(1.0), formula={
      text: "SEQUENCE(2)",
      kind: Spill(rng("D1:D2")),
    }),
  )
  |> ignore
  s.set(at("D2"), @core.Cell::new(Number(2.0))) |> ignore
  // 1 セルのこぼれる式（画面と CLI で打った式）と、1 セルの配列数式。持ち主の外へ広がっていない
  s.set(
    at("H1"),
    @core.Cell::new(
      Text("例"),
      formula=@core.Formula::spill(
        "HYPERLINK(\"https://example.com\",\"例\")",
        at("H1"),
      ),
    ),
  )
  |> ignore
  s.set(
    at("H3"),
    @core.Cell::new(Number(3.0), formula={
      text: "SUM(A1:A3)",
      kind: Array(rng("H3")),
    }),
  )
  |> ignore
  // 広がった配列数式
  s.set(
    at("J1"),
    @core.Cell::new(Number(1.0), formula={
      text: "A1:A2",
      kind: Array(rng("J1:J2")),
    }),
  )
  |> ignore
  // (範囲, 塞ぐ種類と番地)。None は塞がない
  let cases : Array[(String, (@core.MergeBlockKind, Array[String])?)] = [
    // 左上だけに値がある
    ("A1:B2", None),
    // 空の範囲
    ("F1:G2", None),
    // 左上でないセルの式（値が空でも塞ぐ）
    ("A4:B5", Some((Filled, ["B5"]))),
    // 左上でないセルの中身が 2 つ。行、列の順
    ("A1:B5", Some((Filled, ["A3", "B5"]))),
    // こぼれる式の範囲に掛かる。番地は持ち主。値のあるこぼれたセル D2 より、こちらを先に返す
    ("C2:D3", Some((ArrayFormula, ["D1"]))),
    // 広がったこぼれる式は、持ち主が範囲の外でも、こぼれた所に掛かれば塞ぐ
    ("D2:E2", Some((ArrayFormula, ["D1"]))),
    // 広がった式は、持ち主が結合の左上でも塞ぐ（左上なら塞がないのは 1 セルの式だけ）
    ("D1:E2", Some((ArrayFormula, ["D1"]))),
    // 広がった配列数式も同じ
    ("J2:K2", Some((ArrayFormula, ["J1"]))),
    // 1 セルのこぼれる式と配列数式は、左上なら塞がない
    ("H1:I1", None),
    ("H3:I4", None),
    // 左上でなければ、ふつうの式と同じく中身として塞ぐ
    ("G1:H1", Some((Filled, ["H1"]))),
    ("G3:H3", Some((Filled, ["H3"]))),
  ]
  for c in cases {
    let got = s
      .sheet()
      .merge_blocker(rng(c.0))
      .map(b => (b.kind, b.cells.map(x => x.to_a1())))
    assert_eq(got, c.1, msg=c.0)
  }
}

///|
test "固定とオートフィルター" {
  let s = @core.SheetDraft::new("S")
  assert_eq(s.sheet().set_freeze(Some({ rows: 3, cols: 2, })), Ok(()))
  assert_eq(s.sheet().freeze(), Some({ rows: 3, cols: 2, }))
  for bad in [(-1, 0), (0, -1), (0, 0)] {
    let (rows, cols) = bad
    assert_true(s.sheet().set_freeze(Some({ rows, cols, })) is Err(_))
  }
  assert_eq(s.sheet().freeze(), Some({ rows: 3, cols: 2, }))
  assert_eq(
    s.set_auto_filter(Some({ range: rng("A3:F100"), columns: [], })),
    Ok(()),
  )
  assert_eq(
    s.sheet().auto_filter(),
    Some({ range: rng("A3:F100"), columns: [], }),
  )
  let bad : @core.Range = {
    start: { row: 0, col: 0, },
    end: { row: 0, col: -1, },
  }
  assert_true(s.set_auto_filter(Some({ range: bad, columns: [], })) is Err(_))
}

///|
test "シートの名前" {
  let wb = @core.Workbook::new()
  let added = (name : String) => {
    wb.add_sheet(@core.SheetDraft::new(name)).map(_ => wb.sheets().length() - 1)
  }
  assert_eq(added("Plan"), Ok(0))
  assert_eq(added("Data"), Ok(1))
  let cases : Array[(String, Result[Int32, @core.ModelError])] = [
    ("plan", Err(DuplicateSheetName("plan"))),
    ("", Err(InvalidSheetName(""))),
    ("a/b", Err(InvalidSheetName("a/b"))),
    ("a[1]", Err(InvalidSheetName("a[1]"))),
    ("'x", Err(InvalidSheetName("'x"))),
    ("x".repeat(32), Err(InvalidSheetName("x".repeat(32)))),
    ("x".repeat(31), Ok(2)),
  ]
  for case in cases {
    let (name, want) = case
    assert_eq(added(name), want)
  }
  assert_eq(wb.sheet("DATA").map(fn(s) { s.name() }), Some("Data"))
  assert_eq(wb.sheet_index("data"), Some(1))
  assert_eq(
    wb.setup_writer().rename_sheet(1, "PLAN"),
    Err(DuplicateSheetName("PLAN")),
  )
  assert_eq(wb.setup_writer().rename_sheet(0, "PLAN"), Ok(())) // 自分の名前の大文字小文字だけ変えるのはよい
  assert_eq(wb.setup_writer().rename_sheet(1, "Tasks"), Ok(()))
  assert_eq(wb.sheets().map(fn(s) { s.name() }), [
    "PLAN",
    "Tasks",
    "x".repeat(31),
  ])
  assert_true(wb.setup_writer().rename_sheet(9, "Z") is Err(OutOfBounds(_)))
}

///|
test "セルを書式で表示する" {
  let wb = @core.Workbook::new()
  let st = wb.styles
  st.set_num_fmt(164, "m\"/\"d\"(\"ddd\")\"")
  st.cell_formats.push(
    @core.CellFormat::new(num_fmt_id=164, font_id=0, fill_id=0),
  ) // 1
  st.cell_formats.push(
    @core.CellFormat::new(num_fmt_id=3, font_id=0, fill_id=0),
  ) // 2
  st.cell_formats.push(
    @core.CellFormat::new(num_fmt_id=200, font_id=0, fill_id=0),
  ) // 3: 無い番号
  let s = wb.add_sheet(@core.SheetDraft::new("S")).unwrap()
  let w = wb.setup_writer()
  let put = fn(a1, v, style) {
    let _ = w.set(s, at(a1), @core.Cell::new(v, style~))
  }
  put("A1", @core.Value::Number(45292.0), 1)
  put("A2", Number(1234567.0), 2)
  put("A3", Number(1.0), 3)
  put("A4", Text("x"), 0)
  let cases : Array[(String, Result[String, @core.NumFmtError])] = [
    ("A1", Ok("1/1(Mon)")),
    ("A2", Ok("1,234,567")),
    ("A3", Err(Invalid("表示の形式の番号 200 が numFmts に無い"))),
    ("A4", Ok("x")),
    ("B9", Ok("")),
  ]
  for case in cases {
    let (a1, want) = case
    assert_eq(wb.display(s, at(a1)).map(fn(d) { d.text }), want)
  }
  // 1904 年基準では、日付の書式のときだけ 1462 日ずらす。
  wb.set_date_system(Date1904)
  put("A1", Number(45292.0 - 1462.0), 1)
  assert_eq(wb.display(s, at("A1")).map(fn(d) { d.text }), Ok("1/1(Mon)"))
  assert_eq(wb.display(s, at("A2")).map(fn(d) { d.text }), Ok("1,234,567"))
  // 書式を書き換えたら、読んだ写しも変わる。
  st.set_num_fmt(164, "yyyy")
  assert_eq(wb.display(s, at("A1")).map(fn(d) { d.text }), Ok("2024"))
  assert_eq(st.custom_num_fmts(), [(164, "yyyy")])
}

///|
test "1,200 行 × 700 列のシートを持つ" {
  let s = @core.SheetDraft::new("Gantt")
  for r in 0..<1200 {
    for c in 0..<700 {
      let _ = s.set({ row: r, col: c, }, @core.Cell::new(Empty, style=1))
    }
  }
  assert_eq(s.sheet().cell_count(), 840000)
  assert_eq(s.sheet().used_range().map(fn(r) { r.to_a1() }), Some("A1:ZX1200"))
  assert_eq(
    s.sheet().get({ row: 1199, col: 699, }).map(fn(c) { c.style }),
    Some(1),
  )
  assert_eq(s.sheet().cells().count(), 840000)
}

///|
test "1904 年基準でも経過時間はずらさない" {
  let wb = @core.Workbook::new()
  wb.set_date_system(Date1904)
  let st = wb.styles
  st.cell_formats.push(
    @core.CellFormat::new(num_fmt_id=46, font_id=0, fill_id=0),
  ) // 1: [h]:mm:ss
  st.cell_formats.push(
    @core.CellFormat::new(num_fmt_id=14, font_id=0, fill_id=0),
  ) // 2: m/d/yyyy
  let s = wb.add_sheet(@core.SheetDraft::new("S")).unwrap()
  let w = wb.setup_writer()
  let _ = w.set(s, at("A1"), @core.Cell::new(Number(1.5), style=1))
  let _ = w.set(s, at("A2"), @core.Cell::new(Number(0.0), style=2))
  let cases = [("A1", "36:00:00"), ("A2", "1/1/1904")]
  for case in cases {
    let (a1, want) = case
    assert_eq(wb.display(s, at(a1)).map(fn(d) { d.text }), Ok(want))
  }
}

///|
test "東アジアの組み込みの番号は未対応として返す" {
  let st = @core.StyleTable::new()
  let cases : Array[(Int32, Bool)] = [
    (27, true),
    (36, true),
    (50, true),
    (81, true),
    (82, false),
    (200, false),
  ]
  for case in cases {
    let (id, unsupported) = case
    st.cell_formats.push(
      @core.CellFormat::new(num_fmt_id=id, font_id=0, fill_id=0),
    )
    let r = st.num_fmt_of(st.cell_formats.length() - 1)
    assert_eq((id, r is Err(Unsupported(_))), (id, unsupported))
    assert_eq((id, r is Err(Invalid(_))), (id, !unsupported))
  }
}

///|
test "名前の定義" {
  let wb = @core.Workbook::new()
  let _ = wb.add_sheet(@core.SheetDraft::new("A"))
  let _ = wb.add_sheet(@core.SheetDraft::new("B"))
  let name = fn(n : String, scope : Int32?) -> @core.DefinedName {
    { name: n, local_sheet: scope, formula: "A!$A$1", hidden: false, }
  }
  let cases : Array[(@core.DefinedName, Result[Unit, @core.ModelError])] = [
    (name("List", None), Ok(())),
    (name("list", None), Err(DuplicateDefinedName("list"))),
    (name("List", Some(0)), Ok(())), // シートの名前は、ブックの名前と同じでもよい
    (name("LIST", Some(0)), Err(DuplicateDefinedName("LIST"))),
    (name("List", Some(1)), Ok(())),
    (name("X", Some(2)), Err(OutOfBounds("definedName X の localSheetId 2"))),
  ]
  for case in cases {
    let (d, want) = case
    assert_eq(wb.add_defined_name(d), want)
  }
  assert_eq(wb.defined_names().length(), 3)
}

///|
test "条件付き書式と入力規則の範囲を確かめる" {
  let s = @core.SheetDraft::new("S")
  let bad : @core.Range = {
    start: { row: 0, col: 0, },
    end: { row: @core.MAX_ROWS, col: 0, },
  }
  let cases : Array[(Array[@core.Range], Result[Unit, @core.ModelError])] = [
    ([rng("A1:B2")], Ok(())),
    ([], Err(EmptyRanges)),
    ([rng("A1"), bad], Err(OutOfBounds(bad.to_a1()))),
  ]
  for case in cases {
    let (ranges, want) = case
    assert_eq(s.sheet().add_conditional_format({ ranges, rules: [], }), want)
    assert_eq(
      s
      .sheet()
      .add_validation({
        ranges,
        kind: AnyValue,
        allow_blank: true,
        show_dropdown: true,
        error_style: Stop,
        show_prompt: false,
        show_error: false,
        prompt: None,
        error: None,
      }),
      want,
    )
  }
  assert_eq(s.sheet().conditional_formats().length(), 1)
  assert_eq(s.sheet().validations().length(), 1)
}

///|
test "式を種類と一緒に持つ" {
  let s = @core.SheetDraft::new("S")
  let cases : Array[(String, @core.Formula)] = [
    ("A1", @core.Formula::normal("B1+1")),
    ("C1", { text: "TRANSPOSE(A1:A3)", kind: Array(rng("C1:E1")), }),
  ]
  for case in cases {
    let (a1, f) = case
    let _ = s.set(at(a1), @core.Cell::new(Number(1.0), formula=f))
    assert_eq(s.sheet().get(at(a1)).map(fn(c) { c.formula }), Some(Some(f)))
  }
}

///|
test "StyleTable::with_num_fmt: 表示の形式だけを替えた書式を足し、同じ元と形式なら同じ番号" {
  let st = @core.StyleTable::new()
  st.cell_formats.push(
    @core.CellFormat::new(font_id=1, border_id=2, horizontal=Center),
  )
  let a = st.with_num_fmt(1, 14).value
  assert_eq(a, 2)
  assert_eq(
    st.cell_formats[a],
    @core.CellFormat::new(
      num_fmt_id=14,
      font_id=1,
      border_id=2,
      horizontal=Center,
    ),
  )
  assert_eq(st.derived_from(a), Some(1))
  // (元, 形式, 期待する番号)
  let cases : Array[(Int32, Int32, Int32)] = [
    (1, 14, 2),
    (1, 22, 3),
    (0, 14, 4),
    // 表に無い番号は 0 番を元にする
    (99, 14, 4),
    (-1, 22, 5),
  ]
  for c in cases {
    assert_eq(st.with_num_fmt(c.0, c.1).value, c.2, msg="\{c.0} \{c.1}")
  }
  assert_eq(st.derived_from(0), None)
  assert_eq(st.derived_from(1), None)
}

///|
test "Sheet::set_column_width: 掛かる列の情報を分けて幅だけを替え、情報の無い列には幅だけを足す" {
  let col = (min : Int32, max : Int32, width : Double?, style : Int32?) => {
    let c : @core.ColumnInfo = {
      min,
      max,
      width,
      hidden: false,
      style,
      outline_level: 0,
      collapsed: false,
    }
    c
  }
  // (名前, min, max, 幅, 期待する列の情報)。元は B:D（幅 10、書式 1）と F（幅 8）
  let cases : Array[(String, Int32, Int32, Double?, Array[@core.ColumnInfo])] = [
    (
      "内側",
      2,
      2,
      Some(20.0),
      [
        col(1, 1, Some(10.0), Some(1)),
        col(2, 2, Some(20.0), Some(1)),
        col(3, 3, Some(10.0), Some(1)),
        col(5, 5, Some(8.0), None),
      ],
    ),
    (
      "またぐ",
      3,
      6,
      Some(5.0),
      [
        col(1, 2, Some(10.0), Some(1)),
        col(3, 3, Some(5.0), Some(1)),
        col(4, 4, Some(5.0), None),
        col(5, 5, Some(5.0), None),
        col(6, 6, Some(5.0), None),
      ],
    ),
    (
      "既定に戻すと、幅だけの情報は消え、書式のある列は残す",
      0,
      5,
      None,
      [col(1, 3, None, Some(1))],
    ),
  ]
  for c in cases {
    let s = @core.SheetDraft::new("S")
    s.add_columns(col(1, 3, Some(10.0), Some(1))).unwrap()
    s.add_columns(col(5, 5, Some(8.0), None)).unwrap()
    s.sheet().set_column_width(c.1, c.2, c.3).unwrap()
    assert_eq(s.sheet().columns(), c.4, msg=c.0)
  }
  assert_true(
    @core.SheetDraft::new("S").sheet().set_column_width(3, 2, Some(1.0))
    is Err(_),
  )
  assert_true(
    @core.SheetDraft::new("S")
    .sheet()
    .set_column_width(0, @core.MAX_COLS, Some(1.0))
    is Err(_),
  )
}

///|
test "Sheet::set_sizes と set_styles: 1 つでもシートの外なら何も替えずに断り、通れば全部を当てる" {
  let s = @core.SheetDraft::new("S")
  let sizes : Array[@core.SizeChange] = [
    RowHeight(first=0, last=1, height=Some(Custom(30.0))),
    ColumnWidth(min=2, max=2, width=Some(9.0)),
  ]
  let outside : Array[@core.SizeChange] = [
    ..sizes,
    RowHeight(first=0, last=@core.MAX_ROWS, height=None),
  ]
  assert_true(s.sheet().set_sizes(outside) is Err(OutOfBounds(_)))
  assert_eq(
    (s.sheet().row_height_kind(0), s.sheet().column_width(2)),
    (None, None),
  )
  assert_eq(s.sheet().set_sizes(sizes), Ok(()))
  assert_eq(
    (
      s.sheet().row_height_kind(1),
      s.sheet().column_width(2),
      s.sheet().column_width(3),
    ),
    (Some(Custom(30.0)), Some(9.0), None),
  )
  let far = @core.CellRef::{ row: @core.MAX_ROWS, col: 0, }
  assert_true(
    s.sheet().set_styles([(at("A1"), style_id(2)), (far, style_id(2))])
    is Err(OutOfBounds(_)),
  )
  assert_eq(s.sheet().get(at("A1")), None)
  assert_eq(
    s.sheet().set_styles([(at("A1"), style_id(2)), (at("B2"), style_id(3))]),
    Ok(()),
  )
  assert_eq([at("A1"), at("B2")].map(a => s.sheet().get(a).map(c => c.style)), [
    Some(2),
    Some(3),
  ])
}

///|
test "Sheet::set_row_height: 高さだけを替え、既定だけになった行は情報を持たない" {
  let s = @core.SheetDraft::new("S")
  s
  .set_row_info(
    1,
    Some({
      height: Some(Custom(20.0)),
      hidden: true,
      style: None,
      outline_level: 0,
      collapsed: false,
    }),
  )
  .unwrap()
  s
  .set_row_info(
    2,
    Some({
      height: Some(Custom(20.0)),
      hidden: false,
      style: None,
      outline_level: 0,
      collapsed: false,
    }),
  )
  .unwrap()
  s.sheet().set_row_height(0, 3, Some(Custom(30.0))).unwrap()
  assert_eq(
    s.sheet().rows_with_info().map(p => (p.0, p.1.height, p.1.hidden)),
    [
      (0, Some(Custom(30.0)), false),
      (1, Some(Custom(30.0)), true),
      (2, Some(Custom(30.0)), false),
      (3, Some(Custom(30.0)), false),
    ],
  )
  s.sheet().set_row_height(0, 3, None).unwrap()
  assert_eq(
    s.sheet().rows_with_info().map(p => (p.0, p.1.height, p.1.hidden)),
    [(1, None, true)],
  )
  assert_true(s.sheet().set_row_height(2, 1, None) is Err(_))
}

///|
test "CellRef の比べ方は、行、列の順" {
  // (前, 後)
  let cases = [("B1", "A2"), ("A1", "B1"), ("Z9", "A10"), ("XFD1", "A2")]
  for c in cases {
    assert_true(at(c.0) < at(c.1), msg="\{c.0} < \{c.1}")
  }
  assert_eq(Compare::compare(at("C3"), at("C3")), 0)
  // 欄を入れ替えると落ちる（view の diff、web の fill、xlsx の並べ、top_left が derive の欄の順に頼る）
  let earlier : @core.CellRef = { row: 0, col: 5, }
  let later : @core.CellRef = { row: 1, col: 0, }
  assert_true(earlier < later)
}
