///|
/// rows_parts に、括弧の無い和の印刷範囲 `S!$A$1:$B$2,S!$D$1` を足した部品。
fn print_area_parts() -> Array[(String, String)] {
  let parts = rows_parts()
  let wb = part_of(parts, "xl/workbook.xml").replace(
    old="<definedName name=\"top\">S!$A$3</definedName>",
    new="<definedName name=\"_xlnm.Print_Area\" localSheetId=\"0\">S!$A$1:$B$2,S!$D$1</definedName>" +
      "<definedName name=\"top\">S!$A$3</definedName>",
  )
  @testbook.with_part(parts, "xl/workbook.xml", Some(wb))
}

///|
test "括弧の無い和の名前は、行の編集、範囲の移動、シート名の変更の後も、和の中の範囲を書き換えて括弧の無い綴りで保存する" {
  // (説明, 編集, workbook.xml に含む名前の綴り)
  let cases : Array[(String, (@xlsx.Book, @calc.Calc) -> Unit raise, String)] = [
    (
      "行の挿入",
      (book, calc) => {
        let e : @core.LineEdit = Insert(axis=Rows, at=0, count=1, across=Whole)
        book.check_line_edit("S", e)
        calc.edit_lines("S", e).unwrap() |> ignore
      },
      "S!$A$2:$B$3,S!$D$2",
    ),
    (
      "範囲の移動",
      (book, calc) => {
        let m : @core.RangeMove = {
          from_sheet: "S",
          from: { start: { row: 0, col: 3, }, end: { row: 0, col: 3, }, },
          to_sheet: "S",
          to: { row: 0, col: 5, },
        }
        book.check_move(m)
        calc.move_range(m).unwrap() |> ignore
      },
      "S!$A$1:$B$2,S!$F$1",
    ),
    (
      "シート名の変更",
      (book, _) => {
        let edit : @core.SheetEdit = Rename(from="S", to="New")
        book.workbook
        .apply_sheet_edit(
          edit,
          @formula.sheet_edit_rewrite(
            edit,
            sheets=book.workbook.sheets().map(s => s.name()),
          ),
        )
        .unwrap()
        |> ignore
      },
      "New!$A$1:$B$2,New!$D$1",
    ),
  ]
  for c in cases {
    let book = @xlsx.Book::open(@testbook.build(print_area_parts()))
    let calc = @calc.Calc::new(book.workbook, today=0)
    (c.1)(book, calc)
    let out = book.save()
    let wb = unzip(out).get("xl/workbook.xml").unwrap()
    let want = "<definedName name=\"_xlnm.Print_Area\" localSheetId=\"0\">" +
      c.2 +
      "</definedName>"
    assert_true(wb.contains(want), msg=c.0 + " " + wb)
    let reopened = @xlsx.Book::open(out)
    assert_eq(model_view(reopened.workbook), model_view(book.workbook), msg=c.0)
  }
}
