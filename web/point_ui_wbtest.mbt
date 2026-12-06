///|
test "point_address: 1 つのセルは番地、範囲は左上と右下" {
  assert_eq(point_address((2, 1), (2, 1)), "B3")
  assert_eq(point_address((4, 2), (2, 1)), "B3:C5")
  assert_eq(point_address((2, 2), (4, 1)), "B3:C5")
}

///|
test "point_at: 差し込んだ参照の後ろなら続け、差し込める位置なら始め、ほかは None" {
  let p : PointEdit = { start: 4, end: 6, anchor: (0, 0), corner: (0, 0), }
  let cases : Array[(PointEdit?, String, Int32, (Int32, Int32, Bool)?)] = [
    (None, "=A1+", 4, Some((4, 4, false))),
    (Some(p), "=A1+B1", 6, Some((4, 6, true))),
    // 差し込んだ参照の後ろでなければ、差し込める位置かで決める
    (Some(p), "=A1+B1", 3, None),
    (Some(p), "=A1+B1*", 7, Some((7, 7, false))),
    (None, "=A1", 3, None),
    (None, "abc", 3, None),
  ]
  for c in cases {
    let got = point_at(c.0, c.1, c.2).map(x => (x.0, x.1, x.2 is Some(_)))
    assert_eq(got, c.3, msg="\{c.1} \{c.2}")
  }
}

///|
test "next_point: 始めるときは打っているセルから、続けるときは前の角から動かし、Shift で起点を残す" {
  let down = (p : (Int32, Int32)) => (p.0 + 1, p.1)
  let cur : PointEdit = { start: 1, end: 3, anchor: (0, 0), corner: (1, 1), }
  let cases : Array[(PointEdit?, Bool, ((Int32, Int32), (Int32, Int32)))] = [
    (None, false, ((5, 2), (5, 2))),
    (None, true, ((5, 2), (5, 2))),
    (Some(cur), false, ((2, 1), (2, 1))),
    (Some(cur), true, ((0, 0), (2, 1))),
  ]
  for c in cases {
    assert_eq(next_point(c.0, (4, 2), c.1, down), c.2)
  }
}
