///|
test "sort_edits: 始まり、終わりの順に並べ、同じ位置の編集は積んだ順を保つ" {
  let edits : Array[TextEdit] = [
    { start: 5, end: 7, text: "r", },
    { start: 5, end: 5, text: "a", },
    { start: 0, end: 1, text: "x", },
    { start: 5, end: 5, text: "b", },
    { start: 5, end: 5, text: "c", },
    { start: 5, end: 7, text: "s", },
  ]
  sort_edits(edits)
  assert_eq(edits.map(e => (e.start, e.end, e.text)), [
    (0, 1, "x"),
    (5, 5, "a"),
    (5, 5, "b"),
    (5, 5, "c"),
    (5, 7, "r"),
    (5, 7, "s"),
  ])
}

///|
test "sort_edits: 17 件以上でも、同じ位置の編集は積んだ順を保つ" {
  let edits : Array[TextEdit] = []
  for i in 0..<40 {
    edits.push({ start: (39 - i) % 3, end: (39 - i) % 3, text: i.to_string(), })
  }
  sort_edits(edits)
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
