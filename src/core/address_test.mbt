///|
test "列の綴りと番号の往復" {
  let cases = [
    (0, "A"),
    (25, "Z"),
    (26, "AA"),
    (701, "ZZ"),
    (702, "AAA"),
    (16383, "XFD"),
  ]
  for case in cases {
    let (n, s) = case
    assert_eq(@core.col_to_letters(n), s)
    assert_eq(@core.letters_to_col(s), Some(n))
  }
}

///|
test "列の綴りで読めないもの" {
  for s in ["", "a", "XFE", "A1"] {
    assert_eq(@core.letters_to_col(s), None)
  }
}

///|
test "CellRef を読む" {
  let cases : Array[(String, @core.CellRef?)] = [
    ("A1", Some({ row: 0, col: 0, })),
    ("$B$3", Some({ row: 2, col: 1, })),
    ("XFD1048576", Some({ row: 1048575, col: 16383, })),
    ("A0", None),
    ("A01", None),
    ("1A", None),
    ("A1048577", None),
    ("", None),
    ("AB12", Some({ row: 11, col: 27, })),
    ("A$1", Some({ row: 0, col: 0, })),
    ("a1", None),
    ("XFE1", None),
    ("A", None),
    ("12", None),
    ("A1B", None),
    ("A99999999999", None),
  ]
  for case in cases {
    let (s, want) = case
    assert_eq(@core.CellRef::parse(s), want)
  }
}

///|
test "Range を読んで左上と右下に揃える" {
  let r = @core.Range::parse("C3:A1").unwrap()
  assert_eq(r.to_a1(), "A1:C3")
  assert_true(r.contains({ row: 1, col: 1, }))
  assert_true(!r.contains({ row: 3, col: 0, }))
  assert_eq(@core.Range::parse("B2").unwrap().to_a1(), "B2")
  assert_eq(@core.Range::parse("A1:B2:C3"), None)
}

///|
test "Range::spanning: 2 つの角のどの向きでも、左上と右下の範囲にする" {
  // B5 と D2（行と列で大小が逆の角）を、4 つの並びで渡す
  let b5 : @core.CellRef = { row: 4, col: 1, }
  let d2 : @core.CellRef = { row: 1, col: 3, }
  let b2 : @core.CellRef = { row: 1, col: 1, }
  let d5 : @core.CellRef = { row: 4, col: 3, }
  for c in [(b5, d2), (d2, b5), (b2, d5), (d5, b2)] {
    assert_eq(@core.Range::spanning(c.0, c.1), { start: b2, end: d5, })
  }
  assert_eq(@core.Range::spanning(b5, b5), { start: b5, end: b5, })
}

///|
test "エラー値の綴りの往復" {
  for e in [@core.ErrorValue::Null, Div0, Value, Ref, Name, Num, NA] {
    assert_eq(@core.ErrorValue::from_excel(e.to_excel()), Some(e))
  }
}

///|
test "Range::hull: 2 つの範囲を囲む。後の範囲が上か左にあっても同じ" {
  let r = (s : String) => @core.Range::parse(s).unwrap()
  // (前, 後, 期待)
  let cases : Array[(String, String, String)] = [
    ("B2:C3", "E5:F6", "B2:F6"),
    ("E5:F6", "B2:C3", "B2:F6"),
    ("D1:E2", "A4:B5", "A1:E5"),
    ("A1:F6", "C3", "A1:F6"),
  ]
  // 角の向きが逆に書かれた範囲（start が右下）も、揃えてから囲む
  let rev : @core.Range = {
    start: { row: 4, col: 4, },
    end: { row: 1, col: 1, },
  }
  assert_eq(rev.hull(r("A1")), r("A1:E5"))
  for c in cases {
    assert_eq(r(c.0).hull(r(c.1)), r(c.2), msg="\{c.0} \{c.1}")
  }
}
