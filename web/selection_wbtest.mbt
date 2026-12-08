///|
/// テストで組むセルの位置（行, 列。0 から数える）。
fn rc(r : Int32, c : Int32) -> @core.CellRef {
  { row: r, col: c, }
}

///|
/// 打つ先が範囲の中にあるか（Selection の決まり）。
fn inside(s : Selection, merges : Array[Merge]) -> Bool {
  let m = s.range(merges)
  s.cursor.row >= m.r0 &&
  s.cursor.row <= m.r1 &&
  s.cursor.col >= m.c0 &&
  s.cursor.col <= m.c1
}

///|
test "Selection: 出来事ごとの次の選択と、打つ先が範囲の中にある決まり" {
  // 行 6 本（4 本目は非表示）、列 4 本。B5:C6（行 4..5、列 1..2）が結合
  let rows = Axis::new([20.0, 20.0, 20.0, 0.0, 20.0, 20.0])
  let cols = Axis::new([64.0, 64.0, 64.0, 64.0])
  let merges : Array[Merge] = [{ r0: 4, c0: 1, r1: 5, c1: 2, }]
  let one = Selection::at(merges, rc(0, 0))
  // A1:B2 を A1 から選んだ範囲
  let ab = one.widen_to(rc(1, 1))
  // A1:B2 で Enter を 1 回押した（打つ先 A2）
  let ab_sent = ab.advance(rows, cols, merges, 1, 0)
  let cases : Array[(String, Selection, Selection)] = [
    (
      "結合の中を押すと結合の左上",
      Selection::at(merges, rc(5, 2)),
      { cursor: rc(4, 1), anchor: rc(4, 1), corner: rc(4, 1), tab_col: None, },
    ),
    (
      "範囲を広げても打つ先は残る",
      ab,
      { cursor: rc(0, 0), anchor: rc(0, 0), corner: rc(1, 1), tab_col: None, },
    ),
    (
      "Enter は範囲を残して打つ先を送る",
      ab_sent,
      { cursor: rc(1, 0), anchor: rc(0, 0), corner: rc(1, 1), tab_col: None, },
    ),
    (
      "送った後に広げると、打つ先を起点にする",
      ab_sent.widen_by(rows, cols, merges, 0, 1),
      { cursor: rc(1, 0), anchor: rc(1, 0), corner: rc(1, 2), tab_col: None, },
    ),
    (
      "1 つのセルの Enter は 1 つ動き、非表示の行を飛ばす",
      Selection::at(merges, rc(2, 0)).advance(rows, cols, merges, 1, 0),
      { cursor: rc(4, 0), anchor: rc(4, 0), corner: rc(4, 0), tab_col: None, },
    ),
    (
      "打たずに 0 だけ送っても変わらない",
      ab.advance(rows, cols, merges, 0, 0),
      ab,
    ),
    (
      "矢印は 1 つのセルに縮める",
      ab_sent.move_by(rows, cols, merges, 0, 1),
      { cursor: rc(1, 1), anchor: rc(1, 1), corner: rc(1, 1), tab_col: None, },
    ),
    (
      "Shift と矢印は動く角から広げる",
      ab.widen_by(rows, cols, merges, 1, 0),
      { cursor: rc(0, 0), anchor: rc(0, 0), corner: rc(2, 1), tab_col: None, },
    ),
    (
      "上に行を足すと 3 つともずれる",
      ab_sent.shift_lines(Insert(axis=Rows, at=0, count=2, across=Whole), 8),
      { cursor: rc(3, 0), anchor: rc(2, 0), corner: rc(3, 1), tab_col: None, },
    ),
    (
      "列を消すと、消えた列の点は消した所の後へ寄る",
      ab.shift_lines(Delete(axis=Cols, at=1, count=1, across=Whole), 3),
      { cursor: rc(0, 0), anchor: rc(0, 0), corner: rc(1, 1), tab_col: None, },
    ),
    (
      "打つ先の行を消すと、範囲の残りに寄る",
      ab_sent.shift_lines(Delete(axis=Rows, at=1, count=1, across=Whole), 5),
      { cursor: rc(1, 0), anchor: rc(0, 0), corner: rc(1, 1), tab_col: None, },
    ),
    (
      "結合に向けて広げると、範囲は結合の全体まで広がり、動く角は押した所",
      Selection::at(merges, rc(2, 0)).widen_by(rows, cols, merges, 1, 1),
      { cursor: rc(2, 0), anchor: rc(2, 0), corner: rc(4, 1), tab_col: None, },
    ),
    (
      "結合を含む範囲の Enter は、結合の左上に止まる",
      Selection::at(merges, rc(4, 0))
      .widen_to(rc(5, 2))
      .advance(rows, cols, merges, 1, 0)
      .advance(rows, cols, merges, 1, 0),
      { cursor: rc(4, 1), anchor: rc(4, 0), corner: rc(5, 2), tab_col: None, },
    ),
    (
      "結合のセルから Shift と矢印で広げると、結合の端から出る",
      Selection::at(merges, rc(4, 1)).widen_by(rows, cols, merges, 0, 1),
      { cursor: rc(4, 1), anchor: rc(4, 1), corner: rc(4, 3), tab_col: None, },
    ),
    (
      "つなぎ直しで狭くなったシートの中へ収める",
      { cursor: rc(9, 1), anchor: rc(8, 0), corner: rc(9, 5), tab_col: None, }.clamp(
        4, 3,
      ),
      { cursor: rc(3, 1), anchor: rc(3, 0), corner: rc(3, 2), tab_col: None, },
    ),
  ]
  for c in cases {
    assert_eq(c.1, c.2, msg=c.0)
    assert_true(inside(c.1, merges), msg=c.0)
  }
}

///|
test "Selection: Tab で打ち始めた列と、次の Enter" {
  // 行 6 本（4 本目は非表示）、列 4 本。B5:C6（行 4..5、列 1..2）が結合
  let rows = Axis::new([20.0, 20.0, 20.0, 0.0, 20.0, 20.0])
  let cols = Axis::new([64.0, 64.0, 64.0, 64.0])
  let merges : Array[Merge] = [{ r0: 4, c0: 1, r1: 5, c1: 2, }]
  let tab = fn(s : Selection) { s.advance(rows, cols, merges, 0, 1) }
  let back = fn(s : Selection) { s.advance(rows, cols, merges, 0, -1) }
  let enter = fn(s : Selection) { s.advance(rows, cols, merges, 1, 0) }
  let one = fn(r : Int32, c : Int32, tab_col : Int32?) -> Selection {
    { cursor: rc(r, c), anchor: rc(r, c), corner: rc(r, c), tab_col, }
  }
  // B2 から Tab を 1 回（打つ先 C2、覚えた列 A）
  let tabbed = tab(Selection::at(merges, rc(1, 0)))
  // 2 行だけのシートの最後の行
  let short = Axis::new([20.0, 20.0])
  let cases : Array[(String, Selection, Selection)] = [
    ("Tab で最初の列を覚える", tabbed, one(1, 1, Some(0))),
    (
      "Tab、Tab、Shift+Tab の後の Enter は、下の行の始めの列",
      enter(back(tab(tab(Selection::at(merges, rc(0, 1)))))),
      one(1, 1, None),
    ),
    (
      "Shift+Tab で始めの列より左へ出ても、Enter は始めの列",
      enter(back(back(tab(Selection::at(merges, rc(0, 2)))))),
      one(1, 2, None),
    ),
    (
      "Enter の後の Tab は、新しい行の列を覚え直す",
      tab(enter(tab(Selection::at(merges, rc(0, 2))))),
      one(1, 3, Some(2)),
    ),
    (
      "覚えていない Shift+Tab は覚えない",
      back(Selection::at(merges, rc(0, 2))),
      one(0, 1, None),
    ),
    (
      "Enter は覚えた列から非表示の行を飛ばし、着いた結合の左上を選ぶ",
      enter(tab(Selection::at(merges, rc(2, 1)))),
      one(4, 1, None),
    ),
    (
      "結合を Tab で通り抜けても、Enter は覚えた列の下",
      enter(tab(tab(Selection::at(merges, rc(4, 0))))),
      one(5, 0, None),
    ),
    (
      "最後の行の Enter は、行は動かず列だけ戻る",
      Selection::at([], rc(1, 0))
      .advance(short, cols, [], 0, 1)
      .advance(short, cols, [], 1, 0),
      one(1, 0, None),
    ),
    (
      "Shift+Enter は忘れて上へ",
      tabbed.advance(rows, cols, merges, -1, 0),
      one(0, 1, None),
    ),
    (
      "矢印は忘れる",
      tabbed.move_by(rows, cols, merges, 0, 1),
      one(1, 2, None),
    ),
    (
      "Shift と矢印は忘れる",
      tabbed.widen_by(rows, cols, merges, 0, 1),
      { cursor: rc(1, 1), anchor: rc(1, 1), corner: rc(1, 2), tab_col: None, },
    ),
    (
      "Shift を押しながら押すと忘れる",
      tabbed.widen_to(rc(2, 2)),
      { cursor: rc(1, 1), anchor: rc(1, 1), corner: rc(2, 2), tab_col: None, },
    ),
    (
      "範囲の中の Tab は覚えない",
      tab(Selection::at(merges, rc(0, 0)).widen_to(rc(1, 1))),
      { cursor: rc(0, 1), anchor: rc(0, 0), corner: rc(1, 1), tab_col: None, },
    ),
    (
      "範囲の中の Tab の後の Enter は範囲の中で送る",
      enter(tab(Selection::at(merges, rc(0, 0)).widen_to(rc(1, 1)))),
      { cursor: rc(1, 1), anchor: rc(0, 0), corner: rc(1, 1), tab_col: None, },
    ),
    (
      "左に列を足すと、覚えた列もずれる",
      tabbed.shift_lines(Insert(axis=Cols, at=0, count=2, across=Whole), 6),
      one(1, 3, Some(2)),
    ),
    (
      "覚えた列を消すと、消した所の後へ寄る",
      tabbed.shift_lines(Delete(axis=Cols, at=0, count=1, across=Whole), 3),
      one(1, 0, Some(0)),
    ),
    (
      "行を足しても覚えた列は変わらない",
      tabbed.shift_lines(Insert(axis=Rows, at=0, count=2, across=Whole), 8),
      one(3, 1, Some(0)),
    ),
    (
      "つなぎ直しで、覚えた列もシートの中へ収める",
      one(0, 1, Some(5)).clamp(4, 3),
      one(0, 1, Some(2)),
    ),
    (
      "つなぎ直しで、シートの中の覚えた列は変わらない",
      one(0, 1, Some(2)).clamp(4, 3),
      one(0, 1, Some(2)),
    ),
  ]
  for c in cases {
    assert_eq(c.1, c.2, msg=c.0)
    assert_true(inside(c.1, merges), msg=c.0)
  }
}

///|
test "Selection: Tab と Shift+Tab をどう押しても、Enter は下の行の始めの列" {
  // 非表示も結合も無い 3 行 × 4 列。始めの列 0..3 と、Tab か Shift+Tab の並び（長さ 1..4）を全部試す
  let rows = Axis::new([20.0, 20.0, 20.0])
  let cols = Axis::new([64.0, 64.0, 64.0, 64.0])
  for c0 in 0..<4 {
    for len in 1..<5 {
      for bits in 0..<(1 << len) {
        // 先頭は Tab（覚えていない Shift+Tab は覚えないので、始まりは Tab）
        let mut s = Selection::at([], rc(0, c0)).advance(rows, cols, [], 0, 1)
        for i in 1..<len {
          let d = if ((bits >> i) & 1) == 1 { -1 } else { 1 }
          s = s.advance(rows, cols, [], 0, d)
        }
        let got = s.advance(rows, cols, [], 1, 0)
        assert_eq(
          got,
          Selection::at([], rc(1, c0)),
          msg="始め \{c0}、並び \{bits}/\{len}",
        )
      }
    }
  }
}

///|
test "セルの挿入と削除の後、選んだ点は帯の中ならセルの動いた先へ、帯の外と消えたセルならそのまま" {
  let sel = (p : (Int32, Int32)) => Selection::{
    cursor: rc(p.0, p.1),
    anchor: rc(p.0, p.1),
    corner: rc(p.0, p.1),
    tab_col: None,
  }
  // 列 B:C の 3 行目から下を 1 行下へ（B3:C3 に挿入）
  let down = @core.LineEdit::cells(@core.Range::parse("B3:C3").unwrap(), Down)
  let up = @core.LineEdit::cells(@core.Range::parse("B3:C3").unwrap(), Up)
  // (編集, 点, ずれた先)
  let cases : Array[(@core.LineEdit, (Int32, Int32), (Int32, Int32))] = [
    (down, (4, 1), (5, 1)),
    (down, (4, 0), (4, 0)),
    (down, (1, 1), (1, 1)),
    (up, (4, 2), (3, 2)),
    // 消えたセルの点は、その番地に残る
    (up, (2, 1), (2, 1)),
  ]
  for c in cases {
    assert_eq(
      sel(c.1).shift_cells(c.0).cursor,
      rc(c.2.0, c.2.1),
      msg="\{c.1.0},\{c.1.1}",
    )
  }
}

///|
test "move_cell: 端で止まり、非表示を飛ばし、結合から出る" {
  // 行 4 本（2 本目は非表示）、列 3 本
  let rows = Axis::new([20.0, 0.0, 20.0, 20.0])
  let cols = Axis::new([64.0, 64.0, 64.0])
  let merges : Array[Merge] = [{ r0: 2, c0: 1, r1: 3, c1: 2, }]
  let cases : Array[(Int32, Int32, Int32, Int32, (Int32, Int32))] = [
    (0, 0, -1, 0, (0, 0)),
    (0, 0, 0, -1, (0, 0)),
    (0, 0, 1, 0, (2, 0)),
    (3, 0, 1, 0, (3, 0)),
    (0, 2, 0, 1, (0, 2)),
    (0, 1, 1, 0, (2, 1)),
    (2, 1, 0, -1, (2, 0)),
    (2, 0, 0, 1, (2, 1)),
    (2, 1, 1, 0, (2, 1)),
    (2, 1, 0, 1, (2, 1)),
  ]
  for c in cases {
    assert_eq(
      move_cell(rows, cols, merges, rc(c.0, c.1), c.2, c.3),
      rc(c.4.0, c.4.1),
      msg="(\{c.0},\{c.1}) + (\{c.2},\{c.3})",
    )
  }
}

///|
test "next_in_range: Enter は列の中を下へ、Tab は行の中を右へ回り、非表示と結合の中を飛ばす" {
  // 行 4 本（3 本目は非表示）、列 4 本。C1:D2 が結合
  let rows = Axis::new([20.0, 20.0, 0.0, 20.0])
  let cols = Axis::new([64.0, 64.0, 64.0, 64.0])
  let merges : Array[Merge] = [{ r0: 0, c0: 2, r1: 1, c1: 3, }]
  let ab : Merge = { r0: 0, c0: 0, r1: 3, c1: 1, } // A1:B4
  let ad : Merge = { r0: 0, c0: 0, r1: 1, c1: 3, } // A1:D2
  // (名前, 範囲, 打つ先, 向き, 期待)
  let cases : Array[
    (String, Merge, (Int32, Int32), (Int32, Int32), (Int32, Int32)?),
  ] = [
    ("Enter は下へ", ab, (0, 0), (1, 0), Some((1, 0))),
    ("非表示の行を飛ばす", ab, (1, 0), (1, 0), Some((3, 0))),
    (
      "下の端を越えたら次の列の上へ",
      ab,
      (3, 0),
      (1, 0),
      Some((0, 1)),
    ),
    (
      "最後のセルの次は最初のセル",
      ab,
      (3, 1),
      (1, 0),
      Some((0, 0)),
    ),
    ("Shift+Enter は逆へ回る", ab, (0, 0), (-1, 0), Some((3, 1))),
    ("Tab は右へ、端で次の行へ", ab, (0, 1), (0, 1), Some((1, 0))),
    (
      "Shift+Tab は左へ、端で前の行へ",
      ab,
      (1, 0),
      (0, -1),
      Some((0, 1)),
    ),
    (
      "結合の左上に止まり、中は飛ばす",
      ad,
      (0, 1),
      (0, 1),
      Some((0, 2)),
    ),
    (
      "結合の中を飛ばして次の行へ",
      ad,
      (0, 2),
      (0, 1),
      Some((1, 0)),
    ),
    (
      "Enter で結合の下の段を飛ばす",
      ad,
      (1, 1),
      (1, 0),
      Some((0, 2)),
    ),
    // 3 行目は非表示なので、3:4 行目の範囲で送れるのは 4 行目だけ。1 周して元のセルに戻る
    (
      "ほかが全部飛ばされるなら動かない",
      { r0: 2, c0: 0, r1: 3, c1: 0, },
      (3, 0),
      (1, 0),
      Some((3, 0)),
    ),
    (
      "1 つのセルの範囲は None",
      { r0: 0, c0: 0, r1: 0, c1: 0, },
      (0, 0),
      (1, 0),
      None,
    ),
    ("1 つの結合の範囲は None", merges[0], (0, 2), (1, 0), None),
  ]
  for c in cases {
    assert_eq(
      next_in_range(rows, cols, merges, c.1, rc(c.2.0, c.2.1), c.3.0, c.3.1),
      c.4.map(p => rc(p.0, p.1)),
      msg=c.0,
    )
  }
}

///|
test "selection_range: 2 つの角の長方形を、重なる結合の全体まで広げる" {
  // B2:C3 と E2:E5 が結合
  let merges : Array[Merge] = [
    { r0: 1, c0: 1, r1: 2, c1: 2, },
    { r0: 1, c0: 4, r1: 4, c1: 4, },
  ]
  // (選んだセル, 動く角, 期待する範囲, 番地)
  let cases : Array[((Int32, Int32), (Int32, Int32), Merge, String)] = [
    ((0, 0), (0, 0), { r0: 0, c0: 0, r1: 0, c1: 0, }, "A1"),
    ((3, 3), (0, 0), { r0: 0, c0: 0, r1: 3, c1: 3, }, "A1:D4"),
    // 結合の一部に掛かると、結合の全体まで広げる
    ((0, 0), (1, 1), { r0: 0, c0: 0, r1: 2, c1: 2, }, "A1:C3"),
    // 広げた先で別の結合に掛かれば、それも入れる
    ((2, 2), (2, 4), { r0: 1, c0: 1, r1: 4, c1: 4, }, "B2:E5"),
    // 結合 1 つだけなら番地は左上
    ((1, 1), (2, 2), { r0: 1, c0: 1, r1: 2, c1: 2, }, "B2"),
  ]
  for i, c in cases {
    let m = selection_range(merges, c.0.0, c.0.1, c.1.0, c.1.1)
    assert_eq(m, c.2, msg="case \{i}")
    assert_eq(range_address(merges, m, 100, 26), c.3, msg="case \{i}")
  }
}

///|
test "range_address: 行を丸ごと選べば 3:5、列なら C:E、全部なら範囲の形" {
  // 格子は 100 行 × 26 列。B2:C3 が結合
  let merges : Array[Merge] = [{ r0: 1, c0: 1, r1: 2, c1: 2, }]
  // (名前, 範囲, 番地)
  let cases : Array[(String, Merge, String)] = [
    ("行 1 本", { r0: 2, c0: 0, r1: 2, c1: 25, }, "3:3"),
    ("行いくつか", { r0: 2, c0: 0, r1: 4, c1: 25, }, "3:5"),
    ("列 1 本", { r0: 0, c0: 2, r1: 99, c1: 2, }, "C:C"),
    ("列いくつか", { r0: 0, c0: 2, r1: 99, c1: 4, }, "C:E"),
    ("最後の列", { r0: 0, c0: 25, r1: 99, c1: 25, }, "Z:Z"),
    ("全部", { r0: 0, c0: 0, r1: 99, c1: 25, }, "A1:Z100"),
    ("右端の手前まで", { r0: 2, c0: 0, r1: 2, c1: 24, }, "A3:Y3"),
    ("左端から始まらない", { r0: 2, c0: 1, r1: 2, c1: 25, }, "B3:Z3"),
    ("結合 1 つ", { r0: 1, c0: 1, r1: 2, c1: 2, }, "B2"),
  ]
  for c in cases {
    assert_eq(range_address(merges, c.1, 100, 26), c.2, msg=c.0)
  }
}

///|
test "shift_selected: ずらし、消えたら消した所の行、シートの外なら最後の行" {
  // (編集, 選んでいた行, 編集の後の行の数, 期待)
  let cases : Array[(@core.LineEdit, Int32, Int32, Int32)] = [
    (Insert(axis=Rows, at=2, count=3, across=Whole), 1, 20, 1),
    (Insert(axis=Rows, at=2, count=3, across=Whole), 2, 20, 5),
    (Delete(axis=Rows, at=2, count=2, across=Whole), 5, 20, 3),
    (Delete(axis=Rows, at=2, count=2, across=Whole), 3, 20, 2),
    (Delete(axis=Rows, at=8, count=2, across=Whole), 9, 8, 7),
  ]
  for i, c in cases {
    assert_eq(shift_selected(c.0, c.1, c.2), c.3, msg="case \{i}")
  }
}

///|
test "Selection::reshaped: 丸ごと選んだ行と列は新しい格子の端に付いていき、ほかは番地を残して格子の中に収める" {
  let sel = fn(anchor : @core.CellRef, corner : @core.CellRef) -> Selection {
    { cursor: anchor, anchor, corner, tab_col: None, }
  }
  // 格子は 50 行 × 40 列から、(名前, 選択, 新しい行の数, 新しい列の数, 次)
  let cases : Array[(String, Selection, Int32, Int32, Selection)] = [
    (
      "行を丸ごと選んだまま列が減る",
      sel(rc(3, 0), rc(5, 39)),
      50,
      20,
      sel(rc(3, 0), rc(5, 19)),
    ),
    (
      "行を丸ごと選んだまま列が増える",
      sel(rc(3, 0), rc(5, 39)),
      50,
      60,
      sel(rc(3, 0), rc(5, 59)),
    ),
    (
      "右から左へ丸ごと選んだ行",
      sel(rc(5, 39), rc(3, 0)),
      50,
      20,
      { cursor: rc(5, 19), anchor: rc(5, 19), corner: rc(3, 0), tab_col: None, },
    ),
    (
      "行を丸ごと選び、打つ先を範囲の中で右へ送った。格子が打つ先を覆えば打つ先は動かない",
      { cursor: rc(4, 25), anchor: rc(3, 0), corner: rc(5, 39), tab_col: None, },
      50,
      30,
      { cursor: rc(4, 25), anchor: rc(3, 0), corner: rc(5, 29), tab_col: None, },
    ),
    (
      "列を丸ごと選んだまま行が減る",
      sel(rc(0, 2), rc(49, 2)),
      30,
      40,
      sel(rc(0, 2), rc(29, 2)),
    ),
    (
      "格子の中の範囲はそのまま",
      sel(rc(1, 1), rc(4, 6)),
      30,
      20,
      sel(rc(1, 1), rc(4, 6)),
    ),
    (
      "格子の外に出た範囲は端へ寄せる",
      sel(rc(1, 1), rc(4, 30)),
      30,
      20,
      sel(rc(1, 1), rc(4, 19)),
    ),
  ]
  for c in cases {
    assert_eq(c.1.reshaped([], 50, 40, c.2, c.3), c.4, msg=c.0)
  }
}

///|
test "Selection::needs: 格子が覆うセル。丸ごと選んだ向きには求めない" {
  let sel = fn(anchor : @core.CellRef, corner : @core.CellRef) -> Selection {
    { cursor: anchor, anchor, corner, tab_col: None, }
  }
  // 格子は 50 行 × 40 列。(名前, 選択, 覆うセル)
  let cases : Array[(String, Selection, @core.CellRef)] = [
    ("範囲の遠い角", sel(rc(2, 3), rc(7, 9)), rc(7, 9)),
    ("逆向きの範囲", sel(rc(7, 9), rc(2, 3)), rc(7, 9)),
    (
      "行を丸ごと。列の向きは打つ先だけ",
      sel(rc(3, 0), rc(5, 39)),
      rc(5, 0),
    ),
    (
      "行を丸ごと選び、打つ先が右の列にある",
      { cursor: rc(4, 25), anchor: rc(3, 0), corner: rc(5, 39), tab_col: None, },
      rc(5, 25),
    ),
    (
      "列を丸ごと。行の向きは打つ先だけ",
      sel(rc(0, 2), rc(49, 4)),
      rc(0, 4),
    ),
    ("全部", sel(rc(0, 0), rc(49, 39)), rc(0, 0)),
  ]
  for c in cases {
    assert_eq(c.1.needs([], 50, 40), c.2, msg=c.0)
  }
}

///|
test "Selection::reshaped: 結合で広げると丸ごとになる行は、番地の欄と同じく丸ごととして端に付いていく" {
  // 1 列めに掛かる結合（A3:B3）があり、B3 から右の端まで選ぶと、結合で広げて行を丸ごと選んだことになる
  let merges : Array[Merge] = [{ r0: 2, c0: 0, r1: 2, c1: 1, }]
  let s : Selection = {
    cursor: rc(2, 1),
    anchor: rc(2, 1),
    corner: rc(2, 39),
    tab_col: None,
  }
  assert_eq(s.reshaped(merges, 50, 40, 50, 20).corner, rc(2, 19))
  assert_eq(s.needs(merges, 50, 40), rc(2, 1))
}
