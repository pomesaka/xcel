///|
test "完全一致の索引は、並びをなめる lookup_index の mode 0 と同じ位置を返す" {
  let pool : Array[@core.Value] = [
    Number(1.0),
    Number(-0.0),
    Number(0.0),
    Number(0.1 + 0.2),
    Number(0.3),
    Number(2.0),
    Text("a"),
    Text("A"),
    Text("b"),
    Text(""),
    Text("1"),
    Bool(true),
    Bool(false),
    Empty,
    Error(NA),
  ]
  let mut state = 12345UL
  let next = (n : Int32) => {
    state = state * 6364136223846793005UL + 1442695040888963407UL
    ((state >> 33).to_int() & 0x7fffffff) % n
  }
  for case in 0..<2000 {
    let items = Array::makei(next(8), _ => pool[next(pool.length())])
    let lookup = pool[next(pool.length())]
    let ix = ColumnIndex::of(items)
    assert_eq(
      ix.find(lookup),
      lookup_index(lookup, items, 0),
      msg="case=\{case}",
    )
  }
}
