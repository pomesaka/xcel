///|
test "author_of: 自分の書き込みは知らせず、名乗りが空なら CLI、ほかはほかの画面" {
  // (名乗り, 期待, 帯の言い方)
  let cases : Array[(String, Author?, String?)] = [
    ("me", None, None),
    ("", Some(Cli), Some("Claude が")),
    ("other", Some(OtherScreen), Some("ほかの画面で")),
  ]
  for c in cases {
    let got = author_of(c.0, "me")
    assert_eq(got, c.1, msg=c.0)
    assert_eq(got.map(a => a.label()), c.2, msg=c.0)
  }
}

///|
test "changed_of_event: 版を上げる event の種類ごとに、変えた所と動きを読む" {
  // (event の種類, data, 期待（シート, 範囲の綴り, 動き）)
  let cases : Array[(@view.ChangeKind, Json, (String, Array[String], Phrase)?)] = [
    (
      CellValues,
      { "sheet": "S", "written": [{ "at": "B2" }, { "at": "C3" }] },
      Some(("S", ["B2", "C3"], After("に書いた"))),
    ),
    (
      Format,
      { "sheet": "S", "range": "A1:B2" },
      Some(("S", ["A1:B2"], After("の書式を変えた"))),
    ),
    (
      Merge,
      { "sheet": "S", "removed": ["A1:B2", "D1:E1"] },
      Some(("S", ["A1:B2", "D1:E1"], After("の結合を変えた"))),
    ),
    (
      Size,
      { "sheet": "S", "axis": "cols", "before": [{ "at": 2, "count": 2 }] },
      Some(("S", ["C〜D列"], After("の大きさを変えた"))),
    ),
    (
      Hidden,
      { "sheet": "S", "axis": "rows", "before": [{ "at": 4, "count": 1 }] },
      Some(("S", ["5〜6行目"], After("の表示と非表示を変えた"))),
    ),
    (
      AutoFilter,
      { "sheet": "S", "filter": { "range": "A1:D9" } },
      Some(("S", ["A1:D9"], After("のフィルターを変えた"))),
    ),
    (
      Lines,
      {
        "sheet": "S",
        "edit": { "axis": "rows", "kind": "insert", "at": 2, "count": 3 },
      },
      Some(("S", ["3〜5行目"], Placed("3行目に3行を挿入した"))),
    ),
    (
      Lines,
      {
        "sheet": "S",
        "edit": { "axis": "cols", "kind": "delete", "at": 1, "count": 4 },
      },
      Some(("S", ["B列"], Placed("B列から4列を削除した"))),
    ),
    (
      Lines,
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
      Some(("S", ["B3:C4"], After("にセルを挿入した"))),
    ),
    (
      Move,
      { "sheet": "S", "to_sheet": "T", "to": "E5:F6" },
      Some(("T", ["E5:F6"], After("へ動かした"))),
    ),
    (
      Sort,
      { "sheet": "S", "range": "A2:C9" },
      Some(("S", ["A2:C9"], After("を並べ替えた"))),
    ),
    (
      Rules,
      { "sheet": "S" },
      Some(("S", [], After("の条件付き書式か入力規則を変えた"))),
    ),
    (
      Sheets,
      { "sheet": "S", "op": "add" },
      Some(("S", [], Named("シート S を足した"))),
    ),
    (
      Sheets,
      { "sheet": "T", "op": "rename", "from": "S" },
      Some(("T", [], Named("シート S の名前を T に変えた"))),
    ),
    (
      Sheets,
      { "sheet": "S", "op": "delete" },
      Some(("S", [], Named("シート S を消した"))),
    ),
    // 直しはいくつかのシートにまたがる。data の sheet のセルだけを光らせる
    (
      Fix,
      {
        "sheet": "S",
        "fixed": [
          { "sheet": "S", "at": "B2" },
          { "sheet": "T", "at": "C3" },
          { "sheet": "S", "at": "D4" },
        ],
      },
      Some(("S", ["B2", "D4"], After("を直した"))),
    ),
    (CellValues, { "written": [] }, None),
  ]
  // 画面が聞く版を上げる event は、どれも上の見本で読める
  for event in @view.sse_events {
    guard event is Changed(kind) else { continue }
    assert_true(
      cases.iter().any(c => c.0 == kind && c.2 is Some(_)),
      msg="見本の無い event: " + event.name(),
    )
  }
  for c in cases {
    let got = changed_of_event(c.0, c.1).map(x => {
      (x.sheet, x.ranges.map(range_text), x.phrase)
    })
    assert_eq(got, c.2, msg=c.0.event_name() + " " + c.1.stringify())
  }
}

///|
/// 種類ごとの、変えた所を読める data の見本（client は付けない）。
fn notice_sample(kind : @view.ChangeKind) -> Json {
  match kind {
    CellValues => { "sheet": "S", "written": [{ "at": "B2" }] }
    Format | Sort | Merge =>
      { "sheet": "S", "range": "A1:B2", "removed": ["A1:B2"] }
    Size | Hidden =>
      { "sheet": "S", "axis": "rows", "before": [{ "at": 4, "count": 1 }] }
    AutoFilter => { "sheet": "S", "filter": { "range": "A1:D9" } }
    Lines =>
      {
        "sheet": "S",
        "edit": { "axis": "rows", "kind": "delete", "at": 2, "count": 1 },
      }
    Move => { "sheet": "S", "to": "E5:F6" }
    Rules => { "sheet": "S" }
    Fix => { "sheet": "S", "fixed": [{ "sheet": "S", "at": "B2" }] }
    Sheets => { "sheet": "S", "op": "add" }
  }
}

///|
test "notice_of_event: ほかの書き手の変更を知らせ、一覧に載るのは CLI のセル、行と列、移動、並べ替えと、値の直しだけ" {
  let listed : Array[@view.ChangeKind] = [CellValues, Lines, Move, Sort]
  for event in @view.sse_events {
    guard event is Changed(kind) else { continue }
    guard notice_sample(kind) is Object(data) else {
      abort("見本がオブジェクトでない")
    }
    let with_client = (client : String) => {
      let j = data.copy()
      j["client"] = Json::string(client)
      notice_of_event(kind, Json::object(j), "me").map(n => (n.author, n.listed))
    }
    let name = event.name()
    // (書き手の名乗り, 期待（書き手, 一覧に載るか）)
    let cases : Array[(String, (Author, Bool)?)] = [
      ("", Some((Cli, listed.contains(kind)))),
      ("other", Some((OtherScreen, false))),
      ("me", None),
    ]
    for c in cases {
      assert_eq(with_client(c.0), c.1, msg=name + " " + c.0)
    }
    // 名乗りの無い data は知らせない
    assert_true(
      notice_of_event(kind, Json::object(data), "me") is None,
      msg=name,
    )
  }
}

///|
test "notice_text: 今のシートなら S! を省き、範囲が 2 つ以上なら件数を書く" {
  let r = (s : String) => @core.Range::parse(s).unwrap()
  let rows = (a : Int32, n : Int32) => {
    changed_of_event(Lines, {
      "sheet": "S",
      "edit": { "axis": "rows", "kind": "insert", "at": a, "count": n },
    }).unwrap()
  }
  let c = (ranges, verb) => {
    sheet: "S",
    ranges,
    phrase: After(verb),
    reachable: true,
  }
  // (変えた所, 今のシート, 書き手の後の文)。書き手の言い方（Author::label）は author_of のテストが見るので、ここでは
  // 書き手の後に空白を挟んで続くことだけを見る
  let cases : Array[(Changed, String, String)] = [
    (
      c([], "の条件付き書式か入力規則を変えた"),
      "S",
      "このシートの条件付き書式か入力規則を変えた",
    ),
    (
      c([], "の条件付き書式か入力規則を変えた"),
      "T",
      "シート S の条件付き書式か入力規則を変えた",
    ),
    (c([r("D4:F9")], "に書いた"), "S", "D4:F9 に書いた"),
    (c([r("D4:F9")], "に書いた"), "T", "S!D4:F9 に書いた"),
    (
      c([r("D4"), r("E5"), r("F6")], "に書いた"),
      "S",
      "D4 など3か所に書いた",
    ),
    (rows(4, 1), "S", "5行目に1行を挿入した"),
    (rows(4, 1), "T", "シート S の5行目に1行を挿入した"),
    (
      changed_of_event(Sheets, { "sheet": "S", "op": "delete" }).unwrap(),
      "T",
      "シート S を消した",
    ),
  ]
  for x in cases {
    for a in [@edit.Cli, @edit.OtherScreen] {
      assert_eq(notice_text(a, x.0, x.1), a.label() + " " + x.2)
    }
  }
}

///|
test "notice_view: 1 件は今のシートで作った文と移る先、2 件からは回数でまとめ、一覧に載る CLI の変更があれば一覧を開く" {
  let n = (author : Author, sheet : String, at : String?, reachable : Bool) => Notice::{
    author,
    listed: author is Cli,
    changed: {
      sheet,
      ranges: match at {
        // 行か列の丸ごと（綴りは parse で読めないので組む）
        Some("260:261") =>
          [
            {
              start: { row: 259, col: 0, },
              end: { row: 260, col: @core.MAX_COLS - 1, },
            },
          ]
        Some("C:D") =>
          [
            {
              start: { row: 0, col: 2, },
              end: { row: @core.MAX_ROWS - 1, col: 3, },
            },
          ]
        Some(a) => [@core.Range::parse(a).unwrap()]
        None => []
      },
      phrase: After("に書いた"),
      reachable,
    },
  }
  let show = (v : (String, (String, NoticeGo)?)?) => {
    v.map(x => (x.0, x.1.map(g => g.0)))
  }
  // (知らせ, 今のシート, 期待（文, ボタンの文）)
  let cases : Array[(Array[Notice], String, (String, String?)?)] = [
    ([], "S", None),
    (
      [n(Cli, "S", Some("A250"), true)],
      "S",
      Some(("Claude が A250 に書いた", Some("A250 へ移る"))),
    ),
    // 積んだ後にほかのシートへ移ったら、どのシートの話かを文に書く
    (
      [n(Cli, "S", Some("A250"), true)],
      "T",
      Some(("Claude が S!A250 に書いた", Some("A250 へ移る"))),
    ),
    (
      [n(Cli, "T", None, true)],
      "S",
      Some(("Claude が シート T に書いた", Some("シートを開く"))),
    ),
    // 行か列の丸ごとは、最初の行か列へ移る
    (
      [n(Cli, "S", Some("260:261"), true)],
      "S",
      Some(
        ("Claude が 260〜261行目に書いた", Some("260行目へ移る")),
      ),
    ),
    (
      [n(Cli, "S", Some("C:D"), true)],
      "S",
      Some(("Claude が C〜D列に書いた", Some("C列へ移る"))),
    ),
    // 消したシートには移れない
    (
      [n(Cli, "T", None, false)],
      "S",
      Some(("Claude が シート T に書いた", None)),
    ),
    (
      [n(Cli, "S", Some("A1"), true), n(Cli, "S", Some("B1"), true)],
      "S",
      Some(("Claude が2回変えた", Some("一覧を開く"))),
    ),
    (
      [
        n(OtherScreen, "S", Some("A1"), true),
        n(OtherScreen, "S", Some("B1"), true),
      ],
      "S",
      Some(("ほかの画面で2回変えた", Some("最後の所へ移る"))),
    ),
    (
      [n(OtherScreen, "S", Some("A1"), true), n(Cli, "S", None, true)],
      "S",
      Some(
        ("Claude とほかの画面で2回変えた", Some("一覧を開く")),
      ),
    ),
    // CLI の大きさや書式の変更（一覧に載らない）だけなら、空の一覧を開かずに最後の所へ移る
    (
      [
        { ..n(Cli, "S", Some("A1"), true), listed: false, },
        { ..n(Cli, "S", Some("B1"), true), listed: false, },
      ],
      "S",
      Some(("Claude が2回変えた", Some("最後の所へ移る"))),
    ),
  ]
  for c in cases {
    assert_eq(show(notice_view(c.0, c.1)), c.2)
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
      flash_seen(sv, c.0, [c.1], 0.0, c.2, 500.0, 300.0, []),
      c.3,
      msg="\{c.0}!\{range_text(c.1)} sy=\{c.2}",
    )
  }
}

///|
test "flash_seen: 札（知らせ、狭い幅の断り）と一部でも重なる行は見えていない" {
  // 既定の行は 20px、列は 75px、列の見出しは 22px。1 行目を固定、5 行目（0 から 4）を隠す。
  // 行 k（k ≥ 5）の canvas の上端は 22 + 20(k-1)
  let sv = SheetView::from_json({
    "name": "S",
    "rows": 0,
    "cols": 0,
    "default_row_height": 15,
    "default_col_width": 10,
    "freeze": [1, 0],
    "hidden_rows": [4],
  })
  let r = (s : String) => @core.Range::parse(s).unwrap()
  // 250〜290 は B13（242〜262）、B14、B15（282〜302）に重なる
  let bottom = [(250.0, 290.0)]
  // (名前, 範囲, 札, 期待)
  let cases : Array[(String, @core.Range, Array[(Double, Double)], Bool)] = [
    ("札の無いとき", r("B13"), [], true),
    ("札の上の端が掛かる行", r("B13"), bottom, false),
    ("札のすぐ上の行", r("B12"), bottom, true),
    ("範囲の一部が札の上に出ている", r("B12:B13"), bottom, true),
    (
      "範囲の見えている所が全部札と重なる",
      r("B13:B40"),
      bottom,
      false,
    ),
    ("固定した行に重なる札", r("A1"), [(30.0, 35.0)], false),
    (
      "続く 2 つの札で覆われる",
      r("B8:B13"),
      [(250.0, 290.0), (150.0, 250.0)],
      false,
    ),
    (
      "2 つの札の間に行が残る",
      r("B8:B13"),
      [(250.0, 290.0), (150.0, 200.0)],
      true,
    ),
  ]
  for c in cases {
    assert_eq(
      flash_seen(sv, "S", [c.1], 0.0, 0.0, 500.0, 300.0, c.2),
      c.3,
      msg=c.0,
    )
  }
}

///|
test "notices_after_clear: 一覧を空にすると Claude の知らせは消え、ほかの画面の知らせは残る" {
  let n = (author : Author) => Notice::{
    author,
    listed: author is Cli,
    changed: {
      sheet: "S",
      ranges: [],
      phrase: After("に書いた"),
      reachable: false,
    },
  }
  // (名前, 知らせの書き手, 残る書き手)
  let cases : Array[(String, Array[Author], Array[Author])] = [
    ("Claude だけ", [Cli, Cli], []),
    ("ほかの画面が混ざる", [Cli, OtherScreen, Cli], [OtherScreen]),
    ("空", [], []),
  ]
  for c in cases {
    assert_eq(notices_after_clear(c.1.map(n)).map(x => x.author), c.2, msg=c.0)
  }
}

///|
test "fix_on_sheet と、直しの知らせが一覧に載るか: 今のシートの分を取り出し、値の直しがあるときだけ一覧に載る" {
  let data : Json = {
    "sheet": "S",
    "client": "",
    "fixed": [
      { "sheet": "S", "at": "B2", "num_fmt": "#,##0" },
      {
        "sheet": "T",
        "at": "C3",
        "before": { "value": " x" },
        "after": { "value": "x" },
      },
    ],
  }
  let t = fix_on_sheet(data, "T")
  assert_eq(field(t, "sheet"), Some(Json::string("T")))
  assert_eq(
    field(t, "written"),
    Some([
      {
        "sheet": "T",
        "at": "C3",
        "before": { "value": " x" },
        "after": { "value": "x" },
      },
    ]),
  )
  // 直しの無いシートでは data のまま
  assert_eq(fix_on_sheet(data, "U"), data)
  let listed = (j : Json) => notice_of_event(Fix, j, "me").map(n => n.listed)
  assert_eq(listed(t), Some(true))
  assert_eq(listed(fix_on_sheet(data, "S")), Some(false))
}
