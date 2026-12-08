///|
/// 行の編集の書き戻しのテスト用のブック。シート S と T。
/// S: A1:A3 は 1..3、B1:B3 は B1 を基準にした共有の式 `A1*2`、C5 は `SUM(A1:A3)`、行 6 は高さ 30 で A6 は書式 1。
///    結合 A8:B9、条件付き書式 A1:A3（`A1>1`）、入力規則 C1:C4（`$A$1:$A$3`）、オートフィルター A1:C6、
///    固定 2 行、ハイパーリンク A2
/// T: A1 は `S!A3+1`、B1 は 5
/// 名前 top は `S!$A$3`
fn rows_parts(
  s_after~ : String = "",
  t_after~ : String = "",
) -> Array[(String, String)] {
  let parts = @testbook.minimal_parts(
    styles="<fonts count=\"1\"><font/></fonts><fills count=\"1\"><fill/></fills>" +
      "<cellXfs count=\"2\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\"/><xf numFmtId=\"14\" fontId=\"0\" fillId=\"0\"/></cellXfs>",
  )
  let ns = "xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\""
  let s = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\r\n" +
    "<worksheet \{ns}><dimension ref=\"A1:C9\"/>" +
    "<sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"2\" topLeftCell=\"A3\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews>" +
    "<sheetData>" +
    "<row r=\"1\" spans=\"1:3\"><c r=\"A1\"><v>1</v></c><c r=\"B1\"><f t=\"shared\" ref=\"B1:B3\" si=\"0\">A1*2</f><v>2</v></c></row>" +
    "<row r=\"2\"><c r=\"A2\"><v>2</v></c><c r=\"B2\"><f t=\"shared\" si=\"0\"/><v>4</v></c></row>" +
    "<row r=\"3\"><c r=\"A3\"><v>3</v></c><c r=\"B3\"><f t=\"shared\" si=\"0\"/><v>6</v></c></row>" +
    "<row r=\"5\"><c r=\"C5\"><f>SUM(A1:A3)</f><v>6</v></c></row>" +
    "<row r=\"6\" ht=\"30\" customHeight=\"1\"><c r=\"A6\" s=\"1\"><v>6</v></c></row>" +
    "<row r=\"8\"><c r=\"A8\"><v>8</v></c></row>" +
    "</sheetData>" +
    "<autoFilter ref=\"A1:C6\"/>" +
    "<mergeCells count=\"1\"><mergeCell ref=\"A8:B9\"/></mergeCells>" +
    "<conditionalFormatting sqref=\"A1:A3\"><cfRule type=\"expression\" priority=\"1\"><formula>A1&gt;1</formula></cfRule></conditionalFormatting>" +
    "<dataValidations count=\"1\"><dataValidation type=\"list\" sqref=\"C1:C4\"><formula1>$A$1:$A$3</formula1></dataValidation></dataValidations>" +
    "<hyperlinks><hyperlink ref=\"A2\" location=\"T!A1\"/></hyperlinks>" +
    s_after +
    "</worksheet>"
  let t = @testbook.sheet_xml(
    "<row r=\"1\"><c r=\"A1\"><f>S!A3+1</f><v>4</v></c><c r=\"B1\"><v>5</v></c></row>",
    after=t_after,
  )
  let parts = @testbook.with_part(parts, "xl/worksheets/sheet1.xml", Some(s))
  let parts = @testbook.with_part(parts, "xl/worksheets/sheet2.xml", Some(t))
  let parts = @testbook.with_part(
    parts,
    "xl/workbook.xml",
    Some(
      @testbook.workbook_xml(
        "<sheets><sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/><sheet name=\"T\" sheetId=\"2\" r:id=\"rId2\"/></sheets>" +
        "<definedNames><definedName name=\"top\">S!$A$3</definedName></definedNames>",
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
/// 行の編集を当てて保存し、(保存した部品, 開き直したブック, 当てたブック) を返す。
fn row_edited(
  edits : Array[(String, @core.LineEdit)],
  parts? : Array[(String, String)],
) -> (Map[String, String], @xlsx.Book, @xlsx.Book) raise {
  let book = @xlsx.Book::open(@testbook.build(parts.unwrap_or(rows_parts())))
  let calc = @calc.Calc::new(book.workbook, today=0)
  for e in edits {
    calc.edit_lines(e.0, e.1).unwrap() |> ignore
  }
  let out = book.save()
  (unzip(out), @xlsx.Book::open(out), book)
}

///|
/// 比べるためのモデルの写し（セル、行の情報、結合、規則、固定、オートフィルターと表、名前）。
fn model_view(
  book : @core.Workbook,
) -> (
  Array[(String, @core.CellRef, @core.Cell)],
  Array[(String, Int32, @core.RowInfo)],
  Array[(String, Array[@core.Range])],
  Array[(String, Array[@core.ConditionalFormat])],
  Array[(String, Array[@core.DataValidation])],
  Array[(String, @core.Freeze?, @core.AutoFilter?, Array[@core.Table])],
  Array[@core.DefinedName],
) {
  let cells = []
  let rows = []
  let merges = []
  let cfs = []
  let dvs = []
  let views = []
  for s in book.sheets() {
    let n = s.name()
    for p in s.cells() {
      cells.push((n, p.0, p.1))
    }
    for p in s.rows_with_info() {
      rows.push((n, p.0, p.1))
    }
    merges.push((n, s.merges()))
    cfs.push((n, s.conditional_formats()))
    dvs.push((n, s.validations()))
    views.push((n, s.freeze(), s.auto_filter(), s.tables()))
  }
  (cells, rows, merges, cfs, dvs, views, book.defined_names())
}

///|
test "行の編集を保存すると、部品の行、セル、範囲、式、名前を書き直し、読み直すと今のモデルと同じ" {
  let (out, reopened, book) = row_edited([
    ("S", Insert(axis=Rows, at=1, count=1, across=Whole)),
  ])
  let s = out.get("xl/worksheets/sheet1.xml").unwrap()
  // (含む文字, 含むか)
  let cases : Array[(String, Bool)] = [
    ("<dimension ref=\"A1:C9\"/>", true),
    ("<row r=\"3\"><c r=\"A3\"><v>2</v></c>", true),
    (
      "<row r=\"7\" ht=\"30\" customHeight=\"1\"><c r=\"A7\" s=\"1\"><v>6</v></c></row>",
      true,
    ),
    ("<c r=\"C6\"><f>SUM(A1:A4)</f>", true),
    // 組の途中に入れたので、組は展開する
    ("<f t=\"shared\"", false),
    ("<c r=\"B3\"><f>A3*2</f>", true),
    ("<c r=\"B4\"><f>A4*2</f>", true),
    ("<autoFilter ref=\"A1:C7\"/>", true),
    ("<mergeCells count=\"1\"><mergeCell ref=\"A9:B10\"/></mergeCells>", true),
    ("<conditionalFormatting sqref=\"A1:A4\">", true),
    ("<formula>A1&gt;1</formula>", true),
    (
      "<dataValidation type=\"list\" sqref=\"C1:C5\"><formula1>$A$1:$A$4</formula1>",
      true,
    ),
    ("ySplit=\"3\" topLeftCell=\"A4\"", true),
    ("<hyperlink ref=\"A3\" location=\"T!A1\"/>", true),
  ]
  for c in cases {
    assert_eq(s.contains(c.0), c.1, msg=c.0)
  }
  assert_true(
    out.get("xl/worksheets/sheet2.xml").unwrap().contains("<f>S!A4+1</f>"),
  )
  // ユーザー設定のビューのオートフィルターもずらす
  let (views, _, _) = row_edited(
    [("S", Insert(axis=Rows, at=1, count=1, across=Whole))],
    parts=rows_parts(
      s_after="<customSheetViews><customSheetView guid=\"{0}\"><autoFilter ref=\"A1:C6\"/></customSheetView></customSheetViews>",
    ),
  )
  assert_true(
    views
    .get("xl/worksheets/sheet1.xml")
    .unwrap()
    .contains("<customSheetView guid=\"{0}\"><autoFilter ref=\"A1:C7\"/>"),
  )
  assert_true(
    out
    .get("xl/workbook.xml")
    .unwrap()
    .contains("<definedName name=\"top\">S!$A$4</definedName>"),
  )
  assert_eq(model_view(reopened.workbook), model_view(book.workbook))
}

///|
test "共有の式の組は、全部が同じだけ動き、ずらした式と合えば保ち、合わなければ展開する" {
  // (編集, 含む文字)
  let cases : Array[(@core.LineEdit, Array[String])] = [
    // 組の上に入れる: 基準の式と ref を書き直し、ほかのセルは si だけのまま
    (
      Insert(axis=Rows, at=0, count=1, across=Whole),
      [
        "<c r=\"B2\"><f t=\"shared\" ref=\"B2:B4\" si=\"0\">A2*2</f>", "<c r=\"B3\"><f t=\"shared\" si=\"0\"/>",
      ],
    ),
    // 組より下を消す: 組はそのまま
    (
      Delete(axis=Rows, at=6, count=1, across=Whole),
      ["<c r=\"B1\"><f t=\"shared\" ref=\"B1:B3\" si=\"0\">A1*2</f>"],
    ),
    // 基準の行を消す: 展開する
    (
      Delete(axis=Rows, at=0, count=1, across=Whole),
      ["<c r=\"B1\"><f>A1*2</f>", "<c r=\"B2\"><f>A2*2</f>"],
    ),
    // 組の途中を消す: 読む先が消えたセルは無いが、全部が同じだけ動かないので展開する
    (
      Delete(axis=Rows, at=1, count=1, across=Whole),
      ["<c r=\"B1\"><f>A1*2</f>", "<c r=\"B2\"><f>A2*2</f>"],
    ),
  ]
  for c in cases {
    let (out, reopened, book) = row_edited([("S", c.0)])
    let s = out.get("xl/worksheets/sheet1.xml").unwrap()
    for want in c.1 {
      assert_true(s.contains(want), msg=want)
    }
    assert_eq(model_view(reopened.workbook), model_view(book.workbook))
  }
}

///|
test "読む先が組の中で違うだけ動く共有の式は、セルが動かなくても展開する" {
  // A2:A4 の組が B4..B6 を読み、行 5（0 から数えて 4）の前に入れる。A2 は B4 のまま、A3 は B6、A4 は B7
  let sheet = @testbook.sheet_xml(
    "<row r=\"2\"><c r=\"A2\"><f t=\"shared\" ref=\"A2:A4\" si=\"0\">B4</f><v>0</v></c></row>" +
    "<row r=\"3\"><c r=\"A3\"><f t=\"shared\" si=\"0\"/><v>0</v></c></row>" +
    "<row r=\"4\"><c r=\"A4\"><f t=\"shared\" si=\"0\"/><v>0</v></c></row>",
  )
  let parts = @testbook.with_part(
    @testbook.minimal_parts(),
    "xl/worksheets/sheet1.xml",
    Some(sheet),
  )
  let (out, reopened, book) = row_edited(
    [("S", Insert(axis=Rows, at=4, count=1, across=Whole))],
    parts~,
  )
  let s = out.get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(!s.contains("t=\"shared\""))
  assert_true(s.contains("<c r=\"A3\"><f>B6</f>"))
  assert_eq(model_view(reopened.workbook), model_view(book.workbook))
}

///|
test "ずらせない部品か、見つからない表、メモ、図のある行を動かすシートは、編集の前の確かめと保存で断る。動かさないシートにあれば断らない" {
  // (S に足す部品, T に足す部品, 断るか)。表、メモ、図は関係（rId9）が無く、部品が見つからないので断る
  let cases : Array[(String, String, Bool)] = [
    (
      "<tableParts count=\"1\"><tablePart r:id=\"rId9\"/></tableParts>", "", true,
    ),
    ("<legacyDrawing r:id=\"rId9\"/>", "", true),
    ("<drawing r:id=\"rId9\"/>", "", true),
    ("<rowBreaks count=\"1\"><brk id=\"3\"/></rowBreaks>", "", true),
    (
      "<ignoredErrors><ignoredError sqref=\"A1\" numberStoredAsText=\"1\"/></ignoredErrors>",
      "", true,
    ),
    (
      "<extLst><ext uri=\"x\"><x14:conditionalFormattings xmlns:x14=\"y\"><x14:conditionalFormatting><xm:sqref xmlns:xm=\"z\">A1</xm:sqref></x14:conditionalFormatting></x14:conditionalFormattings></ext></extLst>",
      "", true,
    ),
    (
      "<conditionalFormatting sqref=\"D1:D3\"><cfRule type=\"colorScale\" priority=\"2\"><colorScale><cfvo type=\"formula\" val=\"$A$1\"/><cfvo type=\"max\"/><color rgb=\"FF000000\"/><color rgb=\"FFFFFFFF\"/></colorScale></cfRule></conditionalFormatting>",
      "", true,
    ),
    (
      "", "<tableParts count=\"1\"><tablePart r:id=\"rId9\"/></tableParts>", false,
    ),
    (
      "<customSheetViews><customSheetView guid=\"{0}\"><selection activeCell=\"A5\" sqref=\"A5\"/><autoFilter ref=\"A1:C6\"/></customSheetView></customSheetViews>",
      "", false,
    ),
    (
      "<customSheetViews><customSheetView guid=\"{0}\"><rowBreaks count=\"1\"><brk id=\"3\"/></rowBreaks></customSheetView></customSheetViews>",
      "", true,
    ),
  ]
  for c in cases {
    let parts = rows_parts(s_after=c.0, t_after=c.1)
    let book = @xlsx.Book::open(@testbook.build(parts))
    let checked = (Ok(
        book.check_line_edit(
          "S",
          Insert(axis=Rows, at=0, count=1, across=Whole),
        ),
      ) catch {
        @xlsx.XlsxError(_) => Err(())
      })
      is Err(_)
    assert_eq(checked, c.2, msg="check " + c.0 + c.1)
    let refused = (Ok(
        row_edited(
          [("S", Insert(axis=Rows, at=0, count=1, across=Whole))],
          parts~,
        ),
      ) catch {
        @xlsx.XlsxError(_) => Err(())
        e => raise e
      })
      is Err(_)
    assert_eq(refused, c.2, msg="save " + c.0 + c.1)
  }
}

///|
test "データテーブルと、シートを指すシートの外の部品と、固定した行を全部消す編集は、編集の前に断る" {
  // データテーブルのあるシート
  let data_table = @testbook.sheet_xml(
    "<row r=\"1\"><c r=\"A1\"><f t=\"dataTable\" ref=\"A1:A2\" dt2D=\"0\" dtr=\"0\" r1=\"B1\"/><v>1</v></c></row>",
  )
  let dt_parts = @testbook.with_part(
    @testbook.minimal_parts(),
    "xl/worksheets/sheet1.xml",
    Some(data_table),
  )
  // (部品, シート, 編集, 断るか)
  let cases : Array[(Array[(String, String)], String, @core.LineEdit, Bool)] = [
    (dt_parts, "S", Insert(axis=Rows, at=5, count=1, across=Whole), true),
    // 表の計算列が S を指す。名前が S で始まるだけのシート（Sx）なら断らない
    (
      @testbook.with_part(
        rows_parts(),
        "xl/tables/table1.xml",
        Some(
          "<table><tableColumns><tableColumn><calculatedColumnFormula>S!A1*2</calculatedColumnFormula></tableColumn></tableColumns></table>",
        ),
      ),
      "S",
      Insert(axis=Rows, at=0, count=1, across=Whole),
      true,
    ),
    (
      @testbook.with_part(
        rows_parts(),
        "xl/tables/table1.xml",
        Some(
          "<table><calculatedColumnFormula>Sx!A1</calculatedColumnFormula></table>",
        ),
      ),
      "S",
      Insert(axis=Rows, at=0, count=1, across=Whole),
      false,
    ),
    (
      @testbook.with_part(
        rows_parts(),
        "xl/charts/chart1.xml",
        Some("<c:f>&apos;S&apos;!$A$1:$A$3</c:f>"),
      ),
      "S",
      Insert(axis=Rows, at=0, count=1, across=Whole),
      true,
    ),
    // 固定した 2 行を全部消す
    (rows_parts(), "S", Delete(axis=Rows, at=0, count=2, across=Whole), true),
    (rows_parts(), "S", Delete(axis=Rows, at=1, count=2, across=Whole), false),
  ]
  for i, c in cases {
    let book = @xlsx.Book::open(@testbook.build(c.0))
    let refused = (Ok(book.check_line_edit(c.1, c.2)) catch {
        @xlsx.XlsxError(_) => Err(())
      })
      is Err(_)
    assert_eq(refused, c.3, msg="case \{i}")
  }
}

///|
test "書式を持つ行が多いシートの上に入れても、行を足す編集と行の書き直しの順が崩れない" {
  // 40 行、どの行も高さと書式のセルを持つ。行 1 の前に入れると、写した行 2 と、元の行 2 の書き直しが同じ位置から始まる
  let rows = StringBuilder()
  for r in 1..<=40 {
    rows.write_string(
      "<row r=\"\{r}\" ht=\"20\" customHeight=\"1\"><c r=\"A\{r}\" s=\"1\"><v>\{r}</v></c></row>",
    )
  }
  let parts = @testbook.with_part(
    @testbook.minimal_parts(
      styles="<fonts count=\"1\"><font/></fonts><fills count=\"1\"><fill/></fills>" +
        "<cellXfs count=\"2\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\"/><xf numFmtId=\"14\" fontId=\"0\" fillId=\"0\"/></cellXfs>",
    ),
    "xl/worksheets/sheet1.xml",
    Some(@testbook.sheet_xml(rows.to_string())),
  )
  let (_, reopened, book) = row_edited(
    [("S", Insert(axis=Rows, at=1, count=1, across=Whole))],
    parts~,
  )
  assert_eq(model_view(reopened.workbook), model_view(book.workbook))
  assert_eq(
    reopened.workbook.sheet("S").unwrap().row_info(1).bind(i => i.height),
    Some(Custom(20.0)),
  )
}

///|
test "編集を重ねたら、開いたときの部品に順に当て直す" {
  let (out, reopened, book) = row_edited([
    ("S", Insert(axis=Rows, at=2, count=3, across=Whole)),
    ("S", Delete(axis=Rows, at=0, count=1, across=Whole)),
  ])
  let s = out.get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(s.contains("<row r=\"1\"><c r=\"A1\"><v>2</v></c>"))
  assert_true(s.contains("<row r=\"5\"><c r=\"A5\"><v>3</v></c>"))
  assert_eq(model_view(reopened.workbook), model_view(book.workbook))
}

///|
test "どの部品にも触れない行の編集は、元と同じバイト列で保存する" {
  let bytes = @testbook.build(rows_parts())
  let book = @xlsx.Book::open(bytes)
  @calc.Calc::new(book.workbook, today=0)
  .edit_lines("S", Insert(axis=Rows, at=100, count=2, across=Whole))
  .unwrap()
  |> ignore
  assert_eq(book.save(), bytes)
}

///|
test "乱数の行の編集を保存して読み直すと、今のモデルと同じ" {
  let rng = @random.Rand::chacha8(seed=b"xcel-xlsx-row-edits-roundtrip-32")
  let mut saved = 0
  for _ in 0..<50 {
    let book = @xlsx.Book::open(@testbook.build(rows_parts()))
    let calc = @calc.Calc::new(book.workbook, today=0)
    for _ in 0..<(1 + rng.int(limit=3)) {
      let sheet = if rng.int(limit=4) == 0 { "T" } else { "S" }
      let at = rng.int(limit=10)
      let count = 1 + rng.int(limit=2)
      let edit : @core.LineEdit = if rng.boolean() {
        Insert(axis=Rows, at~, count~, across=Whole)
      } else {
        Delete(axis=Rows, at~, count~, across=Whole)
      }
      calc.edit_lines(sheet, edit).unwrap() |> ignore
    }
    // 固定した行を全部消した編集だけは、保存を断る（rows.mbt の freeze_views）
    let frozen = book.workbook.sheet("S").unwrap().freeze()
    match (Ok(book.save()) catch { e => Err(e) }) {
      Ok(out) => {
        saved += 1
        assert_eq(
          model_view(@xlsx.Book::open(out).workbook),
          model_view(book.workbook),
        )
      }
      Err(e) => assert_true(frozen is None, msg="\{e}")
    }
  }
  assert_true(saved > 30)
}

///|
test "アンカーの無い図だけを持つシートは、行を動かして保存できる。読めないアンカーがあるか図が見つからなければ断る" {
  let ns = "xmlns:xdr=\"http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing\""
  let empty = "<xdr:wsDr \{ns}/>"
  // from に行しかなく、読めない
  let anchored = "<xdr:wsDr \{ns}><xdr:twoCellAnchor><xdr:from><xdr:row>3</xdr:row></xdr:from></xdr:twoCellAnchor></xdr:wsDr>"
  let rels = "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId9\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/drawing\" Target=\"../drawings/drawing1.xml\"/></Relationships>"
  // (図の部品, 関係を置くか, 断るか)
  let cases : Array[(String, Bool, Bool)] = [
    (empty, true, false),
    (anchored, true, true),
    (empty, false, true),
  ]
  for i, c in cases {
    let parts = rows_parts(s_after="<drawing r:id=\"rId9\"/>")
    let parts = @testbook.with_part(
      parts,
      "xl/drawings/drawing1.xml",
      Some(c.0),
    )
    let parts = if c.1 {
      @testbook.with_part(
        parts,
        "xl/worksheets/_rels/sheet1.xml.rels",
        Some(rels),
      )
    } else {
      parts
    }
    let book = @xlsx.Book::open(@testbook.build(parts))
    let checked = (Ok(
        book.check_line_edit(
          "S",
          Insert(axis=Rows, at=0, count=1, across=Whole),
        ),
      ) catch {
        @xlsx.XlsxError(_) => Err(())
      })
      is Err(_)
    assert_eq(checked, c.2, msg="check \{i}")
    match
      (Ok(
        row_edited(
          [("S", Insert(axis=Rows, at=0, count=1, across=Whole))],
          parts~,
        ),
      ) catch {
        @xlsx.XlsxError(_) => Err(())
        e => raise e
      }) {
      Ok((out, reopened, edited)) => {
        assert_eq(c.2, false, msg="save \{i}")
        assert_true(
          out
          .get("xl/worksheets/sheet1.xml")
          .unwrap()
          .contains("<drawing r:id=\"rId9\"/>"),
        )
        assert_eq(model_view(reopened.workbook), model_view(edited.workbook))
      }
      Err(_) => assert_eq(c.2, true, msg="save \{i}")
    }
  }
}

///|
test "行の削除を元に戻して保存すると、読み直したモデルが削除の前と同じ" {
  // 3 行目から 9 行目を消す（セル、行の高さ、結合を全部、規則とオートフィルターの端、ほかのシートと名前の参照）
  let cases : Array[@core.LineEdit] = [
    Delete(axis=Rows, at=2, count=7, across=Whole),
    Delete(axis=Cols, at=1, count=2, across=Whole),
  ]
  for i, edit in cases {
    let original = @xlsx.Book::open(@testbook.build(rows_parts()))
    let book = @xlsx.Book::open(@testbook.build(rows_parts()))
    let calc = @calc.Calc::new(book.workbook, today=0)
    assert_eq(book.line_delete_loses("S", edit), None)
    let (_, deleted) = calc.edit_lines("S", edit).unwrap()
    let (_, skipped) = calc.undo_delete(deleted.unwrap()).unwrap()
    assert_eq(skipped, [])
    let reopened = @xlsx.Book::open(book.save())
    assert_eq(
      model_view(reopened.workbook),
      model_view(original.workbook),
      msg="case \{i}",
    )
  }
}

///|
test "line_delete_loses は、消す行か列にハイパーリンクか表、メモ、図が掛かれば理由を返す" {
  let book = @xlsx.Book::open(@testbook.build(rows_parts()))
  // (編集, 理由)。ハイパーリンクは A2。理由は画面の帯にそのまま出す
  let cases : Array[(@core.LineEdit, String?)] = [
    (
      Delete(axis=Rows, at=1, count=1, across=Whole),
      Some("消す行に A2 のハイパーリンクがある"),
    ),
    (Delete(axis=Rows, at=2, count=3, across=Whole), None),
    (
      Delete(axis=Cols, at=0, count=1, across=Whole),
      Some("消す列に A2 のハイパーリンクがある"),
    ),
    (Delete(axis=Cols, at=1, count=1, across=Whole), None),
    (Insert(axis=Rows, at=1, count=1, across=Whole), None),
  ]
  for i, c in cases {
    assert_eq(book.line_delete_loses("S", c.0), c.1, msg="case \{i}")
  }
  // 行を 1 つ足した後は、ハイパーリンクは A3 にある
  let calc = @calc.Calc::new(book.workbook, today=0)
  calc.edit_lines("S", Insert(axis=Rows, at=0, count=1, across=Whole)).unwrap()
  |> ignore
  assert_eq(
    book.line_delete_loses("S", Delete(axis=Rows, at=2, count=1, across=Whole)),
    Some("消す行に A3 のハイパーリンクがある"),
  )
  assert_true(
    book.line_delete_loses("S", Delete(axis=Rows, at=1, count=1, across=Whole))
    is None,
  )
}

///|
test "削除の後に保存してから元に戻して保存しても、読み直したモデルが削除の前と同じ" {
  let original = @xlsx.Book::open(@testbook.build(rows_parts()))
  let book = @xlsx.Book::open(@testbook.build(rows_parts()))
  let calc = @calc.Calc::new(book.workbook, today=0)
  let (_, deleted) = calc
    .edit_lines("S", Delete(axis=Rows, at=2, count=7, across=Whole))
    .unwrap()
  // 保存すると、開いたときの部品が削除の後のものに替わる
  let book = @xlsx.Book::open(book.save())
  let calc = @calc.Calc::new(book.workbook, today=0)
  let (_, skipped) = calc.undo_delete(deleted.unwrap()).unwrap()
  assert_eq(skipped, [])
  let reopened = @xlsx.Book::open(book.save())
  assert_eq(model_view(reopened.workbook), model_view(original.workbook))
}

///|
test "グループにした行と列の下か右を消して元に戻すと、足し直した行と列の書式とグループを戻して保存できる" {
  // 行 2 と列 A をグループにして隠す。削除で足し直す行と列は、それを写す
  let parts = rows_parts(
    s_after="<cols><col min=\"1\" max=\"1\" hidden=\"1\" outlineLevel=\"1\" style=\"1\"/></cols>",
  ).map(p => {
    if p.0 == "xl/worksheets/sheet1.xml" {
      let x = p.1.replace(
        old="<row r=\"2\">",
        new="<row r=\"2\" s=\"1\" customFormat=\"1\" hidden=\"1\" outlineLevel=\"1\" collapsed=\"1\">",
      )
      // cols は sheetData の前に置く
      let cols = "<cols><col min=\"1\" max=\"1\" hidden=\"1\" outlineLevel=\"1\" style=\"1\"/></cols>"
      (
        p.0,
        x
        .replace(old=cols, new="")
        .replace(old="<sheetData>", new=cols + "<sheetData>"),
      )
    } else {
      p
    }
  })
  let cases : Array[@core.LineEdit] = [
    Delete(axis=Rows, at=2, count=1, across=Whole),
    Delete(axis=Cols, at=1, count=1, across=Whole),
  ]
  for i, edit in cases {
    let original = @xlsx.Book::open(@testbook.build(parts))
    let book = @xlsx.Book::open(@testbook.build(parts))
    let calc = @calc.Calc::new(book.workbook, today=0)
    let (_, deleted) = calc.edit_lines("S", edit).unwrap()
    let (_, skipped) = calc.undo_delete(deleted.unwrap()).unwrap()
    assert_eq(skipped, [], msg="case \{i}")
    let reopened = @xlsx.Book::open(book.save())
    assert_eq(
      model_view(reopened.workbook),
      model_view(original.workbook),
      msg="case \{i}",
    )
    assert_eq(
      reopened.workbook.sheet("S").unwrap().columns(),
      original.workbook.sheet("S").unwrap().columns(),
      msg="case \{i}",
    )
  }
}

///|
/// 保存して読み直したモデルが今のモデルと同じか確かめる。固定した行を全部消した間だけは保存を断る
/// （rows.mbt の freeze_views）ので、そのときは確かめない。
fn check_saved(book : @xlsx.Book, what : String) -> Unit raise {
  let frozen = book.workbook.sheet("S").unwrap().freeze()
  match (Ok(book.save()) catch { e => Err(e) }) {
    Ok(out) =>
      assert_eq(
        model_view(@xlsx.Book::open(out).workbook),
        model_view(book.workbook),
        msg=what,
      )
    Err(e) => assert_true(frozen is None, msg="\{what} \{e}")
  }
}

///|
test "乱数の行か列の削除を新しい方から元に戻すと、間に保存を挟んでも、保存して読み直したモデルが削除の前と同じ" {
  let rng = @random.Rand::chacha8(seed=b"xcel-xlsx-delete-undo-roundtrip!")
  let original = model_view(
    @xlsx.Book::open(@testbook.build(rows_parts())).workbook,
  )
  let mut undone = 0
  for i in 0..<60 {
    let book = @xlsx.Book::open(@testbook.build(rows_parts()))
    let calc = @calc.Calc::new(book.workbook, today=0)
    let deleted = []
    for _ in 0..<(1 + rng.int(limit=3)) {
      let sheet = if rng.int(limit=4) == 0 { "T" } else { "S" }
      let at = rng.int(limit=10)
      let count = 1 + rng.int(limit=3)
      let edit : @core.LineEdit = if rng.boolean() {
        Delete(axis=Rows, at~, count~, across=Whole)
      } else {
        Delete(axis=Cols, at~, count~, across=Whole)
      }
      // 戻せない削除（ハイパーリンクの掛かる削除）と、保存で書き戻せない削除は、サーバーが受けない
      if book.line_delete_loses(sheet, edit) is Some(_) ||
        (Ok(book.check_line_edit(sheet, edit)) catch { _ => Err(()) }) is Err(_) {
        continue
      }
      let (_, d) = calc.edit_lines(sheet, edit).unwrap()
      deleted.push(d.unwrap())
      if rng.boolean() {
        check_saved(book, "\{i} after delete")
      }
    }
    while deleted.pop() is Some(d) {
      let (_, skipped) = calc.undo_delete(d).unwrap()
      assert_eq(skipped, [], msg="\{i}")
      undone += 1
      if rng.boolean() {
        check_saved(book, "\{i} after undo")
      }
    }
    assert_eq(
      model_view(@xlsx.Book::open(book.save()).workbook),
      original,
      msg="\{i}",
    )
  }
  assert_true(undone > 60)
}

///|
/// 範囲の移動の後の確かめのテスト用のブック。シート S: A1 は 1、配列数式 D3:D4、最後の行の Z1048576 に値（行の挿入は、行を消すまで断る）。
fn edge_parts() -> Array[(String, String)] {
  @testbook.with_part(
    @testbook.minimal_parts(),
    "xl/worksheets/sheet1.xml",
    Some(
      @testbook.sheet_xml(
        "<row r=\"1\"><c r=\"A1\"><v>1</v></c><c r=\"F1\"><v>5</v></c></row>" +
        "<row r=\"3\"><c r=\"D3\"><f t=\"array\" ref=\"D3:D4\">A1*2</f><v>2</v></c></row>" +
        "<row r=\"4\"><c r=\"D4\"><v>2</v></c></row>" +
        "<row r=\"1048576\"><c r=\"Z1048576\"><v>1</v></c></row>",
      ),
    ),
  )
}

///|
test "範囲の移動の後の行と列の編集の確かめは、続けて確かめても、開き直して確かめても同じに断る" {
  let rand = @random.Rand::chacha8(seed=b"xcel-xlsx-check-after-move-00001")
  let bytes = @testbook.build(edge_parts())
  // 配列数式を F 列へ動かす。確かめは、開いたときの位置（D3:D4）で配列数式を割る編集を断る
  let moves : Array[@core.RangeMove] = [
    { from_sheet: "S", from: rng("D3:D4"), to_sheet: "S", to: rng("H3").start, },
    { from_sheet: "S", from: rng("F1"), to_sheet: "S", to: rng("J1").start, },
  ]
  let book = @xlsx.Book::open(bytes)
  let calc = @calc.Calc::new(book.workbook, today=0)
  for mv in moves {
    calc.move_range(mv).unwrap() |> ignore
  }
  let accepted : Array[@core.LineEdit] = []
  let mut refused = 0
  for i in 0..<60 {
    let at = rand.int(limit=6)
    let count = 1 + rand.int(limit=2)
    // 行の削除は端の値を上へずらし、後の行の挿入を通すので、少なくする
    let edit : @core.LineEdit = match rand.int(limit=8) {
      0 | 1 | 2 => Insert(axis=Rows, at~, count~, across=Whole)
      3 => Delete(axis=Rows, at~, count~, across=Whole)
      4 | 5 => Insert(axis=Cols, at~, count~, across=Whole)
      _ => Delete(axis=Cols, at~, count~, across=Whole)
    }
    let checked = Ok(book.check_line_edit("S", edit)) catch { _ => Err(()) }
    // 開き直したブックに同じ移動と編集を当ててから確かめる（覚えたシートは無い）
    let fresh = @xlsx.Book::open(bytes)
    let fresh_calc = @calc.Calc::new(fresh.workbook, today=0)
    for mv in moves {
      fresh_calc.move_range(mv).unwrap() |> ignore
    }
    for e in accepted {
      fresh_calc.edit_lines("S", e).unwrap() |> ignore
    }
    let want = Ok(fresh.check_line_edit("S", edit)) catch { _ => Err(()) }
    assert_eq(checked is Ok(_), want is Ok(_), msg="\{i}")
    if checked is Err(_) {
      refused += 1
      continue
    }
    // 確かめを通っても、今の位置で配列数式を割る編集は calc が断る。そのときは記録しない
    if calc.edit_lines("S", edit) is Ok(_) {
      accepted.push(edit)
    }
  }
  assert_true(
    refused > 10 && accepted.length() > 10,
    msg="refused=\{refused} accepted=\{accepted.length()}",
  )
}

///|
/// シート S: B3 に値。after は sheetData の後ろに置く子（結合やオートフィルター）。
fn merged_parts(after : String) -> Array[(String, String)] {
  @testbook.with_part(
    @testbook.minimal_parts(),
    "xl/worksheets/sheet1.xml",
    Some(
      @testbook.sheet_xml("<row r=\"3\"><c r=\"B3\"><v>1</v></c></row>", after~),
    ),
  )
}

///|
test "開いたときの結合とオートフィルターを、動かすか外すか変えた後の行の編集は、保存も通り、今のモデルを書く" {
  let merge = "<mergeCells count=\"1\"><mergeCell ref=\"B3:C4\"/></mergeCells>"
  let filter = "<autoFilter ref=\"A3:D9\"/>"
  let sorted = "<autoFilter ref=\"A3:D9\"><sortState ref=\"A4:D9\"><sortCondition ref=\"A4:A9\"/></sortState></autoFilter>"
  // B 列だけの 4 行目にセルを挿入して下へずらす。開いたときの B3:C4 と A3:D9 を割る
  let cut : @core.LineEdit = Insert(
    axis=Rows,
    at=3,
    count=1,
    across=Band(first=1, last=1),
  )
  // 1 行目の前に行を挿入する。開いたときの範囲を割らずに動かす
  let above : @core.LineEdit = Insert(axis=Rows, at=0, count=1, across=Whole)
  let move_merge = (calc : @calc.Calc, _) => {
    calc
    .move_range({
      from_sheet: "S",
      from: rng("B3:C4"),
      to_sheet: "S",
      to: rng("E10").start,
    })
    .unwrap()
    |> ignore
  }
  let unfilter = (calc : @calc.Calc, _) => {
    calc.set_auto_filter("S", None).unwrap() |> ignore
  }
  let refilter = (calc : @calc.Calc, _) => {
    calc
    .set_auto_filter("S", Some({ range: rng("A1:D2"), columns: [], }))
    .unwrap()
    |> ignore
  }
  // (名前, 部品の後ろの子, 開いた後にすること, 行の編集, 保存して読み直した結合, オートフィルターの範囲)
  let cases : Array[
    (
      String,
      String,
      (@calc.Calc, @core.Sheet) -> Unit,
      @core.LineEdit,
      Array[@core.Range],
      @core.Range?,
    ),
  ] = [
    (
      "範囲の移動で動かした結合",
      merge,
      move_merge,
      cut,
      [rng("E10:F11")],
      None,
    ),
    (
      "解いた結合",
      merge,
      (calc, sheet) => {
        calc.unmerge(sheet.name(), rng("B3:C4")).unwrap() |> ignore
      },
      cut,
      [],
      None,
    ),
    ("外したオートフィルター", filter, unfilter, cut, [], None),
    (
      "範囲を変えたオートフィルター",
      filter,
      refilter,
      cut,
      [],
      Some(rng("A1:D2")),
    ),
    // 範囲は今のモデルと同じで、条件だけを変えた。part_edits の範囲のずらしと、auto_filter_rewrite の条件の書き直しが重なる
    (
      "条件だけを変えたオートフィルター",
      "<autoFilter ref=\"A3:D9\"><filterColumn colId=\"0\" hiddenButton=\"1\"><filters><filter val=\"1\"/></filters></filterColumn></autoFilter>",
      (calc, _) => {
        calc
        .set_auto_filter(
          "S",
          Some({
            range: rng("A3:D9"),
            columns: [{ col: 0, criterion: Values(values=["2"], blank=false), }],
          }),
        )
        .unwrap()
        |> ignore
      },
      above,
      [],
      Some(rng("A4:D10")),
    ),
    (
      "外した、sortState のあるオートフィルター",
      sorted,
      unfilter,
      above,
      [],
      None,
    ),
    (
      "範囲を変えた、sortState のあるオートフィルター",
      sorted,
      refilter,
      above,
      [],
      Some(rng("A2:D3")),
    ),
  ]
  let failed : Array[String] = []
  for c in cases {
    let book = @xlsx.Book::open(@testbook.build(merged_parts(c.1)))
    let calc = @calc.Calc::new(book.workbook, today=0)
    (c.2)(calc, book.workbook.sheets()[0])
    book.check_line_edit("S", c.3)
    calc.edit_lines("S", c.3).unwrap() |> ignore
    let saved = book.save() catch {
      e => {
        failed.push("\{c.0}: \{e}")
        continue
      }
    }
    // 読み直す側は崩れた文字も読めることがあるので、部品が XML として読めるかを先に見る
    let xml = unzip(saved).get("xl/worksheets/sheet1.xml").unwrap()
    (@xml.parse(xml) |> ignore) catch {
      e => {
        failed.push(
          "\{c.0}: 保存した部品が XML として読めない: \{e}",
        )
        continue
      }
    }
    let back = @xlsx.Book::open(saved).workbook.sheets()[0]
    let a1 = (p : (Array[@core.Range], @core.Range?)) => {
      let ms = p.0.map(r => r.to_a1()).join(" ")
      let f = p.1.map(r => r.to_a1()).unwrap_or("なし")
      "結合 [\{ms}] フィルター \{f}"
    }
    let got = a1((back.merges(), back.auto_filter().map(af => af.range)))
    let want = a1((c.4, c.5))
    if got != want {
      failed.push(
        "\{c.0}: 読み直した結合とフィルターが \{got}、期待は \{want}",
      )
    }
  }
  assert_eq(failed, [])
}

///|
test "範囲を割って外したフィルターを同じ範囲で付け直すと、今のモデルから書き、元の filterColumn の属性と sortState は残らない" {
  let book = @xlsx.Book::open(
    @testbook.build(
      merged_parts(
        "<autoFilter ref=\"A3:D9\"><filterColumn colId=\"0\" hiddenButton=\"1\"/>" +
        "<sortState ref=\"A4:D9\"><sortCondition ref=\"A4:A9\"/></sortState></autoFilter>",
      ),
    ),
  )
  let calc = @calc.Calc::new(book.workbook, today=0)
  calc.set_auto_filter("S", None).unwrap() |> ignore
  calc
  .edit_lines(
    "S",
    Insert(axis=Rows, at=3, count=1, across=Band(first=1, last=1)),
  )
  .unwrap()
  |> ignore
  calc
  .set_auto_filter("S", Some({ range: rng("A3:D9"), columns: [], }))
  .unwrap()
  |> ignore
  let xml = unzip(book.save()).get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(xml.contains("<autoFilter ref=\"A3:D9\"/>"), msg=xml)
  assert_false(xml.contains("hiddenButton"), msg=xml)
  assert_false(xml.contains("sortState"), msg=xml)
}

///|
test "結合とオートフィルターに掛からない行の編集では、<mergeCells> と <autoFilter> を元の文字のまま残す" {
  let merge = "<mergeCells count=\"1\"><mergeCell ref=\"B3:C4\"/></mergeCells>"
  let filter = "<autoFilter ref=\"A3:D9\"/>"
  let book = @xlsx.Book::open(@testbook.build(merged_parts(filter + merge)))
  let calc = @calc.Calc::new(book.workbook, today=0)
  calc.edit_lines("S", Insert(axis=Rows, at=20, count=1, across=Whole)).unwrap()
  |> ignore
  let xml = unzip(book.save()).get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(xml.contains(merge), msg=xml)
  assert_true(xml.contains(filter), msg=xml)
}

///|
test "範囲を変えたフィルターは、範囲を動かさない行の編集の保存でも、元の filterColumn の属性を残す" {
  let book = @xlsx.Book::open(
    @testbook.build(
      merged_parts(
        "<autoFilter ref=\"A3:D9\"><filterColumn colId=\"0\" hiddenButton=\"1\"><filters><filter val=\"1\"/></filters></filterColumn></autoFilter>",
      ),
    ),
  )
  let calc = @calc.Calc::new(book.workbook, today=0)
  let af = book.workbook.sheets()[0].auto_filter().unwrap()
  calc.set_auto_filter("S", Some({ ..af, range: rng("A3:D12"), })).unwrap()
  |> ignore
  // フィルターの下の行の挿入。範囲を動かさない
  calc.edit_lines("S", Insert(axis=Rows, at=30, count=1, across=Whole)).unwrap()
  |> ignore
  let xml = unzip(book.save()).get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(xml.contains("<autoFilter ref=\"A3:D12\">"), msg=xml)
  assert_true(xml.contains("hiddenButton=\"1\""), msg=xml)
}

///|
test "手を付けていないフィルターの上に行を足す保存は、元の filterColumn の属性を残し、ref だけをずらす" {
  let book = @xlsx.Book::open(
    @testbook.build(
      merged_parts(
        "<autoFilter ref=\"A3:D9\"><filterColumn colId=\"0\" hiddenButton=\"1\"><filters><filter val=\"1\"/></filters></filterColumn></autoFilter>",
      ),
    ),
  )
  let calc = @calc.Calc::new(book.workbook, today=0)
  calc.edit_lines("S", Insert(axis=Rows, at=0, count=1, across=Whole)).unwrap()
  |> ignore
  let xml = unzip(book.save()).get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(
    xml.contains(
      "<autoFilter ref=\"A4:D10\"><filterColumn colId=\"0\" hiddenButton=\"1\"><filters><filter val=\"1\"/></filters></filterColumn></autoFilter>",
    ),
    msg=xml,
  )
}

///|
test "触っていない sortState 付きのフィルターの上に行を足す保存は通り、並べ替えの状態をフィルターと一緒にずらす" {
  let book = @xlsx.Book::open(
    @testbook.build(
      merged_parts(
        "<autoFilter ref=\"A3:D9\"><sortState ref=\"A4:D9\"><sortCondition ref=\"B4:B9\"/></sortState></autoFilter>",
      ),
    ),
  )
  let calc = @calc.Calc::new(book.workbook, today=0)
  calc.edit_lines("S", Insert(axis=Rows, at=0, count=1, across=Whole)).unwrap()
  |> ignore
  let xml = unzip(book.save()).get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(
    xml.contains(
      "<autoFilter ref=\"A4:D10\"><sortState ref=\"A5:D10\"><sortCondition ref=\"B5:B10\"/></sortState></autoFilter>",
    ),
    msg=xml,
  )
}

///|
test "フィルターの sortState は、行と列の編集でフィルターと一緒にずらし、範囲が消えた条件は除く" {
  let sorted = "<autoFilter ref=\"A3:D9\"><filterColumn colId=\"2\"><filters><filter val=\"1\"/></filters></filterColumn>" +
    "<sortState ref=\"A4:D9\"><sortCondition ref=\"B4:B9\"/><sortCondition descending=\"1\" ref=\"C4:C9\"/></sortState></autoFilter>"
  // (名前, 行と列の編集, 保存した部品の <autoFilter> の文字)
  let cases : Array[(String, Array[@core.LineEdit], String)] = [
    (
      "上に行を挿入",
      [Insert(axis=Rows, at=0, count=1, across=Whole)],
      "<autoFilter ref=\"A4:D10\"><filterColumn colId=\"2\"><filters><filter val=\"1\"/></filters></filterColumn>" +
      "<sortState ref=\"A5:D10\"><sortCondition ref=\"B5:B10\"/><sortCondition descending=\"1\" ref=\"C5:C10\"/></sortState></autoFilter>",
    ),
    (
      "最初のデータの行（4 行目）に行を挿入",
      [Insert(axis=Rows, at=3, count=1, across=Whole)],
      "<autoFilter ref=\"A3:D10\"><filterColumn colId=\"2\"><filters><filter val=\"1\"/></filters></filterColumn>" +
      "<sortState ref=\"A4:D10\"><sortCondition ref=\"B4:B10\"/><sortCondition descending=\"1\" ref=\"C4:C10\"/></sortState></autoFilter>",
    ),
    (
      "見出しの行（3 行目）に行を挿入",
      [Insert(axis=Rows, at=2, count=1, across=Whole)],
      "<autoFilter ref=\"A4:D10\"><filterColumn colId=\"2\"><filters><filter val=\"1\"/></filters></filterColumn>" +
      "<sortState ref=\"A5:D10\"><sortCondition ref=\"B5:B10\"/><sortCondition descending=\"1\" ref=\"C5:C10\"/></sortState></autoFilter>",
    ),
    (
      "最初のデータの行（4 行目）を削除",
      [Delete(axis=Rows, at=3, count=1, across=Whole)],
      "<autoFilter ref=\"A3:D8\"><filterColumn colId=\"2\"><filters><filter val=\"1\"/></filters></filterColumn>" +
      "<sortState ref=\"A4:D8\"><sortCondition ref=\"B4:B8\"/><sortCondition descending=\"1\" ref=\"C4:C8\"/></sortState></autoFilter>",
    ),
    (
      "最後の行（9 行目）を削除",
      [Delete(axis=Rows, at=8, count=1, across=Whole)],
      "<autoFilter ref=\"A3:D8\"><filterColumn colId=\"2\"><filters><filter val=\"1\"/></filters></filterColumn>" +
      "<sortState ref=\"A4:D8\"><sortCondition ref=\"B4:B8\"/><sortCondition descending=\"1\" ref=\"C4:C8\"/></sortState></autoFilter>",
    ),
    (
      "左に列を挿入",
      [Insert(axis=Cols, at=0, count=1, across=Whole)],
      "<autoFilter ref=\"B3:E9\"><filterColumn colId=\"2\"><filters><filter val=\"1\"/></filters></filterColumn>" +
      "<sortState ref=\"B4:E9\"><sortCondition ref=\"C4:C9\"/><sortCondition descending=\"1\" ref=\"D4:D9\"/></sortState></autoFilter>",
    ),
    (
      "条件の列 B を削除",
      [Delete(axis=Cols, at=1, count=1, across=Whole)],
      "<autoFilter ref=\"A3:C9\"><filterColumn colId=\"1\"><filters><filter val=\"1\"/></filters></filterColumn>" +
      "<sortState ref=\"A4:C9\"><sortCondition descending=\"1\" ref=\"B4:B9\"/></sortState></autoFilter>",
    ),
    (
      "条件の列 B と C を削除",
      [Delete(axis=Cols, at=1, count=2, across=Whole)],
      "<autoFilter ref=\"A3:B9\"></autoFilter>",
    ),
  ]
  let failed : Array[String] = []
  for c in cases {
    let book = @xlsx.Book::open(@testbook.build(merged_parts(sorted)))
    let calc = @calc.Calc::new(book.workbook, today=0)
    for e in c.1 {
      book.check_line_edit("S", e)
      calc.edit_lines("S", e).unwrap() |> ignore
    }
    let saved = book.save() catch {
      e => {
        failed.push("\{c.0}: \{e}")
        continue
      }
    }
    let xml = unzip(saved).get("xl/worksheets/sheet1.xml").unwrap()
    (@xml.parse(xml) |> ignore) catch {
      e => {
        failed.push(
          "\{c.0}: 保存した部品が XML として読めない: \{e}",
        )
        continue
      }
    }
    if !xml.contains(c.2) {
      failed.push("\{c.0}: \{xml}")
    }
  }
  assert_eq(failed, [])
}

///|
test "範囲の外を指す並べ替えの状態は除き、範囲が元に戻る列の編集でも並べ替えの列をずらす" {
  let sorted = "<autoFilter ref=\"A3:D9\"><sortState ref=\"A4:D9\"><sortCondition ref=\"B4:B9\"/></sortState></autoFilter>"
  // (名前, フィルターを変えるか, 行と列の編集, 保存した部品の <autoFilter> の文字)
  let cases : Array[(String, String?, Array[@core.LineEdit], String)] = [
    (
      "範囲を A3:A9 に狭めた（行の編集なし）",
      Some("A3:A9"),
      [],
      "<autoFilter ref=\"A3:A9\"></autoFilter>",
    ),
    (
      "範囲を F20:H30 に変えた（行の編集なし）",
      Some("F20:H30"),
      [],
      "<autoFilter ref=\"F20:H30\"></autoFilter>",
    ),
    (
      "範囲を A3:B9 に狭めた（sortState の ref が外に出るので除く）",
      Some("A3:B9"),
      [],
      "<autoFilter ref=\"A3:B9\"></autoFilter>",
    ),
    (
      "範囲を A3:D12 に広げた（中に残る）",
      Some("A3:D12"),
      [],
      "<autoFilter ref=\"A3:D12\"><sortState ref=\"A4:D9\"><sortCondition ref=\"B4:B9\"/></sortState></autoFilter>",
    ),
    (
      "列 B の前に足し、列 E を消す（範囲は元に戻る）",
      None,
      [
        Insert(axis=Cols, at=1, count=1, across=Whole),
        Delete(axis=Cols, at=4, count=1, across=Whole),
      ],
      "<autoFilter ref=\"A3:D9\"><sortState ref=\"A4:D9\"><sortCondition ref=\"C4:C9\"/></sortState></autoFilter>",
    ),
  ]
  let failed : Array[String] = []
  for c in cases {
    let book = @xlsx.Book::open(@testbook.build(merged_parts(sorted)))
    let calc = @calc.Calc::new(book.workbook, today=0)
    if c.1 is Some(r) {
      let af = book.workbook.sheets()[0].auto_filter().unwrap()
      calc.set_auto_filter("S", Some({ ..af, range: rng(r), })).unwrap()
      |> ignore
    }
    for e in c.2 {
      book.check_line_edit("S", e)
      calc.edit_lines("S", e).unwrap() |> ignore
    }
    let saved = book.save() catch {
      e => {
        failed.push("\{c.0}: \{e}")
        continue
      }
    }
    let xml = unzip(saved).get("xl/worksheets/sheet1.xml").unwrap()
    if !xml.contains(c.3) {
      failed.push("\{c.0}: \{xml}")
    }
  }
  assert_eq(failed, [])
}

///|
test "sortState を、行と列の編集とフィルターの変更の後に保存したときの残し方" {
  let sorted = "<autoFilter ref=\"A3:D9\"><sortState ref=\"A4:D9\"><sortCondition ref=\"B4:B9\"/></sortState></autoFilter>"
  // (名前, 開いたときの <autoFilter>, フィルターの範囲を変えるか, 行と列の編集, 保存した部品の <autoFilter> の文字)
  let cases : Array[(String, String, String?, Array[@core.LineEdit], String)] = [
    (
      "条件の無い sortState は、上に行を足してもずらして残す",
      "<autoFilter ref=\"A3:D9\"><sortState ref=\"A4:D9\"/></autoFilter>",
      None,
      [Insert(axis=Rows, at=0, count=1, across=Whole)],
      "<autoFilter ref=\"A4:D10\"><sortState ref=\"A5:D10\"/></autoFilter>",
    ),
    (
      "フィルターから離れたセルの挿入では、元の文字のまま",
      sorted,
      None,
      [Insert(axis=Rows, at=20, count=1, across=Band(first=6, last=6))],
      sorted,
    ),
    (
      "開いたときにフィルターより広い sortState は、ずらして残す（元のファイルにあったもの）",
      "<autoFilter ref=\"A3:D9\"><sortState ref=\"A4:F12\"><sortCondition ref=\"B4:B12\"/></sortState></autoFilter>",
      None,
      [Insert(axis=Rows, at=0, count=1, across=Whole)],
      "<autoFilter ref=\"A4:D10\"><sortState ref=\"A5:F13\"><sortCondition ref=\"B5:B13\"/></sortState></autoFilter>",
    ),
    (
      "範囲を A3:C9 に狭めると、外を指す条件だけを除く",
      "<autoFilter ref=\"A3:D9\"><sortState ref=\"A4:C9\"><sortCondition ref=\"B4:B9\"/><sortCondition ref=\"D4:D9\"/></sortState></autoFilter>",
      Some("A3:C9"),
      [],
      "<autoFilter ref=\"A3:C9\"><sortState ref=\"A4:C9\"><sortCondition ref=\"B4:B9\"/></sortState></autoFilter>",
    ),
  ]
  let failed : Array[String] = []
  for c in cases {
    let book = @xlsx.Book::open(@testbook.build(merged_parts(c.1)))
    let calc = @calc.Calc::new(book.workbook, today=0)
    if c.2 is Some(r) {
      let af = book.workbook.sheets()[0].auto_filter().unwrap()
      calc.set_auto_filter("S", Some({ ..af, range: rng(r), })).unwrap()
      |> ignore
    }
    for e in c.3 {
      book.check_line_edit("S", e)
      calc.edit_lines("S", e).unwrap() |> ignore
    }
    let saved = book.save() catch {
      e => {
        failed.push("\{c.0}: \{e}")
        continue
      }
    }
    let xml = unzip(saved).get("xl/worksheets/sheet1.xml").unwrap()
    if !xml.contains(c.4) {
      failed.push("\{c.0}: \{xml}")
    }
  }
  assert_eq(failed, [])
}

///|
test "絞り込みの条件だけを変えた保存でも、開いたときからフィルターの外を指していた並べ替えの条件を除く" {
  let book = @xlsx.Book::open(
    @testbook.build(
      merged_parts(
        "<autoFilter ref=\"A3:D9\"><filterColumn colId=\"0\"><filters><filter val=\"1\"/></filters></filterColumn>" +
        "<sortState ref=\"A4:F12\"><sortCondition ref=\"B4:B12\"/></sortState></autoFilter>",
      ),
    ),
  )
  let calc = @calc.Calc::new(book.workbook, today=0)
  let af = book.workbook.sheets()[0].auto_filter().unwrap()
  calc.set_auto_filter("S", Some({ ..af, columns: [], })).unwrap() |> ignore
  let xml = unzip(book.save()).get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(xml.contains("<autoFilter ref=\"A3:D9\"></autoFilter>"), msg=xml)
}

///|
test "シートの直下の sortState は、行と列の編集でずらし、割る帯の編集は確かめで断る" {
  let sorted = "<sortState ref=\"A4:D9\"><sortCondition ref=\"B4:B9\"/><sortCondition descending=\"1\" ref=\"C4:C9\"/></sortState>"
  // (名前, 行と列の編集, 保存した部品に (文字, 含むか)（Ok）か、確かめで断る文（Err）)
  let cases : Array[
    (String, Array[@core.LineEdit], Result[(String, Bool), String]),
  ] = [
    (
      "上に行を挿入",
      [Insert(axis=Rows, at=0, count=1, across=Whole)],
      Ok(
        (
          "<sortState ref=\"A5:D10\"><sortCondition ref=\"B5:B10\"/><sortCondition descending=\"1\" ref=\"C5:C10\"/></sortState>",
          true,
        ),
      ),
    ),
    (
      "範囲の最初の行（4 行目）に挿入すると、足した行は範囲の外",
      [Insert(axis=Rows, at=3, count=1, across=Whole)],
      Ok(
        (
          "<sortState ref=\"A5:D10\"><sortCondition ref=\"B5:B10\"/><sortCondition descending=\"1\" ref=\"C5:C10\"/></sortState>",
          true,
        ),
      ),
    ),
    (
      "条件の列 B を削除",
      [Delete(axis=Cols, at=1, count=1, across=Whole)],
      Ok(
        (
          "<sortState ref=\"A4:C9\"><sortCondition descending=\"1\" ref=\"B4:B9\"/></sortState>",
          true,
        ),
      ),
    ),
    (
      "条件の列 B と C を削除すると要素を除く",
      [Delete(axis=Cols, at=1, count=2, across=Whole)],
      Ok(("<sortState", false)),
    ),
    (
      "離れた所への挿入は元の文字のまま",
      [Insert(axis=Rows, at=30, count=1, across=Whole)],
      Ok((sorted, true)),
    ),
    (
      "範囲をすっぽり含む帯の挿入は、範囲を伸ばす",
      [Insert(axis=Rows, at=5, count=1, across=Band(first=0, last=3))],
      Ok(
        (
          "<sortState ref=\"A4:D10\"><sortCondition ref=\"B4:B10\"/><sortCondition descending=\"1\" ref=\"C4:C10\"/></sortState>",
          true,
        ),
      ),
    ),
    (
      "範囲を割る列の帯の挿入は断る",
      [Insert(axis=Cols, at=2, count=1, across=Band(first=5, last=5))],
      Err(
        "xlsx: xl/worksheets/sheet1.xml: the edit splits the sort state A4:D9",
      ),
    ),
    (
      "範囲を割る帯の削除は断る",
      [Delete(axis=Rows, at=5, count=1, across=Band(first=1, last=1))],
      Err(
        "xlsx: xl/worksheets/sheet1.xml: the edit splits the sort state A4:D9",
      ),
    ),
    (
      "範囲を割る帯の挿入は断る",
      [Insert(axis=Rows, at=5, count=1, across=Band(first=1, last=1))],
      Err(
        "xlsx: xl/worksheets/sheet1.xml: the edit splits the sort state A4:D9",
      ),
    ),
    (
      "上に 10 行足した後、開いたときの位置では割らずずれた位置で割る帯の挿入は断る",
      [
        Insert(axis=Rows, at=0, count=10, across=Whole),
        Insert(axis=Rows, at=14, count=1, across=Band(first=1, last=1)),
      ],
      Err(
        "xlsx: xl/worksheets/sheet1.xml: the edit splits the sort state A14:D19",
      ),
    ),
    (
      "前の編集でずれた範囲を割る帯の挿入も断る",
      [
        Insert(axis=Rows, at=0, count=1, across=Whole),
        Insert(axis=Rows, at=5, count=1, across=Band(first=1, last=1)),
      ],
      Err(
        "xlsx: xl/worksheets/sheet1.xml: the edit splits the sort state A5:D10",
      ),
    ),
  ]
  let failed : Array[String] = []
  for c in cases {
    let book = @xlsx.Book::open(@testbook.build(merged_parts(sorted)))
    let calc = @calc.Calc::new(book.workbook, today=0)
    let refused = for e in c.1 {
      let r = try book.check_line_edit("S", e) catch {
        err => Some("\{err}")
      } noraise {
        _ => None
      }
      if r is Some(_) {
        break r
      }
      calc.edit_lines("S", e).unwrap() |> ignore
    } nobreak {
      None
    }
    match (c.2, refused) {
      (Err(want), Some(got)) => if got != want { failed.push("\{c.0}: \{got}") }
      (Err(_), None) => failed.push("\{c.0}: 断らなかった")
      (Ok(_), Some(got)) => failed.push("\{c.0}: \{got}")
      (Ok((want, contains)), None) => {
        let saved = book.save() catch {
          e => {
            failed.push("\{c.0}: \{e}")
            continue
          }
        }
        let xml = unzip(saved).get("xl/worksheets/sheet1.xml").unwrap()
        (@xml.parse(xml) |> ignore) catch {
          e => {
            failed.push(
              "\{c.0}: 保存した部品が XML として読めない: \{e}",
            )
            continue
          }
        }
        if xml.contains(want) != contains {
          failed.push("\{c.0}: \{xml}")
        }
      }
    }
  }
  assert_eq(failed, [])
}

///|
test "シートの直下の sortState に掛かる範囲の移動は、前の行の編集でずれた位置で断り、掛からない移動と並べ替えは通す" {
  let sorted = "<sortState ref=\"A4:D9\"><sortCondition ref=\"B4:B9\"/></sortState>"
  let above10 : @core.LineEdit = Insert(axis=Rows, at=0, count=10, across=Whole)
  // (名前, 先に当てる行の編集, 移動（Ok）か並べ替え（Err）, 断る文（None なら通す）)
  let cases : Array[
    (
      String,
      Array[@core.LineEdit],
      Result[@core.RangeMove, @core.RowOrder],
      String?,
    ),
  ] = [
    (
      "範囲に掛かる移動",
      [],
      Ok(range_move("S", "B5", "S", "J1")),
      Some("the sort state at A4:D9 would not move with the cells"),
    ),
    (
      "範囲に移す移動",
      [],
      Ok(range_move("S", "J1", "S", "C6")),
      Some("the sort state at A4:D9 would not move with the cells"),
    ),
    ("掛からない移動", [], Ok(range_move("S", "J1", "S", "K2")), None),
    (
      "上に 10 行足した後、ずれた範囲に掛かる移動",
      [above10],
      Ok(range_move("S", "B15", "S", "J1")),
      Some("the sort state at A14:D19 would not move with the cells"),
    ),
    (
      "上に 10 行足した後、開いたときの位置だけに掛かる移動",
      [above10],
      Ok(range_move("S", "B5", "S", "J1")),
      None,
    ),
    // 並べ替えは sortState を書き直さない（受け入れた食い違い。check_sort の FIXME）
    (
      "範囲の並べ替え",
      [],
      Err(row_order("S", "A4:D9", [9, 8, 7, 6, 5, 4])),
      None,
    ),
  ]
  let failed : Array[String] = []
  for c in cases {
    let book = @xlsx.Book::open(@testbook.build(merged_parts(sorted)))
    let calc = @calc.Calc::new(book.workbook, today=0)
    for e in c.1 {
      book.check_line_edit("S", e)
      calc.edit_lines("S", e).unwrap() |> ignore
    }
    let got = try {
      match c.2 {
        Ok(m) => book.check_move(m)
        Err(o) => book.check_sort(o)
      }
    } catch {
      e => Some("\{e}")
    } noraise {
      _ => None
    }
    let ok = match (c.3, got) {
      (None, None) => true
      (Some(want), Some(g)) => g.contains(want)
      _ => false
    }
    if !ok {
      failed.push("\{c.0}: \{got.unwrap_or("通った")}")
    }
  }
  assert_eq(failed, [])
}

///|
test "シートの直下の sortState に掛かる削除は元に戻せないと返し、ref の読めない sortState は行の編集を断る" {
  let sorted = "<sortState ref=\"A4:D9\"><sortCondition ref=\"B4:B9\"/></sortState>"
  let book = @xlsx.Book::open(@testbook.build(merged_parts(sorted)))
  assert_eq(
    book.line_delete_loses("S", Delete(axis=Cols, at=1, count=1, across=Whole)),
    Some("消す列に並べ替えの状態（A4:D9）が掛かる"),
  )
  assert_eq(
    book.line_delete_loses("S", Delete(axis=Rows, at=20, count=1, across=Whole)),
    None,
  )
  // 上に 10 行足した後は、並べ替えの範囲は A14:D19 にある
  let calc = @calc.Calc::new(book.workbook, today=0)
  calc.edit_lines("S", Insert(axis=Rows, at=0, count=10, across=Whole)).unwrap()
  |> ignore
  assert_eq(
    book.line_delete_loses("S", Delete(axis=Rows, at=4, count=1, across=Whole)),
    None,
  )
  assert_eq(
    book.line_delete_loses("S", Delete(axis=Rows, at=14, count=1, across=Whole)),
    Some("消す行に並べ替えの状態（A14:D19）が掛かる"),
  )
  // (名前, 部品の sortState)
  let broken : Array[(String, String)] = [
    (
      "sortState の ref が読めない", "<sortState ref=\"x\"><sortCondition ref=\"B4:B9\"/></sortState>",
    ),
    (
      "sortCondition の ref が無い", "<sortState ref=\"A4:D9\"><sortCondition/></sortState>",
    ),
  ]
  let failed : Array[String] = []
  for c in broken {
    let book = @xlsx.Book::open(@testbook.build(merged_parts(c.1)))
    let got = try
      book.check_line_edit("S", Insert(axis=Rows, at=0, count=1, across=Whole))
    catch {
      e => "\{e}"
    } noraise {
      _ => "通った"
    }
    if !got.contains("without a readable ref") {
      failed.push("\{c.0}: \{got}")
    }
  }
  assert_eq(failed, [])
}
