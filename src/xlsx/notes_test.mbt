///|
/// placed_parts のブックに、スレッドのコメントと、書いた人の部品（xl/persons/person.xml）を足す。
fn thread_parts() -> Array[(String, String)] {
  let threaded = "<ThreadedComments xmlns=\"http://schemas.microsoft.com/office/spreadsheetml/2018/threadedcomments\">" +
    "<threadedComment ref=\"C3\" dT=\"2026-12-01T09:00:00.00\" personId=\"{P1}\" id=\"{1}\"><text>a</text></threadedComment>" +
    "<threadedComment ref=\"C3\" dT=\"2026-12-02T09:00:00.00\" personId=\"{P2}\" id=\"{2}\" parentId=\"{1}\"><text>b</text></threadedComment>" +
    "</ThreadedComments>"
  let parts = placed_parts(threaded~)
  let rels = parts
    .search_by(p => p.0 == "xl/_rels/workbook.xml.rels")
    .map(i => parts[i].1)
    .unwrap()
  let person_rel = "<Relationship Id=\"rIdP\" Type=\"http://schemas.microsoft.com/office/2017/10/relationships/person\" Target=\"persons/person.xml\"/></Relationships>"
  let parts = @testbook.with_part(
    parts,
    "xl/_rels/workbook.xml.rels",
    Some(rels.replace(old="</Relationships>", new=person_rel)),
  )
  @testbook.with_part(
    parts,
    "xl/persons/person.xml",
    Some(
      "<personList xmlns=\"http://schemas.microsoft.com/office/spreadsheetml/2018/threadedcomments\">" +
      "<person displayName=\"Ann\" id=\"{P1}\"/><person displayName=\"Bo\" id=\"{P2}\"/></personList>",
    ),
  )
}

///|
test "メモは、書いた人と本文をセルの note に写し、値の無いセルにはメモだけのセルを置く" {
  let book = open_parts(placed_parts())
  let cell = cell_at(book, "C3").unwrap()
  assert_eq(cell.value, Empty)
  assert_eq(cell.note, Some(Memo({ author: "x", at: None, text: "n", })))
  // メモの無いセルは note を持たない
  assert_eq(cell_at(book, "A3").unwrap().note, None)
}

///|
test "同じセルにスレッドがあれば、メモでなくスレッドを、返信を後ろに並べて写す" {
  let book = open_parts(thread_parts())
  assert_eq(
    cell_at(book, "C3").unwrap().note,
    Some(
      Thread([
        { author: "Ann", at: Some("2026-12-01T09:00:00.00"), text: "a", },
        { author: "Bo", at: Some("2026-12-02T09:00:00.00"), text: "b", },
      ]),
    ),
  )
}

///|
test "書式を 0 に戻しても、メモだけのセルは消えない" {
  let book = open_parts(placed_parts())
  let s = first_sheet(book)
  s.set_style(ref_("C3"), @core.StyleTable::new().checked(0).unwrap()).unwrap()
  assert_true(s.get(ref_("C3")).unwrap().note is Some(_))
}

///|
test "メモのあるブックは、何も変えずに保存すると元と同じで、ほかのセルを書いてもメモだけのセルに <c> を書かない" {
  let bytes = @testbook.build(placed_parts())
  assert_eq(@xlsx.Book::open(bytes).save(), bytes)
  let book = @xlsx.Book::open(bytes)
  book.workbook
  .setup_writer()
  .set(first_sheet(book), ref_("A3"), @core.Cell::new(Number(9.0)))
  .unwrap()
  let files = unzip(book.save())
  assert_true(
    !files.get("xl/worksheets/sheet1.xml").unwrap().contains("r=\"C3\""),
  )
  assert_eq(files.get("xl/comments1.xml"), unzip(bytes).get("xl/comments1.xml"))
}
