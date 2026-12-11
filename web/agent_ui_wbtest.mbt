///|
test "agent_rows_of: 1 セルの書き込みは「前 → 後」、消した帯は「削除した」で、移る先は左上か境" {
  let r = @core.Range::parse("B2:C4").unwrap()
  let reply = changes_of(
    [
      changed("S", "A250", Value(Number(1.0)), Value(Number(2.0)), 1),
      changed("S", "B2", Value(Empty), Formula("SUM(A1:A3)"), 2),
      changed("T", "C3", Value(Text("x")), Value(Bool(true)), 3),
    ],
    [
      removed_band("S", Rows(first=2, last=4), 4),
      removed_band("S", Cols(first=1, last=2), 5),
      removed_band("S", Rows(first=249, last=249), 6),
      removed_band("S", Cells(r, Upward), 7),
    ],
  )
  assert_eq(
    agent_rows_of(reply).map(w => {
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
test "agent_rows_of: 同じ版の変更は 1 行にまとめ、新しい版から並べ、シートごとに分ける" {
  let cell = (sheet : String, at : String, v : Int32) => {
    changed(sheet, at, Value(Empty), Value(Number(1.0)), v)
  }
  let rows = @view.RemovedSpan::Rows(first=2, last=4)
  // (名前, changes, removed, 期待の（場所, 何をしたか, 開けるか, セルの数）)
  let cases : Array[
    (
      String,
      Array[@view.ChangedCell],
      Array[@view.RemovedBand],
      Array[(String, String, Bool, Int32)],
    ),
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
      [removed_band("T", rows, 4)],
      [("T!3〜5行目 ほか 1 シート", "削除した", true, 1)],
    ),
    (
      "削除と同じ版で変わった式は、削除の行を開くと見える",
      [cell("S", "D9", 4)],
      [removed_band("S", rows, 4)],
      [("S!3〜5行目", "削除した", true, 1)],
    ),
  ]
  for c in cases {
    assert_eq(
      agent_rows_of(changes_of(c.1, c.2)).map(w => {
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
    changed("S", "A\{i + 1}", Value(Empty), Value(Number(i.to_double())), 7)
  })
  let p = AgentPanel::new()
  p.load = Ready(agent_rows_of(changes_of(changes, [])))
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
test "AgentPanel::model: シートをまたぐ書き込みを開くと、ほかのシートのセルにはシートの名前を付ける" {
  let cell = (sheet : String, at : String) => {
    changed(sheet, at, Value(Empty), Value(Number(1.0)), 3)
  }
  let p = AgentPanel::new()
  p.load = Ready(
    agent_rows_of(
      changes_of([cell("S", "A1"), cell("S", "B2"), cell("T", "B2")], []),
    ),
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
    op : @view.WriteOp,
  ) => AgentCell::{
    sheet,
    at: at(a),
    what: "",
    before,
    after: Formula("A1+1"),
    op,
  }
  let plain = @view.WriteOp::SetCells(styled=false)
  let with_before = (sheet : String, a : String, before : @view.RecordedEntry) => {
    with_op(sheet, a, before, plain)
  }
  let cell = (sheet : String, a : String) => with_before(sheet, a, Value(Empty))
  let w = (removed : @view.RemovedSpan?, cells : Array[AgentCell]) => AgentWrite::{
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
        "{\"sheet\":\"S\",\"cells\":[{\"at\":\"A2\",\"value\":null,\"expect\":{\"formula\":\"A1+1\"}},{\"at\":\"B2\",\"value\":null,\"expect\":{\"formula\":\"A1+1\"}}]}",
      ),
    ),
    (
      "前が普通の式は normal で書き戻す",
      w(None, [with_before("S", "A2", Formula("B1", Normal))]),
      Some(
        "{\"sheet\":\"S\",\"cells\":[{\"at\":\"A2\",\"formula\":\"B1\",\"kind\":\"normal\",\"expect\":{\"formula\":\"A1+1\"}}]}",
      ),
    ),
    (
      "前がこぼれる式は spill で書き戻す",
      w(None, [with_before("S", "A2", Formula("B1:B3", Spill))]),
      Some(
        "{\"sheet\":\"S\",\"cells\":[{\"at\":\"A2\",\"formula\":\"B1:B3\",\"kind\":\"spill\",\"expect\":{\"formula\":\"A1+1\"}}]}",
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
    ("削除を含む", w(Some(Rows(first=2, last=2)), [cell("S", "A2")]), None),
    ("セルが無い", w(None, []), None),
    (
      "表示の形式の付いた set のセルを含む",
      w(None, [
        cell("S", "A2"),
        with_op("S", "B2", Value(Empty), SetCells(styled=true)),
      ]),
      None,
    ),
    ("範囲の移動", w(None, [with_op("S", "A2", Value(Empty), Move)]), None),
    ("並べ替え", w(None, [with_op("S", "A2", Value(Empty), Sort)]), None),
    (
      "表の列の挿入の見出し",
      w(None, [with_op("S", "A2", Value(Empty), Lines)]),
      None,
    ),
    (
      "set と列の名前の変更が混ざる",
      w(None, [
        cell("S", "A2"),
        with_op("S", "B2", Formula("T[a]", Normal), Rename),
      ]),
      None,
    ),
  ]
  for c in cases {
    assert_eq(c.1.revert_body().map(b => b.to_json().stringify()), c.2, msg=c.0)
  }
}

///|
test "agent_rows_of: 前と後は、サーバーがセルの表示の形式で作った before_text と after_text で見せ、空の文字は中身から見せる" {
  let date = {
    ..changed("S", "A1", Value(Empty), Value(Number(46361.0)), 1),
    after_text: "2026/12/5",
  }
  // (名前, 1 件, 見せる文)
  let cases : Array[(String, @view.ChangedCell, String)] = [
    ("日付の形式のセル", date, "空 → 2026/12/5"),
    (
      "表示の文字が空なら中身で見せる",
      changed("S", "A1", Value(Number(1.0)), Value(Number(46361.0)), 1),
      "1 → 46361",
    ),
  ]
  for c in cases {
    assert_eq(
      agent_rows_of(changes_of([c.1], [])).map(w => w.what()),
      [c.2],
      msg=c.0,
    )
  }
}

///|
/// 変わったセル 1 つ。表示の文字は空（中身から見せる）、操作は値だけの set。
fn changed(
  sheet : String,
  at : String,
  before : @view.RecordedEntry,
  after : @view.Entry,
  version : Int32,
) -> @view.ChangedCell {
  {
    sheet,
    at: @core.CellRef::parse(at).unwrap(),
    before,
    after,
    text: "",
    before_text: "",
    after_text: "",
    version,
    op: SetCells(styled=false),
  }
}

///|
/// 消した帯 1 つ。消えたセルの中身は無し。
fn removed_band(
  sheet : String,
  span : @view.RemovedSpan,
  version : Int32,
) -> @view.RemovedBand {
  { sheet, span, version, cells: [], more: 0, }
}

///|
/// changes と removed だけの返事。
fn changes_of(
  changes : Array[@view.ChangedCell],
  removed : Array[@view.RemovedBand],
) -> @view.ChangesReply {
  { version: 9, saved_version: 0, changes, removed, }
}
