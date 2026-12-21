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
fn cell_ref(a1 : String) -> @core.CellRef {
  @core.CellRef::parse(a1).unwrap()
}

///|
/// テスト用のブックを開き、change でモデルを変えて保存し、(元の部品, 保存した部品, 開き直したブック) を返す。
fn edited(
  change : (@xlsx.Book) -> Unit,
  full_calc_on_load~ : Bool = false,
  parts~ : Array[(String, String)] = wb_parts(),
) -> (Map[String, String], Map[String, String], @xlsx.Book) raise {
  let bytes = @testbook.build(parts)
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
  book.workbook.setup_writer().set(sheet_of(book), cell_ref(a1), cell).unwrap()
}

///|
test "変えたセルの <c> だけが変わり、ほかの部品と文字は元のまま" {
  let (before, after, reopened) = edited(book => {
    set(book, "A2", @core.Cell::new(Number(2.5)))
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
    sheet_of(reopened).get(cell_ref("A2")).map(c => c.value),
    Some(Number(2.5)),
  )
}

///|
test "セルを変えると calcChain と、その関係と型の項目を消す" {
  let (_, after, _) = edited(book => {
    set(book, "A1", @core.Cell::new(Number(5.0)))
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
    ("D1", @core.Cell::new(Number(0.1))),
    ("D2", @core.Cell::new(Number(-1.0e-7))),
    ("D3", @core.Cell::new(Number(1.0e20))),
    ("E1", @core.Cell::new(Text("x"))), // 表にある文字
    ("E2", @core.Cell::new(Text("新しい <&>"))), // 表に足す文字
    ("E3", @core.Cell::new(Text("_x0041_ と \u{1}"))), // 逃がしの要る文字
    ("E5", @core.Cell::new(Text(" 前後の空白 "))),
    ("F1", @core.Cell::new(Bool(true))),
    ("F2", @core.Cell::new(Error(NA))),
    (
      "G1",
      @core.Cell::new(Text("a\"b"), formula=@core.Formula::normal("\"a\"\"b\"")),
    ),
    ("G2", @core.Cell::new(Empty, formula=@core.Formula::normal("NOW()"))),
    ("H1", @core.Cell::new(Empty, style=1)), // 書式だけのセル
    (
      "H3",
      @core.Cell::new(Number(1.0), formula={
        text: "A1:A1",
        kind: Array(@core.Range::parse("H3:H3").unwrap()),
      }),
    ),
  ]
  let (before, after, reopened) = edited(book => {
    for c in cases {
      set(book, c.0, c.1)
    }
  })
  for c in cases {
    assert_eq(sheet_of(reopened).get(cell_ref(c.0)), Some(c.1), msg=c.0)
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
    set(book, "A4", @core.Cell::new(Number(4.0)))
    set(book, "C9", @core.Cell::new(Number(9.0)))
    set(book, "A6", @core.Cell::new(Number(6.0)))
    set(book, "C2", @core.Cell::new(Number(2.0))) // 行の中の列の順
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
    assert_true(sheet_of(reopened).get(cell_ref(a1)) is Some(_), msg=a1)
  }
}

///|
test "共有の式: 値だけを変えたセルは元の <f> を写し、基準の式を変えた組はセルごとの式に展開する" {
  let (_, after, reopened) = edited(book => {
    let c = sheet_of(book).get(cell_ref("B2")).unwrap()
    set(book, "B2", c.with_value(Number(40.0)))
  })
  let sheet = after.get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(
    sheet.contains("<c r=\"B2\"><f t=\"shared\" si=\"0\"/><v>40</v></c>"),
  )
  assert_true(sheet.contains("<f t=\"shared\" ref=\"B1:B3\" si=\"0\">A1*2</f>"))
  assert_eq(
    sheet_of(reopened).get(cell_ref("B3")).bind(c => c.formula).map(f => f.text),
    Some("A3*2"),
  )
  // 基準を変える
  let (_, after, reopened) = edited(book => {
    set(
      book,
      "B1",
      @core.Cell::new(Number(3.0), formula=@core.Formula::normal("A1*3")),
    )
  })
  let sheet = after.get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(!sheet.contains("t=\"shared\""))
  let formulas = ["B1", "B2", "B3"].map(a1 => {
    sheet_of(reopened).get(cell_ref(a1)).bind(c => c.formula).map(f => f.text)
  })
  assert_eq(formulas, [Some("A1*3"), Some("A2*2"), Some("A3*2")])
}

///|
test "セルを消す。書式の残るセルは書式だけ残す" {
  let (_, after, reopened) = edited(book => {
    book.workbook.setup_writer().remove(sheet_of(book), cell_ref("A7"))
    set(book, "C3", @core.Cell::new(Empty, style=1))
  })
  let sheet = after.get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(sheet.contains("<row r=\"7\"></row>"))
  assert_true(sheet.contains("<c r=\"C3\" s=\"1\"/>"))
  assert_eq(sheet_of(reopened).get(cell_ref("A7")), None)
}

///|
test "足した書式を cellXfs と numFmts の後ろに足す" {
  let (_, after, reopened) = edited(book => {
    let st = book.workbook.styles
    st.set_num_fmt(165, "0.000")
    st.cell_formats.push(
      @core.CellFormat::new(num_fmt_id=165, font_id=0, fill_id=0),
    )
    set(book, "A1", @core.Cell::new(Number(1.0), style=2))
  })
  let styles = after.get("xl/styles.xml").unwrap()
  assert_true(styles.contains("<cellXfs count=\"3\">"))
  assert_true(styles.contains("<numFmts count=\"2\">"))
  assert_true(
    styles.contains("<numFmt numFmtId=\"165\" formatCode=\"0.000\"/></numFmts>"),
  )
  assert_eq(reopened.workbook.styles.num_fmt_code(165), Some("0.000"))
  assert_eq(sheet_of(reopened).get(cell_ref("A1")).map(c => c.style), Some(2))
}

///|
test "Calc で変えたセルと下流だけを計算し、保存した値を開き直して読む" {
  let bytes = @testbook.build(wb_parts())
  let book = @xlsx.Book::open(bytes)
  let calc = @calc.Calc::new(book.workbook, today=0)
  calc.recalc_missing() |> ignore
  let report = calc
    .set_cell("S", cell_ref("A1"), @core.Cell::new(Number(10.0)))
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
  set(book, "A1", @core.Cell::new(Text("a")))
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
    sheet_of(@xlsx.Book::open(out)).get(cell_ref("A1")).map(c => c.value),
    Some(Text("a")),
  )
}

///|
/// sheet1.xml を sheet にした最小のブックを開き、change で変えて保存し、(保存したシートの部品, 開き直したブック)。
fn edited_sheet(
  sheet : String,
  change : (@xlsx.Book) -> Unit,
  shared_strings? : String,
) -> (String, @xlsx.Book) raise {
  let parts = @testbook.with_part(
    @testbook.minimal_parts(shared_strings?),
    "xl/worksheets/sheet1.xml",
    Some(sheet),
  )
  let book = @xlsx.Book::open(@testbook.build(parts))
  change(book)
  let out = book.save()
  (unzip(out).get("xl/worksheets/sheet1.xml").unwrap(), @xlsx.Book::open(out))
}

///|
test "モデルが読まない <f>（データテーブル、ずらせない共有の式）の上に値を書くと断り、書式だけなら元の <f> を写す" {
  let sheets = [
    "<row r=\"1\"><c r=\"A1\"><f t=\"dataTable\" ref=\"A1:A2\" dt2D=\"0\" dtr=\"0\" r1=\"B1\"/><v>1</v></c></row>",
    // 基準の式が読めないので、組の A2 は式を持たない
     "<row r=\"1\"><c r=\"A1\"><f t=\"shared\" ref=\"A1:A2\" si=\"0\">B1</f><v>0</v></c></row><row r=\"2\"><c r=\"A2\"><f t=\"shared\" si=\"0\"/><v>1</v></c></row>",
  ]
  for i, rows in sheets {
    let at = if i == 0 { "A1" } else { "A2" }
    let sheet = @testbook.sheet_xml(rows)
    let sheet = if i == 1 {
      sheet.replace(old=">B1</f>", new=">1+(</f>")
    } else {
      sheet
    }
    let refused = try {
      edited_sheet(sheet, book => {
        let c = sheet_of(book).get(cell_ref(at)).unwrap()
        set(book, at, c.with_value(Number(9.0)))
      })
      |> ignore
      false
    } catch {
      _ => true
    }
    assert_true(refused, msg=at)
    let (out, _) = edited_sheet(sheet, book => {
      let c = sheet_of(book).get(cell_ref(at)).unwrap()
      set(book, at, c.with_style(1))
    })
    assert_true(out.contains("s=\"1\"><f t="), msg=at)
  }
}

///|
test "書き直す <c> の属性: cm は元の <f> を写すときだけ、vm は値が変わらないときだけ残す" {
  let sheet = @testbook.sheet_xml(
    "<row r=\"1\"><c r=\"A1\" cm=\"1\"><f t=\"array\" ref=\"A1:A1\">1+1</f><v>2</v></c>" +
    "<c r=\"B1\" vm=\"1\" t=\"e\"><v>#VALUE!</v></c><c r=\"C1\" vm=\"2\" t=\"e\"><v>#VALUE!</v></c></row>",
  )
  let (out, _) = edited_sheet(sheet, book => {
    let a = sheet_of(book).get(cell_ref("A1")).unwrap()
    set(book, "A1", a.with_value(Number(3.0)))
    set(book, "B1", @core.Cell::new(Number(1.0)))
    let c = sheet_of(book).get(cell_ref("C1")).unwrap()
    set(book, "C1", c.with_style(1))
  })
  assert_true(
    out.contains(
      "<c r=\"A1\" cm=\"1\"><f t=\"array\" ref=\"A1:A1\">1+1</f><v>3</v></c>",
    ),
  )
  assert_true(out.contains("<c r=\"B1\"><v>1</v></c>"))
  assert_true(
    out.contains("<c r=\"C1\" vm=\"2\" t=\"e\" s=\"1\"><v>#VALUE!</v></c>"),
  )
  // 式を書き換えると cm を外す
  let (out, _) = edited_sheet(sheet, book => {
    set(
      book,
      "A1",
      @core.Cell::new(Number(4.0), formula=@core.Formula::normal("2+2")),
    )
  })
  assert_true(out.contains("<c r=\"A1\"><f>2+2</f><v>4</v></c>"))
}

///|
test "接頭辞の付いたシートには、足す要素にも同じ接頭辞を付け、dimension を広げる" {
  let sheet = "<?xml version=\"1.0\"?><x:worksheet xmlns:x=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\">" +
    "<x:dimension ref=\"A1\"/><x:sheetData><x:row r=\"1\"><x:c r=\"A1\"><x:v>1</x:v></x:c></x:row></x:sheetData></x:worksheet>"
  let (out, reopened) = edited_sheet(sheet, book => {
    set(book, "B1", @core.Cell::new(Number(2.0)))
    set(
      book,
      "A3",
      @core.Cell::new(Number(3.0), formula=@core.Formula::normal("A1+B1")),
    )
  })
  assert_true(
    out.contains(
      "<x:row r=\"1\"><x:c r=\"A1\"><x:v>1</x:v></x:c><x:c r=\"B1\"><x:v>2</x:v></x:c></x:row>" +
      "<x:row r=\"3\"><x:c r=\"A3\"><x:f>A1+B1</x:f><x:v>3</x:v></x:c></x:row>",
    ),
  )
  assert_true(out.contains("<x:dimension ref=\"A1:B3\"/>"))
  assert_eq(
    sheet_of(reopened).get(cell_ref("B1")).map(c => c.value),
    Some(Number(2.0)),
  )
}

///|
test "行にセルを足すと spans を外し、範囲の中の dimension は元のまま" {
  let (_, after, _) = edited(book => {
    set(book, "C1", @core.Cell::new(Number(1.0)))
  })
  let sheet = after.get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(sheet.contains("<row r=\"1\"><c r=\"A1\">"))
  // 既にある行のセルを変えるだけなら spans は残す
  let (_, after, _) = edited(book => {
    set(book, "A1", @core.Cell::new(Number(5.0)))
  })
  assert_true(
    after
    .get("xl/worksheets/sheet1.xml")
    .unwrap()
    .contains("<row r=\"1\" spans=\"1:3\">"),
  )
}

///|
test "r の無い <c> の前のセルを消しても、後ろのセルの列は変わらない" {
  let sheet = @testbook.sheet_xml(
    "<row r=\"1\"><c r=\"A1\"><v>1</v></c><c><v>2</v></c><c><v>3</v></c></row>",
  )
  let (out, reopened) = edited_sheet(sheet, book => {
    book.workbook.setup_writer().remove(sheet_of(book), cell_ref("A1"))
  })
  assert_true(
    out.contains(
      "<row r=\"1\"><c r=\"B1\"><v>2</v></c><c r=\"C1\"><v>3</v></c></row>",
    ),
  )
  assert_eq(sheet_of(reopened).get(cell_ref("A1")), None)
  assert_eq(
    sheet_of(reopened).get(cell_ref("C1")).map(c => c.value),
    Some(Number(3.0)),
  )
}

///|
test "書式付きの共有の文字は、同じ文字の新しいセルに使い回さず、値の変わらないセルは元の項目を指したまま" {
  let sst = "<si><r><rPr><b/></rPr><t>x</t></r></si><si><t>y</t></si>"
  let sheet = @testbook.sheet_xml(
    "<row r=\"1\"><c r=\"A1\" t=\"s\"><v>0</v></c></row>",
  )
  let (out, reopened) = edited_sheet(
    sheet,
    book => {
      set(book, "B1", @core.Cell::new(Text("x")))
      set(book, "C1", @core.Cell::new(Text("y")))
      let a = sheet_of(book).get(cell_ref("A1")).unwrap()
      set(book, "A1", a.with_style(1))
    },
    shared_strings=sst,
  )
  assert_true(
    out.contains(
      "<c r=\"A1\" t=\"s\" s=\"1\"><v>0</v></c><c r=\"B1\" t=\"s\"><v>2</v></c><c r=\"C1\" t=\"s\"><v>1</v></c>",
    ),
  )
  assert_eq(
    sheet_of(reopened).get(cell_ref("B1")).map(c => c.value),
    Some(Text("x")),
  )
}

///|
test "セルと足した書式のほかのモデルの変更は、保存で断る" {
  let cases : Array[(String, (@xlsx.Book) -> Unit raise)] = [
    (
      "記録の無いシートの名前",
      book => book.workbook.setup_writer().rename_sheet(0, "T").unwrap(),
    ),
    ("シートの表示", book => sheet_of(book).set_visibility(Hidden)),
    (
      "定義された名前",
      book => {
        book.workbook
        .add_defined_name({
          name: "N",
          local_sheet: None,
          formula: "S!$A$1",
          hidden: false,
        })
        .unwrap()
      },
    ),
    (
      "元の書式",
      book => book.workbook.styles.cell_formats[1] = @core.CellFormat::new(),
    ),
    (
      "元の表示の形式",
      book => book.workbook.styles.set_num_fmt(164, "0.00"),
    ),
    (
      "元のフォント",
      book => {
        book.workbook.styles.fonts[0] = { ..@core.Font::default(), bold: true, }
      },
    ),
    (
      "元の塗り",
      book => book.workbook.styles.fills[0] = Solid(Rgb(0xFFFF0000)),
    ),
  ]
  for c in cases {
    let book = @xlsx.Book::open(@testbook.build(wb_parts()))
    (c.1)(book)
    let refused = try {
      book.save() |> ignore
      false
    } catch {
      _ => true
    }
    assert_true(refused, msg=c.0)
  }
}

///|
test "セルを変えずに書式だけを足すと、calcChain を残す。numFmts の無い styles には最初の子として足す" {
  let parts = @testbook.with_part(
    wb_parts(),
    "xl/styles.xml",
    Some(
      @testbook.styles_xml(
        "<fonts count=\"1\"><font/></fonts><fills count=\"1\"><fill/></fills><cellXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\"/></cellXfs>",
      ),
    ),
  )
  let book = @xlsx.Book::open(@testbook.build(parts))
  book.workbook.styles.set_num_fmt(170, "0.0000")
  book.workbook.styles.cell_formats.push(@core.CellFormat::new(num_fmt_id=170))
  let after = unzip(book.save())
  assert_true(after.get("xl/calcChain.xml") is Some(_))
  assert_true(
    after
    .get("xl/styles.xml")
    .unwrap()
    .contains(
      "<numFmts count=\"1\"><numFmt numFmtId=\"170\" formatCode=\"0.0000\"/></numFmts><fonts",
    ),
  )
}

///|
test "calcPr の無い workbook では、calcPr より後に来る子の前に足す" {
  let parts = @testbook.with_part(
    wb_parts(),
    "xl/workbook.xml",
    Some(
      @testbook.workbook_xml(
        "<sheets><sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/></sheets><fileRecoveryPr/><extLst/>",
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
    .contains("</sheets><calcPr fullCalcOnLoad=\"1\"/><fileRecoveryPr/>"),
  )
}

///|
test "足した書式の横の揃えを alignment に書き、標準なら書かない" {
  let (_, after, reopened) = edited(book => {
    let st = book.workbook.styles
    st.cell_formats.push(@core.CellFormat::new(horizontal=Center))
    st.cell_formats.push(@core.CellFormat::new())
    st.cell_formats.push(@core.CellFormat::new(horizontal=Right, wrap=true))
    set(book, "A1", @core.Cell::new(Number(1.0), style=2))
  })
  let styles = after.get("xl/styles.xml").unwrap()
  assert_true(
    styles.contains(
      "<xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyAlignment=\"1\"><alignment horizontal=\"center\"/></xf><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyAlignment=\"1\"><alignment horizontal=\"right\" wrapText=\"1\"/></xf></cellXfs>",
    ),
    msg=styles,
  )
  let formats = reopened.workbook.styles.cell_formats
  assert_eq(formats[2].horizontal, Center)
  assert_eq(formats[3].horizontal, General)
  assert_eq(formats[3].wrap, false)
  assert_eq(formats[4].wrap, true)
}

///|
test "足した書式の borderId を書き、足した罫線を <borders> の後ろに足す" {
  let parts = @testbook.with_part(
    wb_parts(),
    "xl/styles.xml",
    Some(
      @testbook.styles_xml(
        "<fonts count=\"1\"><font/></fonts><fills count=\"1\"><fill/></fills>" +
        "<borders count=\"2\"><border/><border><left style=\"thin\"/></border></borders>" +
        "<cellXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\"/></cellXfs>",
      ),
    ),
  )
  let book = @xlsx.Book::open(@testbook.build(parts))
  book.workbook.styles.cell_formats.push(@core.CellFormat::new(border_id=1))
  let styles = unzip(book.save()).get("xl/styles.xml").unwrap()
  assert_true(
    styles.contains(
      "<xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"1\" xfId=\"0\" applyBorder=\"1\"/></cellXfs>",
    ),
    msg=styles,
  )
  // 足した罫線は <borders> の後ろに足し、元の <border> は書き換えない。開き直すと同じ罫線に読める
  let book = @xlsx.Book::open(@testbook.build(parts))
  let added : @core.Border = {
    left: None,
    right: Some({ style: Medium, color: None, }),
    top: None,
    bottom: Some({ style: Thin, color: Some(Rgb(0xFFFF0000)), }),
  }
  book.workbook.styles.borders.push(added)
  book.workbook.styles.cell_formats.push(@core.CellFormat::new(border_id=2))
  let saved = book.save()
  let styles = unzip(saved).get("xl/styles.xml").unwrap()
  assert_true(
    styles.contains(
      "<borders count=\"3\"><border/><border><left style=\"thin\"/></border><border><left/><right style=\"medium\"/><top/><bottom style=\"thin\"><color rgb=\"FFFF0000\"/></bottom><diagonal/></border></borders>",
    ),
    msg=styles,
  )
  let again = @xlsx.Book::open(saved)
  assert_eq(again.workbook.styles.borders[2], added)
  assert_eq(again.workbook.styles.cell_formats[1].border_id, 2)
}

///|
test "with_num_fmt で足した書式は、元の xf を写して表示の形式だけを替える" {
  let parts = @testbook.with_part(
    wb_parts(),
    "xl/styles.xml",
    Some(
      @testbook.styles_xml(
        "<fonts count=\"1\"><font/></fonts><fills count=\"1\"><fill/></fills>" +
        "<borders count=\"2\"><border/><border><left style=\"thin\"/></border></borders>" +
        "<cellXfs count=\"2\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\"/>" +
        "<xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"1\" xfId=\"0\" applyBorder=\"1\" applyAlignment=\"1\"><alignment vertical=\"top\" wrapText=\"1\"/><protection locked=\"0\"/></xf></cellXfs>",
      ),
    ),
  )
  let book = @xlsx.Book::open(@testbook.build(parts))
  let st = book.workbook.styles
  assert_eq(st.with_num_fmt(1, 14).value, 2)
  assert_eq(st.with_num_fmt(0, 22).value, 3)
  let styles = unzip(book.save()).get("xl/styles.xml").unwrap()
  assert_true(
    styles.contains(
      "<xf numFmtId=\"14\" fontId=\"0\" fillId=\"0\" borderId=\"1\" xfId=\"0\" applyBorder=\"1\" applyAlignment=\"1\" applyNumberFormat=\"1\"><alignment vertical=\"top\" wrapText=\"1\"/><protection locked=\"0\"/></xf>" +
      "<xf numFmtId=\"22\" fontId=\"0\" fillId=\"0\" applyNumberFormat=\"1\"/></cellXfs>",
    ),
    msg=styles,
  )
  // 元の xf は書き換えない
  assert_true(
    styles.contains(
      "<cellXfs count=\"4\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\"/><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"1\"",
    ),
    msg=styles,
  )
}

///|
test "r の無い <c> の行で、行の中で数えた列のセルを書き換える" {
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
  set(book, "C2", @core.Cell::new(Number(7.0)))
  let after = unzip(book.save())
  assert_eq(
    after.get(sheet),
    Some(
      xml.replace(
        old="<c><v>3</v></c><c><f>A2*2</f><v>6</v></c><c><v>5</v></c>",
        new="<c r=\"A2\"><v>3</v></c><c r=\"B2\"><f>A2*2</f><v>6</v></c><c r=\"C2\"><v>7</v></c>",
      ),
    ),
  )
}

///|
test "こぼれる式は動的配列の印（cm）を付けた配列数式で書き、結果が 1 つのセルなら普通の式、#SPILL! と #CALC! は #VALUE! で書く" {
  fn spill(r : String, v : @core.Value) -> @core.Cell {
    let f : @core.Formula = {
      text: "SEQUENCE(2)",
      kind: Spill(@core.Range::parse(r).unwrap()),
    }
    @core.Cell::new(v, formula=f)
  }
  let r = (a1 : String) => @core.Range::parse(a1).unwrap()
  // (説明, 開く前の metadata.xml, 保存した metadata.xml, J1 と K1 の開始タグの cm の属性, 開き直した J1, K1 の種類)
  let cases : Array[
    (String, String?, String?, String, @core.FormulaKind, @core.FormulaKind),
  ] = [
    (
      "metadata.xml が無ければ部品ごと足す",
      None,
      Some(
        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n" +
        "<metadata xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:xda=\"http://schemas.microsoft.com/office/spreadsheetml/2017/dynamicarray\">" +
        "<metadataTypes count=\"1\">" +
        dapr_type("") +
        "</metadataTypes>" +
        "<futureMetadata name=\"XLDAPR\" count=\"1\"><bk><extLst><ext uri=\"{bdbb8cdc-fa1e-496e-a857-3c3f30c029c3}\"><xda:dynamicArrayProperties fDynamic=\"1\" fCollapsed=\"0\"/></ext></extLst></bk></futureMetadata>" +
        "<cellMetadata count=\"1\"><bk><rc t=\"1\" v=\"0\"/></bk></cellMetadata></metadata>",
      ),
      " cm=\"1\"",
      Spill(r("J1:J2")),
      Spill(r("K1")),
    ),
    (
      "動的配列の印がある",
      Some(@testbook.dynamic_metadata),
      Some(@testbook.dynamic_metadata),
      " cm=\"1\"",
      Spill(r("J1:J2")),
      Spill(r("K1")),
    ),
    (
      "型も cellMetadata も無い",
      Some(meta_xml("", rich_type("") + "</metadataTypes>" + rich_values)),
      Some(
        meta_xml(
          "",
          rich_type("") +
          dapr_type("") +
          "</metadataTypes>" +
          future("", 1, dapr_bk("")) +
          "<cellMetadata count=\"1\"><bk><rc t=\"2\" v=\"0\"/></bk></cellMetadata>" +
          rich_values,
          types=2,
        ),
      ),
      " cm=\"1\"",
      Spill(r("J1:J2")),
      Spill(r("K1")),
    ),
    (
      "別の型を指す cellMetadata の後ろに足し、前の番号は変えない",
      Some(
        meta_xml(
          "",
          rich_type("") +
          "</metadataTypes><cellMetadata count=\"1\"><bk><rc t=\"1\" v=\"0\"/></bk></cellMetadata>",
        ),
      ),
      Some(
        meta_xml(
          "",
          rich_type("") +
          dapr_type("") +
          "</metadataTypes>" +
          future("", 1, dapr_bk("")) +
          "<cellMetadata count=\"2\"><bk><rc t=\"1\" v=\"0\"/></bk><bk><rc t=\"2\" v=\"0\"/></bk></cellMetadata>",
          types=2,
        ),
      ),
      " cm=\"2\"",
      Spill(r("J1:J2")),
      Spill(r("K1")),
    ),
    (
      "XLDAPR の型と fDynamic の無い bk があり、cellMetadata が空",
      Some(
        meta_xml(
          "",
          dapr_type("") +
          "</metadataTypes>" +
          future("", 1, dapr_bk("", dynamic=false)) +
          "<cellMetadata count=\"0\"/>",
        ),
      ),
      Some(
        meta_xml(
          "",
          dapr_type("") +
          "</metadataTypes>" +
          future("", 2, dapr_bk("", dynamic=false) + dapr_bk("")) +
          "<cellMetadata count=\"1\"><bk><rc t=\"1\" v=\"1\"/></bk></cellMetadata>",
        ),
      ),
      " cm=\"1\"",
      Spill(r("J1:J2")),
      Spill(r("K1")),
    ),
    (
      "根に接頭辞がある",
      Some(meta_xml("x:", rich_type("x:") + "</x:metadataTypes>")),
      Some(
        meta_xml(
          "x:",
          rich_type("x:") +
          dapr_type("x:") +
          "</x:metadataTypes>" +
          future("x:", 1, dapr_bk("x:")) +
          "<x:cellMetadata count=\"1\"><x:bk><x:rc t=\"2\" v=\"0\"/></x:bk></x:cellMetadata>",
          types=2,
        ),
      ),
      " cm=\"1\"",
      Spill(r("J1:J2")),
      Spill(r("K1")),
    ),
  ]
  for c in cases {
    let parts = match c.1 {
      Some(m) => @testbook.with_metadata(wb_parts(), m)
      None => wb_parts()
    }
    let (_, after, reopened) = edited(
      book => {
        set(book, "J1", spill("J1:J2", Number(1.0)))
        set(book, "J2", @core.Cell::new(Number(2.0)))
        set(book, "K1", spill("K1", Error(Spill)))
        set(book, "L1", @core.Cell::new(Error(Calc)))
        set(book, "M1", spill("M1", Number(3.0)))
      },
      parts~,
    )
    let xml = after.get("xl/worksheets/sheet1.xml").unwrap()
    let k1_f = match c.5 {
      Normal => "<f>SEQUENCE(2)</f>"
      _ => "<f t=\"array\" ref=\"K1\">SEQUENCE(2)</f>"
    }
    // (含む文字, 説明)
    let want = [
      (
        "<c r=\"J1\"\{c.3}><f t=\"array\" ref=\"J1:J2\">SEQUENCE(2)</f>",
        "範囲のある式",
      ),
      (
        "<c r=\"K1\" t=\"e\"\{c.3}>\{k1_f}<v>#VALUE!</v></c>",
        "#SPILL! の持ち主だけの式",
      ),
      ("<c r=\"L1\" t=\"e\"><v>#VALUE!</v></c>", "#CALC!"),
      (
        "<c r=\"M1\"><f>SEQUENCE(2)</f><v>3</v></c>", "結果が 1 つのセルの式",
      ),
    ]
    for w in want {
      assert_true(xml.contains(w.0), msg=c.0 + ": " + w.1 + "\n" + xml)
    }
    assert_eq(after.get("xl/metadata.xml"), c.2, msg=c.0)
    // 開き直したブックが印を読めるのは、関係があるため。種類の項目も Excel が部品を開くのに要る
    assert_true(
      after
      .get("[Content_Types].xml")
      .unwrap()
      .contains(
        "<Override PartName=\"/xl/metadata.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheetMetadata+xml\"/>",
      ),
      msg=c.0,
    )
    let kind = (a1 : String) => {
      sheet_of(reopened).get(cell_ref(a1)).bind(c => c.formula).map(f => f.kind)
    }
    assert_eq(kind("J1"), Some(c.4), msg=c.0)
    assert_eq(kind("K1"), Some(c.5), msg=c.0)
    assert_eq(kind("M1"), Some(Normal), msg=c.0)
  }
}

///|
test "こぼれる式に印を付けない保存では、metadata.xml を変えない" {
  let m = meta_xml("", rich_type("") + "</metadataTypes>" + rich_values)
  let (_, after, _) = edited(
    book => set(book, "A1", @core.Cell::new(Number(5.0))),
    parts=@testbook.with_metadata(wb_parts(), m),
  )
  assert_eq(after.get("xl/metadata.xml"), Some(m))
}

///|
/// metadata.xml の全文。body は metadataTypes の子から後ろ（metadataTypes の閉じタグを含む）。p は要素の接頭辞。
fn meta_xml(p : String, body : String, types~ : Int32 = 1) -> String {
  let ns = if p == "" { "xmlns" } else { "xmlns:x" }
  "<?xml version=\"1.0\"?><\{p}metadata \{ns}=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\">" +
  "<\{p}metadataTypes count=\"\{types}\">" +
  body +
  "</\{p}metadata>"
}

///|
fn rich_type(p : String) -> String {
  "<\{p}metadataType name=\"XLRICHVALUE\" minSupportedVersion=\"120000\"/>"
}

///|
let rich_values : String = "<valueMetadata count=\"1\"><bk><rc t=\"1\" v=\"0\"/></bk></valueMetadata>"

///|
fn dapr_type(p : String) -> String {
  "<\{p}metadataType name=\"XLDAPR\" minSupportedVersion=\"120000\" copy=\"1\" pasteAll=\"1\" pasteValues=\"1\" merge=\"1\" splitFirst=\"1\" rowColShift=\"1\" clearFormats=\"1\" clearComments=\"1\" assign=\"1\" coerce=\"1\" cellMeta=\"1\"/>"
}

///|
fn dapr_bk(p : String, dynamic~ : Bool = true) -> String {
  let f = if dynamic { "1" } else { "0" }
  "<\{p}bk><\{p}extLst><\{p}ext uri=\"{bdbb8cdc-fa1e-496e-a857-3c3f30c029c3}\"><xda:dynamicArrayProperties xmlns:xda=\"http://schemas.microsoft.com/office/spreadsheetml/2017/dynamicarray\" fDynamic=\"\{f}\" fCollapsed=\"0\"/></\{p}ext></\{p}extLst></\{p}bk>"
}

///|
fn future(p : String, count : Int32, bks : String) -> String {
  "<\{p}futureMetadata name=\"XLDAPR\" count=\"\{count}\">\{bks}</\{p}futureMetadata>"
}

///|
/// 書式の追加のテスト用の styles.xml。フォント 2 つ（1 は太字）、塗り 2 つ、xf 3 つ
/// （1 は縦の揃えと折り返しと保護、2 は中央の揃え）。
fn format_parts() -> Array[(String, String)] {
  @testbook.with_part(
    wb_parts(),
    "xl/styles.xml",
    Some(
      @testbook.styles_xml(
        "<numFmts count=\"1\"><numFmt numFmtId=\"164\" formatCode=\"0.0\"/></numFmts>" +
        "<fonts count=\"2\"><font><sz val=\"11\"/><color theme=\"1\"/><name val=\"Calibri\"/></font><font><b/><sz val=\"11\"/><name val=\"Calibri\"/></font></fonts>" +
        "<fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills>" +
        "<borders count=\"1\"><border/></borders>" +
        "<cellXfs count=\"3\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/>" +
        "<xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyAlignment=\"1\"><alignment vertical=\"top\" wrapText=\"1\"/><protection locked=\"0\"/></xf>" +
        "<xf numFmtId=\"0\" fontId=\"1\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyAlignment=\"1\"><alignment horizontal=\"center\"/></xf></cellXfs>",
      ),
    ),
  )
}

///|
fn patch(
  num_fmt? : String,
  bold? : Bool,
  italic? : Bool,
  fill? : @core.FillPatch,
  horizontal? : @core.HAlign,
  vertical? : @core.VAlign,
  wrap? : Bool,
  font_color? : @core.FontColorPatch,
  underline? : Bool,
) -> @core.FormatPatch {
  {
    num_fmt: num_fmt.map(c => @core.NumFmtSpec::Code(c)),
    bold,
    italic,
    fill,
    horizontal,
    vertical,
    wrap,
    font_color,
    underline,
  }
}

///|
test "with_format で足した書式は、元の xf を写して変わった項目だけを替える" {
  // (元の書式, 指定, 足した xf の文字)
  let cases : Array[(Int32, @core.FormatPatch, String)] = [
    (
      1,
      patch(horizontal=Center),
      "<xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyAlignment=\"1\"><alignment vertical=\"top\" wrapText=\"1\" horizontal=\"center\"/><protection locked=\"0\"/></xf>",
    ),
    (
      2,
      patch(horizontal=General),
      "<xf numFmtId=\"0\" fontId=\"1\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyAlignment=\"1\"><alignment/></xf>",
    ),
    (
      0,
      patch(horizontal=Right),
      "<xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyAlignment=\"1\"><alignment horizontal=\"right\"/></xf>",
    ),
    // 折り返しを外すと wrapText だけを消し、縦の揃えは残す
    (
      1,
      patch(wrap=false),
      "<xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyAlignment=\"1\"><alignment vertical=\"top\"/><protection locked=\"0\"/></xf>",
    ),
    // 折り返しを付けると、横の揃えは残して wrapText を足す
    (
      2,
      patch(wrap=true),
      "<xf numFmtId=\"0\" fontId=\"1\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyAlignment=\"1\"><alignment horizontal=\"center\" wrapText=\"1\"/></xf>",
    ),
    // alignment の無い xf に折り返しを付ける
    (
      0,
      patch(wrap=true),
      "<xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyAlignment=\"1\"><alignment wrapText=\"1\"/></xf>",
    ),
    // 縦の揃えを下（既定）に戻すと vertical だけを消し、wrapText は残す
    (
      1,
      patch(vertical=Bottom),
      "<xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyAlignment=\"1\"><alignment wrapText=\"1\"/><protection locked=\"0\"/></xf>",
    ),
    // 縦の揃えを替えると、その場で値だけを替える
    (
      1,
      patch(vertical=Center),
      "<xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyAlignment=\"1\"><alignment vertical=\"center\" wrapText=\"1\"/><protection locked=\"0\"/></xf>",
    ),
    // 横の揃えを残して縦の揃えを足す
    (
      2,
      patch(vertical=Top),
      "<xf numFmtId=\"0\" fontId=\"1\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyAlignment=\"1\"><alignment horizontal=\"center\" vertical=\"top\"/></xf>",
    ),
    // alignment の無い xf に縦の揃えを付ける
    (
      0,
      patch(vertical=Center),
      "<xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyAlignment=\"1\"><alignment vertical=\"center\"/></xf>",
    ),
    // 揃えを変えなければ alignment を書かない
    (
      0,
      patch(bold=true),
      "<xf numFmtId=\"0\" fontId=\"2\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyFont=\"1\"/>",
    ),
    (
      0,
      patch(num_fmt="0.000", fill=SolidFill(Rgb(0xFFFF8800))),
      "<xf numFmtId=\"165\" fontId=\"0\" fillId=\"2\" borderId=\"0\" xfId=\"0\" applyNumberFormat=\"1\" applyFill=\"1\"/>",
    ),
  ]
  for c in cases {
    let book = @xlsx.Book::open(@testbook.build(format_parts()))
    let style = book.workbook.styles.with_format(c.0, c.1).unwrap().value
    assert_eq(style, 3)
    let styles = unzip(book.save()).get("xl/styles.xml").unwrap()
    assert_true(
      styles.contains("<cellXfs count=\"4\">") &&
      styles.contains(c.2 + "</cellXfs>"),
      msg=styles,
    )
    // 元の xf は書き換えない
    assert_true(
      styles.contains(
        "<xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyAlignment=\"1\"><alignment vertical=\"top\" wrapText=\"1\"/><protection locked=\"0\"/></xf>",
      ),
      msg=styles,
    )
  }
}

///|
test "足したフォントは元の <font> を写して <b/> だけを替え、足した塗りは solid で書く" {
  let book = @xlsx.Book::open(@testbook.build(format_parts()))
  let st = book.workbook.styles
  assert_eq(st.with_format(0, patch(bold=true)).unwrap().value, 3)
  assert_eq(st.with_format(2, patch(bold=false)).unwrap().value, 4)
  assert_eq(
    st.with_format(0, patch(fill=SolidFill(Rgb(0xFFFF8800)))).unwrap().value,
    5,
  )
  assert_eq(st.with_format(0, patch(num_fmt="0.000")).unwrap().value, 6)
  let styles = unzip(book.save()).get("xl/styles.xml").unwrap()
  assert_true(
    styles.contains(
      "<fonts count=\"4\"><font><sz val=\"11\"/><color theme=\"1\"/><name val=\"Calibri\"/></font><font><b/><sz val=\"11\"/><name val=\"Calibri\"/></font>" +
      "<font><b/><sz val=\"11\"/><color theme=\"1\"/><name val=\"Calibri\"/></font><font><sz val=\"11\"/><name val=\"Calibri\"/></font></fonts>",
    ),
    msg=styles,
  )
  assert_true(
    styles.contains(
      "<fills count=\"3\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill>" +
      "<fill><patternFill patternType=\"solid\"><fgColor rgb=\"FFFF8800\"/><bgColor indexed=\"64\"/></patternFill></fill></fills>",
    ),
    msg=styles,
  )
  assert_true(
    styles.contains(
      "<numFmts count=\"2\"><numFmt numFmtId=\"164\" formatCode=\"0.0\"/><numFmt numFmtId=\"165\" formatCode=\"0.000\"/></numFmts>",
    ),
    msg=styles,
  )
  assert_true(styles.contains("<cellXfs count=\"7\">"), msg=styles)
}

///|
test "with_format で足した書式は、保存して開き直すと同じ書式に読める" {
  let rand = @random.Rand::chacha8()
  let fmts = ["0.000", "yyyy/mm/dd", "0.00", "#,##0"]
  let aligns : Array[@core.HAlign] = [General, Left, Center, Right]
  let valigns : Array[@core.VAlign] = [
    Top,
    Center,
    Bottom,
    Justify,
    Distributed,
  ]
  for round = 0; round < 20; round = round + 1 {
    let book = @xlsx.Book::open(@testbook.build(format_parts()))
    let st = book.workbook.styles
    let added = []
    for i = 0; i < 6; i = i + 1 {
      let p = patch(
        num_fmt?=if rand.int(limit=2) == 0 {
          None
        } else {
          Some(fmts[rand.int(limit=fmts.length())])
        },
        bold?=if rand.int(limit=2) == 0 {
          None
        } else {
          Some(rand.int(limit=2) == 0)
        },
        italic?=if rand.int(limit=2) == 0 {
          None
        } else {
          Some(rand.int(limit=2) == 0)
        },
        fill?=match rand.int(limit=3) {
          0 => None
          1 => Some(ClearFill)
          _ => Some(SolidFill(Rgb(0xFF000000 | rand.uint(limit=0x1000000))))
        },
        horizontal?=if rand.int(limit=2) == 0 {
          None
        } else {
          Some(aligns[rand.int(limit=aligns.length())])
        },
        vertical?=if rand.int(limit=2) == 0 {
          None
        } else {
          Some(valigns[rand.int(limit=valigns.length())])
        },
      )
      let base = rand.int(limit=st.cell_formats.length())
      added.push(st.with_format(base, p).unwrap().value)
    }
    let look = (st : @core.StyleTable, i : Int32) => {
      let f = st.cell_formats[i]
      (
        st.num_fmt_code(f.num_fmt_id),
        st.fonts[f.font_id].bold,
        st.fonts[f.font_id].italic,
        st.fills[f.fill_id],
        f.horizontal,
        f.vertical,
      )
    }
    let want = added.map(i => look(st, i))
    let reopened = @xlsx.Book::open(book.save())
    let got = added.map(i => look(reopened.workbook.styles, i))
    assert_eq(got, want, msg="round \{round}")
  }
}

///|
test "開き直して同じ書式を当てても、前の保存で足した xf とフォントを使い、styles.xml は増えない" {
  let p = patch(
    num_fmt="0.000",
    bold=true,
    fill=SolidFill(Rgb(0xFFFF8800)),
    horizontal=Center,
  )
  let book = @xlsx.Book::open(@testbook.build(format_parts()))
  let first = book.workbook.styles.with_format(1, p).unwrap().value
  let saved = book.save()
  let again = @xlsx.Book::open(saved)
  assert_eq(again.workbook.styles.with_format(1, p).unwrap().value, first)
  // 太字を外すと元のフォントの組に戻り、元の xf 1 を使う
  assert_eq(
    again.workbook.styles
    .with_format(
      first,
      patch(num_fmt="General", bold=false, fill=ClearFill, horizontal=General),
    )
    .unwrap().value,
    1,
  )
  let styles = (b : Bytes) => unzip(b).get("xl/styles.xml").unwrap()
  assert_eq(styles(again.save()), styles(saved))
}

///|
test "組はモデルが持たない部分で分ける。下線や保護の違うフォントと xf は使わない" {
  let parts = @testbook.with_part(
    wb_parts(),
    "xl/styles.xml",
    Some(
      @testbook.styles_xml(
        "<fonts count=\"2\"><font><sz val=\"11\"/></font><font><b/><u/><sz val=\"11\"/></font></fonts>" +
        "<fills count=\"1\"><fill/></fills><borders count=\"1\"><border/></borders>" +
        "<cellXfs count=\"2\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/>" +
        "<xf numFmtId=\"2\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"><protection locked=\"0\"/></xf></cellXfs>",
      ),
    ),
  )
  let st = @xlsx.Book::open(@testbook.build(parts)).workbook.styles
  // 下線の付いた太字のフォント 1 は、フォント 0 の太字にしない
  let b = st.with_format(0, patch(bold=true)).unwrap().value
  assert_eq(st.cell_formats[b].font_id, 2)
  // 保護の違う xf 1 は、xf 0 に 0.00 を当てた書式にしない
  let n = st.with_format(0, patch(num_fmt="0.00")).unwrap().value
  assert_true(n != 1 && n >= 2)
}

///|
test "共有文字列の count は、保存した後の t=\"s\" のセルの数に数え直す" {
  // A7 と A8 が共有の文字の x を指す。sst_attrs は元の <sst> の属性
  let parts_with = (sst_attrs : String) => {
    let parts = wb_parts()
    let sheet = part_of(parts, "xl/worksheets/sheet1.xml").replace(
      old="</row></sheetData>",
      new="</row><row r=\"8\"><c r=\"A8\" t=\"s\"><v>0</v></c></row></sheetData>",
    )
    let parts = @testbook.with_part(
      parts,
      "xl/worksheets/sheet1.xml",
      Some(sheet),
    )
    @testbook.with_part(
      parts,
      "xl/sharedStrings.xml",
      Some(
        @testbook.shared_strings_xml("<si><t>x</t></si>").replace(
          old="<sst ",
          new="<sst \{sst_attrs} ",
        ),
      ),
    )
  }
  let text = (s : String) => (@core.Cell::new(Text(s)) : @core.Cell)
  let delete_row = (at : Int32) => {
    (book : @xlsx.Book) => {
      @calc.Calc::new(book.workbook, today=0).edit_lines(
        "S",
        Delete(axis=Rows, at~, count=1, across=Whole),
      )
      |> ignore
    }
  }
  // (名前, 元の <sst> の属性, 変え方, 保存した <sst> の開始タグ)
  let cases : Array[(String, String, (@xlsx.Book) -> Unit, String)] = [
    (
      "文字のセルを行ごと消すと減る",
      "count=\"2\" uniqueCount=\"1\"",
      delete_row(7),
      "count=\"1\" uniqueCount=\"1\"",
    ),
    (
      "文字のセルを数にすると減る",
      "count=\"2\" uniqueCount=\"1\"",
      book => set(book, "A7", @core.Cell::new(Number(1.0))),
      "count=\"1\" uniqueCount=\"1\"",
    ),
    (
      "新しい文字を書くと、count と uniqueCount が増える",
      "count=\"2\" uniqueCount=\"1\"",
      book => set(book, "C1", text("y")),
      "count=\"3\" uniqueCount=\"2\"",
    ),
    (
      "元の count が古くても、数え直す",
      "count=\"9\" uniqueCount=\"1\"",
      book => set(book, "A1", @core.Cell::new(Number(5.0))),
      "count=\"2\" uniqueCount=\"1\"",
    ),
    (
      "元に count が無ければ足さない",
      "uniqueCount=\"1\"",
      delete_row(7),
      "<sst uniqueCount=\"1\" xmlns",
    ),
  ]
  for c in cases {
    let (_, after, _) = edited(c.2, parts=parts_with(c.1))
    let sst = after.get("xl/sharedStrings.xml").unwrap()
    let head = sst.split(">").to_array()[1].to_owned() + ">"
    assert_true(head.contains(c.3), msg="\{c.0}: \{head}")
  }
}

///|
test "共有文字列を指すセルの数が変わらなければ、sharedStrings.xml は元のバイト列のまま" {
  let parts = @testbook.with_part(
    wb_parts(),
    "xl/sharedStrings.xml",
    Some(
      @testbook.shared_strings_xml("<si><t>x</t></si>").replace(
        old="<sst ",
        new="<sst count=\"1\" uniqueCount=\"1\" ",
      ),
    ),
  )
  let (before, after, _) = edited(
    book => set(book, "A2", @core.Cell::new(Number(2.5))),
    parts~,
  )
  assert_eq(
    after.get("xl/sharedStrings.xml"),
    before.get("xl/sharedStrings.xml"),
  )
}

///|
test "読みのあるセルは、同じ文字と読みの元の項目を指し、無ければ <rPh> 付きの項目を足す" {
  // 0: 読みあり、1: 読みなし、2: 書式付きで読みあり
  let sst = "<si><t>漢字</t><rPh sb=\"0\" eb=\"2\"><t>カンジ</t></rPh><phoneticPr fontId=\"1\"/></si>" +
    "<si><t>漢字</t></si>" +
    "<si><r><rPr><b/></rPr><t>山田</t></r><rPh sb=\"0\" eb=\"2\"><t>ヤマダ</t></rPh></si>"
  let sheet = @testbook.sheet_xml(
    "<row r=\"1\"><c r=\"A1\" t=\"s\"><v>0</v></c></row>",
  )
  let cases : Array[
    (String, (@xlsx.Book) -> Unit, String, @core.Value, String?),
  ] = [
    (
      "動かしたセルは、同じ文字と読みの元の項目",
      book => set(book, "B1", sheet_of(book).get(cell_ref("A1")).unwrap()),
      "<c r=\"B1\" t=\"s\"><v>0</v></c>",
      Text("漢字"),
      Some("カンジ"),
    ),
    (
      "読みの違うセルは、項目を足す",
      book => {
        set(book, "B1", @core.Cell::new(Text("漢字"), phonetic="カンヂ"))
      },
      "<c r=\"B1\" t=\"s\"><v>3</v></c>",
      Text("漢字"),
      Some("カンヂ"),
    ),
    (
      "読みの無いセルは、読みの無い元の項目",
      book => set(book, "B1", @core.Cell::new(Text("漢字"))),
      "<c r=\"B1\" t=\"s\"><v>1</v></c>",
      Text("漢字"),
      None,
    ),
    (
      "書式付きの項目は、文字と読みが同じでも使い回さない",
      book => {
        set(book, "B1", @core.Cell::new(Text("山田"), phonetic="ヤマダ"))
      },
      "<c r=\"B1\" t=\"s\"><v>3</v></c>",
      Text("山田"),
      Some("ヤマダ"),
    ),
  ]
  for c in cases {
    let (out, reopened) = edited_sheet(sheet, c.1, shared_strings=sst)
    assert_true(out.contains(c.2), msg=c.0)
    assert_eq(
      sheet_of(reopened).get(cell_ref("B1")).map(x => (x.value, x.phonetic)),
      Some((c.3, c.4)),
      msg=c.0,
    )
  }
  // 文字を書き換えると、同じ文字でも読みは消え、読みの無い項目を指す
  let (out, reopened) = edited_sheet(
    sheet,
    book => {
      let a = sheet_of(book).get(cell_ref("A1")).unwrap()
      set(book, "A1", a.with_value(Text("漢字")))
    },
    shared_strings=sst,
  )
  assert_true(out.contains("<c r=\"A1\" t=\"s\"><v>1</v></c>"))
  assert_eq(sheet_of(reopened).get(cell_ref("A1")).bind(x => x.phonetic), None)
}

///|
test "共有の文字の部品が無いブックは、読みを <is> の <rPh> に書く" {
  let parts = @testbook.minimal_parts()
  let book = @xlsx.Book::open(@testbook.build(parts))
  set(book, "A1", @core.Cell::new(Text("東京<"), phonetic="トウキョウ&"))
  let out = book.save()
  assert_true(
    unzip(out)
    .get("xl/worksheets/sheet1.xml")
    .unwrap()
    .contains(
      "<is><t xml:space=\"preserve\">東京&lt;</t><rPh sb=\"0\" eb=\"3\"><t>トウキョウ&amp;</t></rPh></is>",
    ),
  )
  assert_eq(
    sheet_of(@xlsx.Book::open(out))
    .get(cell_ref("A1"))
    .map(c => (c.value, c.phonetic)),
    Some((Text("東京<"), Some("トウキョウ&"))),
  )
}

///|
test "足す先の要素（numFmts、fonts、fills、cellXfs、dxfs）の無い styles.xml でも、CT_Stylesheet の順に作って保存し、開き直すと同じ書式" {
  let font = "<fonts count=\"1\"><font/></fonts>"
  let fill = "<fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills>"
  let xfs = "<cellXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\"/></cellXfs>"
  let all = patch(num_fmt="0.000", bold=true, fill=SolidFill(Rgb(0xFFFF8800)))
  // (styles.xml の中身, 当てる指定)
  let cases : Array[(String, @core.FormatPatch)] = [
    (font + xfs, patch(fill=SolidFill(Rgb(0xFFFF8800)))),
    (fill + xfs, patch(bold=true)),
    (font + fill, all),
    (font + fill + xfs + "<tableStyles count=\"0\"/>", all),
    ("", all),
  ]
  for c in cases {
    let parts = @testbook.with_part(
      wb_parts(),
      "xl/styles.xml",
      Some(@testbook.styles_xml(c.0)),
    )
    let book = @xlsx.Book::open(@testbook.build(parts))
    let st = book.workbook.styles
    let style = st.with_format(0, c.1).unwrap().value
    let dxf : @core.DiffFormat = {
      num_fmt: None,
      bold: Some(true),
      italic: None,
      font_color: None,
      fill: None,
    }
    let _ = st.with_dxf(dxf, reuse_from=0)
    let saved = book.save()
    let text = unzip(saved).get("xl/styles.xml").unwrap()
    // 作った要素は CT_Stylesheet の順に並ぶ
    let at = [
      "<numFmts", "<fonts", "<fills", "<borders", "<cellXfs", "<dxfs", "<tableStyles",
    ].filter_map(name => text.find(name))
    assert_eq(at, at.copy()..sort(), msg=text)
    let again = @xlsx.Book::open(saved).workbook.styles
    assert_eq(again.fonts, st.fonts, msg=text)
    assert_eq(again.fills, st.fills, msg=text)
    assert_eq(again.cell_formats, st.cell_formats, msg=text)
    assert_eq(again.dxfs, st.dxfs, msg=text)
    assert_eq(again.custom_num_fmts(), st.custom_num_fmts(), msg=text)
    assert_eq(again.cell_formats[style], st.cell_formats[style])
  }
}

///|
test "オートフィルター、結合、条件付き書式、入力規則を 1 回の保存で全部足すと、CT_Worksheet の順に書く" {
  let book = open_sheet("<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>")
  let sheet = first_sheet(book)
  let r = (a1 : String) => @core.Range::parse(a1).unwrap()
  book.workbook.setup_writer().add_merge(sheet, r("F1:G2")).unwrap()
  sheet
  .add_conditional_format({
    ranges: [r("B1:B3")],
    rules: [
      { kind: Expression("B1>1"), priority: 1, stop_if_true: false, dxf: None, },
    ],
  })
  .unwrap()
  sheet
  .add_validation({
    ..dv_of(
      "<dataValidation type=\"whole\" operator=\"greaterThan\" sqref=\"C1\"><formula1>0</formula1></dataValidation>",
    ),
    ranges: [r("C1:C3")],
  })
  .unwrap()
  book.workbook
  .setup_writer()
  .set_auto_filter(sheet, Some({ range: r("A1:D20"), columns: [], }))
  .unwrap()
  let xml = unzip(book.save()).get("xl/worksheets/sheet1.xml").unwrap()
  let at = [
    "<autoFilter", "<mergeCells", "<conditionalFormatting", "<dataValidations",
  ].map(tag => xml.find(tag))
  guard at is [Some(f), Some(m), Some(c), Some(v)] else {
    fail("足した子が無い")
  }
  assert_true(f < m && m < c && c < v, msg="\{f} \{m} \{c} \{v}")
}

///|
test "足したフォントは元の <font> を写して <i/> だけを替え、大きさと名前を残す" {
  let parts = @testbook.with_part(
    wb_parts(),
    "xl/styles.xml",
    Some(
      @testbook.styles_xml(
        "<fonts count=\"2\"><font><sz val=\"11\"/><name val=\"Calibri\"/></font><font><i val=\"1\"/><b/><sz val=\"9\"/><name val=\"Meiryo\"/></font></fonts>" +
        "<fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills>" +
        "<borders count=\"1\"><border/></borders>" +
        "<cellXfs count=\"2\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/>" +
        "<xf numFmtId=\"0\" fontId=\"1\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/></cellXfs>",
      ),
    ),
  )
  let book = @xlsx.Book::open(@testbook.build(parts))
  let st = book.workbook.styles
  assert_eq(st.fonts[1].italic, true)
  assert_eq(st.with_format(1, patch(italic=false)).unwrap().value, 2)
  assert_eq(st.with_format(0, patch(italic=true)).unwrap().value, 3)
  let saved = book.save()
  let styles = unzip(saved).get("xl/styles.xml").unwrap()
  assert_true(
    styles.contains(
      "<font><b/><sz val=\"9\"/><name val=\"Meiryo\"/></font><font><i/><sz val=\"11\"/><name val=\"Calibri\"/></font></fonts>",
    ),
    msg=styles,
  )
  let reopened = @xlsx.Book::open(saved).workbook.styles
  let font_of = (s : Int32) => reopened.fonts[reopened.cell_formats[s].font_id]
  assert_eq(font_of(2), { ..@core.Font::default(), bold: true, })
  assert_eq(font_of(3), { ..@core.Font::default(), italic: true, })
}

///|
test "blank_book: Sheet1 だけの空のブックで、書式を足せ、何も変えずに保存すると同じバイト列" {
  let bytes = @xlsx.blank_book()
  let book = @xlsx.Book::open(bytes)
  assert_eq(book.workbook.sheets().map(s => s.name()), ["Sheet1"])
  assert_true(book.can_add_formats())
  assert_eq(book.warnings(), [])
  assert_true(book.save() == bytes)
}

///|
/// 下線と色のフォントを並べた styles.xml のブック。0 は下線なし（テーマの色）、1 は二重線、2 は知らない val、
/// 3 は一本線、4 は下線も色も無い。書式 n はフォント n。
fn underline_book() -> @xlsx.Book raise {
  let fonts = [
    "<font><sz val=\"11\"/><color theme=\"1\"/><name val=\"Calibri\"/></font>", "<font><u val=\"double\"/><sz val=\"11\"/><name val=\"Calibri\"/></font>",
    "<font><u val=\"wavy\"/><sz val=\"11\"/><name val=\"Calibri\"/></font>", "<font><u/><sz val=\"11\"/><name val=\"Calibri\"/></font>",
    "<font><sz val=\"11\"/><name val=\"Calibri\"/></font>",
  ]
  let xfs = fonts
    .mapi((i, _) => {
      "<xf numFmtId=\"0\" fontId=\"\{i}\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/>"
    })
    .join("")
  let parts = @testbook.with_part(
    wb_parts(),
    "xl/styles.xml",
    Some(
      @testbook.styles_xml(
        "<fonts count=\"\{fonts.length()}\">\{fonts.join("")}</fonts>" +
        "<fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills>" +
        "<borders count=\"1\"><border/></borders>" +
        "<cellXfs count=\"\{fonts.length()}\">\{xfs}</cellXfs>",
      ),
    ),
  )
  @xlsx.Book::open(@testbook.build(parts))
}

///|
test "下線を読む: val を省けば一本線、種類はそのまま、知らない val は一本線" {
  let st = underline_book().workbook.styles
  assert_eq(st.fonts.map(f => f.underline), [
    None,
    Some(Double),
    Some(Single),
    Some(Single),
    None,
  ])
}

///|
test "足したフォントは、変わった下線と色だけを書き換え、二重線、知らない val、テーマの色のバイトを残す" {
  let book = underline_book()
  let st = book.workbook.styles
  let blue : @core.FontColorPatch = SetColor(Rgb(0xFF0563C1))
  // (元の書式, 指定, 足したフォントの <font>)
  let cases : Array[(Int32, @core.FormatPatch, String)] = [
    // 下線だけを付ける。テーマの色は残す
    (
      0,
      patch(underline=true),
      "<font><u/><sz val=\"11\"/><color theme=\"1\"/><name val=\"Calibri\"/></font>",
    ),
    // 色だけを替える。二重線は残す
    (
      1,
      patch(font_color=blue),
      "<font><color rgb=\"FF0563C1\"/><u val=\"double\"/><sz val=\"11\"/><name val=\"Calibri\"/></font>",
    ),
    // 知らない val のフォントに下線を付けても替わらず、色だけを替える
    (
      2,
      patch(underline=true, font_color=blue),
      "<font><color rgb=\"FF0563C1\"/><u val=\"wavy\"/><sz val=\"11\"/><name val=\"Calibri\"/></font>",
    ),
    // 色を自動に戻すと <color> を消す
    (
      0,
      patch(font_color=AutoColor),
      "<font><sz val=\"11\"/><name val=\"Calibri\"/></font>",
    ),
    // 下線を外す
    (
      3,
      patch(underline=false),
      "<font><sz val=\"11\"/><name val=\"Calibri\"/></font>",
    ),
  ]
  for c in cases {
    st.with_format(c.0, c.1).unwrap() |> ignore
  }
  let saved = book.save()
  let styles = unzip(saved).get("xl/styles.xml").unwrap()
  for c in cases {
    assert_true(styles.contains(c.2), msg="\{c.2}\n\{styles}")
  }
  // 読み直すと、同じ中身のフォント
  let reopened = @xlsx.Book::open(saved).workbook.styles
  assert_eq(reopened.fonts.length(), st.fonts.length())
  for i, f in st.fonts {
    // 知らない val は読み直しても一本線
    assert_eq(reopened.fonts[i], f, msg="\{i}")
  }
}

///|
test "一本線を頼むと、xcel の書く形の <u/> のフォントは使い回し、知らない val のフォントは使い回さない" {
  let book = underline_book()
  let st = book.workbook.styles
  // 下線も色も無い書式 4 に下線を付けると、モデルでは一本線の 3 と知らない val の 2 と同じ中身になる。
  // 3 は <u/> のほかが同じバイトなので使い回し、2 は <u val="wavy"/> が組を分けるので使い回さない
  let got = st.with_format(4, patch(underline=true)).unwrap().value
  assert_eq(st.cell_formats[got].font_id, 3)
  assert_eq(st.fonts[2], st.fonts[3])
}

///|
test "開き直して同じ文字の書式を当て直しても、前に足したフォントと書式を使い回し、増えない" {
  let blue : @core.FontColorPatch = SetColor(Rgb(0xFF0563C1))
  // (名前, 書式 4（下線も色も無い）に当てる指定)
  let cases : Array[(String, @core.FormatPatch)] = [
    ("下線", patch(underline=true)),
    ("色", patch(font_color=blue)),
    ("斜体", patch(italic=true)),
    ("色と下線", patch(font_color=blue, underline=true)),
  ]
  for c in cases {
    let book = underline_book()
    let first = book.workbook.styles.with_format(4, c.1).unwrap().value
    let mut bytes = book.save()
    let counts = []
    for _ in 0..<3 {
      let b = @xlsx.Book::open(bytes)
      let st = b.workbook.styles
      let again = st.with_format(4, c.1).unwrap().value
      assert_eq(again, first, msg=c.0)
      counts.push((st.fonts.length(), st.cell_formats.length()))
      bytes = b.save()
    }
    assert_eq(counts[0], counts[2], msg=c.0)
  }
}

///|
test "色を付けるとき、モデルで同じ色でも、xcel の書く形でない <color> のフォントは使い回さない" {
  // (名前, 読んだフォントの <color>)。どれも Rgb(0xFF0563C1) に読む
  let cases : Array[(String, String)] = [
    ("xcel の書く形は使い回す", "<color rgb=\"FF0563C1\"/>"),
    ("テーマも書いた色", "<color rgb=\"FF0563C1\" theme=\"1\"/>"),
    ("小文字の rgb", "<color rgb=\"ff0563c1\"/>"),
  ]
  for i, c in cases {
    let fonts = [
      "<font><sz val=\"11\"/><name val=\"Calibri\"/></font>",
      "<font>\{c.1}<sz val=\"11\"/><name val=\"Calibri\"/></font>",
    ]
    let xfs = fonts
      .mapi((i, _) => {
        "<xf numFmtId=\"0\" fontId=\"\{i}\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/>"
      })
      .join("")
    let parts = @testbook.with_part(
      wb_parts(),
      "xl/styles.xml",
      Some(
        @testbook.styles_xml(
          "<fonts count=\"2\">\{fonts.join("")}</fonts>" +
          "<fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills>" +
          "<borders count=\"1\"><border/></borders>" +
          "<cellXfs count=\"2\">\{xfs}</cellXfs>",
        ),
      ),
    )
    let st = @xlsx.Book::open(@testbook.build(parts)).workbook.styles
    assert_eq(st.fonts[1].color, Some(Rgb(0xFF0563C1)), msg=c.0)
    let got = st
      .with_format(0, patch(font_color=SetColor(Rgb(0xFF0563C1))))
      .unwrap().value
    assert_eq(st.cell_formats[got].font_id == 1, i == 0, msg=c.0)
  }
}
