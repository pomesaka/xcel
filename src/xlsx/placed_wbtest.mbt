///|
fn mk(row : Int32, row_off : Int64) -> Mark {
  { row, row_off, col: 3, col_off: 0L, }
}

///|
test "twoCellAnchor の点を行の挿入と削除で動かし、図の下を全部消す削除と端を越える挿入は断る" {
  let two = TwoCell(from=mk(2, 0L), to=mk(5, 10L))
  let flush = TwoCell(from=mk(2, 0L), to=mk(5, 0L))
  // (アンカー, 編集, 結果。Err は断る)
  let cases : Array[(Anchor, @core.LineEdit, Anchor?)] = [
    (
      two,
      Insert(axis=Rows, at=0, count=2, across=Whole),
      Some(TwoCell(from=mk(4, 0L), to=mk(7, 10L))),
    ),
    (
      two,
      Insert(axis=Rows, at=2, count=1, across=Whole),
      Some(TwoCell(from=mk(3, 0L), to=mk(6, 10L))),
    ),
    (
      two,
      Insert(axis=Rows, at=4, count=1, across=Whole),
      Some(TwoCell(from=mk(2, 0L), to=mk(6, 10L))),
    ),
    (
      two,
      Insert(axis=Rows, at=5, count=1, across=Whole),
      Some(TwoCell(from=mk(2, 0L), to=mk(6, 10L))),
    ),
    // to が行の頭（ずれ 0）なら、その行への挿入で伸びない
    (flush, Insert(axis=Rows, at=5, count=1, across=Whole), Some(flush)),
    (two, Insert(axis=Rows, at=6, count=1, across=Whole), Some(two)),
    (
      two,
      Delete(axis=Rows, at=0, count=1, across=Whole),
      Some(TwoCell(from=mk(1, 0L), to=mk(4, 10L))),
    ),
    (
      TwoCell(from=mk(2, 7L), to=mk(5, 10L)),
      Delete(axis=Rows, at=2, count=1, across=Whole),
      Some(TwoCell(from=mk(2, 0L), to=mk(4, 10L))),
    ),
    (
      two,
      Delete(axis=Rows, at=5, count=1, across=Whole),
      Some(TwoCell(from=mk(2, 0L), to=mk(5, 0L))),
    ),
    (
      two,
      Delete(axis=Rows, at=3, count=2, across=Whole),
      Some(TwoCell(from=mk(2, 0L), to=mk(3, 10L))),
    ),
    (two, Delete(axis=Rows, at=2, count=4, across=Whole), None),
    (flush, Delete(axis=Rows, at=2, count=3, across=Whole), None),
    (
      flush,
      Delete(axis=Rows, at=2, count=2, across=Whole),
      Some(TwoCell(from=mk(2, 0L), to=mk(3, 0L))),
    ),
    // シートの端を越える
    (
      TwoCell(from=mk(2, 0L), to=mk(@core.MAX_ROWS - 1, 5L)),
      Insert(axis=Rows, at=0, count=1, across=Whole),
      None,
    ),
    (
      TwoCell(from=mk(2, 0L), to=mk(@core.MAX_ROWS - 2, 5L)),
      Insert(axis=Rows, at=0, count=1, across=Whole),
      Some(TwoCell(from=mk(3, 0L), to=mk(@core.MAX_ROWS - 1, 5L))),
    ),
    // 列の編集は列の座標で同じ決まり（図は列 3 から列 6）
    (
      TwoCell(from=mk(2, 0L), to={ ..mk(5, 10L), col: 6, }),
      Insert(axis=Cols, at=3, count=2, across=Whole),
      Some(TwoCell(from={ ..mk(2, 0L), col: 5, }, to={ ..mk(5, 10L), col: 8, })),
    ),
    // oneCell は from の差だけ動き、大きさを保つ
    (
      OneCell(from=mk(2, 0L), to=Some(mk(5, 10L))),
      Insert(axis=Rows, at=4, count=1, across=Whole),
      Some(OneCell(from=mk(2, 0L), to=Some(mk(5, 10L)))),
    ),
    (
      OneCell(from=mk(2, 3L), to=Some(mk(5, 10L))),
      Delete(axis=Rows, at=1, count=2, across=Whole),
      Some(OneCell(from=mk(1, 0L), to=Some(mk(4, 10L)))),
    ),
    (
      OneCell(from=mk(2, 0L), to=None),
      Insert(axis=Rows, at=0, count=1, across=Whole),
      Some(OneCell(from=mk(3, 0L), to=None)),
    ),
    (Absolute, Insert(axis=Rows, at=0, count=1, across=Whole), Some(Absolute)),
  ]
  for i, c in cases {
    let got = match c.0.after([c.1][:]) {
      Ok(a) => Some(a)
      Err(_) => None
    }
    assert_true(got == c.2, msg="case \{i}")
  }
}

///|
test "VML の x:Anchor は、セルが動いた差だけずらし、0 で止まるときも大きさを保つ" {
  // (元, 行の差, 列の差, 結果)
  let cases : Array[(String, Int32, Int32, String)] = [
    ("3, 15, 1, 10, 5, 15, 5, 4", 2, 0, "3, 15, 3, 10, 5, 15, 7, 4"),
    ("3, 15, 1, 10, 5, 15, 5, 4", -1, 0, "3, 15, 0, 10, 5, 15, 4, 4"),
    ("3, 15, 1, 10, 5, 15, 5, 4", -3, 0, "3, 15, 0, 10, 5, 15, 4, 4"),
    ("3, 15, 1, 10, 5, 15, 5, 4", 0, 1, "4, 15, 1, 10, 6, 15, 5, 4"),
    ("\n 3, 15, 1, 10, 5, 15, 5, 4", 0, -5, "0, 15, 1, 10, 2, 15, 5, 4"),
  ]
  for c in cases {
    assert_eq(vml_anchor("v", c.0, c.1, c.2), c.3, msg=c.0)
  }
}

///|
test "表の範囲は、中への行の挿入で伸び、見出しと集計の行とデータの全部を消す削除と、表の中の列の編集を断る" {
  let t : TablePlace = {
    part: "t",
    range: @core.Range::parse("B2:D6").unwrap(),
    header: 1,
    totals: 1,
    formulas: [],
  }
  let no_header = { ..t, header: 0, totals: 0, }
  // (表, 編集, 結果。None は断る)
  let cases : Array[(TablePlace, @core.LineEdit, String?)] = [
    (t, Insert(axis=Rows, at=1, count=1, across=Whole), Some("B3:D7")),
    (t, Insert(axis=Rows, at=3, count=1, across=Whole), Some("B2:D7")),
    // 集計の行への挿入は伸びる
    (t, Insert(axis=Rows, at=5, count=1, across=Whole), Some("B2:D7")),
    (t, Insert(axis=Rows, at=6, count=1, across=Whole), Some("B2:D6")),
    (t, Delete(axis=Rows, at=2, count=1, across=Whole), Some("B2:D5")),
    (t, Delete(axis=Rows, at=0, count=1, across=Whole), Some("B1:D5")),
    (t, Delete(axis=Rows, at=1, count=1, across=Whole), None),
    (t, Delete(axis=Rows, at=5, count=1, across=Whole), None),
    (t, Delete(axis=Rows, at=2, count=3, across=Whole), None),
    (t, Delete(axis=Rows, at=2, count=2, across=Whole), Some("B2:D4")),
    (t, Delete(axis=Rows, at=0, count=10, across=Whole), None),
    (no_header, Delete(axis=Rows, at=1, count=1, across=Whole), Some("B2:D5")),
    (t, Insert(axis=Cols, at=0, count=1, across=Whole), Some("C2:E6")),
    (t, Insert(axis=Cols, at=1, count=1, across=Whole), Some("C2:E6")),
    (t, Insert(axis=Cols, at=2, count=1, across=Whole), None),
    (t, Insert(axis=Cols, at=4, count=1, across=Whole), Some("B2:D6")),
    (t, Delete(axis=Cols, at=0, count=1, across=Whole), Some("A2:C6")),
    (t, Delete(axis=Cols, at=2, count=1, across=Whole), None),
  ]
  for i, c in cases {
    let got = match c.0.after("S", [c.1][:]) {
      Ok(r) => Some(r.to_a1())
      Err(_) => None
    }
    assert_true(got == c.2, msg="case \{i}")
  }
}

///|
test "表の中の範囲は、端が表の境にあれば表の新しい境に合わせ、ほかは範囲と同じにずらす" {
  // 表 A2:B7（見出し 1、集計 1）。データは 3 から 6 行目（0 から数えて 2 から 5）
  let t : TablePlace = {
    part: "t",
    range: @core.Range::parse("A2:B7").unwrap(),
    header: 1,
    totals: 1,
    formulas: [],
  }
  // (中の範囲, 編集, 結果)
  let cases : Array[(String, @core.LineEdit, String)] = [
    // autoFilter（集計の行を除く）は、集計の行の位置への挿入で伸びる
    ("A2:B6", Insert(axis=Rows, at=6, count=1, across=Whole), "A2:B7"),
    // sortState（データの行）は、最初のデータの行への挿入で伸びる
    ("A3:B6", Insert(axis=Rows, at=2, count=2, across=Whole), "A3:B8"),
    ("A3:A6", Delete(axis=Rows, at=3, count=1, across=Whole), "A3:A5"),
    // 境に無い端は範囲と同じにずらす
    ("A4:B5", Insert(axis=Rows, at=0, count=1, across=Whole), "A5:B6"),
    ("A2:B6", Insert(axis=Cols, at=0, count=1, across=Whole), "B2:C6"),
  ]
  for i, c in cases {
    let edits = [c.1]
    let new = t.after("S", edits[:]).unwrap()
    let got = t.inner_after(new, @core.Range::parse(c.0).unwrap(), edits[:])
    assert_eq(got.map(r => r.to_a1()), Some(c.2), msg="case \{i}")
  }
}

///|
test "計算列か集計の式のある表は、最初のデータの行への挿入と、その行の削除を断る" {
  let t : TablePlace = {
    part: "t",
    range: @core.Range::parse("A2:B6").unwrap(),
    header: 1,
    totals: 0,
    formulas: ["A3*2"],
  }
  // (表, 編集, 断るか)
  let cases : Array[(TablePlace, @core.LineEdit, Bool)] = [
    (t, Insert(axis=Rows, at=2, count=1, across=Whole), true),
    (t, Delete(axis=Rows, at=2, count=1, across=Whole), true),
    (t, Insert(axis=Rows, at=3, count=1, across=Whole), false),
    (t, Delete(axis=Rows, at=3, count=1, across=Whole), false),
    (t, Insert(axis=Rows, at=1, count=1, across=Whole), false),
    (
      { ..t, formulas: [], },
      Delete(axis=Rows, at=2, count=1, across=Whole),
      false,
    ),
    // 見出しの無い表は、最初の行への挿入で表が下へ動くだけ
    ({ ..t, header: 0, }, Insert(axis=Rows, at=1, count=1, across=Whole), false),
    ({ ..t, header: 0, }, Delete(axis=Rows, at=1, count=1, across=Whole), true),
  ]
  for i, c in cases {
    assert_eq(c.0.after("S", [c.1][:]) is Err(_), c.2, msg="case \{i}")
  }
}

///|
test "大きさ 0 の twoCellAnchor は、その行への挿入で向きが逆になるので断る" {
  let zero = TwoCell(from=mk(4, 0L), to=mk(4, 0L))
  assert_true(
    zero.after(
      [@core.LineEdit::Insert(axis=Rows, at=4, count=1, across=Whole)][:],
    )
    is Err(_),
  )
  assert_true(
    zero.after(
      [@core.LineEdit::Insert(axis=Rows, at=3, count=1, across=Whole)][:],
    )
    is Ok(_),
  )
}
