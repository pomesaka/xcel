///|
test "位置を含む番号" {
  let ax = Axis::new([10.0, 20.0, 30.0])
  let cases = [
    (-5.0, 0),
    (0.0, 0),
    (9.9, 0),
    (10.0, 1),
    (29.9, 1),
    (30.0, 2),
    (59.0, 2),
    (60.0, 2),
    (999.0, 2),
  ]
  for c in cases {
    assert_eq((c.0, ax.index_at(c.0)), (c.0, c.1))
  }
  assert_eq(Axis::new([]).index_at(5.0), 0)
}

///|
test "描く範囲" {
  // 10 ピクセルの行が 100 本。先頭 2 本を固定。
  let ax = Axis::new(Array::make(100, 10.0))
  // (固定, スクロール, 見える長さ, 範囲)
  let cases = [
    // 見えるのは位置 20〜70（行 2〜7 の頭まで）
    (2, 0.0, 50.0, (2, 8)),
    (2, 15.0, 50.0, (3, 9)),
    (0, 0.0, 50.0, (0, 6)),
    (2, 975.0, 50.0, (99, 100)),
    (100, 0.0, 50.0, (100, 100)),
  ]
  for c in cases {
    let (frozen, scroll, view, want) = c
    assert_eq(
      (frozen, scroll, ax.visible(frozen, scroll, view)),
      (frozen, scroll, want),
    )
  }
}

///|
test "幅と高さと列の綴り" {
  assert_eq(col_px(8.43), 64.0)
  assert_eq(row_px(15.0), 20.0)
  let cases = [(0, "A"), (25, "Z"), (26, "AA"), (701, "ZZ"), (702, "AAA")]
  for c in cases {
    assert_eq(col_letters(c.0), c.1)
  }
}
