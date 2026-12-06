// エージェントの変更の記録（GET /api/agent-changes）。人の記録と同じ決まりで、書き手の向きが逆。
// 表の行の client は書き手の名乗りで、"web" は人、"" はエージェント。

///|
/// 書き手 client の（自分の記録, 相手の記録）を、changes の [[シート, 番地, before, after], ...] の文で読む。
fn logs_of(s : State, e : Edits, client : String) -> (String, String) {
  let (mine, theirs) = e.logs(client)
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
/// client を名乗る書き込みの本文。
fn set_body(client : String, a1 : String, v : String) -> String {
  "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"\{a1}\",\"value\":\{v}}],\"client\":\"\{client}\"}"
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
    send(s, e, set_body(me, "A1", "2")) |> ignore
    send(s, e, set_body(me, "A1", "3")) |> ignore
    // 下流の B1 は再計算で変わったが、書いたのは A1 だけ
    assert_eq(
      logs_of(s, e, me),
      ("\"Zeta\" \"A1\" {\"value\":1} {\"value\":3}", ""),
      msg="client=\{me}",
    )
    // 相手が書くと書き手の記録から外れ、相手の記録に入る
    send(s, e, set_body(other, "A1", "4")) |> ignore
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
    send(s, e, set_body(c.0, "A1", "2")) |> ignore
    send(s, e, set_body(c.1, "A1", "2")) |> ignore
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
    send(s, e, set_body(other, "E5", "\"h\"")) |> ignore
    let (status, _, _) = send_move(s, e, cs, {
      "sheet": "Zeta",
      "from": "E5",
      "to": "E9",
      "client": Json::string(me),
    })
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
      "/api/rows/delete",
      { "sheet": "Zeta", "at": 2 },
      client=me,
    )
    assert_eq(status, 200)
    let (mine, theirs) = e.logs(me)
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
      "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"B2\",\"formula\":\"A3\"}],\"client\":\"\{me}\"}",
    )
    |> ignore
    send_human_lines(
      s,
      e,
      "/api/rows/delete",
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
  send(s, e, set_body("web", "A1", "2")) |> ignore
  send(s, e, set_body("", "D1", "5")) |> ignore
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
        "version": 2,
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
  send(s, e, set_body("web", "A1", "2")) |> ignore
  send(s, e, set_body("", "D1", "5")) |> ignore
  let cs = @comment.Comments::new()
  let (status, _, _) = handle_sheet(
    s,
    e,
    cs,
    RenameSheet,
    "{\"sheet\":\"Zeta\",\"name\":\"Zed\"}",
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
          "client": Json::string(client),
        }
        handle_sort(s, e, cs, body.stringify()) |> ignore
      } else if kind == 1 {
        let to = cells[next(cells.length())]
        steps.push("\{client}:move \{at}→\{to}")
        send_move(s, e, cs, {
          "sheet": "Zeta",
          "from": Json::string(at),
          "to": Json::string(to),
          "client": Json::string(client),
        })
        |> ignore
      } else {
        let v = values[next(values.length())]
        steps.push("\{client}:set \{at}=\{v}")
        let was = entry_at(s, "Zeta", at)
        let (_, reply, _) = send(s, e, set_body(client, at, v))
        let (_, theirs) = e.logs(client)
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
        send(s, e, set_body("", "A1", "2")) |> ignore
        send(s, e, set_body("", "A1", "3")) |> ignore
      },
      ([], ["\"Zeta\"!\"A1\" {\"value\":1} v2"]),
    ),
    (
      "move の元と先と、書き換えた式は move の版",
      (s, e, cs) => {
        send(s, e, set_body("", "D1", "5")) |> ignore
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
        send(s, e, set_body("web", "E5", "7")) |> ignore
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
        send(s, e, set_body("", "D1", "3")) |> ignore
        send(s, e, set_body("", "D2", "1")) |> ignore
        let body : Json = {
          "sheet": "Zeta",
          "range": "D1:D2",
          "keys": [{ "col": "D", "order": "asc" }],
          "client": "",
        }
        handle_sort(s, e, cs, body.stringify()) |> ignore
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
        send(s, e, set_body("", "A3", "5")) |> ignore
        send_lines(s, e, cs, Rows, Insert, { "sheet": "Zeta", "at": 0 })
        |> ignore
      },
      ([], ["\"Zeta\"!\"A4\" {\"value\":null} v1"]),
    ),
    (
      "行の削除を元に戻すと、消えた帯の記録が元の版で戻る",
      (s, e, cs) => {
        send(s, e, set_body("", "D3", "5")) |> ignore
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
        send(s, e, set_body("", "A1", "2")) |> ignore
        send(s, e, set_body("", "D1", "5")) |> ignore
      },
      2,
    ),
    (
      "同じセルへ 2 回は 1",
      (s, e, _) => {
        send(s, e, set_body("", "A1", "2")) |> ignore
        send(s, e, set_body("", "A1", "3")) |> ignore
      },
      1,
    ),
    (
      "書いて元の中身に戻したセルは数えない",
      (s, e, _) => {
        send(s, e, set_body("", "A1", "2")) |> ignore
        send(s, e, set_body("", "A1", "1")) |> ignore
      },
      0,
    ),
    (
      "人が上書きしたセルは数えない",
      (s, e, _) => {
        send(s, e, set_body("", "D1", "5")) |> ignore
        send(s, e, set_body("web", "D1", "6")) |> ignore
      },
      0,
    ),
    (
      "人の書き込みだけなら 0",
      (s, e, _) => send(s, e, set_body("web", "D1", "6")) |> ignore,
      0,
    ),
    (
      "見た後は 0 で、続けて書くと 1",
      (s, e, _) => {
        send(s, e, set_body("", "D1", "5")) |> ignore
        changes_json(s, e, e.agent, true) |> ignore
        send(s, e, set_body("", "D2", "5")) |> ignore
      },
      1,
    ),
    (
      "行の削除と、その削除で #REF! になった式は同じ版で 1",
      (s, e, cs) => {
        // 人が書いた D5 の式が、エージェントの削除で #REF! になる
        send(
          s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"D5\",\"formula\":\"A3\"}],\"client\":\"web\"}",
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
  s.book
  .sheet("Zeta")
  .unwrap()
  .set(
    { row: 0, col: 3, },
    @core.Cell::new(Empty, formula=@core.Formula::normal("SUM(Sales[b])")),
  )
  |> ignore
  let e = Edits::new()
  send(s, e, set_body("", "H9", "1")) |> ignore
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
      send(s, e, set_body("", "A1", "2")) |> ignore
    }
    let before = logs_of(s, e, "web")
    let (_, reply, _) = send(s, e, set_body("web", "A1", "3"))
    if agent_after {
      send(s, e, set_body("", "A1", "5")) |> ignore
    }
    let after = logs_of(s, e, "web")
    let (status, undone, _) = send(s, e, revert_body(reply, "web"))
    assert_eq(status, 200, msg=name)
    assert_eq(logs_of(s, e, "web"), want, msg=name)
    if !agent_after {
      assert_eq(logs_of(s, e, "web"), before, msg=name)
      // 元に戻した返事から戻す本文は、やり直し
      send(s, e, revert_body(undone, "web")) |> ignore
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
    let kind = if with_kind {
      @view.kind_read_of_json(get(c, "before_kind"))
    } else {
      None
    }
    @view.undo_change(at, before, after, kind).unwrap()
  })
  let body : @view.SetBody = {
    sheet: "S",
    cells,
    client: "web",
    base: None,
    undoes: None,
  }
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
    let s = State::new("b.xlsx", File(path="/w/b.xlsx", book~), 46024.0)
    let original = sheet_of(saved_bytes(s))
    let e = Edits::new()
    let (status, _, _) = handle_set(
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
    let (status, reply, _) = handle_set(
      s,
      e,
      revert_agent_body(s, e, with_kind=c.1),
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
  let s = State::new("b.xlsx", File(path="/w/b.xlsx", book~), 46024.0)
  let e = Edits::new()
  let (status, _, _) = handle_move(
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
  let body : Json = {
    "sheet": "Zeta",
    "cells": Json::array(cells),
    "client": "web",
  }
  let (status, reply, _) = handle_set(s, e, body.stringify())
  assert_eq(status, 200)
  let (_, written) = @view.written_of_reply(reply)
  assert_eq(written.length(), n)
  let undo = @view.revert_body("Zeta", written, "web", version=Some(e.version))
  let (status, _, _) = handle_set(s, e, undo.to_json().stringify())
  assert_eq(status, 200)
  assert_eq(e.human.cells.length(), 0)
}
