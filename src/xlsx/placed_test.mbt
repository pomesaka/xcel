///|
/// 表、メモ、図のあるシート S のブック。
/// S: A1 は 0、A2:B6 に値。表 A2:B5（見出し 1 行）。メモは C3（VML の箱は D2:F6 の辺り）。
///    図は 2 つ: twoCellAnchor の E2（ずれ 10）から G5、oneCellAnchor の A7。
/// table、comments、vml、drawing を渡すと、その部品の中身を差し替える。
fn placed_parts(
  table? : String,
  comments? : String,
  vml? : String,
  threaded? : String,
  drawing? : String,
  sheet_after? : String,
) -> Array[(String, String)] {
  let rows = "<row r=\"1\"><c r=\"A1\"><v>0</v></c></row>" +
    "<row r=\"2\"><c r=\"A2\"><v>1</v></c><c r=\"B2\"><v>1</v></c></row>" +
    "<row r=\"3\"><c r=\"A3\"><v>2</v></c><c r=\"B3\"><v>2</v></c></row>" +
    "<row r=\"4\"><c r=\"A4\"><v>3</v></c><c r=\"B4\"><v>3</v></c></row>" +
    "<row r=\"5\"><c r=\"A5\"><v>4</v></c><c r=\"B5\"><v>4</v></c></row>" +
    "<row r=\"6\"><c r=\"A6\"><v>5</v></c></row>"
  let after = sheet_after.unwrap_or(
    "<drawing r:id=\"rId1\"/><legacyDrawing r:id=\"rId2\"/><tableParts count=\"1\"><tablePart r:id=\"rId3\"/></tableParts>",
  )
  let rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
  let rels = "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
    "<Relationship Id=\"rId1\" Type=\"\{rel}/drawing\" Target=\"../drawings/drawing1.xml\"/>" +
    "<Relationship Id=\"rId2\" Type=\"\{rel}/vmlDrawing\" Target=\"../drawings/vmlDrawing1.vml\"/>" +
    "<Relationship Id=\"rId3\" Type=\"\{rel}/table\" Target=\"../tables/table1.xml\"/>" +
    "<Relationship Id=\"rId4\" Type=\"\{rel}/comments\" Target=\"../comments1.xml\"/>" +
    (if threaded is Some(_) {
      "<Relationship Id=\"rId5\" Type=\"http://schemas.microsoft.com/office/2017/10/relationships/threadedComment\" Target=\"../threadedComments/threadedComment1.xml\"/>"
    } else {
      ""
    }) +
    "</Relationships>"
  let ns_main = "xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\""
  let xdr = "xmlns:xdr=\"http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing\""
  let parts = @testbook.with_part(
    @testbook.minimal_parts(),
    "xl/worksheets/sheet1.xml",
    Some(@testbook.sheet_xml(rows, after~)),
  )
  let parts = @testbook.with_part(
    parts,
    "xl/worksheets/_rels/sheet1.xml.rels",
    Some(rels),
  )
  let parts = @testbook.with_part(
    parts,
    "xl/tables/table1.xml",
    Some(
      table.unwrap_or(
        "<table \{ns_main} id=\"1\" name=\"Sales\" displayName=\"Sales\" ref=\"A2:B5\"><autoFilter ref=\"A2:B5\"/><tableColumns count=\"2\"><tableColumn id=\"1\" name=\"a\"/><tableColumn id=\"2\" name=\"b\"/></tableColumns></table>",
      ),
    ),
  )
  let parts = @testbook.with_part(
    parts,
    "xl/comments1.xml",
    Some(
      comments.unwrap_or(
        "<comments \{ns_main}><authors><author>x</author></authors><commentList><comment ref=\"C3\" authorId=\"0\"><text><t>n</t></text></comment></commentList></comments>",
      ),
    ),
  )
  let parts = @testbook.with_part(
    parts,
    "xl/drawings/vmlDrawing1.vml",
    Some(
      vml.unwrap_or(
        "<xml xmlns:v=\"urn:schemas-microsoft-com:vml\" xmlns:x=\"urn:schemas-microsoft-com:office:excel\">" +
        "<v:shapetype id=\"_x0000_t202\"/>" +
        "<v:shape id=\"_x0000_s1025\" type=\"#_x0000_t202\"><x:ClientData ObjectType=\"Note\">" +
        "<x:Anchor>\n 3, 15, 1, 10, 5, 15, 5, 4</x:Anchor><x:Row>2</x:Row>\n <x:Column>2</x:Column></x:ClientData></v:shape></xml>",
      ),
    ),
  )
  let parts = @testbook.with_part(
    parts,
    "xl/drawings/drawing1.xml",
    Some(
      drawing.unwrap_or(
        "<xdr:wsDr \{xdr}>" +
        "<xdr:twoCellAnchor><xdr:from><xdr:col>4</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>1</xdr:row><xdr:rowOff>10</xdr:rowOff></xdr:from>" +
        "<xdr:to><xdr:col>6</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>4</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:to><xdr:sp/><xdr:clientData/></xdr:twoCellAnchor>" +
        "<xdr:oneCellAnchor><xdr:from><xdr:col>0</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>6</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:from><xdr:ext cx=\"1\" cy=\"1\"/><xdr:sp/><xdr:clientData/></xdr:oneCellAnchor>" +
        "</xdr:wsDr>",
      ),
    ),
  )
  match threaded {
    Some(t) =>
      @testbook.with_part(
        parts,
        "xl/threadedComments/threadedComment1.xml",
        Some(t),
      )
    None => parts
  }
}

///|
/// 行か列の編集を当てて保存した部品。断られたら Err（確かめと保存の両方で断ることも確かめる）。
fn placed_edited(
  parts : Array[(String, String)],
  edits : Array[@core.LineEdit],
) -> Result[Map[String, String], String] raise {
  let book = @xlsx.Book::open(@testbook.build(parts))
  let calc = @calc.Calc::new(book.workbook, today=0)
  for e in edits {
    let checked : Result[Unit, String] = Ok(book.check_line_edit("S", e)) catch {
      @xlsx.XlsxError(message~, ..) => Err(message)
    }
    if checked is Err(m) {
      // 確かめで断る編集は、モデルが断るか、確かめずに当てても保存で断る
      if calc.edit_lines("S", e) is Err(_) {
        return Err(m)
      }
      let saved : Result[Unit, String] = Ok(book.save() |> ignore) catch {
        @xlsx.XlsxError(_) => Err("")
      }
      assert_true(saved is Err(_), msg="saved after refused: \{m}")
      return Err(m)
    }
    match calc.edit_lines("S", e) {
      Ok(_) => ()
      Err(Model(InvalidTable(_, why))) =>
        fail("the model refused what the check accepted: \{why}")
      Err(_) => fail("the model refused what the check accepted")
    }
  }
  let out = book.save()
  let reopened = @xlsx.Book::open(out)
  assert_eq(model_view(reopened.workbook), model_view(book.workbook))
  Ok(unzip(out))
}

///|
fn rows_insert(at : Int32, count : Int32) -> @core.LineEdit {
  Insert(axis=Rows, at~, count~, across=Whole)
}

///|
fn rows_delete(at : Int32, count : Int32) -> @core.LineEdit {
  Delete(axis=Rows, at~, count~, across=Whole)
}

///|
test "行の挿入と削除で、表の ref、メモの ref と VML、図のアンカーをずらす" {
  let no_table = placed_parts(
    sheet_after="<drawing r:id=\"rId1\"/><legacyDrawing r:id=\"rId2\"/>",
  )
  // (ブック, 編集, 部品, 含む文字)
  let cases : Array[
    (Array[(String, String)], Array[@core.LineEdit], String, Array[String]),
  ] = [
    // 表の中への挿入は表を伸ばす。メモ C3 は動かない。図の to（行 4、ずれ 0）は伸びて 6 に
    (
      placed_parts(),
      [rows_insert(3, 2)],
      "xl/tables/table1.xml",
      ["ref=\"A2:B7\"><autoFilter ref=\"A2:B7\"/>"],
    ),
    (
      placed_parts(),
      [rows_insert(3, 2)],
      "xl/drawings/drawing1.xml",
      [
        "<xdr:row>1</xdr:row><xdr:rowOff>10</xdr:rowOff></xdr:from>", "<xdr:row>6</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:to>",
        "<xdr:row>8</xdr:row>",
      ],
    ),
    (placed_parts(), [rows_insert(3, 2)], "xl/comments1.xml", ["ref=\"C3\""]),
    // 表の最初の行への挿入は表を下へ動かす。メモと箱も同じ差だけ動く
    (
      placed_parts(),
      [rows_insert(1, 1)],
      "xl/tables/table1.xml",
      ["ref=\"A3:B6\""],
    ),
    (placed_parts(), [rows_insert(1, 1)], "xl/comments1.xml", ["ref=\"C4\""]),
    (
      placed_parts(),
      [rows_insert(1, 1)],
      "xl/drawings/vmlDrawing1.vml",
      [
        "<x:Anchor>3, 15, 2, 10, 5, 15, 6, 4</x:Anchor><x:Row>3</x:Row>\n <x:Column>2</x:Column>",
      ],
    ),
    // 図の from の行（1）を消すと、from は消えた位置の頭に寄る
    (
      no_table,
      [rows_delete(1, 1)],
      "xl/drawings/drawing1.xml",
      [
        "<xdr:row>1</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:from>", "<xdr:row>3</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:to>",
      ],
    ),
    // メモのセルの行を消すと、メモと箱を消す。表は縮む
    (
      placed_parts(),
      [rows_delete(2, 1)],
      "xl/comments1.xml",
      ["<commentList></commentList>"],
    ),
    (
      placed_parts(),
      [rows_delete(2, 1)],
      "xl/drawings/vmlDrawing1.vml",
      ["<v:shapetype id=\"_x0000_t202\"/></xml>"],
    ),
    (
      placed_parts(),
      [rows_delete(2, 1)],
      "xl/tables/table1.xml",
      ["ref=\"A2:B4\""],
    ),
  ]
  for i, c in cases {
    let out = match placed_edited(c.0, c.1) {
      Ok(o) => o
      Err(m) => fail("case \{i}: refused: \{m}")
    }
    let text = out.get(c.2).unwrap()
    for s in c.3 {
      assert_true(text.contains(s), msg="case \{i}: \{s} in \{text}")
    }
  }
}

///|
test "表の下への挿入では、表、メモ、図の部品を元のバイト列のまま残す" {
  let parts = placed_parts()
  let out = match placed_edited(parts, [rows_insert(20, 1)]) {
    Ok(o) => o
    Err(m) => fail(m)
  }
  for
    name in [
      "xl/tables/table1.xml", "xl/comments1.xml", "xl/drawings/vmlDrawing1.vml",
      "xl/drawings/drawing1.xml",
    ] {
    assert_eq(out.get(name), Some(part_of(parts, name)), msg=name)
  }
}

///|
test "見出しの行、データの行の全部、図の下の全部を消す編集は断り、表の中の列の編集は受ける" {
  // (部品, 編集, 断るか)
  let cases : Array[(Array[(String, String)], Array[@core.LineEdit], Bool)] = [
    (placed_parts(), [rows_delete(1, 1)], true),
    // 上に足した後は、見出しは行 3（0 から 2）
    (placed_parts(), [rows_insert(0, 1), rows_delete(2, 1)], true),
    (placed_parts(), [rows_insert(0, 1), rows_delete(1, 1)], false),
    (placed_parts(), [rows_delete(2, 3)], true),
    (placed_parts(), [rows_delete(2, 2)], false),
    // 図 E2:G5（行 1 のずれ 10 から行 4 の頭）の下の行を全部消す
    (
      placed_parts(
        sheet_after="<drawing r:id=\"rId1\"/><legacyDrawing r:id=\"rId2\"/>",
      ),
      [rows_delete(1, 3)],
      true,
    ),
    (
      placed_parts(
        sheet_after="<drawing r:id=\"rId1\"/><legacyDrawing r:id=\"rId2\"/>",
      ),
      [rows_delete(2, 3)],
      false,
    ),
    // 表の中への列の挿入と、表の列の削除は受ける。表の列の全部の削除は断る
    (placed_parts(), [Insert(axis=Cols, at=1, count=1, across=Whole)], false),
    (placed_parts(), [Delete(axis=Cols, at=1, count=1, across=Whole)], false),
    (placed_parts(), [Delete(axis=Cols, at=0, count=2, across=Whole)], true),
    (placed_parts(), [Insert(axis=Cols, at=0, count=1, across=Whole)], false),
    (
      placed_parts(sheet_after="<legacyDrawing r:id=\"rId2\"/>"),
      [Delete(axis=Cols, at=1, count=1, across=Whole)],
      false,
    ),
  ]
  for i, c in cases {
    let refused = placed_edited(c.0, c.1) is Err(_)
    assert_eq(refused, c.2, msg="case \{i}")
  }
}

///|
test "範囲の移動と並べ替えは、表、メモのセル、図のアンカーに掛かるときだけ断る。位置は前の行の編集を当てて比べる" {
  // (先に当てる行の編集, 移動か並べ替え, 断るか)。表 A2:B5、メモ C3、図 E2:G5 と A7
  let cases : Array[
    (Array[@core.LineEdit], Result[@core.RangeMove, @core.RowOrder], Bool),
  ] = [
    ([], Ok(range_move("S", "A6", "S", "A10")), false),
    ([], Ok(range_move("S", "A6", "S", "A7")), true),
    ([], Ok(range_move("S", "A3", "S", "J1")), true),
    ([], Ok(range_move("S", "H1", "S", "C3")), true),
    ([], Ok(range_move("S", "H1", "S", "F3")), true),
    // 上に 1 行足すと、表は A3:B6、図は E3:G6 と A8
    ([rows_insert(0, 1)], Ok(range_move("S", "A2", "S", "J1")), false),
    ([rows_insert(0, 1)], Ok(range_move("S", "A8", "S", "J1")), true),
    ([], Err(row_order("S", "A2:A5", [4, 3, 2, 1])), true),
    ([], Err(row_order("S", "H1:H3", [3, 2, 1])), false),
    ([], Err(row_order("S", "C2:C3", [2, 1])), true),
  ]
  for i, c in cases {
    let book = @xlsx.Book::open(@testbook.build(placed_parts()))
    let calc = @calc.Calc::new(book.workbook, today=0)
    for e in c.0 {
      book.check_line_edit("S", e)
      calc.edit_lines("S", e).unwrap() |> ignore
    }
    let refused = (Ok(
        match c.1 {
          Ok(m) => book.check_move(m)
          Err(o) => book.check_sort(o)
        },
      ) catch {
        @xlsx.XlsxError(_) => Err(())
      })
      is Err(_)
    assert_eq(refused, c.2, msg="case \{i}")
  }
}

///|
test "スレッドのコメントの ref も動かし、消えたセルのものは消す" {
  let threaded = "<ThreadedComments xmlns=\"http://schemas.microsoft.com/office/spreadsheetml/2018/threadedcomments\">" +
    "<threadedComment ref=\"C3\" id=\"{1}\"><text>a</text></threadedComment>" +
    "<threadedComment ref=\"C3\" id=\"{2}\" parentId=\"{1}\"><text>b</text></threadedComment>" +
    "</ThreadedComments>"
  let parts = placed_parts(threaded~)
  let name = "xl/threadedComments/threadedComment1.xml"
  let inserted = placed_edited(parts, [rows_insert(0, 2)]).unwrap()
  let text = inserted.get(name).unwrap()
  assert_eq(text.split("ref=\"C5\"").count(), 3)
  let deleted = placed_edited(parts, [rows_delete(2, 1)]).unwrap()
  assert_true(!deleted.get(name).unwrap().contains("threadedComment "))
}

///|
test "drawing: 行と列の編集の後、図のアンカーは今の番地で、box は部品の xfrm のまま" {
  let xdr = "xmlns:xdr=\"http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing\" xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\""
  let mark = (tag : String, col : Int32, row : Int32) => {
    "<xdr:\{tag}><xdr:col>\{col}</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>\{row}</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:\{tag}>"
  }
  let shape = "<xdr:sp><xdr:nvSpPr><xdr:cNvPr id=\"2\" name=\"a\"/><xdr:cNvSpPr/></xdr:nvSpPr><xdr:spPr><a:xfrm><a:off x=\"1\" y=\"2\"/><a:ext cx=\"3\" cy=\"4\"/></a:xfrm></xdr:spPr></xdr:sp>"
  let drawing = "<xdr:wsDr \{xdr}>" +
    "<xdr:twoCellAnchor>\{mark("from", 4, 1)}\{mark("to", 6, 4)}\{shape}<xdr:clientData/></xdr:twoCellAnchor>" +
    "<xdr:oneCellAnchor>\{mark("from", 0, 6)}<xdr:ext cx=\"1\" cy=\"1\"/>\{shape}<xdr:clientData/></xdr:oneCellAnchor>" +
    "<xdr:absoluteAnchor><xdr:pos x=\"0\" y=\"0\"/><xdr:ext cx=\"1\" cy=\"1\"/>\{shape}<xdr:clientData/></xdr:absoluteAnchor>" +
    "</xdr:wsDr>"
  let cell = (a : String) => @core.CellRef::parse(a).unwrap()
  // (名前, 編集, 3 つの図のアンカー)
  let cases : Array[(String, Array[@core.LineEdit], Array[@drawing.Anchor])] = [
    (
      "編集なし",
      [],
      [
        TwoCell(from=cell("E2"), to=cell("G5")),
        OneCell(from=cell("A7"), to=None),
        Absolute,
      ],
    ),
    (
      "図の上への行の挿入",
      [rows_insert(0, 2)],
      [
        TwoCell(from=cell("E4"), to=cell("G7")),
        OneCell(from=cell("A9"), to=None),
        Absolute,
      ],
    ),
    (
      "図の中への行の挿入は、両端が動く図だけを伸ばす",
      [rows_insert(2, 1)],
      [
        TwoCell(from=cell("E2"), to=cell("G6")),
        OneCell(from=cell("A8"), to=None),
        Absolute,
      ],
    ),
    (
      "列の挿入",
      [Insert(axis=Cols, at=0, count=1, across=Whole)],
      [
        TwoCell(from=cell("F2"), to=cell("H5")),
        OneCell(from=cell("B7"), to=None),
        Absolute,
      ],
    ),
  ]
  for c in cases {
    let book = @xlsx.Book::open(@testbook.build(placed_parts(drawing~)))
    let calc = @calc.Calc::new(book.workbook, today=0)
    for e in c.1 {
      book.check_line_edit("S", e)
      calc.edit_lines("S", e).unwrap() |> ignore
    }
    let items = book.drawing("S").unwrap().items
    assert_eq(items.map(i => i.anchor.unwrap()), c.2, msg=c.0)
    for i in items {
      assert_eq(i.box, Some({ x: 1L, y: 2L, w: 3L, h: 4L, }), msg=c.0)
    }
  }
}

///|
test "図の editAs と種類ごとに、動き方を変える" {
  let xdr = "xmlns:xdr=\"http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing\""
  let mark = (tag : String, col : Int32, row : Int32) => {
    "<xdr:\{tag}><xdr:col>\{col}</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>\{row}</xdr:row><xdr:rowOff>5</xdr:rowOff></xdr:\{tag}>"
  }
  let two = (edit_as : String) => {
    "<xdr:wsDr \{xdr}><xdr:twoCellAnchor\{edit_as}>" +
    mark("from", 4, 2) +
    mark("to", 6, 6) +
    "<xdr:sp/><xdr:clientData/></xdr:twoCellAnchor></xdr:wsDr>"
  }
  let absolute = "<xdr:wsDr \{xdr}><xdr:absoluteAnchor><xdr:pos x=\"0\" y=\"0\"/><xdr:ext cx=\"1\" cy=\"1\"/><xdr:sp/><xdr:clientData/></xdr:absoluteAnchor></xdr:wsDr>"
  let after = "<drawing r:id=\"rId1\"/><legacyDrawing r:id=\"rId2\"/>"
  // (図, 編集, 含む文字)。from は行 2、to は行 6
  let cases : Array[(String, @core.LineEdit, Array[String])] = [
    // 中への挿入で、twoCell は伸び、oneCell は大きさを保って動かない（from の上でないので）
    (two(""), rows_insert(4, 2), [mark("from", 4, 2), mark("to", 6, 8)]),
    (
      two(" editAs=\"oneCell\""),
      rows_insert(4, 2),
      [mark("from", 4, 2), mark("to", 6, 6)],
    ),
    // 上への挿入では、oneCell は大きさを保って下へ動く
    (
      two(" editAs=\"oneCell\""),
      rows_insert(0, 3),
      [mark("from", 4, 5), mark("to", 6, 9)],
    ),
    // absolute は動かない
    (
      two(" editAs=\"absolute\""),
      rows_insert(0, 3),
      [mark("from", 4, 2), mark("to", 6, 6)],
    ),
    // 列の挿入でも同じ決まり
    (
      two(""),
      Insert(axis=Cols, at=5, count=1, across=Whole),
      [mark("to", 7, 6)],
    ),
  ]
  for i, c in cases {
    let out = placed_edited(placed_parts(drawing=c.0, sheet_after=after), [c.1]).unwrap()
    let text = out.get("xl/drawings/drawing1.xml").unwrap()
    for s in c.2 {
      assert_true(text.contains(s), msg="case \{i}: \{s} in \{text}")
    }
  }
  let out = placed_edited(placed_parts(drawing=absolute, sheet_after=after), [
    rows_insert(0, 3),
  ]).unwrap()
  assert_eq(out.get("xl/drawings/drawing1.xml"), Some(absolute))
}

///|
test "読めない表の式、メモでない VML の図形、mc:AlternateContent の図があれば行の編集を断り、構造化参照の式は通す" {
  let ns_main = "xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\""
  let table = (f : String) => {
    "<table \{ns_main} id=\"1\" name=\"Sales\" displayName=\"Sales\" ref=\"A2:B5\"><tableColumns count=\"2\"><tableColumn id=\"1\" name=\"a\"/><tableColumn id=\"2\" name=\"b\">\{f}</tableColumn></tableColumns></table>"
  }
  let control = "<xml xmlns:v=\"urn:schemas-microsoft-com:vml\" xmlns:x=\"urn:schemas-microsoft-com:office:excel\"><v:shape id=\"b\"><x:ClientData ObjectType=\"Button\"><x:Anchor>1, 0, 1, 0, 2, 0, 2, 0</x:Anchor></x:ClientData></v:shape></xml>"
  let alternate = "<xdr:wsDr xmlns:xdr=\"http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing\" xmlns:mc=\"http://schemas.openxmlformats.org/markup-compatibility/2006\"><mc:AlternateContent/></xdr:wsDr>"
  // (ブック, 断るか)
  let cases : Array[(Array[(String, String)], Bool)] = [
    (
      placed_parts(
        table=table("<calculatedColumnFormula>A3*2</calculatedColumnFormula>"),
      ),
      false,
    ),
    (
      placed_parts(
        table=table(
          "<calculatedColumnFormula>Sales[[#This Row],[a]]*2</calculatedColumnFormula>",
        ),
      ),
      false,
    ),
    (placed_parts(vml=control), true),
    (placed_parts(drawing=alternate), true),
  ]
  for i, c in cases {
    assert_eq(
      placed_edited(c.0, [rows_insert(0, 1)]) is Err(_),
      c.1,
      msg="case \{i}",
    )
  }
  // 計算列の A1 の参照はずらす
  let out = placed_edited(
    placed_parts(
      table=table("<calculatedColumnFormula>A3*2</calculatedColumnFormula>"),
    ),
    [rows_insert(0, 1)],
  ).unwrap()
  assert_true(
    out
    .get("xl/tables/table1.xml")
    .unwrap()
    .contains("<calculatedColumnFormula>A4*2</calculatedColumnFormula>"),
  )
  // 構造化参照のセルの式があっても、表の中への挿入（表が伸びる）は通り、式は伸びた表を読む
  let parts = @testbook.with_part(
    placed_parts(),
    "xl/worksheets/sheet1.xml",
    Some(
      @testbook.sheet_xml(
        "<row r=\"2\"><c r=\"A2\"><v>1</v></c></row><row r=\"8\"><c r=\"A8\"><f>SUM(Sales[a])</f><v>1</v></c></row>",
        after="<drawing r:id=\"rId1\"/><legacyDrawing r:id=\"rId2\"/><tableParts count=\"1\"><tablePart r:id=\"rId3\"/></tableParts>",
      ),
    ),
  )
  let book = @xlsx.Book::open(@testbook.build(parts))
  let calc = @calc.Calc::new(book.workbook, today=0)
  calc.recalc_all() |> ignore
  book.check_line_edit("S", rows_insert(3, 1))
  calc.edit_lines("S", rows_insert(3, 1)).unwrap() |> ignore
  // 足した 4 行目は表の中なので、そこに書いた値を SUM が数える（式は A8 から A9 へ動く）
  calc.set_cell("S", cell_ref("A4"), @core.Cell::new(Number(5.0))).unwrap()
  |> ignore
  assert_eq(
    book.workbook.sheet("S").unwrap().get(cell_ref("A9")).map(c => c.value),
    Some(Number(5.0)),
  )
}

///|
/// 部品の文字の中の、key の後ろの数（`<x:Row>` なら行）を順に。
fn numbers_after(text : String, key : String) -> Array[Int32] {
  let out = []
  for piece in text.split(key).drop(1) {
    let digits = piece.iter().take_while(c => c >= '0' && c <= '9').collect()
    out.push(@string.parse_int(String::from_array(digits))) catch {
      _ => ()
    }
  }
  out
}

///|
test "乱数の行と列の編集を、確かめて当てて保存すると、読み直したモデルと同じで、メモの 3 つの部品は同じセルを指す" {
  let mut state = 23
  let next = (n : Int32) => {
    state = (state * 1103515245 + 12345) & 0x7fffffff
    state % n
  }
  let threaded = "<ThreadedComments xmlns=\"http://schemas.microsoft.com/office/spreadsheetml/2018/threadedcomments\"><threadedComment ref=\"C3\" id=\"{1}\"><text>a</text></threadedComment></ThreadedComments>"
  let mut applied = 0
  let mut refused = 0
  for seed in 0..<40 {
    let book = @xlsx.Book::open(@testbook.build(placed_parts(threaded~)))
    let calc = @calc.Calc::new(book.workbook, today=0)
    let done = []
    for _ in 0..<(1 + next(5)) {
      let at = next(9)
      let count = 1 + next(3)
      let e : @core.LineEdit = match next(4) {
        0 => Insert(axis=Rows, at~, count~, across=Whole)
        1 => Delete(axis=Rows, at~, count~, across=Whole)
        2 => Insert(axis=Cols, at~, count~, across=Whole)
        _ => Delete(axis=Cols, at~, count~, across=Whole)
      }
      let ok = (Ok(book.check_line_edit("S", e)) catch { _ => Err(()) })
        is Ok(_)
      if ok && calc.edit_lines("S", e) is Ok(_) {
        applied += 1
        done.push("\{e.axis() == Rows} \{at} \{count} \{e is Insert(..)}")
      } else {
        refused += 1
      }
    }
    let out = book.save()
    let reopened = @xlsx.Book::open(out)
    assert_eq(
      model_view(reopened.workbook),
      model_view(book.workbook),
      msg="seed=\{seed} \{done.join(" ")}",
    )
    // 読む図のアンカー（記録した編集を当てた今の番地）は、保存した部品のアンカーと同じ
    assert_eq(
      book.drawing("S"),
      reopened.drawing("S"),
      msg="seed=\{seed} \{done.join(" ")}",
    )
    // メモは、comment の ref、VML の行と列、スレッドのコメントの ref が同じセルを指す（消えたら 3 つとも消える）
    let parts = unzip(out)
    let comments = parts.get("xl/comments1.xml").unwrap()
    let vml = parts.get("xl/drawings/vmlDrawing1.vml").unwrap()
    let thread = parts.get("xl/threadedComments/threadedComment1.xml").unwrap()
    let refs = (text : String) => {
      text
      .split("ref=\"")
      .drop(1)
      .map(p => p.split("\"").next().unwrap().to_owned())
      .collect()
    }
    let vml_refs = numbers_after(vml, "<x:Row>").mapi((i, r) => {
      @core.CellRef::{ row: r, col: numbers_after(vml, "<x:Column>")[i], }.to_a1()
    })
    assert_eq(refs(comments), vml_refs, msg="seed=\{seed} \{done.join(" ")}")
    assert_eq(refs(thread), vml_refs, msg="seed=\{seed} \{done.join(" ")}")
  }
  // 断られた編集ばかりで、保存を確かめていないことにならないよう
  assert_true(
    applied >= 40 && refused >= 5,
    msg="applied=\{applied} refused=\{refused}",
  )
}

///|
test "集計の行のある表で集計の位置に挿入すると、表と中の autoFilter が伸びる。表が 2 つでも、それぞれを書く" {
  let ns_main = "xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\""
  let table = "<table \{ns_main} id=\"1\" name=\"Sales\" displayName=\"Sales\" ref=\"A2:B6\" totalsRowCount=\"1\"><autoFilter ref=\"A2:B5\"/><tableColumns count=\"2\"><tableColumn id=\"1\" name=\"a\"/><tableColumn id=\"2\" name=\"b\"/></tableColumns></table>"
  let second = "<table \{ns_main} id=\"2\" name=\"Costs\" displayName=\"Costs\" ref=\"D8:E9\"><tableColumns count=\"2\"><tableColumn id=\"1\" name=\"c\"/><tableColumn id=\"2\" name=\"d\"/></tableColumns></table>"
  let parts = placed_parts(
    table~,
    sheet_after="<legacyDrawing r:id=\"rId2\"/><tableParts count=\"2\"><tablePart r:id=\"rId3\"/><tablePart r:id=\"rId9\"/></tableParts>",
  )
  let parts = @testbook.with_part(
    parts,
    "xl/worksheets/_rels/sheet1.xml.rels",
    Some(
      part_of(parts, "xl/worksheets/_rels/sheet1.xml.rels").replace(
        old="</Relationships>",
        new="<Relationship Id=\"rId9\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/table\" Target=\"../tables/table2.xml\"/></Relationships>",
      ),
    ),
  )
  let parts = @testbook.with_part(parts, "xl/tables/table2.xml", Some(second))
  let out = placed_edited(parts, [rows_insert(5, 1)]).unwrap()
  assert_true(
    out
    .get("xl/tables/table1.xml")
    .unwrap()
    .contains("ref=\"A2:B7\" totalsRowCount=\"1\"><autoFilter ref=\"A2:B6\"/>"),
  )
  assert_true(
    out.get("xl/tables/table2.xml").unwrap().contains("ref=\"D9:E10\""),
  )
}

///|
test "comments の部品の無いメモは、VML の箱だけを動かし、移動の重なりも箱のセルで決める" {
  let parts = placed_parts(sheet_after="<legacyDrawing r:id=\"rId2\"/>")
  let parts = @testbook.with_part(
    parts,
    "xl/worksheets/_rels/sheet1.xml.rels",
    Some(
      part_of(parts, "xl/worksheets/_rels/sheet1.xml.rels").replace(
        old="<Relationship Id=\"rId4\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments\" Target=\"../comments1.xml\"/>",
        new="",
      ),
    ),
  )
  let out = placed_edited(parts, [rows_insert(0, 1)]).unwrap()
  assert_true(
    out.get("xl/drawings/vmlDrawing1.vml").unwrap().contains("<x:Row>3</x:Row>"),
  )
  let book = @xlsx.Book::open(@testbook.build(parts))
  let refused = (Ok(book.check_move(range_move("S", "C3", "S", "J1"))) catch {
      @xlsx.XlsxError(_) => Err(())
    })
    is Err(_)
  assert_true(refused)
}

///|
test "line_delete_loses は、消す行か列に掛かる表、メモ、図を日本語の理由で返す" {
  let book = @xlsx.Book::open(@testbook.build(placed_parts()))
  // (編集, 理由)。表 A2:B5、メモ C3、図 E2:G5 と A7
  let cases : Array[(@core.LineEdit, String?)] = [
    (
      rows_delete(2, 1),
      Some("消す行に表（xl/tables/table1.xml）が掛かる"),
    ),
    (
      Delete(axis=Cols, at=2, count=1, across=Whole),
      Some("消す列に C3 のメモがある"),
    ),
    (
      Delete(axis=Cols, at=5, count=1, across=Whole),
      Some("消す列に図（E2:G5）が掛かる"),
    ),
    (rows_delete(9, 1), None),
  ]
  for i, c in cases {
    assert_eq(book.line_delete_loses("S", c.0), c.1, msg="case \{i}")
  }
}
