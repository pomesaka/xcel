///|
/// 書式 1 は日付（m/d/yyyy）、書式 2 は "0.0"、書式 3 は読めない番号（東アジアの組み込み 30）。
fn book(
  sheets : Array[(String, Array[(String, @core.Value, Int32)])],
) -> @core.Workbook {
  let wb = @core.Workbook::new()
  wb.styles.cell_formats.push(
    @core.CellFormat::new(num_fmt_id=14, font_id=0, fill_id=0),
  )
  wb.styles.cell_formats.push(
    @core.CellFormat::new(num_fmt_id=164, font_id=0, fill_id=0),
  )
  wb.styles.cell_formats.push(
    @core.CellFormat::new(num_fmt_id=30, font_id=0, fill_id=0),
  )
  wb.styles.set_num_fmt(164, "0.0")
  for sh in sheets {
    let (name, cells) = sh
    let s = @core.SheetDraft::new(name)
    for c in cells {
      let (a1, v, style) = c
      s
      .set(@core.CellRef::parse(a1).unwrap(), @core.Cell::new(v, style~))
      .unwrap()
    }
    let _ = wb.add_sheet(s)
  }
  wb
}

///|
fn cref(a1 : String) -> @core.CellRef {
  @core.CellRef::parse(a1).unwrap()
}

///|
test "セルの見え方" {
  let wb = book([
    (
      "S",
      [
        ("A1", Number(45292.0), 1),
        ("A2", Number(45292.75), 1),
        ("A3", Number(1.25), 2),
        ("A4", Number(1.5), 3),
        ("A5", Empty, 2),
        ("A6", Text("x"), 0),
      ],
    ),
  ])
  let s = wb.sheet("S").unwrap()
  // (セル, 表示の文字, 日付, 表示の形式のエラーがあるか)
  let cases : Array[(String, String?, String?, Bool)] = [
    ("A1", Some("1/1/2024"), Some("2024-01-01"), false),
    ("A2", Some("1/1/2024"), Some("2024-01-01T18:00:00"), false),
    ("A3", Some("1.3"), None, false),
    ("A4", Some("1.5"), None, true), // 読めない書式は General で出し、エラーを添える
    ("A5", None, None, false), // 書式だけのセルは出さない
    ("A6", Some("x"), None, false),
    ("B1", None, None, false),
  ]
  for case in cases {
    let (a1, text, date, has_err) = case
    let v = @view.cell_view(wb, s, cref(a1))
    assert_eq(
      (
        a1,
        v.map(fn(v) { v.text }),
        v.bind(fn(v) { v.date }),
        v.bind(fn(v) { v.format_error }) is Some(_),
      ),
      (a1, text, date, has_err),
    )
  }
}

///|
test "表として読む" {
  let wb = book([
    (
      "WBS",
      [
        ("A1", Text("タイトル"), 0),
        ("A3", Text("No"), 0),
        ("B3", Text("タスク"), 0),
        ("C3", Text("開始"), 0),
        ("E3", Text("開始"), 0), // 同じ見出し
        ("A4", Number(1.0), 0),
        ("B4", Text("設計"), 0),
        ("C4", Number(45292.0), 1),
        ("D4", Bool(true), 0),
        ("A5", Number(2.0), 0),
        ("B5", Text("\u{3000}\u{3000}画面"), 0),
        ("E5", Error(NA), 0),
        ("D5", Text(""), 0), // 式の結果が空の文字列のセルは入れない
        ("B6", Empty, 2), // 書式だけの行は出さない
      ],
    ),
  ])
  let s = wb.sheet("WBS").unwrap()
  let t = @view.table(wb, s, header={ first: 2, last: 2, }).unwrap()
  assert_eq(t.columns.map(fn(c) { c.header }), [
    "No", "タスク", "開始", "(D)", "開始 (E)",
  ])
  assert_eq(t.rows, [
    {
      row_index: 3,
      cells: [
        ("No", FlatNumber(1.0)),
        ("タスク", FlatText("設計")),
        ("開始", FlatDate("2024-01-01")),
        ("(D)", FlatBool(true)),
      ],
      levels: [],
    },
    {
      row_index: 4,
      cells: [
        ("No", FlatNumber(2.0)),
        ("タスク", FlatText("\u{3000}\u{3000}画面")),
        ("開始 (E)", FlatError(NA)),
      ],
      levels: [],
    },
  ])
  // 見出しの行を省くと、最初に空でないセルの行（ここではタイトルの行）。
  assert_eq(@view.table(wb, s).unwrap().header, { first: 0, last: 0, })
  // 範囲で絞ると、範囲の中の最初の行。
  let r = @core.Range::parse("A3:B5").unwrap()
  let t2 = @view.table(wb, s, range=r).unwrap()
  assert_eq((t2.header.first, t2.columns.length(), t2.rows.length()), (2, 2, 2))
  assert_eq(
    @view.table(wb, @core.SheetDraft::new("empty").sheet()),
    Err(NoHeaderRow),
  )
  assert_eq(
    @view.table(wb, s, header={ first: 3, last: 2, }).map(_ => ()),
    Err(BadHeaderRows({ first: 3, last: 2, })),
  )
}

///|
test "結合した見出し" {
  let wb = book([
    (
      "S",
      [
        ("A1", Text("期間"), 0),
        ("C1", Text("担当"), 0),
        ("A2", Number(1.0), 0),
        ("B2", Number(2.0), 0),
      ],
    ),
  ])
  let s = wb.sheet("S").unwrap()
  wb.setup_writer().add_merge(s, @core.Range::parse("A1:B1").unwrap()).unwrap()
  let t = @view.table(wb, s).unwrap()
  // 横に結合した見出しは 1 つの欄になる。
  assert_eq(t.columns.map(fn(c) { (c.header, c.from_col, c.to_col) }), [
    ("期間", 0, 1),
    ("担当", 2, 2),
  ])
}

///|
fn wbs(rows : Array[(String, @core.Value, @core.Value)]) -> @core.Workbook {
  let cells = [
    ("A1", @core.Value::Text("ID"), 0),
    ("B1", Text("名前"), 0),
    ("C1", Text("終了"), 0),
  ]
  for i, r in rows {
    let (id, name, fin) = r
    let n = (i + 2).to_string()
    if id != "" {
      cells.push(("A" + n, Text(id), 0))
    }
    cells.push(("B" + n, name, 0))
    cells.push(("C" + n, fin, 1))
  }
  book([("WBS", cells)])
}

///|
test "キーで行を対応させて比べる" {
  let a = wbs([
    ("T1", Text("設計"), Number(45292.0)),
    ("T2", Text("実装"), Number(45300.0)),
    ("T3", Text("試験"), Number(45310.0)),
    ("", Text("メモ"), Empty),
  ])
  // T0 を先頭に挿入（下の行がずれる）、T2 の終了を変え、T3 を消す。
  let b = wbs([
    ("T0", Text("要件"), Number(45290.0)),
    ("T1", Text("設計"), Number(45292.0)),
    ("T2", Text("実装"), Number(45301.0)),
  ])
  let d = @view.diff_keyed(a, b, "WBS", "ID").unwrap()
  assert_eq(d.added.map(fn(r) { (r.key, r.row_index) }), [("T0", 1)])
  assert_eq(d.removed.map(fn(r) { (r.key, r.row_index) }), [("T3", 3)])
  assert_eq(
    d.changed.map(fn(r) {
      (
        r.key,
        r.before_row_index,
        r.after_row_index,
        r.columns.map(fn(c) {
          (
            c.header,
            c.before.bind(fn(v) { v.date }),
            c.after.bind(fn(v) { v.date }),
          )
        }),
      )
    }),
    [("T2", 2, 3, [("終了", Some("2024-01-09"), Some("2024-01-10"))])],
  )
  assert_eq(d.unkeyed_rows_before, [4])
  assert_eq(d.unkeyed_rows_after, [])
  assert_eq(d.duplicate_keys, [])
}

///|
test "キーが重なる行と、列の増減" {
  let a = wbs([("T1", Text("a"), Empty), ("T1", Text("b"), Empty)])
  let b = book([
    (
      "WBS",
      [
        ("A1", Text("ID"), 0),
        ("B1", Text("担当"), 0), // 名前の列の前に挿入
        ("C1", Text("名前"), 0),
        ("A2", Text("T1"), 0),
        ("B2", Text("x"), 0),
        ("C2", Text("a"), 0),
        ("A3", Text("T1"), 0),
        ("C3", Text("c"), 0),
      ],
    ),
  ])
  let d = @view.diff_keyed(a, b, "WBS", "ID").unwrap()
  assert_eq(d.added_columns, ["担当"])
  assert_eq(d.removed_columns, ["終了"])
  assert_eq(d.duplicate_keys, ["T1"])
  // 重なるキーは出た順に対応させる。2 つめの行だけ名前が変わった。
  assert_eq(
    d.changed.map(fn(r) {
      (r.before_row_index, r.columns.map(fn(c) { c.header }))
    }),
    [(2, ["名前"])],
  )
}

///|
test "比べられない指定" {
  let a = wbs([])
  let cases : Array[(String, String, @view.ViewError)] = [
    ("X", "ID", SheetNotFound("X", "a")),
    ("WBS", "番号", KeyNotFound("番号", "a")),
  ]
  for case in cases {
    let (sheet, key, want) = case
    assert_eq(@view.diff_keyed(a, a, sheet, key).map(fn(_) { () }), Err(want))
  }
}

///|
test "位置で比べる" {
  let a = book([
    (
      "S",
      [("A1", Number(1.0), 0), ("B2", Text("x"), 0), ("C3", Number(5.0), 0)],
    ),
    ("Old", [("A1", Number(1.0), 0)]),
  ])
  let b = book([
    (
      "s",
      [
        ("A1", Number(1.0), 0),
        ("B2", Text("y"), 0),
        ("A3", Number(2.0), 0),
        ("C3", Number(5.0), 2),
      ],
    ),
    ("New", []),
  ])
  let d = @view.diff_positional(a, b)
  assert_eq(d.added_sheets, ["New"])
  assert_eq(d.removed_sheets, ["Old"])
  assert_eq(
    d.cells.map(fn(c) {
      (
        c.at.to_a1(),
        c.before.map(fn(v) { v.text }),
        c.after.map(fn(v) { v.text }),
      )
    }),
    [
      ("B2", Some("x"), Some("y")),
      ("A3", None, Some("2")),
      ("C3", Some("5"), Some("5.0")), // 表示の形式だけが変わったセルも出す
    ],
  )
}

///|
test "dump の逃がし方" {
  let cases = [
    ("a\tb", "a\\tb"),
    ("1行\n2行", "1行\\n2行"),
    ("C:\\x", "C:\\\\x"),
    ("\r", "\\r"),
    ("普通", "普通"),
  ]
  for case in cases {
    let (s, want) = case
    assert_eq(@view.escape_field(s), want)
  }
}

///|
test "dump" {
  let wb = book([
    (
      "B\tS",
      [("B1", Text("x\ny"), 0), ("A1", Number(45292.0), 1), ("A2", Empty, 2)],
    ),
    ("C", [("A1", Number(3.0), 0)]),
  ])
  let c = wb.sheet("C").unwrap()
  wb
  .setup_writer()
  .set(
    c,
    cref("A2"),
    @core.Cell::new(Number(6.0), formula=@core.Formula::normal("A1*2")),
  )
  .unwrap()
  wb
  .setup_writer()
  .set(
    c,
    cref("B1"),
    @core.Cell::new(Number(1.0), formula={
      text: "TRANSPOSE(A1:A2)",
      kind: Array(@core.Range::parse("B1:C1").unwrap()),
    }),
  )
  .unwrap()
  let want =
    #|B\tS!A1	1/1/2024
    #|B\tS!B1	x\ny
    #|C!A1	3
    #|C!B1	1	{=TRANSPOSE(A1:A2)}
    #|C!A2	6	=A1*2
    #|
  assert_eq(@view.dump(wb), want)
  // 同じブックなら同じ文字。
  assert_eq(@view.dump(wb), @view.dump(wb))
}

///|
fn merged(wb : @core.Workbook, sheet : String, ranges : Array[String]) -> Unit {
  let s = wb.sheet(sheet).unwrap()
  for r in ranges {
    wb.setup_writer().add_merge(s, @core.Range::parse(r).unwrap()).unwrap()
  }
}

///|
test "見出しを複数の段で読む" {
  let wb = book([
    (
      "S",
      [
        ("A1", Text("期間"), 0), // A1:C1 に結合
        ("A2", Text("x"), 0),
        ("B2", Text("y"), 0),
        ("C2", Text("z"), 0),
        ("D1", Text("No"), 0), // D1:D2 に縦の結合
        ("E2", Text("子"), 0), // 上の段が空
        // F は全段が空
        ("G1", Text("注記"), 0), // 結合していない上の段は親にしない
        ("G2", Text("x"), 0),
        ("H1", Text("期間"), 0), // H1:I1 に結合
        ("H2", Text("x"), 0), // 「期間/x」の 2 回目
        ("A3", Number(1.0), 0),
      ],
    ),
  ])
  merged(wb, "S", ["A1:C1", "D1:D2", "H1:I1"])
  let s = wb.sheet("S").unwrap()
  let t = @view.table(wb, s, header={ first: 0, last: 1, }).unwrap()
  assert_eq(t.columns.map(c => (c.header, c.leaf)), [
    ("期間/x", "x"),
    ("期間/y", "y"),
    ("期間/z", "z"),
    ("No", "No"),
    ("子", "子"),
    ("(F)", ""),
    ("x", "x"),
    ("期間/x (H)", "x"),
  ])
  // 3 段。縦の結合は 1 回だけ数える。
  let wb3 = book([
    (
      "S",
      [
        ("A1", Text("a"), 0), // A1:C1
        ("A2", Text("b"), 0), // A2:B2
        ("A3", Text("c"), 0),
        ("D1", Text("d"), 0), // D1:D3 の縦の結合は最下段の文字として 1 回
        ("A4", Number(1.0), 0),
      ],
    ),
  ])
  merged(wb3, "S", ["A1:C1", "A2:B2", "D1:D3"])
  let t3 = @view.table(wb3, wb3.sheet("S").unwrap(), header={
    first: 0,
    last: 2,
  }).unwrap()
  assert_eq(t3.columns.map(c => c.header), ["a/b/c", "a/b", "a", "d"])
  assert_eq(t3.rows.map(r => r.row_index), [3])
}

///|
test "階層の欄" {
  // B1:E1 に結合した「タスク」。どの列に名前があるかが階層を表す。
  let wb = book([
    (
      "S",
      [
        ("A1", Text("ID"), 0),
        ("B1", Text("タスク"), 0),
        ("F1", Text("担当"), 0),
        ("A2", Text("1"), 0),
        ("B2", Text("設計"), 0),
        ("A3", Text("2"), 0),
        ("E3", Text("詳細"), 0), // 右端
        ("A4", Text("3"), 0),
        ("C4", Text("画面"), 0),
        ("D4", Text("メモ"), 0), // 2 つあれば左を取る
        ("A5", Text("4"), 0),
        ("F5", Text("pm"), 0), // 欄の全列が空
        ("A6", Text("5"), 0),
        ("C6", Text(""), 0), // 空の文字列は値に数えない
        ("D6", Text("試験"), 0),
      ],
    ),
  ])
  merged(wb, "S", ["B1:E1"])
  let t = @view.table(wb, wb.sheet("S").unwrap()).unwrap()
  assert_eq(t.columns.map(c => (c.header, c.from_col, c.to_col)), [
    ("ID", 0, 0),
    ("タスク", 1, 4),
    ("担当", 5, 5),
  ])
  // (ID, タスクの値, levels)
  let got = t.rows.map(r => {
    let task = r.cells.search_by(c => c.0 == "タスク").map(i => r.cells[i].1)
    (r.cells[0].1, task, r.levels)
  })
  assert_eq(got, [
    (FlatText("1"), Some(FlatText("設計")), [("タスク", 0)]),
    (FlatText("2"), Some(FlatText("詳細")), [("タスク", 3)]),
    (FlatText("3"), Some(FlatText("画面")), [("タスク", 1)]),
    (FlatText("4"), None, []),
    (FlatText("5"), Some(FlatText("試験")), [("タスク", 2)]),
  ])
  // 上の段だけの横の結合では欄にしない。
  let wb2 = book([
    (
      "S",
      [
        ("A1", Text("親"), 0),
        ("A2", Text("x"), 0),
        ("B2", Text("y"), 0),
        ("A3", Number(1.0), 0),
      ],
    ),
  ])
  merged(wb2, "S", ["A1:B1"])
  let t2 = @view.table(wb2, wb2.sheet("S").unwrap(), header={
    first: 0,
    last: 1,
  }).unwrap()
  assert_eq(t2.columns.map(c => (c.header, c.from_col, c.to_col)), [
    ("親/x", 0, 0),
    ("親/y", 1, 1),
  ])
  assert_eq(t2.rows[0].levels, [])
}

///|
fn tree(rows : Array[(String, Int32, String)]) -> @core.Workbook {
  let cells = [("A1", @core.Value::Text("ID"), 0), ("B1", Text("タスク"), 0)]
  for i, r in rows {
    let (id, level, name) = r
    let n = (i + 2).to_string()
    cells.push(("A" + n, Text(id), 0))
    cells.push((@core.col_to_letters(1 + level) + n, Text(name), 0))
  }
  let wb = book([("S", cells)])
  merged(wb, "S", ["B1:D1"])
  wb
}

///|
test "階層の欄の差分" {
  let a = tree([("T1", 0, "設計"), ("T2", 1, "画面"), ("T3", 1, "帳票")])
  let b = tree([("T1", 0, "設計"), ("T2", 2, "画面"), ("T3", 2, "帳票2")])
  let d = @view.diff_keyed(a, b, "S", "ID").unwrap()
  assert_eq(
    d.changed.map(r => {
      (
        r.key,
        r.columns.map(c => {
          (
            c.header,
            c.before.map(v => v.text),
            c.after.map(v => v.text),
            c.before_level,
            c.after_level,
          )
        }),
      )
    }),
    [
      // 値は同じで level だけが変わった行も出す
      ("T2", [("タスク", Some("画面"), Some("画面"), Some(1), Some(2))]),
      ("T3", [("タスク", Some("帳票"), Some("帳票2"), Some(1), Some(2))]),
    ],
  )
  // 1 列の欄は level を持たない
  let c = tree([("T1", 0, "設計")])
  let c2 = book([
    (
      "S",
      [
        ("A1", Text("ID"), 0),
        ("B1", Text("名前"), 0),
        ("A2", Text("T1"), 0),
        ("B2", Text("a"), 0),
      ],
    ),
  ])
  let c3 = book([
    (
      "S",
      [
        ("A1", Text("ID"), 0),
        ("B1", Text("名前"), 0),
        ("A2", Text("T1"), 0),
        ("B2", Text("b"), 0),
      ],
    ),
  ])
  let d2 = @view.diff_keyed(c2, c3, "S", "ID").unwrap()
  assert_eq(d2.changed[0].columns.map(c => (c.before_level, c.after_level)), [
    (None, None),
  ])
  assert_eq(@view.diff_keyed(c, c, "S", "ID").unwrap().changed, [])
  // added と removed の行も levels を持つ
  let d3 = @view.diff_keyed(tree([]), c, "S", "ID").unwrap()
  assert_eq(d3.added.map(r => r.levels), [[("タスク", 0)]])
}

///|
test "cell_view は式を画面の綴り（@formula.display_formula）で返す" {
  // cell_view も外す。配列数式でも同じ。
  let wb = book([("S", [])])
  let s = wb.sheet("S").unwrap()
  wb
  .setup_writer()
  .set(
    s,
    cref("A1"),
    @core.Cell::new(Number(1.0), formula={
      text: "_xlfn._xlws.SORT(B1:B2)",
      kind: Array(@core.Range::parse("A1:A2").unwrap()),
    }),
  )
  .unwrap()
  assert_eq(
    @view.cell_view(wb, s, cref("A1")).bind(v => v.formula).map(f => f.text),
    Some("SORT(B1:B2)"),
  )
  // 元のセルの式は変えない
  assert_eq(
    s.get(cref("A1")).bind(c => c.formula).map(f => f.text),
    Some("_xlfn._xlws.SORT(B1:B2)"),
  )
}

///|
test "同じブックの差分は空" {
  let wb = book([
    (
      "S",
      [
        ("A1", Text("ID"), 0),
        ("B1", Text("v"), 0),
        ("A2", Text("k"), 0),
        ("B2", Number(45292.0), 1),
        ("A3", Text("k"), 0), // 重複のキー
        ("B3", Error(NA), 0),
        ("B4", Text(""), 0), // 空のキー
        ("B5", Text("x"), 0),
      ],
    ),
  ])
  let d = @view.diff_keyed(wb, wb, "S", "ID").unwrap()
  assert_eq((d.added, d.removed, d.changed), ([], [], []))
  let p = @view.diff_positional(wb, wb)
  assert_eq((p.added_sheets, p.removed_sheets, p.cells), ([], [], []))
}

///|
/// 2 段の見出し（1 行目は表のタイトルの注記、2 行目が見出し）と、下に別の表を持つシート。
fn two_tables() -> @core.Workbook {
  let wb = book([
    (
      "S",
      [
        ("A1", Text("（自動採番）"), 0), // 結合していない注記は親にしない
        ("A2", Text("ID"), 0),
        ("B2", Text("名前"), 0),
        ("A3", Text("T1"), 0),
        ("B3", Text("a"), 0),
        ("B4", Text("工程"), 0), // キーが 1 行だけ空の行は残す
        ("A5", Text("T2"), 0),
        ("B5", Text("b"), 0),
        ("B6", Text("x"), 0), // ここから 2 行キーが空なので、表はここで終わる
        ("B7", Text("y"), 0),
        ("A8", Text("休日"), 0), // 下の別の表
        ("A9", Number(45292.0), 1),
      ],
    ),
  ])
  wb
}

///|
test "キーを渡すと、キーの欄が 2 行続けて空になった所で表を終える" {
  let wb = two_tables()
  let s = wb.sheet("S").unwrap()
  let h : @view.HeaderRows = { first: 0, last: 1, }
  let t = @view.table(wb, s, header=h, key="ID").unwrap()
  assert_eq(t.columns.map(c => c.header), ["ID", "名前"])
  assert_eq(t.rows.map(r => r.row_index), [2, 3, 4])
  assert_eq(t.end, Some(5))
  // キーを渡さなければ終えない
  let all = @view.table(wb, s, header=h).unwrap()
  assert_eq((all.end, all.rows.length()), (None, 7))
  // 差分も同じ所で終える
  let d = @view.diff_keyed(wb, wb, "S", "ID", header=h).unwrap()
  assert_eq(
    (d.end_before, d.end_after, d.unkeyed_rows_before),
    (Some(5), Some(5), [3]),
  )
}

///|
test "--key は見出しの全体か、一意な最下段の見出しで受ける" {
  let wb = book([
    (
      "S",
      [
        ("A1", Text("予定"), 0), // A1:B1
        ("A2", Text("開始"), 0),
        ("B2", Text("終了"), 0),
        ("C1", Text("実績"), 0), // C1:D1
        ("C2", Text("開始"), 0),
        ("D2", Text("ID"), 0),
        ("A3", Number(1.0), 0),
        ("D3", Text("T1"), 0),
      ],
    ),
  ])
  merged(wb, "S", ["A1:B1", "C1:D1"])
  let s = wb.sheet("S").unwrap()
  let h : @view.HeaderRows = { first: 0, last: 1, }
  let cases : Array[(String, Result[String, @view.ViewError])] = [
    ("実績/ID", Ok("実績/ID")),
    ("ID", Ok("実績/ID")), // 最下段だけで一意
    (
      "開始",
      Err(AmbiguousKey("開始", "", ["予定/開始", "実績/開始"])),
    ),
    ("無い", Err(KeyNotFound("無い", ""))),
  ]
  for c in cases {
    let got = @view.table(wb, s, header=h, key=c.0).map(t => t.rows.length())
    match (got, c.1) {
      (Ok(n), Ok(_)) => assert_eq((c.0, n), (c.0, 1))
      (Err(e), Err(w)) => assert_eq(e, w)
      _ => fail("\{c.0}: got the other side of Ok/Err")
    }
  }
}

///|
test "値として数えないセルと、範囲の始まり" {
  let wb = book([
    (
      "S",
      [
        ("A1", Text("ID"), 0),
        ("B1", Text("タスク"), 0), // B1:C1
        ("A2", Text("T1"), 0),
        ("C2", Text("画面"), 0),
        ("A3", Text("T2"), 0),
        ("A4", Text("T3"), 0),
      ],
    ),
  ])
  merged(wb, "S", ["B1:C1"])
  let s = wb.sheet("S").unwrap()
  // B2 は計算の結果の無い式。値として数えず、右の C2 から取る
  wb
  .setup_writer()
  .set(
    s,
    cref("B2"),
    @core.Cell::new(Empty, formula=@core.Formula::normal("X()")),
  )
  .unwrap()
  let t = @view.table(wb, s).unwrap()
  assert_eq(t.rows[0].cells[1], ("タスク", FlatText("画面")))
  assert_eq(t.rows[0].levels, [("タスク", 1)])
  // 範囲の始まりが見出しより下なら、範囲より上の行は読まない
  let r = @core.Range::parse("A3:C4").unwrap()
  let t2 = @view.table(wb, s, header={ first: 0, last: 0, }, range=r).unwrap()
  assert_eq(t2.rows.map(r => r.row_index), [2, 3])
}

///|
test "キーが計算の結果の無い式なら、空と数えず表を続ける" {
  let wb = book([
    (
      "S",
      [
        ("A1", Text("ID"), 0),
        ("B1", Text("名前"), 0),
        ("B2", Text("a"), 0),
        ("B3", Text("b"), 0),
        ("B4", Text("c"), 0),
      ],
    ),
  ])
  let s = wb.sheet("S").unwrap()
  for a1 in ["A2", "A3", "A4"] {
    wb
    .setup_writer()
    .set(
      s,
      cref(a1),
      @core.Cell::new(Empty, formula=@core.Formula::normal("ROW()")),
    )
    .unwrap()
  }
  let d = @view.diff_keyed(wb, wb, "S", "ID").unwrap()
  assert_eq(d.end_before, None)
  assert_eq(d.uncomputed_keys_before, [1, 2, 3])
  assert_eq(d.unkeyed_rows_before, [1, 2, 3])
}

///|
test "見出しの綴りを足しても重なれば番号を足す" {
  let wb = book([
    (
      "S",
      [
        ("A1", Text("開始"), 0),
        ("B1", Text("開始 (C)"), 0),
        ("C1", Text("開始"), 0),
        ("A2", Number(1.0), 0),
      ],
    ),
  ])
  let t = @view.table(wb, wb.sheet("S").unwrap()).unwrap()
  assert_eq(t.columns.map(c => c.header), [
    "開始", "開始 (C)", "開始 (C 2)",
  ])
}

///|
/// ID、数、数を 2 倍する式（計算の結果を持つ）の表。rows は (ID, 数)。
fn priced(rows : Array[(String, Double)]) -> @core.Workbook {
  let cells : Array[(String, @core.Value, Int32)] = [
    ("A1", Text("ID"), 0),
    ("B1", Text("数"), 0),
    ("C1", Text("倍"), 0),
  ]
  for i, r in rows {
    let n = (i + 2).to_string()
    cells.push(("A" + n, Text(r.0), 0))
    cells.push(("B" + n, Number(r.1), 0))
    cells.push(("C" + n, Number(r.1 * 2.0), 0))
  }
  let wb = book([("S", cells)])
  let s = wb.sheet("S").unwrap()
  for i in 0..<rows.length() {
    let at = cref("C" + (i + 2).to_string())
    let c = s.get(at).unwrap()
    wb
    .setup_writer()
    .set(s, at, c.with_formula(Some(@core.Formula::normal("B\{i + 2}*2"))))
    .unwrap()
  }
  wb
}

///|
test "行を挿入した版との差分は、挿入した行だけを added に出す" {
  let a = priced([("T1", 1.0), ("T2", 2.0), ("T3", 3.0)])
  // T2 の上に 1 行入れる。下の行の式は参照の行がずれる（B3*2 が B4*2 になる）
  let b = priced([("T1", 1.0), ("T9", 9.0), ("T2", 2.0), ("T3", 3.0)])
  let d = @view.diff_keyed(a, b, "S", "ID").unwrap()
  assert_eq(d.added.map(r => (r.key, r.row_index)), [("T9", 2)])
  assert_eq(d.removed.length(), 0)
  assert_eq(d.changed.map(c => c.key), [])
}

///|
test "キーがエラーの値の行は対応に使わず、error_keys に入れる" {
  let a = priced([("T1", 1.0), ("T2", 2.0)])
  let b = priced([("T1", 1.0), ("T2", 2.0)])
  let s = b.sheet("S").unwrap()
  for a1 in ["A2", "A3"] {
    b.setup_writer().set(s, cref(a1), @core.Cell::new(Error(Value))).unwrap()
  }
  let d = @view.diff_keyed(a, b, "S", "ID").unwrap()
  assert_eq(d.error_keys_after, [1, 2])
  assert_eq(d.unkeyed_rows_after, [1, 2])
  assert_eq(d.duplicate_keys, [])
  assert_eq(d.added.length(), 0)
  // a の行は b に同じキーが無いが、b のキーが使えなくなっただけかもしれないので removed に入れない
  assert_eq(d.removed.length(), 0)
  assert_eq(d.unmatched_before.map(r => r.key), ["T1", "T2"])
  assert_eq(d.unmatched_after.length(), 0)
  // 向きを変えると added でなく unmatched_after
  let d2 = @view.diff_keyed(b, a, "S", "ID").unwrap()
  assert_eq((d2.added.length(), d2.unmatched_after.length()), (0, 2))
}

///|
test "最下段が空なら、親でない上の段の文字を子の名前にする" {
  let wb = book([
    (
      "S",
      [
        ("A1", Text("ID"), 0), // 縦に結合せず、上の段にだけ書いた見出し
        ("B1", Text("予定"), 0), // B1:C1
        ("B2", Text("開始"), 0),
        ("C2", Text("終了"), 0),
        ("D1", Text("計画"), 0), // D1:E1 と D2:E2 の別々の結合が同じ文字を持つ
        ("D2", Text("計画"), 0),
        ("F1", Text("期間"), 0), // F1:G1。最下段が空でも親を子にしない
        ("A3", Text("T1"), 0),
        ("B3", Number(1.0), 0),
      ],
    ),
  ])
  merged(wb, "S", ["B1:C1", "D1:E1", "D2:E2", "F1:G1"])
  let s = wb.sheet("S").unwrap()
  let h : @view.HeaderRows = { first: 0, last: 1, }
  let t = @view.table(wb, s, header=h, key="ID").unwrap()
  assert_eq(t.columns.map(c => (c.header, c.leaf)), [
    ("ID", "ID"),
    ("予定/開始", "開始"),
    ("予定/終了", "終了"),
    ("計画/計画", "計画"),
    ("期間", ""), // 子の無い親は親の文字だけ
  ])
  assert_eq(t.key, Some("ID"))
  // 子の名前で渡しても、key は見出しの全体
  assert_eq(
    @view.table(wb, s, header=h, key="開始").unwrap().key,
    Some("予定/開始"),
  )
}

///|
test "text_table: table と同じ見出しと行を、表示の文字で読む" {
  let wb = book([
    (
      "S",
      [
        ("A1", Text("No"), 0),
        ("B1", Text("開始"), 0),
        ("C1", Text("数"), 0),
        ("D1", Text("印"), 0),
        ("A2", Number(1.0), 0),
        ("B2", Number(45292.0), 1),
        ("C2", Number(1.25), 2),
        ("D2", Bool(true), 0),
        ("A3", Number(2.0), 0),
        ("C3", Number(1.5), 3), // 読めない書式は General
        ("D3", Error(NA), 0),
        ("A4", Text(""), 0), // 空の文字列だけの行は入れない
        ("B5", Empty, 2), // 書式だけの行は入れない
        ("A6", Text("\u{3000}x"), 0), // 先頭の全角空白は削らない
      ],
    ),
  ])
  let s = wb.sheet("S").unwrap()
  let t = @view.text_table(wb, s).unwrap()
  assert_eq(t, {
    head: ["No", "開始", "数", "印"],
    rows: [
      ["1", "1/1/2024", "1.3", "TRUE"],
      ["2", "", "1.5", "#N/A"],
      ["\u{3000}x", "", "", ""],
    ],
  })
  assert_eq(t.head, @view.table(wb, s).unwrap().columns.map(c => c.header))
}

///|
test "text_table: 断る場合は table と同じ" {
  let wb = book([("S", [("A1", Text("ID"), 0), ("B1", Text("ID"), 0)])])
  let s = wb.sheet("S").unwrap()
  let cases : Array[
    (String, Result[Unit, @view.ViewError], Result[Unit, @view.ViewError]),
  ] = [
    (
      "空のシート",
      @view.text_table(wb, @core.SheetDraft::new("e").sheet()).map(_ => ()),
      @view.table(wb, @core.SheetDraft::new("e").sheet()).map(_ => ()),
    ),
    (
      "逆の段",
      @view.text_table(wb, s, header={ first: 1, last: 0, }).map(_ => ()),
      @view.table(wb, s, header={ first: 1, last: 0, }).map(_ => ()),
    ),
    (
      "無いキー",
      @view.text_table(wb, s, key="X").map(_ => ()),
      @view.table(wb, s, key="X").map(_ => ()),
    ),
  ]
  for c in cases {
    assert_true(c.1 is Err(_), msg=c.0)
    assert_eq(c.1, c.2, msg=c.0)
  }
}

///|
test "text_table: 複数の列にまたがる欄は level の数だけ全角の空白で字下げし、キーで表を終える" {
  let wb = book([
    (
      "S",
      [
        ("A1", Text("ID"), 0),
        ("B1", Text("名前"), 0),
        ("A2", Text("1"), 0),
        ("B2", Text("全体"), 0),
        ("A3", Text("2"), 0),
        ("C3", Text("画面"), 0),
        ("A4", Text("3"), 0),
        ("E4", Text("詳細"), 0),
        ("B7", Text("表の外"), 0), // キーが 2 行続けて空の後
      ],
    ),
  ])
  let s = wb.sheet("S").unwrap()
  wb.setup_writer().add_merge(s, @core.Range::parse("B1:E1").unwrap()).unwrap()
  let t = @view.text_table(wb, s, key="ID").unwrap()
  assert_eq(t, {
    head: ["ID", "名前"],
    rows: [
      ["1", "全体"],
      ["2", "\u{3000}画面"],
      ["3", "\u{3000}\u{3000}\u{3000}詳細"],
    ],
  })
}

///|
test "TextTable::to_xwb_json: type、head、rows だけ" {
  let cases : Array[(@view.TextTable, String)] = [
    (
      { head: ["a", "b"], rows: [["1", ""]], },
      "{\"type\":\"table\",\"head\":[\"a\",\"b\"],\"rows\":[[\"1\",\"\"]]}",
    ),
    (
      { head: ["a"], rows: [], },
      "{\"type\":\"table\",\"head\":[\"a\"],\"rows\":[]}",
    ),
  ]
  for c in cases {
    assert_eq(c.0.to_xwb_json().stringify(), c.1)
  }
}

///|
test "HeaderRows::parse: 1 から数える N か N:M を 0 からの段にし、読めない綴りと逆の段を断る" {
  let cases : Array[(String, Result[@view.HeaderRows, @view.HeaderRowsError])] = [
    ("3", Ok({ first: 2, last: 2, })),
    ("3:4", Ok({ first: 2, last: 3, })),
    ("4:3", Err(Reversed)),
    ("0", Err(BadRow("0"))),
    ("+3", Err(BadRow("+3"))),
    ("0x3", Err(BadRow("0x3"))),
    ("2:", Err(BadRow(""))),
    ("", Err(BadRow(""))),
    ("1048577", Err(BadRow("1048577"))),
    ("1048576", Ok({ first: 1048575, last: 1048575, })),
  ]
  for c in cases {
    assert_eq(@view.HeaderRows::parse(c.0), c.1, msg=c.0)
  }
}

///|
test "entry_shown: 中身をセルの今の表示の形式で見せる" {
  let wb = book([
    (
      "S",
      [
        ("A1", Number(45292.0), 1),
        ("A2", Number(1.25), 2),
        ("A3", Number(1.5), 3),
      ],
    ),
  ])
  let s = wb.sheet("S").unwrap()
  // (セル, 中身, 見せる文字)
  let cases : Array[(String, @view.Entry, String)] = [
    ("A1", Value(Number(45293.0)), "1/2/2024"), // 日付の形式のセルは、別の数も日付で
    ("A1", Value(Empty), ""),
    ("A1", Value(Text("x")), "x"),
    ("A2", Value(Number(2.25)), "2.3"),
    ("A3", Value(Number(1.5)), "1.5"), // 読めない形式は General
    ("B9", Value(Number(46361.0)), "46361"), // セルが無ければ標準
    ("A1", Formula("A2+1"), "=A2+1"),
  ]
  for c in cases {
    assert_eq(@view.entry_shown(wb, s, cref(c.0), c.1), c.2, msg=c.0)
  }
}
