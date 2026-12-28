///|
fn comment_json(
  id : String,
  range : String,
  by : Array[String],
  resolved : Bool,
  unsent : Bool,
) -> Json {
  {
    "id": Json::string(id),
    "sheet": "S",
    "range": Json::string(range),
    "thread": Json::array(
      by.map(b => {
        "by": Json::string(b),
        "at": "2026-12-05T21:03:00+09:00",
        "text": "t",
      }),
    ),
    "resolved": Json::boolean(resolved),
    "unsent": Json::boolean(unsent),
  }
}

///|
test "comment_status: 解決、届いていない、返事待ち、返事あり" {
  // (やりとりの書き手, resolved, unsent, 状態)
  let cases : Array[(Array[String], Bool, Bool, CommentStatus)] = [
    (["human"], false, false, Waiting),
    (["human"], false, true, Unsent),
    (["human", "claude"], false, false, Replied),
    (["human", "claude", "human"], false, false, Waiting),
    (["human"], true, false, Resolved),
    (["human"], true, true, Resolved),
  ]
  for i, x in cases {
    let c = @comment.Comment::from_json(comment_json("c1", "A1", x.0, x.1, x.2))
    assert_eq(comment_status(c), x.3, msg="case \{i}")
  }
}

///|
test "CommentBook: 全部を読み、id で置き換え、セルと印は未解決だけ" {
  let book = CommentBook::new()
  let list : Json = {
    "book": "/w/b.xlsx",
    "comments": [
      comment_json("c1", "B2:C3", ["human"], false, false),
      comment_json("c2", "C3", ["human", "claude"], true, false),
      { "id": "bad" },
    ],
  }
  assert_eq(book.reset(list), 1)
  assert_eq(book.items.length(), 2)
  assert_eq(book.at("S", 2, 2).map(c => c.id), ["c1"])
  assert_eq(book.at("S", 0, 0).length(), 0)
  assert_eq(book.at("T", 2, 2).length(), 0)
  assert_eq(book.corners("S").map(m => (m.0, m.1)), [(1, 1)])
  // 返事が届くと置き換わり、並びは変わらない
  book.put(
    @comment.Comment::from_json(
      comment_json("c1", "B2:C3", ["human", "claude"], false, false),
    ),
  )
  assert_eq(book.items.map(c => c.id), ["c1", "c2"])
  assert_eq(book.corners("S").map(m => m.2), [Replied])
  book.put(
    @comment.Comment::from_json(
      comment_json("c3", "A1", ["human"], false, true),
    ),
  )
  assert_eq(book.items.map(c => c.id), ["c1", "c2", "c3"])
  // 読み直すと前の中身は残らない
  assert_eq(book.reset({ "comments": [] }), 0)
  assert_eq(book.items.length(), 0)
}

///|
fn comment_on(
  id : String,
  sheet : String,
  range : String,
  by : Array[String],
  resolved : Bool,
  unsent : Bool,
) -> @comment.Comment raise {
  let j = comment_json(id, range, by, resolved, unsent)
  guard j is Object(o) else { abort("形が違う") }
  o["sheet"] = Json::string(sheet)
  @comment.Comment::from_json(Json::object(o))
}

///|
test "counts: 未解決の返事ありと届いていないだけを、どのシートの分も数える" {
  let book = CommentBook::new()
  for
    c in [
      comment_on("c1", "S", "A1", ["human", "claude"], false, false),
      comment_on("c2", "T", "A1", ["human", "claude"], false, false),
      comment_on("c3", "S", "A1", ["human"], false, true),
      comment_on("c4", "S", "A1", ["human"], true, true),
      comment_on("c5", "S", "A1", ["human"], false, false),
      comment_on("c6", "S", "A1", ["human", "claude"], true, false),
    ] {
    book.put(c)
  }
  assert_eq(book.counts(), (2, 1))
}

///|
test "listed: シートの順、行、列の順。絞り込みと、名前に無いシートは後ろ" {
  let book = CommentBook::new()
  for
    c in [
      comment_on("c1", "T", "A1", ["human"], false, false),
      comment_on("c2", "S", "B3", ["human"], false, false),
      comment_on("c3", "S", "A3", ["human"], false, false),
      comment_on("c4", "S", "C1:D9", ["human"], false, false),
      comment_on("c5", "H", "A1", ["human"], false, false),
      comment_on("c6", "S", "A1", ["human"], true, false),
      comment_on("c7", "S", "A3", ["human"], false, false),
    ] {
    book.put(c)
  }
  let names = ["S", "T"]
  // (未解決か, シート, 期待する id の並び)
  let cases : Array[(Bool, String?, Array[String])] = [
    (false, None, ["c4", "c3", "c7", "c2", "c1", "c5"]),
    (false, Some("S"), ["c4", "c3", "c7", "c2"]),
    (true, None, ["c6"]),
    (true, Some("T"), []),
  ]
  for c in cases {
    let got = book.listed(names, resolved=c.0, sheet?=c.1).map(x => x.id)
    assert_eq(got, c.2, msg="resolved=\{c.0} sheet=\{@debug.to_string(c.1)}")
  }
  // 状態が変わっても並びは変わらない
  book.put(comment_on("c3", "S", "A3", ["human", "claude"], false, false))
  assert_eq(book.listed(names, resolved=false, sheet="S").map(x => x.id), [
    "c4", "c3", "c7", "c2",
  ])
}

///|
test "corners: 範囲の左上のセルに 1 つ。重なったら届いていない、返事あり、返事待ちの順。順を逆にしても同じ" {
  let list = [
    comment_on("c1", "S", "A1:C4", ["human"], false, false),
    comment_on("c2", "S", "A1", ["human", "claude"], false, false),
    comment_on("c3", "S", "A1:B2", ["human"], false, true),
    comment_on("c4", "S", "E5", ["human"], false, false),
    comment_on("c5", "S", "F6", ["human"], true, true),
    comment_on("c6", "T", "A1", ["human"], false, true),
  ]
  for rev in [false, true] {
    let book = CommentBook::new()
    let order = if rev { list.rev() } else { list }
    for c in order {
      book.put(c)
    }
    let got = book.corners("S")
    got.sort_by((a, b) => a.0.compare(b.0))
    assert_eq(got, [(0, 0, Unsent), (4, 4, Waiting)], msg="rev=\{rev}")
  }
}

///|
test "message_time: 今日は時刻だけ、ほかの日は月/日を付ける" {
  let cases : Array[(String, String)] = [
    ("2026-12-06T20:41:00+09:00", "20:41"),
    ("2026-12-05T09:03:00+09:00", "12/5 09:03"),
    ("2025-01-09T23:59:00+09:00", "1/9 23:59"),
    ("おかしな形", "おかしな形"),
  ]
  for c in cases {
    assert_eq(message_time(c.0, "2026-12-06"), c.1, msg=c.0)
  }
}

///|
test "書き込みの本文: 1 セルは B2、送り直すは空、解決と戻す" {
  let one = @core.Range::parse("B2").unwrap()
  assert_eq(
    new_comment_body("S", one, "見て").stringify(),
    "{\"sheet\":\"S\",\"range\":\"B2\",\"text\":\"見て\"}",
  )
  assert_eq(send_body("c1", "").stringify(), "{\"id\":\"c1\",\"text\":\"\"}")
  assert_eq(
    resolve_body("c1", false).stringify(),
    "{\"id\":\"c1\",\"reopen\":false,\"by\":\"human\"}",
  )
  assert_eq(
    resolve_body("c1", true).stringify(),
    "{\"id\":\"c1\",\"reopen\":true,\"by\":\"human\"}",
  )
}

///|
test "read_comment_reply: comment が無いか読めなければ None" {
  let ok : Json = {
    "comment": comment_json("c1", "A1", ["human"], false, false),
  }
  assert_eq(read_comment_reply(ok.stringify()).map(c => c.id), Some("c1"))
  for bad in ["{}", "{\"comment\":{\"id\":\"x\"}}", "not json"] {
    assert_true(read_comment_reply(bad) is None, msg=bad)
  }
}

///|
fn around_at(r : Int32, c : Int32) -> Around {
  {
    names: ["S", "T"],
    sheet: "S",
    at: rc(r, c),
    range: { start: { row: r, col: c, }, end: { row: r, col: c, }, },
    today: "2026-12-06",
    connected: true,
    file: "b.xlsx",
  }
}

///|
test "model: アドレスの右は 0 件なら選んだ範囲に書く入口、1 件なら id と状態、2 件以上なら件数。書きかけがあれば draft" {
  let p = CommentPanel::new()
  p.load = Loaded
  for
    c in [
      comment_on("c1", "S", "A1:B2", ["human", "claude"], false, false),
      comment_on("c2", "S", "B2", ["human"], false, true),
      comment_on("c3", "S", "C3", ["human"], true, false),
      comment_on("c4", "S", "D2", ["human", "claude"], false, false),
    ] {
    p.book.put(c)
  }
  // F6 にだけ書きかけを残す
  p.open_compose({ sheet: "S", range: @core.Range::parse("F6").unwrap(), })
  p.close_compose("F6 の書きかけ") |> ignore
  // (選んだセル, cell の JSON)
  let cases : Array[((Int32, Int32), String)] = [
    (
      (0, 0),
      "{\"id\":\"c1\",\"status\":\"reply\",\"range\":\"A1:B2\",\"draft\":false}",
    ),
    ((1, 1), "{\"count\":2,\"draft\":false}"),
    ((2, 2), "{\"write\":true,\"range\":\"C3\",\"draft\":false}"),
    ((5, 5), "{\"write\":true,\"range\":\"F6\",\"draft\":true}"),
    // 行と列の違う D2。選んだセルの行と列を取り違えると B4 を見て、書く入口になる
    (
      (1, 3),
      "{\"id\":\"c4\",\"status\":\"reply\",\"range\":\"D2\",\"draft\":false}",
    ),
  ]
  for c in cases {
    let m = p.model(around_at(c.0.0, c.0.1), open=true)
    guard m is Object({ "cell": cell, .. }) else { abort("形が違う") }
    assert_eq(cell.stringify(), c.1, msg=@debug.to_string(c.0))
  }
}

///|
test "model: 一覧はシートごとにまとめ、このシートだけなら見出しを出さない。開いていたコメントが消えたら一覧" {
  let p = CommentPanel::new()
  p.load = Loaded
  for
    c in [
      comment_on("c1", "T", "A1", ["human"], false, false),
      comment_on("c2", "S", "A1", ["human"], false, false),
    ] {
    p.book.put(c)
  }
  let groups = fn() {
    guard p.model(around_at(0, 0), open=true)
      is Object({ "list": Object(l), .. }) else {
      return []
    }
    guard l.get("groups") is Some(Array(gs)) else { abort("形が違う") }
    gs.map(g => {
      guard g is Object({ "sheet": s, "rows": Array(rows), .. }) else {
        abort("形が違う")
      }
      (s.stringify(), rows.length())
    })
  }
  assert_eq(groups(), [("\"S\"", 1), ("\"T\"", 1)])
  p.this_sheet = true
  assert_eq(groups(), [("null", 1)])
  p.view = Thread("c9")
  guard p.model(around_at(0, 0), open=true) is Object({ "view": String(v), .. }) else {
    abort("形が違う")
  }
  assert_eq(v, "list")
}

///|
test "CommentAction::parse: DOM の kind と arg を操作に読み、知らない kind は None" {
  let cases : Array[(String, String, CommentAction?)] = [
    ("toggle", "", Some(Toggle)),
    ("open", "c1", Some(Open("c1"))),
    ("filter", "resolved", Some(Filter(resolved=true))),
    ("filter", "open", Some(Filter(resolved=false))),
    ("send_new", "見て", Some(SendNew("見て"))),
    ("resolve", "c2", Some(ResolveIt("c2"))),
    ("reopen", "c2", Some(Reopen("c2"))),
    ("cell", "", Some(Cell)),
    ("Toggle", "", None),
    ("", "", None),
  ]
  for c in cases {
    assert_eq(CommentAction::parse(c.0, c.1), c.2, msg=c.0)
  }
}

///|
test "next_after: 解決にした行のすぐ下、無ければすぐ上、無ければ None" {
  let cases : Array[(Array[String], String, String?)] = [
    (["a", "b", "c"], "a", Some("b")),
    (["a", "b", "c"], "b", Some("c")),
    (["a", "b", "c"], "c", Some("b")),
    (["a"], "a", None),
    (["a", "b"], "x", None),
  ]
  for c in cases {
    assert_eq(
      next_after(c.0, c.1),
      c.2,
      msg="\{@debug.to_string(c.0)} \{@debug.to_string(c.1)}",
    )
  }
}

///|
test "newly_replied: 返事ありに変わったときだけ。新しく来た返事ありも" {
  let cases : Array[(CommentStatus?, CommentStatus, Bool)] = [
    (Some(Waiting), Replied, true),
    (Some(Unsent), Replied, true),
    (None, Replied, true),
    (Some(Replied), Replied, false),
    (Some(Replied), Resolved, false),
    (None, Waiting, false),
  ]
  for i, c in cases {
    assert_eq(newly_replied(c.0, c.1), c.2, msg="case \{i}")
  }
}

///|
test "書く枠: 開いた範囲を宛先にし、閉じた書きかけは同じ範囲で開き直すと戻る" {
  let p = CommentPanel::new()
  p.load = Loaded
  let compose = (file : String) => {
    guard p.model({ ..around_at(2, 2), file, }, open=false)
      is Object({ "compose": got, .. }) else {
      fail("compose が無い")
    }
    got
  }
  let a1 : ComposeAt = { sheet: "S", range: @core.Range::parse("A1").unwrap(), }
  let d4 : ComposeAt = { sheet: "S", range: @core.Range::parse("D4").unwrap(), }
  assert_eq(compose("b.xlsx"), Json::null(), msg="閉じている")
  // 宛先は開いたときの範囲で、いま選んでいる C3（around_at）ではない
  p.open_compose(a1)
  assert_eq(
    compose("b.xlsx"),
    {
      "key": "S!A1",
      "sheet": "S",
      "range": "A1",
      "store": "b.xlsx.xcel.json",
      "draft": "",
    },
    msg="開いた",
  )
  assert_eq(p.close_compose("A1 を見て"), true)
  p.open_compose(d4)
  assert_eq(draft_of(compose("")), "", msg="ほかの範囲には戻さない")
  assert_eq(p.close_compose(" "), true)
  p.open_compose(a1)
  assert_eq(draft_of(compose("")), "A1 を見て", msg="同じ範囲で戻す")
  // 送っている間は閉じない。送れなかった理由は閉じると消える
  p.sending = Some(NewComment)
  assert_eq(p.close_compose("x"), false)
  p.sending = None
  p.send_error = Some((NewComment, "つながっていない"))
  assert_eq(p.close_compose("A1 を見て"), true)
  assert_eq(p.send_error, None)
  // 送れたら書きかけを消す
  p.open_compose(a1)
  p.compose_sent(a1)
  assert_eq(p.compose, None)
  p.open_compose(a1)
  assert_eq(draft_of(compose("")), "", msg="送れた後は空")
}

///|
fn draft_of(j : Json) -> String {
  match j {
    Object({ "draft": String(d), .. }) => d
    _ => "（compose が無い）"
  }
}

///|
test "model: 送れなかった理由は、書く枠から送ったものはその枠に、ほかは出しているビューに出す" {
  let cases : Array[(Sending, Json)] = [
    (NewComment, { "at": "new", "text": "x" }),
    (Reply, { "at": "view", "text": "x" }),
    (Resend, { "at": "view", "text": "x" }),
    (Resolve, { "at": "view", "text": "x" }),
  ]
  for c in cases {
    let p = CommentPanel::new()
    p.load = Loaded
    p.send_error = Some((c.0, "x"))
    guard p.model(around_at(0, 0), open=true)
      is Object({ "send_error": got, .. }) else {
      fail("send_error が無い")
    }
    assert_eq(got, c.1, msg=c.0.key())
  }
}

///|
test "thread_model: Claude の返事の変えた範囲を、押すと移る片にする" {
  let c = @comment.Comments::new()
  let _ = c.add(
    sheet="S",
    range=@core.Range::parse("A1").unwrap(),
    text="直して",
    at="t1",
  )
  let _ = c.say(
    "c1",
    Claude(at="t2", text="直した", changed=[
      @comment.ChangedRange::new("S", @core.Range::parse("D6:D8").unwrap()),
      @comment.ChangedRange::new("Two Sheet", @core.Range::parse("A1").unwrap()),
    ]),
  )
  let _ = c.say("c1", Claude(at="t3", text="ほか", changed=[]))
  guard thread_model(
      c.get("c1").unwrap(),
      "2026-12-06",
      ["S", "Two Sheet"],
      None,
      draft="",
    )
    is Object({ "messages": Array(ms), .. }) else {
    fail("messages が無い")
  }
  let changed = ms.map(m => {
    match m {
      Object({ "changed": got, .. }) => got
      _ => Json::null()
    }
  })
  assert_eq(changed, [
    Json::null(),
    [
      // S は列の名前に読めるので、式と同じく引用する（@formula.quoted_sheet_name）
      { "text": "D6:D8", "go": "'S'!D6:D8" },
      { "text": "Two Sheet!A1", "go": "'Two Sheet'!A1" },
    ],
    Json::null(),
  ])
}

///|
test "keeps_undo: 解決の帯は、その帯の「元に戻す」だけが残し、ほかの操作で消える" {
  // (名前, 操作, 帯のコメント, 残すか)
  let cases : Array[(String, CommentAction, String?, Bool)] = [
    ("帯の元に戻す", Reopen("c1"), Some("c1"), true),
    (
      "ほかのコメントを未解決に戻す",
      Reopen("c2"),
      Some("c1"),
      false,
    ),
    ("帯を閉じる", UndoClose, Some("c1"), false),
    ("一覧の切り替え", Filter(resolved=true), Some("c1"), false),
    ("帯が無い", Reopen("c1"), None, false),
  ]
  for c in cases {
    assert_eq(keeps_undo(c.1, c.2), c.3, msg=c.0)
  }
}

///|
test "empty_list: 何が無いかだけを出し、書き方の説明と書く入口は出さない" {
  // (名前, ブックの件数, 出す件数, 解決済みを見ているか, 文)
  let cases : Array[(String, Int32, Int32, Bool, Json?)] = [
    (
      "1 件も無い",
      0,
      0,
      false,
      Some({ "text": "コメントはまだ無い" }),
    ),
    (
      "未解決が無い",
      2,
      0,
      false,
      Some({ "text": "未解決のコメントは無い" }),
    ),
    (
      "解決済みが無い",
      2,
      0,
      true,
      Some({ "text": "解決済みのコメントは無い" }),
    ),
    ("出すものがある", 2, 1, false, None),
  ]
  for c in cases {
    assert_eq(empty_list(c.1, c.2, c.3), c.4, msg=c.0)
  }
}

///|
test "undo_at: 解決の帯は出してから UNDO_SHOWN_MS たつと消え、解決し直した帯は前の時間で消えない" {
  let note = (at : Double) => Some(ResolvedNote::{ id: "c1", shown_at: at, })
  // (名前, 帯, 今, 残るか)
  let cases : Array[(String, ResolvedNote?, Double, Bool)] = [
    ("出した直後", note(1000.0), 1000.0, true),
    ("時間の手前", note(1000.0), 1000.0 + UNDO_SHOWN_MS - 1.0, true),
    ("ちょうど時間", note(1000.0), 1000.0 + UNDO_SHOWN_MS, false),
    ("時間の後", note(1000.0), 1000.0 + UNDO_SHOWN_MS + 500.0, false),
    // 前の帯の時間（1000 + UNDO_SHOWN_MS）が来たとき、5000 に解決し直した帯は残る
    ("解決し直した帯", note(5000.0), 1000.0 + UNDO_SHOWN_MS, true),
    ("帯が無い", None, 0.0, false),
  ]
  for c in cases {
    assert_eq(undo_at(c.1, c.2) is Some(_), c.3, msg=c.0)
  }
}

///|
test "thread_model: Claude の文にだけ、番地を押せる片（parts）を付ける。シート名の無い番地はコメントのシート" {
  let c = @comment.Comment::from_json({
    "id": "c1",
    "sheet": "T",
    "range": "A1",
    "thread": [
      {
        "by": "human",
        "at": "2026-12-06T10:00:00+09:00",
        "text": "G41 を見て",
      },
      {
        "by": "claude",
        "at": "2026-12-06T10:01:00+09:00",
        "text": "G41 を直した",
      },
    ],
    "resolved": false,
    "unsent": false,
  })
  let msgs = match
    field(
      thread_model(
        c,
        "2026-12-06",
        ["S", "T"],
        @core.Range::parse("A1:H50"),
        draft="",
      ),
      "messages",
    ) {
    Some(Array(a)) => a
    _ => []
  }
  assert_eq(msgs.map(m => field(m, "parts")), [
    None,
    Some([{ "text": "G41", "go": "'T'!G41" }, { "text": " を直した" }]),
  ])
}

///|
test "thread_at: 開いているやりとりと同じシートと範囲なら id。ほかの範囲、ほかのシート、一覧なら None" {
  let p = CommentPanel::new()
  p.load = Loaded
  p.book.put(comment_on("c1", "S", "A1:B2", ["human"], false, false))
  assert_eq(p.thread_at("S", @core.Range::parse("A1:B2").unwrap()), None)
  p.view = Thread("c1")
  let cases : Array[(String, String, String?)] = [
    ("S", "A1:B2", Some("c1")),
    ("S", "A1", None),
    ("T", "A1:B2", None),
  ]
  for c in cases {
    assert_eq(
      p.thread_at(c.0, @core.Range::parse(c.1).unwrap()),
      c.2,
      msg=c.0 + "!" + c.1,
    )
  }
}

///|
test "open_sent: 送れたやりとりを広い幅では開き、狭い幅では今のまま" {
  // (狭い幅か, 送る前のビュー, 開いたか, 送った後のビュー)
  let cases : Array[(Bool, PanelView, Bool, PanelView)] = [
    (false, List, true, Thread("c9")),
    (false, Thread("c1"), true, Thread("c9")),
    (true, List, false, List),
    (true, Thread("c1"), false, Thread("c1")),
  ]
  for i, x in cases {
    let p = CommentPanel::new()
    p.view = x.1
    p.send_error = Some((Reply, "x"))
    assert_eq(p.open_sent("c9", "", narrow=x.0), x.2, msg="case \{i}")
    assert_eq(p.view, x.3, msg="case \{i}")
    // 開いたら、前のやりとりの送れなかった理由を新しいやりとりに出さない
    assert_eq(p.send_error is None, x.2, msg="case \{i}")
  }
}

///|
/// p のビューのやりとりの、続けて書く欄に戻す書きかけ。
fn reply_draft_of(p : CommentPanel) -> String {
  match p.model(around_at(0, 0), open=true) {
    Object({ "thread": Object({ "draft": String(d), .. }), .. }) => d
    _ => "（thread が無い）"
  }
}

///|
test "続けて書く欄の書きかけ: やりとりごとに残して戻し、空白だけと送れた後は残さない" {
  let p = CommentPanel::new()
  p.load = Loaded
  for x in [("a", "A1"), ("b", "B2"), ("c", "C3")] {
    p.book.put(
      @comment.Comment::from_json(
        comment_json(x.0, x.1, ["human"], false, false),
      ),
    )
  }
  p.show(Thread("a"), "")
  assert_eq(reply_draft_of(p), "", msg="初めて開いた")
  // a で打ったまま b へ。欄に残っている文（typed）を a に残す
  p.show(Thread("b"), "a への返事")
  assert_eq(reply_draft_of(p), "", msg="b には a の文を出さない")
  p.show(Thread("a"), "b への返事")
  assert_eq(reply_draft_of(p), "a への返事", msg="a に戻すと戻る")
  // 同じやりとりを開き直しても、欄の文で書きかけを上書きしない（欄はそのまま）
  p.show(Thread("a"), "打ち足した")
  assert_eq(reply_draft_of(p), "a への返事", msg="同じやりとり")
  // 一覧を挟んでも戻る
  p.show(List, "a の続き")
  p.show(Thread("a"), "")
  assert_eq(reply_draft_of(p), "a の続き", msg="一覧から戻る")
  // 空白だけにして離れたら消す
  p.show(Thread("c"), "  ")
  p.show(Thread("a"), "")
  assert_eq(reply_draft_of(p), "", msg="空白だけは残さない")
  // 送れたらそのやりとりの書きかけだけを消す
  p.show(Thread("b"), "a を送る")
  p.reply_sent("a")
  p.show(Thread("a"), "b の書きかけ")
  assert_eq(reply_draft_of(p), "", msg="送れた a は空")
  p.show(Thread("b"), "")
  assert_eq(reply_draft_of(p), "b の書きかけ", msg="b は残る")
  // 送った後のやりとりへ移るときも、前のやりとりの書きかけを残す
  assert_eq(p.open_sent("c", "b の次", narrow=false), true)
  p.show(Thread("b"), "")
  assert_eq(
    reply_draft_of(p),
    "b の次",
    msg="送って替わった前のやりとり",
  )
}
