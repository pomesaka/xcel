///|
test "border_hit: 見出しの境の ±4px で、境の手前の番号を返す" {
  // 列の幅は 64, 64, 0（非表示）, 64, 64。始まりは 0, 64, 128, 128, 192
  let axis = Axis::new([64.0, 64.0, 0.0, 64.0, 64.0])
  let narrow = Axis::new([64.0, 6.0, 64.0])
  let first_hidden = Axis::new([0.0, 64.0])
  // (名前, 軸, 固定, スクロール, 格子の左上からの位置, 期待)
  let cases : Array[(String, Axis, Int32, Double, Double, Int32?)] = [
    ("見出しの左の欄の上", axis, 0, 0.0, 40.0, None),
    ("A の右端", axis, 0, 0.0, 46.0 + 64.0, Some(0)),
    ("A の右端の -4", axis, 0, 0.0, 46.0 + 60.0, Some(0)),
    ("A の右端の +4", axis, 0, 0.0, 46.0 + 68.0, Some(0)),
    ("A の右端の -5", axis, 0, 0.0, 46.0 + 59.0, None),
    ("A の右端の +5", axis, 0, 0.0, 46.0 + 69.0, None),
    (
      "非表示の C と重なる B の右端は B",
      axis,
      0,
      0.0,
      46.0 + 128.0,
      Some(1),
    ),
    (
      "スクロールした分だけずれる",
      axis,
      0,
      64.0,
      46.0 + 64.0,
      Some(1),
    ),
    (
      "固定した A の右端は、スクロールに依らない",
      axis,
      1,
      64.0,
      46.0 + 64.0,
      Some(0),
    ),
    (
      "固定の境のすぐ後ろも、固定した A",
      axis,
      1,
      64.0,
      46.0 + 67.0,
      Some(0),
    ),
    (
      "固定の後ろはスクロールした列の境",
      axis,
      1,
      64.0,
      46.0 + 128.0,
      Some(3),
    ),
    ("固定の後ろの境から遠い", axis, 1, 64.0, 46.0 + 69.0, None),
    (
      "先頭が非表示なら、左の欄の端は掴まない",
      first_hidden,
      0,
      0.0,
      46.0 + 2.0,
      None,
    ),
    (
      "狭い列は近い方の境（左の境に近い）",
      narrow,
      0,
      0.0,
      46.0 + 65.0,
      Some(0),
    ),
    (
      "狭い列は近い方の境（右の境に近い）",
      narrow,
      0,
      0.0,
      46.0 + 69.0,
      Some(1),
    ),
    (
      "狭い列で同じ距離なら、押した列の右の境",
      narrow,
      0,
      0.0,
      46.0 + 67.0,
      Some(1),
    ),
  ]
  for c in cases {
    assert_eq(border_hit(c.1, c.2, 46.0, c.3, c.4), c.5, msg=c.0)
  }
}

///|
test "col_width_of_px と row_height_of_px: 画面の換算に戻すと同じピクセルになり、上限で止まる" {
  for px in 12..<=1790 {
    let p = px.to_double()
    assert_eq(col_px(col_width_of_px(p)), p, msg="列 \{px}")
  }
  for px in 8..<=545 {
    let p = px.to_double()
    assert_eq(row_px(row_height_of_px(p)), p, msg="行 \{px}")
  }
  // (名前, 換算, 期待)
  let cases : Array[(String, Double, Double)] = [
    ("列の上限", col_width_of_px(1790.0), 255.0),
    ("列の上限を超える", col_width_of_px(1791.0), 255.0),
    ("行 20px は 15pt", row_height_of_px(20.0), 15.0),
    ("行の上限の手前", row_height_of_px(545.0), 408.75),
    ("行の上限を超える", row_height_of_px(546.0), 409.0),
  ]
  for c in cases {
    assert_eq(c.1, c.2, msg=c.0)
  }
}

///|
test "Resizing::px_at: 動かした分だけ大きさを変え、最小で止める" {
  let col : Resizing = { axis: Cols, index: 0, origin: 100.0, from_px: 64.0, }
  let row : Resizing = { axis: Rows, index: 0, origin: 100.0, from_px: 20.0, }
  // (名前, 掴んだ境, ポインタの位置, 期待)
  let cases : Array[(String, Resizing, Double, Double)] = [
    ("動かさない", col, 100.0, 64.0),
    ("右へ 30", col, 130.0, 94.0),
    ("左へ大きく動かすと列の最小", col, 0.0, min_line_px(Cols)),
    ("上へ大きく動かすと行の最小", row, 0.0, min_line_px(Rows)),
  ]
  for c in cases {
    assert_eq(c.1.px_at(c.2), c.3, msg=c.0)
  }
}

///|
test "fit_col_width: 一番長い文字に左右の余白を足した幅。文字が無ければ変えない" {
  // (一番長い文字の幅, 期待する列のピクセル。None は送らない)
  let cases : Array[(Double, Double?)] = [
    (0.0, None),
    (198.0, Some(203.0)),
    (197.2, Some(203.0)),
    (3.0, Some(min_line_px(Cols))),
    (5000.0, Some(col_px(255.0))),
  ]
  for c in cases {
    assert_eq(fit_col_width(c.0).map(col_px), c.1, msg="\{c.0}")
  }
}

///|
test "Axis::set_size: 1 つの大きさを変え、後ろの始まりをずらす" {
  let a = Axis::new([64.0, 64.0, 64.0])
  a.set_size(1, 100.0)
  assert_eq(a.starts, [0.0, 64.0, 164.0, 228.0])
  assert_eq(a.size(1), 100.0)
}

///|
test "fit_row_height: 確定した文字に要る行の高さを、今の行より高いときだけ返す" {
  // 1 文字 7 ピクセルの作り物で測る。行は 14 ピクセルずつ、上下に 3 ピクセル
  let measure = (s : String) => s.length().to_double() * 7.0
  // (名前, 文字, 折り返すか, 文字の幅, 今の行の高さ（ピクセル）, 期待（ポイント）)
  let cases : Array[(String, String, Bool, Double, Double, Double?)] = [
    ("改行 1 つで 2 行", "a\nb", true, 100.0, 20.0, Some(25.5)),
    ("改行 2 つで 3 行", "a\nb\nc", true, 100.0, 20.0, Some(36.0)),
    ("折り返さないセル", "a\nb", false, 100.0, 20.0, None),
    ("1 行に収まる", "abc", true, 100.0, 20.0, None),
    ("幅で 2 行に折り返す", "abcdefgh", true, 30.0, 20.0, Some(25.5)),
    ("要る高さと今の高さが同じ", "a\nb", true, 100.0, 34.0, None),
    (
      "今の行の方が高い（手で高くした）",
      "a\nb",
      true,
      100.0,
      60.0,
      None,
    ),
    ("空", "", true, 100.0, 20.0, None),
  ]
  for c in cases {
    assert_eq(fit_row_height(c.1, c.2, c.3, measure, c.4), c.5, msg=c.0)
  }
}

///|
test "fit_text: 文字の値だけを測り、折り返すかを書式か改行で決める" {
  let text = (t : String) => @view.Entry::Value(Text(t))
  // (名前, 値, flags, 書式を足せるか, 結合の中か, 今の高さ, 期待)
  let cases : Array[
    (String, @view.Entry, Int32, Bool, Bool, Double, (String, Bool)?),
  ] = [
    (
      "改行のある文字",
      text("a\nb"),
      0,
      true,
      false,
      20.0,
      Some(("a\nb", true)),
    ),
    (
      "書式を足せないブックの改行は折り返さない",
      text("a\nb"),
      0,
      false,
      false,
      20.0,
      Some(("a\nb", false)),
    ),
    (
      "折り返すセルの改行の無い文字",
      text("long"),
      @view.FLAG_WRAP,
      true,
      false,
      20.0,
      Some(("long", true)),
    ),
    (
      "折り返さないセルの改行の無い文字",
      text("long"),
      0,
      true,
      false,
      20.0,
      Some(("long", false)),
    ),
    (
      "数",
      @view.Entry::Value(Number(1.0)),
      @view.FLAG_WRAP,
      true,
      false,
      20.0,
      None,
    ),
    (
      "式",
      @view.Entry::Formula("A1&\"x\""),
      @view.FLAG_WRAP,
      true,
      false,
      20.0,
      None,
    ),
    ("結合の中", text("a\nb"), 0, true, true, 20.0, None),
    ("隠した行", text("a\nb"), 0, true, false, 0.0, None),
  ]
  for c in cases {
    assert_eq(fit_text(c.1, c.2, c.3, c.4, c.5), c.6, msg=c.0)
  }
}
