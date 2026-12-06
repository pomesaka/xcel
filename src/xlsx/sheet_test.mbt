///|
test "セルの位置: r の無いセルと行は、前の次" {
  let book = open_sheet(
    "<row><c><v>1</v></c><c r=\"C1\"><v>2</v></c><c><v>3</v></c></row>" +
    "<row r=\"5\"><c r=\"A5\"><v>4</v></c></row><row><c><v>5</v></c></row>" +
    "<row r=\"1048576\"><c r=\"XFD1048576\"><v>6</v></c></row>",
  )
  let got = first_sheet(book).cells().map(p => p.0.to_a1()).to_array()
  assert_eq(got, ["A1", "C1", "D1", "A5", "A6", "XFD1048576"])
  for
    bad in [
      "<row r=\"1\"><c r=\"XFE1\"/></row>", "<row r=\"1048577\"><c r=\"A1048577\"/></row>",
    ] {
    assert_eq(
      xlsx_error_part(() => open_sheet(bad) |> ignore),
      Some("xl/worksheets/sheet1.xml"),
      msg=bad,
    )
  }
}

///|
test "セルの型と値" {
  let cases : Array[(String, @core.Value, Int32)] = [
    ("<c r=\"A1\"><v>1.5E-3</v></c>", Number(0.0015), 0),
    ("<c r=\"A1\" t=\"n\"><v>-2</v></c>", Number(-2.0), 0),
    ("<c r=\"A1\" t=\"b\"><v>1</v></c>", Bool(true), 0),
    ("<c r=\"A1\" t=\"b\"><v>0</v></c>", Bool(false), 0),
    ("<c r=\"A1\" t=\"e\"><v>#N/A</v></c>", Error(NA), 0),
    ("<c r=\"A1\" t=\"e\"><v>#DIV/0!</v></c>", Error(Div0), 0),
    ("<c r=\"A1\" t=\"str\"><f>\"a\"</f><v>a_x000A_</v></c>", Text("a\n"), 0),
    ("<c r=\"A1\" t=\"str\"><f>\"\"</f><v></v></c>", Text(""), 0),
    ("<c r=\"A1\" t=\"d\"><v>2024-01-01</v></c>", Number(45292.0), 0),
    ("<c r=\"A1\" t=\"d\"><v>2024-01-01T12:00:00</v></c>", Number(45292.5), 0),
    ("<c r=\"A1\" s=\"3\"/>", Empty, 3),
  ]
  for c in cases {
    let book = open_sheet("<row r=\"1\">\{c.0}</row>")
    assert_eq(
      cell_at(book, "A1").map(x => (x.value, x.style)),
      Some((c.1, c.2)),
      msg=c.0,
    )
  }
  let broken = [
    "<c r=\"A1\" t=\"x\"><v>1</v></c>", "<c r=\"A1\" t=\"e\"><v>#FOO!</v></c>", "<c r=\"A1\" t=\"n\"><v>abc</v></c>",
    "<c r=\"A1\" t=\"d\"><v>2024-13-01</v></c>", "<c r=\"A1\" t=\"d\"><v>2024-01-01T25:00:00</v></c>",
    "<c r=\"A1\" s=\"x\"/>", "<c r=\"A1\" t=\"b\"><v>2</v></c>", "<c r=\"A1\" t=\"x\"/>",
    "<c r=\"A1\"><f t=\"foo\">1</f><v>1</v></c>", "</row><row r=\"2\" hidden=\"yes\">",
  ]
  for b in broken {
    assert_eq(
      xlsx_error_part(() => open_sheet("<row r=\"1\">\{b}</row>") |> ignore),
      Some("xl/worksheets/sheet1.xml"),
      msg=b,
    )
  }
}

///|
test "1904 年基準のブックの t=\"d\" は、そのブックのシリアル値で持つ" {
  let parts = @testbook.with_part(
    @testbook.with_part(
      @testbook.minimal_parts(),
      "xl/workbook.xml",
      Some(
        @testbook.workbook_xml(
          "<workbookPr date1904=\"1\"/><sheets><sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/></sheets>",
        ),
      ),
    ),
    "xl/worksheets/sheet1.xml",
    Some(
      @testbook.sheet_xml(
        "<row r=\"1\"><c r=\"A1\" t=\"d\"><v>2024-01-01</v></c></row>",
      ),
    ),
  )
  let book = open_parts(parts)
  assert_eq(
    cell_at(book, "A1").map(c => c.value),
    Some(Number(45292.0 - 1462.0)),
  )
}

///|
test "式: 普通、配列、共有の基準と子、dataTable" {
  let book = open_sheet(
    "<row r=\"1\"><c r=\"A1\"><f>1+1</f><v>2</v></c><c r=\"B1\"><f t=\"array\" ref=\"B1:B3\">ROW(B1:B3)</f><v>1</v></c>" +
    "<c r=\"C1\"><f t=\"dataTable\" ref=\"C1:C2\" dt2D=\"0\" dtr=\"0\" r1=\"A1\"/><v>9</v></c><c r=\"D1\"><f>A1</f></c></row>" +
    // 子が基準より前に書かれた組（si=1）と、普通の組（si=0）
    "<row r=\"2\"><c r=\"A2\"><f t=\"shared\" si=\"1\"/><v>0</v></c><c r=\"B2\"><f t=\"shared\" ref=\"B2:B4\" si=\"0\">A2*2</f><v>0</v></c></row>" +
    "<row r=\"3\"><c r=\"A3\"><f t=\"shared\" ref=\"A2:A3\" si=\"1\">C3+1</f><v>1</v></c><c r=\"B3\"><f t=\"shared\" si=\"0\"/><v>0</v></c></row>" +
    "<row r=\"4\"><c r=\"B4\"><f t=\"shared\" si=\"0\"/><v>0</v></c></row>",
  )
  let f = (a1 : String) => cell_at(book, a1).bind(c => c.formula)
  assert_eq(f("A1"), Some(@core.Formula::normal("1+1")))
  assert_eq(
    f("B1"),
    Some({ text: "ROW(B1:B3)", kind: Array(range_("B1:B3")), }),
  )
  assert_eq(f("C1"), None)
  assert_eq(cell_at(book, "C1").map(c => c.value), Some(Number(9.0)))
  assert_eq(f("D1").map(x => x.text), Some("A1"))
  assert_eq(cell_at(book, "D1").map(c => c.value), Some(Empty))
  assert_eq(f("B2").map(x => x.text), Some("A2*2"))
  assert_eq(f("B3").map(x => x.text), Some("A3*2"))
  assert_eq(f("B4").map(x => x.text), Some("A4*2"))
  assert_eq(f("A2").map(x => x.text), Some("C2+1"))
  let group0 : @xlsx.SharedFormula? = Some({
    si: 0,
    anchor: ref_("B2"),
    range: Some(range_("B2:B4")),
    formula: "A2*2",
  })
  assert_eq(book.shared_formula(0, ref_("B2")), group0)
  assert_eq(book.shared_formula(0, ref_("B4")), group0)
  assert_eq(book.shared_formula(0, ref_("A2")).map(g => g.si), Some(1))
  assert_eq(book.shared_formula(0, ref_("A1")), None)
  assert_eq(book.shared_formula(5, ref_("B2")), None)
  // 基準の無い組の子は断る
  assert_eq(
    xlsx_error_part(() => {
      open_sheet(
        "<row r=\"1\"><c r=\"A1\"><f t=\"shared\" si=\"3\"/><v>0</v></c></row>",
      )
      |> ignore
    }),
    Some("xl/worksheets/sheet1.xml"),
  )
}

///|
test "行と列の情報、既定の高さと幅" {
  let book = open_sheet(
    "<row r=\"1\" ht=\"20\" customHeight=\"1\"><c r=\"A1\"><v>1</v></c></row>" +
    "<row r=\"2\" hidden=\"1\"/><row r=\"3\" s=\"2\" customFormat=\"1\"/><row r=\"4\" s=\"2\"><c r=\"A4\"><v>1</v></c></row>" +
    "<row r=\"5\" outlineLevel=\"1\" collapsed=\"1\"/>",
    after="<cols><col min=\"1\" max=\"1\" width=\"12.5\" customWidth=\"1\"/><col min=\"3\" max=\"5\" hidden=\"1\" style=\"2\" outlineLevel=\"2\"/></cols>",
  )
  // cols は sheetData より前に書くのが決まりだが、読む順は問わない
  let s = first_sheet(book)
  assert_eq(s.row_height(0), 20.0)
  assert_eq(s.row_info(1).map(r => r.hidden), Some(true))
  assert_eq(s.row_info(2).bind(r => r.style), Some(2))
  assert_eq(s.row_info(3), None)
  assert_eq(
    s.row_info(4).map(r => (r.outline_level, r.collapsed)),
    Some((1, true)),
  )
  assert_eq(s.columns(), [
    {
      min: 0,
      max: 0,
      width: Some(12.5),
      hidden: false,
      style: None,
      outline_level: 0,
      collapsed: false,
    },
    {
      min: 2,
      max: 4,
      width: None,
      hidden: true,
      style: Some(2),
      outline_level: 2,
      collapsed: false,
    },
  ])
  assert_eq(s.default_row_height(), @core.DEFAULT_ROW_HEIGHT)
  let fmt = (attrs : String) => {
    let parts = @testbook.with_part(
      @testbook.minimal_parts(),
      "xl/worksheets/sheet1.xml",
      Some(
        "<?xml version=\"1.0\"?><worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><sheetFormatPr \{attrs}/><sheetData/></worksheet>",
      ),
    )
    first_sheet(open_parts(parts))
  }
  let s18 = fmt("defaultRowHeight=\"18\" defaultColWidth=\"9.5\"")
  assert_eq(
    (s18.default_row_height(), s18.default_col_width()),
    (18.0, Some(9.5)),
  )
  assert_eq(fmt("defaultRowHeight=\"18\"").default_col_width(), None)
  assert_eq(
    xlsx_error_part(() => {
      open_sheet(
        "",
        after="<cols><col min=\"1\" max=\"3\"/><col min=\"2\" max=\"2\"/></cols>",
      )
      |> ignore
    }),
    Some("xl/worksheets/sheet1.xml"),
  )
}

///|
test "結合、固定、オートフィルター" {
  let s = first_sheet(
    open_sheet(
      "",
      after="<autoFilter ref=\"A1:C9\"/><mergeCells><mergeCell ref=\"A1:B1\"/><mergeCell ref=\"D2:E3\"/></mergeCells>",
    ),
  )
  assert_eq(s.merges(), [range_("A1:B1"), range_("D2:E3")])
  assert_eq(s.auto_filter(), Some({ range: range_("A1:C9"), columns: [], }))
  for
    bad in [
      "<mergeCells><mergeCell ref=\"A1:B2\"/><mergeCell ref=\"B2:C3\"/></mergeCells>",
      "<mergeCells><mergeCell ref=\"A1:\"/></mergeCells>",
    ] {
    assert_eq(
      xlsx_error_part(() => open_sheet("", after=bad) |> ignore),
      Some("xl/worksheets/sheet1.xml"),
      msg=bad,
    )
  }
  let pane = (p : String) => {
    let parts = @testbook.with_part(
      @testbook.minimal_parts(),
      "xl/worksheets/sheet1.xml",
      Some(
        "<?xml version=\"1.0\"?><worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><sheetViews><sheetView workbookViewId=\"0\">\{p}</sheetView></sheetViews><sheetData/></worksheet>",
      ),
    )
    first_sheet(open_parts(parts)).freeze()
  }
  let cases : Array[(String, @core.Freeze?)] = [
    (
      "<pane xSplit=\"2\" ySplit=\"3\" state=\"frozen\"/>",
      Some({ rows: 3, cols: 2, }),
    ),
    (
      "<pane xSplit=\"1\" ySplit=\"1\" state=\"frozenSplit\"/>",
      Some({ rows: 1, cols: 1, }),
    ),
    ("<pane xSplit=\"2\" state=\"frozen\"/>", Some({ rows: 0, cols: 2, })),
    ("<pane xSplit=\"2000\" ySplit=\"600\" state=\"split\"/>", None),
    ("", None),
  ]
  for c in cases {
    assert_eq(pane(c.0), c.1, msg=c.0)
  }
  assert_eq(first_sheet(open_sheet("")).auto_filter(), None)
}

///|
test "要素に接頭辞が付いていても、局所名で読む" {
  let plain = open_sheet(
    "<row r=\"1\"><c r=\"A1\" t=\"s\" s=\"1\"><v>0</v></c></row>",
    after="<mergeCells><mergeCell ref=\"A1:B1\"/></mergeCells>",
    strings="<si><t>a</t></si>",
    styles="<cellXfs><xf numFmtId=\"14\"/><xf numFmtId=\"3\"/></cellXfs>",
  )
  let ns = "xmlns:x=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\""
  let parts = @testbook.with_part(
    @testbook.with_part(
      @testbook.with_part(
        @testbook.with_part(
          @testbook.minimal_parts(shared_strings="", styles=""),
          "xl/workbook.xml",
          Some(
            "<?xml version=\"1.0\"?><x:workbook \{ns}><x:sheets><x:sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/></x:sheets></x:workbook>",
          ),
        ),
        "xl/sharedStrings.xml",
        Some(
          "<?xml version=\"1.0\"?><x:sst \{ns}><x:si><x:t>a</x:t></x:si></x:sst>",
        ),
      ),
      "xl/styles.xml",
      Some(
        "<?xml version=\"1.0\"?><x:styleSheet \{ns}><x:cellXfs><x:xf numFmtId=\"14\"/><x:xf numFmtId=\"3\"/></x:cellXfs></x:styleSheet>",
      ),
    ),
    "xl/worksheets/sheet1.xml",
    Some(
      "<?xml version=\"1.0\"?><x:worksheet \{ns}><x:sheetData><x:row r=\"1\"><x:c r=\"A1\" t=\"s\" s=\"1\"><x:v>0</x:v></x:c></x:row></x:sheetData><x:mergeCells><x:mergeCell ref=\"A1:B1\"/></x:mergeCells></x:worksheet>",
    ),
  )
  let prefixed = open_parts(parts)
  assert_eq(
    first_sheet(prefixed).cells().to_array(),
    first_sheet(plain).cells().to_array(),
  )
  assert_eq(first_sheet(prefixed).merges(), first_sheet(plain).merges())
  assert_eq(
    prefixed.workbook.styles.cell_formats,
    plain.workbook.styles.cell_formats,
  )
}

///|
test "cm が metadata.xml の動的配列の印を指す配列数式だけを、こぼれる式として読む" {
  // XLRICHVALUE（別の型）を 1 番目、XLDAPR を 2 番目に置き、cm="2" だけが動的配列を指す
  let two_types = @testbook.dynamic_metadata
    .replace(
      old="<metadataTypes count=\"1\">",
      new="<metadataTypes count=\"2\"><metadataType name=\"XLRICHVALUE\" minSupportedVersion=\"120000\"/>",
    )
    .replace(
      old="<cellMetadata count=\"1\"><bk><rc t=\"1\" v=\"0\"/></bk>",
      new="<cellMetadata count=\"2\"><bk><rc t=\"1\" v=\"0\"/></bk><bk><rc t=\"2\" v=\"0\"/></bk>",
    )
  let not_dynamic = @testbook.dynamic_metadata.replace(
    old="fDynamic=\"1\"",
    new="fDynamic=\"0\"",
  )
  let spill : @core.FormulaKind = Spill(range_("A1:A2"))
  let array : @core.FormulaKind = Array(range_("A1:A2"))
  // (metadata.xml, cm, A1 の種類)
  let cases : Array[(String?, String, @core.FormulaKind)] = [
    (Some(@testbook.dynamic_metadata), "1", spill),
    // metadata.xml が無い、番号の項目が無い、別の型を指す、fDynamic が立っていない
    (None, "1", array),
    (Some(@testbook.dynamic_metadata), "2", array),
    (Some(two_types), "1", array),
    (Some(two_types), "2", spill),
    (Some(not_dynamic), "1", array),
  ]
  for c in cases {
    let book = open_sheet(
      "<row r=\"1\"><c r=\"A1\" cm=\"\{c.1}\"><f t=\"array\" ref=\"A1:A2\">_xlfn.SEQUENCE(2)</f><v>1</v></c>" +
      "<c r=\"B1\"><f t=\"array\" ref=\"B1:B2\">ROW(B1:B2)</f><v>1</v></c></row>",
      metadata?=c.0,
    )
    let kind = (a1 : String) => {
      cell_at(book, a1).bind(c => c.formula).map(f => f.kind)
    }
    assert_eq(kind("A1"), Some(c.2), msg="cm=\{c.1} \{c.0 is Some(_)}")
    assert_eq(kind("B1"), Some(Array(range_("B1:B2"))))
  }
}
