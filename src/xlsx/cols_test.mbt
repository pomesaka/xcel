///|
/// 列の編集の書き戻しのテスト用のブック。シート S と T。
/// S: 列の情報 B（幅 20）と D:E（書式 1）。A1:C1 は 1..3、D1:F1 は D1 を基準にした共有の式 `A1*2`、
///    A2 は書式 1、C2 は `SUM(A1:C1)`、D2 は r の無い `<c>`。結合 H1:I2、条件付き書式 A1:C1（`A1>1`）、
///    入力規則 A3:D3（`$A$1:$C$1`）、オートフィルター A1:F5（B と D の絞り込み）、固定 2 列、ハイパーリンク B2
/// T: A1 は `S!C1+1`
/// 名前 top は `S!$C$1`
fn cols_parts(s_after~ : String = "") -> Array[(String, String)] {
  let parts = @testbook.minimal_parts(
    styles="<fonts count=\"1\"><font/></fonts><fills count=\"1\"><fill/></fills>" +
      "<cellXfs count=\"2\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\"/><xf numFmtId=\"14\" fontId=\"0\" fillId=\"0\"/></cellXfs>",
  )
  let ns = "xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\""
  let s = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\r\n" +
    "<worksheet \{ns}><dimension ref=\"A1:I3\"/>" +
    "<sheetViews><sheetView workbookViewId=\"0\"><pane xSplit=\"2\" topLeftCell=\"C1\" activePane=\"topRight\" state=\"frozen\"/></sheetView></sheetViews>" +
    "<cols><col min=\"2\" max=\"2\" width=\"20\" customWidth=\"1\"/><col min=\"4\" max=\"5\" width=\"9\" style=\"1\"/></cols>" +
    "<sheetData>" +
    "<row r=\"1\" spans=\"1:6\"><c r=\"A1\"><v>1</v></c><c r=\"B1\"><v>2</v></c><c r=\"C1\"><v>3</v></c>" +
    "<c r=\"D1\"><f t=\"shared\" ref=\"D1:F1\" si=\"0\">A1*2</f><v>2</v></c><c r=\"E1\"><f t=\"shared\" si=\"0\"/><v>4</v></c><c r=\"F1\"><f t=\"shared\" si=\"0\"/><v>6</v></c></row>" +
    "<row r=\"2\"><c r=\"A2\" s=\"1\"><v>6</v></c><c r=\"C2\"><f>SUM(A1:C1)</f><v>6</v></c><c><v>9</v></c></row>" +
    "</sheetData>" +
    "<autoFilter ref=\"A1:F5\"><filterColumn colId=\"1\"><filters><filter val=\"2\"/></filters></filterColumn><filterColumn colId=\"3\"><filters><filter val=\"2\"/></filters></filterColumn></autoFilter>" +
    "<mergeCells count=\"1\"><mergeCell ref=\"H1:I2\"/></mergeCells>" +
    "<conditionalFormatting sqref=\"A1:C1\"><cfRule type=\"expression\" priority=\"1\"><formula>A1&gt;1</formula></cfRule></conditionalFormatting>" +
    "<dataValidations count=\"1\"><dataValidation type=\"list\" sqref=\"A3:D3\"><formula1>$A$1:$C$1</formula1></dataValidation></dataValidations>" +
    "<hyperlinks><hyperlink ref=\"B2\" location=\"T!A1\"/></hyperlinks>" +
    s_after +
    "</worksheet>"
  let t = @testbook.sheet_xml(
    "<row r=\"1\"><c r=\"A1\"><f>S!C1+1</f><v>4</v></c></row>",
  )
  let parts = @testbook.with_part(parts, "xl/worksheets/sheet1.xml", Some(s))
  let parts = @testbook.with_part(parts, "xl/worksheets/sheet2.xml", Some(t))
  let parts = @testbook.with_part(
    parts,
    "xl/workbook.xml",
    Some(
      @testbook.workbook_xml(
        "<sheets><sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/><sheet name=\"T\" sheetId=\"2\" r:id=\"rId2\"/></sheets>" +
        "<definedNames><definedName name=\"top\">S!$C$1</definedName></definedNames>",
      ),
    ),
  )
  let rels = part_of(parts, "xl/_rels/workbook.xml.rels").replace(
    old="</Relationships>",
    new="<Relationship Id=\"rId2\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet2.xml\"/></Relationships>",
  )
  @testbook.with_part(parts, "xl/_rels/workbook.xml.rels", Some(rels))
}

///|
fn edit_label(e : @core.LineEdit) -> String {
  let axis = match e.axis() {
    Rows => "rows"
    Cols => "cols"
  }
  match e {
    Insert(at~, count~, ..) => "insert \{axis} \{at} \{count}"
    Delete(at~, count~, ..) => "delete \{axis} \{at} \{count}"
  }
}

///|
fn column_view(
  book : @core.Workbook,
) -> Array[(String, Array[@core.ColumnInfo])] {
  book.sheets().map(s => (s.name(), s.columns()))
}

///|
test "列の編集を保存すると、セル、列の情報、範囲、絞り込み、固定、式、名前を書き直し、読み直すと今のモデルと同じ" {
  // (編集, S の部品に含む文字, 含まない文字)
  let cases : Array[(@core.LineEdit, Array[String], Array[String])] = [
    (
      Insert(axis=Cols, at=1, count=1, across=Whole),
      [
        "<cols><col min=\"3\" max=\"3\" width=\"20\" customWidth=\"1\"/><col min=\"5\" max=\"6\" width=\"9\" style=\"1\"/></cols>",
        "<c r=\"A1\"><v>1</v></c><c r=\"C1\"><v>2</v></c><c r=\"D1\"><v>3</v></c>",
        "<c r=\"D2\"><f>SUM(A1:D1)</f>", "<c r=\"E2\"><v>9</v></c>", "<c r=\"A2\" s=\"1\"><v>6</v></c>",
        "<autoFilter ref=\"A1:G5\"><filterColumn colId=\"2\">", "<filterColumn colId=\"4\">",
        "<mergeCell ref=\"I1:J2\"/>", "<conditionalFormatting sqref=\"A1:D1\">",
        "<dataValidation type=\"list\" sqref=\"A3:E3\"><formula1>$A$1:$D$1</formula1>",
        "xSplit=\"3\" topLeftCell=\"D1\"", "<hyperlink ref=\"C2\" location=\"T!A1\"/>",
        // dimension は今のセルの使っている範囲（結合は含まない）
         "<dimension ref=\"A1:G2\"/>",
      ],
      ["spans="],
    ),
    (
      Delete(axis=Cols, at=1, count=1, across=Whole),
      [
        "<cols><col min=\"3\" max=\"4\" width=\"9\" style=\"1\"/></cols>", "<c r=\"A1\"><v>1</v></c><c r=\"B1\"><v>3</v></c>",
        "<c r=\"B2\"><f>SUM(A1:B1)</f>", "<c r=\"C2\"><v>9</v></c>", "<autoFilter ref=\"A1:E5\"><filterColumn colId=\"2\">",
        "<mergeCell ref=\"G1:H2\"/>", "<conditionalFormatting sqref=\"A1:B1\">",
        "xSplit=\"1\" topLeftCell=\"B1\"",
      ],
      [
        "<filterColumn colId=\"1\">", "<filterColumn colId=\"3\">", "<hyperlink",
        "<v>2</v></c><c r=\"B1\">",
      ],
    ),
  ]
  for c in cases {
    let (out, reopened, book) = row_edited([("S", c.0)], parts=cols_parts())
    let s = out.get("xl/worksheets/sheet1.xml").unwrap()
    for want in c.1 {
      assert_true(s.contains(want), msg="\{edit_label(c.0)} \{want}")
    }
    for not in c.2 {
      assert_false(s.contains(not), msg="\{edit_label(c.0)} not \{not}")
    }
    assert_eq(model_view(reopened.workbook), model_view(book.workbook))
    assert_eq(column_view(reopened.workbook), column_view(book.workbook))
  }
  let (out, _, _) = row_edited(
    [("S", Insert(axis=Cols, at=1, count=1, across=Whole))],
    parts=cols_parts(),
  )
  assert_true(
    out.get("xl/worksheets/sheet2.xml").unwrap().contains("<f>S!D1+1</f>"),
  )
  assert_true(
    out
    .get("xl/workbook.xml")
    .unwrap()
    .contains("<definedName name=\"top\">S!$D$1</definedName>"),
  )
}

///|
test "どのセルの列も変えない列の編集は、sheetData を元のバイト列のまま保つ" {
  let orig = cols_parts()
  let (out, _, _) = row_edited(
    [("S", Insert(axis=Cols, at=20, count=2, across=Whole))],
    parts=orig,
  )
  let before = part_of(orig, "xl/worksheets/sheet1.xml")
  let data = (s : String) => {
    let start = s.find("<sheetData>").unwrap()
    let end = s.find("</sheetData>").unwrap()
    s.unsafe_substring(start~, end~)
  }
  assert_eq(data(out.get("xl/worksheets/sheet1.xml").unwrap()), data(before))
}

///|
test "列の改ページ、絞り込みを持つユーザー設定のビュー、固定した列を全部消す編集は、列の編集の前に断る" {
  let cases : Array[(String, @core.LineEdit, Bool)] = [
    (
      "<colBreaks count=\"1\"><brk id=\"3\" max=\"1048575\" man=\"1\"/></colBreaks>",
      Insert(axis=Cols, at=1, count=1, across=Whole),
      false,
    ),
    // 行の編集なら、列の改ページはずらさなくてよい
    (
      "<colBreaks count=\"1\"><brk id=\"3\" max=\"1048575\" man=\"1\"/></colBreaks>",
      Insert(axis=Rows, at=1, count=1, across=Whole),
      true,
    ),
    (
      "<customSheetViews><customSheetView guid=\"{0}\"><autoFilter ref=\"A1:F5\"><filterColumn colId=\"1\"/></autoFilter></customSheetView></customSheetViews>",
      Insert(axis=Cols, at=1, count=1, across=Whole),
      false,
    ),
    ("", Delete(axis=Cols, at=0, count=2, across=Whole), false),
    ("", Delete(axis=Cols, at=0, count=1, across=Whole), true),
  ]
  for c in cases {
    let book = @xlsx.Book::open(@testbook.build(cols_parts(s_after=c.0)))
    let ok = try {
      book.check_line_edit("S", c.1)
      true
    } catch {
      _ => false
    }
    assert_eq(ok, c.2, msg="\{c.0} \{edit_label(c.1)}")
  }
}

///|
test "乱数の行と列の編集を混ぜて保存して読み直すと、今のモデルと同じ" {
  let rng = @random.Rand::chacha8(seed=b"xcel-xlsx-col-edits-roundtrip-32")
  let mut saved = 0
  for round in 0..<60 {
    let parts = if round % 2 == 0 { cols_parts() } else { rows_parts() }
    let book = @xlsx.Book::open(@testbook.build(parts))
    let calc = @calc.Calc::new(book.workbook, today=0)
    for _ in 0..<(1 + rng.int(limit=3)) {
      let sheet = if rng.int(limit=4) == 0 { "T" } else { "S" }
      let at = rng.int(limit=10)
      let count = 1 + rng.int(limit=2)
      let axis : @core.Axis = if rng.boolean() { Rows } else { Cols }
      let edit : @core.LineEdit = if rng.boolean() {
        Insert(axis~, at~, count~, across=Whole)
      } else {
        Delete(axis~, at~, count~, across=Whole)
      }
      // 配列数式は無いので、断るのは無い
      calc.edit_lines(sheet, edit).unwrap() |> ignore
    }
    // 固定した行か列を全部消した編集だけは、保存を断る（lines.mbt の freeze_views）
    let frozen = book.workbook.sheet("S").unwrap().freeze()
    match (Ok(book.save()) catch { e => Err(e) }) {
      Ok(out) => {
        saved += 1
        let reopened = @xlsx.Book::open(out).workbook
        assert_eq(model_view(reopened), model_view(book.workbook))
        assert_eq(column_view(reopened), column_view(book.workbook))
      }
      Err(e) => assert_true(frozen is None, msg="\{e}")
    }
  }
  assert_true(saved > 35, msg="saved \{saved}")
}

///|
test "範囲が変わらないまま列が動いても、絞り込みの列の番号を数え直す" {
  // B の前に 1 列足し、E を消すと、範囲は A1:F5 に戻る。元の B（colId 1）は C（2）へ、元の D（colId 3）は E で消える
  let (out, _, _) = row_edited(
    [
      ("S", Insert(axis=Cols, at=1, count=1, across=Whole)),
      ("S", Delete(axis=Cols, at=4, count=1, across=Whole)),
    ],
    parts=cols_parts(),
  )
  let s = out.get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(
    s.contains(
      "<autoFilter ref=\"A1:F5\"><filterColumn colId=\"2\"><filters><filter val=\"2\"/></filters></filterColumn></autoFilter>",
    ),
  )
}

///|
test "共有の式の組が全部同じだけ列で動き、ずらした式と合えば、組のまま ref と基準の式を書き直す" {
  let (out, reopened, book) = row_edited(
    [("S", Insert(axis=Cols, at=0, count=1, across=Whole))],
    parts=cols_parts(),
  )
  let s = out.get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(
    s.contains("<c r=\"E1\"><f t=\"shared\" ref=\"E1:G1\" si=\"0\">B1*2</f>"),
  )
  assert_true(s.contains("<c r=\"F1\"><f t=\"shared\" si=\"0\"/>"))
  assert_eq(model_view(reopened.workbook), model_view(book.workbook))
}

///|
test "同じブックで続けて確かめても、行の編集と列の編集の断り方は 1 回目と同じ" {
  // 列の改ページは、列の編集だけが断る。部品の確かめは 1 回目に覚えるので、2 回目も同じ答えになるかを見る
  let book = @xlsx.Book::open(
    @testbook.build(
      cols_parts(
        s_after="<colBreaks count=\"1\"><brk id=\"3\" max=\"1048575\" man=\"1\"/></colBreaks>",
      ),
    ),
  )
  let edits : Array[@core.LineEdit] = [
    Insert(axis=Rows, at=1, count=1, across=Whole),
    Insert(axis=Cols, at=1, count=1, across=Whole),
    Insert(axis=Rows, at=1, count=1, across=Whole),
    Insert(axis=Cols, at=1, count=1, across=Whole),
  ]
  let ok = edits.map(e => {
    try {
      book.check_line_edit("S", e)
      true
    } catch {
      _ => false
    }
  })
  assert_eq(ok, [true, false, true, false])
}

///|
test "共有の式の組のセルを値で上書きしてから行か列を動かすと、そのセルは値で書き、ほかのセルは式のまま残す" {
  // D1:F1 は D1 を基準にした共有の式 `A1*2`。上書きしたセルの式が組と合わないので、組は展開して書く
  let cases : Array[(String, String, @core.LineEdit, String, Array[String])] = [
    (
      "組の途中のセルを上書きして列を挿入",
      "E1",
      Insert(axis=Cols, at=0, count=1, across=Whole),
      "<c r=\"F1\" t=\"inlineStr\"><is><t xml:space=\"preserve\">x</t>",
      ["<c r=\"E1\"><f>B1*2</f>", "<c r=\"G1\"><f>D1*2</f>"],
    ),
    (
      "組の基準のセルを上書きして列を挿入",
      "D1",
      Insert(axis=Cols, at=0, count=1, across=Whole),
      "<c r=\"E1\" t=\"inlineStr\"><is><t xml:space=\"preserve\">x</t>",
      ["<c r=\"F1\"><f>C1*2</f>", "<c r=\"G1\"><f>D1*2</f>"],
    ),
    (
      "組の途中のセルを上書きして行を挿入",
      "E1",
      Insert(axis=Rows, at=0, count=1, across=Whole),
      "<c r=\"E2\" t=\"inlineStr\"><is><t xml:space=\"preserve\">x</t>",
      ["<c r=\"D2\"><f>A2*2</f>", "<c r=\"F2\"><f>C2*2</f>"],
    ),
  ]
  for c in cases {
    let (name, written, edit, text_cell, formulas) = c
    let book = @xlsx.Book::open(@testbook.build(cols_parts()))
    let calc = @calc.Calc::new(book.workbook, today=0)
    calc.set_cell("S", cell_ref(written), @core.Cell::new(Text("x"))).unwrap()
    |> ignore
    calc.edit_lines("S", edit).unwrap() |> ignore
    let out = book.save() catch {
      e => fail("\{name}: 保存できない: \{e}")
    }
    let s = unzip(out).get("xl/worksheets/sheet1.xml").unwrap()
    assert_true(s.contains(text_cell), msg=name)
    assert_true(!s.contains("t=\"shared\""), msg=name)
    for f in formulas {
      assert_true(s.contains(f), msg="\{name}: \{f}")
    }
    assert_eq(
      model_view(@xlsx.Book::open(out).workbook),
      model_view(book.workbook),
      msg=name,
    )
  }
}
