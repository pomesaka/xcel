///|
test "sort_edits: 始まり、終わりの順に並べ、同じ位置への挿入は積んだ順を保つ" {
  let edits : Array[TextEdit] = [
    { start: 5, end: 7, text: "r", },
    { start: 5, end: 5, text: "a", },
    { start: 0, end: 1, text: "x", },
    { start: 5, end: 5, text: "b", },
    { start: 5, end: 5, text: "c", },
    { start: 7, end: 9, text: "s", },
  ]
  sort_edits("p", edits)
  assert_eq(edits.map(e => (e.start, e.end, e.text)), [
    (0, 1, "x"),
    (5, 5, "a"),
    (5, 5, "b"),
    (5, 5, "c"),
    (5, 7, "r"),
    (7, 9, "s"),
  ])
}

///|
test "sort_edits: 17 件以上でも、同じ位置の編集は積んだ順を保つ" {
  let edits : Array[TextEdit] = []
  for i in 0..<40 {
    edits.push({ start: (39 - i) % 3, end: (39 - i) % 3, text: i.to_string(), })
  }
  sort_edits("p", edits)
  let want : Array[TextEdit] = []
  for p in 0..<3 {
    for i in 0..<40 {
      if (39 - i) % 3 == p {
        want.push({ start: p, end: p, text: i.to_string(), })
      }
    }
  }
  assert_eq(edits.map(e => (e.start, e.text)), want.map(e => (e.start, e.text)))
}

///|
test "sort_edits: 重なる編集は断り、前の終わりと同じ位置の挿入は通す" {
  // (名前, 編集, 断るか)
  let cases : Array[(String, Array[TextEdit], Bool)] = [
    (
      "同じ範囲の書き直し 2 つ",
      [{ start: 2, end: 5, text: "a", }, { start: 2, end: 5, text: "b", }],
      true,
    ),
    (
      "中で始まる書き直し",
      [{ start: 2, end: 5, text: "a", }, { start: 4, end: 8, text: "b", }],
      true,
    ),
    (
      "中への挿入",
      [{ start: 2, end: 5, text: "a", }, { start: 3, end: 3, text: "b", }],
      true,
    ),
    (
      "終わりへの挿入",
      [{ start: 2, end: 5, text: "a", }, { start: 5, end: 5, text: "b", }],
      false,
    ),
    (
      "始まりへの挿入",
      [{ start: 2, end: 5, text: "a", }, { start: 2, end: 2, text: "b", }],
      false,
    ),
    (
      "続く書き直し",
      [{ start: 2, end: 5, text: "a", }, { start: 5, end: 7, text: "b", }],
      false,
    ),
  ]
  let failed : Array[String] = []
  for c in cases {
    let refused = try sort_edits("p", c.1) catch {
      _ => true
    } noraise {
      _ => false
    }
    if refused != c.2 {
      failed.push(c.0)
    }
  }
  assert_eq(failed, [])
}
