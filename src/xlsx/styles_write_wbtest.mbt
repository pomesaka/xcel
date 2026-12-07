///|
fn styled_book() -> Book raise {
  let styles = "<numFmts count=\"1\"><numFmt numFmtId=\"164\" formatCode=\"0.000\"/></numFmts>" +
    "<fonts count=\"1\"><font><sz val=\"11\"/></font></fonts>" +
    "<fills count=\"1\"><fill><patternFill patternType=\"none\"/></fill></fills>" +
    "<borders count=\"1\"><border><left style=\"thin\"/></border></borders>" +
    "<cellXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellXfs>" +
    "<dxfs count=\"1\"><dxf><font><b/></font></dxf></dxfs>"
  Book::open(@testbook.build(@testbook.minimal_parts(styles~)))
}

///|
test "styles_appended: 後ろに足しただけなら、欄ごとに足した数" {
  let cases : Array[(String, (Book) -> Unit, Array[Int32], Bool)] = [
    ("無し", _ => (), [0, 0, 0, 0, 0, 0], true),
    (
      "cellXfs",
      b => {
        let s = b.workbook.styles
        s.cell_formats.push(s.cell_formats[0])
      },
      [1, 0, 0, 0, 0, 0],
      false,
    ),
    (
      "fonts",
      b => {
        let s = b.workbook.styles
        s.fonts.push({ ..s.fonts[0], bold: true, })
      },
      [0, 1, 0, 0, 0, 0],
      false,
    ),
    (
      "fills",
      b => b.workbook.styles.fills.push(Other("gray125")),
      [0, 0, 1, 0, 0, 0],
      false,
    ),
    (
      "borders",
      b => {
        let s = b.workbook.styles
        s.borders.push({ ..s.borders[0], left: None, })
      },
      [0, 0, 0, 1, 0, 0],
      false,
    ),
    (
      "dxfs",
      b => {
        let s = b.workbook.styles
        s.dxfs.push({ ..s.dxfs[0], italic: Some(true), })
      },
      [0, 0, 0, 0, 1, 0],
      false,
    ),
    (
      // 2 つの欄に同時に足すと、欄ごとに数える
      "fonts と cellXfs",
      b => {
        let s = b.workbook.styles
        s.fonts.push({ ..s.fonts[0], bold: true, })
        s.cell_formats.push({ ..s.cell_formats[0], font_id: 1, })
      },
      [1, 1, 0, 0, 0, 0],
      false,
    ),
    (
      "numFmts",
      b => b.workbook.styles.set_num_fmt(165, "0.0000"),
      [0, 0, 0, 0, 0, 1],
      false,
    ),
  ]
  for c in cases {
    let book = styled_book()
    (c.1)(book)
    let a = styles_appended(book.parts, book.workbook.styles).unwrap()
    assert_eq(
      [a.xfs, a.fonts, a.fills, a.borders, a.dxfs, a.num_fmts.length()],
      c.2,
      msg=c.0,
    )
    assert_eq(a.is_empty(), c.3, msg=c.0)
  }
}

///|
test "styles_appended: 元の項目が 1 つ変わるか、表示の形式が 1 つ消えれば断る" {
  let cases : Array[(String, (Book) -> Unit, String)] = [
    (
      "cellXfs",
      b => {
        let s = b.workbook.styles
        s.cell_formats[0] = { ..s.cell_formats[0], font_id: 5, }
      },
      "changing existing cell formats is not supported",
    ),
    (
      "fonts",
      b => {
        let s = b.workbook.styles
        s.fonts[0] = { ..s.fonts[0], italic: true, }
      },
      "changing existing fonts is not supported",
    ),
    (
      "fills",
      b => b.workbook.styles.fills[0] = Other("gray125"),
      "changing existing fills is not supported",
    ),
    (
      "borders",
      b => {
        let s = b.workbook.styles
        s.borders[0] = { ..s.borders[0], left: None, }
      },
      "changing existing borders is not supported",
    ),
    (
      "dxfs",
      b => {
        let s = b.workbook.styles
        s.dxfs[0] = { ..s.dxfs[0], italic: Some(true), }
      },
      "changing existing conditional formats (dxf) is not supported",
    ),
    (
      // 開いたときの部品にあって、モデルに無い表示の形式
      "numFmts",
      b => b.parts.num_fmts.push((165, "0.0000")),
      "changing existing number formats is not supported",
    ),
  ]
  for c in cases {
    let book = styled_book()
    (c.1)(book)
    assert_eq(
      styles_appended(book.parts, book.workbook.styles).map(_ => ()),
      Err(c.2),
      msg=c.0,
    )
  }
}

///|
test "保存の断る順: シートの表示の検査が、スタイルの表の検査より先" {
  let book = styled_book()
  let styles = book.workbook.styles
  styles.fonts[0] = { ..styles.fonts[0], italic: true, }
  book.workbook.sheets()[0].set_visibility(Hidden)
  let message = try book.save() |> ignore catch {
    XlsxError(message~, ..) => message
  } noraise {
    _ => "saved"
  }
  assert_eq(message, "hiding or showing sheets is not supported")
}
