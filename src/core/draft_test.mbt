///|
fn draft_at(a : String) -> @core.CellRef {
  @core.CellRef::parse(a).unwrap()
}

///|
test "下書きに書いたセルは、ブックに入れた後のシートで読める" {
  let book = @core.Workbook::new()
  let draft = @core.SheetDraft::new("S")
  draft.set(draft_at("A1"), @core.Cell::new(Number(1.0))).unwrap()
  let sheet = book.add_draft(draft).unwrap()
  assert_true(physical_equal(book.sheet("S").unwrap(), sheet))
  assert_eq(sheet.get(draft_at("A1")).map(c => c.value), Some(Number(1.0)))
}

///|
test "名前が使えずブックに入れられなかった下書きは、入れないまま書ける" {
  let book = @core.Workbook::new()
  book.add_draft(@core.SheetDraft::new("S")).unwrap() |> ignore
  let draft = @core.SheetDraft::new("S")
  assert_true(book.add_draft(draft) is Err(DuplicateSheetName("S")))
  assert_true(draft.set(draft_at("A1"), @core.Cell::new(Number(2.0))) is Ok(_))
  assert_eq(book.sheets().length(), 1)
}

///|
test "panic ブックに入れた下書きには書けない" {
  let book = @core.Workbook::new()
  let draft = @core.SheetDraft::new("S")
  book.add_draft(draft).unwrap() |> ignore
  draft.set(draft_at("A1"), @core.Cell::new(Number(1.0))) |> ignore
}

///|
test "書き手は、ブックのシートのセルを書く" {
  let book = @core.Workbook::new()
  let sheet = book.add_draft(@core.SheetDraft::new("S")).unwrap()
  let w = book.claim_writer()
  w.set(sheet, draft_at("B2"), @core.Cell::new(Number(3.0))).unwrap()
  assert_eq(
    book.sheet("S").unwrap().get(draft_at("B2")).map(c => c.value),
    Some(Number(3.0)),
  )
}

///|
test "panic 1 つのブックから書き手を 2 回は取れない" {
  let book = @core.Workbook::new()
  book.claim_writer() |> ignore
  book.claim_writer() |> ignore
}

///|
test "panic 書き手は、ブックに無いシートに書かない" {
  let book = @core.Workbook::new()
  let other = @core.SheetDraft::new("S").sheet()
  book.claim_writer().set(other, draft_at("A1"), @core.Cell::new(Number(1.0)))
  |> ignore
}

///|
test "panic ブックに入れた下書きは、もう一度入れられない" {
  let book = @core.Workbook::new()
  let draft = @core.SheetDraft::new("S")
  book.add_draft(draft).unwrap() |> ignore
  @core.Workbook::new().add_draft(draft) |> ignore
}
