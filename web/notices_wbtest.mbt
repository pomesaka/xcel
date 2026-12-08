///|
test "Notices: 出来事ごとに立ち、決まった出来事でだけ消える（状態遷移の表の行）" {
  let n = Notices::new()
  let all = n.lost().load_failed("L").refused("R").move_refused("M")
  // (行, 前, 出来事, 後)
  let cases : Array[(String, Notices, (Notices) -> Notices, Notices)] = [
    ("切れた", n, n => n.lost(), { ..n, link: Lost, }),
    (
      "切れていてつなぎ直すと、読み込みの失敗も消す",
      all,
      n => n.rejoined().0,
      { ..all, link: Connected, load: None, },
    ),
    (
      "切れていずにつながっても、読み込みの失敗は残す",
      n.load_failed("L"),
      n => n.rejoined().0,
      n.load_failed("L"),
    ),
    (
      "形が読めたら読み込みの失敗を消す",
      all,
      n => n.loaded(),
      { ..all, load: None, },
    ),
    (
      "書き込みが通ったら前の断りを消す",
      all,
      n => n.outcome(None),
      { ..all, refusal: None, },
    ),
    (
      "結果の断りは前の断りを置き換える",
      all,
      n => n.outcome(Some("R2")),
      { ..all, refusal: Some("R2"), },
    ),
    (
      "選び直したら選ぶ操作の断りを消す",
      all,
      n => n.moved(),
      { ..all, selecting: None, },
    ),
    (
      "閉じたら操作の断りと選ぶ操作の断りを消し、つながりと読み込みは残す",
      all,
      n => n.closed(),
      { ..all, refusal: None, selecting: None, },
    ),
  ]
  for c in cases {
    assert_eq((c.2)(c.1), c.3, msg=c.0)
  }
}

///|
test "Notices::rejoined: 切れていたときだけ取り直す" {
  assert_eq(Notices::new().rejoined().1, Stayed)
  assert_eq(Notices::new().lost().rejoined().1, Resumed)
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
    ("通らなかった", 409, all),
    ("つながらなかった", 0, all),
  ]
  for c in cases {
    assert_eq(all.replied(c.1), c.2, msg=c.0)
  }
}
