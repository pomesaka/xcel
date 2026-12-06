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
