///|
fn draft_at(a : String) -> @core.CellRef {
  @core.CellRef::parse(a).unwrap()
}

///|
test "下書きに書いたセルは、ブックに入れた後のシートで読める" {
  let book = @core.Workbook::new()
  let draft = @core.SheetDraft::new("S")
  draft.set(draft_at("A1"), @core.Cell::new(Number(1.0))).unwrap()
  let sheet = book.add_sheet(draft).unwrap()
  assert_true(physical_equal(book.sheet("S").unwrap(), sheet))
  assert_eq(sheet.get(draft_at("A1")).map(c => c.value), Some(Number(1.0)))
}

///|
test "名前が使えずブックに入れられなかった下書きは、入れないまま書ける" {
  let book = @core.Workbook::new()
  book.add_sheet(@core.SheetDraft::new("S")).unwrap() |> ignore
  let draft = @core.SheetDraft::new("S")
  assert_true(book.add_sheet(draft) is Err(DuplicateSheetName("S")))
  assert_true(draft.set(draft_at("A1"), @core.Cell::new(Number(2.0))) is Ok(_))
  assert_eq(book.sheets().length(), 1)
}

///|
test "panic ブックに入れた下書きには書けない" {
  let book = @core.Workbook::new()
  let draft = @core.SheetDraft::new("S")
  book.add_sheet(draft).unwrap() |> ignore
  draft.set(draft_at("A1"), @core.Cell::new(Number(1.0))) |> ignore
}

///|
test "書き手は、ブックのシートのセルを書く" {
  let book = @core.Workbook::new()
  let sheet = book.add_sheet(@core.SheetDraft::new("S")).unwrap()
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
  book.add_sheet(draft).unwrap() |> ignore
  @core.Workbook::new().add_sheet(draft) |> ignore
}

///|
test "組み立ての書き手は何度でも取れ、Calc の書き手を取るのを妨げない" {
  let book = @core.Workbook::new()
  let sheet = book.add_sheet(@core.SheetDraft::new("S")).unwrap()
  book
  .setup_writer()
  .set(sheet, draft_at("A1"), @core.Cell::new(Number(1.0)))
  .unwrap()
  book
  .setup_writer()
  .set(sheet, draft_at("A2"), @core.Cell::new(Number(2.0)))
  .unwrap()
  let w = book.claim_writer()
  w.set(sheet, draft_at("A3"), @core.Cell::new(Number(3.0))).unwrap()
  assert_eq(sheet.cells().map(p => p.1.value).collect(), [
    Number(1.0),
    Number(2.0),
    Number(3.0),
  ])
}

///|
test "panic Calc の書き手を取った後に、前に取った組み立ての書き手で書くと止まる" {
  let book = @core.Workbook::new()
  let sheet = book.add_sheet(@core.SheetDraft::new("S")).unwrap()
  let setup = book.setup_writer()
  book.claim_writer() |> ignore
  setup.set(sheet, draft_at("A1"), @core.Cell::new(Number(1.0))) |> ignore
}

///|
test "panic Calc の書き手を取った後は、組み立ての書き手を取れない" {
  let book = @core.Workbook::new()
  book.claim_writer() |> ignore
  book.setup_writer() |> ignore
}

///|
test "panic Calc の書き手を取った後は、下書きをブックに入れられない" {
  let book = @core.Workbook::new()
  book.claim_writer() |> ignore
  book.add_sheet(@core.SheetDraft::new("S")) |> ignore
}

///|
test "RowWriter は、取った後に行を外さない口とセルの set を挟んでも書ける" {
  let draft = @core.SheetDraft::new("S")
  let w = draft.row_writer(0)
  draft.set(draft_at("A2"), @core.Cell::new(Number(1.0))).unwrap()
  w.set_blank(1, 3).unwrap()
  assert_eq(draft.sheet().get(draft_at("B1")).map(c => c.style), Some(3))
}

///|
test "panic RowWriter は、取った後に行を外しうる下書きの口を通すと書けない" {
  let draft = @core.SheetDraft::new("S")
  let w = draft.row_writer(0)
  draft.set_row_info(0, None).unwrap()
  w.set_blank(0, 1) |> ignore
}

///|
test "panic RowWriter は、下書きをブックに入れた後は書けない" {
  let draft = @core.SheetDraft::new("S")
  let w = draft.row_writer(0)
  @core.Workbook::new().add_sheet(draft).unwrap() |> ignore
  w.set_blank(0, 1) |> ignore
}
