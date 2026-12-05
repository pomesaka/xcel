///|
/// 書き戻しのテスト用のブック。
/// - A1:A3 は数、B1:B3 は B1 を基準にした共有の式 `A1*2`（計算の結果を持つ）、B5 は `SUM(B1:B3)`
/// - A7 は共有の文字の `x`、C3 は書式 1（日付）
/// - calcChain.xml とその関係、[Content_Types].xml の項目を持つ
fn wb_parts() -> Array[(String, String)] {
  let parts = @testbook.minimal_parts(
    shared_strings="<si><t>x</t></si>",
    styles="<numFmts count=\"1\"><numFmt numFmtId=\"164\" formatCode=\"0.0\"/></numFmts>" +
      "<fonts count=\"1\"><font/></fonts><fills count=\"1\"><fill/></fills>" +
      "<cellXfs count=\"2\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\"/><xf numFmtId=\"14\" fontId=\"0\" fillId=\"0\"/></cellXfs>",
  )
  let sheet = @testbook.sheet_xml(
    "<row r=\"1\" spans=\"1:3\"><c r=\"A1\"><v>1</v></c><c r=\"B1\"><f t=\"shared\" ref=\"B1:B3\" si=\"0\">A1*2</f><v>2</v></c></row>" +
    "<row r=\"2\"><c r=\"A2\"><v>2</v></c><c r=\"B2\"><f t=\"shared\" si=\"0\"/><v>4</v></c></row>" +
    "<row r=\"3\"><c r=\"A3\"><v>3</v></c><c r=\"B3\"><f t=\"shared\" si=\"0\"/><v>6</v></c><c r=\"C3\" s=\"1\"><v>45292</v></c></row>" +
    "<row r=\"5\"><c r=\"B5\"><f>SUM(B1:B3)</f><v>12</v></c></row>" +
    "<row r=\"7\"><c r=\"A7\" t=\"s\"><v>0</v></c></row>",
  )
  let parts = @testbook.with_part(
    parts,
    "xl/worksheets/sheet1.xml",
    Some(sheet),
  )
  let parts = @testbook.with_part(
    parts,
    "xl/calcChain.xml",
    Some(
      "<?xml version=\"1.0\"?><calcChain xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><c r=\"B1\" i=\"1\"/></calcChain>",
    ),
  )
  let rels = part_of(parts, "xl/_rels/workbook.xml.rels").replace(
    old="</Relationships>",
    new="<Relationship Id=\"rId9\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/calcChain\" Target=\"calcChain.xml\"/></Relationships>",
  )
  let parts = @testbook.with_part(
    parts,
    "xl/_rels/workbook.xml.rels",
    Some(rels),
  )
  let types = part_of(parts, "[Content_Types].xml").replace(
    old="</Types>",
    new="<Override PartName=\"/xl/calcChain.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.calcChain+xml\"/></Types>",
  )
  @testbook.with_part(parts, "[Content_Types].xml", Some(types))
}

///|
fn part_of(parts : Array[(String, String)], name : String) -> String {
  parts[parts.search_by(p => p.0 == name).unwrap()].1
}

///|
/// xlsx の部品の名前と文字。
fn unzip(bytes : Bytes) -> Map[String, String] raise {
  let archive = @zip.read_all(bytes)
  let out : Map[String, String] = Map([])
  for e in archive.entries() {
    let name = e.name()
    out.set(name, @utf8.decode(archive.get(name).unwrap()))
  }
  out
}

///|
fn ref(a1 : String) -> @core.CellRef {
  @core.CellRef::parse(a1).unwrap()
}

///|
/// テスト用のブックを開き、change でモデルを変えて保存し、(元の部品, 保存した部品, 開き直したブック) を返す。
fn edited(
  change : (@xlsx.Book) -> Unit,
  full_calc_on_load~ : Bool = false,
) -> (Map[String, String], Map[String, String], @xlsx.Book) raise {
  let bytes = @testbook.build(wb_parts())
  let book = @xlsx.Book::open(bytes)
  change(book)
  let out = book.save(full_calc_on_load~)
  (unzip(bytes), unzip(out), @xlsx.Book::open(out))
}

///|
fn sheet_of(book : @xlsx.Book) -> @core.Sheet {
  book.workbook.sheet("S").unwrap()
}

///|
fn set(book : @xlsx.Book, a1 : String, cell : @core.Cell) -> Unit {
  sheet_of(book).set(ref(a1), cell).unwrap()
}

///|
test "変えたセルの <c> だけが変わり、ほかの部品と文字は元のまま" {
  let (before, after, reopened) = edited(book => {
    set(book, "A2", { value: Number(2.5), formula: None, style: 0, })
  })
  let sheet = "xl/worksheets/sheet1.xml"
  assert_eq(
    after.get(sheet),
    before
    .get(sheet)
    .map(s => {
      s.replace(
        old="<c r=\"A2\"><v>2</v></c>",
        new="<c r=\"A2\"><v>2.5</v></c>",
      )
    }),
  )
  // calcChain のほかの部品は同じ
  for p in before {
    if p.0 != sheet &&
      p.0 != "xl/calcChain.xml" &&
      p.0 != "xl/_rels/workbook.xml.rels" &&
      p.0 != "[Content_Types].xml" {
      assert_eq(after.get(p.0), Some(p.1), msg=p.0)
    }
  }
  assert_eq(
    sheet_of(reopened).get(ref("A2")).map(c => c.value),
    Some(Number(2.5)),
  )
}

///|
test "セルを変えると calcChain と、その関係と型の項目を消す" {
  let (_, after, _) = edited(book => {
    set(book, "A1", { value: Number(5.0), formula: None, style: 0, })
  })
  assert_eq(after.get("xl/calcChain.xml"), None)
  assert_true(
    !after.get("xl/_rels/workbook.xml.rels").unwrap().contains("calcChain"),
  )
  assert_true(!after.get("[Content_Types].xml").unwrap().contains("calcChain"))
}

///|
test "書いた値を開き直すと同じ値と式に戻る" {
  let cases : Array[(String, @core.Cell)] = [
    ("D1", { value: Number(0.1), formula: None, style: 0, }),
    ("D2", { value: Number(-1.0e-7), formula: None, style: 0, }),
    ("D3", { value: Number(1.0e20), formula: None, style: 0, }),
    ("E1", { value: Text("x"), formula: None, style: 0, }), // 表にある文字
    ("E2", { value: Text("新しい <&>"), formula: None, style: 0, }), // 表に足す文字
    ("E3", { value: Text("_x0041_ と \u{1}"), formula: None, style: 0, }), // 逃がしの要る文字
    ("E5", { value: Text(" 前後の空白 "), formula: None, style: 0, }),
    ("F1", { value: Bool(true), formula: None, style: 0, }),
    ("F2", { value: Error(NA), formula: None, style: 0, }),
    (
      "G1",
      {
        value: Text("a\"b"),
        formula: Some(@core.Formula::normal("\"a\"\"b\"")),
        style: 0,
      },
    ),
    (
      "G2",
      { value: Empty, formula: Some(@core.Formula::normal("NOW()")), style: 0, },
    ),
    ("H1", { value: Empty, formula: None, style: 1, }), // 書式だけのセル
    (
      "H3",
      {
        value: Number(1.0),
        formula: Some({
          text: "A1:A1",
          kind: Array(@core.Range::parse("H3:H3").unwrap()),
        }),
        style: 0,
      },
    ),
  ]
  let (before, after, reopened) = edited(book => {
    for c in cases {
      set(book, c.0, c.1)
    }
  })
  for c in cases {
    assert_eq(sheet_of(reopened).get(ref(c.0)), Some(c.1), msg=c.0)
  }
  // 足した文字は表の後ろに 1 回だけ足し、uniqueCount を直す
  let sst = after.get("xl/sharedStrings.xml").unwrap()
  // 元の文字は元の位置のまま
  assert_true(sst.contains("<si><t>x</t></si><si>"))
  assert_true(
    before
    .get("xl/sharedStrings.xml")
    .unwrap()
    .contains("<si><t>x</t></si></sst>"),
  )
  assert_eq(sst.split("<si>").count(), 1 + 4)
  assert_true(sst.contains("uniqueCount=\"4\""))
}

///|
test "行の無い所のセルは、行の番号の順の位置に行を足す" {
  let (_, after, reopened) = edited(book => {
    set(book, "A4", { value: Number(4.0), formula: None, style: 0, })
    set(book, "C9", { value: Number(9.0), formula: None, style: 0, })
    set(book, "A6", { value: Number(6.0), formula: None, style: 0, })
    set(book, "C2", { value: Number(2.0), formula: None, style: 0, }) // 行の中の列の順
  })
  let sheet = after.get("xl/worksheets/sheet1.xml").unwrap()
  let order = ["r=\"3\"", "r=\"4\"", "r=\"5\"", "r=\"6\"", "r=\"7\"", "r=\"9\""].map(r => {
      sheet.find("<row " + r).unwrap()
    },
  )
  for i in 1..<order.length() {
    assert_true(order[i - 1] < order[i], msg="row \{i}")
  }
  assert_true(
    sheet.contains(
      "<c r=\"B2\"><f t=\"shared\" si=\"0\"/><v>4</v></c><c r=\"C2\"><v>2</v></c>",
    ),
  )
  for a1 in ["A4", "C9", "A6", "C2"] {
    assert_true(sheet_of(reopened).get(ref(a1)) is Some(_), msg=a1)
  }
}

///|
test "共有の式: 値だけを変えたセルは元の <f> を写し、基準の式を変えた組はセルごとの式に展開する" {
  let (_, after, reopened) = edited(book => {
    let c = sheet_of(book).get(ref("B2")).unwrap()
    set(book, "B2", { ..c, value: Number(40.0), })
  })
  let sheet = after.get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(
    sheet.contains("<c r=\"B2\"><f t=\"shared\" si=\"0\"/><v>40</v></c>"),
  )
  assert_true(sheet.contains("<f t=\"shared\" ref=\"B1:B3\" si=\"0\">A1*2</f>"))
  assert_eq(
    sheet_of(reopened).get(ref("B3")).bind(c => c.formula).map(f => f.text),
    Some("A3*2"),
  )
  // 基準を変える
  let (_, after, reopened) = edited(book => {
    set(book, "B1", {
      value: Number(3.0),
      formula: Some(@core.Formula::normal("A1*3")),
      style: 0,
    })
  })
  let sheet = after.get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(!sheet.contains("t=\"shared\""))
  let formulas = ["B1", "B2", "B3"].map(a1 => {
    sheet_of(reopened).get(ref(a1)).bind(c => c.formula).map(f => f.text)
  })
  assert_eq(formulas, [Some("A1*3"), Some("A2*2"), Some("A3*2")])
}

///|
test "セルを消す。書式の残るセルは書式だけ残す" {
  let (_, after, reopened) = edited(book => {
    sheet_of(book).remove(ref("A7"))
    set(book, "C3", { value: Empty, formula: None, style: 1, })
  })
  let sheet = after.get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(sheet.contains("<row r=\"7\"></row>"))
  assert_true(sheet.contains("<c r=\"C3\" s=\"1\"/>"))
  assert_eq(sheet_of(reopened).get(ref("A7")), None)
}

///|
test "足した書式を cellXfs と numFmts の後ろに足す" {
  let (_, after, reopened) = edited(book => {
    let st = book.workbook.styles
    st.set_num_fmt(165, "0.000")
    st.cell_formats.push({ num_fmt_id: 165, font_id: 0, fill_id: 0, })
    set(book, "A1", { value: Number(1.0), formula: None, style: 2, })
  })
  let styles = after.get("xl/styles.xml").unwrap()
  assert_true(styles.contains("<cellXfs count=\"3\">"))
  assert_true(styles.contains("<numFmts count=\"2\">"))
  assert_true(
    styles.contains("<numFmt numFmtId=\"165\" formatCode=\"0.000\"/></numFmts>"),
  )
  assert_eq(reopened.workbook.styles.num_fmt_code(165), Some("0.000"))
  assert_eq(sheet_of(reopened).get(ref("A1")).map(c => c.style), Some(2))
}

///|
test "Calc で変えたセルと下流だけを計算し、保存した値を開き直して読む" {
  let bytes = @testbook.build(wb_parts())
  let book = @xlsx.Book::open(bytes)
  let calc = @calc.Calc::new(book.workbook, today=0)
  calc.recalc_missing() |> ignore
  let report = calc
    .set_cell("S", ref("A1"), { value: Number(10.0), formula: None, style: 0, })
    .unwrap()
  assert_eq(report.skipped, [])
  let after = unzip(book.save())
  let sheet = after.get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(
    sheet.contains(
      "<c r=\"B1\"><f t=\"shared\" ref=\"B1:B3\" si=\"0\">A1*2</f><v>20</v></c>",
    ),
  )
  assert_true(sheet.contains("<c r=\"B5\"><f>SUM(B1:B3)</f><v>30</v></c>"))
  // 下流でないセルは元の文字のまま
  assert_true(
    sheet.contains("<c r=\"B2\"><f t=\"shared\" si=\"0\"/><v>4</v></c>"),
  )
  // 既定では fullCalcOnLoad を立てない
  assert_true(!after.get("xl/workbook.xml").unwrap().contains("fullCalcOnLoad"))
}

///|
test "full_calc_on_load で calcPr に fullCalcOnLoad を立てる" {
  let (_, after, _) = edited(_ => (), full_calc_on_load=true)
  assert_true(
    after
    .get("xl/workbook.xml")
    .unwrap()
    .contains("<calcPr fullCalcOnLoad=\"1\"/></workbook>"),
  )
  // calcPr があれば属性を足す
  let parts = @testbook.with_part(
    wb_parts(),
    "xl/workbook.xml",
    Some(
      @testbook.workbook_xml(
        "<sheets><sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/></sheets><calcPr calcId=\"191029\"/><extLst/>",
      ),
    ),
  )
  let out = @xlsx.Book::open(@testbook.build(parts)).save(
    full_calc_on_load=true,
  )
  assert_true(
    unzip(out)
    .get("xl/workbook.xml")
    .unwrap()
    .contains("<calcPr calcId=\"191029\" fullCalcOnLoad=\"1\"/><extLst/>"),
  )
}

///|
test "共有の文字の部品が無いブックは、文字をセルの中に書く" {
  let parts = @testbook.minimal_parts()
  let book = @xlsx.Book::open(@testbook.build(parts))
  set(book, "A1", { value: Text("a"), formula: None, style: 0, })
  let out = book.save()
  assert_true(
    unzip(out)
    .get("xl/worksheets/sheet1.xml")
    .unwrap()
    .contains(
      "<c r=\"A1\" t=\"inlineStr\"><is><t xml:space=\"preserve\">a</t></is></c>",
    ),
  )
  assert_eq(
    sheet_of(@xlsx.Book::open(out)).get(ref("A1")).map(c => c.value),
    Some(Text("a")),
  )
}

///|
test "r の無い <c> の行も、変えたセルの <c> だけを書き換える（列は行の中で数える）" {
  let sheet = "xl/worksheets/sheet1.xml"
  let xml = @testbook.sheet_xml(
    "<row r=\"1\"><c><v>1</v></c><c><v>2</v></c></row>" +
    "<row r=\"2\"><c><v>3</v></c><c><f>A2*2</f><v>6</v></c><c><v>5</v></c></row>",
  )
  let bytes = @testbook.build(
    @testbook.with_part(@testbook.minimal_parts(), sheet, Some(xml)),
  )
  let book = @xlsx.Book::open(bytes)
  // 2 行目の 3 列目（C2）。r が無いので、行の中の数え方を誤ると別の <c> を書き換える
  set(book, "C2", { value: Number(7.0), formula: None, style: 0, })
  let after = unzip(book.save())
  assert_eq(
    after.get(sheet),
    Some(xml.replace(old="<c><v>5</v></c>", new="<c r=\"C2\"><v>7</v></c>")),
  )
}
