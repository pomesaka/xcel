///|
test "lines_target: 丸ごと選んだ行か列に入っていればその全部、でなければ押した 1 本を選び直す" {
  let m = (r0 : Int32, c0 : Int32, r1 : Int32, c1 : Int32) => {
    let x : Merge = { r0, c0, r1, c1, }
    x
  }
  // (名前, 選んだ範囲, 向き, 押した番号, 期待)
  let cases : Array[(String, Merge, @core.Axis, Int32, (MenuTarget, Bool))] = [
    (
      "選んだ行の中",
      m(2, 0, 5, 9),
      Rows,
      3,
      (Lines(axis=Rows, at=2, count=4), false),
    ),
    (
      "選んだ行の外",
      m(2, 0, 5, 9),
      Rows,
      7,
      (Lines(axis=Rows, at=7, count=1), true),
    ),
    (
      "行を丸ごと選んでいない",
      m(2, 1, 5, 9),
      Rows,
      3,
      (Lines(axis=Rows, at=3, count=1), true),
    ),
    (
      "選んだ列の中",
      m(0, 1, 19, 2),
      Cols,
      2,
      (Lines(axis=Cols, at=1, count=2), false),
    ),
  ]
  for c in cases {
    assert_eq(
      lines_target(c.1, c.2, c.3, if c.2 is Rows { 10 } else { 20 }),
      c.4,
      msg=c.0,
    )
  }
}

///|
test "menu_items: 複数の行の数と、列の向きの言葉" {
  assert_eq(menu_items(Lines(axis=Rows, at=0, count=3)).map(i => i.label), [
    "上に行を挿入 3 行", "行を削除 3 行", "行を隠す", "行を表示する",
    "行の高さ…", "高さを中身に合わせる", "ここまで行を固定",
  ])
  assert_eq(menu_items(Lines(axis=Cols, at=0, count=1)).map(i => i.label), [
    "左に列を挿入", "列を削除", "列を隠す", "列を表示する", "列の幅…",
    "幅を中身に合わせる", "ここまで列を固定",
  ])
  assert_eq(menu_items(Lines(axis=Rows, at=0, count=1)).map(i => i.danger), [
    false, true, false, false, false, false, false,
  ])
}

///|
test "menu_items: 固定は見出しのメニューにだけ出し、固定があれば「固定を外す」も出す" {
  let freeze : @core.Freeze = { rows: 1, cols: 0, }
  // (名前, 対象, 今の固定, 固定の項目の act)
  let cases : Array[(String, MenuTarget, @core.Freeze?, Array[String])] = [
    ("行、固定なし", Lines(axis=Rows, at=3, count=1), None, ["freeze"]),
    (
      "行、固定あり",
      Lines(axis=Rows, at=3, count=1),
      Some(freeze),
      ["freeze", "unfreeze"],
    ),
    (
      "列、固定あり",
      Lines(axis=Cols, at=0, count=2),
      Some(freeze),
      ["freeze", "unfreeze"],
    ),
    (
      "セル、固定あり",
      Cells({ r0: 0, c0: 0, r1: 0, c1: 0, }),
      Some(freeze),
      [],
    ),
  ]
  for c in cases {
    let acts = menu_items(c.1, freeze=c.2)
      .filter(i => i.act.has_suffix("freeze"))
      .map(i => i.act)
    assert_eq(acts, c.3, msg=c.0)
  }
}

///|
test "freeze_upto: 押した行か列の最後までを固定し、もう片方の向きは今の固定のまま" {
  // (名前, 向き, 最後の行か列（0 から）, 今の固定, 送る固定)
  let cases : Array[(String, @core.Axis, Int32, @core.Freeze?, @core.Freeze)] = [
    ("固定なしで 4 行目", Rows, 3, None, { rows: 4, cols: 0, }),
    (
      "列の固定を残す",
      Rows,
      0,
      Some({ rows: 5, cols: 2, }),
      { rows: 1, cols: 2, },
    ),
    (
      "行の固定を残して B 列まで",
      Cols,
      1,
      Some({ rows: 3, cols: 0, }),
      { rows: 3, cols: 2, },
    ),
  ]
  for c in cases {
    assert_eq(freeze_upto(c.1, c.2, c.3), c.4, msg=c.0)
  }
}

///|
test "menu_items: セルのメニューの並び、キー、区切り" {
  // (動作, キー, 前に区切り線)
  let want = [
    ("cut", "⌘X", false),
    ("copy", "⌘C", false),
    ("paste", "⌘V", false),
    ("insert", "", true),
    ("delete", "", false),
    ("clear", "Delete", false),
    ("sort-asc", "", true),
    ("sort-desc", "", false),
    ("comment", "⌘⌥M", true),
    ("format", "", true),
  ]
  assert_eq(
    menu_items(Cells({ r0: 0, c0: 0, r1: 0, c1: 0, })).map(i => {
      (i.act, i.key, i.sep)
    }),
    want,
  )
  // styles.xml の無いブックは書式を変えられないので、「セルの書式…」を出さない
  assert_eq(
    menu_items(Cells({ r0: 0, c0: 0, r1: 0, c1: 0, }), can_format=false).map(i => {
      i.act
    }),
    want.map(w => w.0).filter(a => a != "format"),
  )
}

///|
test "menu_items: 挿入と削除の 2 段目は、選んだ範囲の行と列の数" {
  let m : Merge = { r0: 2, c0: 1, r1: 4, c1: 1, }
  // (挿入か, 期待の (動作, 見出し, 危ないか))
  let cases : Array[(Bool, Array[(String, String, Bool)])] = [
    (
      true,
      [
        ("right", "セルを右へずらす", false),
        ("down", "セルを下へずらす", false),
        ("rows", "上に行を挿入 3 行", false),
        ("cols", "左に列を挿入", false),
      ],
    ),
    (
      false,
      [
        ("left", "セルを左へ詰める", true),
        ("up", "セルを上へ詰める", true),
        ("rows", "行を削除 3 行", true),
        ("cols", "列を削除", true),
      ],
    ),
  ]
  for c in cases {
    assert_eq(
      menu_items(if c.0 { InsertLines(m) } else { DeleteLines(m) }).map(i => {
        (i.act, i.label, i.danger)
      }),
      c.1,
      msg=c.0.to_string(),
    )
  }
}

///|
test "second_step: 行か列は選んだ範囲を丸ごと、ずらす向きは挿入と削除で受ける向きだけ" {
  let m : Merge = { r0: 2, c0: 1, r1: 4, c1: 3, }
  let range = @core.Range::parse("B3:D5").unwrap()
  // (act, 挿入か削除か, 期待)
  let cases : Array[(String, @view.LineOp, SecondStep?)] = [
    ("rows", Insert, Some(WholeLines(axis=Rows, at=2, count=3))),
    ("cols", Delete, Some(WholeLines(axis=Cols, at=1, count=3))),
    ("right", Insert, Some(ShiftCells(range, Right))),
    ("down", Insert, Some(ShiftCells(range, Down))),
    ("left", Delete, Some(ShiftCells(range, Left))),
    ("up", Delete, Some(ShiftCells(range, Up))),
    // 挿入で詰める向き、削除でずらす向きは受けない
    ("up", Insert, None),
    ("right", Delete, None),
    ("sort-asc", Insert, None),
  ]
  for c in cases {
    assert_eq(second_step(m, c.0, c.1), c.2, msg=c.0)
  }
}

///|
test "sort_target: 範囲ならその範囲、1 行はフィルターの範囲の中ならそれ、外なら値の続く範囲を聞く" {
  let f = @core.Range::parse("B2:D9").unwrap()
  let range = (a1 : String) => @core.Range::parse(a1).unwrap()
  assert_eq(
    sort_target({ r0: 2, c0: 1, r1: 5, c1: 3, }, Some(f)),
    Fixed(range("B3:D6"), header=false),
  )
  assert_eq(
    sort_target({ r0: 4, c0: 2, r1: 4, c1: 2, }, Some(f)),
    Fixed(f, header=true),
  )
  assert_eq(sort_target({ r0: 4, c0: 5, r1: 4, c1: 5, }, Some(f)), Region)
  assert_eq(sort_target({ r0: 4, c0: 2, r1: 4, c1: 2, }, None), Region)
}
