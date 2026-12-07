// 人の変更の記録（changes）のうち、行と列とセルの削除と挿入で入るもの（removed、削除で意味の変わった式、挿入で入った中身）。

///|
/// 行か列の口へ本文を送る。path は /api/rows/insert などで、client は x-xcel-client の名乗り。
fn send_human_lines(
  s : State,
  e : Edits,
  path : String,
  body : Json,
  client~ : String = "web",
) -> (Int32, Json, Bool) {
  let cs = @comment.Comments::new()
  let writer = Writer::of_header(Some(client))
  if path.has_prefix("/api/cells/") {
    return handle_cells(
      s,
      e,
      cs,
      path == "/api/cells/insert",
      body.stringify(),
      writer~,
    )
  }
  guard @view.line_edit_route(path) is Some(make) else { abort(path) }
  handle_rows(s, e, cs, make, body.stringify(), writer~)
}

///|
/// 削除の返事の undo（挿入の本文）を、axis の挿入の口へ送る。
fn undo_lines(
  s : State,
  e : Edits,
  reply : Json,
  axis : String,
  client~ : String = "web",
) -> Int32 {
  send_human_lines(s, e, "/api/\{axis}/insert", get(reply, "undo"), client~).0
}

///|
/// Zeta の A 列に 1 から 10、B 列に式を置いたブック。式はエージェントが書いた形（記録に入らない）。
fn lines_state(formulas : Array[(String, String)]) -> State {
  let wb = @core.Workbook::new()
  let z = @core.Sheet::new("Zeta")
  for row = 0; row < 10; row = row + 1 {
    z.set({ row, col: 0, }, @core.Cell::new(Number((row + 1).to_double())))
    |> ignore
  }
  for f in formulas {
    z.set(
      @core.CellRef::parse(f.0).unwrap(),
      @core.Cell::new(Empty, formula=@core.Formula::normal(f.1)),
    )
    |> ignore
  }
  let a = @core.Sheet::new("Alpha")
  a.set(
    { row: 0, col: 0, },
    @core.Cell::new(Empty, formula=@core.Formula::normal("Zeta!A1*10")),
  )
  |> ignore
  wb.add_sheet(z) |> ignore
  wb.add_sheet(a) |> ignore
  State::new("t.xlsx", Built(wb), 46024.0)
}

///|
/// changes の (sheet, at, before, after) の並び。
fn change_rows(e : Edits, s : State) -> Array[(Json, Json, Json, Json)] {
  guard get(changes_json(s, e, e.human, false), "changes") is Array(list) else {
    abort("changes が配列でない")
  }
  list.map(c => {
    (get(c, "sheet"), get(c, "at"), get(c, "before"), get(c, "after"))
  })
}

///|
test "cut_by_delete は、消した行を足し直しても前の式に戻らない書き換えだけを、意味の変わった式とする" {
  let rows = (at, count) => {
    @core.LineEdit::Delete(axis=Rows, at~, count~, across=Whole)
  }
  // (前の式, 後の式, 削除, 意味が変わったか)
  let cases : Array[(String, String, @core.LineEdit, Bool)] = [
    ("A10", "A9", rows(2, 1), false),
    ("SUM(A1:A10)", "SUM(A1:A9)", rows(4, 1), false),
    ("SUM(A1:A10)", "SUM(A1:A9)", rows(9, 1), true),
    ("SUM(A1:A10)", "SUM(A1:A9)", rows(0, 1), true),
    ("A3", "#REF!", rows(2, 1), true),
    ("C1", "#REF!", Delete(axis=Cols, at=2, count=1, across=Whole), true),
    ("Zeta!A1*10", "#REF!*10", rows(0, 1), true),
  ]
  for c in cases {
    let f : @core.RewrittenFormula = {
      sheet: "Zeta",
      at: { row: 0, col: 1, },
      before: c.0,
      after: c.1,
    }
    assert_eq(cut_by_delete(f, "Zeta", c.2), c.3, msg=c.0 + " → " + c.1)
  }
}

///|
test "人の削除は、参照の消えた式を changes に入れ、番地が詰まっただけの式は入れない" {
  // (口, 本文, 期待の changes)
  let cases : Array[(String, Json, Array[(Json, Json, Json, Json)])] = [
    // 3 行目を消す。B2 の A3 は消え、B4 の A10 は A9 に詰まるだけ。B3 は消えた行の中（removed に入る）
    (
      "/api/rows/delete",
      { "sheet": "Zeta", "at": 2 },
      [("Zeta", "B2", { "formula": "A3" }, { "formula": "#REF!" })],
    ),
    // 10 行目を消す。範囲の終わりの端が消えた SUM と、A10 を指す式が入る
    (
      "/api/rows/delete",
      { "sheet": "Zeta", "at": 9 },
      [
        (
          "Zeta",
          "B3",
          { "formula": "SUM(A3:A10)" },
          { "formula": "SUM(A3:A9)" },
        ),
        ("Zeta", "B4", { "formula": "A10" }, { "formula": "#REF!" }),
      ],
    ),
    // 1 行目を消す。Zeta の式は詰まるだけで、別のシートの Zeta!A1 が消える
    (
      "/api/rows/delete",
      { "sheet": "Zeta", "at": 0 },
      [("Alpha", "A1", { "formula": "Zeta!A1*10" }, { "formula": "#REF!*10" })],
    ),
    (
      "/api/cols/delete",
      { "sheet": "Zeta", "at": 0 },
      [
        ("Zeta", "A2", { "formula": "A3" }, { "formula": "#REF!" }),
        (
          "Zeta",
          "A3",
          { "formula": "SUM(A3:A10)" },
          { "formula": "SUM(#REF!)" },
        ),
        ("Zeta", "A4", { "formula": "A10" }, { "formula": "#REF!" }),
        ("Alpha", "A1", { "formula": "Zeta!A1*10" }, { "formula": "#REF!*10" }),
      ],
    ),
    // A3 を上へ詰める。範囲の始まりの端が消えた SUM も入る
    (
      "/api/cells/delete",
      { "sheet": "Zeta", "range": "A3", "shift": "up" },
      [
        ("Zeta", "B2", { "formula": "A3" }, { "formula": "#REF!" }),
        (
          "Zeta",
          "B3",
          { "formula": "SUM(A3:A10)" },
          { "formula": "SUM(A3:A9)" },
        ),
      ],
    ),
    // A3 を左へ詰める。A3 を指す B2 は #REF! になる。B3 の式は A3 へ動くが、範囲 A3:A10 は帯を一部だけ含むので変えない
    (
      "/api/cells/delete",
      { "sheet": "Zeta", "range": "A3", "shift": "left" },
      [("Zeta", "B2", { "formula": "A3" }, { "formula": "#REF!" })],
    ),
  ]
  for c in cases {
    let s = lines_state([("B2", "A3"), ("B3", "SUM(A3:A10)"), ("B4", "A10")])
    let e = Edits::new()
    assert_eq(send_human_lines(s, e, c.0, c.1).0, 200, msg=c.0)
    assert_eq(change_rows(e, s), c.2, msg=c.0 + " " + c.1.stringify())
  }
}

///|
test "人の削除は removed に 1 件、消した時点の番地と詰める向きと、空でない消えたセルの中身で入る" {
  // (口, 本文, 期待の removed の 1 件)
  let cases : Array[(String, Json, Json)] = [
    (
      "/api/rows/delete",
      { "sheet": "Zeta", "at": 2, "count": 3 },
      {
        "sheet": "Zeta",
        "range": "3:5",
        "version": 1,
        "shift": "up",
        "cells": [
          { "at": "A3", "before": { "value": 3 } },
          { "at": "B3", "before": { "formula": "SUM(A3:A10)" } },
          { "at": "A4", "before": { "value": 4 } },
          { "at": "B4", "before": { "formula": "A10" } },
          { "at": "A5", "before": { "value": 5 } },
        ],
      },
    ),
    (
      "/api/rows/delete",
      { "sheet": "Zeta", "at": 11 },
      {
        "sheet": "Zeta",
        "range": "12:12",
        "shift": "up",
        "cells": [],
        "version": 1,
      },
    ),
    (
      "/api/cols/delete",
      { "sheet": "Zeta", "at": 2, "count": 2 },
      {
        "sheet": "Zeta",
        "range": "C:D",
        "shift": "left",
        "cells": [],
        "version": 1,
      },
    ),
    (
      "/api/cells/delete",
      { "sheet": "Zeta", "range": "B2:C3", "shift": "up" },
      {
        "sheet": "Zeta",
        "range": "B2:C3",
        "version": 1,
        "shift": "up",
        "cells": [
          { "at": "B2", "before": { "formula": "A3" } },
          { "at": "B3", "before": { "formula": "SUM(A3:A10)" } },
        ],
      },
    ),
    (
      "/api/cells/delete",
      { "sheet": "Zeta", "range": "A9:A10", "shift": "left" },
      {
        "sheet": "Zeta",
        "range": "A9:A10",
        "version": 1,
        "shift": "left",
        "cells": [
          { "at": "A9", "before": { "value": 9 } },
          { "at": "A10", "before": { "value": 10 } },
        ],
      },
    ),
  ]
  for c in cases {
    let s = lines_state([("B2", "A3"), ("B3", "SUM(A3:A10)"), ("B4", "A10")])
    let e = Edits::new()
    assert_eq(send_human_lines(s, e, c.0, c.1).0, 200, msg=c.1.stringify())
    assert_eq(
      get(changes_json(s, e, e.human, false), "removed"),
      [c.2],
      msg=c.1.stringify(),
    )
  }
}

///|
test "removed の消えたセルは、人が記録の後に書いたセルなら記録の before で、人が空に書き足しただけのセルは入れない" {
  let s = lines_state([])
  let e = Edits::new()
  let body = "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":null},{\"at\":\"B1\",\"value\":7}]}"
  assert_eq(send(s, e, body, writer=Human(client="web")).0, 200)
  assert_eq(
    send_human_lines(s, e, "/api/rows/delete", { "sheet": "Zeta", "at": 0 }).0,
    200,
  )
  assert_eq(get(changes_json(s, e, e.human, false), "removed"), [
    {
      "sheet": "Zeta",
      "range": "1:1",
      "version": 2,
      "shift": "up",
      "cells": [{ "at": "A1", "before": { "value": 1 } }],
    },
  ])
}

///|
test "エージェントの削除と、挿入をそのまま消す削除は、changes にも removed にも入れない" {
  // (人の挿入を先に送るか, 削除の client)
  let cases : Array[(Bool, String)] = [(false, ""), (true, "web"), (true, "")]
  for c in cases {
    let s = lines_state([("B2", "A3")])
    let e = Edits::new()
    if c.0 {
      let (_, r, _) = send_human_lines(s, e, "/api/rows/insert", {
        "sheet": "Zeta",
        "at": 2,
      })
      assert_eq(
        send_human_lines(s, e, "/api/rows/delete", get(r, "undo"), client=c.1).0,
        200,
      )
    } else {
      assert_eq(
        send_human_lines(
          s,
          e,
          "/api/rows/delete",
          { "sheet": "Zeta", "at": 2 },
          client=c.1,
        ).0,
        200,
      )
    }
    let j = changes_json(s, e, e.human, false)
    assert_eq(
      (get(j, "changes"), get(j, "removed")),
      ([], []),
      msg="\{c.0} \{c.1}",
    )
  }
}

///|
test "削除を元に戻すと、その削除の removed の件と、その削除で入った式の記録が消える。--clear でも removed は消える" {
  let s = lines_state([("B2", "A3"), ("B4", "A10")])
  let e = Edits::new()
  let (_, first, _) = send_human_lines(s, e, "/api/rows/delete", {
    "sheet": "Zeta",
    "at": 9,
  })
  let (_, second, _) = send_human_lines(s, e, "/api/rows/delete", {
    "sheet": "Zeta",
    "at": 2,
  })
  let ranges = () => {
    guard get(changes_json(s, e, e.human, false), "removed") is Array(list) else {
      abort("removed が配列でない")
    }
    list.map(r => get(r, "range"))
  }
  // 起きた順に並び、前の件の番地は後の削除でずらさない
  assert_eq(ranges(), ["10:10", "3:3"])
  assert_eq(change_rows(e, s).map(r => r.1), ["B2", "B3"])
  assert_eq(undo_lines(s, e, second, "rows"), 200)
  assert_eq(ranges(), ["10:10"])
  assert_eq(change_rows(e, s).map(r => r.1), ["B4"])
  assert_eq(undo_lines(s, e, first, "rows"), 200)
  assert_eq(ranges(), [])
  assert_eq(change_rows(e, s), [])
  // --clear は返してから消す
  assert_eq(
    send_human_lines(s, e, "/api/rows/delete", { "sheet": "Zeta", "at": 0 }).0,
    200,
  )
  assert_eq(
    get(changes_json(s, e, e.human, true), "removed") is Array([_]),
    true,
  )
  assert_eq(get(changes_json(s, e, e.human, false), "removed"), [])
}

///|
/// Zeta の A1:B3 に表 Sales（見出し a、b）を置いたブック。
fn table_state() -> State {
  let wb = @core.Workbook::new()
  let z = @core.Sheet::new("Zeta")
  z.set({ row: 0, col: 0, }, @core.Cell::new(Text("a"))) |> ignore
  z.set({ row: 0, col: 1, }, @core.Cell::new(Text("b"))) |> ignore
  wb.add_sheet(z) |> ignore
  wb
  .add_table("Zeta", {
    name: "Sales",
    range: @core.Range::parse("A1:B3").unwrap(),
    header_rows: 1,
    totals_rows: 0,
    columns: [
      { name: "a", calculated: None, totals_formula: None, },
      { name: "b", calculated: None, totals_formula: None, },
    ],
    auto_filter: None,
  })
  .unwrap()
  State::new("t.xlsx", Built(wb), 46024.0)
}

///|
test "人が表の中に列を挿入すると、入った見出しのセルを before 空で changes に入れ、挿入を元に戻すと消える" {
  // (挿入する列, client, 期待の changes)
  let cases : Array[(Int32, String, Array[(Json, Json, Json, Json)])] = [
    (1, "web", [("Zeta", "B1", { "value": null }, { "value": "Column1" })]),
    (1, "", []),
    (3, "web", []),
  ]
  for c in cases {
    let s = table_state()
    let e = Edits::new()
    let (status, r, _) = send_human_lines(
      s,
      e,
      "/api/cols/insert",
      { "sheet": "Zeta", "at": c.0 },
      client=c.1,
    )
    assert_eq(status, 200, msg="\{c.0} \{c.1}")
    assert_eq(change_rows(e, s), c.2, msg="\{c.0} \{c.1}")
    assert_eq(
      send_human_lines(s, e, "/api/cols/delete", get(r, "undo"), client=c.1).0,
      200,
    )
    assert_eq(change_rows(e, s), [], msg="\{c.0} \{c.1}")
  }
}

///|
test "removed の消えたセルは、人が動かして格納から外れたセルも記録の before で入れ、元に戻すと消えた帯の記録が戻る" {
  let s = lines_state([])
  let e = Edits::new()
  let cs = @comment.Comments::new()
  assert_eq(
    post_move(
      s,
      e,
      cs,
      "{\"sheet\":\"Zeta\",\"from\":\"A1\",\"to\":\"E2\"}",
      writer=Human(client="web"),
    ).0,
    200,
  )
  let (_, r, _) = send_human_lines(s, e, "/api/rows/delete", {
    "sheet": "Zeta",
    "at": 0,
  })
  assert_eq(get(changes_json(s, e, e.human, false), "removed"), [
    {
      "sheet": "Zeta",
      "range": "1:1",
      "version": 2,
      "shift": "up",
      "cells": [{ "at": "A1", "before": { "value": 1 } }],
    },
  ])
  // Alpha!A1 は、移動で綴りの変わった式（Zeta!A1*10 が Zeta!E2*10 に）
  let cells = () => change_rows(e, s).map(c => (c.0, c.1))
  assert_eq(cells(), [("Zeta", "E1"), ("Alpha", "A1")])
  assert_eq(undo_lines(s, e, r, "rows"), 200)
  assert_eq(cells(), [("Zeta", "A1"), ("Zeta", "E2"), ("Alpha", "A1")])
}

///|
test "挿入をそのまま消す削除でも、挿入の後にエージェントが書いた中身が消えるなら removed に入れる" {
  let s = lines_state([])
  let e = Edits::new()
  let (_, r, _) = send_human_lines(s, e, "/api/rows/insert", {
    "sheet": "Zeta",
    "at": 2,
  })
  assert_eq(
    send(s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"B3\",\"value\":99}]}").0,
    200,
  )
  assert_eq(send_human_lines(s, e, "/api/rows/delete", get(r, "undo")).0, 200)
  assert_eq(get(changes_json(s, e, e.human, false), "removed"), [
    {
      "sheet": "Zeta",
      "range": "3:3",
      "version": 3,
      "shift": "up",
      "cells": [{ "at": "B3", "before": { "value": 99 } }],
    },
  ])
}

///|
test "removed の cells は 50 件までで、残りの件数を more に書く" {
  let wb = @core.Workbook::new()
  let z = @core.Sheet::new("Zeta")
  for row = 0; row < 60; row = row + 1 {
    z.set({ row, col: 0, }, @core.Cell::new(Number(row.to_double()))) |> ignore
  }
  wb.add_sheet(z) |> ignore
  let s = State::new("t.xlsx", Built(wb), 46024.0)
  let e = Edits::new()
  assert_eq(
    send_human_lines(s, e, "/api/cols/delete", { "sheet": "Zeta", "at": 0 }).0,
    200,
  )
  guard get(changes_json(s, e, e.human, false), "removed") is Array([one]) else {
    fail("removed が 1 件でない")
  }
  guard get(one, "cells") is Array(cells) else {
    fail("cells が配列でない")
  }
  assert_eq((cells.length(), get(one, "more")), (50, Json::number(10.0)))
}

///|
test "人が表の見出しを書いて列の名前が変わると、名指す式を前と後の綴りで changes に入れ、名前を戻すと消える" {
  // (見出しを書く client, 期待の changes)
  let cases : Array[(String, Array[(Json, Json, Json, Json)])] = [
    (
      "web",
      [
        ("Zeta", "B1", { "value": "b" }, { "value": "c" }),
        (
          "Zeta",
          "D1",
          { "formula": "SUM(Sales[b])" },
          { "formula": "SUM(Sales[c])" },
        ),
      ],
    ),
    ("", []),
  ]
  for c in cases {
    let s = table_state()
    s.book
    .sheet("Zeta")
    .unwrap()
    .set(
      { row: 0, col: 3, },
      @core.Cell::new(Empty, formula=@core.Formula::normal("SUM(Sales[b])")),
    )
    |> ignore
    let e = Edits::new()
    let write = (v : String) => {
      let body = "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"B1\",\"value\":\"\{v}\"}]}"
      assert_eq(send(s, e, body, writer=as_writer(c.0)).0, 200, msg=body)
    }
    write("c")
    assert_eq(change_rows(e, s), c.1, msg=c.0)
    write("b")
    assert_eq(change_rows(e, s), [], msg=c.0)
  }
}

///|
test "set で表の列の名前の変更を断ると、skipped の message は改行の無い 1 行の文" {
  let s = table_state()
  // 読めない式があると、名指す式を書き換えられないので、列の名前を変えられない
  s.book
  .sheet("Zeta")
  .unwrap()
  .set(
    { row: 0, col: 4, },
    @core.Cell::new(Empty, formula=@core.Formula::normal("SUM(Sales[b]")),
  )
  |> ignore
  let (status, reply, _) = send(
    s,
    Edits::new(),
    "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"B1\",\"value\":\"c\"}]}",
  )
  assert_eq(status, 200)
  guard get(reply, "skipped") is Array([one]) else {
    fail("skipped が 1 件でない")
  }
  guard get(one, "message") is String(m) else { fail("message が無い") }
  assert_true(m.has_prefix("表 Sales: "), msg=m)
  assert_false(m.contains("\n"), msg=m)
}

///|
test "set で表の見出しを書いて列の名前が変わると、返事に renamed を付ける。名前の変わらない書き込みには付けない" {
  // (書く番地, 書く値, 期待の renamed)
  let cases : Array[(String, String, Json)] = [
    (
      "B1",
      "c",
      [
        {
          "sheet": "Zeta",
          "table": "Sales",
          "range": "A1:B3",
          "from": "b",
          "to": "c",
        },
      ],
    ),
    ("B2", "c", Json::null()),
  ]
  for c in cases {
    let s = table_state()
    let body = "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"\{c.0}\",\"value\":\"\{c.1}\"}]}"
    let (status, reply, _) = send(s, Edits::new(), body)
    assert_eq(status, 200, msg=body)
    assert_eq(get(reply, "renamed"), c.2, msg=body)
  }
}

///|
test "人の削除か移動を元に戻した後に、エージェントが同じ式を壊しても、人の変更に出ない" {
  // (人の操作, 元に戻す口)
  let cases : Array[String] = ["delete", "move"]
  for c in cases {
    let s = lines_state([("B2", "A3")])
    let e = Edits::new()
    if c == "delete" {
      let (_, r, _) = send_human_lines(s, e, "/api/rows/delete", {
        "sheet": "Zeta",
        "at": 2,
      })
      assert_eq(undo_lines(s, e, r, "rows"), 200)
    } else {
      let cs = @comment.Comments::new()
      let (_, r, _) = post_move(
        s,
        e,
        cs,
        "{\"sheet\":\"Zeta\",\"from\":\"A3\",\"to\":\"E3\"}",
        writer=Human(client="web"),
      )
      assert_eq(
        post_move(s, e, cs, undo_of(r).stringify(), writer=Human(client="web")).0,
        200,
      )
    }
    assert_eq(
      send_human_lines(
        s,
        e,
        "/api/rows/delete",
        { "sheet": "Zeta", "at": 2 },
        client="",
      ).0,
      200,
    )
    assert_eq(get(changes_json(s, e, e.human, false), "changes"), [], msg=c)
  }
}
