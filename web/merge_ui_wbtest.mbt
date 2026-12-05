///|
test "merge_buttons: 結合は 2 セル以上で結合に掛からない範囲、解除は結合に掛かる範囲で押せる" {
  let merges : Array[Merge] = [{ r0: 7, c0: 1, r1: 8, c1: 2, }]
  // (名前, 範囲, (結合, 解除))
  let cases : Array[(String, Merge, (Bool, Bool))] = [
    ("1 セル", { r0: 0, c0: 0, r1: 0, c1: 0, }, (false, false)),
    ("結合ちょうど 1 つ", { r0: 7, c0: 1, r1: 8, c1: 2, }, (false, true)),
    ("結合の無い 2 セル", { r0: 0, c0: 0, r1: 0, c1: 1, }, (true, false)),
    ("結合と外のセル", { r0: 6, c0: 0, r1: 8, c1: 2, }, (false, true)),
    (
      "結合の隣で重ならない",
      { r0: 7, c0: 3, r1: 8, c1: 4, },
      (true, false),
    ),
  ]
  for c in cases {
    assert_eq(merge_buttons(merges, c.1), c.2, msg=c.0)
  }
}

///|
test "merge_fail_text: サーバーの理由と、塞いでいるセルを出す" {
  // (操作, 状態の番号, 理由, 塞いでいるセル, 期待)
  let cases : Array[(@view.MergeOp, Int32, String, Array[String], String)] = [
    (
      Merge,
      409,
      "左上のほかのセルに値か式がある。消してから結合する",
      ["B1", "C2"],
      "結合できなかった（409）: 左上のほかのセルに値か式がある。消してから結合する（B1、C2）",
    ),
    (
      Merge,
      409,
      "既にある結合 B8:C9 と重なる。先に解除する",
      [],
      "結合できなかった（409）: 既にある結合 B8:C9 と重なる。先に解除する",
    ),
    (
      Unmerge,
      404,
      "シートが無い: X",
      [],
      "解除できなかった（404）: シートが無い: X",
    ),
  ]
  for c in cases {
    assert_eq(merge_fail_text(c.0, c.1, c.2, c.3), c.4)
  }
}

///|
test "merge_title: 結合を押せないときは、どうすれば押せるかを出す" {
  let one : Merge = { r0: 0, c0: 0, r1: 0, c1: 0, }
  let two : Merge = { r0: 0, c0: 0, r1: 0, c1: 1, }
  assert_eq(merge_title(two, false), merge_title_default)
  assert_true(merge_title(two, true) != merge_title_default)
  assert_true(merge_title(one, false) != merge_title_default)
}
