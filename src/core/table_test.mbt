///|
fn table_of(name : String, a1 : String, cols : Array[String]) -> @core.Table {
  {
    name,
    range: @core.Range::parse(a1).unwrap(),
    header_rows: 1,
    totals_rows: 0,
    columns: cols.map(n => @core.TableColumn::{
      name: n,
      calculated: None,
      totals_formula: None,
    }),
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
test "Workbook::table_for は、名前があれば名前で、無ければ式のセルの位置で引く" {
  let wb = table_book()
  wb.add_table("T", table_of("Other", "A1:A3", ["v"])).unwrap()
  // (名前, シート, 式のセル, 引く表)
  let cases : Array[(String?, String, String, String?)] = [
    // 名前があれば、式のセルが別の表の中でも名前の表
    (Some("other"), "S", "C5", Some("Other")),
    (Some("Missing"), "S", "C5", None),
    (None, "S", "C5", Some("Sales")),
    (None, "S", "D5", None),
  ]
  for c in cases {
    let at = @core.CellRef::parse(c.2).unwrap()
    assert_eq(
      wb.table_for(c.0, c.1, at).map(x => x.table.name),
      c.3,
      msg="\{c.0.unwrap_or("-")} \{c.1}!\{c.2}",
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

///|
fn edited(t : @core.Table, e : @core.LineEdit) -> String? {
  match t.after_edit(e) {
    Ok(x) => Some(x.range.to_a1() + " " + x.columns.map(c => c.name).join(","))
    Err(_) => None
  }
}

///|
test "Table::after_edit: 行の挿入で中なら伸び、見出しの位置と上は表ごとずれ、見出しと集計の行とデータの全部の削除は断る" {
  // B2:D6、見出し 1（行 1）、集計 1（行 5）。データは 0 から数えて 2〜4 行
  let t = { ..table_of("T", "B2:D6", ["a", "b", "c"]), totals_rows: 1, }
  let bare = { ..t, header_rows: 0, totals_rows: 0, }
  let rows = (at, count) => {
    @core.LineEdit::Insert(axis=Rows, at~, count~, across=Whole)
  }
  let del = (at, count) => {
    @core.LineEdit::Delete(axis=Rows, at~, count~, across=Whole)
  }
  // (表, 編集, 結果。None は断る)
  let cases : Array[(@core.Table, @core.LineEdit, String?)] = [
    (t, rows(1, 1), Some("B3:D7 a,b,c")),
    (t, rows(3, 1), Some("B2:D7 a,b,c")),
    (t, rows(2, 1), Some("B2:D7 a,b,c")),
    (t, rows(5, 1), Some("B2:D7 a,b,c")), // 集計の行への挿入は伸びる
    (t, rows(6, 1), Some("B2:D6 a,b,c")), // 最後の行の次は伸ばさない
    (t, rows(1048575, 1), Some("B2:D6 a,b,c")),
    (t, rows(1, 1048574), None), // シートの端の外へ出る
    (t, del(2, 1), Some("B2:D5 a,b,c")),
    (t, del(0, 1), Some("B1:D5 a,b,c")),
    (t, del(1, 1), None), // 見出しの行
    (t, del(5, 1), None), // 集計の行
    (t, del(2, 3), None), // データの行の全部
    (t, del(2, 2), Some("B2:D4 a,b,c")),
    (t, del(0, 10), None),
    (bare, del(1, 1), Some("B2:D5 a,b,c")),
    (bare, del(1, 5), None),
  ]
  for i, c in cases {
    assert_eq(edited(c.0, c.1), c.2, msg="case \{i}")
  }
}

///|
test "Table::after_edit: 列の挿入は中なら列を足し、列の削除は表から外し、全部の削除は断る" {
  let t = table_of("T", "B2:D6", ["a", "Column1", "c"])
  let ins = (at, count) => {
    @core.LineEdit::Insert(axis=Cols, at~, count~, across=Whole)
  }
  let del = (at, count) => {
    @core.LineEdit::Delete(axis=Cols, at~, count~, across=Whole)
  }
  let cases : Array[(@core.Table, @core.LineEdit, String?)] = [
    (t, ins(0, 1), Some("C2:E6 a,Column1,c")),
    (t, ins(1, 1), Some("C2:E6 a,Column1,c")), // 左端の位置は表ごとずれる
    // 中に入れた列は、ほかの列と重ならない最小の番号（Column1 はある）
    (t, ins(2, 1), Some("B2:E6 a,Column2,Column1,c")),
    (t, ins(3, 2), Some("B2:F6 a,Column1,Column2,Column3,c")),
    (t, ins(4, 1), Some("B2:D6 a,Column1,c")), // 右端の次は伸ばさない
    (t, ins(16383, 1), Some("B2:D6 a,Column1,c")),
    (t, ins(2, 16381), None), // シートの端の外へ出る
    (t, del(0, 1), Some("A2:C6 a,Column1,c")),
    (t, del(2, 1), Some("B2:C6 a,c")),
    (t, del(1, 1), Some("B2:C6 Column1,c")),
    (t, del(3, 2), Some("B2:C6 a,Column1")),
    (t, del(0, 3), Some("A2:A6 c")),
    (t, del(1, 3), None), // 表の列の全部
    (t, del(0, 10), None),
  ]
  for i, c in cases {
    assert_eq(edited(c.0, c.1), c.2, msg="case \{i}")
  }
}

///|
test "Table::after_edit: 帯の編集は表のセルを動かすなら断り、計算列か集計の式があれば最初のデータの行の挿入と削除を断る" {
  let t = table_of("T", "B2:C6", ["a", "b"])
  let calc = {
    ..t,
    columns: [
      { name: "a", calculated: Some("B3*2"), totals_formula: None, },
      { name: "b", calculated: None, totals_formula: None, },
    ],
  }
  let totals = {
    ..t,
    totals_rows: 1,
    columns: [
      {
        name: "a",
        calculated: None,
        totals_formula: Some("SUBTOTAL(109,T[a])"),
      },
      { name: "b", calculated: None, totals_formula: None, },
    ],
  }
  let band = (axis, at, first, last) => {
    @core.LineEdit::Insert(axis~, at~, count=1, across=Band(first~, last~))
  }
  let row = (at, ins) => {
    if ins {
      @core.LineEdit::Insert(axis=Rows, at~, count=1, across=Whole)
    } else {
      @core.LineEdit::Delete(axis=Rows, at~, count=1, across=Whole)
    }
  }
  let cases : Array[(@core.Table, @core.LineEdit, String?)] = [
    (t, band(Rows, 3, 1, 2), None), // 帯が表の列で、表の中から下へずらす
    (t, band(Rows, 0, 1, 1), None), // 表の上から、表の列の一部を下へずらす
    (t, band(Rows, 3, 4, 6), Some("B2:C6 a,b")), // 表の右の帯
    (t, band(Rows, 7, 1, 2), Some("B2:C6 a,b")), // 表の下
    (t, band(Cols, 0, 1, 1), None), // 表の行で右へずらす
    (calc, row(2, true), None),
    (calc, row(2, false), None),
    (calc, row(3, true), Some("B2:C7 a,b")),
    (calc, row(3, false), Some("B2:C5 a,b")),
    (calc, row(1, true), Some("B3:C7 a,b")), // 見出しの位置は表ごとずれる
    (totals, row(2, true), None),
    (t, row(2, false), Some("B2:C5 a,b")),
    // 見出しの無い表は、最初の行への挿入で下へずれるだけ。最初の行の削除は断る
    ({ ..calc, header_rows: 0, }, row(1, true), Some("B3:C7 a,b")),
    ({ ..calc, header_rows: 0, }, row(1, false), None),
  ]
  for i, c in cases {
    assert_eq(edited(c.0, c.1), c.2, msg="case \{i}")
  }
}

///|
/// シート S に表 T（B2:D5、見出し a b c）を置いたブック。
fn sheet_with_table() -> @core.Workbook {
  let wb = @core.Workbook::new()
  let s = @core.Sheet::new("S")
  for i, n in ["a", "b", "c"] {
    s.set({ row: 1, col: 1 + i, }, @core.Cell::new(Text(n))).unwrap()
    for r in 2..<=4 {
      s
      .set(
        { row: r, col: 1 + i, },
        @core.Cell::new(Number((r * 10 + i).to_double())),
      )
      .unwrap()
    }
  }
  wb.add_sheet(s).unwrap() |> ignore
  wb.add_table("S", table_of("T", "B2:D5", ["a", "b", "c"])).unwrap()
  wb
}

///|
test "Workbook::apply_line_edit: 表の中に足した列は見出しのセルに名前を書き、断る編集はブックを変えない" {
  let wb = sheet_with_table()
  wb
  .apply_line_edit(
    "S",
    Insert(axis=Cols, at=2, count=1, across=Whole),
    keep_formulas,
  )
  .unwrap()
  |> ignore
  let s = wb.sheet("S").unwrap()
  let t = s.tables()[0]
  assert_eq(t.range.to_a1(), "B2:E5")
  assert_eq(t.columns.map(c => c.name), ["a", "Column1", "b", "c"])
  assert_eq(s.get({ row: 1, col: 2, }).map(c => c.value), Some(Text("Column1")))
  // 見出しの行の削除は断り、表もセルも変えない
  let wb = sheet_with_table()
  let before = sheet_view(wb.sheet("S").unwrap())
  let refused = wb.apply_line_edit(
    "S",
    Delete(axis=Rows, at=1, count=1, across=Whole),
    keep_formulas,
  )
  assert_true(refused is Err(InvalidTable("T", _)))
  assert_eq(sheet_view(wb.sheet("S").unwrap()), before)
}

///|
test "表の列と行の削除を元に戻すと、表の範囲、列、見出しのセルが削除の前と同じ" {
  let cases : Array[@core.LineEdit] = [
    Delete(axis=Cols, at=2, count=1, across=Whole),
    Delete(axis=Cols, at=1, count=2, across=Whole), // 左端の列を含む
    Delete(axis=Cols, at=3, count=2, across=Whole), // 右端の列と表の外
    Delete(axis=Rows, at=3, count=1, across=Whole),
    Delete(axis=Rows, at=0, count=1, across=Whole), // 表の上
  ]
  for e in cases {
    let wb = sheet_with_table()
    let before = sheet_view(wb.sheet("S").unwrap())
    let (_, d) = wb.delete_lines("S", e, keep_formulas).unwrap()
    let (_, skipped) = wb.undo_delete(d.unwrap(), keep_formulas).unwrap()
    assert_eq(skipped, [], msg=@debug.to_string(e))
    assert_eq(
      sheet_view(wb.sheet("S").unwrap()),
      before,
      msg=@debug.to_string(e),
    )
  }
}
