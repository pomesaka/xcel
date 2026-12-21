///|
/// sheetViews（views。空なら書かない）を持つシートを開き、固定を替えて保存する。部品の sheetViews の文字（無ければ ""）と、
/// 読み直した固定を返す。
fn freeze_saved(
  views : String,
  freeze : @core.Freeze?,
) -> (String, @core.Freeze?) raise {
  let parts = @testbook.with_part(
    @testbook.minimal_parts(),
    "xl/worksheets/sheet1.xml",
    Some(
      "<?xml version=\"1.0\"?><worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><dimension ref=\"A1\"/>\{views}<sheetData><row r=\"1\"><c r=\"A1\"><v>1</v></c></row></sheetData></worksheet>",
    ),
  )
  let book = open_parts(parts)
  first_sheet(book).set_freeze(freeze).unwrap()
  let out = book.save()
  let xml = unzip(out).get("xl/worksheets/sheet1.xml").unwrap()
  let got = match (xml.find("<sheetViews"), xml.find("</sheetViews>")) {
    (Some(i), Some(j)) => xml[i:j + "</sheetViews>".length()].to_owned()
    _ => ""
  }
  (got, first_sheet(@xlsx.Book::open(out)).freeze())
}

///|
test "固定を保存する。pane と activePane の selection を Excel の形で書き、外すと消し、読み直すと同じ固定" {
  let rows4 : @core.Freeze = { rows: 4, cols: 0, }
  let cols2 : @core.Freeze = { rows: 0, cols: 2, }
  let both : @core.Freeze = { rows: 1, cols: 1, }
  // (名前, 元の sheetViews, 書く固定, 保存した sheetViews)
  let cases : Array[(String, String, @core.Freeze?, String)] = [
    (
      "sheetViews の無いシートに行だけ",
      "",
      Some(rows4),
      "<sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"4\" topLeftCell=\"A5\" activePane=\"bottomLeft\" state=\"frozen\"/><selection pane=\"bottomLeft\" activeCell=\"A5\" sqref=\"A5\"/></sheetView></sheetViews>",
    ),
    (
      "pane の無い sheetView に列だけ。左上の枠の selection は残し、スクロールの位置は消す",
      "<sheetViews><sheetView tabSelected=\"1\" topLeftCell=\"A30\" workbookViewId=\"0\"><selection activeCell=\"B3\" sqref=\"B3\"/></sheetView></sheetViews>",
      Some(cols2),
      "<sheetViews><sheetView tabSelected=\"1\" workbookViewId=\"0\"><pane xSplit=\"2\" topLeftCell=\"C1\" activePane=\"topRight\" state=\"frozen\"/><selection pane=\"topRight\" activeCell=\"C1\" sqref=\"C1\"/><selection activeCell=\"B3\" sqref=\"B3\"/></sheetView></sheetViews>",
    ),
    (
      "行の固定を両方に替える。前の枠の selection は消す",
      "<sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"4\" topLeftCell=\"A5\" activePane=\"bottomLeft\" state=\"frozen\"/><selection pane=\"bottomLeft\" activeCell=\"A7\" sqref=\"A7\"/></sheetView></sheetViews>",
      Some(both),
      "<sheetViews><sheetView workbookViewId=\"0\"><pane xSplit=\"1\" ySplit=\"1\" topLeftCell=\"B2\" activePane=\"bottomRight\" state=\"frozen\"/><selection pane=\"bottomRight\" activeCell=\"B2\" sqref=\"B2\"/></sheetView></sheetViews>",
    ),
    (
      "外す。pane と pane のある selection を消し、左上の枠の selection は残す",
      "<sheetViews><sheetView workbookViewId=\"0\"><pane xSplit=\"1\" ySplit=\"1\" topLeftCell=\"B2\" activePane=\"bottomRight\" state=\"frozen\"/><selection pane=\"topRight\"/><selection pane=\"bottomLeft\"/><selection pane=\"bottomRight\" activeCell=\"C3\" sqref=\"C3\"/></sheetView></sheetViews>",
      None,
      "<sheetViews><sheetView workbookViewId=\"0\"></sheetView></sheetViews>",
    ),
    (
      "分割を固定で置き換える",
      "<sheetViews><sheetView workbookViewId=\"0\"><pane xSplit=\"2000\" ySplit=\"600\" topLeftCell=\"C3\" activePane=\"bottomRight\"/><selection pane=\"bottomRight\" activeCell=\"C3\" sqref=\"C3\"/></sheetView></sheetViews>",
      Some(rows4),
      "<sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"4\" topLeftCell=\"A5\" activePane=\"bottomLeft\" state=\"frozen\"/><selection pane=\"bottomLeft\" activeCell=\"A5\" sqref=\"A5\"/></sheetView></sheetViews>",
    ),
    (
      "分割のシートで外しても、固定は前から無いので分割を残す",
      "<sheetViews><sheetView workbookViewId=\"0\"><pane xSplit=\"2000\" ySplit=\"600\" topLeftCell=\"C3\" activePane=\"bottomRight\"/></sheetView></sheetViews>",
      None,
      "<sheetViews><sheetView workbookViewId=\"0\"><pane xSplit=\"2000\" ySplit=\"600\" topLeftCell=\"C3\" activePane=\"bottomRight\"/></sheetView></sheetViews>",
    ),
    (
      "27 列目から動く固定は AA1 を左上にする",
      "",
      Some({ rows: 0, cols: 26, }),
      "<sheetViews><sheetView workbookViewId=\"0\"><pane xSplit=\"26\" topLeftCell=\"AA1\" activePane=\"topRight\" state=\"frozen\"/><selection pane=\"topRight\" activeCell=\"AA1\" sqref=\"AA1\"/></sheetView></sheetViews>",
    ),
    (
      "sheetView が 2 つなら、読む 1 つめだけを替え、2 つめは残す",
      "<sheetViews><sheetView workbookViewId=\"0\"/><sheetView workbookViewId=\"1\"><pane ySplit=\"9\" topLeftCell=\"A10\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews>",
      Some(rows4),
      "<sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"4\" topLeftCell=\"A5\" activePane=\"bottomLeft\" state=\"frozen\"/><selection pane=\"bottomLeft\" activeCell=\"A5\" sqref=\"A5\"/></sheetView><sheetView workbookViewId=\"1\"><pane ySplit=\"9\" topLeftCell=\"A10\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews>",
    ),
  ]
  for c in cases {
    let (xml, reread) = freeze_saved(c.1, c.2)
    assert_eq(xml, c.3, msg=c.0)
    assert_eq(reread, c.2, msg=c.0)
  }
}

///|
test "sheetViews の無いシートに固定を書くと、sheetPr と dimension の後ろ、sheetFormatPr の前に入れる" {
  let parts = @testbook.with_part(
    @testbook.minimal_parts(),
    "xl/worksheets/sheet1.xml",
    Some(
      "<?xml version=\"1.0\"?><worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><sheetPr/><dimension ref=\"A1\"/><sheetFormatPr defaultRowHeight=\"15\"/><sheetData/></worksheet>",
    ),
  )
  let book = open_parts(parts)
  first_sheet(book).set_freeze(Some({ rows: 1, cols: 0, })).unwrap()
  let xml = unzip(book.save()).get("xl/worksheets/sheet1.xml").unwrap()
  let at = (s : String) => xml.find(s).unwrap()
  assert_true(at("<dimension") < at("<sheetViews>"))
  assert_true(at("</sheetViews>") < at("<sheetFormatPr"))
}

///|
test "開いたときの固定を替えるか外した後に、元の固定の列を全部消しても、保存して読み直すと今の固定" {
  // (名前, 置く固定, 列を消した後の固定)
  let cases : Array[(String, @core.Freeze?, @core.Freeze?)] = [
    (
      "2 列から 4 列に替えて",
      Some({ rows: 0, cols: 4, }),
      Some({ rows: 0, cols: 2, }),
    ),
    ("外して", None, None),
  ]
  for c in cases {
    let book = @xlsx.Book::open(@testbook.build(cols_parts()))
    let calc = @calc.Calc::new(book.workbook, today=0)
    let s = book.workbook.sheet("S").unwrap()
    s.set_freeze(c.1).unwrap()
    let edit : @core.LineEdit = Delete(axis=Cols, at=0, count=2, across=Whole)
    book.check_line_edit("S", edit)
    calc.edit_lines("S", edit).unwrap() |> ignore
    assert_eq(s.freeze(), c.2, msg=c.0)
    let reread = @xlsx.Book::open(book.save()).workbook.sheet("S").unwrap()
    assert_eq(reread.freeze(), c.2, msg=c.0)
  }
}

///|
test "set_freeze の後に固定した行か列を全部消す編集は断らず、固定を減らすか外し、保存して読み直すと同じ固定" {
  // (名前, 置く固定, 消す編集, 消した後の固定)
  let cases : Array[(String, @core.Freeze?, @core.LineEdit, @core.Freeze?)] = [
    (
      "開いたときの 2 列を全部消す",
      None,
      Delete(axis=Cols, at=0, count=2, across=Whole),
      None,
    ),
    (
      "2 行 2 列の行だけを全部消す",
      Some({ rows: 2, cols: 2, }),
      Delete(axis=Rows, at=0, count=2, across=Whole),
      Some({ rows: 0, cols: 2, }),
    ),
    (
      "3 列のうち 2 列を消す",
      Some({ rows: 0, cols: 3, }),
      Delete(axis=Cols, at=0, count=2, across=Whole),
      Some({ rows: 0, cols: 1, }),
    ),
  ]
  for c in cases {
    let book = @xlsx.Book::open(@testbook.build(cols_parts()))
    let calc = @calc.Calc::new(book.workbook, today=0)
    let s = book.workbook.sheet("S").unwrap()
    if c.1 is Some(_) {
      s.set_freeze(c.1).unwrap()
    }
    book.check_line_edit("S", c.2)
    calc.edit_lines("S", c.2).unwrap() |> ignore
    assert_eq(s.freeze(), c.3, msg=c.0)
    let reread = @xlsx.Book::open(book.save()).workbook.sheet("S").unwrap()
    assert_eq(reread.freeze(), c.3, msg=c.0)
  }
}

///|
/// 開いたときに 2 行 1 列を固定したブック。1〜4 行目に値を持つ。
fn frozen_book() -> @xlsx.Book raise {
  @xlsx.Book::open(
    @testbook.build(
      @testbook.with_part(
        @testbook.minimal_parts(),
        "xl/worksheets/sheet1.xml",
        Some(
          "<?xml version=\"1.0\"?><worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><dimension ref=\"A1:B4\"/><sheetViews><sheetView workbookViewId=\"0\"><pane xSplit=\"1\" ySplit=\"2\" topLeftCell=\"B3\" activePane=\"bottomRight\" state=\"frozen\"/><selection pane=\"bottomRight\" activeCell=\"B3\" sqref=\"B3\"/></sheetView></sheetViews><sheetData><row r=\"1\"><c r=\"A1\"><v>1</v></c></row><row r=\"2\"><c r=\"A2\"><v>2</v></c></row><row r=\"3\"><c r=\"A3\"><v>3</v></c></row><row r=\"4\"><c r=\"B4\"><v>4</v></c></row></sheetData></worksheet>",
        ),
      ),
    ),
  )
}

///|
test "開いたときの 2 行 1 列の固定の行を全部消すと、保存は列の固定だけを書き、元に戻して保存すると元の固定" {
  let book = frozen_book()
  let calc = @calc.Calc::new(book.workbook, today=0)
  let s = first_sheet(book)
  let name = s.name()
  let edit : @core.LineEdit = Delete(axis=Rows, at=0, count=2, across=Whole)
  book.check_line_edit(name, edit)
  let (_, deleted) = calc.edit_lines(name, edit).unwrap()
  let reread = (b : @xlsx.Book) => {
    first_sheet(@xlsx.Book::open(b.save())).freeze()
  }
  assert_eq(s.freeze(), Some({ rows: 0, cols: 1, }))
  assert_eq(reread(book), Some({ rows: 0, cols: 1, }))
  calc.undo_delete(deleted.unwrap()).unwrap() |> ignore
  assert_eq(s.freeze(), Some({ rows: 2, cols: 1, }))
  assert_eq(reread(book), Some({ rows: 2, cols: 1, }))
}
