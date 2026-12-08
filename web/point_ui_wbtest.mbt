///|
test "point_address: 1 つのセルは番地、範囲は左上と右下（角の向きは @core.Range::spanning のテストが見る）" {
  assert_eq(point_address(rc(2, 1), rc(2, 1)), "B3")
  assert_eq(point_address(rc(4, 2), rc(2, 1)), "B3:C5")
}

///|
test "point_at: 差し込んだ参照の後ろなら続け、差し込める位置なら始め、ほかは None" {
  let p : PointEdit = { start: 4, end: 6, anchor: rc(0, 0), corner: rc(0, 0), }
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
  let down = (p : @core.CellRef) => rc(p.row + 1, p.col)
  let cur : PointEdit = {
    start: 1,
    end: 3,
    anchor: rc(0, 0),
    corner: rc(1, 1),
  }
  let cases : Array[(PointEdit?, Bool, (@core.CellRef, @core.CellRef))] = [
    (None, false, (rc(5, 2), rc(5, 2))),
    (None, true, (rc(5, 2), rc(5, 2))),
    (Some(cur), false, (rc(2, 1), rc(2, 1))),
    (Some(cur), true, (rc(0, 0), rc(2, 1))),
  ]
  for c in cases {
    let (anchor, corner) = c.2
    assert_eq(next_point(1, 3, c.0, rc(4, 2), c.1, down), {
      start: 1,
      end: 3,
      anchor,
      corner,
    })
  }
}

///|
test "arrow_point: セルに打って始めた編集の、差し込める位置でだけ差し込む" {
  let right = (p : @core.CellRef) => rc(p.row, p.col + 1)
  let cur : PointEdit = {
    start: 4,
    end: 6,
    anchor: rc(0, 0),
    corner: rc(0, 1),
  }
  // (名前, point_keys, 差し込んでいる参照, 式, caret, shift, 期待)
  let cases : Array[
    (String, Bool, PointEdit?, String, Int32, Bool, PointPlace?),
  ] = [
    (
      "演算子の後ろで始める",
      true,
      None,
      "=A1+",
      4,
      false,
      Some({ start: 4, end: 4, anchor: rc(4, 3), corner: rc(4, 3), }),
    ),
    (
      "続けて動かす",
      true,
      Some(cur),
      "=A1+B1",
      6,
      false,
      Some({ start: 4, end: 6, anchor: rc(0, 2), corner: rc(0, 2), }),
    ),
    (
      "Shift で起点を残す",
      true,
      Some(cur),
      "=A1+B1",
      6,
      true,
      Some({ start: 4, end: 6, anchor: rc(0, 0), corner: rc(0, 2), }),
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
    assert_eq(
      arrow_point(c.1, c.2, c.3, c.4, rc(4, 2), c.5, right),
      c.6,
      msg=c.0,
    )
  }
}

///|
test "press_point: 押したセルを差し込み、広げるのは差し込んでいる参照があるときだけ" {
  let cur : PointEdit = {
    start: 4,
    end: 6,
    anchor: rc(1, 1),
    corner: rc(1, 1),
  }
  // (名前, 差し込んでいる参照, 式, caret, widen, 期待)
  let cases : Array[(String, PointEdit?, String, Int32, Bool, PointPlace?)] = [
    (
      "差し込める位置で押す",
      None,
      "=A1+",
      4,
      false,
      Some({ start: 4, end: 4, anchor: rc(5, 3), corner: rc(5, 3), }),
    ),
    (
      "差し込んだ参照を押し直す",
      Some(cur),
      "=A1+B2",
      6,
      false,
      Some({ start: 4, end: 6, anchor: rc(5, 3), corner: rc(5, 3), }),
    ),
    (
      "Shift で起点を残して広げる",
      Some(cur),
      "=A1+B2",
      6,
      true,
      Some({ start: 4, end: 6, anchor: rc(1, 1), corner: rc(5, 3), }),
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
  let (text, p) = splice_point("=A1+B2*3", {
    start: 4,
    end: 6,
    anchor: rc(4, 2),
    corner: rc(2, 1),
  })
  assert_eq(text, "=A1+B3:C5*3")
  assert_eq(p, { start: 4, end: 9, anchor: rc(4, 2), corner: rc(2, 1), })
}

///|
test "step_cell: 行は行の軸で、列は列の軸で動かし、非表示を飛ばして端で止まる" {
  // 行 3 本（2 本目は非表示）、列 5 本（4 本目は非表示）。行と列の数と非表示を違えて、軸の取り違えを落とす
  let rows = Axis::new([20.0, 0.0, 20.0])
  let cols = Axis::new([64.0, 64.0, 64.0, 0.0, 64.0])
  // (名前, セル, 向き, 期待)
  let cases : Array[(String, @core.CellRef, (Int32, Int32), @core.CellRef)] = [
    ("下へは非表示の行を飛ばす", rc(0, 2), (1, 0), rc(2, 2)),
    ("右へは非表示の列を飛ばす", rc(0, 2), (0, 1), rc(0, 4)),
    ("下の端で止まる", rc(2, 4), (1, 0), rc(2, 4)),
    ("右の端で止まる", rc(2, 4), (0, 1), rc(2, 4)),
    ("左へ", rc(2, 4), (0, -1), rc(2, 2)),
    // 非表示の行にいる（行を隠した後など）ときに横へ動かしても、行は動かさない
    ("非表示の行から右へ", rc(1, 0), (0, 1), rc(1, 1)),
    ("非表示の列から下へ", rc(0, 3), (1, 0), rc(2, 3)),
  ]
  for c in cases {
    assert_eq(step_cell(rows, cols, c.1, c.2.0, c.2.1), c.3, msg=c.0)
  }
}
