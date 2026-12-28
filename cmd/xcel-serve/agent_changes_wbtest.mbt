// エージェントの変更の記録（GET /api/agent-changes）。人の記録と同じ決まりで、書き手の向きが逆。
// 表の行の client は書き手の名乗りで、"web" は人、"" はエージェント。

///|
/// 書き手 client の（自分の記録, 相手の記録）を、changes の [[シート, 番地, before, after], ...] の文で読む。
fn logs_of(s : State, e : Edits, client : String) -> (String, String) {
  let (mine, theirs) = e.logs(Writer::of_header(Some(client)))
  let text = (log : ChangeLog) => {
    match get(changes_json(s, e, log, false), "changes") {
      Array(list) =>
        list
        .map(c => {
          "\{get(c, "sheet").stringify()} \{get(c, "at").stringify()} \{get(c, "before").stringify()} \{get(c, "after").stringify()}"
        })
        .join("\n")
      _ => "?"
    }
  }
  (text(mine), text(theirs))
}

///|
/// シート Zeta の a1 に v を書く本文。
fn set_body(a1 : String, v : String) -> String {
  "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"\{a1}\",\"value\":\{v}}]}"
}

///|
/// シート Zeta の a1 に v を書く。client は x-xcel-client の名乗り（空ならエージェント）。
fn set_as(
  s : State,
  e : Edits,
  client : String,
  a1 : String,
  v : String,
) -> (Int32, Json, Bool) {
  send(s, e, set_body(a1, v), writer=as_writer(client))
}

///|
/// 書き手と相手の名乗りの組。
let directions : Array[(String, String)] = [("web", ""), ("", "web")]

///|
test "記録: 書き手の記録にセルごとに最初の before で入り、相手の記録には入らない。相手が上書きすると外れる" {
  for d in directions {
    let (me, other) = d
    let s = write_state()
    let e = Edits::new()
    set_as(s, e, me, "A1", "2") |> ignore
    set_as(s, e, me, "A1", "3") |> ignore
    // 下流の B1 は再計算で変わったが、書いたのは A1 だけ
    assert_eq(
      logs_of(s, e, me),
      ("\"Zeta\" \"A1\" {\"value\":1} {\"value\":3}", ""),
      msg="client=\{me}",
    )
    // 相手が書くと書き手の記録から外れ、相手の記録に入る
    set_as(s, e, other, "A1", "4") |> ignore
    assert_eq(
      logs_of(s, e, other),
      ("\"Zeta\" \"A1\" {\"value\":3} {\"value\":4}", ""),
      msg="client=\{me}",
    )
  }
}

///|
test "記録: 人が同じ中身を書いてもエージェントの記録は外れず、エージェントが同じ中身を書くと人の記録は外れる" {
  // (先に書く書き手, 同じ中身を書く書き手, 先の書き手の記録が残るか)
  let cases = [("", "web", true), ("web", "", false)]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    set_as(s, e, c.0, "A1", "2") |> ignore
    set_as(s, e, c.1, "A1", "2") |> ignore
    assert_eq(logs_of(s, e, c.0).0 != "", c.2, msg="first=\{c.0}")
  }
}

///|
test "記録: 相手のセルを動かすと、相手の記録は先の番地へ移り、書き手の記録には入らない" {
  for d in directions {
    let (me, other) = d
    let s = write_state()
    let e = Edits::new()
    let cs = @comment.Comments::new()
    set_as(s, e, other, "E5", "\"h\"") |> ignore
    let (status, _, _) = send_move(
      s,
      e,
      cs,
      { "sheet": "Zeta", "from": "E5", "to": "E9" },
      writer=as_writer(me),
    )
    assert_eq(status, 200)
    let (mine, theirs) = logs_of(s, e, me)
    assert_eq(theirs, "\"Zeta\" \"E9\" {\"value\":null} {\"value\":\"h\"}")
    // 書き手の記録は、空になった元の E5 だけ（E9 の中身は相手のもの）
    assert_eq(mine, "\"Zeta\" \"E5\" {\"value\":\"h\"} {\"value\":null}")
  }
}

///|
test "記録: 書き手の行の削除は書き手の removed に入り、参照の消えた式は書き手の changes に入る。相手の記録には入らない" {
  for d in directions {
    let (me, _) = d
    let s = lines_state([("B2", "A3")])
    let e = Edits::new()
    let (status, _, _) = send_human_lines(
      s,
      e,
      Lines(Rows, Delete),
      { "sheet": "Zeta", "at": 2 },
      client=me,
    )
    assert_eq(status, 200)
    let (mine, theirs) = e.logs(Writer::of_header(Some(me)))
    assert_eq(
      logs_of(s, e, me),
      ("\"Zeta\" \"B2\" {\"formula\":\"A3\"} {\"formula\":\"#REF!\"}", ""),
      msg="client=\{me}",
    )
    assert_eq(mine.removed.length(), 1)
    assert_eq(theirs.removed.length(), 0)
  }
}

///|
test "記録: 相手の削除で自分の式が #REF! になると、自分の記録から外れ、削除した書き手の記録に入る" {
  for d in directions {
    let (me, other) = d
    let s = lines_state([])
    let e = Edits::new()
    send(
      s,
      e,
      "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"B2\",\"formula\":\"A3\"}]}",
      writer=as_writer(me),
    )
    |> ignore
    send_human_lines(
      s,
      e,
      Lines(Rows, Delete),
      { "sheet": "Zeta", "at": 2 },
      client=other,
    )
    |> ignore
    let (mine, theirs) = logs_of(s, e, me)
    assert_eq(mine, "", msg="client=\{me}")
    assert_eq(
      theirs,
      "\"Zeta\" \"B2\" {\"formula\":\"A3\"} {\"formula\":\"#REF!\"}",
      msg="client=\{me}",
    )
  }
}

///|
test "記録: エージェントの clear は人の記録を消さない。JSON は changes と同じ形" {
  let s = write_state()
  let e = Edits::new()
  set_as(s, e, "web", "A1", "2") |> ignore
  set_as(s, e, "", "D1", "5") |> ignore
  assert_eq(changes_json(s, e, e.agent, true), {
    "version": 2,
    "saved_version": 0,
    "changes": [
      {
        "sheet": "Zeta",
        "at": "D1",
        "before": { "value": Json::null() },
        "after": { "value": 5 },
        "text": "5",
        "before_text": "",
        "after_text": "5",
        "version": 2,
        "op": "set",
        "styled": false,
      },
    ],
    "removed": [],
  })
  assert_eq(
    logs_of(s, e, ""),
    ("", "\"Zeta\" \"A1\" {\"value\":1} {\"value\":2}"),
  )
}

///|
test "記録: シートの名前を変えると、両方の記録が新しい名前に付き替わる" {
  let s = write_state()
  let e = Edits::new()
  set_as(s, e, "web", "A1", "2") |> ignore
  set_as(s, e, "", "D1", "5") |> ignore
  let cs = @comment.Comments::new()
  let (status, _, _) = parts_of(
    handle_sheet(s, e, cs, RenameSheet, "{\"sheet\":\"Zeta\",\"name\":\"Zed\"}"),
    e,
  )
  assert_eq(status, 200)
  assert_eq(
    logs_of(s, e, ""),
    (
      "\"Zed\" \"D1\" {\"value\":null} {\"value\":5}", "\"Zed\" \"A1\" {\"value\":1} {\"value\":2}",
    ),
  )
}

///|
test "記録: 人とエージェントの set と move と並べ替えをどう並べても、1 つのセルは片方の記録にだけあり、set した直後のセルは相手の記録に無い" {
  // 固定の種の線形合同法。並びが落ちたら、その手を上の表に足す
  let mut seed = 20261206L
  let next = (n : Int32) => {
    seed = (seed * 6364136223846793005L + 1442695040888963407L) &
      0x7fffffffffffffffL
    ((seed >> 33) % n.to_int64()).to_int()
  }
  let cells = ["A1", "B1", "C1", "A2", "B2", "C2", "A3", "B3", "C3"]
  // 1 は A1 の最初の中身。元に戻す（before に戻る）手を必ず含める
  let values = ["1", "2", "null"]
  for round = 0; round < 200; round = round + 1 {
    let s = write_state()
    let e = Edits::new()
    let cs = @comment.Comments::new()
    let steps = []
    for step = 0; step < 20; step = step + 1 {
      let client = if next(2) == 0 { "web" } else { "" }
      let at = cells[next(cells.length())]
      let kind = next(4)
      if kind == 0 {
        let order = if next(2) == 0 { "asc" } else { "desc" }
        steps.push("\{client}:sort \{order}")
        let body : Json = {
          "sheet": "Zeta",
          "range": "A1:C3",
          "keys": [{ "col": "A", "order": Json::string(order) }],
        }
        post_sort(s, e, cs, body.stringify(), writer=as_writer(client))
        |> ignore
      } else if kind == 1 {
        let to = cells[next(cells.length())]
        steps.push("\{client}:move \{at}→\{to}")
        send_move(
          s,
          e,
          cs,
          { "sheet": "Zeta", "from": Json::string(at), "to": Json::string(to) },
          writer=as_writer(client),
        )
        |> ignore
      } else {
        let v = values[next(values.length())]
        steps.push("\{client}:set \{at}=\{v}")
        let was = entry_at(s, "Zeta", at)
        let (_, reply, _) = set_as(s, e, client, at, v)
        let (_, theirs) = e.logs(Writer::of_header(Some(client)))
        // 断った書き込み（配列数式の持ち主など）は書いていないので外さない。人の同じ中身の書き直し（F2 の後の
        // Enter）も、エージェントの記録を外さない決まり
        let refused = match get(reply, "skipped") {
          Array(list) => list.iter().any(c => get(c, "at") == Json::string(at))
          _ => false
        }
        let same = entry_at(s, "Zeta", at) == was && client != ""
        assert_false(
          !refused &&
          !same &&
          theirs.cells.contains({
            sheet: "Zeta",
            at: @core.CellRef::parse(at).unwrap(),
          }),
          msg="round \{round}: " + steps.join(" / "),
        )
      }
      // 帯のボタンの件数は、一覧に出る版の数と同じ
      let shown : Map[String, Unit] = Map([])
      let listed = changes_json(s, e, e.agent, false)
      for key in ["changes", "removed"] {
        if get(listed, key) is Array(list) {
          for x in list {
            shown[get(x, "version").stringify()] = ()
          }
        }
      }
      assert_eq(
        agent_writes(s, e),
        shown.length(),
        msg="round \{round}: " + steps.join(" / "),
      )
      for key, _ in e.human.cells {
        assert_false(
          e.agent.cells.contains(key),
          msg="round \{round}: \{key.at.to_a1()} が両方の記録にある: " +
            steps.join(" / "),
        )
      }
    }
  }
}

///|
/// 記録 log の changes を「番地 before version」の文で読む（シート、行、列の順）。
fn versions_of(s : State, e : Edits, log : ChangeLog) -> Array[String] {
  match get(changes_json(s, e, log, false), "changes") {
    Array(list) =>
      list.map(c => {
        "\{get(c, "sheet").stringify()}!\{get(c, "at").stringify()} \{get(c, "before").stringify()} v\{get(c, "version").stringify()}"
      })
    _ => ["?"]
  }
}

///|
test "記録: version はセルを最後に書いた書き込みの版で、運ばれた記録、戻った記録、ずれた記録は元の版のまま" {
  // (名前, 手, 人の記録とエージェントの記録の期待)
  let cases : Array[
    (
      String,
      (State, Edits, @comment.Comments) -> Unit,
      (Array[String], Array[String]),
    ),
  ] = [
    (
      "1 回の set の 2 セルは同じ版",
      (s, e, _) => {
        send(
          s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":2},{\"at\":\"D1\",\"value\":5}]}",
        )
        |> ignore
      },
      (
        [],
        [
          "\"Zeta\"!\"A1\" {\"value\":1} v1", "\"Zeta\"!\"D1\" {\"value\":null} v1",
        ],
      ),
    ),
    (
      "同じセルを 2 回書くと before は最初、版は 2 回目",
      (s, e, _) => {
        set_as(s, e, "", "A1", "2") |> ignore
        set_as(s, e, "", "A1", "3") |> ignore
      },
      ([], ["\"Zeta\"!\"A1\" {\"value\":1} v2"]),
    ),
    (
      "move の元と先と、書き換えた式は move の版",
      (s, e, cs) => {
        set_as(s, e, "", "D1", "5") |> ignore
        send_move(s, e, cs, { "sheet": "Zeta", "from": "A1", "to": "E5" })
        |> ignore
      },
      (
        [],
        [
          "\"Zeta\"!\"A1\" {\"value\":1} v2", "\"Zeta\"!\"B1\" {\"formula\":\"A1+1\"} v2",
          "\"Zeta\"!\"C1\" {\"formula\":\"A1:A2\"} v2", "\"Zeta\"!\"D1\" {\"value\":null} v1",
          "\"Zeta\"!\"E5\" {\"value\":null} v2", "\"Alpha\"!\"A1\" {\"formula\":\"Zeta!A1*10\"} v2",
        ],
      ),
    ),
    (
      "エージェントの move で運ばれた人の記録は、人の書いた版のまま",
      (s, e, cs) => {
        set_as(s, e, "web", "E5", "7") |> ignore
        send_move(s, e, cs, { "sheet": "Zeta", "from": "E5", "to": "E9" })
        |> ignore
      },
      (
        ["\"Zeta\"!\"E9\" {\"value\":null} v1"],
        ["\"Zeta\"!\"E5\" {\"value\":7} v2"],
      ),
    ),
    (
      "並べ替えで中身の変わったセルは並べ替えの版",
      (s, e, cs) => {
        set_as(s, e, "", "D1", "3") |> ignore
        set_as(s, e, "", "D2", "1") |> ignore
        let body : Json = {
          "sheet": "Zeta",
          "range": "D1:D2",
          "keys": [{ "col": "D", "order": "asc" }],
        }
        post_sort(s, e, cs, body.stringify()) |> ignore
      },
      (
        [],
        [
          "\"Zeta\"!\"D1\" {\"value\":null} v3", "\"Zeta\"!\"D2\" {\"value\":null} v3",
        ],
      ),
    ),
    (
      "行の挿入でずれた記録は、書いた版のまま",
      (s, e, cs) => {
        set_as(s, e, "", "A3", "5") |> ignore
        send_lines(s, e, cs, Rows, Insert, { "sheet": "Zeta", "at": 0 })
        |> ignore
      },
      ([], ["\"Zeta\"!\"A4\" {\"value\":null} v1"]),
    ),
    (
      "行の削除を元に戻すと、消えた帯の記録が元の版で戻る",
      (s, e, cs) => {
        set_as(s, e, "", "D3", "5") |> ignore
        let (_, deleted, _) = send_lines(s, e, cs, Rows, Delete, {
          "sheet": "Zeta",
          "at": 2,
        })
        send_lines(s, e, cs, Rows, Insert, undo_of(deleted)) |> ignore
      },
      ([], ["\"Zeta\"!\"D3\" {\"value\":null} v1"]),
    ),
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    (c.1)(s, e, @comment.Comments::new())
    let got = (versions_of(s, e, e.human), versions_of(s, e, e.agent))
    assert_eq(got, c.2, msg=c.0 + ": " + @debug.to_string(got))
  }
}

///|
test "agent_writes: 一覧に出るエージェントの書き込みの数を、セルと削除の版を重ねずに数える" {
  // (名前, 手, 期待の数)
  let cases : Array[(String, (State, Edits, @comment.Comments) -> Unit, Int32)] = [
    ("書き込みが無い", (_, _, _) => (), 0),
    (
      "1 回の set の 2 セルは 1",
      (s, e, _) => {
        send(
          s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":2},{\"at\":\"D1\",\"value\":5}]}",
        )
        |> ignore
      },
      1,
    ),
    (
      "別のセルへ 2 回は 2",
      (s, e, _) => {
        set_as(s, e, "", "A1", "2") |> ignore
        set_as(s, e, "", "D1", "5") |> ignore
      },
      2,
    ),
    (
      "同じセルへ 2 回は 1",
      (s, e, _) => {
        set_as(s, e, "", "A1", "2") |> ignore
        set_as(s, e, "", "A1", "3") |> ignore
      },
      1,
    ),
    (
      "書いて元の中身に戻したセルは数えない",
      (s, e, _) => {
        set_as(s, e, "", "A1", "2") |> ignore
        set_as(s, e, "", "A1", "1") |> ignore
      },
      0,
    ),
    (
      "人が上書きしたセルは数えない",
      (s, e, _) => {
        set_as(s, e, "", "D1", "5") |> ignore
        set_as(s, e, "web", "D1", "6") |> ignore
      },
      0,
    ),
    (
      "人の書き込みだけなら 0",
      (s, e, _) => set_as(s, e, "web", "D1", "6") |> ignore,
      0,
    ),
    (
      "見た後は 0 で、続けて書くと 1",
      (s, e, _) => {
        set_as(s, e, "", "D1", "5") |> ignore
        changes_json(s, e, e.agent, true) |> ignore
        set_as(s, e, "", "D2", "5") |> ignore
      },
      1,
    ),
    (
      "行の削除と、その削除で #REF! になった式は同じ版で 1",
      (s, e, cs) => {
        // 人が書いた D5 の式が、エージェントの削除で #REF! になる
        send(
          s,
          e,
          "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"D5\",\"formula\":\"A3\"}]}",
          writer=Human(client="web"),
        )
        |> ignore
        send_lines(s, e, cs, Rows, Delete, { "sheet": "Zeta", "at": 2 })
        |> ignore
      },
      1,
    ),
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    (c.1)(s, e, @comment.Comments::new())
    assert_eq(
      agent_writes(s, e),
      c.2,
      msg=c.0 + ": " + changes_json(s, e, e.agent, false).stringify(),
    )
  }
}

///|
test "記録: 表の見出しを書いて綴りの変わった式は、見出しを書いた書き込みの版" {
  let s = table_state()
  s.calc.set_cell(
    "Zeta",
    { row: 0, col: 3, },
    @core.Cell::new(Empty, formula=@core.Formula::normal("SUM(Sales[b])")),
  )
  |> ignore
  let e = Edits::new()
  set_as(s, e, "", "H9", "1") |> ignore
  send(s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"B1\",\"value\":\"c\"}]}")
  |> ignore
  assert_eq(versions_of(s, e, e.agent), [
    "\"Zeta\"!\"B1\" {\"value\":\"b\"} v2", "\"Zeta\"!\"D1\" {\"formula\":\"SUM(Sales[b])\"} v2",
    "\"Zeta\"!\"H9\" {\"value\":null} v1",
  ])
}

///|
test "記録: 人の書き込みを元に戻すと、書き込みの前の記録に戻り、やり直すと戻す前の記録に戻る。後でほかが書いたセルは戻さない" {
  // (名前, 人が書く前にエージェントが書くか, 人が書いた後にエージェントが A1 を書くか, 元に戻した後の (人, エージェント) の記録)
  let cases = [
    (
      "エージェントが書いたセルを人が書いて戻すと、エージェントの記録に戻る",
      true,
      false,
      ("", "\"Zeta\" \"A1\" {\"value\":1} {\"value\":2}"),
    ),
    (
      "人だけが書いたセルを戻すと、どちらの記録にも残らない",
      false,
      false,
      ("", ""),
    ),
    (
      "人が書いた後にエージェントが書いたセルは、書かず、エージェントの記録のまま",
      true,
      true,
      ("", "\"Zeta\" \"A1\" {\"value\":3} {\"value\":5}"),
    ),
  ]
  for c in cases {
    let (name, agent_first, agent_after, want) = c
    let s = write_state()
    let e = Edits::new()
    if agent_first {
      set_as(s, e, "", "A1", "2") |> ignore
    }
    let before = logs_of(s, e, "web")
    let (_, reply, _) = set_as(s, e, "web", "A1", "3")
    if agent_after {
      set_as(s, e, "", "A1", "5") |> ignore
    }
    let after = logs_of(s, e, "web")
    let (status, undone, _) = send(
      s,
      e,
      revert_body(reply),
      writer=Human(client="web"),
    )
    assert_eq(status, 200, msg=name)
    assert_eq(logs_of(s, e, "web"), want, msg=name)
    if !agent_after {
      assert_eq(logs_of(s, e, "web"), before, msg=name)
      // 元に戻した返事から戻す本文は、やり直し
      send(s, e, revert_body(undone), writer=Human(client="web")) |> ignore
      assert_eq(logs_of(s, e, "web"), after, msg=name)
    }
  }
}

///|
/// エージェントの記録の各セルを、画面の一覧の「元に戻す」と同じ形（@view.undo_change）で人が書き戻す本文。
/// with_kind が偽なら before_kind を読まない（直す前の画面の形）。
fn revert_agent_body(s : State, e : Edits, with_kind~ : Bool) -> String {
  guard changes_json(s, e, e.agent, false)
    is Object({ "changes": Array(list), .. }) else {
    abort("changes")
  }
  let cells = list.map(c => {
    guard get(c, "at") is String(a1) &&
      @core.CellRef::parse(a1) is Some(at) &&
      @view.entry_of_json(get(c, "before")) is Ok(before) &&
      @view.entry_of_json(get(c, "after")) is Ok(after) else {
      abort("change")
    }
    if with_kind {
      @view.undo_change(
        at,
        @view.RecordedEntry::of_json(
          Some(get(c, "before")),
          Some(get(c, "before_kind")),
        ).unwrap(),
        after,
      ).unwrap()
    } else {
      { at, entry: before, expect: Some(after), style: None, kind: None, }
    }
  })
  let body : @view.SetBody = { sheet: "S", cells, base: None, undoes: None, }
  body.to_json().stringify()
}

///|
test "記録: before_kind は書く前の式の種類で、一覧から元に戻すとシートの XML が元と同じになる" {
  // A1 は範囲を暗黙の共通部分で読む普通の式（こぼれる式なら A1:A2 にこぼれる）、C1 はこぼれる式（cm で動的配列の印を指す）
  let sheet = @testbook.sheet_xml(
    "<row r=\"1\"><c r=\"A1\"><f>B1:B2</f><v>1</v></c><c r=\"B1\"><v>1</v></c>" +
    "<c r=\"C1\" cm=\"1\"><f t=\"array\" ref=\"C1:C2\">SEQUENCE(2)</f><v>1</v></c></row>" +
    "<row r=\"2\"><c r=\"B2\"><v>2</v></c><c r=\"C2\"><v>2</v></c></row>",
  )
  let bytes = @testbook.build(
    @testbook.with_part(
      @testbook.with_metadata(
        @testbook.minimal_parts(),
        @testbook.dynamic_metadata,
      ),
      "xl/worksheets/sheet1.xml",
      Some(sheet),
    ),
  )
  let sheet_of = (b : Bytes) => {
    let archive = @zip.read_all(b) catch { e => abort("\{e}") }
    @utf8.decode_lossy(archive.get("xl/worksheets/sheet1.xml").unwrap())
  }
  // (名前, 本文に kind を付けるか, 保存したシートが元と同じか)
  let cases : Array[(String, Bool, Bool)] = [
    ("before_kind で書き戻す", true, true),
    // 直す前の形。普通の式がこぼれる式になり、<f t="array"> と cm が付く
    ("kind を付けないとこぼれる式になる", false, false),
  ]
  for c in cases {
    let book = @xlsx.Book::open(bytes) catch { e => abort("\{e}") }
    let s = State::new(File(place=BookPlace::at("/w/b.xlsx"), book~), 46024.0)
    let original = sheet_of(saved_bytes(s))
    let e = Edits::new()
    let (status, _, _) = send(
      s, e, "{\"sheet\":\"S\",\"cells\":[{\"at\":\"A1\",\"value\":5},{\"at\":\"C1\",\"value\":7}]}",
    )
    assert_eq(status, 200)
    let kinds = match changes_json(s, e, e.agent, false) {
      Object({ "changes": Array(list), .. }) =>
        list.map(c => (get(c, "at"), get(c, "before_kind")))
      _ => abort("changes")
    }
    assert_eq(kinds, [
      (Json::string("A1"), Json::string("normal")),
      (Json::string("C1"), Json::string("spill")),
    ])
    let (status, reply, _) = send(
      s,
      e,
      revert_agent_body(s, e, with_kind=c.1),
      writer=Human(client="web"),
    )
    assert_eq(status, 200, msg=c.0)
    assert_eq(get(reply, "skipped"), Json::array([]), msg=c.0)
    assert_eq(sheet_of(saved_bytes(s)) == original, c.2, msg=c.0)
  }
}

///|
test "記録: 配列数式を動かすと、元のセルの before_kind は array（set で書き戻せないと一覧に分かる）" {
  let bytes = @testbook.build(
    @testbook.with_part(
      @testbook.minimal_parts(),
      "xl/worksheets/sheet1.xml",
      Some(
        @testbook.sheet_xml(
          "<row r=\"1\"><c r=\"A1\"><v>1</v></c><c r=\"B1\"><f t=\"array\" ref=\"B1\">A1*2</f><v>2</v></c></row>",
        ),
      ),
    ),
  )
  let book = @xlsx.Book::open(bytes) catch { e => abort("\{e}") }
  let s = State::new(File(place=BookPlace::at("/w/b.xlsx"), book~), 46024.0)
  let e = Edits::new()
  let (status, _, _) = post_move(
    s,
    e,
    @comment.Comments::new(),
    "{\"sheet\":\"S\",\"from\":\"B1\",\"to\":\"D1\"}",
  )
  assert_eq(status, 200)
  let kinds = match changes_json(s, e, e.agent, false) {
    Object({ "changes": Array(list), .. }) =>
      list.map(c => (get(c, "at"), get(c, "before_kind")))
    _ => abort("changes")
  }
  assert_eq(kinds, [
    (Json::string("B1"), Json::string("array")),
    (Json::string("D1"), Json::null()),
  ])
}

///|
test "記録: 人が 30,000 セルを 1 回で書いて元に戻すと、記録が書き込みの前に戻る（控えの絞りがセルの数の 2 乗にならない）" {
  let s = write_state()
  let e = Edits::new()
  let n = 30000
  let cells = Array::makei(n, i => {
    let c : Json = { "at": Json::string("A\{i + 1}"), "value": 7 }
    c
  })
  let body : Json = { "sheet": "Zeta", "cells": Json::array(cells) }
  let (status, reply, _) = send(
    s,
    e,
    body.stringify(),
    writer=Human(client="web"),
  )
  assert_eq(status, 200)
  let written = @view.SetReply::of_json(reply).unwrap().written
  assert_eq(written.length(), n)
  let undo = @view.revert_body("Zeta", written, version=Some(e.version.now))
  let (status, _, _) = send(
    s,
    e,
    undo.to_json().stringify(),
    writer=Human(client="web"),
  )
  assert_eq(status, 200)
  assert_eq(e.human.cells.length(), 0)
}

///|
/// シート Zeta のセル a1 の記録の鍵。
fn zeta_key(a1 : String) -> @calc.CellKey {
  { sheet: "Zeta", at: @core.CellRef::parse(a1).unwrap(), }
}

///|
test "記録: 1 回の書き込みの一部が後でほかに書かれたら、戻すときは戻したセルの記録だけを書き戻す" {
  let s = write_state()
  let e = Edits::new()
  let (_, reply, _) = send(
    s,
    e,
    "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"C5\",\"value\":3},{\"at\":\"D5\",\"value\":4}]}",
    writer=Human(client="web"),
  )
  set_as(s, e, "", "D5", "9") |> ignore
  let (status, undone, _) = send(
    s,
    e,
    revert_body(reply),
    writer=Human(client="web"),
  )
  assert_eq(status, 200)
  assert_eq(entry_at(s, "Zeta", "C5"), Value(Empty))
  assert_eq(entry_at(s, "Zeta", "D5"), Value(Number(9.0)))
  guard get(undone, "skipped") is Array([skip]) else { abort("skipped") }
  assert_eq(get(skip, "at"), Json::string("D5"))
  assert_eq(get(skip, "why"), Json::string("changed"))
  // D5 は、エージェントが人の 4 を 9 にした記録のまま
  assert_eq(
    logs_of(s, e, "web"),
    ("", "\"Zeta\" \"D5\" {\"value\":4} {\"value\":9}"),
  )
}

///|
test "記録: set を元に戻しても記録を書き戻さない場合と、控えの境" {
  let k = KEPT_FOR_UNDO
  // (名前, 手, 戻した後に A のエージェントの記録が戻っているか)
  // どの手も、エージェントが C5 を 2 にした後に人が C5 を 3 にし（r0）、最後に r0 を戻す
  let cases : Array[(String, Int32, Bool)] = [
    ("ほかに何もしない", 0, true),
    (
      "後でエージェントが k + 1 回書いても、人の控えは押し出されない",
      1, true,
    ),
    (
      "後で人が k 回書くと、最初の書き込みの控えは押し出される",
      2, false,
    ),
    (
      "後で行を足し、戻さないと、番地が合わないので書き戻さない",
      3, false,
    ),
    ("サーバーを起動し直した後（控えが無い）", 4, false),
  ]
  for c in cases {
    let s = write_state()
    let mut e = Edits::new()
    set_as(s, e, "", "C5", "2") |> ignore
    let (_, r0, _) = set_as(s, e, "web", "C5", "3")
    let mut at = "C5"
    match c.1 {
      1 =>
        for i in 0..<(k + 1) {
          set_as(s, e, "", "F\{i + 1}", "1") |> ignore
        }
      2 =>
        for i in 0..<k {
          set_as(s, e, "web", "F\{i + 1}", "1") |> ignore
        }
      3 => {
        let (status, _, _) = send_lines(
          s,
          e,
          @comment.Comments::new(),
          Rows,
          Insert,
          { "sheet": "Zeta", "at": 0 },
        )
        assert_eq(status, 200, msg=c.0)
        at = "C6"
      }
      4 => e = Edits::new()
      _ => ()
    }
    // 画面は、行の編集の後の歩の番地をずらして送る
    let body = revert_body(r0).replace(old="\"C5\"", new="\"\{at}\"")
    let (status, _, _) = send(s, e, body, writer=Human(client="web"))
    assert_eq(status, 200, msg=c.0)
    assert_eq(entry_at(s, "Zeta", at), Value(Number(2.0)), msg=c.0)
    assert_eq(e.agent.cells.contains(zeta_key(at)), c.2, msg=c.0)
    // 書き戻さないときに、ずれる前の番地へ記録を置かない
    if at != "C5" {
      assert_false(e.agent.cells.contains(zeta_key("C5")), msg=c.0)
    }
  }
}

///|
test "記録: 書いた後に行を足して戻さないと、隣のセルの控えを、ずれた番地に書き戻さない" {
  let s = write_state()
  let e = Edits::new()
  // エージェントが C5 だけを書き、人が C5 と C6 を 1 回で書く
  set_as(s, e, "", "C5", "2") |> ignore
  let (_, r0, _) = send(
    s,
    e,
    "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"C5\",\"value\":3},{\"at\":\"C6\",\"value\":4}]}",
    writer=Human(client="web"),
  )
  let (status, _, _) = send_lines(
    s,
    e,
    @comment.Comments::new(),
    Rows,
    Insert,
    { "sheet": "Zeta", "at": 0 },
  )
  assert_eq(status, 200)
  // 画面は番地を 1 行ずらして送る（C5 → C6、C6 → C7）
  let body = revert_body(r0)
    .replace(old="\"C6\"", new="\"C7\"")
    .replace(old="\"C5\"", new="\"C6\"")
  let (status, _, _) = send(s, e, body, writer=Human(client="web"))
  assert_eq(status, 200)
  assert_eq(entry_at(s, "Zeta", "C6"), Value(Number(2.0)))
  // 控えは書き戻さない。控えの C5（行を足す前の C5。エージェントの記録がある）を今の C5 に当てると、書いていない
  // 今の C5 にエージェントの記録ができる
  assert_false(e.agent.cells.contains(zeta_key("C5")))
  assert_false(e.agent.cells.contains(zeta_key("C6")))
  // 控えが使えないので、今の中身が before に戻った人の記録（C6 はエージェントの 2、C7 は空）は捨てる
  assert_false(e.human.cells.contains(zeta_key("C6")))
  assert_false(e.human.cells.contains(zeta_key("C7")))
}

///|
/// シート S の sheetData の中身 rows（cm="1" で動的配列の印を指せる）から、ファイルから開いたブックの State を作る。
fn dynamic_state(rows : String) -> State {
  let bytes = @testbook.build(
    @testbook.with_part(
      @testbook.with_metadata(
        @testbook.minimal_parts(),
        @testbook.dynamic_metadata,
      ),
      "xl/worksheets/sheet1.xml",
      Some(@testbook.sheet_xml(rows)),
    ),
  )
  let book = @xlsx.Book::open(bytes) catch { e => abort("\{e}") }
  State::new(File(place=BookPlace::at("/w/b.xlsx"), book~), 46024.0)
}

///|
/// エージェントの記録の (番地, before_kind)。
fn agent_kinds(s : State, e : Edits) -> Array[(Json, Json)] {
  match changes_json(s, e, e.agent, false) {
    Object({ "changes": Array(list), .. }) =>
      list.map(c => (get(c, "at"), get(c, "before_kind")))
    _ => abort("changes")
  }
}

///|
test "記録: エージェントの移動の先と並べ替えのセルの before_kind は、上書きされる前と並べる前の式の種類" {
  // A1 は値、A2 は空（先の C2 は動いてくるセルの無い、上書きだけのセル）。C1 は普通の式、C2 はこぼれる式（C2:C3）
  let rows = "<row r=\"1\"><c r=\"A1\"><v>1</v></c><c r=\"B1\"><v>5</v></c><c r=\"C1\"><f>B1:B2</f><v>5</v></c></row>" +
    "<row r=\"2\"><c r=\"B2\"><v>6</v></c><c r=\"C2\" cm=\"1\"><f t=\"array\" ref=\"C2:C3\">SEQUENCE(2)</f><v>1</v></c></row>" +
    "<row r=\"3\"><c r=\"C3\"><v>2</v></c></row>"
  let s = dynamic_state(rows)
  let e = Edits::new()
  let (status, _, _) = post_move(
    s,
    e,
    @comment.Comments::new(),
    "{\"sheet\":\"S\",\"from\":\"A1:A2\",\"to\":\"C1\"}",
  )
  assert_eq(status, 200)
  let kinds = agent_kinds(s, e)
  assert_true(
    kinds.contains((Json::string("C1"), Json::string("normal"))),
    msg=@debug.to_string(kinds),
  )
  assert_true(
    kinds.contains((Json::string("C2"), Json::string("spill"))),
    msg=@debug.to_string(kinds),
  )
  // 並べ替え: A1 は普通の式（=10）、A2 は値 1。昇順で入れ替わる
  let s = dynamic_state(
    "<row r=\"1\"><c r=\"A1\"><f>5+5</f><v>10</v></c></row><row r=\"2\"><c r=\"A2\"><v>1</v></c></row>",
  )
  let e = Edits::new()
  let (status, _, _) = post_sort(
    s,
    e,
    @comment.Comments::new(),
    "{\"sheet\":\"S\",\"range\":\"A1:A2\",\"keys\":[{\"col\":\"A\",\"order\":\"asc\"}],\"header\":false}",
  )
  assert_eq(status, 200)
  assert_eq(agent_kinds(s, e), [
    (Json::string("A1"), Json::string("normal")),
    (Json::string("A2"), Json::null()),
  ])
}

///|
/// エージェントの記録の、番地 at の (op, styled)。記録に無ければ None。
fn agent_op(s : State, e : Edits, at : String) -> (Json, Json)? {
  guard changes_json(s, e, e.agent, false)
    is Object({ "changes": Array(list), .. }) else {
    abort("changes")
  }
  list
  .iter()
  .find_first(c => get(c, "at") == Json::string(at))
  .map(c => (get(c, "op"), get(c, "styled")))
}

///|
test "記録: op と styled は、記録を消してからそのセルを変えた操作を合わせたもの" {
  let cell = (a1 : String, v : String) => {
    "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"\{a1}\",\"value\":\{v}}]}"
  }
  let dated = (a1 : String, v : String) => {
    "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"\{a1}\",\"value\":\{v},\"num_fmt\":14}]}"
  }
  let set = (b : String) => (s : State, e : Edits) => send(s, e, b) |> ignore
  // セル at に、セル from の書式の番号を値と一緒に貼る（値は今のまま）
  let restyle = (at : String, from : String) => {
    (s : State, e : Edits) => {
      let z = s.book.sheet("Zeta").unwrap()
      let n = z.get(@core.CellRef::parse(from).unwrap()).unwrap().style
      let v = z.get(@core.CellRef::parse(at).unwrap()).unwrap().value
      guard v is Number(x) else { abort("restyle") }
      send(
        s,
        e,
        "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"\{at}\",\"value\":\{x},\"style_set\":\{n}}]}",
      )
      |> ignore
    }
  }
  let move_to = (from : String, to : String) => {
    (s : State, e : Edits) => {
      let (status, _, _) = post_move(
        s,
        e,
        @comment.Comments::new(),
        "{\"sheet\":\"Zeta\",\"from\":\"\{from}\",\"to\":\"\{to}\"}",
      )
      guard status == 200 else { abort("move") }
    }
  }
  let sort = (range : String) => {
    (s : State, e : Edits) => {
      let (status, _, _) = send_sort(s, e, @comment.Comments::new(), {
        "sheet": "Zeta",
        "range": Json::string(range),
        "keys": [{ "col": "G", "order": "asc" }],
        "header": false,
      })
      guard status == 200 else { abort("sort") }
    }
  }
  // (名前, 操作, 見るセル, (op, styled))
  let cases : Array[
    (String, Array[(State, Edits) -> Unit], String, (String, Bool)),
  ] = [
    ("値だけの set", [set(cell("D1", "5"))], "D1", ("set", false)),
    (
      "日付の形式が付く set",
      [set(dated("D1", "46441"))],
      "D1",
      ("set", true),
    ),
    (
      "値だけの set の後に形式の付く set",
      [set(cell("D1", "5")), set(dated("D1", "46441"))],
      "D1",
      ("set", true),
    ),
    (
      "形式の付く set の後に値だけの set でも、書式が変わったことは残る",
      [set(dated("D1", "46441")), set(cell("D1", "46442"))],
      "D1",
      ("set", true),
    ),
    (
      "値の同じ set は形式が付く打ち込みでも書かない",
      [set(cell("D1", "46441")), set(dated("D1", "46441"))],
      "D1",
      ("set", false),
    ),
    (
      "値の同じ貼り付けで書式だけが変わった",
      [set(dated("D9", "1")), set(cell("D1", "46441")), restyle("D1", "D9")],
      "D1",
      ("set", true),
    ),
    (
      "形式がもう付いたセルに日付を書いても書式は変わらない",
      [
        set(dated("D1", "46441")),
        set(dated("D2", "46441")),
        set(cell("D2", "1")),
      ],
      "D2",
      ("set", true),
    ),
    (
      "範囲の移動の先",
      [set(cell("E1", "7")), move_to("E1", "F1")],
      "F1",
      ("move", false),
    ),
    (
      "範囲の移動の元（書く前に値のあったセル）",
      [move_to("A1", "F1")],
      "A1",
      ("move", false),
    ),
    (
      "移動の後に値だけの set でも移動のまま",
      [set(cell("E1", "7")), move_to("E1", "F1"), set(cell("F1", "8"))],
      "F1",
      ("move", false),
    ),
    (
      "並べ替え",
      [set(cell("G1", "2")), set(cell("G2", "1")), sort("G1:G2")],
      "G1",
      ("sort", false),
    ),
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    for f in c.1 {
      f(s, e)
    }
    assert_eq(
      agent_op(s, e, c.2),
      Some((Json::string(c.3.0), Json::boolean(c.3.1))),
      msg=c.0,
    )
  }
}

///|
test "元に戻す書き込み: 控えがあれば操作の前の記録に戻し、控えが無ければ今の中身が before と同じ記録だけを捨てる" {
  // 人が A1 を 1 → 2（版 1）、1（版 2。記録の before と同じ中身）、5（版 3）と書いた後に、版 undoes を元に戻す本文で
  // A1 に value を書く。(説明, undoes, value, A1 の人の記録が残るか)
  let cases : Array[(String, Int32, String, Bool)] = [
    (
      "控えがある: 版 3 の前の記録（before が 1）に戻す", 3, "1",
      true,
    ),
    (
      "控えが無い: 今の中身が before と同じなので捨てる", 99,
      "1", false,
    ),
    (
      "控えが無い: 今の中身が before と違うので残す", 99, "7", true,
    ),
  ]
  for c in cases {
    let (what, undoes, value, kept) = c
    let s = write_state()
    let e = Edits::new()
    for v in ["2", "1", "5"] {
      set_as(s, e, "web", "A1", v) |> ignore
    }
    let body = "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":\{value}}],\"undoes\":\{undoes}}"
    let (status, _, _) = send(s, e, body, writer=Human(client="web"))
    assert_eq(status, 200, msg=what)
    assert_eq(
      e.human.cells.contains({
        sheet: "Zeta",
        at: @core.CellRef::parse("A1").unwrap(),
      }),
      kept,
      msg=what,
    )
  }
}

///|
test "記録: before_text と after_text は、中身をセルの今の表示の形式で見せる" {
  let s = write_state()
  let e = Edits::new()
  // 数を書いた D1 に、後から日付の形式を付けて数を書き直す。before の 5 も日付の形式で見せる
  set_as(s, e, "", "D1", "5") |> ignore
  set_as(s, e, "web", "A1", "2") |> ignore
  let body : Json = {
    "sheet": "Zeta",
    "cells": [{ "at": "D1", "value": 46361, "num_fmt": 14 }],
  }
  send(s, e, body.stringify(), writer=Human(client="web")) |> ignore
  let got = match get(changes_json(s, e, e.human, false), "changes") {
    Array(list) =>
      list.map(c => {
        (
          get(c, "at").stringify(),
          get(c, "before_text").stringify(),
          get(c, "after_text").stringify(),
          get(c, "text").stringify(),
        )
      })
    _ => []
  }
  // 標準の A1 は数のまま、日付の形式の D1 は before も after も日付
  assert_eq(got, [
    ("\"A1\"", "\"1\"", "\"2\"", "\"2\""),
    ("\"D1\"", "\"1/5/1900\"", "\"12/5/2026\"", "\"12/5/2026\""),
  ])
}

///|
test "元に戻す移動: 控えが押し出された後は、移動の元と先のうち、今の中身が before と同じ記録を両方の書き手から捨てる" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  // エージェントが F1 を、人が D1 を書き、人が D1 を F1 へ動かす
  set_as(s, e, "", "F1", "9") |> ignore
  set_as(s, e, "web", "D1", "5") |> ignore
  let (status, reply, _) = send_move(
    s,
    e,
    cs,
    { "sheet": "Zeta", "from": "D1", "to": "F1" },
    writer=Human(client="web"),
  )
  assert_eq(status, 200)
  // 人の書き込みを KEPT_FOR_UNDO 回より多く続け、移動の記録の控えを押し出す
  for i in 0..<=KEPT_FOR_UNDO {
    set_as(s, e, "web", "H1", (i + 100).to_string()) |> ignore
  }
  let (status, _, _) = send_move(
    s,
    e,
    cs,
    undo_of(reply),
    writer=Human(client="web"),
  )
  assert_eq(status, 200)
  assert_eq(entry_at(s, "Zeta", "D1"), Value(Number(5.0)))
  assert_eq(entry_at(s, "Zeta", "F1"), Value(Number(9.0)))
  // F1 はエージェントの 9 に戻った（人の記録の before）ので、人の記録は捨てる。D1 は 5 で、人の記録の before（空）と違うので残る
  let has = (log : ChangeLog, a1 : String) => log.cells.contains(zeta_key(a1))
  assert_eq(
    (has(e.human, "D1"), has(e.human, "F1"), has(e.agent, "F1")),
    (true, false, false),
  )
}

///|
test "元に戻す移動: 控えが押し出された後は、範囲の中のエージェントの記録も、今の中身が before と同じなら捨て、違えば残す" {
  // エージェントが E1 と E2 を書き、E1 だけを元の空に書き戻す（E1 の記録は before と今が同じ）。人が D1:E2 を D5 へ動かし、
  // 控えを押し出してから移動を元に戻す
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  set_as(s, e, "", "E1", "7") |> ignore
  set_as(s, e, "", "E1", "null") |> ignore
  set_as(s, e, "", "E2", "8") |> ignore
  let (status, reply, _) = send_move(
    s,
    e,
    cs,
    { "sheet": "Zeta", "from": "D1:E2", "to": "D5" },
    writer=Human(client="web"),
  )
  assert_eq(status, 200)
  for i in 0..<=KEPT_FOR_UNDO {
    set_as(s, e, "web", "H1", (i + 100).to_string()) |> ignore
  }
  assert_eq(
    send_move(s, e, cs, undo_of(reply), writer=Human(client="web")).0,
    200,
  )
  let agent = e.agent.cells.keys().map(k => k.at.to_a1()).collect()
  agent.sort_by((a, b) => a.lexical_compare(b))
  assert_eq(agent, ["E2"])
}

///|
test "Writer::of_header: x-xcel-client を名乗れば人、無いか空ならエージェント" {
  let cases : Array[(String?, Writer, String)] = [
    (None, Agent, ""),
    (Some(""), Agent, ""),
    (Some("w"), Human(client="w"), "w"),
  ]
  for c in cases {
    let w = Writer::of_header(c.0)
    assert_eq((c.0, w), (c.0, c.1))
    assert_eq((c.0, w.client()), (c.0, c.2))
  }
}

///|
test "set、move、sort: 書き手はヘッダーで決め、本文に client の鍵があっても読まない" {
  // (口, 本文の client, 書き手, 人の記録に入るか)。エージェントの記録には、人の記録に入らないときに入る
  let cases : Array[(String, String, Writer, Bool)] = [
    ("set", "web", Agent, false),
    ("set", "", Human(client="w"), true),
    ("move", "web", Agent, false),
    ("move", "", Human(client="w"), true),
    ("sort", "web", Agent, false),
    ("sort", "", Human(client="w"), true),
  ]
  for c in cases {
    let (path, client, writer, human) = c
    let e = Edits::new()
    let cs = @comment.Comments::new()
    let (status, _, _) = match path {
      "set" =>
        parts_of(
          handle_set(
            write_state(),
            e,
            "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"B2\",\"value\":9}],\"client\":\"\{client}\"}",
            writer~,
          ),
          e,
        )
      "move" =>
        parts_of(
          handle_move(
            write_state(),
            e,
            cs,
            "{\"sheet\":\"Zeta\",\"from\":\"A1\",\"to\":\"E9\",\"client\":\"\{client}\"}",
            writer~,
          ),
          e,
        )
      _ =>
        parts_of(
          handle_sort(
            sort_state(),
            e,
            cs,
            "{\"sheet\":\"Data\",\"range\":\"A2:C4\",\"keys\":[{\"col\":\"B\",\"order\":\"asc\"}],\"client\":\"\{client}\"}",
            writer~,
          ),
          e,
        )
    }
    assert_eq((path, client, status), (path, client, 200))
    assert_eq(
      (path, client, !e.human.cells.is_empty(), !e.agent.cells.is_empty()),
      (path, client, human, !human),
    )
    // 元に戻すの控えは、値の書き込みでは人の書き込みだけが作る
    if path == "set" {
      assert_eq(
        (client, e.kept_versions(KeptRecords).is_empty()),
        (client, !human),
      )
    }
  }
}
