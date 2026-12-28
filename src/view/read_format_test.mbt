///|
test "format_json: 既定と違う項目だけを書き、何も無ければ書かない" {
  let wb = @core.Workbook::new()
  let none = @core.FormatPatch::none()
  let side = (s : @core.LineStyle, color : @core.Color?) => {
    Some(@core.BorderSide::{ style: s, color, })
  }
  let of = (p : @core.FormatPatch) => {
    @view.format_json(wb, wb.styles.with_format(0, p).unwrap().value)
  }
  let border = (b : @core.Border) => {
    let st = wb.styles
    st.borders.push(b)
    st.cell_formats.push(
      @core.CellFormat::new(border_id=st.borders.length() - 1),
    )
    @view.format_json(wb, st.cell_formats.length() - 1)
  }
  // テーマの色の表（clrScheme の順。4 番は accent1）
  wb.styles.set_colors({
    theme: [0x000000, 0xFFFFFF, 0x44546A, 0xE7E6E6, 0x4472C4],
    indexed: None,
  })
  let patterned = {
    let st = wb.styles
    guard st.fills.search(Other("gray125")) is Some(fill_id) else {
      fail("既定の fills に gray125 が無い")
    }
    st.cell_formats.push(@core.CellFormat::new(fill_id~))
    @view.format_json(wb, st.cell_formats.length() - 1)
  }
  let cases : Array[(String, Json?, Json?)] = [
    ("書式 0", @view.format_json(wb, 0), None),
    (
      "テーマの色の文字は、解いた #RRGGBB にする",
      of({ ..none, font_color: Some(SetColor(Theme(4, 0.0))), }),
      Some({ "color": "#4472C4" }),
    ),
    (
      "テーマの色の塗り",
      of({ ..none, fill: Some(SolidFill(Theme(4, 0.0))), }),
      Some({ "fill": "#4472C4" }),
    ),
    ("模様の塗りは fill を書かない", patterned, None),
    (
      "解けない番号の色は color を書かない",
      of({ ..none, font_color: Some(SetColor(Theme(20, 0.0))), }),
      None,
    ),
    ("表に無い番号", @view.format_json(wb, 999), None),
    ("太字", of({ ..none, bold: Some(true), }), Some({ "bold": true })),
    ("斜体", of({ ..none, italic: Some(true), }), Some({ "italic": true })),
    (
      "下線",
      of({ ..none, underline: Some(true), }),
      Some({ "underline": true }),
    ),
    (
      "塗り",
      of({ ..none, fill: Some(SolidFill(Rgb(0xFFFFFF00))), }),
      Some({ "fill": "#FFFF00" }),
    ),
    (
      "文字の色",
      of({ ..none, font_color: Some(SetColor(Rgb(0xFFFF0000))), }),
      Some({ "color": "#FF0000" }),
    ),
    (
      "横の揃え",
      of({ ..none, horizontal: Some(Left), }),
      Some({ "horizontal": "left" }),
    ),
    (
      "標準の横の揃えは書かない",
      of({ ..none, horizontal: Some(General), }),
      None,
    ),
    (
      "縦の揃え",
      of({ ..none, vertical: Some(Top), }),
      Some({ "vertical": "top" }),
    ),
    (
      "下の縦の揃えは書かない",
      of({ ..none, vertical: Some(Bottom), }),
      None,
    ),
    ("折り返し", of({ ..none, wrap: Some(true), }), Some({ "wrap": true })),
    (
      "表示の形式",
      of({ ..none, num_fmt: Some(Code("0.00%")), }),
      Some({ "num_fmt": "0.00%" }),
    ),
    (
      "罫線",
      border({
        ..@core.Border::none(),
        bottom: side(Medium, None),
        left: side(Thin, Some(Rgb(0xFF0000FF))),
      }),
      Some({
        "border": {
          "bottom": { "line": "medium" },
          "left": { "line": "thin", "color": "#0000FF" },
        },
      }),
    ),
  ]
  for c in cases {
    assert_eq(c.1, c.2, msg=c.0)
  }
}

///|
test "read --with-format: 書式だけのセルも空として入れ、書式を付ける" {
  let wb = @core.Workbook::new()
  let bold = wb.styles
    .with_format(0, { ..@core.FormatPatch::none(), bold: Some(true), })
    .unwrap().value
  let d = @core.SheetDraft::new("S")
  let put = (at : String, cell : @core.Cell) => {
    d.set(@core.CellRef::parse(at).unwrap(), cell).unwrap()
  }
  put("A1", @core.Cell::new(Text("値と書式"), style=bold))
  put("B1", @core.Cell::new(Text("値だけ")))
  put("C1", @core.Cell::new(Empty, style=bold))
  put("D1", @core.Cell::new(Empty))
  put("E5", @core.Cell::new(Empty, style=bold))
  // format_json の見ない項目（フォントの大きさ）だけが違う書式
  wb.styles.fonts.push(@core.Font::default())
  wb.styles.cell_formats.push(
    @core.CellFormat::new(font_id=wb.styles.fonts.length() - 1),
  )
  put("F1", @core.Cell::new(Empty, style=wb.styles.cell_formats.length() - 1))
  wb.add_sheet(d) |> ignore
  let cells = (with_format : Bool, range : String?) => {
    let j = @view.answer(
      Read(
        sheet=None,
        range=range.map(r => @core.Range::parse(r).unwrap()),
        with_empty_formulas=false,
        with_format~,
      ),
      plain_source(File, wb),
    )
    guard j is Object(o) && o.get("cells") is Some(Array(cells)) else {
      return []
    }
    cells.map(c => {
      guard c is Object(c) && c.get("ref") is Some(String(r)) else { "?" }
      match c.get("format") {
        Some(f) => "\{r} \{c.get("type").unwrap().stringify()} \{f.stringify()}"
        None => r
      }
    })
  }
  assert_eq(cells(true, None), [
    "A1 \"text\" {\"bold\":true}", "B1", "C1 \"empty\" {\"bold\":true}", "E5 \"empty\" {\"bold\":true}",
  ])
  assert_eq(cells(true, Some("A1:D4")), [
    "A1 \"text\" {\"bold\":true}", "B1", "C1 \"empty\" {\"bold\":true}",
  ])
  // 付けなければ今までと同じ
  assert_eq(cells(false, None), ["A1", "B1"])
}
