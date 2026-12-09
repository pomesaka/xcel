///|
test "cell_format: セルの xf の太字、塗り、横と縦の揃え、表示の形式を読み、無いものは null にする" {
  let wb = @core.Workbook::new()
  let st = wb.styles
  st.fonts.push({ bold: true, italic: false, color: None, }) // 1
  st.fills.push(Solid(Rgb(0xFFF2CC))) // 2
  st.cell_formats.push(
    @core.CellFormat::new(font_id=1, horizontal=Center, vertical=Top),
  ) // 1
  st.cell_formats.push(
    @core.CellFormat::new(fill_id=2, horizontal=Fill, vertical=Justify),
  ) // 2
  st.cell_formats.push(@core.CellFormat::new(num_fmt_id=10)) // 3
  let custom = st.num_fmt_id_of(Code("\"¥\"#,##0")).unwrap()
  st.cell_formats.push(@core.CellFormat::new(num_fmt_id=custom)) // 4
  st.cell_formats.push(@core.CellFormat::new(num_fmt_id=300)) // 5
  let colors : @core.ColorContext = { theme: [], indexed: None, }
  let cell = (style : Int32) => {
    let c : @core.Cell = @core.Cell::new(Empty, style~)
    Some(c)
  }
  // (名前, セル, 期待する JSON)
  let cases : Array[(String, @core.Cell?, String)] = [
    (
      "セルが無い",
      None,
      "{\"bold\":false,\"fill\":null,\"align\":\"general\",\"valign\":\"bottom\",\"num_fmt\":\"General\"}",
    ),
    (
      "太字で中央、上揃え",
      cell(1),
      "{\"bold\":true,\"fill\":null,\"align\":\"center\",\"valign\":\"top\",\"num_fmt\":\"General\"}",
    ),
    // 帯のボタンに無い揃え（繰り返し、縦の両端揃え）は null
    (
      "塗りで繰り返し",
      cell(2),
      "{\"bold\":false,\"fill\":\"#FFF2CC\",\"align\":null,\"valign\":null,\"num_fmt\":\"General\"}",
    ),
    (
      "表に無い書式",
      cell(9),
      "{\"bold\":false,\"fill\":null,\"align\":\"general\",\"valign\":\"bottom\",\"num_fmt\":\"General\"}",
    ),
    // 組み込みの番号は対応する文字
    (
      "組み込みのパーセント",
      cell(3),
      "{\"bold\":false,\"fill\":null,\"align\":\"general\",\"valign\":\"bottom\",\"num_fmt\":\"0.00%\"}",
    ),
    (
      "numFmts の書式",
      cell(4),
      "{\"bold\":false,\"fill\":null,\"align\":\"general\",\"valign\":\"bottom\",\"num_fmt\":\"\\\"¥\\\"#,##0\"}",
    ),
    (
      "どこにも無い番号",
      cell(5),
      "{\"bold\":false,\"fill\":null,\"align\":\"general\",\"valign\":\"bottom\",\"num_fmt\":null}",
    ),
  ]
  for c in cases {
    assert_eq(
      @view.cell_format(wb, c.1, colors).shown().to_json().stringify(),
      c.2,
      msg=c.0,
    )
  }
}
