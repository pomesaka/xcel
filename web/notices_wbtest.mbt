///|
test "Notices: 出来事ごとに立ち、決まった出来事でだけ消える（状態遷移の表の行）" {
  let n = Notices::new()
  let all = n.lost().load_failed("L").refused("R").move_refused("M")
  let only = (n : Notices) => (n, None)
  let rejoin = (n : Notices) => {
    let (m, r) = n.rejoined()
    (m, Some(r))
  }
  // (行, 前, 出来事, 後, つなぎ直しの出来事なら取り直すか（ほかの出来事は None）)
  let cases : Array[
    (String, Notices, (Notices) -> (Notices, Rejoin?), (Notices, Rejoin?)),
  ] = [
    ("切れた", n, n => only(n.lost()), ({ ..n, link: Lost, }, None)),
    (
      "切れていてつなぎ直すと、読み込みの失敗も消し、取り直す",
      all,
      rejoin,
      ({ ..all, link: Connected, load: None, }, Some(Resumed)),
    ),
    (
      "切れていずにつながっても、読み込みの失敗は残し、取り直さない",
      n.load_failed("L"),
      rejoin,
      (n.load_failed("L"), Some(Stayed)),
    ),
    (
      "形が読めたら読み込みの失敗を消す",
      all,
      n => only(n.loaded()),
      ({ ..all, load: None, }, None),
    ),
    (
      "書き込みが通ったら前の断りを消す",
      all,
      n => only(n.outcome(None)),
      ({ ..all, refusal: None, }, None),
    ),
    (
      "結果の断りは前の断りを置き換える",
      all,
      n => only(n.outcome(Some("R2"))),
      ({ ..all, refusal: Some("R2"), }, None),
    ),
    (
      "選び直したら選ぶ操作の断りを消す",
      all,
      n => only(n.moved()),
      ({ ..all, selecting: None, }, None),
    ),
    (
      "閉じたら操作の断りと選ぶ操作の断りを消し、つながりと読み込みは残す",
      all,
      n => only(n.closed()),
      ({ ..all, refusal: None, selecting: None, }, None),
    ),
  ]
  for c in cases {
    assert_eq((c.2)(c.1), c.3, msg=c.0)
  }
}

///|
test "Notices::connected: 切れている間だけ偽" {
  // (行, 知らせ, つながっているか)
  let cases : Array[(String, Notices, Bool)] = [
    ("初めてつなぐ前", Notices::new(), true),
    ("切れた", Notices::new().lost(), false),
    ("つなぎ直した", Notices::new().lost().rejoined().0, true),
  ]
  for c in cases {
    assert_eq(c.1.connected(), c.2, msg=c.0)
  }
}

///|
test "Notices::text: つながり、読み込み、操作、選ぶ操作の順につなぎ、無いものは飛ばす" {
  let n = Notices::new()
  // (行, 知らせ, 帯の文)
  let cases : Array[(String, Notices, String)] = [
    ("何も無い", n, ""),
    ("操作の断りだけ", n.refused("R"), "R"),
    ("読み込みと選ぶ操作", n.move_refused("M").load_failed("L"), "L M"),
    (
      "読み込みを操作の断りより先に",
      n.refused("R").load_failed("L"),
      "L R",
    ),
    (
      "切れている",
      n.lost().refused("R"),
      "サーバーとつながっていない。xcel-serve を起動し直すと、自動でつなぎ直す R",
    ),
  ]
  for c in cases {
    assert_eq(c.1.text(), c.2, msg=c.0)
  }
}

///|
test "Notices: 空の文は無しとして持つ" {
  let n = Notices::new()
  assert_eq(n.refused("R").outcome(Some("")), n)
  assert_eq(n.refused(""), n)
  assert_eq(n.move_refused(""), n)
  assert_eq(n.load_failed(""), n)
}

///|
test "Notices::replied: 書き込みが通ったら操作の断りだけを消し、ほかは残す" {
  let all = Notices::new()
    .lost()
    .load_failed("L")
    .refused("R")
    .move_refused("M")
  // (行, 返事の状態, 後)
  let cases : Array[(String, Int32, Notices)] = [
    ("200", 200, { ..all, refusal: None, }),
    ("204", 204, { ..all, refusal: None, }),
    ("299", 299, { ..all, refusal: None, }),
    ("300 は通っていない", 300, all),
    ("通らなかった", 409, all),
    ("つながらなかった", 0, all),
  ]
  for c in cases {
    assert_eq(all.replied(c.1), c.2, msg=c.0)
  }
}

///|
test "join_notes: 空でない知らせだけを、並べた順に「。」でつなぐ" {
  // (行, 知らせ, 帯の知らせ)
  let cases : Array[(String, Array[String?], String?)] = [
    ("何も無い", [None, None], None),
    ("空の文は無し", [Some(""), None], None),
    ("捨てた歩だけ", [Some("D"), None], Some("D")),
    (
      "捨てた歩を先に、返事の知らせを後に",
      [Some("D"), Some("S")],
      Some("D。S"),
    ),
    ("空の文を飛ばす", [Some("D"), Some(""), Some("B")], Some("D。B")),
  ]
  for c in cases {
    assert_eq(join_notes(c.1), c.2, msg=c.0)
  }
}
