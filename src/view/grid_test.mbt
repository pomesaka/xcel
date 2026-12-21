///|
test "SheetShape: 大きさ、固定、結合" {
  let wb = @core.Workbook::new()
  let st = wb.styles
  st.fonts.push({ ..@core.Font::default(), bold: true, })
  st.fills.push(Solid(Rgb(0xFF0000)))
  st.cell_formats.push(
    @core.CellFormat::new(num_fmt_id=0, font_id=1, fill_id=2),
  ) // 1: 太字で赤
  st.cell_formats.push(
    @core.CellFormat::new(num_fmt_id=0, font_id=1, fill_id=0),
  ) // 2: 太字だけ
  let s = @core.SheetDraft::new("S")
  let put = fn(a1 : String, v : @core.Value, style : Int32) {
    s
    .set(@core.CellRef::parse(a1).unwrap(), @core.Cell::new(v, style~))
    .unwrap()
  }
  put("A1", Text("見出し"), 1)
  put("B2", Empty, 1) // 塗りだけのセルは出す
  put("C3", Empty, 2) // 塗りも値も無いセルは出さない
  put("B3", Number(1.5), 0)
  s
  .add_columns({
    min: 1,
    max: 2,
    width: Some(20.0),
    hidden: false,
    style: None,
    outline_level: 0,
    collapsed: false,
  })
  .unwrap()
  s
  .set_row_info(
    2,
    Some({
      height: Some(Custom(30.0)),
      hidden: false,
      style: None,
      outline_level: 0,
      collapsed: false,
    }),
  )
  .unwrap()
  s.sheet().set_freeze(Some({ rows: 5, cols: 1, })).unwrap()
  s.add_merge(@core.Range::parse("A7:C8").unwrap()).unwrap()
  let _ = wb.add_sheet(s)
  let want : Json = {
    "name": "S",
    "rows": 8, // 結合の最後の行まで
    "cols": 3,
    "default_row_height": 15,
    "default_col_width": null,
    "col_widths": [[1, 2, 20]],
    "row_heights": [[2, 30]],
    "hidden_rows": [],
    "hidden_cols": [],
    "freeze": [5, 1],
    "merges": [[6, 0, 7, 2]],
    "filter": null,
    "chunk": [64, 32],
  }
  let got = @view.SheetShape::of_sheet(s.sheet())
  assert_eq(got.to_json(), want)
  // 画面が読む of_json で同じ値に戻る
  assert_eq(@view.SheetShape::of_json(got.to_json()), Ok(got))
}

///|
test "SheetShape: オートフィルターは filter_to_json の形で入る" {
  let s = @core.SheetDraft::new("F")
  let f : @core.AutoFilter = {
    range: @core.Range::parse("B2:D9").unwrap(),
    columns: [{ col: 1, criterion: Values(values=["x"], blank=true), }],
  }
  s.set_auto_filter(Some(f)).unwrap()
  assert_eq(
    @view.SheetShape::of_sheet(s.sheet()).filter,
    @view.filter_to_json(f),
  )
  let shape = @view.SheetShape::of_sheet(s.sheet())
  assert_eq(@view.SheetShape::of_json(shape.to_json()), Ok(shape))
}

///|
test "SheetShape: 空のシート、非表示の行と列" {
  let empty = @core.SheetDraft::new("E")
  let j = @view.SheetShape::of_sheet(empty.sheet())
  assert_eq((j.rows, j.cols), (0, 0))
  let s = @core.SheetDraft::new("S")
  s.set({ row: 0, col: 0, }, @core.Cell::new(Text("a"))).unwrap()
  s
  .set_row_info(
    3,
    Some({
      height: None,
      hidden: true,
      style: None,
      outline_level: 0,
      collapsed: false,
    }),
  )
  .unwrap()
  s
  .add_columns({
    min: 2,
    max: 4,
    width: None,
    hidden: true,
    style: None,
    outline_level: 0,
    collapsed: false,
  })
  .unwrap()
  let j = @view.SheetShape::of_sheet(s.sheet())
  assert_eq(j.hidden_rows, [3])
  assert_eq(j.hidden_cols, [(2, 4)])
  assert_eq(j.merges, [])
  assert_eq(@view.SheetShape::of_json(j.to_json()), Ok(j))
}

///|
test "SheetShape::of_json: 欠けた欄と形の違う欄は失敗にする" {
  let s = @core.SheetDraft::new("S")
  s.set({ row: 0, col: 0, }, @core.Cell::new(Text("a"))).unwrap()
  let good = @view.SheetShape::of_sheet(s.sheet()).to_json()
  let change = (key : String, v : Json?) => {
    guard good is Object(o) else { return Json::null() }
    let o = o.copy()
    match v {
      Some(j) => o[key] = j
      None => o.remove(key)
    }
    Json::object(o)
  }
  // (行, 返事)
  let bad : Array[(String, Json)] = [
    ("rows が無い", change("rows", None)),
    ("default_row_height が無い", change("default_row_height", None)),
    ("default_col_width が文字", change("default_col_width", Some("8"))),
    ("freeze の数が足りない", change("freeze", Some([1]))),
    ("merges の項目が 3 つ", change("merges", Some([[0, 0, 1]]))),
    ("col_widths の項目が 2 つ", change("col_widths", Some([[0, 1]]))),
    ("filter が無い", change("filter", None)),
    ("hidden_rows が無い", change("hidden_rows", None)),
    ("name が無い", change("name", None)),
    ("row_heights の項目が 1 つ", change("row_heights", Some([[2]]))),
    ("hidden_cols の項目が文字", change("hidden_cols", Some(["B:C"]))),
    ("chunk が無い", change("chunk", None)),
  ]
  for c in bad {
    assert_true(@view.SheetShape::of_json(c.1) is Err(_), msg=c.0)
  }
}

///|
test "cell_align: 書式の揃えが標準なら値の型、ほかは近い揃え" {
  let cases : Array[(@core.HAlign, @core.Value, @view.Align)] = [
    (General, Number(1.0), Right),
    (General, Text("a"), Left),
    (Left, Number(1.0), Left),
    (Center, Number(1.0), Center),
    (CenterContinuous, Text("a"), Center),
    (Right, Text("a"), Right),
    (Fill, Number(1.0), Left),
    (Justify, Text("a"), Left),
    (Distributed, Text("a"), Left),
  ]
  for i, c in cases {
    assert_eq(@view.cell_align(c.0, c.1), c.2, msg="case \{i}")
  }
}

///|
test "general_align: 値の型で揃える" {
  let cases : Array[(@core.Value, @view.Align)] = [
    (Number(1.0), Right),
    (Text("a"), Left),
    (Bool(true), Center),
    (Error(NA), Center),
    (Empty, Left),
  ]
  for c in cases {
    assert_eq((c.0, @view.general_align(c.0)), (c.0, c.1))
  }
}

///|
/// grid_chunk のテストのブック。書式 1 は太字で斜体、2 は赤の塗り、3 は日付、4 は文字の色が青、5 は折り返す。
fn chunk_book() -> (@core.Workbook, @core.Sheet) {
  let wb = @core.Workbook::new()
  let st = wb.styles
  st.fonts.push({ ..@core.Font::default(), bold: true, italic: true, }) // 1
  st.fonts.push({ ..@core.Font::default(), color: Some(Rgb(0x0000FF)), }) // 2
  st.fills.push(Solid(Rgb(0xFF0000))) // 2
  st.cell_formats.push(
    @core.CellFormat::new(num_fmt_id=0, font_id=1, fill_id=0),
  ) // 1
  st.cell_formats.push(
    @core.CellFormat::new(num_fmt_id=0, font_id=0, fill_id=2),
  ) // 2
  st.cell_formats.push(
    @core.CellFormat::new(num_fmt_id=14, font_id=0, fill_id=0),
  ) // 3
  st.cell_formats.push(
    @core.CellFormat::new(num_fmt_id=0, font_id=2, fill_id=0),
  ) // 4
  st.cell_formats.push(@core.CellFormat::new(wrap=true)) // 5
  st.cell_formats.push(@core.CellFormat::new(vertical=Top)) // 6
  st.cell_formats.push(@core.CellFormat::new(vertical=Center)) // 7
  st.cell_formats.push(@core.CellFormat::new(vertical=Justify)) // 8
  st.cell_formats.push(@core.CellFormat::new(vertical=Distributed)) // 9
  st.cell_formats.push(@core.CellFormat::new(vertical=Center, wrap=true)) // 10
  st.dxfs.push({
    num_fmt: None,
    bold: Some(true),
    italic: None,
    font_color: Some(Rgb(0x00FF00)),
    fill: Some(Solid(Rgb(0x0000FF))),
  })
  let s = @core.SheetDraft::new("S")
  let _ = wb.add_sheet(s)
  (wb, s.sheet())
}

///|
fn cell_of(j : Json, r : Int32, c : Int32) -> @view.ChunkCell? {
  let cells = chunk_cells(j)
  cells.search_by(d => d.row == r && d.col == c).map(i => cells[i])
}

///|
/// 塊のセルを each_chunk_cell で読み、行、列の順に並べる。
fn chunk_cells(j : Json) -> Array[@view.ChunkCell] {
  let out = []
  @view.each_chunk_cell(j, d => out.push(d))
  out.sort_by((a, b) => {
    if a.row != b.row {
      a.row - b.row
    } else {
      a.col - b.col
    }
  })
  out
}

///|
test "grid_chunk: 1 つのセルの文字、塗り、文字の色、flags" {
  let (wb, s) = chunk_book()
  let put = fn(a1 : String, v : @core.Value, f : String?, style : Int32) {
    wb
    .setup_writer()
    .set(
      s,
      @core.CellRef::parse(a1).unwrap(),
      @core.Cell::new(v, formula?=f.map(@core.Formula::normal), style~),
    )
    .unwrap()
  }
  // (番地, 値, 式, 書式, 期待する (文字, 塗り, 文字の色, flags))
  let cases : Array[
    (String, @core.Value, String?, Int32, (String, String?, String?, Int32)),
  ] = [
    ("A1", Text("見出し"), None, 1, ("見出し", None, None, 3)),
    ("A2", Number(1.5), None, 0, ("1.5", None, None, 20)),
    ("A3", Number(46441.0), None, 3, ("2/23/2027", None, None, 20)),
    ("A4", Bool(true), None, 0, ("TRUE", None, None, 8)),
    ("A5", Error(Div0), None, 0, ("#DIV/0!", None, None, 8)),
    ("A6", Text("x"), Some("\"x\""), 0, ("x", None, None, 0)),
    ("A7", Number(2.0), Some("1+1"), 0, ("2", None, None, 20)),
    ("A8", Text("青"), None, 4, ("青", None, Some("#0000FF"), 0)),
    ("A9", Empty, None, 2, ("", Some("#FF0000"), None, 0)),
    ("A10", Text("a\nb"), None, 5, ("a\nb", None, None, 32)),
  ]
  for c in cases {
    put(c.0, c.1, c.2, c.3)
  }
  put("A11", Empty, None, 1) // 太字だけで値も塗りも無い
  let j = @view.grid_chunk(
    wb,
    s,
    @core.Range::parse("A1:A11").unwrap(),
    { theme: [], indexed: None, },
    None,
  )
  for i, c in cases {
    let got = cell_of(j, i, 0).map(d => (d.text, d.fill, d.color, d.flags))
    assert_eq((c.0, got), (c.0, Some(c.4)))
  }
  assert_eq(cell_of(j, 10, 0), None)
}

///|
test "grid_chunk: xf の縦の揃えを flags に入れ、描き分けない揃えは近いものにする" {
  let (wb, s) = chunk_book()
  // (書式, 期待する縦の揃えのビット, 読み戻した縦の揃え)
  let cases : Array[(Int32, Int32, @core.VAlign)] = [
    (0, 0, Bottom),
    (6, 256, Top),
    (7, 128, Center),
    // 両端揃えは上、均等割り付けは中央に描く
    (8, 256, Top),
    (9, 128, Center),
  ]
  for i, c in cases {
    wb
    .setup_writer()
    .set(s, { row: i, col: 0, }, @core.Cell::new(Text("t"), style=c.0))
    .unwrap()
  }
  let j = @view.grid_chunk(
    wb,
    s,
    @core.Range::parse("A1:A5").unwrap(),
    { theme: [], indexed: None, },
    None,
  )
  for i, c in cases {
    let flags = cell_of(j, i, 0).unwrap().flags
    assert_eq(flags & (3 << @view.FLAG_VALIGN_SHIFT), c.1, msg="xf \{c.0}")
    assert_eq(@view.valign_of_flags(flags), c.2, msg="xf \{c.0}")
  }
}

///|
test "grid_chunk: range の外のセルは入れない" {
  let (wb, s) = chunk_book()
  for a1 in ["B2", "C3", "D2", "B4"] {
    wb
    .setup_writer()
    .set(s, @core.CellRef::parse(a1).unwrap(), @core.Cell::new(Text(a1)))
    .unwrap()
  }
  // 範囲は B2:C3。右下の端は入り、1 つ外（列の D2、行の B4）は入らない
  let j = @view.grid_chunk(
    wb,
    s,
    @core.Range::parse("B2:C3").unwrap(),
    { theme: [], indexed: None, },
    None,
  )
  assert_eq(chunk_cells(j).map(d => d.text), ["B2", "C3"])
}

///|
test "grid_chunk: 条件付き書式をセルの書式より優先して重ねる" {
  let (wb, s) = chunk_book()
  wb
  .setup_writer()
  .set(
    s,
    @core.CellRef::parse("A1").unwrap(),
    @core.Cell::new(Text("a"), style=2),
  )
  .unwrap() // 赤の塗り
  wb
  .setup_writer()
  .set(s, @core.CellRef::parse("A2").unwrap(), @core.Cell::new(Text("b")))
  .unwrap()
  s
  .add_conditional_format({
    ranges: [@core.Range::parse("A1:A3").unwrap()],
    rules: [
      {
        kind: Expression("TRUE"),
        priority: 1,
        stop_if_true: false,
        dxf: Some(0),
      },
    ],
  })
  .unwrap()
  let ev : @core.CfEvaluator = { eval: fn(_f, _o, _a) { Ok(Bool(true)) }, }
  let range = @core.Range::parse("A1:B3").unwrap()
  let colors : @core.ColorContext = { theme: [], indexed: None, }
  let j = @view.grid_chunk(
    wb,
    s,
    range,
    colors,
    Some((@core.CfPlan::new(s), ev)),
  )
  let look = (d : @view.ChunkCell) => {
    (d.row, d.col, d.text, d.fill, d.color, d.flags)
  }
  assert_eq(chunk_cells(j).map(look), [
    (0, 0, "a", Some("#0000FF"), Some("#00FF00"), 1), // 赤の上に青、太字が立つ
    (1, 0, "b", Some("#0000FF"), Some("#00FF00"), 1),
    (2, 0, "", Some("#0000FF"), Some("#00FF00"), 1), // 値も書式も無いセルにも塗りが付く
  ])
  // cf が None ならセルの書式だけ
  let j = @view.grid_chunk(wb, s, range, colors, None)
  assert_eq(chunk_cells(j).map(look), [
    (0, 0, "a", Some("#FF0000"), None, 0),
    (1, 0, "b", None, None, 0),
  ])
}

///|
test "grid_chunk: 罫線のあるセルは、値が無くても xf に borders の位置を持ち、同じ罫線は 1 回だけ送る" {
  let (wb, s) = chunk_book()
  let st = wb.styles
  st.borders.push({
    left: None,
    right: None,
    top: Some({ style: Thin, color: None, }),
    bottom: Some({ style: Double, color: Some(Rgb(0xFF00FF00)), }),
  })
  st.cell_formats.push(@core.CellFormat::new(border_id=st.borders.length() - 1))
  let double = st.cell_formats.length() - 1
  st.borders.push({
    left: Some({ style: Medium, color: None, }),
    right: None,
    top: None,
    bottom: None,
  })
  st.cell_formats.push(@core.CellFormat::new(border_id=st.borders.length() - 1))
  let medium = st.cell_formats.length() - 1
  // A1 と C1 は同じ罫線、B1 は別の罫線、D1 は罫線が無い
  for p in [("A1", double), ("B1", medium), ("C1", double), ("D1", 1)] {
    wb
    .setup_writer()
    .set(
      s,
      @core.CellRef::parse(p.0).unwrap(),
      @core.Cell::new(Text("x"), style=p.1),
    )
    .unwrap()
  }
  let j = @view.grid_chunk(
    wb,
    s,
    @core.Range::parse("A1:D1").unwrap(),
    { theme: [], indexed: None, },
    None,
  )
  let at = fn(c : Int32) { cell_of(j, 0, c).map(d => d.border) }
  assert_eq([at(0), at(1), at(2), at(3)], [
    Some(Some(0)),
    Some(Some(1)),
    Some(Some(0)),
    Some(None),
  ])
  guard j is Object(o) else { fail("not an object") }
  assert_eq(
    o.get("borders"),
    Some([
      [[1, 0, "#000000"], null, [3, 5, "#00FF00"], null],
      [null, null, null, [2, 0, "#000000"]],
    ]),
  )
}

///|
test "border_json: 線の種類ごとの太さと描き方" {
  // (線の種類, 太さ, 描き方)
  let cases : Array[(@core.LineStyle, Int32, Int32)] = [
    (Thin, 1, 0),
    (Medium, 2, 0),
    (Thick, 3, 0),
    (Hair, 1, 1),
    (Dotted, 1, 1),
    (Dashed, 1, 2),
    (DashDot, 1, 3),
    (DashDotDot, 1, 4),
    (Double, 3, 5),
    (MediumDashed, 2, 2),
    (MediumDashDot, 2, 3),
    (SlantDashDot, 2, 3),
    (MediumDashDotDot, 2, 4),
  ]
  for i, c in cases {
    let b = {
      ..@core.Border::none(),
      left: Some({ style: c.0, color: None, }),
    }
    let j = @view.border_json(b, { theme: [], indexed: None, })
    assert_eq(
      j,
      [null, null, null, [c.1.to_double(), c.2.to_double(), "#000000"]],
      msg="case \{i}",
    )
  }
}

///|
test "grid_chunk: 値も書式も無くメモだけのセルも、FLAG_NOTE を付けて出す" {
  let (wb, s) = chunk_book()
  let memo : @core.Note = Memo({ author: "x", at: None, text: "n", })
  wb
  .setup_writer()
  .set(
    s,
    @core.CellRef::parse("B2").unwrap(),
    @core.Cell::new(Empty, note=memo),
  )
  .unwrap()
  wb
  .setup_writer()
  .set(s, @core.CellRef::parse("C2").unwrap(), @core.Cell::new(Text("v")))
  .unwrap()
  let j = @view.grid_chunk(
    wb,
    s,
    @core.Range::parse("A1:D4").unwrap(),
    { theme: [], indexed: None, },
    None,
  )
  assert_eq(chunk_cells(j).map(d => d.flags & @view.FLAG_NOTE), [
    @view.FLAG_NOTE,
    0,
  ])
}

///|
test "grid_chunk: 文字の無い同じ xf のセルは、同じ行で続く間だけ runs の 1 件にまとめる" {
  let (wb, s) = chunk_book()
  // 書式 2 は赤の塗り、書式 1 は太字（塗りが無いので文字が無ければ入らない）
  let red = 2
  let memo : @core.Note = Memo({ author: "x", at: None, text: "n", })
  let cases : Array[(String, @core.Value, Int32, @core.Note?)] = [
    ("A1", Empty, red, None),
    ("B1", Empty, red, None),
    ("C1", Text("x"), red, None), // 文字があるので切れる
    ("D1", Empty, red, None),
    ("E1", Empty, red, Some(memo)), // メモがあるので切れる
    ("F1", Empty, red, None),
    ("H1", Empty, red, None), // G1 が空いているので切れる
    ("A2", Empty, red, None), // 行が替わると切れる
  ]
  for p in cases {
    wb
    .setup_writer()
    .set(
      s,
      @core.CellRef::parse(p.0).unwrap(),
      @core.Cell::new(p.1, style=p.2, note?=p.3),
    )
    .unwrap()
  }
  let j = @view.grid_chunk(
    wb,
    s,
    @core.Range::parse("A1:H2").unwrap(),
    { theme: [], indexed: None, },
    None,
  )
  guard j is Object(o) else { fail("not an object") }
  assert_eq(
    o.get("runs"),
    Some([
      [0, 0, 1, red],
      [0, 3, 3, red],
      [0, 5, 5, red],
      [0, 7, 7, red],
      [1, 0, 0, red],
    ]),
  )
  // xf の見た目は塊に 1 回だけ
  assert_eq(o.get("xfs"), Some({ "2": ["#FF0000", null, 0, null] }))
  // 広げると、まとめる前と同じセルが同じ見た目で出る
  assert_eq(chunk_cells(j).map(d => (d.row, d.col, d.text, d.fill)), [
    (0, 0, "", Some("#FF0000")),
    (0, 1, "", Some("#FF0000")),
    (0, 2, "x", Some("#FF0000")),
    (0, 3, "", Some("#FF0000")),
    (0, 4, "", Some("#FF0000")),
    (0, 5, "", Some("#FF0000")),
    (0, 7, "", Some("#FF0000")),
    (1, 0, "", Some("#FF0000")),
  ])
}

///|
test "grid_chunk: 条件付き書式で見た目が変わったセルだけが上書きを持ち、変わらなければ runs に入る" {
  let (wb, s) = chunk_book()
  // A1:A2 は赤の塗り。規則は A1 で真、A2 で偽
  for a1 in ["A1", "A2"] {
    wb
    .setup_writer()
    .set(s, @core.CellRef::parse(a1).unwrap(), @core.Cell::new(Empty, style=2))
    .unwrap()
  }
  s
  .add_conditional_format({
    ranges: [@core.Range::parse("A1:A2").unwrap()],
    rules: [
      {
        kind: Expression("TRUE"),
        priority: 1,
        stop_if_true: false,
        dxf: Some(0),
      },
    ],
  })
  .unwrap()
  let ev : @core.CfEvaluator = {
    eval: fn(_f, _o, at) { Ok(Bool(at.row == 0)) },
  }
  let j = @view.grid_chunk(
    wb,
    s,
    @core.Range::parse("A1:A2").unwrap(),
    { theme: [], indexed: None, },
    Some((@core.CfPlan::new(s), ev)),
  )
  guard j is Object(o) else { fail("not an object") }
  assert_eq(o.get("cells"), Some([[0, 0, "", 2, 0, ["#0000FF", "#00FF00", 1]]]))
  assert_eq(o.get("runs"), Some([[1, 0, 0, 2]]))
  assert_eq(chunk_cells(j).map(d => (d.fill, d.color, d.flags)), [
    (Some("#0000FF"), Some("#00FF00"), 1),
    (Some("#FF0000"), None, 0),
  ])
}

///|
test "each_chunk_cell: 上書きのあるセルも xf の折り返しと縦の揃えを残し、xfs に無い xf のセルは既定の見た目で文字を出す" {
  let (wb, s) = chunk_book()
  // 書式 5 は折り返す
  wb
  .setup_writer()
  .set(
    s,
    @core.CellRef::parse("A1").unwrap(),
    @core.Cell::new(Text("w"), style=5),
  )
  .unwrap()
  s
  .add_conditional_format({
    ranges: [@core.Range::parse("A1").unwrap()],
    rules: [
      {
        kind: Expression("TRUE"),
        priority: 1,
        stop_if_true: false,
        dxf: Some(0),
      },
    ],
  })
  .unwrap()
  let ev : @core.CfEvaluator = { eval: fn(_f, _o, _a) { Ok(Bool(true)) }, }
  let j = @view.grid_chunk(
    wb,
    s,
    @core.Range::parse("A1").unwrap(),
    { theme: [], indexed: None, },
    Some((@core.CfPlan::new(s), ev)),
  )
  assert_eq(
    cell_of(j, 0, 0).map(d => (d.fill, d.flags)),
    Some((Some("#0000FF"), @view.FLAG_BOLD | @view.FLAG_WRAP)),
  )
  // 縦の揃えも、上書きのあるセルで xf のまま残る（書式 10 は中央で折り返す）
  wb
  .setup_writer()
  .set(
    s,
    @core.CellRef::parse("A1").unwrap(),
    @core.Cell::new(Text("w"), style=10),
  )
  .unwrap()
  let j = @view.grid_chunk(
    wb,
    s,
    @core.Range::parse("A1").unwrap(),
    { theme: [], indexed: None, },
    Some((@core.CfPlan::new(s), ev)),
  )
  assert_eq(
    cell_of(j, 0, 0).map(d => d.flags),
    Some(@view.FLAG_BOLD | @view.FLAG_WRAP | @view.valign_flags(Center)),
  )
  // xfs に無い xf 7 を指すセル
  let lost : Json = { "xfs": {}, "cells": [[0, 1, "t", 7, 0]], "runs": [] }
  assert_eq(
    chunk_cells(lost).map(d => (d.col, d.text, d.fill, d.flags, d.border)),
    [(1, "t", None, 0, None)],
  )
}

///|
/// 塊の cells と runs の 1 件ずつを、比べやすい文字にする。
fn chunk_items(
  j : Json,
) -> (Array[String], Array[(Int32, Int32, Int32, Int32)]) {
  guard j is Object(o) else { return ([], []) }
  let cells = match o.get("cells") {
    Some(Array(a)) => a.map(c => c.stringify())
    _ => []
  }
  let runs = match o.get("runs") {
    Some(Array(a)) =>
      a.map(r => {
        guard r
          is Array([Number(a, ..), Number(b, ..), Number(c, ..), Number(d, ..)]) else {
          abort("runs の形")
        }
        (a.to_int(), b.to_int(), c.to_int(), d.to_int())
      })
    _ => []
  }
  (cells, runs)
}

///|
test "grid_chunk: 書式の帯のある塊は、セルを 1 つずつ見た塊と同じセルを出し、runs は続く同じ xf を 1 件にまとめる" {
  let mut seed = 7UL
  let rand = fn(n : Int32) {
    seed = seed * 6364136223846793005UL + 1442695040888963407UL
    ((seed >> 33).to_int() & 0x7fffffff) % n
  }
  let colors : @core.ColorContext = { theme: [], indexed: None, }
  let memo : @core.Note = Memo({ author: "x", at: None, text: "n", })
  for _ in 0..<30 {
    let (wb, s) = chunk_book()
    // 書式 0 と 1 は塗りも罫線も無いので、書式だけのセルは塊に出ない。書式 2 は赤の塗り
    for _ in 0..<40 {
      let at : @core.CellRef = { row: rand(6), col: rand(10), }
      let style = rand(3)
      let cell = match rand(10) {
        0 => @core.Cell::new(Text("x"), style~)
        1 => @core.Cell::new(Empty, style~, note=memo)
        2 =>
          @core.Cell::new(Empty, formula=@core.Formula::normal("\"\""), style~)
        _ => @core.Cell::new(Empty, style~)
      }
      wb.setup_writer().set(s, at, cell).unwrap()
    }
    let cf = if rand(2) == 0 {
      let r0 = rand(5)
      let c0 = rand(8)
      s
      .add_conditional_format({
        ranges: [
          { start: { row: r0, col: c0, }, end: { row: r0 + 1, col: c0 + 2, }, },
        ],
        rules: [
          {
            kind: Expression("TRUE"),
            priority: 1,
            stop_if_true: false,
            dxf: Some(0),
          },
        ],
      })
      .unwrap()
      let ev : @core.CfEvaluator = {
        eval: fn(_f, _o, at) { Ok(Bool(at.col % 2 == 0)) },
      }
      Some((@core.CfPlan::new(s), ev))
    } else {
      None
    }
    let range : @core.Range = {
      start: { row: 0, col: 1, },
      end: { row: 5, col: 8, },
    }
    let (cells, runs) = chunk_items(grid_chunk_of(wb, s, range, colors, cf))
    // セルを 1 つずつ取った塊を並べたもの
    let one_cells = []
    let one_runs = []
    for row in range.start.row..<=range.end.row {
      for col in range.start.col..<=range.end.col {
        let at : @core.CellRef = { row, col, }
        let (c, r) = chunk_items(
          grid_chunk_of(wb, s, { start: at, end: at, }, colors, cf),
        )
        one_cells.append(c)
        one_runs.append(r)
      }
    }
    assert_eq(cells, one_cells)
    // runs を 1 セルずつに広げると、1 つずつ取った runs と同じ
    let spread = []
    for r in runs {
      for col in r.1..<=r.2 {
        spread.push((r.0, col, col, r.3))
      }
    }
    assert_eq(spread, one_runs)
    // まとめ切っている: 隣り合う 2 件が、同じ行で続く同じ xf でない
    for i in 1..<runs.length() {
      let (a, b) = (runs[i - 1], runs[i])
      assert_false(a.0 == b.0 && a.2 + 1 == b.1 && a.3 == b.3)
    }
  }
}

///|
fn grid_chunk_of(
  wb : @core.Workbook,
  s : @core.Sheet,
  range : @core.Range,
  colors : @core.ColorContext,
  cf : (@core.CfPlan, @core.CfEvaluator)?,
) -> Json {
  @view.grid_chunk(wb, s, range, colors, cf)
}

///|
test "grid_chunk: 下線のあるフォントのセルは、種類に依らず FLAG_UNDERLINE と文字の色を持つ" {
  let wb = @core.Workbook::new()
  let st = wb.styles
  // (下線, 文字の色, 期待する flags の下線のビット)
  let cases : Array[(@core.Underline?, Int32)] = [
    (None, 0),
    (Some(Single), @view.FLAG_UNDERLINE),
    (Some(Double), @view.FLAG_UNDERLINE),
    (Some(DoubleAccounting), @view.FLAG_UNDERLINE),
  ]
  let s = @core.SheetDraft::new("S")
  for i, c in cases {
    st.fonts.push({
      ..@core.Font::default(),
      underline: c.0,
      color: Some(Rgb(0xFF0563C1)),
    })
    st.cell_formats.push(@core.CellFormat::new(font_id=i + 1))
    s.set({ row: i, col: 0, }, @core.Cell::new(Text("x"), style=i + 1)).unwrap()
  }
  let s = wb.add_sheet(s).unwrap()
  let j = @view.grid_chunk(
    wb,
    s,
    @core.Range::parse("A1:A4").unwrap(),
    { theme: [], indexed: None, },
    None,
  )
  for i, c in cases {
    let d = cell_of(j, i, 0).unwrap()
    assert_eq(d.flags & @view.FLAG_UNDERLINE, c.1, msg="\{i}")
    assert_eq(d.color, Some("#0563C1"), msg="\{i}")
  }
  // ほかの旗（太字、斜体、揃えの 2 ビット、数、折り返し、メモ、縦の揃えの 2 ビット）と重ならない
  let others = @view.FLAG_BOLD |
    @view.FLAG_ITALIC |
    (3 << @view.FLAG_ALIGN_SHIFT) |
    @view.FLAG_NUMBER |
    @view.FLAG_WRAP |
    @view.FLAG_NOTE |
    (3 << @view.FLAG_VALIGN_SHIFT)
  assert_eq(@view.FLAG_UNDERLINE & others, 0)
}

///|
test "SheetShape: 固定は JSON で [行, 列]、無ければ [0, 0] で、読み戻すと同じ。負の数は読めない" {
  let s = @core.SheetDraft::new("F")
  let plain = @view.SheetShape::of_sheet(s.sheet())
  assert_eq(plain.freeze, None)
  assert_eq(plain.to_json().stringify().contains("\"freeze\":[0,0]"), true)
  assert_eq(@view.SheetShape::of_json(plain.to_json()), Ok(plain))
  s.sheet().set_freeze(Some({ rows: 0, cols: 2, })).unwrap()
  let frozen = @view.SheetShape::of_sheet(s.sheet())
  assert_eq(frozen.freeze, Some({ rows: 0, cols: 2, }))
  assert_eq(@view.SheetShape::of_json(frozen.to_json()), Ok(frozen))
  guard frozen.to_json() is Object(o) else { fail("object でない") }
  let o = o.copy()
  o["freeze"] = [Json::number(-1), Json::number(0)]
  assert_true(@view.SheetShape::of_json(Json::object(o)) is Err(_))
}
