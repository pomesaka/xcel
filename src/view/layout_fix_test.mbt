///|
/// 段 C の規則の直しの並び（fix_edits）。設計表は test-designer が仕様から作った。
/// 文字は全角だけで組む（layout_check_test.mbt の zen と laid_book）。

///|
test "column-too-wide の直し: 幅を上限に、収まらなくなる文字だけ折り返し、2 行以上になった行の高さを合わせる" {
  let limit = @view.LayoutLimits::default().max_col_width()
  let wb = laid_book(
    [
      ("A1", Text(zen(40)), plain()),
      ("A2", Text(zen(3)), plain()),
      ("A3", Text(zen(50)), wrap_on()),
      ("A4", Number(1.0), plain()),
    ],
    setup=s => col_width(s, "A", 120.0),
  )
  let plan = fix_of(wb, [ColumnTooWide])
  assert_eq(fixed_brief(plan), [
    "column-too-wide A1 {\"wrap\":true}",
    "column-too-wide A:A {\"before\":120,\"after\":\{limit}}",
    "column-too-wide 1:1 {\"before\":{\"height\":null,\"fit\":false},\"after\":{\"height\":25.5,\"fit\":true}}",
    "column-too-wide 3:3 {\"before\":{\"height\":null,\"fit\":false},\"after\":{\"height\":25.5,\"fit\":true}}",
  ])
}

///|
test "row-height-off、text-clipped、wrap-bottom-aligned の直し" {
  let cases : Array[
    (
      String,
      Array[(String, @core.Value, @core.FormatPatch)],
      (@core.Sheet) -> Unit,
      Array[@view.CheckRule],
      Array[String],
    ),
  ] = [
    (
      "手で決めた高さの 1 行の行は既定の高さへ",
      [("A1", Text(zen(1)), plain())],
      s => row_height(s, 1, Some(Custom(60.0))),
      [RowHeightOff],
      [
        "row-height-off 1:1 {\"before\":{\"height\":60,\"fit\":false},\"after\":{\"height\":null,\"fit\":false}}",
      ],
    ),
    (
      "既定の高さの 3 行の行は中身に合わせた高さへ",
      [("A1", Text(zen(15)), wrap_on())],
      _ => (),
      [RowHeightOff],
      [
        "row-height-off 1:1 {\"before\":{\"height\":null,\"fit\":false},\"after\":{\"height\":36,\"fit\":true}}",
      ],
    ),
    (
      "切れて見えるセルは、文字が収まる幅まで列を広げる（折り返さない）",
      [("B1", Text(zen(6)), plain()), ("C1", Text("x"), plain())],
      _ => (),
      [TextClipped],
      ["text-clipped B:B {\"before\":null,\"after\":10.4296875}"],
    ),
    (
      // 上限（max_col_width）にも書体の違いの余りが入る（全角 30 字の 330 ピクセルに 12 を足した 342 ピクセル）
      "上限まで広げても収まらないセルは、上限まで広げて折り返し、行の高さを合わせる",
      [("B1", Text(zen(40)), plain()), ("C1", Text("x"), plain())],
      _ => (),
      [TextClipped],
      [
        "text-clipped B1 {\"wrap\":true}", "text-clipped B:B {\"before\":null,\"after\":48.14453125}",
        "text-clipped 1:1 {\"before\":{\"height\":null,\"fit\":false},\"after\":{\"height\":25.5,\"fit\":true}}",
      ],
    ),
    (
      "同じ列に切れるセルが 2 つあれば、一番広い文字に合わせる",
      [
        // 広い方を先の行に置く（後の行の幅で上書きしない）
        ("B1", Text(zen(10)), plain()),
        ("C1", Text("x"), plain()),
        ("B2", Text(zen(6)), plain()),
        ("C2", Text("x"), plain()),
      ],
      _ => (),
      [TextClipped],
      ["text-clipped B:B {\"before\":null,\"after\":16.71484375}"],
    ),
    (
      "広げた列に前から折り返すセルがあれば、その行の高さも合わせる",
      [
        ("B1", Text(zen(6)), plain()),
        ("C1", Text("x"), plain()),
        // 既定の幅（置ける幅 59）では 1 行に 5 字で 3 行、広げた幅（66）では 6 字で 2 行
        ("B2", Text(zen(12)), wrap_on()),
      ],
      s => row_height(s, 2, Some(Fitted(36.0))),
      [TextClipped],
      [
        "text-clipped B:B {\"before\":null,\"after\":10.4296875}", "text-clipped 2:2 {\"before\":{\"height\":36,\"fit\":true},\"after\":{\"height\":25.5,\"fit\":true}}",
      ],
    ),
    (
      "今の幅が上限より広い列は狭めない（折り返す）",
      [("B1", Text(zen(40)), plain()), ("C1", Text("x"), plain())],
      s => col_width(s, "B", 60.0),
      [TextClipped],
      [
        "text-clipped B1 {\"wrap\":true}", "text-clipped 1:1 {\"before\":{\"height\":null,\"fit\":false},\"after\":{\"height\":25.5,\"fit\":true}}",
      ],
    ),
    (
      "下揃えのセルだけを上揃えに（折り返すセル自身は変えない）",
      [("A1", Text(zen(15)), wrap_on()), ("B1", Text("x"), plain())],
      _ => (),
      [WrapBottomAligned],
      ["wrap-bottom-aligned B1 {\"vertical\":\"top\"}"],
    ),
    (
      "同じセルと行の直しは 1 件にまとめる",
      [
        ("A1", Text(zen(15)), wrap_on()),
        ("B1", Text(zen(40)), plain()),
        ("C1", Text("x"), plain()),
      ],
      _ => (),
      [RowHeightOff, TextClipped, WrapBottomAligned],
      [
        "text-clipped,wrap-bottom-aligned B1 {\"wrap\":true,\"vertical\":\"top\"}",
        "wrap-bottom-aligned C1 {\"vertical\":\"top\"}", "text-clipped B:B {\"before\":null,\"after\":48.14453125}",
        "row-height-off,text-clipped 1:1 {\"before\":{\"height\":null,\"fit\":false},\"after\":{\"height\":36,\"fit\":true}}",
      ],
    ),
  ]
  for c in cases {
    let wb = laid_book(c.1, setup=c.2)
    assert_eq(fixed_brief(fix_of(wb, c.3)), c.4, msg=c.0)
  }
}

///|
test "段 C の直しの range: 交わる列と行とセルだけ。交わる列は列の全部のセルを直す" {
  let wb = laid_book(
    [
      ("A1", Text(zen(40)), plain()),
      ("A9", Text(zen(40)), plain()),
      ("C1", Text(zen(40)), plain()),
    ],
    setup=s => {
      col_width(s, "A", 120.0)
      col_width(s, "C", 120.0)
      row_height(s, 5, Some(Custom(80.0)))
    },
  )
  put(wb, "B5", Text("x"), 0)
  let at = (p : @view.FixPlan) => p.edits.map(e => e.1.target().1.to_a1())
  assert_eq(at(fix_of(wb, [ColumnTooWide], sheet="S", range="A1:A2")), [
    "A1", "A9", "A:A", "1:1", "9:9",
  ])
  assert_eq(at(fix_of(wb, [RowHeightOff], sheet="S", range="A1:A2")), [])
  assert_eq(at(fix_of(wb, [RowHeightOff], sheet="S", range="A5")), ["5:5"])
}

///|
test "too-many-lines は直さない規則なので断る" {
  let wb = laid_book([("A1", Text(zen(20)), wrap_on())])
  assert_true(@view.fix_edits(hyperlinks=_ => [], wb, [TooManyLines]) is Err(_))
  assert_true(@view.parse_fix_body({ "rules": ["too-many-lines"] }) is Err(_))
}

///|
test "FixBody: 閾値の欄を往復し、不正な値を断る" {
  let body : @view.FixBody = {
    sheet: None,
    rules: [ColumnTooWide],
    range: None,
    dry_run: true,
    base: Some(3),
    limits: {
      ..@view.LayoutLimits::default(),
      max_col_chars: 10,
      height_slack_lines: 0,
    },
  }
  assert_eq(@view.parse_fix_body(body.to_json()), Ok(body))
  let bad : Array[Json] = [
    { "rules": ["column-too-wide"], "max_col_chars": 0 },
    { "rules": ["column-too-wide"], "height_slack": 1.5 },
    { "rules": ["column-too-wide"], "max_lines": 3 },
  ]
  for j in bad {
    assert_true(@view.parse_fix_body(j) is Err(_), msg=j.stringify())
  }
}

///|
test "列を狭めると、その列の上へはみ出していた左の文字が切れるので、同じ直しの text-clipped が左の列を広げる" {
  let wb = laid_book(
    [
      ("A5", Text(zen(40)), plain()),
      ("B1", Text(zen(40)), plain()),
      ("C5", Text("x"), plain()),
    ],
    setup=s => col_width(s, "B", 120.0),
  )
  let edits = (rules : Array[@view.CheckRule]) => {
    fix_of(wb, rules).edits.map(e => {
      e.0.map(r => r.spec().name).join(",") + " " + e.1.target().1.to_a1()
    })
  }
  // 直す前は B 列が広く、A5 の文字は B5 の上で収まるので切れていない
  assert_eq(edits([TextClipped]), [])
  // B を上限へ狭めると A5 が C5 に届いて切れる。A を上限まで広げれば、狭めた B の上で収まるので折り返さない
  assert_eq(edits([ColumnTooWide, TextClipped]), [
    "column-too-wide B1", "text-clipped A:A", "column-too-wide B:B", "column-too-wide 1:1",
  ])
}

///|
test "text-clipped と wrap-bottom-aligned の直しも range の中のセルだけ" {
  let wb = laid_book([
    ("A1", Text(zen(15)), wrap_on()),
    ("B1", Text(zen(40)), plain()),
    ("C1", Text("x"), plain()),
    ("D1", Text(zen(40)), plain()),
    ("E1", Text("y"), plain()),
  ])
  let at = (p : @view.FixPlan) => p.edits.map(e => e.1.target().1.to_a1())
  // 範囲の外の D1 は、広げも折り返しもしない
  assert_eq(at(fix_of(wb, [TextClipped], sheet="S", range="B1")), [
    "B1", "B:B", "1:1",
  ])
  assert_eq(at(fix_of(wb, [WrapBottomAligned], sheet="S", range="C1:E1")), [
    "C1", "D1", "E1",
  ])
}

///|
test "column-too-wide の直しは結合したセルを折り返さず、狭めた後の結合した幅で行の高さを数える" {
  let wb = laid_book(
    [
      ("A1", Text(zen(40)), plain()),
      ("A3", Text(zen(50)), wrap_on()),
      // 結合したセルだけの列は column-too-wide に出ないので、結合でないセルを置く
      ("A5", Text("x"), plain()),
    ],
    setup=s => col_width(s, "A", 120.0),
    hide=d => {
      d.add_merge(@core.Range::parse("A1:B1").unwrap()).unwrap()
      d.add_merge(@core.Range::parse("A3:B3").unwrap()).unwrap()
    },
  )
  // A を上限（342 ピクセル）へ狭めると、A3:B3 は 342+64-5=401 ピクセルで 1 行に 36 字、50 字は 2 行
  assert_eq(fixed_brief(fix_of(wb, [ColumnTooWide])), [
    "column-too-wide A:A {\"before\":120,\"after\":48.14453125}", "column-too-wide 3:3 {\"before\":{\"height\":null,\"fit\":false},\"after\":{\"height\":25.5,\"fit\":true}}",
  ])
}

///|
test "column-too-wide で結合の左上でない列を狭めても、1 行の結合の行は合わせ直し、2 行の結合の行は変えない" {
  let cases : Array[(String, String, Array[String])] = [
    (
      "1 行の結合 A3:B3。B を狭めると 64+342-5=401 ピクセルで 2 行",
      "A3:B3",
      [
        "column-too-wide B:B {\"before\":120,\"after\":48.14453125}", "column-too-wide 3:3 {\"before\":{\"height\":60,\"fit\":false},\"after\":{\"height\":25.5,\"fit\":true}}",
      ],
    ),
    (
      "2 行の結合 A3:B4 の行は変えない",
      "A3:B4",
      ["column-too-wide B:B {\"before\":120,\"after\":48.14453125}"],
    ),
  ]
  for c in cases {
    let merge = c.1
    let wb = laid_book(
      [("A3", Text(zen(50)), wrap_on()), ("B6", Text("x"), plain())],
      // 3 行目は手で 60 に決めておく。合わせ直せば変わるので、合わせ直さないことが分かる
      setup=s => {
        col_width(s, "B", 120.0)
        row_height(s, 3, Some(Custom(60.0)))
      },
      hide=d => d.add_merge(@core.Range::parse(merge).unwrap()).unwrap(),
    )
    assert_eq(fixed_brief(fix_of(wb, [ColumnTooWide])), c.2, msg=c.0)
  }
}
