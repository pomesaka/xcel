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
      Some(("S", ["3:5"], "3行目に3行を挿入した")),
    ),
    (
      "rows",
      {
        "sheet": "S",
        "edit": { "axis": "cols", "kind": "delete", "at": 1, "count": 4 },
      },
      Some(("S", ["B:B"], "B列から4列を削除した")),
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
    (
      "sheets",
      { "sheet": "S", "op": "add" },
      Some(("S", [], "シート S を足した")),
    ),
    (
      "sheets",
      { "sheet": "T", "op": "rename", "from": "S" },
      Some(("T", [], "シート S の名前を T に変えた")),
    ),
    (
      "sheets",
      { "sheet": "S", "op": "delete" },
      Some(("S", [], "シート S を消した")),
    ),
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
test "notice_text: 今のシートなら S! を省き、範囲が 2 つ以上なら件数を書く" {
  let r = (s : String) => @core.Range::parse(s).unwrap()
  let rows = (a : Int32, n : Int32) => {
    changed_of_event("rows", {
      "sheet": "S",
      "edit": { "axis": "rows", "kind": "insert", "at": a, "count": n },
    }).unwrap()
  }
  let c = (ranges, verb) => {
    sheet: "S",
    ranges,
    verb,
    whole: false,
    reachable: true,
  }
  // (変えた所, 今のシート, 期待)
  let cases : Array[(Changed, String, String)] = [
    (
      c([], "の条件付き書式か入力規則を変えた"),
      "S",
      "CLI から このシートの条件付き書式か入力規則を変えた",
    ),
    (
      c([], "の条件付き書式か入力規則を変えた"),
      "T",
      "CLI から シート S の条件付き書式か入力規則を変えた",
    ),
    (c([r("D4:F9")], "に書いた"), "S", "CLI から D4:F9 に書いた"),
    (c([r("D4:F9")], "に書いた"), "T", "CLI から S!D4:F9 に書いた"),
    (
      c([r("D4"), r("E5"), r("F6")], "に書いた"),
      "S",
      "CLI から D4 など3か所 に書いた",
    ),
    (rows(4, 1), "S", "CLI から 5行目に1行を挿入した"),
    (rows(4, 1), "T", "CLI から シート S の5行目に1行を挿入した"),
    (
      changed_of_event("sheets", { "sheet": "S", "op": "delete" }).unwrap(),
      "T",
      "CLI から シート S を消した",
    ),
  ]
  for x in cases {
    assert_eq(notice_text("CLI から", x.0, x.1), x.2)
  }
}

///|
test "notice_view: 1 件は出来事と移る先、2 件からは件数でまとめ、CLI があれば一覧を開く" {
  let n = (label : String, sheet : String, at : String?, reachable : Bool) => Notice::{
    label,
    agent: label == "CLI から",
    text: "\{label} の出来事",
    sheet,
    at: at.map(a => @core.Range::parse(a).unwrap()),
    reachable,
  }
  let show = (v : (String, (String, NoticeGo)?)?) => {
    v.map(x => (x.0, x.1.map(g => g.0)))
  }
  // (知らせ, 期待（文, ボタンの文）)
  let cases : Array[(Array[Notice], (String, String?)?)] = [
    ([], None),
    (
      [n("CLI から", "S", Some("A250"), true)],
      Some(("CLI から の出来事", Some("A250 へ移る"))),
    ),
    (
      [n("CLI から", "T", Some("B2"), true)],
      Some(("CLI から の出来事", Some("T!B2 へ移る"))),
    ),
    (
      [n("CLI から", "T", None, true)],
      Some(("CLI から の出来事", Some("シート T を開く"))),
    ),
    // 消したシートには移れない
    (
      [n("CLI から", "T", None, false)],
      Some(("CLI から の出来事", None)),
    ),
    (
      [
        n("CLI から", "S", Some("A1"), true),
        n("CLI から", "S", Some("B1"), true),
      ],
      Some(("CLI から2か所を変えた", Some("一覧を開く"))),
    ),
    (
      [
        n("ほかの画面で", "S", Some("A1"), true),
        n("ほかの画面で", "S", Some("B1"), true),
      ],
      Some(
        ("ほかの画面で2か所を変えた", Some("最後の所へ移る")),
      ),
    ),
    (
      [
        n("ほかの画面で", "S", Some("A1"), true),
        n("CLI から", "S", None, true),
      ],
      Some(
        (
          "CLI とほかの画面から2か所を変えた",
          Some("一覧を開く"),
        ),
      ),
    ),
  ]
  for c in cases {
    assert_eq(show(notice_view(c.0, "S")), c.1)
  }
}

///|
test "flash_alpha: 1.2 秒は濃いまま、1.8 秒で消える" {
  let cases : Array[(Double, Double)] = [
    (0.0, 1.0),
    (1200.0, 1.0),
    (1500.0, 0.5),
    (1800.0, 0.0),
    (2500.0, 0.0),
  ]
  for c in cases {
    assert_eq(flash_alpha(c.0), c.1, msg=c.0.to_string())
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
