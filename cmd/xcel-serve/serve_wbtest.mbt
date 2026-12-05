///|
test "parse_args: ブックのパスか --demo を 1 つだけ受ける" {
  let cases : Array[(Array[String], String)] = [
    ([], "err"),
    (["b.xlsx"], "path b.xlsx"),
    (["--demo"], "demo"),
    (["a.xlsx", "b.xlsx"], "err"),
    (["--x"], "err"),
    (["--demo", "a.xlsx"], "err"),
  ]
  for c in cases {
    let got = match parse_args(c.0) {
      Ok(Demo) => "demo"
      Ok(Path(p)) => "path " + p
      Err(_) => "err"
    }
    assert_eq((c.0, got), (c.0, c.1))
  }
}

///|
test "parse_iso_date: yyyy-mm-dd を 1900 年基準のシリアル値に" {
  let cases : Array[(String, Int32?)] = [
    ("2027-02-23", Some(46441)),
    ("1900-03-01", Some(61)),
    ("2027-02-30", None),
    ("2027/02/23", None),
    ("abc", None),
    ("", None),
  ]
  for c in cases {
    assert_eq((c.0, parse_iso_date(c.0)), (c.0, c.1))
  }
}

///|
test "chunk_range: 塊の番号からセルの範囲" {
  let cases : Array[(Int32, Int32, String?)] = [
    (0, 0, Some("A1:AF64")),
    (1, 1, Some("AG65:BL128")),
    (-1, 0, None),
    (0, -1, None),
    (16383, 511, Some("XDY1048513:XFD1048576")), // シートの右下の端の塊
    (16384, 0, None),
    (0, 512, None),
  ]
  for c in cases {
    assert_eq(
      (c.0, c.1, chunk_range(c.0, c.1).map(fn(r) { r.to_a1() })),
      (c.0, c.1, c.2),
    )
  }
}

///|
async test "deliver: 書けなかった接続を外し、例外を外へ出さない" {
  let cases : Array[(Array[Int32], Array[Int32])] = [
    ([1, 2], [1, 2]), // 失敗なし
    ([1, -2], [1]), // 負の番号は書き込みで失敗する
    ([-1, -2], []),
    ([], []),
  ]
  for c in cases {
    let written = []
    let alive = deliver(c.0, fn(x) raise {
      if x < 0 {
        fail("切れた接続")
      }
      written.push(x)
    })
    assert_eq((c.0, alive, written), (c.0, c.1, c.1))
  }
}

///|
test "book_colors: ブックのテーマとパレットを使い、テーマが無ければ Office の既定" {
  let wb = @core.Workbook::new()
  assert_eq(book_colors(wb).theme, office_theme)
  let theme : Array[UInt32] = [0x111111, 0x222222]
  let indexed : Array[UInt32] = [0x333333]
  wb.styles.set_colors({ theme, indexed: Some(indexed), })
  assert_eq(book_colors(wb).theme, theme)
  assert_eq(book_colors(wb).indexed, Some(indexed))
  wb.styles.set_colors({ theme: [], indexed: Some(indexed), })
  assert_eq(book_colors(wb).theme, office_theme)
  assert_eq(book_colors(wb).indexed, Some(indexed))
}
