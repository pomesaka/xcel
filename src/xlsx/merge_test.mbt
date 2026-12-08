///|
test "結合を足すか外して保存すると、<mergeCells> だけを書き直し、読み直すと今のモデルと同じ" {
  // (名前, 替え方, S の部品に含む文字, 含まない文字)。cols_parts の S は H1:I2 を結合している
  let cases : Array[
    (String, (@core.CellWriter, @core.Sheet) -> Unit raise, String, String),
  ] = [
    (
      "足す",
      (w, s) => w.add_merge(s, @core.Range::parse("A5:C6").unwrap()).unwrap(),
      "<mergeCells count=\"2\"><mergeCell ref=\"H1:I2\"/><mergeCell ref=\"A5:C6\"/></mergeCells><conditionalFormatting",
      "<mergeCells count=\"1\">",
    ),
    (
      "外すと要素ごと消す",
      (w, s) => w.remove_merge(s, @core.Range::parse("H1:I2").unwrap()),
      "</autoFilter><conditionalFormatting",
      "mergeCell",
    ),
  ]
  for c in cases {
    let book = @xlsx.Book::open(@testbook.build(cols_parts()))
    let s = book.workbook.sheet("S").unwrap()
    (c.1)(book.workbook.setup_writer(), s)
    let out = book.save()
    let xml = unzip(out).get("xl/worksheets/sheet1.xml").unwrap()
    assert_true(xml.contains(c.2), msg=c.0 + ": " + xml)
    assert_true(!xml.contains(c.3), msg=c.0 + ": " + xml)
    let reopened = @xlsx.Book::open(out).workbook
    assert_eq(model_view(reopened), model_view(book.workbook), msg=c.0)
    // ほかのシートの部品は元のバイト列のまま
    assert_eq(
      unzip(out).get("xl/worksheets/sheet2.xml"),
      unzip(@testbook.build(cols_parts())).get("xl/worksheets/sheet2.xml"),
      msg=c.0,
    )
  }
}

///|
test "<mergeCells> の無いシートに結合を足すと、CT_Worksheet の順の位置に書く" {
  // (名前, sheetData の後ろに置く要素, 含む文字)
  let cases : Array[(String, String, String)] = [
    (
      "後ろに何も無い", "", "</sheetData><mergeCells count=\"1\"><mergeCell ref=\"A1:B1\"/></mergeCells></worksheet>",
    ),
    (
      "pageMargins の前", "<pageMargins left=\"0.7\" right=\"0.7\" top=\"0.75\" bottom=\"0.75\" header=\"0.3\" footer=\"0.3\"/>",
      "</sheetData><mergeCells count=\"1\"><mergeCell ref=\"A1:B1\"/></mergeCells><pageMargins",
    ),
    (
      "autoFilter の後、dataValidations の前", "<autoFilter ref=\"A1:B3\"/><dataValidations count=\"1\"><dataValidation type=\"whole\" operator=\"greaterThan\" sqref=\"C1\"><formula1>1</formula1></dataValidation></dataValidations>",
      "<autoFilter ref=\"A1:B3\"/><mergeCells count=\"1\"><mergeCell ref=\"A1:B1\"/></mergeCells><dataValidations",
    ),
  ]
  for c in cases {
    let parts = @testbook.with_part(
      @testbook.minimal_parts(),
      "xl/worksheets/sheet1.xml",
      Some(
        @testbook.sheet_xml(
          "<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>",
          after=c.1,
        ),
      ),
    )
    let book = @xlsx.Book::open(@testbook.build(parts))
    book.workbook
    .setup_writer()
    .add_merge(sheet_of(book), @core.Range::parse("A1:B1").unwrap())
    .unwrap()
    let out = book.save()
    let xml = unzip(out).get("xl/worksheets/sheet1.xml").unwrap()
    assert_true(xml.contains(c.2), msg=c.0 + ": " + xml)
    assert_eq(
      sheet_of(@xlsx.Book::open(out)).merges(),
      [@core.Range::parse("A1:B1").unwrap()],
      msg=c.0,
    )
  }
}

///|
test "結合を足して外すと、元と同じバイト列に戻る" {
  let orig = @testbook.build(cols_parts())
  let book = @xlsx.Book::open(orig)
  let s = book.workbook.sheet("S").unwrap()
  let r = @core.Range::parse("A5:B5").unwrap()
  let w = book.workbook.setup_writer()
  w.add_merge(s, r).unwrap()
  w.remove_merge(s, r)
  assert_eq(book.save(), orig)
}

///|
test "乱数の結合と、行と列の編集を混ぜて保存して読み直すと、今のモデルと同じ" {
  let rng = @random.Rand::chacha8(seed=b"xcel-xlsx-merges-roundtrip-00032")
  let mut saved = 0
  // calc.merge が結合を足した回数。中身に塞がれて足せない回が多すぎると、結合を書く道を確かめられない
  let mut merged = 0
  for round in 0..<60 {
    let parts = if round % 2 == 0 { cols_parts() } else { rows_parts() }
    let book = @xlsx.Book::open(@testbook.build(parts))
    let calc = @calc.Calc::new(book.workbook, today=0)
    let s = book.workbook.sheet("S").unwrap()
    for _ in 0..<(1 + rng.int(limit=4)) {
      let r = rng.int(limit=8)
      let c = rng.int(limit=8)
      match rng.int(limit=3) {
        0 => {
          let range : @core.Range = {
            start: { row: r, col: c, },
            end: { row: r + rng.int(limit=2), col: c + 1 + rng.int(limit=2), },
          }
          // 重なるか中身に塞がれれば足さない
          if calc.merge("S", range) is Ok(_) {
            merged += 1
          }
        }
        1 =>
          for m in s.merges() {
            if rng.boolean() {
              calc.unmerge("S", m).unwrap() |> ignore
            }
          }
        _ => {
          let axis : @core.Axis = if rng.boolean() { Rows } else { Cols }
          let edit : @core.LineEdit = if rng.boolean() {
            Insert(axis~, at=r, count=1, across=Whole)
          } else {
            Delete(axis~, at=r, count=1, across=Whole)
          }
          calc.edit_lines("S", edit).unwrap() |> ignore
        }
      }
    }
    match (Ok(book.save()) catch { e => Err(e) }) {
      Ok(out) => {
        saved += 1
        let reopened = @xlsx.Book::open(out).workbook
        assert_eq(
          model_view(reopened),
          model_view(book.workbook),
          msg="round \{round}",
        )
      }
      // 固定した行か列を全部消した編集だけは、保存を断る
      Err(e) =>
        assert_true("\{e}".contains("frozen"), msg="round \{round}: \{e}")
    }
  }
  assert_true(saved > 35, msg="saved \{saved}")
  assert_true(merged > 30, msg="merged \{merged}")
}

///|
test "<mergeCells> の無いシートで、行の挿入と結合を一緒に保存すると、書き直した規則の前に結合を足す" {
  let parts = @testbook.with_part(
    @testbook.minimal_parts(),
    "xl/worksheets/sheet1.xml",
    Some(
      @testbook.sheet_xml(
        "<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>",
        after="<conditionalFormatting sqref=\"A1:A3\"><cfRule type=\"expression\" priority=\"1\"><formula>A1&gt;1</formula></cfRule></conditionalFormatting>",
      ),
    ),
  )
  let book = @xlsx.Book::open(@testbook.build(parts))
  let calc = @calc.Calc::new(book.workbook, today=0)
  calc
  .edit_lines(
    sheet_of(book).name(),
    Insert(axis=Rows, at=0, count=1, across=Whole),
  )
  .unwrap()
  |> ignore
  calc
  .merge(sheet_of(book).name(), @core.Range::parse("B5:C5").unwrap())
  .unwrap()
  |> ignore
  let out = book.save()
  let xml = unzip(out).get("xl/worksheets/sheet1.xml").unwrap()
  assert_true(
    xml.contains(
      "</sheetData><mergeCells count=\"1\"><mergeCell ref=\"B5:C5\"/></mergeCells><conditionalFormatting sqref=\"A2:A4\">",
    ),
    msg=xml,
  )
  assert_eq(
    model_view(@xlsx.Book::open(out).workbook),
    model_view(book.workbook),
  )
}
