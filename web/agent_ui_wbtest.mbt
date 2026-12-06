///|
test "agent_writes_of: 1 セルの書き込みは「前 → 後」、消した帯は「削除した」で、移る先は左上か境" {
  let j : Json = {
    "changes": [
      {
        "sheet": "S",
        "at": "A250",
        "before": { "value": 1 },
        "after": { "value": 2 },
        "version": 1,
      },
      {
        "sheet": "S",
        "at": "B2",
        "before": { "value": Json::null() },
        "after": { "formula": "SUM(A1:A3)" },
        "version": 2,
      },
      {
        "sheet": "T",
        "at": "C3",
        "before": { "value": "x" },
        "after": { "value": true },
        "version": 3,
      },
    ],
    "removed": [
      { "sheet": "S", "range": "3:5", "version": 4 },
      { "sheet": "S", "range": "B:C", "version": 5 },
      { "sheet": "S", "range": "250:250", "version": 6 },
      { "sheet": "S", "range": "B2:C4", "version": 7 },
    ],
  }
  assert_eq(
    agent_writes_of(j).map(w => {
      (w.place(), w.what(), w.at().map(a => a.to_a1()))
    }),
    [
      ("S!B2:C4", "削除した", Some("B2")),
      ("S!250行目", "削除した", Some("A250")),
      ("S!B〜C列", "削除した", Some("B1")),
      ("S!3〜5行目", "削除した", Some("A3")),
      ("T!C3", "x → TRUE", Some("C3")),
      ("S!B2", "空 → =SUM(A1:A3)", Some("B2")),
      ("S!A250", "1 → 2", Some("A250")),
    ],
  )
}

///|
test "agent_writes_of: 同じ版の変更は 1 行にまとめ、新しい版から並べ、シートごとに分ける" {
  let cell = (sheet : String, at : String, v : Int32) => {
    let c : Json = {
      "sheet": sheet,
      "at": at,
      "before": { "value": Json::null() },
      "after": { "value": 1 },
      "version": v.to_double(),
    }
    c
  }
  // (名前, changes, removed, 期待の（場所, 何をしたか, 開けるか, セルの数）)
  let cases : Array[
    (String, Array[Json], Array[Json], Array[(String, String, Bool, Int32)]),
  ] = [
    (
      "1 回の書き込みの 3 セルは囲む範囲の 1 行",
      [cell("S", "A1", 2), cell("S", "C1", 2), cell("S", "B3", 2)],
      [],
      [("S!A1:C3", "3 セル", true, 3)],
    ),
    (
      "版の新しい書き込みが上",
      [cell("S", "A1", 2), cell("S", "A2", 5), cell("S", "A3", 5)],
      [],
      [("S!A2:A3", "2 セル", true, 2), ("S!A1", "空 → 1", false, 1)],
    ),
    (
      "シートをまたぐ同じ版は、シートごとの行",
      [cell("S", "A1", 3), cell("T", "B2", 3)],
      [],
      [("S!A1", "空 → 1", false, 1), ("T!B2", "空 → 1", false, 1)],
    ),
    (
      "削除と同じ版で変わった式は、削除の行を開くと見える",
      [cell("S", "D9", 4)],
      [{ "sheet": "S", "range": "3:5", "version": 4 }],
      [("S!3〜5行目", "削除した", true, 1)],
    ),
    (
      "版の無い返事（古いサーバー）は 1 つにまとまる",
      [
        { "sheet": "S", "at": "A1", "before": {}, "after": { "value": 1 } },
        { "sheet": "S", "at": "A2", "before": {}, "after": { "value": 1 } },
      ],
      [],
      [("S!A1:A2", "2 セル", true, 2)],
    ),
  ]
  for c in cases {
    let j : Json = { "changes": Json::array(c.1), "removed": Json::array(c.2) }
    assert_eq(
      agent_writes_of(j).map(w => {
        (w.place(), w.what(), w.expandable(), w.cells.length())
      }),
      c.3,
      msg=c.0,
    )
  }
}

///|
test "AgentPanel::model: 開いた行だけにセルを入れ、上限を超えた分は more に数える" {
  let changes = Array::makei(agent_cells_shown + 5, i => {
    let c : Json = {
      "sheet": "S",
      "at": "A\{i + 1}",
      "before": { "value": Json::null() },
      "after": { "value": i.to_double() },
      "version": 7,
    }
    c
  })
  let p = AgentPanel::new()
  p.load = Ready(
    agent_writes_of({ "changes": Json::array(changes), "removed": [] }),
  )
  p.writes = 1
  let row = (m : Json) => {
    guard m is Object({ "rows": Array([r]), .. }) else { abort("1 行") }
    r
  }
  let closed = row(p.model(open=true))
  assert_eq(field(closed, "cells"), Some(Json::array([])))
  assert_eq(field(closed, "what"), Some(Json::string("205 セル")))
  p.opened.push("7\tS")
  let opened = row(p.model(open=true))
  assert_eq(field(opened, "expanded"), Some(Json::boolean(true)))
  match field(opened, "cells") {
    Some(Array(a)) => assert_eq(a.length(), agent_cells_shown)
    _ => abort("cells")
  }
  assert_eq(field(opened, "more"), Some(Json::number(5.0)))
  assert_eq(field(p.model(open=false), "count"), Some(Json::number(1.0)))
}

///|
test "agent_event: 件数は届いた agent_writes にし、一覧は開いている間だけ、件数が変わるか CLI の変更で読み直す" {
  // (名前, 今の件数, 届いた数, CLI か, 開いているか, 期待の（件数, 読み直すか）)
  let cases : Array[(String, Int32, Int32?, Bool, Bool, (Int32, Bool))] = [
    (
      "閉じている間は件数だけ変える",
      0,
      Some(3),
      true,
      false,
      (3, false),
    ),
    (
      "開いていて件数が変わったら読む",
      0,
      Some(3),
      false,
      true,
      (3, true),
    ),
    (
      "開いていて CLI の変更なら、件数が同じでも読む（同じセルを書き直した）",
      3,
      Some(3),
      true,
      true,
      (3, true),
    ),
    (
      "開いていても、人の変更で件数が同じなら読まない",
      3,
      Some(3),
      false,
      true,
      (3, false),
    ),
    ("見たの後の 0", 3, Some(0), false, false, (0, false)),
    (
      "数の無い data は今の件数のまま",
      2,
      None,
      false,
      true,
      (2, false),
    ),
  ]
  for c in cases {
    assert_eq(agent_event(c.1, c.2, cli=c.3, open=c.4), c.5, msg=c.0)
  }
}
