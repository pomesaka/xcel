///|
test "Cell の読みは作り口で付き、値を替えると消え、式と書式を替えても残る" {
  let c = @core.Cell::new(Text("漢字"), phonetic="カンジ")
  let cases : Array[(String, @core.Cell, String?)] = [
    ("作り口", c, Some("カンジ")),
    ("省く", @core.Cell::new(Text("漢字")), None),
    (
      "同じ文字でも値を替えると消える",
      c.with_value(Text("漢字")),
      None,
    ),
    ("書式", c.with_style(3), Some("カンジ")),
    ("式", c.with_formula(None), Some("カンジ")),
  ]
  for x in cases {
    assert_eq(x.1.phonetic, x.2, msg=x.0)
  }
}

///|
/// 編集の口を通しても、読みはセルと一緒に動く。
test "移動、並べ替え、行の挿入と削除と削除の取り消しで、読みがセルと一緒に動く" {
  // (名前, 編集, 編集の後に読みのあるセル)
  let cases : Array[(String, (@core.Workbook) -> Unit raise, String)] = [
    (
      "範囲の移動",
      book => {
        book
        .setup_writer()
        .apply_move(mv("S!A2:A2", "S", "C4"), keep_moves)
        .unwrap()
        |> ignore
      },
      "C4",
    ),
    (
      "別のシートへの移動",
      book => {
        book
        .setup_writer()
        .apply_move(mv("S!A2:A2", "T", "B1"), keep_moves)
        .unwrap()
        |> ignore
      },
      "T!B1",
    ),
    (
      "行の並べ替え",
      book => {
        book
        .setup_writer()
        .apply_row_order(order("S", "A1:A3", [2, 3, 1]), keep_formulas)
        .unwrap()
        |> ignore
      },
      "A1",
    ),
    (
      "行の挿入",
      book => {
        book
        .setup_writer()
        .apply_line_edit("S", ins(0, 2), keep_formulas)
        .unwrap()
        |> ignore
      },
      "A4",
    ),
    (
      "行の削除",
      book => {
        book
        .setup_writer()
        .apply_line_edit("S", del(0, 1), keep_formulas)
        .unwrap()
        |> ignore
      },
      "A1",
    ),
    (
      "読みのある行の削除を取り消す",
      book => {
        let (_, deleted) = book
          .setup_writer()
          .delete_lines("S", del(1, 1), keep_formulas)
          .unwrap()
        book
        .setup_writer()
        .undo_delete(deleted.unwrap(), keep_formulas)
        .unwrap()
        |> ignore
      },
      "A2",
    ),
  ]
  for c in cases {
    let book = @core.Workbook::new()
    let s = @core.SheetDraft::new("S")
    s.set(at("A1"), @core.Cell::new(Text("a"))).unwrap()
    s
    .set(at("A2"), @core.Cell::new(Text("漢字"), phonetic="カンジ"))
    .unwrap()
    s.set(at("A3"), @core.Cell::new(Text("c"))).unwrap()
    book.add_sheet(s).unwrap() |> ignore
    book.add_sheet(@core.SheetDraft::new("T")).unwrap() |> ignore
    (c.1)(book)
    let (sheet, a1) = match c.2.split("!").map(p => p.to_owned()).collect() {
      [sh, a] => (sh, a)
      _ => ("S", c.2)
    }
    let got = book.sheet(sheet).unwrap().get(at(a1))
    assert_eq(
      got.map(x => (x.value, x.phonetic)),
      Some((Text("漢字"), Some("カンジ"))),
      msg=c.0,
    )
  }
}
