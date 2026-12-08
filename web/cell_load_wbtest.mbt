///|
fn cell_info(rule~ : CellRule? = None) -> CellInfo {
  { input: "x", rule, format: None, note: None, }
}

///|
test "CellLoad: 出来事ごとに、待つか届いたか、確定の前に確かめるか、リンクを開くか" {
  let rule : CellRule = { choices: None, }
  // (名前, 出来事の並び, 届いた返事が受け取られたか, 確定の前に確かめるか, 数式バーの中身)
  let cases : Array[(String, (CellLoad) -> Arrival?, Arrival?, Bool, String)] = [
    (
      "選んだだけ（届く前）",
      fn(c) {
        c.start() |> ignore
        None
      },
      None,
      true,
      "",
    ),
    (
      "届いた。規則が無い",
      fn(c) { Some(c.arrive(c.start(), cell_info())) },
      Some(Arrived(follow=false)),
      false,
      "x",
    ),
    (
      "届いた。規則がある",
      fn(c) { Some(c.arrive(c.start(), cell_info(rule=Some(rule)))) },
      Some(Arrived(follow=false)),
      true,
      "x",
    ),
    (
      "古い返事は捨てる",
      fn(c) {
        let old = c.start()
        c.start() |> ignore
        Some(c.arrive(old, cell_info()))
      },
      Some(Stale),
      true,
      "",
    ),
    (
      "同じ返事が 2 度届いても、2 度目は捨てる",
      fn(c) {
        let s = c.start()
        c.arrive(s, cell_info()) |> ignore
        Some(c.arrive(s, cell_info()))
      },
      Some(Stale),
      false,
      "x",
    ),
    (
      "⌘-クリックで選んだ返事はリンクを開く",
      fn(c) {
        let s = c.start()
        c.follow_on_arrival()
        Some(c.arrive(s, cell_info()))
      },
      Some(Arrived(follow=true)),
      false,
      "x",
    ),
    (
      "届いた後の follow は、届いた中身を変えない",
      fn(c) {
        c.arrive(c.start(), cell_info()) |> ignore
        c.follow_on_arrival()
        None
      },
      None,
      false,
      "x",
    ),
    (
      "届いた後の follow は、次の返事に持ち越さない",
      fn(c) {
        c.arrive(c.start(), cell_info()) |> ignore
        c.follow_on_arrival()
        Some(c.arrive(c.start(), cell_info()))
      },
      Some(Arrived(follow=false)),
      false,
      "x",
    ),
    (
      "⌘-クリックの後、届く前に選び直したら、次の返事ではリンクを開かない",
      fn(c) {
        c.start() |> ignore
        c.follow_on_arrival()
        Some(c.arrive(c.start(), cell_info()))
      },
      Some(Arrived(follow=false)),
      false,
      "x",
    ),
    (
      "届いた後に規則が変わったら確かめる",
      fn(c) {
        let r = c.arrive(c.start(), cell_info())
        c.rules_changed()
        Some(r)
      },
      Some(Arrived(follow=false)),
      true,
      "x",
    ),
    (
      "待っている間に規則が変わったら、届いた後も確かめる",
      fn(c) {
        let s = c.start()
        c.rules_changed()
        Some(c.arrive(s, cell_info()))
      },
      Some(Arrived(follow=false)),
      true,
      "x",
    ),
    (
      "選び直すと、規則が変わった印を下ろす",
      fn(c) {
        c.arrive(c.start(), cell_info()) |> ignore
        c.rules_changed()
        Some(c.arrive(c.start(), cell_info()))
      },
      Some(Arrived(follow=false)),
      false,
      "x",
    ),
  ]
  for case in cases {
    let (name, run, want, check, input) = case
    let c = CellLoad::new()
    let got = run(c)
    assert_eq(got, want, msg=name)
    assert_eq(c.needs_check(), check, msg=name)
    assert_eq(c.input(), input, msg=name)
  }
}

///|
test "CellLoad::current: 番号の返事を受けてよい、届いた中身（書式の取り直しの返事を捨てる判定）" {
  // (名前, 出来事の並び。返すのは問う番号, 中身が返るか)
  let cases : Array[(String, (CellLoad) -> Int32, Bool)] = [
    (
      "届いた後の今の番号",
      fn(c) {
        let s = c.start()
        c.arrive(s, cell_info()) |> ignore
        s
      },
      true,
    ),
    ("届く前は捨てる", fn(c) { c.start() }, false),
    (
      "選び直した後の古い番号は捨てる",
      fn(c) {
        let old = c.start()
        c.arrive(old, cell_info()) |> ignore
        let now = c.start()
        c.arrive(now, cell_info()) |> ignore
        old
      },
      false,
    ),
  ]
  for c in cases {
    let load = CellLoad::new()
    let seq = (c.1)(load)
    assert_eq(load.current(seq) is Some(_), c.2, msg=c.0)
  }
}

///|
test "CellLoad::fail: 読めなかった返事は空のセルと区別し、中身を持たない" {
  // (名前, 出来事の並び, 届いた返事が受け取られたか, 読めなかったか, 中身を持つか)
  let cases : Array[(String, (CellLoad) -> Arrival, Arrival, Bool, Bool)] = [
    (
      "読めなかった",
      c => c.fail(c.start()),
      Arrived(follow=false),
      true,
      false,
    ),
    (
      "⌘-クリックで選んでも、読めなかったらリンクを開かない",
      c => {
        let s = c.start()
        c.follow_on_arrival()
        c.fail(s)
      },
      Arrived(follow=false),
      true,
      false,
    ),
    (
      "古い失敗は捨て、待つまま",
      c => {
        let old = c.start()
        c.start() |> ignore
        c.fail(old)
      },
      Stale,
      false,
      false,
    ),
    (
      "読み直して届いたら中身を持つ",
      c => {
        c.fail(c.start()) |> ignore
        c.arrive(c.start(), cell_info())
      },
      Arrived(follow=false),
      false,
      true,
    ),
  ]
  for case in cases {
    let (name, run, want, unread, has) = case
    let c = CellLoad::new()
    assert_eq(run(c), want, msg=name)
    assert_eq(c.is_unread(), unread, msg=name)
    assert_eq(c.info() is Some(_), has, msg=name)
    // 中身が分からない間は、確定の前に規則を確かめる
    assert_eq(c.needs_check(), !has, msg=name)
  }
}

///|
test "CellLoad::start: 読み直すと、読めなかった状態を下ろして待つ" {
  let c = CellLoad::new()
  c.fail(c.start()) |> ignore
  c.start() |> ignore
  assert_eq(c.is_unread(), false)
  assert_eq(c.info() is Some(_), false)
  assert_eq(c.needs_check(), true)
}
