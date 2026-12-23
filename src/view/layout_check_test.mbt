///|
/// 段 C の規則（列の幅、行の高さ、折り返し）と、その直しのテスト。設計表は test-designer が仕様から作った。
/// 文字は全角だけで組む。estimate_px が 1 字 11 ピクセル（font_px）になり、境目を数で書ける。
/// 既定の幅（8.43）の列は 64 ピクセル、置ける幅は 59 ピクセルで、全角 5 字が 1 行に入る。

///|
/// 全角の字を n 字。
fn zen(n : Int32) -> String {
  String::make(n, 'あ')
}

///|
/// シート S に、(番地, 値, 書式の差分) のセルを書いたブック。setup でシートの大きさを、hide で下書きに隠れを書く。
fn laid_book(
  cells : Array[(String, @core.Value, @core.FormatPatch)],
  setup~ : (@core.Sheet) -> Unit = _ => (),
  hide~ : (@core.SheetDraft) -> Unit = _ => (),
) -> @core.Workbook {
  let wb = one_sheet([], setup=hide)
  for c in cells {
    let style = if c.2 == @core.FormatPatch::none() {
      0
    } else {
      styled(wb, c.2)
    }
    put(wb, c.0, c.1, style)
  }
  setup(wb.sheet("S").unwrap())
  wb
}

///|
fn wrap_on() -> @core.FormatPatch {
  { ..@core.FormatPatch::none(), wrap: Some(true), }
}

///|
fn plain() -> @core.FormatPatch {
  @core.FormatPatch::none()
}

///|
fn col_width(s : @core.Sheet, col : String, w : Double) -> Unit {
  let c = @core.letters_to_col(col).unwrap()
  s.set_sizes([ColumnWidth(min=c, max=c, width=Some(w))]).unwrap()
}

///|
fn row_height(s : @core.Sheet, row : Int32, h : @core.RowHeight?) -> Unit {
  s.set_sizes([RowHeight(first=row - 1, last=row - 1, height=h)]).unwrap()
}

///|
/// 段 C の 1 つの規則だけを当てた提案を、`at 欄=値 …` の短い文にする。
fn layout_hits(
  wb : @core.Workbook,
  rule : @view.CheckRule,
  limits~ : @view.LayoutLimits = @view.LayoutLimits::default(),
) -> Array[String] {
  let options : @view.CheckOptions = {
    ..@view.CheckOptions::default(),
    rules: [rule],
    no_rules: [InconsistentFormula, OmitsAdjacent],
    limits,
  }
  @view.suggestions(hyperlinks=_ => [], wb, options).found.map(s => {
    guard s.to_json() is Object(o) && o.get("at") is Some(String(at)) else {
      return "?"
    }
    let extra = ["lines", "height", "fit", "count"]
      .filter_map(k => {
        match o.get(k) {
          Some(Number(n, ..)) => Some(" \{k}=\{n}")
          Some(Null) => Some(" \{k}=null")
          _ => None
        }
      })
      .join("")
    at + extra
  })
}

///|
test "column-too-wide: 上限の幅ちょうどは出さず、超えると出す。文字の無い列と隠した列は出さない" {
  let limit = @view.LayoutLimits::default().max_col_width()
  let cases : Array[(String, (@core.Sheet) -> Unit, Bool, Array[String])] = [
    ("上限ちょうど", s => col_width(s, "A", limit), false, []),
    ("上限を超える", s => col_width(s, "A", limit + 0.5), false, ["A:A"]),
    ("文字の無い広い列", s => col_width(s, "B", 80.0), false, []),
    ("隠した列", s => col_width(s, "A", 80.0), true, []),
  ]
  for c in cases {
    let wb = laid_book(
      [("A1", Text(zen(3)), plain()), ("A2", Text(zen(3)), plain())],
      setup=c.1,
      hide=d => if c.2 { d.set_column_hidden(0, 0, true).unwrap() },
    )
    assert_eq(layout_hits(wb, ColumnTooWide), c.3, msg=c.0)
  }
  // 全角 30 字ちょうどのセルの列を、幅を中身に合わせる（fit_col_width。書体の違いの余りを足す）と、上限を超えない
  let fitted = @view.fit_col_width(@view.estimate_px(zen(30), Regular)).unwrap()
  let wb = laid_book([("A1", Text(zen(30)), plain())], setup=s => {
    col_width(s, "A", fitted)
  })
  assert_eq(layout_hits(wb, ColumnTooWide), [])
  // 閾値を下げると、既定なら出ない幅が出る
  let wb = laid_book([("A1", Text(zen(3)), plain())], setup=s => {
    col_width(s, "A", 20.0)
  })
  assert_eq(layout_hits(wb, ColumnTooWide), [])
  assert_eq(
    layout_hits(wb, ColumnTooWide, limits={
      ..@view.LayoutLimits::default(),
      max_col_chars: 10,
    }),
    ["A:A"],
  )
}

///|
test "column-too-wide: 数の表示が上限より広い列は、数が収まる幅を上限にする" {
  let small = { ..@view.LayoutLimits::default(), max_col_chars: 1, }
  // 12345 は普通の太さの半角 5 字で 37 ピクセル。全角 1 字の上限（16 ピクセル）より広い
  let wb = (w : Double) => {
    laid_book([("A1", Number(12345.0), plain())], setup=s => {
      col_width(s, "A", w)
    })
  }
  assert_eq(layout_hits(wb(5.4), ColumnTooWide, limits=small), [])
  assert_eq(layout_hits(wb(10.0), ColumnTooWide, limits=small), ["A:A"])
}

///|
test "too-many-lines: 折り返すセルで、改行で分けた段落のどれかが折り返して上限より多い行になると出す" {
  let cases : Array[(String, @core.Value, @core.FormatPatch, Array[String])] = [
    ("2 行は出さない", Text(zen(10)), wrap_on(), []),
    ("3 行で出す", Text(zen(11)), wrap_on(), ["A1 lines=3"]),
    // 改行は書き手の区切りなので、セル全部で 5 行でも、段落ごとに 2 行までなら出さない
    ("改行で 3 段", Text("あ\nい\nう"), wrap_on(), []),
    (
      "2 行の段落を改行で 3 つ",
      Text(zen(10) + "\n" + zen(10) + "\n" + zen(1)),
      wrap_on(),
      [],
    ),
    // lines は一番多い段落の行の数
    (
      "3 行の段落が 1 つ",
      Text("あ\n" + zen(11)),
      wrap_on(),
      ["A1 lines=3"],
    ),
    ("折り返さないセル", Text(zen(20)), plain(), []),
    ("数は折り返さない", Number(123456789.0), wrap_on(), []),
  ]
  for c in cases {
    let wb = laid_book([("A1", c.1, c.2)])
    assert_eq(layout_hits(wb, TooManyLines), c.3, msg=c.0)
  }
  let wb = laid_book([("A1", Text(zen(15)), wrap_on())])
  assert_eq(
    layout_hits(wb, TooManyLines, limits={
      ..@view.LayoutLimits::default(),
      max_lines: 3,
    }),
    [],
  )
}

///|
test "row-height-off: 書かれた高さと中身の高さのずれが 1 行を超えると出す" {
  let cases : Array[(String, String, @core.RowHeight?, Array[String])] = [
    // 既定 15 ポイント（20 ピクセル）と 2 行（34 ピクセル）のずれは 14 ピクセルちょうど
    ("既定の高さに 2 行", zen(10), None, []),
    ("既定の高さに 3 行", zen(15), None, ["1:1 height=null fit=36"]),
    (
      "手で決めた 60 に 1 行",
      zen(1),
      Some(Custom(60.0)),
      ["1:1 height=60 fit=null"],
    ),
    ("中身に合わせた 25.5 に 2 行", zen(10), Some(Fitted(25.5)), []),
    ("手で決めた 22 に 1 行", zen(1), Some(Custom(22.0)), []),
  ]
  for c in cases {
    let wb = laid_book([("A1", Text(c.1), wrap_on())], setup=s => {
      row_height(s, 1, c.2)
    })
    assert_eq(layout_hits(wb, RowHeightOff), c.3, msg=c.0)
  }
  // 文字の無い行と隠した行は出さない
  let wb = laid_book(
    [("A1", Text(zen(1)), plain())],
    setup=s => {
      row_height(s, 2, Some(Custom(80.0)))
      row_height(s, 1, Some(Custom(80.0)))
    },
    hide=d => d.set_row_hidden(0, 0, true).unwrap(),
  )
  assert_eq(layout_hits(wb, RowHeightOff), [])
  // ずれを 2 行まで許せば、3 行は出さない
  let wb = laid_book([("A1", Text(zen(15)), wrap_on())])
  assert_eq(
    layout_hits(wb, RowHeightOff, limits={
      ..@view.LayoutLimits::default(),
      height_slack_lines: 2,
    }),
    [],
  )
}

///|
test "text-clipped: 文字が届き切る前に値のあるセルに当たると出す" {
  let right = {
    ..@core.FormatPatch::none(),
    horizontal: Some(@core.HAlign::Right),
  }
  let center = {
    ..@core.FormatPatch::none(),
    horizontal: Some(@core.HAlign::Center),
  }
  let cases : Array[
    (String, Array[(String, @core.Value, @core.FormatPatch)], Array[String]),
  ] = [
    (
      "右に値",
      [("B1", Text(zen(6)), plain()), ("C1", Text("x"), plain())],
      ["B1"],
    ),
    ("右が空（表の題）", [("B1", Text(zen(6)), plain())], []),
    (
      "置ける幅に収まる",
      [("B1", Text(zen(5)), plain()), ("C1", Text("x"), plain())],
      [],
    ),
    (
      "空の列を越えても届かない",
      [("B1", Text(zen(16)), plain()), ("D1", Text("x"), plain())],
      ["B1"],
    ),
    (
      "空の列の中で届き切る",
      [("B1", Text(zen(10)), plain()), ("D1", Text("x"), plain())],
      [],
    ),
    (
      "右揃えは左を見る",
      [("A1", Text("x"), plain()), ("B1", Text(zen(6)), right)],
      ["B1"],
    ),
    (
      "右揃えで右に値",
      [("B1", Text(zen(6)), right), ("C1", Text("x"), plain())],
      [],
    ),
    (
      "中央揃えはどちらか",
      [("A1", Text("x"), plain()), ("B1", Text(zen(7)), center)],
      ["B1"],
    ),
    (
      "折り返すセル",
      [("B1", Text(zen(6)), wrap_on()), ("C1", Text("x"), plain())],
      [],
    ),
    (
      "数",
      [("B1", Number(1234567890.0), plain()), ("C1", Text("x"), plain())],
      [],
    ),
  ]
  for c in cases {
    assert_eq(layout_hits(laid_book(c.1), TextClipped), c.2, msg=c.0)
  }
  // 隠した列は飛ばし、その先の見える列を見る
  let wb = laid_book(
    [("B1", Text(zen(6)), plain()), ("D1", Text("x"), plain())],
    hide=d => d.set_column_hidden(2, 2, true).unwrap(),
  )
  assert_eq(layout_hits(wb, TextClipped), ["B1"])
}

///|
test "wrap-bottom-aligned: 折り返す行の、行の少ない下揃えのセルを数える" {
  let top = { ..@core.FormatPatch::none(), vertical: Some(@core.VAlign::Top), }
  let cases : Array[
    (String, Array[(String, @core.Value, @core.FormatPatch)], Array[String]),
  ] = [
    (
      "3 行の隣に下揃えの文字と数",
      [
        ("A1", Text(zen(15)), wrap_on()),
        ("B1", Text("x"), plain()),
        ("C1", Number(1.0), plain()),
      ],
      ["1:1 count=2"],
    ),
    (
      "上揃えは数えない",
      [("A1", Text(zen(15)), wrap_on()), ("B1", Text("x"), top)],
      [],
    ),
    (
      "同じ行の数どうし",
      [("A1", Text(zen(10)), wrap_on()), ("B1", Text(zen(10)), wrap_on())],
      [],
    ),
    (
      "1 行だけの行",
      [("A1", Text("x"), plain()), ("B1", Text("y"), plain())],
      [],
    ),
  ]
  for c in cases {
    assert_eq(layout_hits(laid_book(c.1), WrapBottomAligned), c.2, msg=c.0)
  }
}

///|
test "段 C の提案: 行の単位はその行のセルの前、同じ行に何件当たっても行の規則は 1 件" {
  let wb = laid_book([
    ("A5", Text(zen(15)), wrap_on()),
    ("B5", Text(zen(6)), plain()),
    ("C5", Text("x"), plain()),
    ("D5", Text("y"), plain()),
  ])
  let options : @view.CheckOptions = {
    ..@view.CheckOptions::default(),
    profile: Report,
  }
  let got = @view.suggestions(hyperlinks=_ => [], wb, options).found.filter_map(s => {
      guard s.to_json() is Object(o) &&
        o.get("rule") is Some(String(rule)) &&
        o.get("at") is Some(String(at)) else {
        return None
      }
      if rule
        is ("row-height-off"
        | "wrap-bottom-aligned"
        | "text-clipped"
        | "too-many-lines") {
        Some(rule + " " + at)
      } else {
        None
      }
    },
  )
  assert_eq(got, [
    "row-height-off 5:5", "wrap-bottom-aligned 5:5", "too-many-lines A5", "text-clipped B5",
  ])
}

///|
test "段 C の提案の JSON" {
  let wb = laid_book(
    [
      ("A1", Text(zen(15)), wrap_on()),
      ("B1", Text("x"), plain()),
      ("C3", Text(zen(6)), plain()),
      ("D3", Text("y"), plain()),
    ],
    setup=s => col_width(s, "E", 60.0),
  )
  put(wb, "E2", Text("z"), 0)
  let options : @view.CheckOptions = {
    ..@view.CheckOptions::default(),
    profile: Report,
    no_rules: [InconsistentFormula, OmitsAdjacent],
  }
  let got = @view.suggestions(hyperlinks=_ => [], wb, options).found.filter_map(s => {
      let j = s.to_json()
      guard j is Object(o) &&
        o.get("rule") is Some(String(r)) &&
        r
        is ("column-too-wide"
        | "too-many-lines"
        | "row-height-off"
        | "text-clipped"
        | "wrap-bottom-aligned") else {
        return None
      }
      Some(j)
    },
  )
  let limit = @view.LayoutLimits::default().max_col_width()
  json_inspect(got, content=[
    {
      "rule": "column-too-wide",
      "sheet": "S",
      "at": "E:E",
      "width": 60,
      "limit": limit,
      "fix": "fix",
    },
    {
      "rule": "row-height-off",
      "sheet": "S",
      "at": "1:1",
      "height": null,
      "fit": 36,
      "fix": "fix",
    },
    {
      "rule": "wrap-bottom-aligned",
      "sheet": "S",
      "at": "1:1",
      "count": 1,
      "samples": ["B1"],
      "fix": "fix",
    },
    {
      "rule": "too-many-lines",
      "sheet": "S",
      "at": "A1",
      "lines": 3,
      "note": "文を短くするか、補足の列か外の資料へ移す",
      "fix": "none",
    },
    { "rule": "text-clipped", "sheet": "S", "at": "C3", "fix": "fix" },
  ])
}

///|
test "結合したセル: too-many-lines は結合した列の幅の和で数え、行の高さの規則は 1 行の結合だけを数え、column-too-wide と text-clipped は見ない" {
  // 既定の幅の 2 列の結合の置ける幅は 64+64-5=123 ピクセルで、全角 11 字が 1 行に入る
  let cases : Array[
    (
      String,
      @view.CheckRule,
      Array[(String, @core.Value, @core.FormatPatch)],
      Array[String],
      (@core.Sheet) -> Unit,
      Array[String],
    ),
  ] = [
    (
      "2 列の結合の 22 字は 2 行（A 列だけの幅なら 5 行で出る）",
      TooManyLines,
      [("A1", Text(zen(22)), wrap_on())],
      ["A1:B1"],
      _ => (),
      [],
    ),
    (
      "2 列の結合の 23 字は 3 行",
      TooManyLines,
      [("A1", Text(zen(23)), wrap_on())],
      ["A1:B1"],
      _ => (),
      ["A1 lines=3"],
    ),
    (
      "2 行にまたがる結合も数える",
      TooManyLines,
      [("A1", Text(zen(23)), wrap_on())],
      ["A1:B2"],
      _ => (),
      ["A1 lines=3"],
    ),
    (
      "1 行の結合の 4 行は、既定の高さとずれる",
      RowHeightOff,
      [("A1", Text(zen(34)), wrap_on())],
      ["A1:B1"],
      _ => (),
      ["1:1 height=null fit=46.5"],
    ),
    (
      "2 行の結合だけの行は、row-height-off に出さない",
      RowHeightOff,
      [("A1", Text(zen(1)), wrap_on())],
      ["A1:B2"],
      s => row_height(s, 1, Some(Custom(60.0))),
      [],
    ),
    (
      "1 行の結合の 4 行の隣の、下揃えのセル",
      WrapBottomAligned,
      [("A1", Text(zen(34)), wrap_on()), ("C1", Text("x"), plain())],
      ["A1:B1"],
      _ => (),
      ["1:1 count=1"],
    ),
    (
      "2 行の結合の下揃えのセルは数えない",
      WrapBottomAligned,
      [("A1", Text(zen(15)), wrap_on()), ("B1", Text("x"), plain())],
      ["B1:C2"],
      _ => (),
      [],
    ),
    (
      "広い列の文字が結合の左上だけなら、列の幅を見ない",
      ColumnTooWide,
      [("A1", Text(zen(3)), plain())],
      ["A1:B1"],
      s => col_width(s, "A", 80.0),
      [],
    ),
    (
      "結合したセルは、結合の幅を超えても text-clipped に出さない",
      TextClipped,
      [("B1", Text(zen(16)), plain()), ("D1", Text("x"), plain())],
      ["B1:C1"],
      _ => (),
      [],
    ),
  ]
  for c in cases {
    let merges = c.3
    let wb = laid_book(c.2, setup=c.4, hide=d => {
      for m in merges {
        d.add_merge(@core.Range::parse(m).unwrap()).unwrap()
      }
    })
    assert_eq(layout_hits(wb, c.1), c.5, msg=c.0)
  }
}
