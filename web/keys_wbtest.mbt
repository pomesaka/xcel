///|
test "key_action: 編集していない間と、編集中のキー" {
  let cases : Array[(String, Bool, Bool, Bool, KeyAction)] = [
    ("ArrowUp", false, false, false, Move(-1, 0)),
    ("ArrowDown", false, false, false, Move(1, 0)),
    ("ArrowLeft", false, false, false, Move(0, -1)),
    ("ArrowRight", false, false, false, Move(0, 1)),
    ("ArrowUp", true, false, false, Extend(-1, 0)),
    ("ArrowDown", true, false, false, Extend(1, 0)),
    ("ArrowLeft", true, false, false, Extend(0, -1)),
    ("ArrowRight", true, false, false, Extend(0, 1)),
    ("ArrowRight", true, false, true, Pass),
    ("Enter", false, false, false, Advance(1, 0)),
    ("Enter", true, false, false, Advance(-1, 0)),
    ("Tab", false, false, false, Advance(0, 1)),
    ("Tab", true, false, false, Advance(0, -1)),
    ("F2", false, false, false, Edit),
    ("F6", false, false, false, FocusBand),
    ("Delete", false, false, false, Clear),
    ("Backspace", false, false, false, Clear),
    ("z", false, true, false, Undo),
    ("z", true, true, false, Redo),
    ("Z", true, true, false, Redo),
    ("y", false, true, false, Redo),
    ("l", true, true, false, ToggleFilter),
    ("a", false, true, false, SelectAll),
    ("A", false, true, false, SelectAll),
    ("a", true, true, false, Pass),
    ("L", true, true, false, ToggleFilter),
    ("l", false, true, false, Pass),
    ("L", true, false, false, Pass),
    ("c", false, true, false, Pass),
    ("b", false, true, false, Bold),
    ("B", false, true, false, Bold),
    ("b", true, true, false, Pass),
    ("b", false, true, true, Bold),
    ("b", false, false, true, Pass),
    ("s", false, true, false, Save),
    ("S", false, true, false, Save),
    ("s", true, true, false, Pass),
    ("s", false, true, true, Save),
    ("s", false, false, false, Pass),
    ("f", false, true, false, Find(false)),
    ("F", false, true, false, Find(false)),
    ("f", false, false, false, Pass),
    ("f", false, true, true, Pass),
    ("h", false, true, false, Find(true)),
    ("H", false, true, false, Find(true)),
    ("h", false, true, true, Pass),
    ("a", false, false, false, Pass),
    ("Enter", false, false, true, Commit(1, 0)),
    ("Enter", true, false, true, Commit(-1, 0)),
    ("Tab", false, false, true, Commit(0, 1)),
    ("Tab", true, false, true, Commit(0, -1)),
    ("Escape", false, false, true, Cancel),
    ("ArrowUp", false, false, true, Pass),
    ("Delete", false, false, true, Pass),
    ("z", false, true, true, Pass),
    ("L", true, true, true, Pass),
  ]
  for c in cases {
    assert_eq(
      key_action(c.0, c.1, c.2, c.3),
      c.4,
      msg="\{c.0} shift=\{c.1} cmd=\{c.2} editing=\{c.3}",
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
test "hit_index: 見出しの上は None、固定した部分はスクロールしない" {
  let axis = Axis::new([10.0, 10.0, 10.0, 10.0, 10.0])
  let cases : Array[(Int32, Double, Double, Int32?)] = [
    (0, 0.0, 5.0, None),
    (0, 0.0, 15.0, Some(0)),
    (0, 0.0, 25.0, Some(1)),
    (0, 20.0, 15.0, Some(2)),
    (1, 20.0, 15.0, Some(0)),
    (1, 20.0, 25.0, Some(3)),
    (0, 0.0, 500.0, Some(4)),
  ]
  for c in cases {
    assert_eq(
      hit_index(axis, c.0, 10.0, c.1, c.2),
      c.3,
      msg=@debug.to_string(c),
    )
  }
}

///|
test "scroll_to_show: 見えていれば動かさず、外なら最小限だけ動かす" {
  let axis = Axis::new([10.0, 10.0, 10.0, 10.0, 10.0, 10.0])
  // 固定 1 本（10px）、見える長さ 30px（固定の後ろに 20px）
  let cases : Array[(Int32, Double, Double)] = [
    (0, 25.0, 25.0),
    (1, 0.0, 0.0),
    (2, 0.0, 0.0),
    (3, 0.0, 10.0),
    (5, 0.0, 30.0),
    (1, 25.0, 0.0),
    // 格子より先（帯の知らせの遠い列）は最後の列を見せ、落ちない
    (60, 0.0, 30.0),
  ]
  for c in cases {
    assert_eq(
      scroll_to_show(axis, 1, c.0, 30.0, c.1),
      c.2,
      msg=@debug.to_string(c),
    )
  }
}

///|
test "scroll_to_keep: 帯が変わる前に見えていた行は見えるままにし、見えていなかった行では動かさない" {
  let axis = Axis::new([10.0, 10.0, 10.0, 10.0, 10.0, 10.0])
  // 固定 1 本（10px）。(行, 変わった後の長さ, 変わった長さ, 今のスクロール, 期待)
  let cases : Array[(Int32, Double, Double, Double, Double)] = [
    // 帯が 20px 高くなり、下の端で見えていた行 5 が隠れる。見える所まで戻す
    (5, 30.0, 20.0, 10.0, 30.0),
    // 前も後も見えている
    (2, 30.0, 20.0, 0.0, 0.0),
    // 前から見えていない（人がよそへスクロールした）
    (5, 30.0, 20.0, 0.0, 0.0),
    // 固定した行はスクロールに依らず見える
    (0, 30.0, 20.0, 25.0, 25.0),
    // 帯が低くなれば、見えていた行は見えたまま
    (3, 50.0, -20.0, 10.0, 10.0),
  ]
  for c in cases {
    assert_eq(
      scroll_to_keep(axis, 1, c.0, c.1, c.2, c.3),
      c.4,
      msg=@debug.to_string(c),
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
test "key_action: ⌘矢印、Home、⌘Home、PageUp と PageDown（⌥ で横）。編集中は使わない。編集中の ⌥Enter は改行" {
  // (キー, shift, cmd, alt, editing, 期待)
  let cases : Array[(String, Bool, Bool, Bool, Bool, KeyAction)] = [
    ("ArrowUp", false, true, false, false, Edge(Up, false)),
    ("ArrowDown", false, true, false, false, Edge(Down, false)),
    ("ArrowLeft", false, true, false, false, Edge(Left, false)),
    ("ArrowRight", false, true, false, false, Edge(Right, false)),
    ("ArrowDown", true, true, false, false, Edge(Down, true)),
    ("ArrowLeft", true, true, false, false, Edge(Left, true)),
    ("Home", false, false, false, false, RowStart(false)),
    ("Home", true, false, false, false, RowStart(true)),
    ("Home", false, true, false, false, SheetStart(false)),
    ("Home", true, true, false, false, SheetStart(true)),
    ("PageDown", false, false, false, false, Page(1, 0, false)),
    ("PageUp", false, false, false, false, Page(-1, 0, false)),
    ("PageDown", true, false, false, false, Page(1, 0, true)),
    ("PageDown", false, false, true, false, Page(0, 1, false)),
    ("PageUp", false, false, true, false, Page(0, -1, false)),
    ("PageUp", true, false, true, false, Page(0, -1, true)),
    ("ArrowDown", false, true, false, true, Pass),
    ("ArrowDown", true, true, false, true, Pass),
    ("Home", false, false, false, true, Pass),
    ("Home", false, true, false, true, Pass),
    ("PageDown", false, false, false, true, Pass),
    ("PageDown", false, false, true, true, Pass),
    // 編集中の ⌥Enter、⌃⌥Enter（cmd は Ctrl も含む）、⇧⌥Enter は改行。編集していなければ ⌥ を見ない
    ("Enter", false, false, true, true, NewLine),
    ("Enter", false, true, true, true, NewLine),
    ("Enter", true, false, true, true, NewLine),
    ("Enter", false, false, false, true, Commit(1, 0)),
    ("Enter", false, false, true, false, Advance(1, 0)),
  ]
  for c in cases {
    assert_eq(
      key_action(c.0, c.1, c.2, c.4, alt=c.3),
      c.5,
      msg="\{c.0} shift=\{c.1} cmd=\{c.2} alt=\{c.3} editing=\{c.4}",
    )
  }
}

///|
test "page_index: 見える長さだけ進み、非表示に止まらず、端と固定で止まる" {
  let even = Axis::new(Array::make(50, 20.0))
  // 行 3 から 5 は非表示、行 10 は 60 の高さ
  let mixed_sizes = Array::make(50, 20.0)
  mixed_sizes[3] = 0.0
  mixed_sizes[4] = 0.0
  mixed_sizes[5] = 0.0
  mixed_sizes[10] = 60.0
  let mixed = Axis::new(mixed_sizes)
  // 最後の 2 本が非表示
  let tail_sizes = Array::make(20, 20.0)
  tail_sizes[18] = 0.0
  tail_sizes[19] = 0.0
  let tail = Axis::new(tail_sizes)
  // (名前, 軸, 固定, 始点, 見える長さ, 向き, 期待)
  let cases : Array[(String, Axis, Int32, Int32, Double, Int32, Int32)] = [
    ("同じ高さで 10 本分下へ", even, 0, 5, 200.0, 1, 15),
    ("同じ高さで 10 本分上へ", even, 0, 15, 200.0, -1, 5),
    ("下の端で止まる", even, 0, 45, 200.0, 1, 49),
    ("上の端で止まる", even, 0, 3, 200.0, -1, 0),
    ("非表示の行は長さに数えない", mixed, 0, 0, 100.0, 1, 8),
    ("高い行を位置で数える", mixed, 0, 6, 100.0, 1, 10),
    (
      "見える長さが 1 本より短くても 1 本進む", even, 0, 5, 5.0,
      1, 6,
    ),
    ("端の非表示に止まらない", tail, 0, 10, 400.0, 1, 17),
    (
      "固定の外から上へは固定に入らない", even, 2, 6, 200.0, -1,
      2,
    ),
    ("固定の中からはそのまま上へ", even, 2, 1, 200.0, -1, 0),
    ("いちばん下から下へは動かない", even, 0, 49, 200.0, 1, 49),
  ]
  for c in cases {
    assert_eq(page_index(c.1, c.2, c.3, c.4, c.5), c.6, msg=c.0)
  }
}

///|
test "page_index: 見える長さが行の高さの倍数でなくても、PageDown の後の PageUp で元の行に戻る" {
  let rows = Axis::new(Array::make(200, 20.0))
  for start in [5, 39, 40, 41, 100] {
    let down = page_index(rows, 0, start, 658.0, 1)
    assert_eq(down - start, 32, msg="下へ \{start}")
    assert_eq(page_index(rows, 0, down, 658.0, -1), start, msg="上へ \{down}")
  }
}

///|
test "sheet_start: 固定の外で最初の見える行と列" {
  let axis = fn(hidden : Array[Int32]) {
    let sizes = Array::make(10, 20.0)
    for i in hidden {
      sizes[i] = 0.0
    }
    Axis::new(sizes)
  }
  // (名前, 非表示の行, 非表示の列, 固定の行, 固定の列, 期待)
  let cases : Array[
    (String, Array[Int32], Array[Int32], Int32, Int32, (Int32, Int32)),
  ] = [
    ("固定が無ければ A1", [], [], 0, 0, (0, 0)),
    ("固定 2 行 1 列なら B3", [], [], 2, 1, (2, 1)),
    ("固定の直後の行が非表示なら次の行", [2], [], 2, 1, (3, 1)),
    ("A 列が非表示なら B 列", [], [0], 0, 0, (0, 1)),
    (
      "固定の外が全部非表示なら 0",
      [],
      [1, 2, 3, 4, 5, 6, 7, 8, 9],
      0,
      1,
      (0, 0),
    ),
  ]
  for c in cases {
    assert_eq(
      sheet_start(axis(c.1), axis(c.2), c.3, c.4),
      rc(c.5.0, c.5.1),
      msg=c.0,
    )
  }
}

///|
test "edge_landing: 格子の外は最後の見える行と列で切り、広げるなら打つ先を残す" {
  let rows = Axis::new([20.0, 20.0, 20.0, 20.0, 20.0, 0.0])
  let cols = Axis::new([64.0, 64.0, 64.0, 0.0])
  let merges : Array[Merge] = [{ r0: 2, c0: 1, r1: 3, c1: 2, }]
  let sel = Selection::at(merges, rc(0, 0))
  // (名前, 行き先, 広げるか, 期待の Selection, 見せるセル)
  let cases : Array[(String, (Int32, Int32), Bool, Selection, (Int32, Int32))] = [
    (
      "格子の中ならそのセル",
      (1, 1),
      false,
      { cursor: rc(1, 1), anchor: rc(1, 1), corner: rc(1, 1), tab_col: None, },
      (1, 1),
    ),
    (
      "結合の中なら左上",
      (3, 2),
      false,
      { cursor: rc(2, 1), anchor: rc(2, 1), corner: rc(2, 1), tab_col: None, },
      (2, 1),
    ),
    (
      "格子の外は最後の見える行と列",
      (1048575, 16383),
      false,
      { cursor: rc(4, 2), anchor: rc(4, 2), corner: rc(4, 2), tab_col: None, },
      (4, 2),
    ),
    (
      "広げるなら打つ先を残して角だけ動く",
      (1048575, 0),
      true,
      { cursor: rc(0, 0), anchor: rc(0, 0), corner: rc(4, 0), tab_col: None, },
      (4, 0),
    ),
  ]
  for c in cases {
    assert_eq(
      edge_landing(sel, rows, cols, merges, rc(c.1.0, c.1.1), c.2),
      (c.3, rc(c.4.0, c.4.1)),
      msg=c.0,
    )
  }
}

///|
test "scroll_to_center: 固定した行の後ろの真ん中に置き、上の端より前には戻さない" {
  let rows = Axis::new(Array::make(1000, 20.0))
  // (固定した行の数, 行の番号, 見える高さ, 今のスクロール, 期待)
  let cases : Array[(Int32, Int32, Double, Double, Double)] = [
    (0, 100, 200.0, 0.0, 2000.0 - 90.0),
    (0, 2, 200.0, 50.0, 0.0),
    (2, 100, 240.0, 0.0, 2000.0 - 40.0 - 90.0),
    (2, 1, 240.0, 70.0, 70.0),
    // 格子より先は最後の行を真ん中へ寄せようとする（落ちない）
    (0, 5000, 200.0, 0.0, 20000.0 - 110.0),
  ]
  for c in cases {
    assert_eq(
      scroll_to_center(rows, c.0, c.1, c.2, c.3),
      c.4,
      msg=c.1.to_string(),
    )
  }
}
