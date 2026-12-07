///|
test "select_all_range: 値の続く範囲を先に、もう選んでいるか周りに値が無ければシートの全部" {
  let whole : Merge = { r0: 0, c0: 0, r1: 99, c1: 25, }
  let one : Merge = { r0: 2, c0: 1, r1: 2, c1: 1, }
  let region : Merge = { r0: 0, c0: 0, r1: 9, c1: 2, }
  let b3 = @core.Range::parse("B3").unwrap()
  let a1c10 = @core.Range::parse("A1:C10").unwrap()
  // (名前, 今の範囲, 値の続く範囲, 期待)
  let cases : Array[(String, Merge, @core.Range?, Merge)] = [
    ("1 回目は値の続く範囲", one, Some(a1c10), region),
    ("2 回目はシートの全部", region, Some(a1c10), whole),
    ("周りに値が無ければシートの全部", one, Some(b3), whole),
    ("聞けなければシートの全部", one, None, whole),
    ("3 回目もシートの全部のまま", whole, Some(a1c10), whole),
  ]
  for c in cases {
    assert_eq(select_all_range(c.1, c.2, 100, 26), c.3, msg=c.0)
  }
}

///|
test "selection_of: 打つ先が範囲の中なら残し、外なら左上にする" {
  let m : Merge = { r0: 1, c0: 1, r1: 3, c1: 3, }
  assert_eq(selection_of(m, rc(2, 2)).cursor, rc(2, 2))
  assert_eq(selection_of(m, rc(5, 0)).cursor, rc(1, 1))
  assert_eq(selection_of(m, rc(2, 2)).anchor, rc(1, 1))
  assert_eq(selection_of(m, rc(2, 2)).corner, rc(3, 3))
  // 縦長の範囲 B2:C6 では、行と列を取り違えると中と外が入れ替わる
  let tall : Merge = { r0: 1, c0: 1, r1: 5, c1: 2, }
  assert_eq(selection_of(tall, rc(4, 1)).cursor, rc(4, 1))
  assert_eq(selection_of(tall, rc(1, 4)).cursor, rc(1, 1))
}
