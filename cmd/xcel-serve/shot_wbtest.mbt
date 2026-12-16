///|
fn shot_spec(id : String) -> @view.ShotSpec {
  { id, sheet: "Zeta", range: "A1:C2", width: 10, height: 20, scale: 1, }
}

///|
test "ShotTickets::admit: 印で通す口は撮影のページの 4 つだけで、形と塊は撮るシートだけ" {
  let t = ShotTickets::new()
  t.open(shot_spec("a"), 0)
  let passed = @view.routes.filter(r => {
    t.admit("a", r, Some("Zeta"), 1) is Some(_)
  })
  assert_eq(passed, [Sheet, Cells, Shot(Spec), Shot(Done)])
  // ほかのシートと、シートを名指さない形と塊は通さない
  for sheet in [Some("Other"), None] {
    let passed = @view.routes.filter(r => t.admit("a", r, sheet, 1) is Some(_))
    assert_eq(passed, [Shot(Spec), Shot(Done)])
  }
  // 知らない id はどの口も通さない
  assert_eq(
    @view.routes.filter(r => t.admit("b", r, Some("Zeta"), 1) is Some(_)),
    [],
  )
}

///|
test "ShotTickets: 印の状態と出来事" {
  // (名前, 時刻（ミリ秒）と出来事の歩, 歩ごとの答え)
  let cases : Array[(String, Array[(String, UInt64)], Array[String])] = [
    (
      "期限の直前は通り、ちょうどで消える",
      [("admit", 59999), ("admit", 60000), ("poll", 60000)],
      ["通す", "断る", "Gone"],
    ),
    (
      "結果を受けた後は通さず、CLI が受け取ると消える",
      [("done", 10), ("admit", 11), ("done", 12), ("poll", 13), ("poll", 14)],
      ["受けた", "断る", "断る", "Finished(Png(\"x\"))", "Gone"],
    ),
    (
      "結果の前の poll は待ち",
      [("poll", 5), ("admit", 6)],
      ["Pending", "通す"],
    ),
    (
      "期限の後は結果を受けない",
      [("done", 60000), ("poll", 60001)],
      ["断る", "Gone"],
    ),
  ]
  for c in cases {
    let (name, steps, want) = c
    let t = ShotTickets::new()
    t.open(shot_spec("a"), 0)
    let got = steps.map(step => {
      let (op, at) = step
      match op {
        "admit" =>
          if t.admit("a", Sheet, Some("Zeta"), at) is Some(_) {
            "通す"
          } else {
            "断る"
          }
        "done" =>
          if t.finish("a", Png("x"), at) {
            "受けた"
          } else {
            "断る"
          }
        _ => @debug.to_string(t.poll("a", at))
      }
    })
    assert_eq(got, want, msg=name)
  }
}

///|
test "shot_start_reply: 撮る中身か、断る理由" {
  let s = write_state()
  let cases : Array[(String, String, String)] = [
    ("シートを省くと先頭", "{\"scale\":1}", "Zeta A1:C2"),
    (
      "範囲を指定", "{\"sheet\":\"Zeta\",\"range\":\"b2:c3\",\"scale\":2}",
      "Zeta B2:C3",
    ),
    (
      "無いシート", "{\"sheet\":\"nope\",\"scale\":1}", "404 シート nope が無い",
    ),
    (
      "読めない範囲", "{\"range\":\"A1:\",\"scale\":1}", "400 範囲 A1: を読めない。A1:I30 の形で書く",
    ),
    (
      "倍率の外", "{\"scale\":9}", "400 --scale は 1 から 4 の整数で書く（9）",
    ),
    ("JSON でない", "{", "400 本文が JSON でない"),
  ]
  for c in cases {
    let (name, body, want) = c
    let got = match shot_start_reply(s.book, body, "id") {
      Ok(spec) => "\{spec.sheet} \{spec.range}"
      Err((status, m)) => "\{status} \{m}"
    }
    assert_eq(got, want, msg=name)
  }
}

///|
test "random_hex: 毎回違う 16 進" {
  let a = random_hex(16).unwrap()
  let b = random_hex(16).unwrap()
  assert_eq(a.length(), 32)
  assert_true(a != b)
}

///|
test "shot_done_read: 読めない本文も失敗として結果に入れる" {
  let cases : Array[(String, (@view.ShotOutcome, String?))] = [
    ("{\"png\":\"b\"}", (Png("b"), None)),
    ("{\"error\":\"m\"}", (Failed("m"), None)),
    (
      "{",
      (
        Failed(
          "撮影のページの本文を読めない: 本文が JSON でない",
        ),
        Some("本文が JSON でない"),
      ),
    ),
    (
      "{}",
      (
        Failed(
          "撮影のページの本文を読めない: png か error の一方だけを文字で書く",
        ),
        Some("png か error の一方だけを文字で書く"),
      ),
    ),
  ]
  for c in cases {
    assert_eq(shot_done_read(c.0), c.1, msg=c.0)
  }
}
