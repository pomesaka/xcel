///|
test "作り物のWBSを読み、能力の確かめのブックと同じ機能を持つ" {
  let book = @xlsx.Book::open(@testbook.sample())
  let wb = book.workbook
  assert_eq(wb.sheets().map(s => s.name()), [
    "タスク", "グラフ", "一覧", "記録",
  ])
  let s = first_sheet(book)
  assert_eq(s.get(ref_("A2")).map(c => c.value), Some(Text("設計")))
  assert_eq(s.get(ref_("B2")), Some(@core.Cell::new(Number(46440.0), style=1)))
  assert_eq(
    s.get(ref_("C2")).bind(c => c.formula).map(f => f.text),
    Some("B2+2"),
  )
  assert_eq(
    s.get(ref_("C4")).bind(c => c.formula).map(f => f.text),
    Some("B4+2"),
  )
  assert_eq(s.merges(), [range_("A6:C6")])
  assert_eq(s.freeze(), Some({ rows: 1, cols: 2, }))
  assert_eq(s.auto_filter(), Some({ range: range_("A1:G4"), columns: [], }))
  let cfs = s.conditional_formats()
  assert_eq(cfs.length(), 2)
  assert_eq(cfs[0].ranges, [range_("H2:J4")])
  assert_eq(cfs[0].rules[0], {
    kind: Expression("AND(H$1>=$B2,H$1<=$C2)"),
    priority: 2,
    stop_if_true: true,
    dxf: Some(0),
  })
  let dvs = s.validations()
  assert_eq(dvs.length(), 2)
  assert_eq(dvs[0].kind, List("一覧!$A$1:$A$3"))
  assert_eq(dvs[0].ranges, [range_("F2:F4")])
  guard s.get(ref_("B2")) is Some(b2) else { fail("no B2") }
  assert_eq(
    wb.styles.num_fmt_of(b2.style).map(nf => nf.temporal()),
    Ok(Some(DateValue)),
  )
}

///|
test "チャートのシートは、セルの無いシートとして位置を保つ" {
  let wb = @xlsx.Book::open(@testbook.sample()).workbook
  assert_eq(wb.sheet_at(1).map(s => s.cell_count()), Some(0))
  assert_eq(
    wb.sheet_at(3).bind(s => s.get(ref_("A1"))).map(c => c.value),
    Some(Number(42.0)),
  )
  let local_names = wb.defined_names().filter(d => d.name == "選択肢")
  assert_eq(local_names.map(d => d.local_sheet), [Some(2)])
}

///|
test "ブックの部品の種類: xlsx、xlsm、テンプレートは読み、ほかは断る。Override が無ければ拡張子の Default で決める" {
  let ok = [
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml",
    "application/vnd.ms-excel.sheet.macroEnabled.main+xml", "application/vnd.openxmlformats-officedocument.spreadsheetml.template.main+xml",
    "application/vnd.ms-excel.template.macroEnabled.main+xml",
  ]
  let content_types = (entry : String) => {
    "<?xml version=\"1.0\"?><Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">\{entry}</Types>"
  }
  for t in ok {
    for
      entry in [
        "<Override PartName=\"/xl/workbook.xml\" ContentType=\"\{t}\"/>",
        "<Default Extension=\"XML\" ContentType=\"\{t}\"/>",
      ] {
      let parts = @testbook.with_part(
        @testbook.minimal_parts(),
        "[Content_Types].xml",
        Some(content_types(entry)),
      )
      assert_eq(open_parts(parts).workbook.sheet_count(), 1, msg=entry)
    }
  }
  let bad = [
    "<Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.ms-excel.sheet.binary.macroEnabled.main\"/>",
    "",
    "<Default Extension=\"xml\" ContentType=\"application/xml\"/>",
    "<Default Extension=\"bin\" ContentType=\"\{ok[0]}\"/>",
    // Override が Default より先に決まる
    "<Default Extension=\"xml\" ContentType=\"\{ok[0]}\"/><Override PartName=\"/xl/workbook.xml\" ContentType=\"application/xml\"/>",
  ]
  for o in bad {
    let parts = @testbook.with_part(
      @testbook.minimal_parts(),
      "[Content_Types].xml",
      Some(content_types(o)),
    )
    assert_eq(
      xlsx_error_part(() => open_parts(parts) |> ignore),
      Some("[Content_Types].xml"),
    )
  }
}

///|
test "パッケージの入口: officeDocument の場所と、壊れた入口" {
  let rels = (target : String) => {
    "<?xml version=\"1.0\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"\{target}\"/></Relationships>"
  }
  // 絶対の Target
  let abs = @testbook.with_part(
    @testbook.minimal_parts(),
    "_rels/.rels",
    Some(rels("/xl/workbook.xml")),
  )
  assert_eq(open_parts(abs).workbook.sheet_count(), 1)
  // ブックが xl/ の外にあっても、rels をたどって読む
  let mut moved = @testbook.minimal_parts()
  for p in @testbook.minimal_parts() {
    if p.0.has_prefix("xl/") || p.0 == "[Content_Types].xml" {
      moved = @testbook.with_part(moved, p.0, None)
      let name = if p.0 == "[Content_Types].xml" {
        p.0
      } else {
        "book/" + p.0.unsafe_substring(start=3, end=p.0.length())
      }
      moved = @testbook.with_part(
        moved,
        name,
        Some(p.1.replace(old="/xl/workbook.xml", new="/book/workbook.xml")),
      )
    }
  }
  moved = @testbook.with_part(
    moved,
    "_rels/.rels",
    Some(rels("book/workbook.xml")),
  )
  assert_eq(open_parts(moved).workbook.sheet_count(), 1)
  // 壊れた入口
  let cases : Array[(Bytes, String)] = [
    (b"not a zip", ""),
    (
      @testbook.build(
        @testbook.with_part(@testbook.minimal_parts(), "_rels/.rels", None),
      ),
      "_rels/.rels",
    ),
    (
      @testbook.build(
        @testbook.with_part(@testbook.minimal_parts(), "xl/workbook.xml", None),
      ),
      "xl/workbook.xml",
    ),
  ]
  for c in cases {
    assert_eq(xlsx_error_part(() => @xlsx.Book::open(c.0) |> ignore), Some(c.1))
  }
}

///|
test "workbook.xml: 隠し、r の接頭辞、名前の定義、日付の基準" {
  let rels = "<?xml version=\"1.0\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet1.xml\"/><Relationship Id=\"rId2\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"/xl/worksheets/sheet2.xml\"/><Relationship Id=\"rId3\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet1.xml\"/></Relationships>"
  let wb_xml = "<?xml version=\"1.0\"?><workbook xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:ns=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"><workbookPr date1904=\"true\"/><sheets><sheet name=\"A\" sheetId=\"1\" ns:id=\"rId1\"/><sheet name=\"B\" sheetId=\"2\" state=\"hidden\" ns:id=\"rId2\"/><sheet name=\"C\" sheetId=\"3\" state=\"veryHidden\" ns:id=\"rId3\"/></sheets><definedNames><definedName name=\"All\">A!$A$1&amp;\"x\"</definedName><definedName name=\"Local\" localSheetId=\"1\">B!$A$1</definedName><definedName name=\"H\" hidden=\"1\">1</definedName></definedNames></workbook>"
  let parts = @testbook.with_part(
    @testbook.with_part(
      @testbook.with_part(
        @testbook.minimal_parts(),
        "xl/_rels/workbook.xml.rels",
        Some(rels),
      ),
      "xl/workbook.xml",
      Some(wb_xml),
    ),
    "xl/worksheets/sheet2.xml",
    Some(@testbook.sheet_xml("<row r=\"1\"><c r=\"A1\"><v>2</v></c></row>")),
  )
  let wb = open_parts(parts).workbook
  assert_eq(wb.sheets().map(s => s.visibility()), [Visible, Hidden, VeryHidden])
  assert_eq(
    wb.sheet_at(1).bind(s => s.get(ref_("A1"))).map(c => c.value),
    Some(Number(2.0)),
  )
  assert_eq(wb.date_system(), Date1904)
  assert_eq(wb.defined_names(), [
    { name: "All", local_sheet: None, formula: "A!$A$1&\"x\"", hidden: false, },
    { name: "Local", local_sheet: Some(1), formula: "B!$A$1", hidden: false, },
    { name: "H", local_sheet: None, formula: "1", hidden: true, },
  ])
  let date1904 = (v : String) => {
    @testbook.with_part(
      @testbook.minimal_parts(),
      "xl/workbook.xml",
      Some(
        @testbook.workbook_xml(
          "<workbookPr \{v}/><sheets><sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/></sheets>",
        ),
      ),
    )
  }
  let cases : Array[(String, @core.DateSystem)] = [
    ("", Date1900),
    ("date1904=\"0\"", Date1900),
    ("date1904=\"1\"", Date1904),
  ]
  for c in cases {
    assert_eq(open_parts(date1904(c.0)).workbook.date_system(), c.1)
  }
  // r:id が rels に無い、名前の重複（大文字と小文字だけ違う）
  let broken = [
    "<sheets><sheet name=\"S\" sheetId=\"1\" r:id=\"rId9\"/></sheets>", "<sheets><sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/><sheet name=\"s\" sheetId=\"2\" r:id=\"rId1\"/></sheets>",
  ]
  for body in broken {
    let p = @testbook.with_part(
      @testbook.minimal_parts(),
      "xl/workbook.xml",
      Some(@testbook.workbook_xml(body)),
    )
    assert_eq(
      xlsx_error_part(() => open_parts(p) |> ignore),
      Some("xl/workbook.xml"),
    )
  }
}

///|
test "can_add_formats: styles.xml のあるブックだけ" {
  let without = @xlsx.Book::open(@testbook.build(@testbook.minimal_parts()))
  let with_styles = @xlsx.Book::open(
    @testbook.build(
      @testbook.minimal_parts(styles="<cellXfs count=\"1\"><xf/></cellXfs>"),
    ),
  )
  assert_false(without.can_add_formats())
  assert_true(with_styles.can_add_formats())
}
