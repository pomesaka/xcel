///|
/// 書式 1 は日付（m/d/yyyy）、書式 2 は "0.0"、書式 3 は読めない番号（東アジアの組み込み 30）。
fn book(
  sheets : Array[(String, Array[(String, @core.Value, Int32)])],
) -> @core.Workbook {
  let wb = @core.Workbook::new()
  wb.styles.cell_formats.push({ num_fmt_id: 14, font_id: 0, fill_id: 0, })
  wb.styles.cell_formats.push({ num_fmt_id: 164, font_id: 0, fill_id: 0, })
  wb.styles.cell_formats.push({ num_fmt_id: 30, font_id: 0, fill_id: 0, })
  wb.styles.set_num_fmt(164, "0.0")
  for sh in sheets {
    let (name, cells) = sh
    let s = @core.Sheet::new(name)
    for c in cells {
      let (a1, v, style) = c
      s
      .set(@core.CellRef::parse(a1).unwrap(), {
        value: v,
        formula: None,
        style,
      })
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
test "先頭の空白の数" {
  let cases = [
    ("abc", 0),
    ("  abc", 2),
    ("\u{3000}\u{3000}abc", 2),
    (" \u{3000}a b", 2),
    ("", 0),
  ]
  for case in cases {
    let (s, want) = case
    assert_eq(@view.leading_spaces(s), want)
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
        ("B6", Empty, 2), // 書式だけの行は出さない
      ],
    ),
  ])
  let s = wb.sheet("WBS").unwrap()
  let t = @view.table(wb, s, header_row=Some(2)).unwrap()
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
      indent: [],
    },
    {
      row_index: 4,
      cells: [
        ("No", FlatNumber(2.0)),
        ("タスク", FlatText("\u{3000}\u{3000}画面")),
        ("開始 (E)", FlatError(NA)),
      ],
      indent: [("タスク", 2)],
    },
  ])
  // 見出しの行を省くと、最初に空でないセルの行（ここではタイトルの行）。
  assert_eq(@view.table(wb, s).unwrap().header_row, 0)
  // 範囲で絞ると、範囲の中の最初の行。
  let r = @core.Range::parse("A3:B5").unwrap()
  let t2 = @view.table(wb, s, range=Some(r)).unwrap()
  assert_eq((t2.header_row, t2.columns.length(), t2.rows.length()), (2, 2, 2))
  assert_eq(@view.table(wb, @core.Sheet::new("empty")), Err(NoHeaderRow))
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
  s.add_merge(@core.Range::parse("A1:B1").unwrap()).unwrap()
  let t = @view.table(wb, s).unwrap()
  assert_eq(t.columns.map(fn(c) { c.header }), [
    "期間", "期間 (B)", "担当",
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
    ("X", "ID", SheetNotFound("X")),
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
  c
  .set(cref("A2"), {
    value: Number(6.0),
    formula: Some(@core.Formula::normal("A1*2")),
    style: 0,
  })
  .unwrap()
  c
  .set(cref("B1"), {
    value: Number(1.0),
    formula: Some({
      text: "TRANSPOSE(A1:A2)",
      kind: Array(@core.Range::parse("B1:C1").unwrap()),
    }),
    style: 0,
  })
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
