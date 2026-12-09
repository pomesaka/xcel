///|
test "styles: 表示の形式、文字、塗り、セルの書式、差分の書式" {
  let book = open_sheet(
    "",
    styles="<numFmts count=\"1\"><numFmt numFmtId=\"164\" formatCode=\"&quot;Q&quot;0\"/></numFmts>" +
      "<fonts><font/><font><b/><i/></font><font><b val=\"0\"/></font></fonts>" +
      "<fills><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill>" +
      "<fill><patternFill patternType=\"solid\"><fgColor rgb=\"FF00FF00\"/></patternFill></fill>" +
      "<fill><gradientFill><stop position=\"0\"><color theme=\"1\"/></stop></gradientFill></fill></fills>" +
      "<cellXfs><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\"/><xf numFmtId=\"164\" fontId=\"1\" fillId=\"2\"/></cellXfs>" +
      "<dxfs><dxf><fill><patternFill><bgColor rgb=\"FF4472C4\"/></patternFill></fill></dxf>" +
      "<dxf><fill><patternFill patternType=\"solid\"><fgColor indexed=\"10\"/></patternFill></fill></dxf>" +
      "<dxf><numFmt numFmtId=\"165\" formatCode=\"0.0\"/><font><i/><color theme=\"3\"/></font></dxf><dxf/></dxfs>",
  )
  let st = book.workbook.styles
  assert_eq(st.custom_num_fmts(), [(164, "\"Q\"0")])
  assert_eq(st.fonts, [
    { bold: false, italic: false, color: None, },
    { bold: true, italic: true, color: None, },
    { bold: false, italic: false, color: None, },
  ])
  assert_eq(st.fills, [
    NoFill,
    Other("gray125"),
    Solid(Rgb(0xFF00FF00)),
    Other("gradient"),
  ])
  assert_eq(st.cell_formats, [
    @core.CellFormat::new(num_fmt_id=0, font_id=0, fill_id=0),
    @core.CellFormat::new(num_fmt_id=164, font_id=1, fill_id=2),
  ])
  let none : @core.DiffFormat = {
    num_fmt: None,
    bold: None,
    italic: None,
    font_color: None,
    fill: None,
  }
  assert_eq(st.dxfs, [
    { ..none, fill: Some(Solid(Rgb(0xFF4472C4))), },
    { ..none, fill: Some(Solid(Indexed(10))), },
    {
      ..none,
      num_fmt: Some("0.0"),
      italic: Some(true),
      font_color: Some(Theme(3, 0.0)),
    },
    none,
  ])
}

///|
test "styles.xml が無いブックは、既定の書式の表で読む" {
  let book = open_sheet("<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>")
  assert_eq(book.workbook.styles.cell_formats.length(), 1)
}

///|
test "色の書き方" {
  let cases : Array[(String, @core.Color)] = [
    ("rgb=\"FF4472C4\"", Rgb(0xFF4472C4)),
    ("rgb=\"4472C4\"", Rgb(0xFF4472C4)),
    ("theme=\"4\" tint=\"-0.25\"", Theme(4, -0.25)),
    ("theme=\"1\"", Theme(1, 0.0)),
    ("indexed=\"10\"", Indexed(10)),
    ("auto=\"1\"", Auto),
  ]
  for c in cases {
    let book = open_sheet(
      "",
      styles="<fonts><font><color \{c.0}/></font></fonts>",
    )
    assert_eq(book.workbook.styles.fonts[0].color, Some(c.1), msg=c.0)
  }
  assert_eq(
    xlsx_error_part(() => {
      open_sheet("", styles="<fonts><font><color rgb=\"XYZ\"/></font></fonts>")
      |> ignore
    }),
    Some("xl/styles.xml"),
  )
}

///|
test "styles: xf の横と縦の揃えと折り返し。無い、知らない綴りは既定（横は標準、縦は下）" {
  // (alignment の書き方, 期待する横の揃え, 縦の揃え, warnings に出るか, 折り返すか)
  let cases : Array[(String, @core.HAlign, @core.VAlign, Bool, Bool)] = [
    ("", General, Bottom, false, false),
    ("<alignment vertical=\"top\"/>", General, Top, false, false),
    ("<alignment vertical=\"center\"/>", General, Center, false, false),
    ("<alignment vertical=\"bottom\"/>", General, Bottom, false, false),
    ("<alignment vertical=\"justify\"/>", General, Justify, false, false),
    (
      "<alignment vertical=\"distributed\"/>",
      General,
      Distributed,
      false,
      false,
    ),
    ("<alignment vertical=\"bogus\"/>", General, Bottom, true, false),
    (
      "<alignment horizontal=\"center\" vertical=\"center\" wrapText=\"1\"/>",
      Center,
      Center,
      false,
      true,
    ),
    ("<alignment horizontal=\"center\"/>", Center, Bottom, false, false),
    (
      "<alignment horizontal=\"centerContinuous\"/>",
      CenterContinuous,
      Bottom,
      false,
      false,
    ),
    (
      "<alignment horizontal=\"right\" wrapText=\"1\"/>",
      Right,
      Bottom,
      false,
      true,
    ),
    ("<alignment wrapText=\"true\"/>", General, Bottom, false, true),
    ("<alignment wrapText=\"0\"/>", General, Bottom, false, false),
    ("<alignment horizontal=\"bogus\"/>", General, Bottom, true, false),
  ]
  for c in cases {
    let book = open_sheet(
      "",
      styles="<cellXfs><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\">\{c.0}</xf></cellXfs>",
    )
    let xf = book.workbook.styles.cell_formats[0]
    assert_eq(xf.horizontal, c.1, msg=c.0)
    assert_eq(xf.vertical, c.2, msg=c.0)
    assert_eq(xf.wrap, c.4, msg=c.0)
    assert_eq(
      book.warnings().iter().any(w => w.contains("alignment")),
      c.3,
      msg=c.0,
    )
  }
}

///|
test "styles: 罫線の辺、start と end の綴り、線の無い辺、xf の borderId" {
  let book = open_sheet(
    "",
    styles="<borders count=\"3\"><border><left/><right/><top/><bottom/><diagonal/></border>" +
      "<border><left style=\"thin\"><color indexed=\"64\"/></left><right style=\"none\"/><top style=\"double\"><color rgb=\"FFFF0000\"/></top><bottom style=\"bogus\"/></border>" +
      "<border><start style=\"medium\"/><end style=\"dashDot\"/></border></borders>" +
      "<cellXfs><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\"/><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"2\"/></cellXfs>",
  )
  let st = book.workbook.styles
  assert_eq(st.borders, [
    @core.Border::none(),
    {
      left: Some({ style: Thin, color: Some(Indexed(64)), }),
      right: None,
      top: Some({ style: Double, color: Some(Rgb(0xFFFF0000)), }),
      bottom: None,
    },
    {
      left: Some({ style: Medium, color: None, }),
      right: Some({ style: DashDot, color: None, }),
      top: None,
      bottom: None,
    },
  ])
  assert_eq(st.cell_formats.map(f => f.border_id), [0, 2])
}
