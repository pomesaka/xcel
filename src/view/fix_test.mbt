///|
/// xcel fix の直しの並びのテスト。設計表は test-designer が仕様から作った。

///|
/// 直し 1 件を `規則 番地 中身` の短い文にする。
fn fixed_brief(plan : @view.FixPlan) -> Array[String] {
  plan.edits.map(e => {
    let rules = e.0.map(r => r.spec().name).join(",")
    guard @view.Fixed::of_edit(e.0, e.1).to_json() is Object(o) else {
      return "?"
    }
    o.remove("rules")
    o.remove("sheet")
    o.remove("at")
    let at = e.1.target().1.to_a1()
    let style = match e.1 {
      Value(write~, ..) =>
        match write.style {
          Some(Typed(Code(c))) => " style=" + c
          Some(Typed(Builtin(n))) => " style=\{n}"
          _ => ""
        }
      _ => ""
    }
    "\{rules} \{at} \{Json::object(o).stringify()}\{style}"
  })
}

///|
fn fix_of(
  wb : @core.Workbook,
  rules : Array[@view.CheckRule],
  sheet? : String,
  range? : String,
  links~ : Array[(@core.Range, String)] = [],
) -> @view.FixPlan {
  @view.fix_edits(
    hyperlinks=_ => links,
    wb,
    rules,
    sheet?,
    range?=range.map(r => @core.Range::parse(r).unwrap()),
  ).unwrap()
}

///|
test "number-as-text と padding-spaces: 打ち直したのと同じ値にし、前後の空白を除く" {
  let cases : Array[(String, Array[@view.CheckRule], String, Array[String])] = [
    (
      "桁区切り",
      [NumberAsText],
      "1,234",
      [
        "number-as-text A2 {\"before\":{\"value\":\"1,234\"},\"after\":{\"value\":1234}} style=3",
      ],
    ),
    (
      "百分率は 0.3 と百分率の形式",
      [NumberAsText],
      "30%",
      [
        "number-as-text A2 {\"before\":{\"value\":\"30%\"},\"after\":{\"value\":0.3}} style=9",
      ],
    ),
    (
      "通貨",
      [NumberAsText],
      "$1,234",
      [
        "number-as-text A2 {\"before\":{\"value\":\"$1,234\"},\"after\":{\"value\":1234}} style=\"$\"#,##0",
      ],
    ),
    (
      "空白付きの数は 2 つの規則で 1 回の書き込み",
      [NumberAsText, PaddingSpaces],
      " 12 ",
      [
        "number-as-text,padding-spaces A2 {\"before\":{\"value\":\" 12 \"},\"after\":{\"value\":12}}",
      ],
    ),
    (
      "padding-spaces だけなら、数に読めても文字のまま空白だけ除く",
      [PaddingSpaces],
      " 12 ",
      [
        "padding-spaces A2 {\"before\":{\"value\":\" 12 \"},\"after\":{\"value\":\"12\"}}",
      ],
    ),
    (
      "全角の空白、中ほどの空白は残す",
      [PaddingSpaces],
      "\u{3000}売 上 ",
      [
        "padding-spaces A2 {\"before\":{\"value\":\"\u{3000}売 上 \"},\"after\":{\"value\":\"売 上\"}}",
      ],
    ),
    (
      "check が当てない先頭の 0 は直さない",
      [NumberAsText],
      "007",
      [],
    ),
  ]
  for c in cases {
    let wb = one_sheet([sc("A1", "金額"), sc("A2", c.2)])
    let got = fixed_brief(fix_of(wb, c.1))
    assert_eq(got, c.3, msg=c.0)
  }
}

///|
test "number-as-text: check の samples の 5 件で切らず、全部直す" {
  let cells = [sc("A1", "金額")]
  for i in 2..<=8 {
    cells.push(sc("A\{i}", "\{i}"))
  }
  let wb = one_sheet(cells)
  assert_eq(fix_of(wb, [NumberAsText]).edits.length(), 7)
}

///|
test "leading-decimal-point と missing-thousands-separator: 表示の形式を組み直す" {
  // (名前, 形式, 値, 規則, 期待)
  let cases : Array[(String, String, Double, @view.CheckRule, Array[String])] = [
    (
      "#.00",
      "#.00",
      0.5,
      LeadingDecimalPoint,
      ["leading-decimal-point A1 {\"num_fmt\":\"0.00\"}"],
    ),
    (
      ".00",
      ".00",
      0.5,
      LeadingDecimalPoint,
      ["leading-decimal-point A1 {\"num_fmt\":\"0.00\"}"],
    ),
    (
      "桁区切りの形式は小数点のすぐ前だけ",
      "#,###.##",
      0.5,
      LeadingDecimalPoint,
      ["leading-decimal-point A1 {\"num_fmt\":\"#,##0.##\"}"],
    ),
    (
      "General の整数",
      "General",
      12345.0,
      MissingThousandsSeparator,
      ["missing-thousands-separator A1 {\"num_fmt\":\"#,##0\"}"],
    ),
    (
      "General の小数は見えている桁",
      "General",
      1234.5,
      MissingThousandsSeparator,
      ["missing-thousands-separator A1 {\"num_fmt\":\"#,##0.0\"}"],
    ),
    (
      "引用符の中の . は変えない",
      "\"x.\"#.00",
      0.5,
      LeadingDecimalPoint,
      ["leading-decimal-point A1 {\"num_fmt\":\"\\\"x.\\\"0.00\"}"],
    ),
    (
      "角括弧の中は変えない",
      "[Red]#.00",
      0.5,
      LeadingDecimalPoint,
      ["leading-decimal-point A1 {\"num_fmt\":\"[Red]0.00\"}"],
    ),
    (
      "節ごとに直す",
      "#.00;-#.00",
      0.5,
      LeadingDecimalPoint,
      ["leading-decimal-point A1 {\"num_fmt\":\"0.00;-0.00\"}"],
    ),
    (
      "0.00 は小数の部分を残す",
      "0.00",
      1234.5,
      MissingThousandsSeparator,
      ["missing-thousands-separator A1 {\"num_fmt\":\"#,##0.00\"}"],
    ),
  ]
  for c in cases {
    let wb = one_sheet([])
    let style = if c.1 == "General" { 0 } else { styled(wb, num_fmt(c.1)) }
    put(wb, "A1", Number(c.2), style)
    assert_eq(fixed_brief(fix_of(wb, [c.3])), c.4, msg=c.0)
  }
}

///|
test "missing-thousands-separator: 組み直せない形式は直さず skipped" {
  let cases : Array[(String, String)] = [
    ("節の分かれた形式", "0;-0"),
    ("文字を含む形式", "0\"円\""),
    ("0 で桁を埋める形式", "000000"),
  ]
  for c in cases {
    let wb = one_sheet([])
    put(wb, "A1", Number(12345.0), styled(wb, num_fmt(c.1)))
    let plan = fix_of(wb, [MissingThousandsSeparator])
    assert_eq(plan.edits, [], msg=c.0)
    assert_eq(
      plan.skipped.map(k => k.to_json().stringify()),
      [
        "{\"rule\":\"missing-thousands-separator\",\"sheet\":\"S\",\"at\":\"A1\",\"why\":\"complex-format\"}",
      ],
      msg=c.0,
    )
  }
}

///|
test "italic-or-underline: 値のあるセルの斜体だけを外す" {
  let italic = { ..@core.FormatPatch::none(), italic: Some(true), }
  let wb = one_sheet([])
  put(wb, "A1", Text("注"), styled(wb, italic))
  put(wb, "B1", Empty, styled(wb, italic))
  assert_eq(fixed_brief(fix_of(wb, [ItalicOrUnderline])), [
    "italic-or-underline A1 {\"italic\":false}",
  ])
}

///|
test "unstyled-link: 下線を付け、書き手が色を選んでいなければ Excel のリンクの色にする" {
  let wb = one_sheet([])
  // 既定のフォントはテーマの色（Excel の新しいブックと同じ）。その色のままのセルも、選んでいない色と見る
  let theme : @core.Color = Theme(1, 0.0)
  wb.styles.fonts[0] = { ..wb.styles.fonts[0], color: Some(theme), }
  let red = styled(wb, {
    ..@core.FormatPatch::none(),
    font_color: Some(SetColor(Rgb(0xFFFF0000))),
  })
  let auto = styled(wb, {
    ..@core.FormatPatch::none(),
    font_color: Some(AutoColor),
    bold: Some(true),
  })
  put(wb, "A1", Text("既定"), 0)
  put(wb, "B1", Text("赤"), red)
  put(wb, "C1", Text("自動"), auto)
  let links = [(@core.Range::parse("A1:C1").unwrap(), "https://example.com")]
  assert_eq(fixed_brief(fix_of(wb, [UnstyledLink], links~)), [
    "unstyled-link A1 {\"underline\":true,\"color\":\"#0563C1\"}", "unstyled-link B1 {\"underline\":true}",
    "unstyled-link C1 {\"underline\":true,\"color\":\"#0563C1\"}",
  ])
  // 部品を渡さなければ直さない
  assert_eq(fixed_brief(fix_of(wb, [UnstyledLink])), [])
}

///|
test "heavy-borders: 太い線は色を残して細い線に、格子は値のあるセルの縦の線を消す" {
  let red = Some(@core.Color::Rgb(0xFFFF0000))
  let wb = one_sheet([])
  let heavy = bordered(wb, {
    ..@core.Border::none(),
    bottom: Some({ style: Medium, color: red, }),
    top: Some({ style: Thin, color: None, }),
  })
  put(wb, "A1", Text("見出し"), heavy)
  let plan = fix_of(wb, [HeavyBorders])
  assert_eq(fixed_brief(plan), [
    "heavy-borders A1 {\"border\":{\"bottom\":\"thin\"}}",
  ])
  guard plan.edits[0].1 is Format(border=Some(b), ..) else { fail("no border") }
  assert_eq(b.bottom, Some(Draw({ style: Thin, color: red, })))
  // 4 辺とも線の 20 セル（5 行 × 4 列）の格子
  let grid_book = one_sheet([])
  let side = Some(@core.BorderSide::{ style: Thin, color: None, })
  let boxed = bordered(grid_book, {
    left: side,
    right: side,
    top: side,
    bottom: side,
  })
  for r in 1..<=5 {
    for c in ["A", "B", "C", "D"] {
      put(grid_book, "\{c}\{r}", Number(1.0), boxed)
    }
  }
  // 表の右の外の E1 は、向かいの左の辺だけを持つ
  put(
    grid_book,
    "E1",
    Empty,
    bordered(grid_book, { ..@core.Border::none(), left: side, }),
  )
  let grid = fixed_brief(fix_of(grid_book, [HeavyBorders]))
  assert_eq(grid.length(), 21)
  assert_true(
    grid.contains("heavy-borders E1 {\"border\":{\"left\":\"erase\"}}"),
    msg=grid.join("\n"),
  )
  assert_eq(
    grid[0],
    "heavy-borders A1 {\"border\":{\"left\":\"erase\",\"right\":\"erase\"}}",
  )
}

///|
test "書式の規則が同じセルに重なれば、1 つの直しにまとめる" {
  let wb = one_sheet([])
  let both = styled(wb, { ..num_fmt("0"), italic: Some(true), })
  put(wb, "A1", Number(12345.0), both)
  assert_eq(
    fixed_brief(fix_of(wb, [MissingThousandsSeparator, ItalicOrUnderline])),
    [
      "missing-thousands-separator,italic-or-underline A1 {\"num_fmt\":\"#,##0\",\"italic\":false}",
    ],
  )
}

///|
test "sheet と range: sheet を省けば全部のシート、range はその中だけ" {
  let wb = draft_book([
    ("S", [sc("A1", " a"), sc("C3", " b")], _ => ()),
    ("T", [sc("A1", " c")], _ => ()),
  ])
  let at = (p : @view.FixPlan) => {
    p.edits.map(e => {
      let (sheet, at) = e.1.target()
      sheet + "!" + at.to_a1()
    })
  }
  assert_eq(at(fix_of(wb, [PaddingSpaces])), ["S!A1", "S!C3", "T!A1"])
  assert_eq(at(fix_of(wb, [PaddingSpaces], sheet="T")), ["T!A1"])
  assert_eq(at(fix_of(wb, [PaddingSpaces], sheet="S", range="B2:D4")), ["S!C3"])
}

///|
test "fix_edits と parse_fix_body: 直せない規則、知らないシート、sheet の無い range を断る" {
  let wb = one_sheet([sc("A1", " a")])
  let errs : Array[(String, Result[@view.FixPlan, String])] = [
    ("空", @view.fix_edits(hyperlinks=_ => [], wb, [])),
    ("propose", @view.fix_edits(hyperlinks=_ => [], wb, [MergedCells])),
    (
      "知らないシート",
      @view.fix_edits(hyperlinks=_ => [], wb, [PaddingSpaces], sheet="X"),
    ),
    (
      "range だけ",
      @view.fix_edits(
        hyperlinks=_ => [],
        wb,
        [PaddingSpaces],
        range=@core.Range::parse("A1").unwrap(),
      ),
    ),
  ]
  for e in errs {
    assert_true(e.1 is Err(_), msg=e.0)
  }
  let bodies : Array[(Json, Bool)] = [
    ({ "rules": ["padding-spaces"], "dry_run": true, "base": 3 }, true),
    ({ "rules": [] }, false),
    ({ "rules": ["omits-adjacent"] }, false),
    ({ "rules": ["nope"] }, false),
    ({ "rules": ["padding-spaces"], "range": "A1" }, false),
    ({ "rules": ["padding-spaces"], "dry_run": 1 }, false),
  ]
  for b in bodies {
    let got = @view.parse_fix_body(b.0)
    assert_eq(got is Ok(_), b.1, msg=b.0.stringify())
    if got is Ok(body) {
      assert_eq(@view.parse_fix_body(body.to_json()), Ok(body))
    }
  }
}

///|
test "number-in-text-column: 当たった数だけを左揃えにし、range の中だけ直す。当たるかは連なりの全体で決める" {
  let wb = one_sheet([])
  let right = styled(wb, {
    ..@core.FormatPatch::none(),
    horizontal: Some(@core.HAlign::Right),
  })
  put(wb, "A1", Text("a"), 0)
  put(wb, "A2", Text("b"), 0)
  put(wb, "A3", Text("c"), 0)
  put(wb, "A4", Number(1.0), 0)
  put(wb, "A5", Number(2.0), right)
  assert_eq(fixed_brief(fix_of(wb, [NumberInTextColumn])), [
    "number-in-text-column A4 {\"horizontal\":\"left\"}",
  ])
  // number-as-text と一緒なら、数に直す文字も左揃えにする（直した後の check に残さない）
  let wb2 = one_sheet([])
  for i, t in ["a", "b", "c", "123"] {
    put(wb2, "D\{i + 1}", Text(t), 0)
  }
  assert_eq(
    fixed_brief(fix_of(wb2, [NumberInTextColumn])),
    [],
    msg="数に読める文字は数に数えるが、文字のままなら揃えない",
  )
  assert_eq(fixed_brief(fix_of(wb2, [NumberAsText, NumberInTextColumn])), [
    "number-as-text D4 {\"before\":{\"value\":\"123\"},\"after\":{\"value\":123}}",
    "number-in-text-column D4 {\"horizontal\":\"left\"}",
  ])
  assert_eq(
    fixed_brief(fix_of(wb, [NumberInTextColumn], sheet="S", range="A4")),
    ["number-in-text-column A4 {\"horizontal\":\"left\"}"],
  )
  assert_eq(
    fixed_brief(fix_of(wb, [NumberInTextColumn], sheet="S", range="A5")),
    [],
  )
  // 見本の 5 件で切らない
  let wb = one_sheet([])
  for i in 1..<=7 {
    put(wb, "B\{i}", Text("t"), 0)
  }
  for i in 8..<=13 {
    put(wb, "B\{i}", Number(i.to_double()), 0)
  }
  assert_eq(fix_of(wb, [NumberInTextColumn]).edits.length(), 6)
  // ほかの書式の規則と同じセルなら 1 つの直し
  let wb = one_sheet([])
  put(wb, "C1", Text("a"), 0)
  put(wb, "C2", Text("b"), 0)
  put(wb, "C3", Number(12345.0), 0)
  assert_eq(
    fixed_brief(fix_of(wb, [MissingThousandsSeparator, NumberInTextColumn])),
    [
      "missing-thousands-separator,number-in-text-column C3 {\"horizontal\":\"left\",\"num_fmt\":\"#,##0\"}",
    ],
  )
}

///|
test "doubled-bottom-border: 上の閉じの線を、1 つ上の行の下の辺にする（無ければ消す）" {
  let side = (s : @core.LineStyle, color : @core.Color?) => {
    Some(@core.BorderSide::{ style: s, color, })
  }
  let red = Some(@core.Color::Rgb(0xFFFF0000))
  let wb = @core.Workbook::new()
  let st = wb.styles
  let style = (b : @core.Border) => {
    st.borders.push(b)
    st.cell_formats.push(
      @core.CellFormat::new(border_id=st.borders.length() - 1),
    )
    st.cell_formats.length() - 1
  }
  let left = { ..@core.Border::none(), left: side(Thin, None), }
  let d = style(left)
  let t = style({ ..left, bottom: side(Thin, red), })
  let l = style({ ..left, bottom: side(Medium, None), })
  let draft = @core.SheetDraft::new("S")
  // A 列は内側に線が無く、B 列は内側が赤い細い線。どちらも 3 行目と 4 行目が閉じの線
  for r, s in [d, d, l, l] {
    draft.set({ row: r, col: 0, }, @core.Cell::new(Text("x"), style=s)).unwrap()
  }
  for r, s in [t, t, l, l] {
    draft.set({ row: r, col: 1, }, @core.Cell::new(Text("x"), style=s)).unwrap()
  }
  wb.add_sheet(draft) |> ignore
  let plan = fix_of(wb, [DoubledBottomBorder])
  assert_eq(plan.skipped.length(), 0)
  assert_eq(fixed_brief(plan), [
    "doubled-bottom-border A3 {\"border\":{\"bottom\":\"erase\"}}", "doubled-bottom-border B3 {\"border\":{\"bottom\":\"thin\"}}",
  ])
  // 返事は線の太さだけを書くが、直しは内側の線の色も写す
  guard plan.edits[1].1 is Format(border=Some(b), ..) else {
    fail("not format")
  }
  assert_eq(b.bottom, Some(Draw({ style: Thin, color: red, })))
}

///|
test "doubled-bottom-border: 3 行続く閉じの線は、最後の行のほかを 1 回の直しで全部消す" {
  let wb = bottom_book(["D", "L", "L", "L"])
  let plan = fix_of(wb, [DoubledBottomBorder])
  assert_eq(plan.skipped.length(), 0)
  assert_eq(fixed_brief(plan), [
    "doubled-bottom-border A2 {\"border\":{\"bottom\":\"erase\"}}", "doubled-bottom-border A3 {\"border\":{\"bottom\":\"erase\"}}",
  ])
}
