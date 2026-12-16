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
      "切れて見えるセルは折り返し、行の高さを合わせる",
      [("B1", Text(zen(6)), plain()), ("C1", Text("x"), plain())],
      _ => (),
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
        ("B1", Text(zen(6)), plain()),
        ("C1", Text("x"), plain()),
      ],
      _ => (),
      [RowHeightOff, TextClipped, WrapBottomAligned],
      [
        "text-clipped,wrap-bottom-aligned B1 {\"wrap\":true,\"vertical\":\"top\"}",
        "wrap-bottom-aligned C1 {\"vertical\":\"top\"}", "row-height-off,text-clipped 1:1 {\"before\":{\"height\":null,\"fit\":false},\"after\":{\"height\":36,\"fit\":true}}",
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
  assert_true(@view.fix_edits(wb, [TooManyLines]) is Err(_))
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
test "列を狭めると、その列の上へはみ出していた左の文字が切れるので、同じ直しの text-clipped が拾う" {
  let wb = laid_book(
    [
      ("A5", Text(zen(40)), plain()),
      ("B1", Text(zen(40)), plain()),
      ("C5", Text("x"), plain()),
    ],
    setup=s => col_width(s, "B", 120.0),
  )
  let cells = (rules : Array[@view.CheckRule]) => {
    fix_of(wb, rules).edits.filter_map(e => {
      let rs = e.0.map(r => r.spec().name).join(",")
      match e.1 {
        Format(at~, ..) => Some(rs + " " + at.to_a1())
        _ => None
      }
    })
  }
  // 直す前は B 列が広く、A5 の文字は B5 の上で収まるので切れていない
  assert_eq(cells([TextClipped]), [])
  assert_eq(cells([ColumnTooWide, TextClipped]), [
    "column-too-wide B1", "text-clipped A5",
  ])
}

///|
test "text-clipped と wrap-bottom-aligned の直しも range の中のセルだけ" {
  let wb = laid_book([
    ("A1", Text(zen(15)), wrap_on()),
    ("B1", Text(zen(6)), plain()),
    ("C1", Text("x"), plain()),
    ("D1", Text(zen(6)), plain()),
    ("E1", Text("y"), plain()),
  ])
  let at = (p : @view.FixPlan) => p.edits.map(e => e.1.target().1.to_a1())
  assert_eq(at(fix_of(wb, [TextClipped], sheet="S", range="B1")), ["B1", "1:1"])
  assert_eq(at(fix_of(wb, [WrapBottomAligned], sheet="S", range="C1:E1")), [
    "C1", "D1", "E1",
  ])
}
