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
test "セルの書き込み口は、ブックのシートのセルを書く" {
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
test "panic 1 つのブックからセルの書き込み口を 2 回は取れない" {
  let book = @core.Workbook::new()
  book.claim_writer() |> ignore
  book.claim_writer() |> ignore
}

///|
test "panic セルの書き込み口は、ブックに無いシートに書かない" {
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
test "組み立ての書き込み口は何度でも取れ、Calc の書き込み口を取るのを妨げない" {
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
test "panic Calc の書き込み口を取った後に、前に取った組み立ての書き込み口で書くと止まる" {
  let book = @core.Workbook::new()
  let sheet = book.add_sheet(@core.SheetDraft::new("S")).unwrap()
  let setup = book.setup_writer()
  book.claim_writer() |> ignore
  setup.set(sheet, draft_at("A1"), @core.Cell::new(Number(1.0))) |> ignore
}

///|
test "panic Calc の書き込み口を取った後は、組み立ての書き込み口を取れない" {
  let book = @core.Workbook::new()
  book.claim_writer() |> ignore
  book.setup_writer() |> ignore
}

///|
test "panic Calc の書き込み口を取った後は、下書きをブックに入れられない" {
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
/// 隠れだけを持つ行の情報。
fn row_info(hidden : Bool) -> @core.RowInfo {
  { height: None, hidden, style: None, outline_level: 0, collapsed: false, }
}

///|
test "RowWriter は、取った後にほかの行が外れても、自分の行に書ける" {
  let draft = @core.SheetDraft::new("S")
  draft.set(draft_at("A1"), @core.Cell::new(Number(1.0))).unwrap()
  draft.set(draft_at("A2"), @core.Cell::new(Number(2.0))).unwrap()
  let w = draft.row_writer(0)
  // 行 2 を外す
  draft.remove(draft_at("A2"))
  w.set_blank(1, 3).unwrap()
  assert_eq(draft.sheet().get(draft_at("B1")).map(c => c.style), Some(3))
}

///|
test "panic RowWriter は、取った後に remove（セルが無くなった行を外す）で自分の行が外れると書けない" {
  let draft = @core.SheetDraft::new("S")
  draft.set(draft_at("A1"), @core.Cell::new(Number(1.0))).unwrap()
  let w = draft.row_writer(0)
  draft.remove(draft_at("A1"))
  w.set_blank(1, 3) |> ignore
}

///|
test "panic RowWriter は、取った後に set_row_info で自分の行が外れると書けない" {
  let draft = @core.SheetDraft::new("S")
  draft.set_row_info(0, Some(row_info(true))).unwrap()
  let w = draft.row_writer(0)
  draft.set_row_info(0, None).unwrap()
  w.set_blank(1, 3) |> ignore
}

///|
test "panic RowWriter は、取った後に set_row_hidden（隠れだけの行を見せる）で自分の行が外れると書けない" {
  let draft = @core.SheetDraft::new("S")
  draft.set_row_hidden(0, 0, true).unwrap()
  let w = draft.row_writer(0)
  draft.set_row_hidden(0, 0, false).unwrap()
  w.set_blank(1, 3) |> ignore
}

///|
test "panic RowWriter は、取った後に apply_line_edit（行が動く）で自分の行が外れると書けない" {
  let draft = @core.SheetDraft::new("S")
  draft.set(draft_at("A1"), @core.Cell::new(Number(1.0))).unwrap()
  let w = draft.row_writer(0)
  draft.apply_line_edit("S", ins(0, 1), keep_formulas).unwrap()
  w.set_blank(1, 3) |> ignore
}

///|
test "panic RowWriter は、取った後に sheet() の set_row_height（高さだけの行を既定に戻す）で自分の行が外れると書けない" {
  let draft = @core.SheetDraft::new("S")
  draft.sheet().set_row_height(0, 0, Some(Custom(20.0))).unwrap()
  let w = draft.row_writer(0)
  draft.sheet().set_row_height(0, 0, None).unwrap()
  w.set_blank(1, 3) |> ignore
}

///|
test "panic RowWriter は、取った後に sheet() の set_style（書式だけのセルを書式 0 にする）で自分の行が外れると書けない" {
  let draft = @core.SheetDraft::new("S")
  draft.sheet().set_style(draft_at("A1"), style_id(2)).unwrap()
  let w = draft.row_writer(0)
  draft.sheet().set_style(draft_at("A1"), style_id(0)).unwrap()
  w.set_blank(1, 3) |> ignore
}

///|
test "panic RowWriter は、下書きをブックに入れた後は書けない" {
  let draft = @core.SheetDraft::new("S")
  let w = draft.row_writer(0)
  @core.Workbook::new().add_sheet(draft).unwrap() |> ignore
  w.set_blank(0, 1) |> ignore
}
