///|
fn sheet_edit(book : @xlsx.Book, edit : @core.SheetEdit) -> Unit {
  book.workbook
  .setup_writer()
  .apply_sheet_edit(
    edit,
    @formula.sheet_edit_rewrite(
      edit,
      sheets=book.workbook.sheets().map(s => s.name()),
    ),
  )
  .unwrap()
  |> ignore
}

///|
fn workbook_xml(out : Bytes) -> String raise {
  unzip(out).get("xl/workbook.xml").unwrap()
}

///|
test "シートの名前を変えて保存すると、<sheet> の name、式、名前の定義、条件付き書式と入力規則の式を書き直す" {
  // cols_parts: S と T。T!A1 は S!C1+1、名前 top は S!$C$1
  let parts = cols_parts()
  let book = @xlsx.Book::open(@testbook.build(parts))
  sheet_edit(book, Rename(from="S", to="My S"))
  let out = book.save()
  let wb = workbook_xml(out)
  assert_true(
    wb.contains("<sheet name=\"My S\" sheetId=\"1\" r:id=\"rId1\"/>"),
    msg=wb,
  )
  assert_true(
    wb.contains("<definedName name=\"top\">'My S'!$C$1</definedName>"),
    msg=wb,
  )
  let t = unzip(out).get("xl/worksheets/sheet2.xml").unwrap()
  assert_true(t.contains("<f>'My S'!C1+1</f>"), msg=t)
  // S の部品はセルの外を含めて元のまま（自分を名前で指す式が無い）
  assert_eq(
    unzip(out).get("xl/worksheets/sheet1.xml"),
    unzip(@testbook.build(parts)).get("xl/worksheets/sheet1.xml"),
  )
  let reopened = @xlsx.Book::open(out).workbook
  assert_eq(model_view(reopened), model_view(book.workbook))
  assert_eq(reopened.sheets().map(s => s.name()), ["My S", "T"])
}

///|
/// XML の実体参照になる文字（& < > "）、式で引用符が要る文字（' と空白）、日本語の名前のシートを、名前で引き、
/// 式と名前の定義で指し、保存して開き直しても同じ名前で指せる。
test "XML や式で特別な文字を含むシートの名前を、保存の前後とも同じ名前で引き、式と名前で指せる" {
  // (名前, T!A1 の式のファイルの綴り)
  let cases : Array[(String, String)] = [
    ("A&B", "<f>'A&amp;B'!C1+1</f>"),
    ("x<y>", "<f>'x&lt;y&gt;'!C1+1</f>"),
    ("it's", "<f>'it''s'!C1+1</f>"),
    ("a b", "<f>'a b'!C1+1</f>"),
    ("日本語", "<f>'日本語'!C1+1</f>"),
    ("q\"t", "<f>'q\"t'!C1+1</f>"),
    ("&amp;", "<f>'&amp;amp;'!C1+1</f>"),
  ]
  for c in cases {
    let (name, f) = c
    // cols_parts: S と T。T!A1 は S!C1+1、名前 top は S!$C$1
    let book = @xlsx.Book::open(@testbook.build(cols_parts()))
    sheet_edit(book, Rename(from="S", to=name))
    let out = book.save()
    let t = unzip(out).get("xl/worksheets/sheet2.xml").unwrap()
    assert_true(t.contains(f), msg="\{name}: \{t}")
    let wb = @xlsx.Book::open(out).workbook
    assert_eq(wb.sheets().map(s => s.name()), [name, "T"], msg=name)
    let s = wb.sheet(name).unwrap()
    wb
    .setup_writer()
    .set(s, @core.CellRef::parse("C1").unwrap(), @core.Cell::new(Number(10.0)))
    |> ignore
    let calc = @calc.Calc::new(wb, today=46000)
    calc.recalc_all() |> ignore
    let a1 = @core.CellRef::parse("A1").unwrap()
    assert_eq(
      wb.sheet("T").unwrap().get(a1).unwrap().value,
      Number(11.0),
      msg=name,
    )
    // 名前の定義と、新しく打った式も同じ名前で指す
    let quoted = "'" + name.replace_all(old="'", new="''") + "'"
    let ev = calc.validation_evaluator("T")
    assert_eq((ev.eval)("top*2", a1, a1), Ok(Number(20.0)), msg=name)
    assert_eq((ev.eval)(quoted + "!C1*3", a1, a1), Ok(Number(30.0)), msg=name)
  }
}

///|
test "シートを消して保存すると、<sheet>、部品、関係、項目を外し、指す式は #REF! にする" {
  let parts = cols_parts()
  let book = @xlsx.Book::open(@testbook.build(parts))
  sheet_edit(book, Delete(name="S"))
  let out = book.save()
  let files = unzip(out)
  assert_eq(files.get("xl/worksheets/sheet1.xml"), None)
  let wb = workbook_xml(out)
  assert_true(!wb.contains("name=\"S\""), msg=wb)
  assert_true(
    wb.contains("<definedName name=\"top\">#REF!</definedName>"),
    msg=wb,
  )
  let rels = files.get("xl/_rels/workbook.xml.rels").unwrap()
  assert_true(!rels.contains("sheet1.xml"), msg=rels)
  let types = files.get("[Content_Types].xml").unwrap()
  assert_true(!types.contains("sheet1.xml"), msg=types)
  let t = files.get("xl/worksheets/sheet2.xml").unwrap()
  assert_true(t.contains("<f>#REF!+1</f>"), msg=t)
  let reopened = @xlsx.Book::open(out).workbook
  assert_eq(reopened.sheets().map(s => s.name()), ["T"])
  assert_eq(model_view(reopened), model_view(book.workbook))
}

///|
test "シートを足して保存すると、空の部品と項目を作り、書いたセルも保存する" {
  let parts = cols_parts()
  let book = @xlsx.Book::open(@testbook.build(parts))
  sheet_edit(book, Add(name="New"))
  let s = book.workbook.sheet("New").unwrap()
  book.workbook
  .setup_writer()
  .set(s, @core.CellRef::parse("B2").unwrap(), @core.Cell::new(Number(7.0)))
  |> ignore
  book.workbook
  .setup_writer()
  .add_merge(s, @core.Range::parse("C3:D3").unwrap())
  .unwrap()
  let out = book.save()
  let files = unzip(out)
  let wb = workbook_xml(out)
  assert_true(
    wb.contains("<sheet name=\"New\" sheetId=\"3\" r:id=\"rId"),
    msg=wb,
  )
  assert_true(files.get("xl/worksheets/sheet3.xml") is Some(_))
  let types = files.get("[Content_Types].xml").unwrap()
  assert_true(types.contains("/xl/worksheets/sheet3.xml"), msg=types)
  let reopened = @xlsx.Book::open(out).workbook
  assert_eq(reopened.sheets().map(s => s.name()), ["S", "T", "New"])
  assert_eq(model_view(reopened), model_view(book.workbook))
  // 開き直したブックを何も変えずに保存すると同じバイト列
  assert_eq(@xlsx.Book::open(out).save(), out)
}

///|
test "行の編集とシートの編集を混ぜて保存しても、読み直すと今のモデルと同じ" {
  // (名前, 編集の並び)
  let cases : Array[
    (String, Array[(@core.SheetEdit?, (String, @core.LineEdit)?)]),
  ] = [
    (
      "名前を変えてから、新しい名前で行を足す",
      [
        (Some(Rename(from="S", to="R")), None),
        (None, Some(("R", Insert(axis=Rows, at=0, count=2, across=Whole)))),
      ],
    ),
    (
      "行を足してから名前を変える",
      [
        (None, Some(("S", Insert(axis=Cols, at=1, count=1, across=Whole)))),
        (Some(Rename(from="S", to="R")), None),
        (None, Some(("T", Delete(axis=Rows, at=5, count=1, across=Whole)))),
      ],
    ),
    (
      "名前を入れ替える",
      [
        (Some(Rename(from="S", to="X")), None),
        (Some(Rename(from="T", to="S")), None),
        (None, Some(("S", Insert(axis=Rows, at=0, count=1, across=Whole)))),
        (Some(Rename(from="X", to="T")), None),
      ],
    ),
    (
      "足したシートに行を足し、元のシートを消す",
      [
        (Some(Add(name="N")), None),
        (None, Some(("N", Insert(axis=Rows, at=0, count=1, across=Whole)))),
        (None, Some(("S", Insert(axis=Rows, at=0, count=1, across=Whole)))),
        (Some(Delete(name="T")), None),
      ],
    ),
  ]
  for c in cases {
    let book = @xlsx.Book::open(@testbook.build(cols_parts()))
    // シートの編集も行の編集も、サーバーと同じく Calc::apply を通す
    let calc = @calc.Calc::new(book.workbook, today=0)
    for step in c.1 {
      match step {
        (Some(e), _) => calc.apply(Sheet(e)).unwrap() |> ignore
        (_, Some((name, e))) => calc.edit_lines(name, e).unwrap() |> ignore
        _ => ()
      }
    }
    let out = book.save()
    let reopened = @xlsx.Book::open(out).workbook
    assert_eq(
      reopened.sheets().map(s => s.name()),
      book.workbook.sheets().map(s => s.name()),
      msg=c.0,
    )
    assert_eq(model_view(reopened), model_view(book.workbook), msg=c.0)
    assert_eq(column_view(reopened), column_view(book.workbook), msg=c.0)
  }
}

///|
test "書き換えない部品が名前を変えたシートを指せば、保存で断る" {
  let parts = @testbook.with_part(
    cols_parts(),
    "xl/charts/chart1.xml",
    Some("<c:chartSpace><c:f>S!$A$1:$A$3</c:f></c:chartSpace>"),
  )
  let book = @xlsx.Book::open(@testbook.build(parts))
  sheet_edit(book, Rename(from="S", to="R"))
  let why = try {
    book.save() |> ignore
    ""
  } catch {
    e => "\{e}"
  }
  assert_true(why.contains("renamed or deleted"), msg=why)
  // T を指さないので、T の名前の変更は書ける
  let book = @xlsx.Book::open(@testbook.build(parts))
  sheet_edit(book, Rename(from="T", to="R"))
  book.save() |> ignore
}

///|
test "シートの編集を足して戻すと、元と同じバイト列" {
  let orig = @testbook.build(cols_parts())
  let book = @xlsx.Book::open(orig)
  sheet_edit(book, Rename(from="S", to="R"))
  sheet_edit(book, Rename(from="R", to="S"))
  assert_eq(book.save(), orig)
}

///|
test "アンカーの無い空の図だけを持つシートは消せ、図の部品と項目も外す。ほかの関係があれば断る" {
  // (名前, 図の部品の中身, 消せるか)
  let cases : Array[(String, String, Bool)] = [
    (
      "空の図", "<xdr:wsDr xmlns:xdr=\"http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing\"/>",
      true,
    ),
    (
      "図がある", "<xdr:wsDr xmlns:xdr=\"http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing\"><xdr:twoCellAnchor/></xdr:wsDr>",
      false,
    ),
  ]
  for c in cases {
    let parts = cols_parts(s_after="<drawing r:id=\"rId9\"/>")
    let parts = @testbook.with_part(
      parts,
      "xl/worksheets/_rels/sheet1.xml.rels",
      Some(
        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\r\n<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId9\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/drawing\" Target=\"../drawings/drawing1.xml\"/></Relationships>",
      ),
    )
    let parts = @testbook.with_part(
      parts,
      "xl/drawings/drawing1.xml",
      Some(c.1),
    )
    let types = part_of(parts, "[Content_Types].xml").replace(
      old="</Types>",
      new="<Override PartName=\"/xl/drawings/drawing1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.drawing+xml\"/></Types>",
    )
    let parts = @testbook.with_part(parts, "[Content_Types].xml", Some(types))
    let book = @xlsx.Book::open(@testbook.build(parts))
    sheet_edit(book, Delete(name="S"))
    match (Ok(book.save()) catch { e => Err(e) }) {
      Ok(out) => {
        assert_true(c.2, msg=c.0)
        let files = unzip(out)
        assert_eq(files.get("xl/drawings/drawing1.xml"), None, msg=c.0)
        assert_eq(
          files.get("xl/worksheets/_rels/sheet1.xml.rels"),
          None,
          msg=c.0,
        )
        assert_true(
          !files.get("[Content_Types].xml").unwrap().contains("drawing1.xml"),
          msg=c.0,
        )
      }
      Err(e) =>
        assert_true(
          !c.2 && "\{e}".contains("related parts"),
          msg=c.0 + ": \{e}",
        )
    }
  }
}

///|
test "名前を変えたシートを指すハイパーリンクの行き先を書き換える" {
  let book = @xlsx.Book::open(@testbook.build(cols_parts()))
  sheet_edit(book, Rename(from="T", to="Ret"))
  let s = unzip(book.save()).get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(s.contains("<hyperlink ref=\"B2\" location=\"Ret!A1\"/>"), msg=s)
}

///|
test "シートを消すと、そのシートだけの名前を外し、後ろのシートの localSheetId と activeTab を詰める" {
  // (名前, 名前の定義, 消した後の workbook.xml にあるはずの文字, 無いはずの文字)
  let cases : Array[(String, String, Array[String], Array[String])] = [
    (
      "シートだけの名前と、ブックの名前",
      "<definedNames><definedName name=\"a\" localSheetId=\"0\">S!$A$1</definedName>" +
      "<definedName name=\"b\" localSheetId=\"1\">T!$A$1</definedName>" +
      "<definedName name=\"top\">S!$C$1</definedName></definedNames>",
      [
        "<definedName name=\"b\" localSheetId=\"0\">T!$A$1</definedName>", "<definedName name=\"top\">#REF!</definedName>",
        "activeTab=\"0\"",
      ],
      ["name=\"a\""],
    ),
    (
      "名前が全部消える",
      "<definedNames><definedName name=\"a\" localSheetId=\"0\">S!$A$1</definedName></definedNames>",
      ["activeTab=\"0\""],
      ["definedNames"],
    ),
  ]
  for c in cases {
    let parts = @testbook.with_part(
      cols_parts(),
      "xl/workbook.xml",
      Some(
        @testbook.workbook_xml(
          "<bookViews><workbookView activeTab=\"1\"/></bookViews>" +
          "<sheets><sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/><sheet name=\"T\" sheetId=\"2\" r:id=\"rId2\"/></sheets>" +
          c.1,
        ),
      ),
    )
    let book = @xlsx.Book::open(@testbook.build(parts))
    sheet_edit(book, Delete(name="S"))
    let out = book.save()
    let wb = workbook_xml(out)
    for t in c.2 {
      assert_true(wb.contains(t), msg=c.0 + ": " + wb)
    }
    for t in c.3 {
      assert_true(!wb.contains(t), msg=c.0 + ": " + wb)
    }
    let reopened = @xlsx.Book::open(out).workbook
    assert_eq(
      reopened.defined_names().map(n => (n.name, n.local_sheet, n.formula)),
      book.workbook.defined_names().map(n => (n.name, n.local_sheet, n.formula)),
      msg=c.0,
    )
  }
}

///|
test "消したシートを指すハイパーリンクは、後で同じ名前を別のシートに付けても、その名前を変えても書き換えない" {
  // cols_parts の S!B2 のハイパーリンクは T!A1 を指す
  let cases : Array[Array[@core.SheetEdit]] = [
    [Add(name="U"), Delete(name="T"), Rename(from="U", to="T")],
    [Delete(name="T"), Add(name="T"), Rename(from="T", to="V")],
  ]
  for edits in cases {
    let book = @xlsx.Book::open(@testbook.build(cols_parts()))
    for e in edits {
      sheet_edit(book, e)
    }
    let s = unzip(book.save()).get("xl/worksheets/sheet1.xml").unwrap()
    assert_true(
      s.contains("<hyperlink ref=\"B2\" location=\"T!A1\"/>"),
      msg="\{edits.length()} \{edits[1] is Add(..)}\n\{s}",
    )
  }
}

///|
test "check_line_edit は、足したシートを通し、名前を変えたシートは開いたときの部品で確かめる" {
  let book = @xlsx.Book::open(@testbook.build(cols_parts()))
  sheet_edit(book, Add(name="New"))
  book.check_line_edit("New", Insert(axis=Rows, at=0, count=1, across=Whole))
  sheet_edit(book, Rename(from="T", to="R"))
  book.check_line_edit("R", Insert(axis=Rows, at=0, count=1, across=Whole))
  // 名前の変更の前の位置で部品を引くと、消したシートの後ろでずれる
  sheet_edit(book, Delete(name="S"))
  book.check_line_edit("R", Insert(axis=Cols, at=0, count=1, across=Whole))
}

///|
test "足して消しただけのシートは、元と同じバイト列で保存する" {
  let orig = @testbook.build(cols_parts())
  let book = @xlsx.Book::open(orig)
  sheet_edit(book, Add(name="X"))
  sheet_edit(book, Delete(name="X"))
  assert_eq(book.save(), orig)
}

///|
test "Book::active_sheet: workbook.xml の最初の workbookView の activeTab が指すシート" {
  // (名前, bookViews, 期待)
  let cases : Array[(String, String, String?)] = [
    (
      "2 番目のシート",
      "<bookViews><workbookView activeTab=\"1\"/></bookViews>",
      Some("T"),
    ),
    ("書かれていない", "<bookViews><workbookView/></bookViews>", None),
    ("bookViews が無い", "", None),
    (
      "シートの数の外",
      "<bookViews><workbookView activeTab=\"5\"/></bookViews>",
      None,
    ),
    (
      "数でない（開くのは止めない）",
      "<bookViews><workbookView activeTab=\"x\"/></bookViews>",
      None,
    ),
    (
      "2 つめの workbookView は見ない",
      "<bookViews><workbookView activeTab=\"0\"/><workbookView activeTab=\"1\"/></bookViews>",
      Some("S"),
    ),
  ]
  for c in cases {
    let parts = @testbook.with_part(
      cols_parts(),
      "xl/workbook.xml",
      Some(
        @testbook.workbook_xml(
          c.1 +
          "<sheets><sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/><sheet name=\"T\" sheetId=\"2\" r:id=\"rId2\"/></sheets>",
        ),
      ),
    )
    assert_eq(
      @xlsx.Book::open(@testbook.build(parts)).active_sheet(),
      c.2,
      msg=c.0,
    )
  }
}

///|
/// cols_parts の T!A1 を 3D 参照の式にし、3D 参照の名前 span を足したブック。
fn cube_parts() -> Array[(String, String)] {
  let parts = cols_parts()
  let parts = @testbook.with_part(
    parts,
    "xl/worksheets/sheet2.xml",
    Some(
      @testbook.sheet_xml(
        "<row r=\"1\"><c r=\"A1\"><f>SUM(S:T!C1)</f><v>3</v></c></row>",
      ),
    ),
  )
  @testbook.with_part(
    parts,
    "xl/workbook.xml",
    Some(
      @testbook.workbook_xml(
        "<sheets><sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/><sheet name=\"T\" sheetId=\"2\" r:id=\"rId2\"/></sheets>" +
        "<definedNames><definedName name=\"span\">S:T!$C$1</definedName></definedNames>",
      ),
    ),
  )
}

///|
/// 網羅は src/formula/ref3d_test.mbt に任せ、保存の当て直しがモデルと同じ決まりで書くことを、端の名前の変更と
/// 端の削除の 2 つで確かめる。
test "シートの名前を変えるか消して保存すると、式と名前の定義の 3D 参照を書き換える" {
  // (編集, T!A1 の式, 名前 span の式)
  let cases : Array[(@core.SheetEdit, String, String)] = [
    (Rename(from="S", to="My S"), "SUM('My S:T'!C1)", "'My S:T'!$C$1"),
    (Delete(name="S"), "SUM(T!C1)", "T!$C$1"),
  ]
  for c in cases {
    let book = @xlsx.Book::open(@testbook.build(cube_parts()))
    sheet_edit(book, c.0)
    let out = book.save()
    let t = unzip(out).get("xl/worksheets/sheet2.xml").unwrap()
    assert_true(t.contains("<f>\{c.1}</f>"), msg=t)
    let wb = workbook_xml(out)
    assert_true(
      wb.contains("<definedName name=\"span\">\{c.2}</definedName>"),
      msg=wb,
    )
    let reopened = @xlsx.Book::open(out).workbook
    assert_eq(model_view(reopened), model_view(book.workbook))
  }
}

///|
test "記録の無いシートの追加（編集を通さずに足したシート）は、保存で断る" {
  let book = @xlsx.Book::open(@testbook.build(cols_parts()))
  book.workbook.add_sheet(@core.SheetDraft::new("Added")).unwrap() |> ignore
  match (Ok(book.save()) catch { e => Err(e) }) {
    Ok(_) => fail("保存できてしまった")
    Err(e) => assert_true("\{e}".contains("sheets"), msg="\{e}")
  }
}

///|
/// 位置で指す属性を持つ 2 枚のブック（S、T）。a は S だけ、b は T だけの名前。activeTab と firstSheet は T（1）。
fn move_parts() -> Array[(String, String)] {
  @testbook.with_part(
    cols_parts(),
    "xl/workbook.xml",
    Some(
      @testbook.workbook_xml(
        "<bookViews><workbookView firstSheet=\"1\" activeTab=\"1\"/></bookViews>" +
        "<sheets><sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/><sheet name=\"T\" sheetId=\"2\" r:id=\"rId2\"/></sheets>" +
        "<definedNames><definedName name=\"a\" localSheetId=\"0\">S!$A$1</definedName>" +
        "<definedName name=\"b\" localSheetId=\"1\">T!$A$1</definedName></definedNames>",
      ),
    ),
  )
}

///|
test "シートを並べ替えて保存すると、<sheet> を今の並びで書き、localSheetId、activeTab、firstSheet を同じシートに付け替える" {
  // (名前, 編集, workbook.xml にあるはずの文字の並び（この順に現れる）)
  let cases : Array[(String, Array[@core.SheetEdit], Array[String])] = [
    (
      "T を先頭へ",
      [Move(name="T", from=1, to=0)],
      [
        "firstSheet=\"0\" activeTab=\"0\"", "<sheet name=\"T\" sheetId=\"2\" r:id=\"rId2\"/><sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/>",
        "<definedName name=\"a\" localSheetId=\"1\">S!$A$1</definedName>", "<definedName name=\"b\" localSheetId=\"0\">T!$A$1</definedName>",
      ],
    ),
    (
      "足したシートを先頭へ",
      [Add(name="N"), Move(name="N", from=2, to=0)],
      [
        "firstSheet=\"2\" activeTab=\"2\"", "<sheet name=\"N\"", "<sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/><sheet name=\"T\" sheetId=\"2\" r:id=\"rId2\"/>",
        "<definedName name=\"a\" localSheetId=\"1\">", "<definedName name=\"b\" localSheetId=\"2\">",
      ],
    ),
    (
      "並べ替えた後に名前を変えて消す",
      [Move(name="T", from=1, to=0), Rename(from="T", to="R"), Delete(name="S")],
      [
        "activeTab=\"0\"", "<sheet name=\"R\" sheetId=\"2\" r:id=\"rId2\"/></sheets>",
        "<definedName name=\"b\" localSheetId=\"0\">R!$A$1</definedName>",
      ],
    ),
  ]
  for c in cases {
    let (what, edits, wants) = c
    let book = @xlsx.Book::open(@testbook.build(move_parts()))
    for e in edits {
      sheet_edit(book, e)
    }
    let out = book.save()
    let wb = workbook_xml(out)
    let mut at = 0
    for t in wants {
      guard wb.find(t) is Some(i) else {
        fail("\{what}: \{t} が無い: \{wb}")
      }
      assert_true(i >= at, msg="\{what}: \{t} の順: \{wb}")
      at = i
    }
    let reopened = @xlsx.Book::open(out).workbook
    assert_eq(
      reopened.sheets().map(s => s.name()),
      book.workbook.sheets().map(s => s.name()),
      msg=what,
    )
    assert_eq(
      reopened.defined_names().map(n => (n.name, n.local_sheet)),
      book.workbook.defined_names().map(n => (n.name, n.local_sheet)),
      msg=what,
    )
  }
}

///|
test "シートを並べ替えて元の並びに戻すと、元と同じバイト列" {
  let orig = @testbook.build(move_parts())
  let book = @xlsx.Book::open(orig)
  sheet_edit(book, Move(name="T", from=1, to=0))
  sheet_edit(book, Move(name="T", from=0, to=1))
  assert_eq(book.save(), orig)
}

///|
test "3D 参照の端をもう一方の端の向こうへ並べ替えて保存すると、式の端を書き換える" {
  let parts = @testbook.with_part(
    cols_parts(),
    "xl/workbook.xml",
    Some(
      @testbook.workbook_xml(
        "<sheets><sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/><sheet name=\"T\" sheetId=\"2\" r:id=\"rId2\"/></sheets>" +
        "<definedNames><definedName name=\"cube\">S:T!$A$1</definedName></definedNames>",
      ),
    ),
  )
  let book = @xlsx.Book::open(@testbook.build(parts))
  sheet_edit(book, Move(name="S", from=0, to=1))
  let wb = workbook_xml(book.save())
  // 隣り合う 2 枚の端を入れ替えると 1 枚のふつうの参照（未確認）
  assert_true(
    wb.contains("<definedName name=\"cube\">T!$A$1</definedName>"),
    msg=wb,
  )
}

///|
test "drawing: シートの名前を変えた後は今の名前で図を読み、足したシートと並べ替えの後も取り違えない" {
  let anchor = "<xdr:twoCellAnchor><xdr:from><xdr:col>1</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>1</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:from><xdr:to><xdr:col>2</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>2</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:to><xdr:sp><xdr:nvSpPr><xdr:cNvPr id=\"2\" name=\"a\"/><xdr:cNvSpPr/></xdr:nvSpPr><xdr:spPr/></xdr:sp><xdr:clientData/></xdr:twoCellAnchor>"
  let parts = drawing_parts(anchor)
  // (名前, 編集, 図を読むシートの名前, 図があるか)
  let cases : Array[(String, Array[@core.SheetEdit], String, Bool)] = [
    (
      "名前を変えた後の今の名前",
      [Rename(from="S", to="T")],
      "T",
      true,
    ),
    (
      "名前を変えた後の前の名前",
      [Rename(from="S", to="T")],
      "S",
      false,
    ),
    (
      "前の名前で足したシート",
      [Rename(from="S", to="T"), Add(name="S")],
      "S",
      false,
    ),
    (
      "足して先頭へ並べ替えた後の元のシート",
      [Add(name="N"), Move(name="N", from=1, to=0)],
      "S",
      true,
    ),
    (
      "足して先頭へ並べ替えた後の足したシート",
      [Add(name="N"), Move(name="N", from=1, to=0)],
      "N",
      false,
    ),
  ]
  for c in cases {
    let book = open_parts(parts)
    for e in c.1 {
      sheet_edit(book, e)
    }
    assert_eq(book.drawing(c.2) is Some(_), c.3, msg=c.0)
  }
}
