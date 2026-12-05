///|
/// 打つ先が範囲の中にあるか（Selection の決まり）。
fn inside(s : Selection, merges : Array[Merge]) -> Bool {
  let m = s.range(merges)
  s.cursor.0 >= m.r0 &&
  s.cursor.0 <= m.r1 &&
  s.cursor.1 >= m.c0 &&
  s.cursor.1 <= m.c1
}

///|
test "Selection: 出来事ごとの次の選択と、打つ先が範囲の中にある決まり" {
  // 行 6 本（4 本目は非表示）、列 4 本。B5:C6（行 4..5、列 1..2）が結合
  let rows = Axis::new([20.0, 20.0, 20.0, 0.0, 20.0, 20.0])
  let cols = Axis::new([64.0, 64.0, 64.0, 64.0])
  let merges : Array[Merge] = [{ r0: 4, c0: 1, r1: 5, c1: 2, }]
  let one = Selection::at(merges, 0, 0)
  // A1:B2 を A1 から選んだ範囲
  let ab = one.widen_to(1, 1)
  // A1:B2 で Enter を 1 回押した（打つ先 A2）
  let ab_sent = ab.advance(rows, cols, merges, 1, 0)
  let cases : Array[(String, Selection, Selection)] = [
    (
      "結合の中を押すと結合の左上",
      Selection::at(merges, 5, 2),
      { cursor: (4, 1), anchor: (4, 1), corner: (4, 1), },
    ),
    (
      "範囲を広げても打つ先は残る",
      ab,
      { cursor: (0, 0), anchor: (0, 0), corner: (1, 1), },
    ),
    (
      "Enter は範囲を残して打つ先を送る",
      ab_sent,
      { cursor: (1, 0), anchor: (0, 0), corner: (1, 1), },
    ),
    (
      "送った後に広げると、打つ先を起点にする",
      ab_sent.widen_by(rows, cols, merges, 0, 1),
      { cursor: (1, 0), anchor: (1, 0), corner: (1, 2), },
    ),
    (
      "1 つのセルの Enter は 1 つ動き、非表示の行を飛ばす",
      Selection::at(merges, 2, 0).advance(rows, cols, merges, 1, 0),
      { cursor: (4, 0), anchor: (4, 0), corner: (4, 0), },
    ),
    (
      "打たずに 0 だけ送っても変わらない",
      ab.advance(rows, cols, merges, 0, 0),
      ab,
    ),
    (
      "矢印は 1 つのセルに縮める",
      ab_sent.move_by(rows, cols, merges, 0, 1),
      { cursor: (1, 1), anchor: (1, 1), corner: (1, 1), },
    ),
    (
      "Shift と矢印は動く角から広げる",
      ab.widen_by(rows, cols, merges, 1, 0),
      { cursor: (0, 0), anchor: (0, 0), corner: (2, 1), },
    ),
    (
      "上に行を足すと 3 つともずれる",
      ab_sent.shift_lines(Insert(axis=Rows, at=0, count=2), 8),
      { cursor: (3, 0), anchor: (2, 0), corner: (3, 1), },
    ),
    (
      "列を消すと、消えた列の点は消した所の後へ寄る",
      ab.shift_lines(Delete(axis=Cols, at=1, count=1), 3),
      { cursor: (0, 0), anchor: (0, 0), corner: (1, 1), },
    ),
    (
      "打つ先の行を消すと、範囲の残りに寄る",
      ab_sent.shift_lines(Delete(axis=Rows, at=1, count=1), 5),
      { cursor: (1, 0), anchor: (0, 0), corner: (1, 1), },
    ),
    (
      "結合に向けて広げると、範囲は結合の全体まで広がり、動く角は押した所",
      Selection::at(merges, 2, 0).widen_by(rows, cols, merges, 1, 1),
      { cursor: (2, 0), anchor: (2, 0), corner: (4, 1), },
    ),
    (
      "結合を含む範囲の Enter は、結合の左上に止まる",
      Selection::at(merges, 4, 0)
      .widen_to(5, 2)
      .advance(rows, cols, merges, 1, 0)
      .advance(rows, cols, merges, 1, 0),
      { cursor: (4, 1), anchor: (4, 0), corner: (5, 2), },
    ),
    (
      "結合のセルから Shift と矢印で広げると、結合の端から出る",
      Selection::at(merges, 4, 1).widen_by(rows, cols, merges, 0, 1),
      { cursor: (4, 1), anchor: (4, 1), corner: (4, 3), },
    ),
    (
      "つなぎ直しで狭くなったシートの中へ収める",
      { cursor: (9, 1), anchor: (8, 0), corner: (9, 5), }.clamp(4, 3),
      { cursor: (3, 1), anchor: (3, 0), corner: (3, 2), },
    ),
  ]
  for c in cases {
    assert_eq(c.1, c.2, msg=c.0)
    assert_true(inside(c.1, merges), msg=c.0)
  }
}
