///|
test "link_move: 行き先のシートを大文字小文字を区別せずにタブから探す" {
  let names = ["Data", "空白 入り", "Calc"]
  let cases : Array[(String?, LinkMove)] = [
    (None, Here),
    (Some("data"), Here),
    (Some("Calc"), Open(2)),
    (Some("calc"), Open(2)),
    (Some("空白 入り"), Open(1)),
    (Some("Hidden"), Missing),
  ]
  for c in cases {
    assert_eq(link_move(names, "Data", c.0), c.1, msg=@debug.to_string(c.0))
  }
}

///|
test "google_label: /api/cell の google を、数式バーの右の端に出す文字にする" {
  let cases : Array[(@view.GoogleOriginal?, String)] = [
    (Some(Formula("FOO(A1)")), "Google では =FOO(A1)"),
    (Some(ArrayPart), "Google では配列の結果の一部"),
    (None, ""),
  ]
  for c in cases {
    assert_eq(google_label(c.0), c.1)
  }
}

///|
test "link_to_show: ポインタを載せたセルのリンクだけ。編集している打つ先のセルでは出さない" {
  let hover : LinkAt = { at: { row: 3, col: 1, }, link: "#Data!B2", }
  let cases : Array[(LinkAt?, @core.CellRef, Bool, LinkAt?)] = [
    (Some(hover), { row: 0, col: 0, }, false, Some(hover)),
    (Some(hover), { row: 0, col: 0, }, true, Some(hover)),
    (Some(hover), { row: 3, col: 1, }, false, Some(hover)),
    (Some(hover), { row: 3, col: 1, }, true, None),
    (None, { row: 3, col: 1, }, false, None),
  ]
  for c in cases {
    assert_eq(link_to_show(c.0, c.1, editing=c.2), c.3, msg=@debug.to_string(c))
  }
}

///|
test "link_hint: 開くキーの綴りは、Mac なら ⌘、ほかは Ctrl" {
  assert_eq(link_hint(true), "⌘-クリックで開く")
  assert_eq(link_hint(false), "Ctrl+クリックで開く")
}

///|
test "grid_cursor: 開くキーを押してリンクに載せたときだけ指。境とフィルハンドルが勝つ" {
  let cases : Array[(@core.Axis?, Bool, Bool, Bool, String)] = [
    (None, false, true, true, "pointer"),
    (None, false, true, false, ""),
    (None, false, false, true, ""),
    (None, false, false, false, ""),
    (None, true, true, true, "crosshair"),
    (Some(Cols), false, true, true, "col-resize"),
    (Some(Rows), false, true, true, "row-resize"),
  ]
  for c in cases {
    assert_eq(
      grid_cursor(c.0, on_fill=c.1, link_held=c.2, over_link=c.3),
      c.4,
      msg=@debug.to_string(c),
    )
  }
}
