///|
test "PointerKind::of_code: setup_editing の番号を読み、知らない番号は None" {
  let cases : Array[(Int32, PointerKind?)] = [
    (0, Some(Press)),
    (1, Some(Double)),
    (2, Some(ShiftPress)),
    (3, Some(Drag)),
    (4, Some(Release)),
    (5, Some(Hover)),
    (6, Some(LinkPress)),
    (7, None),
    (-1, None),
  ]
  for c in cases {
    assert_eq(PointerKind::of_code(c.0), c.1, msg="\{c.0}")
  }
}
