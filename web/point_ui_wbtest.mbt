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

///|
test "arrow_point: セルに打って始めた編集の、差し込める位置でだけ差し込む" {
  let right = (p : (Int32, Int32)) => (p.0, p.1 + 1)
  let cur : PointEdit = { start: 4, end: 6, anchor: (0, 0), corner: (0, 1), }
  // (名前, point_keys, 差し込んでいる参照, 式, caret, shift, 期待)
  let cases : Array[
    (
      String,
      Bool,
      PointEdit?,
      String,
      Int32,
      Bool,
      (Int32, Int32, (Int32, Int32), (Int32, Int32))?,
    ),
  ] = [
    (
      "演算子の後ろで始める",
      true,
      None,
      "=A1+",
      4,
      false,
      Some((4, 4, (4, 3), (4, 3))),
    ),
    (
      "続けて動かす",
      true,
      Some(cur),
      "=A1+B1",
      6,
      false,
      Some((4, 6, (0, 2), (0, 2))),
    ),
    (
      "Shift で起点を残す",
      true,
      Some(cur),
      "=A1+B1",
      6,
      true,
      Some((4, 6, (0, 0), (0, 2))),
    ),
    (
      "F2 か数式バーの編集では差し込まない",
      false,
      None,
      "=A1+",
      4,
      false,
      None,
    ),
    ("差し込めない位置", true, None, "=A1", 3, false, None),
  ]
  for c in cases {
    assert_eq(arrow_point(c.1, c.2, c.3, c.4, (4, 2), c.5, right), c.6, msg=c.0)
  }
}

///|
test "press_point: 押したセルを差し込み、広げるのは差し込んでいる参照があるときだけ" {
  let cur : PointEdit = { start: 4, end: 6, anchor: (1, 1), corner: (1, 1), }
  // (名前, 差し込んでいる参照, 式, caret, widen, 期待)
  let cases : Array[
    (String, PointEdit?, String, Int32, Bool, (Int32, Int32, (Int32, Int32))?),
  ] = [
    (
      "差し込める位置で押す",
      None,
      "=A1+",
      4,
      false,
      Some((4, 4, (5, 3))),
    ),
    (
      "差し込んだ参照を押し直す",
      Some(cur),
      "=A1+B2",
      6,
      false,
      Some((4, 6, (5, 3))),
    ),
    (
      "Shift で起点を残して広げる",
      Some(cur),
      "=A1+B2",
      6,
      true,
      Some((4, 6, (1, 1))),
    ),
    (
      "差し込んでいる参照が無ければ広げない",
      None,
      "=A1+",
      4,
      true,
      None,
    ),
    ("差し込めない位置", None, "=A1", 3, false, None),
  ]
  for c in cases {
    assert_eq(press_point(c.1, c.2, c.3, 5, 3, widen=c.4), c.5, msg=c.0)
  }
}

///|
test "splice_point: 置き換えた式と、差し込んだ参照の位置" {
  let (text, p) = splice_point("=A1+B2*3", 4, 6, (4, 2), (2, 1))
  assert_eq(text, "=A1+B3:C5*3")
  assert_eq(p, { start: 4, end: 9, anchor: (4, 2), corner: (2, 1), })
}
