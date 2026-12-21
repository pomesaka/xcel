///|
/// フォント 2 つ（1 は太字）、塗り 3 つ（2 は赤）、numFmts に 164 の `0.0`、書式 3 つ（2 は中央の揃えで太字）の表。
fn table() -> @core.StyleTable {
  let st = @core.StyleTable::new()
  st.fonts.push({ ..@core.Font::default(), bold: true, })
  st.fills.push(Solid(Rgb(0xFFFF0000)))
  st.set_num_fmt(164, "0.0")
  st.cell_formats.push(@core.CellFormat::new(fill_id=2))
  st.cell_formats.push(@core.CellFormat::new(font_id=1, horizontal=Center))
  st
}

///|
test "num_fmt_id_of: 番号は表にあるものだけ、文字は組み込みか numFmts の同じ文字、無ければ 164 から足す" {
  let st = table()
  // (指定, 期待する番号。None は Err)
  let cases : Array[(@core.NumFmtSpec, Int32?)] = [
    (Builtin(14), Some(14)),
    (Builtin(49), Some(49)),
    (Builtin(164), Some(164)),
    (Builtin(165), None),
    (Builtin(9999), None),
    (Code("h:mm"), Some(20)),
    (Code("0.0"), Some(164)),
    // 言語で文字の変わる 14 の文字は組み込みにせず足す
    (Code("m/d/yyyy"), Some(165)),
    (Code("\"$\"#,##0"), Some(166)),
    // 同じ文字は 1 つだけ足す
    (Code("\"$\"#,##0"), Some(166)),
    (Code("[Red"), None),
  ]
  for i, c in cases {
    let (spec, want) = c
    assert_eq(st.num_fmt_id_of(spec).to_option(), want, msg="#\{i}")
  }
  assert_eq(st.num_fmt_code(166), Some("\"$\"#,##0"))
  // 断った文字は足さない
  assert_eq(st.num_fmt_code(167), None)
}

///|
fn patch(
  num_fmt? : String,
  bold? : Bool,
  italic? : Bool,
  fill? : @core.FillPatch,
  horizontal? : @core.HAlign,
  vertical? : @core.VAlign,
  wrap? : Bool,
  font_color? : @core.FontColorPatch,
  underline? : Bool,
) -> @core.FormatPatch {
  {
    num_fmt: num_fmt.map(c => @core.NumFmtSpec::Code(c)),
    bold,
    italic,
    fill,
    horizontal,
    vertical,
    wrap,
    font_color,
    underline,
  }
}

///|
test "with_format: 書いた項目だけを替えた書式の番号" {
  // (名前, 元, 指定, 期待する番号, 期待する書式)
  let cases : Array[(String, Int32, @core.FormatPatch, Int32, @core.CellFormat)] = [
    ("何も書かない", 1, patch(), 1, @core.CellFormat::new(fill_id=2)),
    (
      "もう太字",
      2,
      patch(bold=true),
      2,
      @core.CellFormat::new(font_id=1, horizontal=Center),
    ),
    (
      "同じ揃え",
      2,
      patch(horizontal=Center),
      2,
      @core.CellFormat::new(font_id=1, horizontal=Center),
    ),
    (
      "縦の揃えだけを替え、ほかの項目は元のまま",
      2,
      patch(vertical=Top),
      3,
      @core.CellFormat::new(font_id=1, horizontal=Center, vertical=Top),
    ),
    (
      "同じ縦の揃え（既定の下）",
      2,
      patch(vertical=Bottom),
      2,
      @core.CellFormat::new(font_id=1, horizontal=Center),
    ),
    (
      "組み込みの表示の形式",
      0,
      patch(num_fmt="0.00"),
      3,
      @core.CellFormat::new(num_fmt_id=2),
    ),
    (
      "numFmts にある表示の形式",
      0,
      patch(num_fmt="0.0"),
      3,
      @core.CellFormat::new(num_fmt_id=164),
    ),
    (
      "無い表示の形式は 164 の次",
      0,
      patch(num_fmt="0.000"),
      3,
      @core.CellFormat::new(num_fmt_id=165),
    ),
    (
      "ロケールで変わる組み込み（14）の文字は numFmts に足す",
      0,
      patch(num_fmt="m/d/yyyy"),
      3,
      @core.CellFormat::new(num_fmt_id=165),
    ),
    (
      "表にある塗り",
      0,
      patch(fill=SolidFill(Rgb(0xFFFF0000))),
      3,
      @core.CellFormat::new(fill_id=2),
    ),
    (
      "無い塗りは足す",
      0,
      patch(fill=SolidFill(Rgb(0xFF00FF00))),
      3,
      @core.CellFormat::new(fill_id=3),
    ),
    // 結果が 0 番と同じでも、元（1）の xf の、モデルが持たない項目を残すため 0 番は使わない
    ("塗りを外す", 1, patch(fill=ClearFill), 3, @core.CellFormat::new()),
    (
      "太字を外す",
      2,
      patch(bold=false),
      3,
      @core.CellFormat::new(font_id=2, horizontal=Center),
    ),
    (
      "斜体を付ける",
      0,
      patch(italic=true),
      3,
      @core.CellFormat::new(font_id=2),
    ),
    (
      "斜体の無いフォントの斜体を外す",
      2,
      patch(italic=false),
      2,
      @core.CellFormat::new(font_id=1, horizontal=Center),
    ),
    (
      "表に無い番号は 0 番を元にする",
      99,
      patch(horizontal=Right),
      3,
      @core.CellFormat::new(horizontal=Right),
    ),
    ("負の番号", -1, patch(), 0, @core.CellFormat::new()),
  ]
  for c in cases {
    let st = table()
    let got = st.with_format(c.1, c.2).unwrap().value
    assert_eq(got, c.3, msg=c.0)
    assert_eq(st.cell_formats[got], c.4, msg=c.0)
  }
}

///|
test "with_format: 同じ元と結果は番号を使い回し、元は開いたときの書式までたどる" {
  let st = table()
  let a = st.with_format(0, patch(bold=true)).unwrap().value
  assert_eq(st.with_format(0, patch(bold=true)).unwrap().value, a)
  assert_eq(st.derived_from(a), Some(0))
  // 足した書式に塗りを足すと、元は足した書式でなく 0
  let b = st.with_format(a, patch(fill=SolidFill(Rgb(0xFFFF0000)))).unwrap().value
  assert_eq(st.derived_from(b), Some(0))
  assert_eq(
    st.cell_formats[b],
    @core.CellFormat::new(font_id=a_font(st, a), fill_id=2),
  )
  // 元へ戻す指定は、元の番号
  assert_eq(st.with_format(a, patch(bold=false)).unwrap().value, 0)
  assert_eq(st.derived_from(0), None)
  // 同じフォントを使う別の書式に太字を当てても、フォントは 1 つだけ足す
  let fonts = st.fonts.length()
  let c = st.with_format(1, patch(bold=true)).unwrap().value
  assert_eq(st.fonts.length(), fonts)
  assert_eq(st.cell_formats[c].font_id, a_font(st, a))
  assert_eq(st.font_derived_from(a_font(st, a)), Some(0))
  // 太字を外すと、元のフォントに戻る
  assert_eq(st.with_format(c, patch(bold=false)).unwrap().value, 1)
  // 同じ無い表示の形式を別の元に当てても、同じ番号
  let d = st.with_format(1, patch(num_fmt="0.000")).unwrap().value
  let e = st.with_format(2, patch(num_fmt="0.000")).unwrap().value
  assert_eq(st.cell_formats[d].num_fmt_id, st.cell_formats[e].num_fmt_id)
}

///|
test "resolve_patch: 読めない表示の形式は断って何も足さず、通った変え方は何度当てても同じ番号" {
  let st = table()
  let fonts = st.fonts.length()
  let formats = st.cell_formats.length()
  assert_true(st.resolve_patch(patch(num_fmt="[Red", bold=true)) is Err(_))
  assert_eq(st.num_fmt_code(165), None)
  assert_eq((st.fonts.length(), st.cell_formats.length()), (fonts, formats))
  // 1 回だけ確かめ、セルごとに当てる。表示の形式の番号は確かめたときに決まる
  let p = st.resolve_patch(patch(num_fmt="0.000", bold=true)).unwrap()
  assert_eq(st.num_fmt_code(165), Some("0.000"))
  let a = st.with_checked(0, p).value
  assert_eq(st.with_checked(0, p).value, a)
  assert_eq(st.cell_formats[a].num_fmt_id, 165)
  assert_eq(st.fonts[st.cell_formats[a].font_id].bold, true)
}

///|
test "with_num_fmt: 足した書式に当てても、太字と塗りを残し、元は開いたときの書式" {
  let st = table()
  let a = st
    .with_format(0, patch(bold=true, fill=SolidFill(Rgb(0xFFFF0000))))
    .unwrap().value
  let b = st.with_num_fmt(a, 14).value
  assert_eq(st.cell_formats[b], { ..st.cell_formats[a], num_fmt_id: 14, })
  assert_eq(st.derived_from(b), Some(0))
  // 表に無い番号は 0 番として扱う
  assert_eq(
    st.cell_formats[st.with_num_fmt(99, 22).value],
    @core.CellFormat::new(num_fmt_id=22),
  )
}

///|
fn a_font(st : @core.StyleTable, style : Int32) -> Int32 {
  st.cell_formats[style].font_id
}

///|
test "with_format: 読めない表示の形式は Err で、何も足さない" {
  let st = table()
  let n = st.cell_formats.length()
  assert_true(st.with_format(0, patch(num_fmt="[Red")) is Err(_))
  assert_eq(st.cell_formats.length(), n)
  assert_eq(st.custom_num_fmts(), [(164, "0.0")])
}

///|
test "with_format: 同じ指定を 2 回当てても 1 回と同じ番号で、書かない項目は元のまま" {
  let rand = @random.Rand::chacha8()
  let fmts = ["0.000", "0.00", "0.0", "yyyy/mm/dd"]
  let aligns : Array[@core.HAlign] = [General, Left, Center, Right]
  let valigns : Array[@core.VAlign] = [
    Top,
    Center,
    Bottom,
    Justify,
    Distributed,
  ]
  let st = table()
  for step = 0; step < 300; step = step + 1 {
    let p = patch(
      num_fmt?=if rand.int(limit=2) == 0 {
        None
      } else {
        Some(fmts[rand.int(limit=fmts.length())])
      },
      bold?=if rand.int(limit=2) == 0 {
        None
      } else {
        Some(rand.int(limit=2) == 0)
      },
      fill?=match rand.int(limit=3) {
        0 => None
        1 => Some(ClearFill)
        _ => Some(SolidFill(Rgb(0xFF000000 | rand.uint(limit=4))))
      },
      horizontal?=if rand.int(limit=2) == 0 {
        None
      } else {
        Some(aligns[rand.int(limit=aligns.length())])
      },
      vertical?=if rand.int(limit=2) == 0 {
        None
      } else {
        Some(valigns[rand.int(limit=valigns.length())])
      },
    )
    let base = rand.int(limit=st.cell_formats.length())
    let before = st.cell_formats[base]
    let once = st.with_format(base, p).unwrap().value
    assert_eq(st.with_format(once, p).unwrap().value, once, msg="step \{step}")
    let f = st.cell_formats[once]
    assert_eq(
      st.num_fmt_code(f.num_fmt_id),
      match p.num_fmt {
        Some(spec) => st.num_fmt_spec_code(spec)
        None => st.num_fmt_code(before.num_fmt_id)
      },
      msg="step \{step}",
    )
    assert_eq(
      st.fonts[f.font_id].bold,
      p.bold.unwrap_or(st.fonts[before.font_id].bold),
      msg="step \{step}",
    )
    assert_eq(
      st.fills[f.fill_id],
      p.fill.map(f => f.to_fill()).unwrap_or(st.fills[before.fill_id]),
      msg="step \{step}",
    )
    assert_eq(
      f.horizontal,
      p.horizontal.unwrap_or(before.horizontal),
      msg="step \{step}",
    )
    assert_eq(
      f.vertical,
      p.vertical.unwrap_or(before.vertical),
      msg="step \{step}",
    )
    // 足した書式の元は、いつも初めからあった書式（0〜2）
    if st.derived_from(once) is Some(b) {
      assert_true(b <= 2, msg="step \{step}")
    }
  }
}

///|
test "Sheet::set_style: 書式だけを替え、値と式は変えない" {
  let at = (a1 : String) => @core.CellRef::parse(a1).unwrap()
  // (名前, 元のセル, 書式, 期待するセル)
  let cases : Array[(String, @core.Cell?, Int32, @core.Cell?)] = [
    (
      "値のセル",
      Some(@core.Cell::new(Number(1.0))),
      3,
      Some(@core.Cell::new(Number(1.0), style=3)),
    ),
    (
      "式のセルを 0 に",
      Some(
        @core.Cell::new(
          Number(2.0),
          formula=@core.Formula::normal("A1*2"),
          style=3,
        ),
      ),
      0,
      Some(@core.Cell::new(Number(2.0), formula=@core.Formula::normal("A1*2"))),
    ),
    ("無いセル", None, 3, Some(@core.Cell::new(Empty, style=3))),
    (
      "書式だけのセルを 0 に",
      Some(@core.Cell::new(Empty, style=3)),
      0,
      None,
    ),
  ]
  for c in cases {
    let s = @core.SheetDraft::new("S")
    if c.1 is Some(cell) {
      s.set(at("B2"), cell).unwrap()
    }
    s.sheet().set_style(at("B2"), style_id(c.2)).unwrap()
    assert_eq(s.sheet().get(at("B2")), c.3, msg=c.0)
  }
}

///|
test "set_locale: 組み込みの番号の表示が地域で変わり、numFmts に書かれた番号は地域に依らない" {
  let st = @core.StyleTable::new()
  st.cell_formats.push(@core.CellFormat::new(num_fmt_id=14)) // 1
  st.cell_formats.push(@core.CellFormat::new(num_fmt_id=31)) // 2
  st.cell_formats.push(@core.CellFormat::new(num_fmt_id=22)) // 3
  st.cell_formats.push(@core.CellFormat::new(num_fmt_id=27)) // 4
  let shown = fn(style : Int32) -> String {
    match st.num_fmt_of(style) {
      Ok(f) => f.format(Number(46027.0), locale=st.locale()).text
      Err(Unsupported(_)) => "Unsupported"
      Err(Invalid(_)) => "Invalid"
    }
  }
  // (地域, 書式の番号, 表示)。地域を変えると、前に読んだ書式を使い回さない
  let cases : Array[(String, Int32, String)] = [
    ("en", 1, "1/5/2026"),
    ("en", 2, "Unsupported"),
    ("ja", 1, "2026/1/5"),
    ("ja", 2, "2026年1月5日"),
    ("ja", 4, "R8.1.5"),
    ("en", 1, "1/5/2026"),
  ]
  for c in cases {
    st.set_locale(@core.Locale::from_lang(c.0))
    assert_eq((c.0, c.1, shown(c.1)), c)
  }
  // ブックが番号 22 に書式を書いていれば、地域でなくそれを使う
  st.set_num_fmt(22, "d-mmm")
  st.set_locale(@core.Locale::ja_jp())
  assert_eq(shown(3), "5-Jan")
}

///|
test "num_fmt_id_of: 番号の指定は地域に依らず、東アジアの番号は numFmts に無ければ断る" {
  // (地域, 番号, 通るか)
  let cases : Array[(String, Int32, Bool)] = [
    ("en", 14, true),
    ("ja", 14, true),
    ("en", 31, false),
    ("ja", 31, false),
    ("ja", 27, false),
  ]
  for c in cases {
    let st = @core.StyleTable::new()
    st.set_locale(@core.Locale::from_lang(c.0))
    assert_eq((c.0, c.1, st.num_fmt_id_of(Builtin(c.1)) is Ok(_)), c)
  }
  // numFmts に書かれた東アジアの番号は通す
  let st = @core.StyleTable::new()
  st.set_num_fmt(31, "yyyy\"年\"m\"月\"d\"日\"")
  assert_eq(st.num_fmt_id_of(Builtin(31)), Ok(31))
}

///|
test "StyleTable: checked は表にある番号だけを受け、is_general と wraps は表に無い番号を標準で折り返し無しと見る" {
  let st = @core.StyleTable::new()
  st.cell_formats.push(@core.CellFormat::new(num_fmt_id=14, wrap=true))
  let n = st.cell_formats.length()
  // (番号, checked で受けるか, is_general, wraps)
  let cases : Array[(Int32, Bool, Bool, Bool)] = [
    (0, true, st.cell_formats[0].num_fmt_id == 0, st.cell_formats[0].wrap),
    (n - 1, true, false, true),
    (n, false, true, false),
    (-1, false, true, false),
  ]
  for c in cases {
    assert_eq(
      (st.checked(c.0).map(id => id.value), st.is_general(c.0), st.wraps(c.0)),
      (if c.1 { Some(c.0) } else { None }, c.2, c.3),
      msg="\{c.0}",
    )
  }
}

///|
/// テストが書式の番号 n を StyleId で渡すための値。n までの書式を持つ表で確かめる（StyleId は表を通さないと作れない）。
fn style_id(n : Int32) -> @core.StyleId {
  let st = @core.StyleTable::new()
  while st.cell_formats.length() <= n {
    st.cell_formats.push(@core.CellFormat::new())
  }
  st.checked(n).unwrap()
}

///|
test "with_format: 斜体と太字は、元のフォントのほかの項目を残して替える" {
  // (名前, 元の書式, 指定, 期待するフォント)
  let cases : Array[(String, Int32, @core.FormatPatch, @core.Font)] = [
    (
      "太字のまま斜体を付ける",
      2,
      patch(italic=true),
      { ..@core.Font::default(), bold: true, italic: true, },
    ),
    (
      "斜体を付けて太字を外す",
      2,
      patch(bold=false, italic=true),
      { ..@core.Font::default(), italic: true, },
    ),
  ]
  for c in cases {
    let st = table()
    let got = st.with_format(c.1, c.2).unwrap().value
    assert_eq(st.fonts[st.cell_formats[got].font_id], c.3, msg=c.0)
  }
  // 付けて外すと、元と同じフォントの中身に戻る
  let st = table()
  let on = st.with_format(0, patch(italic=true)).unwrap().value
  let fonts = st.fonts.length()
  let off = st.with_format(on, patch(italic=false)).unwrap().value
  assert_eq(st.cell_formats[off].font_id, 0)
  assert_eq(st.fonts.length(), fonts)
}

///|
test "with_format: 文字の色と下線は、元のフォントのほかの項目を残して替え、下線の種類を保つ" {
  let blue : @core.Color = Rgb(0x0563C1)
  // (名前, 元のフォント, 指定, 期待するフォント)
  let cases : Array[(String, @core.Font, @core.FormatPatch, @core.Font)] = [
    (
      "太字に色を付ける",
      { ..@core.Font::default(), bold: true, },
      patch(font_color=SetColor(blue)),
      { ..@core.Font::default(), bold: true, color: Some(blue), },
    ),
    (
      "none は色を外して自動の色にする",
      { ..@core.Font::default(), color: Some(Theme(1, 0.0)), },
      patch(font_color=AutoColor),
      @core.Font::default(),
    ),
    (
      "下線の無いフォントには一本線",
      @core.Font::default(),
      patch(underline=true),
      { ..@core.Font::default(), underline: Some(Single), },
    ),
    (
      "二重線のフォントに付けても二重線のまま",
      { ..@core.Font::default(), underline: Some(Double), },
      patch(underline=true, font_color=SetColor(blue)),
      { ..@core.Font::default(), underline: Some(Double), color: Some(blue), },
    ),
    (
      "会計の下線も外す",
      { ..@core.Font::default(), underline: Some(DoubleAccounting), },
      patch(underline=false),
      @core.Font::default(),
    ),
  ]
  for c in cases {
    let st = @core.StyleTable::new()
    st.fonts.push(c.1)
    st.cell_formats.push(@core.CellFormat::new(font_id=1))
    let got = st.with_format(1, c.2).unwrap().value
    assert_eq(st.fonts[st.cell_formats[got].font_id], c.3, msg=c.0)
  }
}

///|
test "with_format: 下線と色が変わらない指定は、フォントも書式も足さない" {
  let st = @core.StyleTable::new()
  st.fonts.push({ ..@core.Font::default(), underline: Some(Double), })
  st.cell_formats.push(@core.CellFormat::new(font_id=1))
  let fonts = st.fonts.length()
  let got = st.with_format(1, patch(underline=true)).unwrap().value
  assert_eq(got, 1)
  assert_eq(st.fonts.length(), fonts)
  // 付けて外すと、元のフォントに戻る
  let on = st.with_format(0, patch(underline=true)).unwrap().value
  let off = st.with_format(on, patch(underline=false)).unwrap().value
  assert_eq(st.cell_formats[off].font_id, 0)
}
