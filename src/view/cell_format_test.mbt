///|
test "cell_format: セルの xf の太字、塗り、揃えを読み、塗りと揃えの無いものは null にする" {
  let wb = @core.Workbook::new()
  let st = wb.styles
  st.fonts.push({ bold: true, italic: false, color: None, }) // 1
  st.fills.push(Solid(Rgb(0xFFF2CC))) // 2
  st.cell_formats.push(@core.CellFormat::new(font_id=1, horizontal=Center)) // 1
  st.cell_formats.push(@core.CellFormat::new(fill_id=2, horizontal=Fill)) // 2
  let colors : @core.ColorContext = { theme: [], indexed: None, }
  let cell = (style : Int32) => {
    let c : @core.Cell = { value: Empty, formula: None, style, }
    Some(c)
  }
  // (名前, セル, 期待する JSON)
  let cases : Array[(String, @core.Cell?, String)] = [
    (
      "セルが無い",
      None,
      "{\"bold\":false,\"fill\":null,\"align\":\"general\"}",
    ),
    (
      "太字で中央",
      cell(1),
      "{\"bold\":true,\"fill\":null,\"align\":\"center\"}",
    ),
    // 帯のボタンに無い揃えは null
    (
      "塗りで繰り返し",
      cell(2),
      "{\"bold\":false,\"fill\":\"#FFF2CC\",\"align\":null}",
    ),
    (
      "表に無い書式",
      cell(9),
      "{\"bold\":false,\"fill\":null,\"align\":\"general\"}",
    ),
  ]
  for c in cases {
    assert_eq(
      @view.cell_format(wb, c.1, colors).to_json().stringify(),
      c.2,
      msg=c.0,
    )
  }
}
