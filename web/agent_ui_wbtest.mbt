///|
test "agent_rows_of: 1 セルの書き込みは「前 → 後」、消した帯は「削除した」で、移る先は左上か境" {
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
    agent_rows_of(j)
    .unwrap()
    .map(w => (w.place(), w.what(), w.at().map(a => a.to_a1()))),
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
test "agent_rows_of: 同じ版の変更は 1 行にまとめ、新しい版から並べ、シートごとに分ける" {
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
      "シートをまたぐ同じ版は 1 行で、場所は最初のシートとほかのシートの数",
      [cell("S", "A1", 3), cell("S", "B2", 3), cell("T", "B2", 3)],
      [],
      [("S!A1:B2 ほか 1 シート", "3 セル", true, 3)],
    ),
    (
      "削除と同じ版で別のシートの式が変わったら、削除のシートの行",
      [cell("S", "D9", 4)],
      [{ "sheet": "T", "range": "3:5", "version": 4 }],
      [("T!3〜5行目 ほか 1 シート", "削除した", true, 1)],
    ),
    (
      "削除と同じ版で変わった式は、削除の行を開くと見える",
      [cell("S", "D9", 4)],
      [{ "sheet": "S", "range": "3:5", "version": 4 }],
      [("S!3〜5行目", "削除した", true, 1)],
    ),
  ]
  for c in cases {
    let j : Json = { "changes": Json::array(c.1), "removed": Json::array(c.2) }
    assert_eq(
      agent_rows_of(j)
      .unwrap()
      .map(w => (w.place(), w.what(), w.expandable(), w.cells.length())),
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
    agent_rows_of({ "changes": Json::array(changes), "removed": [] }).unwrap(),
  )
  p.writes = 1
  let row = (m : Json) => {
    guard m is Object({ "rows": Array([r]), .. }) else { abort("1 行") }
    r
  }
  let closed = row(p.model(open=true))
  assert_eq(field(closed, "cells"), Some(Json::array([])))
  assert_eq(field(closed, "what"), Some(Json::string("205 セル")))
  p.opened.push("7")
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
test "agent_event: 件数は届いた agent_writes にし、一覧は開いている間だけ読み直す" {
  // (名前, 今の件数, 届いた数, 開いているか, 期待の（件数, 読み直すか）)
  let cases : Array[(String, Int32, Int32?, Bool, (Int32, Bool))] = [
    (
      "閉じている間は件数だけ変える",
      0,
      Some(3),
      false,
      (3, false),
    ),
    (
      "開いていて件数が変わったら読む",
      0,
      Some(3),
      true,
      (3, true),
    ),
    (
      "開いていれば、件数が同じでも読む（人が複数セルの書き込みの 1 セルを上書きした）",
      3,
      Some(3),
      true,
      (3, true),
    ),
    ("見たの後の 0", 3, Some(0), false, (0, false)),
    ("数の無い data は今の件数のまま", 2, None, false, (2, false)),
  ]
  for c in cases {
    assert_eq(agent_event(c.1, c.2, open=c.3), c.4, msg=c.0)
  }
}

///|
test "agent_rows_of: version の無い件があれば読めないとする（別々の書き込みを 1 行にまとめない）" {
  let cases : Array[(String, Json)] = [
    (
      "changes",
      {
        "changes": [
          { "sheet": "S", "at": "A1", "before": {}, "after": { "value": 1 } },
        ],
        "removed": [],
      },
    ),
    (
      "removed",
      { "changes": [], "removed": [{ "sheet": "S", "range": "3:5" }] },
    ),
  ]
  for c in cases {
    assert_true(agent_rows_of(c.1) is None, msg=c.0)
  }
}

///|
test "AgentPanel::model: シートをまたぐ書き込みを開くと、ほかのシートのセルにはシートの名前を付ける" {
  let cell = (sheet : String, at : String) => {
    let c : Json = {
      "sheet": sheet,
      "at": at,
      "before": { "value": Json::null() },
      "after": { "value": 1 },
      "version": 3,
    }
    c
  }
  let p = AgentPanel::new()
  p.load = Ready(
    agent_rows_of({
      "changes": [cell("S", "A1"), cell("S", "B2"), cell("T", "B2")],
      "removed": [],
    }).unwrap(),
  )
  p.opened.push("3")
  guard p.model(open=true) is Object({ "rows": Array([r]), .. }) else {
    abort("1 行")
  }
  guard field(r, "cells") is Some(Array(cells)) else { abort("cells") }
  assert_eq(cells.map(c => field(c, "place")), [
    Some(Json::string("A1")),
    Some(Json::string("B2")),
    Some(Json::string("T!B2")),
  ])
}

///|
test "no_undo_hint: 戻す歩が無く Claude の変更があるときだけ、一覧から戻せると言う" {
  // (名前, 元に戻すか, 捨てた歩, Claude の書き込みの数, 出すか)
  let cases : Array[(String, Bool, Int32, Int32, Bool)] = [
    ("Claude の変更がある", true, 0, 2, true),
    ("Claude の変更が無い", true, 0, 0, false),
    ("やり直す", false, 0, 2, false),
    ("歩を捨てた（その断りが出る）", true, 1, 2, false),
  ]
  for c in cases {
    assert_eq(no_undo_hint(c.1, c.2, c.3) is Some(_), c.4, msg=c.0)
  }
}

///|
test "revert_body: 1 つのシートのセルだけの書き込みを、before へ after の expect 付きで戻す本文にする" {
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  // 前が before で、操作が op のセル
  let with_op = (
    sheet : String,
    a : String,
    before : @view.RecordedEntry,
    op : @view.WriteOp?,
  ) => AgentCell::{
    sheet,
    at: at(a),
    what: "",
    before,
    after: Formula("A1+1"),
    op,
  }
  let plain = Some(@view.WriteOp::SetCells(styled=false))
  let with_before = (sheet : String, a : String, before : @view.RecordedEntry) => {
    with_op(sheet, a, before, plain)
  }
  let cell = (sheet : String, a : String) => with_before(sheet, a, Value(Empty))
  let w = (removed : (String, @core.Range?)?, cells : Array[AgentCell]) => AgentWrite::{
    version: 3,
    sheet: "S",
    removed,
    cells,
  }
  // (名前, 行, 本文の JSON。戻せないなら None)
  let cases : Array[(String, AgentWrite, String?)] = [
    (
      "2 セル",
      w(None, [cell("S", "A2"), cell("S", "B2")]),
      Some(
        "{\"sheet\":\"S\",\"cells\":[{\"at\":\"A2\",\"value\":null,\"expect\":{\"formula\":\"A1+1\"}},{\"at\":\"B2\",\"value\":null,\"expect\":{\"formula\":\"A1+1\"}}],\"client\":\"me\"}",
      ),
    ),
    (
      "前が普通の式は normal で書き戻す",
      w(None, [with_before("S", "A2", Formula("B1", Normal))]),
      Some(
        "{\"sheet\":\"S\",\"cells\":[{\"at\":\"A2\",\"formula\":\"B1\",\"kind\":\"normal\",\"expect\":{\"formula\":\"A1+1\"}}],\"client\":\"me\"}",
      ),
    ),
    (
      "前がこぼれる式は spill で書き戻す",
      w(None, [with_before("S", "A2", Formula("B1:B3", Spill))]),
      Some(
        "{\"sheet\":\"S\",\"cells\":[{\"at\":\"A2\",\"formula\":\"B1:B3\",\"kind\":\"spill\",\"expect\":{\"formula\":\"A1+1\"}}],\"client\":\"me\"}",
      ),
    ),
    (
      "前が配列数式のセルを含む",
      w(None, [
        cell("S", "A2"),
        with_before("S", "B2", Formula("B1:B3*2", Array)),
      ]),
      None,
    ),
    ("シートをまたぐ", w(None, [cell("S", "A2"), cell("T", "A2")]), None),
    ("削除を含む", w(Some(("3行目", None)), [cell("S", "A2")]), None),
    ("セルが無い", w(None, []), None),
    (
      "表示の形式の付いた set のセルを含む",
      w(None, [
        cell("S", "A2"),
        with_op("S", "B2", Value(Empty), Some(SetCells(styled=true))),
      ]),
      None,
    ),
    (
      "範囲の移動",
      w(None, [with_op("S", "A2", Value(Empty), Some(Move))]),
      None,
    ),
    (
      "並べ替え",
      w(None, [with_op("S", "A2", Value(Empty), Some(Sort))]),
      None,
    ),
    (
      "表の列の挿入の見出し",
      w(None, [with_op("S", "A2", Value(Empty), Some(Lines))]),
      None,
    ),
    (
      "set と列の名前の変更が混ざる",
      w(None, [
        cell("S", "A2"),
        with_op("S", "B2", Formula("T[a]", Normal), Some(Rename)),
      ]),
      None,
    ),
    (
      "op の無いセル（op を返す前のサーバー）",
      w(None, [with_op("S", "A2", Value(Empty), None)]),
      None,
    ),
  ]
  for c in cases {
    assert_eq(
      c.1.revert_body("me").map(b => b.to_json().stringify()),
      c.2,
      msg=c.0,
    )
  }
}

///|
test "agent_rows_of: before と before_kind、op と styled を読む" {
  let change = (before : Json, extra : Map[String, Json]) => {
    let o : Map[String, Json] = {
      "sheet": "S",
      "at": "A1",
      "before": before,
      "after": { "value": 1 },
      "version": 2,
    }
    for k, v in extra {
      o[k] = v
    }
    Json::object(o)
  }
  let f : Json = { "formula": "B1" }
  // (名前, 項目, 読んだ前の中身, 読んだ操作)
  let cases : Array[(String, Json, @view.RecordedEntry, @view.WriteOp?)] = [
    (
      "normal",
      change(f, { "before_kind": "normal" }),
      Formula("B1", Normal),
      None,
    ),
    ("spill", change(f, { "before_kind": "spill" }), Formula("B1", Spill), None),
    ("array", change(f, { "before_kind": "array" }), Formula("B1", Array), None),
    (
      "種類の無い式は普通の式",
      change(f, Map([])),
      Formula("B1", Normal),
      None,
    ),
    (
      "読めない種類も普通の式",
      change(f, { "before_kind": "x" }),
      Formula("B1", Normal),
      None,
    ),
    (
      "値に付いた種類は捨てる",
      change({ "value": 3 }, { "before_kind": "normal" }),
      Value(Number(3.0)),
      None,
    ),
    (
      "値だけの set",
      change({ "value": 3 }, { "op": "set", "styled": false }),
      Value(Number(3.0)),
      Some(SetCells(styled=false)),
    ),
    (
      "書式の変わった set",
      change({ "value": 3 }, { "op": "set", "styled": true }),
      Value(Number(3.0)),
      Some(SetCells(styled=true)),
    ),
    (
      "移動",
      change({ "value": 3 }, { "op": "move", "styled": false }),
      Value(Number(3.0)),
      Some(Move),
    ),
    (
      "styled の無い set は読めない",
      change({ "value": 3 }, { "op": "set" }),
      Value(Number(3.0)),
      None,
    ),
  ]
  for c in cases {
    let rows = agent_rows_of({ "changes": [c.1], "removed": [] })
    assert_eq(
      rows.map(r => (r[0].cells[0].before, r[0].cells[0].op)),
      Some((c.2, c.3)),
      msg=c.0,
    )
  }
}

///|
test "agent_rows_of: 前と後は、サーバーがセルの表示の形式で作った before_text と after_text で見せ、空の文字は「空」" {
  // (名前, 1 件, 見せる文)
  let cases : Array[(String, Json, String)] = [
    (
      "日付の形式のセル",
      {
        "sheet": "S",
        "at": "A1",
        "before": { "value": Json::null() },
        "after": { "value": 46361 },
        "before_text": "",
        "after_text": "2026/12/5",
        "version": 1,
      },
      "空 → 2026/12/5",
    ),
    (
      "before_text の無い件は中身の JSON で見せる",
      {
        "sheet": "S",
        "at": "A1",
        "before": { "value": 1 },
        "after": { "value": 46361 },
        "version": 1,
      },
      "1 → 46361",
    ),
  ]
  for c in cases {
    let rows = agent_rows_of({ "changes": [c.1], "removed": [] }).unwrap()
    assert_eq(rows.map(w => w.what()), [c.2], msg=c.0)
  }
}
