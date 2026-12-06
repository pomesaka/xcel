///|
fn table_of(name : String, a1 : String, cols : Array[String]) -> @core.Table {
  {
    name,
    range: @core.Range::parse(a1).unwrap(),
    header_rows: 1,
    totals_rows: 0,
    columns: cols.map(n => @core.TableColumn::{ name: n, calculated: None, }),
  }
}

///|
fn table_book() -> @core.Workbook {
  let wb = @core.Workbook::new()
  wb.add_sheet(@core.Sheet::new("S")).unwrap() |> ignore
  wb.add_sheet(@core.Sheet::new("T")).unwrap() |> ignore
  wb
  .add_defined_name({
    name: "Rate",
    local_sheet: None,
    formula: "S!$A$1",
    hidden: false,
  })
  .unwrap()
  wb.add_table("S", table_of("Sales", "B2:C5", ["Item", "Qty"])).unwrap()
  wb
}

///|
test "Workbook::add_table: 決まりに合わない表を断り、ブックを変えない" {
  let cases : Array[(String, String, @core.Table, String)] = [
    ("シートが無い", "X", table_of("A", "A1:A2", ["a"]), "NoSheet"),
    ("名前が空", "S", table_of("", "E1:E2", ["a"]), "InvalidTable"),
    (
      "列の数が幅と違う",
      "S",
      table_of("A", "E1:F2", ["a"]),
      "InvalidTable",
    ),
    (
      "列の名前が重なる（大文字小文字を問わない）",
      "S",
      table_of("A", "E1:F2", ["a", "A"]),
      "InvalidTable",
    ),
    ("列の名前が空", "S", table_of("A", "E1:E2", [""]), "InvalidTable"),
    (
      "データの行が無い",
      "S",
      table_of("A", "E1:E1", ["a"]),
      "InvalidTable",
    ),
    (
      "表の名前が重なる（大文字小文字を問わない、別のシート）",
      "T",
      table_of("SALES", "A1:A2", ["a"]),
      "InvalidTable",
    ),
    (
      "定義された名前と重なる",
      "T",
      table_of("rate", "A1:A2", ["a"]),
      "InvalidTable",
    ),
    (
      "同じシートの表と重なる",
      "S",
      table_of("A", "C5:D6", ["a", "b"]),
      "InvalidTable",
    ),
    (
      "見出しの行が 2",
      "T",
      { ..table_of("A", "A1:A3", ["a"]), header_rows: 2, },
      "InvalidTable",
    ),
    (
      "集計の行が負",
      "T",
      { ..table_of("A", "A1:A3", ["a"]), totals_rows: -1, },
      "InvalidTable",
    ),
  ]
  for c in cases {
    let (what, sheet, t, want) = c
    let wb = table_book()
    let got = match wb.add_table(sheet, t) {
      Ok(_) => "Ok"
      Err(NoSheet(_)) => "NoSheet"
      Err(InvalidTable(_, _)) => "InvalidTable"
      Err(e) => @debug.to_string(e)
    }
    assert_eq(got, want, msg=what)
    assert_eq(wb.sheet("S").unwrap().tables().length(), 1, msg=what)
    assert_eq(wb.sheet("T").unwrap().tables().length(), 0, msg=what)
  }
}

///|
test "Workbook::add_table: 見出しと集計の無い 1 行の表、隣り合う表は受ける" {
  let wb = table_book()
  let bare = { ..table_of("Bare", "E1:E1", ["a"]), header_rows: 0, }
  assert_true(wb.add_table("S", bare) is Ok(_))
  assert_true(wb.add_table("S", table_of("Next", "D2:D5", ["x"])) is Ok(_))
  assert_eq(wb.sheet("S").unwrap().tables().map(t => t.name), [
    "Sales", "Bare", "Next",
  ])
}

///|
test "Workbook::find_table と table_at" {
  let wb = table_book()
  wb.add_table("T", table_of("Other", "A1:A3", ["v"])).unwrap()
  let cases : Array[(String, String?)] = [
    ("sales", Some("S")),
    ("Other", Some("T")),
    ("Missing", None),
  ]
  for c in cases {
    assert_eq(wb.find_table(c.0).map(x => x.sheet), c.1, msg=c.0)
  }
  let at : Array[(String, String, String?)] = [
    ("S", "B2", Some("Sales")), // 見出しのセルも表の中
    ("S", "C5", Some("Sales")),
    ("S", "D5", None),
    ("T", "B2", None),
    ("X", "B2", None),
  ]
  for c in at {
    let cell = @core.CellRef::parse(c.1).unwrap()
    assert_eq(
      wb.table_at(c.0, cell).map(x => x.table.name),
      c.2,
      msg="\{c.0}!\{c.1}",
    )
  }
}

///|
test "Table::data_rows と column_index" {
  let t = table_of("A", "B2:C5", ["Item", "Qty"])
  assert_eq(t.data_rows(), Some((2, 4)))
  assert_eq({ ..t, header_rows: 0, totals_rows: 1, }.data_rows(), Some((1, 3)))
  assert_eq(t.column_index("qty"), Some(1))
  assert_eq(t.column_index("Price"), None)
}
