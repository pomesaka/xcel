///|
test "writer_label: 自分の書き込みは知らせず、CLI は「CLI から」、ほかの画面は「ほかの画面で」" {
  assert_eq(writer_label("me", "me"), None)
  assert_eq(writer_label("", "me"), Some("CLI から"))
  assert_eq(writer_label("other", "me"), Some("ほかの画面で"))
}

///|
test "changed_of_event: 版を上げる event の種類ごとに、変えた所と動きを読む" {
  // (event の名前, data, 期待（シート, 範囲の綴り, 動き）)
  let cases : Array[(String, Json, (String, Array[String], String)?)] = [
    (
      "change",
      { "sheet": "S", "written": [{ "at": "B2" }, { "at": "C3" }] },
      Some(("S", ["B2", "C3"], "に書いた")),
    ),
    (
      "format",
      { "sheet": "S", "range": "A1:B2" },
      Some(("S", ["A1:B2"], "の書式を変えた")),
    ),
    (
      "merge",
      { "sheet": "S", "removed": ["A1:B2", "D1:E1"] },
      Some(("S", ["A1:B2", "D1:E1"], "の結合を変えた")),
    ),
    (
      "size",
      { "sheet": "S", "axis": "cols", "before": [{ "at": 2, "count": 2 }] },
      Some(("S", ["C:D"], "の大きさを変えた")),
    ),
    (
      "hidden",
      { "sheet": "S", "axis": "rows", "before": [{ "at": 4, "count": 1 }] },
      Some(("S", ["5:6"], "の表示と非表示を変えた")),
    ),
    (
      "autofilter",
      { "sheet": "S", "filter": { "range": "A1:D9" } },
      Some(("S", ["A1:D9"], "のフィルターを変えた")),
    ),
    (
      "rows",
      {
        "sheet": "S",
        "edit": { "axis": "rows", "kind": "insert", "at": 2, "count": 3 },
      },
      Some(("S", ["3:5"], "に行を挿入した")),
    ),
    (
      "rows",
      {
        "sheet": "S",
        "edit": { "axis": "cols", "kind": "delete", "at": 1, "count": 4 },
      },
      Some(("S", ["B:B"], "で列を削除した")),
    ),
    (
      "rows",
      {
        "sheet": "S",
        "edit": {
          "axis": "rows",
          "kind": "insert",
          "at": 2,
          "count": 2,
          "across": { "first": 1, "last": 2 },
        },
      },
      Some(("S", ["B3:C4"], "にセルを挿入した")),
    ),
    (
      "move",
      { "sheet": "S", "to_sheet": "T", "to": "E5:F6" },
      Some(("T", ["E5:F6"], "へ動かした")),
    ),
    (
      "sort",
      { "sheet": "S", "range": "A2:C9" },
      Some(("S", ["A2:C9"], "を並べ替えた")),
    ),
    (
      "rules",
      { "sheet": "S" },
      Some(("S", [], "の条件付き書式か入力規則を変えた")),
    ),
    ("sheets", { "sheet": "S" }, Some(("S", [], "を変えた"))),
    ("saved", { "sheet": "S" }, None),
    ("change", { "written": [] }, None),
  ]
  // 画面が聞く版を上げる event は、どれも上の見本で読める
  for name in change_event_names {
    assert_true(
      cases.iter().any(c => c.0 == name && c.2 is Some(_)),
      msg="見本の無い event: " + name,
    )
  }
  for c in cases {
    let got = changed_of_event(c.0, c.1).map(x => {
      (x.sheet, x.ranges.map(range_text), x.verb)
    })
    assert_eq(got, c.2, msg=c.0 + " " + c.1.stringify())
  }
}

///|
test "notice_text: 範囲の数ごとの帯の文" {
  let r = (s : String) => @core.Range::parse(s).unwrap()
  // (範囲, 場所の後ろ, 期待)
  let cases : Array[(Array[@core.Range], String, String)] = [
    (
      [],
      "の条件付き書式か入力規則を変えた",
      "CLI から シート S の条件付き書式か入力規則を変えた",
    ),
    ([], "を変えた", "CLI から シート S を変えた"),
    ([r("D4:F9")], "に書いた", "CLI から S!D4:F9 に書いた"),
    ([r("D4"), r("E5")], "に書いた", "CLI から S!D4 ほかに書いた"),
    (
      [
        @core.Range::{
          start: { row: 2, col: 0, },
          end: { row: 4, col: @core.MAX_COLS - 1, },
        },
      ],
      "に行を挿入した",
      "CLI から S!3:5 に行を挿入した",
    ),
  ]
  for c in cases {
    assert_eq(
      notice_text("CLI から", { sheet: "S", ranges: c.0, verb: c.1, }),
      c.2,
    )
  }
}

///|
test "flash_ranges: 上限を超えたら全部を囲む 1 つにまとめる" {
  let cell = (row : Int32, col : Int32) => @core.Range::{
    start: { row, col, },
    end: { row, col, },
  }
  let few = [cell(1, 1), cell(3, 2)]
  assert_eq(flash_ranges(few), few)
  let many = Array::makei(flash_range_limit + 1, i => cell(i, i % 3))
  assert_eq(flash_ranges(many).map(range_text), ["A1:C65"])
}

///|
test "flash_seen: 固定した行と列の下、隠した行、画面の外、別のシートは見えていない" {
  // 既定の行は 20px、列は 75px。1 行目と A 列を固定、5 行目（0 から 4）を隠す
  let sv = SheetView::from_json({
    "name": "S",
    "rows": 0,
    "cols": 0,
    "default_row_height": 15,
    "default_col_width": 10,
    "freeze": [1, 1],
    "hidden_rows": [4],
  })
  let r = (s : String) => @core.Range::parse(s).unwrap()
  // (シート, 範囲, 縦のスクロール, 期待)
  let cases : Array[(String, @core.Range, Double, Bool)] = [
    ("S", r("B2"), 0.0, true),
    // 40px 下へスクロールすると、B2 は固定した 1 行目の下に隠れる
    ("S", r("B2"), 40.0, false),
    ("S", r("A1"), 400.0, true),
    ("S", r("J50"), 0.0, false),
    ("T", r("B2"), 0.0, false),
    ("S", line_range(Rows, 4, 1, None), 0.0, false),
    ("S", line_range(Rows, 4, 2, None), 0.0, true),
    ("S", r("B2000"), 0.0, false),
  ]
  for c in cases {
    assert_eq(
      flash_seen(sv, c.0, [c.1], 0.0, c.2, 500.0, 300.0),
      c.3,
      msg="\{c.0}!\{range_text(c.1)} sy=\{c.2}",
    )
  }
}
