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
    auto_filter: None,
  }
}

///|
fn table_book() -> @core.Workbook {
  let wb = @core.Workbook::new()
  wb.add_sheet(@core.SheetDraft::new("S")).unwrap() |> ignore
  wb.add_sheet(@core.SheetDraft::new("T")).unwrap() |> ignore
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
      "オートフィルターが表の下へはみ出す",
      "T",
      {
        ..table_of("A", "A1:B3", ["a", "b"]),
        auto_filter: Some({
          range: @core.Range::parse("A1:B4").unwrap(),
          columns: [],
        }),
      },
      "InvalidTable",
    ),
    (
      "オートフィルターが表の右へはみ出す",
      "T",
      {
        ..table_of("A", "A1:B3", ["a", "b"]),
        auto_filter: Some({
          range: @core.Range::parse("A1:C3").unwrap(),
          columns: [],
        }),
      },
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
  // 表と同じ範囲のオートフィルターは受ける
  let filtered = {
    ..table_of("Filtered", "F1:F3", ["a"]),
    auto_filter: Some({
      range: @core.Range::parse("F1:F3").unwrap(),
      columns: [],
    }),
  }
  assert_true(wb.add_table("T", filtered) is Ok(_))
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
test "Table::after_edit: 帯の編集は表のセルを動かすなら断る。計算列か集計の式があっても最初のデータの行の挿入と削除は通す" {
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
    // 計算列の式の綴りは行の編集の計画が書き換える（lines_test）。表の形は式に依らない
    (calc, row(2, true), Some("B2:C7 a,b")),
    (calc, row(2, false), Some("B2:C5 a,b")),
    (calc, row(3, true), Some("B2:C7 a,b")),
    (calc, row(3, false), Some("B2:C5 a,b")),
    (calc, row(1, true), Some("B3:C7 a,b")), // 見出しの位置は表ごとずれる
    (totals, row(2, true), Some("B2:C7 a,b")),
    (t, row(2, false), Some("B2:C5 a,b")),
    // 見出しの無い表は、最初の行への挿入で下へずれるだけ
    ({ ..calc, header_rows: 0, }, row(1, true), Some("B3:C7 a,b")),
    ({ ..calc, header_rows: 0, }, row(1, false), Some("B2:C5 a,b")),
  ]
  for i, c in cases {
    assert_eq(edited(c.0, c.1), c.2, msg="case \{i}")
  }
}

///|
/// シート S に表 T（B2:D5、見出し a b c）を置いたブック。
fn sheet_with_table() -> @core.Workbook {
  let wb = @core.Workbook::new()
  let s = @core.SheetDraft::new("S")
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
test "CellWriter::apply_line_edit: 表の中に足した列は見出しのセルに名前を書き、断る編集はブックを変えない" {
  let wb = sheet_with_table()
  wb
  .setup_writer()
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
  let refused = wb
    .setup_writer()
    .apply_line_edit(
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
    let (_, d) = wb.setup_writer().delete_lines("S", e, keep_formulas).unwrap()
    let (_, skipped) = wb
      .setup_writer()
      .undo_delete(d.unwrap(), keep_formulas)
      .unwrap()
    assert_eq(skipped, [], msg=@debug.to_string(e))
    assert_eq(
      sheet_view(wb.sheet("S").unwrap()),
      before,
      msg=@debug.to_string(e),
    )
  }
}

///|
/// 表の中の範囲（オートフィルター、sortState）の移し方。xlsx の保存（save_table）も同じ関数を通す。
test "Table::inner_after: 端が表の境にあれば表の新しい境に合わせ、ほかは範囲と同じにずらす" {
  let t = { ..table_of("T", "A2:B7", ["a", "b"]), totals_rows: 1, }
  let bare = { ..table_of("T", "A2:B7", ["a", "b"]), header_rows: 0, }
  // (what, 表, 中の範囲, 編集, 結果)
  let cases : Array[(String, @core.Table, String, @core.LineEdit, String)] = [
    (
      "集計を除く範囲は、集計の行の位置への挿入で伸びる",
      t,
      "A2:B6",
      Insert(axis=Rows, at=6, count=1, across=Whole),
      "A2:B7",
    ),
    (
      "データの行の範囲は、最初のデータの行への挿入で伸びる",
      t,
      "A3:B6",
      Insert(axis=Rows, at=2, count=2, across=Whole),
      "A3:B8",
    ),
    (
      "データの行の削除で縮む",
      t,
      "A3:A6",
      Delete(axis=Rows, at=3, count=1, across=Whole),
      "A3:A5",
    ),
    (
      "境に無い端は範囲と同じにずらす",
      t,
      "A4:B5",
      Insert(axis=Rows, at=0, count=1, across=Whole),
      "A5:B6",
    ),
    (
      "列の挿入は範囲と同じにずらす",
      t,
      "A2:B6",
      Insert(axis=Cols, at=0, count=1, across=Whole),
      "B2:C6",
    ),
    (
      "境に無い下端は、集計の行の位置への挿入で変わらない",
      t,
      "A2:B4",
      Insert(axis=Rows, at=6, count=1, across=Whole),
      "A2:B4",
    ),
    (
      "見出しの無い表の最初の行への挿入は、伸びずにずれる",
      bare,
      "A2:B7",
      Insert(axis=Rows, at=1, count=1, across=Whole),
      "A3:B8",
    ),
    (
      "集計の無い表の最後の行の次への挿入では伸びない",
      { ..t, totals_rows: 0, },
      "A2:B7",
      Insert(axis=Rows, at=7, count=1, across=Whole),
      "A2:B7",
    ),
  ]
  for c in cases {
    let (what, table, inner, e, want) = c
    let edits = [e]
    let new = table.after_edit(e).unwrap().range
    let got = table.inner_after(
      new,
      @core.Range::parse(inner).unwrap(),
      edits[:],
    )
    assert_eq(got.map(r => r.to_a1()), Some(want), msg=what)
  }
}

///|
test "Table::after_edit: 表のオートフィルターは範囲と条件の列が表と一緒に動く" {
  let cond = (col : Int32) => @core.FilterColumn::{
    col,
    criterion: Values(values=["x"], blank=false),
  }
  // 表 B2:D6（見出し 1、集計 1）、オートフィルター B2:D5、条件は 0 と 2 の列
  let t = {
    ..table_of("T", "B2:D6", ["a", "b", "c"]),
    totals_rows: 1,
    auto_filter: Some({
      range: @core.Range::parse("B2:D5").unwrap(),
      columns: [cond(0), cond(2)],
    }),
  }
  // (what, 編集, 結果の範囲と条件の列)。範囲の境の決まりは Table::inner_after のテストで確かめ、ここはつながりの代表だけ
  let cases : Array[(String, @core.LineEdit, (String, Array[Int32]))] = [
    (
      "集計の行の位置への挿入で伸びる",
      Insert(axis=Rows, at=5, count=1, across=Whole),
      ("B2:D6", [0, 2]),
    ),
    (
      "表の上への挿入でずれる",
      Insert(axis=Rows, at=1, count=1, across=Whole),
      ("B3:D6", [0, 2]),
    ),
    (
      "表の次の行への挿入では変わらない",
      Insert(axis=Rows, at=6, count=1, across=Whole),
      ("B2:D5", [0, 2]),
    ),
    (
      "データの行の削除で縮む",
      Delete(axis=Rows, at=3, count=1, across=Whole),
      ("B2:D4", [0, 2]),
    ),
    (
      "中への列の挿入で、右の条件の列がずれる",
      Insert(axis=Cols, at=2, count=1, across=Whole),
      ("B2:E5", [0, 3]),
    ),
    (
      "左端の位置への列の挿入で、表ごとずれる",
      Insert(axis=Cols, at=1, count=1, across=Whole),
      ("C2:E5", [0, 2]),
    ),
    (
      "条件のある列の削除で、その条件が消えて詰まる",
      Delete(axis=Cols, at=1, count=1, across=Whole),
      ("B2:C5", [1]),
    ),
    (
      "条件の無い列の削除で、右の条件の列が詰まる",
      Delete(axis=Cols, at=2, count=1, across=Whole),
      ("B2:C5", [0, 1]),
    ),
  ]
  for c in cases {
    let (what, e, want) = c
    let af = t.after_edit(e).unwrap().auto_filter.unwrap()
    assert_eq((af.range.to_a1(), af.columns.map(f => f.col)), want, msg=what)
  }
  // 表より狭いオートフィルターの列が全部消える削除は断る（保存の save_table も断る）
  let narrow = {
    ..t,
    auto_filter: Some({
      range: @core.Range::parse("B2:B5").unwrap(),
      columns: [],
    }),
  }
  assert_true(
    narrow.after_edit(Delete(axis=Cols, at=1, count=1, across=Whole)) is Err(_),
  )
}

///|
/// 列の名前の変更の偽の書き換え。式の場所ごとに印を付け、unplaced で "BAD" を断る
fn tagging_rewrite() -> @core.ColumnRewrite {
  let tag = (mark : String) => {
    fn(text : String, _home : String, _r : Int32, _c : Int32) -> String? {
      if text == "BAD" {
        None
      } else {
        Some("\{mark}(\{text})")
      }
    }
  }
  { inside: tag("in"), outside: tag("out"), unplaced: tag("un"), }
}

///|
fn rename_book(name_formula~ : String = "x") -> @core.Workbook {
  let wb = sheet_with_table()
  wb.add_sheet(@core.SheetDraft::new("U")).unwrap() |> ignore
  let f = (sheet : String, a1 : String, text : String) => {
    wb
    .setup_writer()
    .set(
      wb.sheet(sheet).unwrap(),
      @core.CellRef::parse(a1).unwrap(),
      @core.Cell::new(Empty, formula=@core.Formula::normal(text)),
    )
    .unwrap()
  }
  // 表 T は S!B2:D5。表の中、表の外、ほかのシートの同じ番地
  f("S", "C3", "x")
  f("S", "F3", "x")
  f("U", "C3", "x")
  wb
  .add_defined_name({
    name: "N",
    local_sheet: None,
    formula: name_formula,
    hidden: false,
  })
  .unwrap()
  wb
}

///|
test "Workbook::rename_table_column: 式を場所で選んだ書き換えで書き、列の名前と見出しのセルを変える" {
  let wb = rename_book()
  let got = wb
    .setup_writer()
    .rename_table_column("t", "B", "Qty", tagging_rewrite())
    .unwrap()
  let text = (sheet : String, a1 : String) => {
    wb.sheet(sheet).unwrap().get(@core.CellRef::parse(a1).unwrap()).unwrap().formula.unwrap().text
  }
  assert_eq(text("S", "C3"), "in(x)")
  assert_eq(text("S", "F3"), "out(x)")
  assert_eq(text("U", "C3"), "out(x)")
  assert_eq(wb.defined_names()[0].formula, "un(x)")
  assert_eq(got.length(), 3)
  let s = wb.sheet("S").unwrap()
  assert_eq(s.tables()[0].columns.map(c => c.name), ["a", "Qty", "c"])
  assert_eq(s.get({ row: 1, col: 2, }).map(c => c.value), Some(Text("Qty")))
  // 大文字と小文字だけの変更も変える
  wb
  .setup_writer()
  .rename_table_column("T", "qty", "QTY", tagging_rewrite())
  .unwrap()
  |> ignore
  assert_eq(s.tables()[0].columns[1].name, "QTY")
  assert_eq(s.get({ row: 1, col: 2, }).map(c => c.value), Some(Text("QTY")))
}

///|
test "Workbook::rename_table_column: 断るときはブックを変えない" {
  // (説明, 表, 前の名前, 新しい名前, 定義された名前の式)
  let cases : Array[(String, String, String, String, String)] = [
    ("表が無い", "X", "a", "z", "x"),
    ("列が無い", "T", "z", "y", "x"),
    ("名前が空", "T", "a", "", "x"),
    ("ほかの列と重なる", "T", "a", "C", "x"),
    ("書き換えられない式がある", "T", "a", "z", "BAD"),
  ]
  for c in cases {
    let wb = rename_book(name_formula=c.4)
    let before = sheet_view(wb.sheet("S").unwrap())
    let tables = wb.sheet("S").unwrap().tables()
    let got = wb
      .setup_writer()
      .rename_table_column(c.1, c.2, c.3, tagging_rewrite())
    assert_true(got is Err(InvalidTable(_, _)), msg=c.0)
    assert_eq(sheet_view(wb.sheet("S").unwrap()), before, msg=c.0)
    assert_eq(wb.sheet("S").unwrap().tables(), tables, msg=c.0)
    assert_eq(wb.defined_names()[0].formula, c.4, msg=c.0)
  }
}

///|
test "panic Calc が書き込み口を取ったブックには、表を足せない" {
  let wb = table_book()
  wb.claim_writer() |> ignore
  wb.add_table("T", table_of("More", "A1:A2", ["a"])) |> ignore
}

///|
test "panic Calc が書き込み口を取ったブックには、名前を足せない" {
  let wb = table_book()
  wb.claim_writer() |> ignore
  wb.add_defined_name({
    name: "More",
    local_sheet: None,
    formula: "1",
    hidden: false,
  })
  |> ignore
}
