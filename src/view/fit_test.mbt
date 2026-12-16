///|
test "wrap_lines: 改行で段に分け、幅に収まるだけを 1 行にする" {
  // 1 文字を幅 1 として測る
  let measure = fn(s : String) { s.length().to_double() }
  // (名前, 文字, 幅, 期待する行)
  let cases : Array[(String, String, Double, Array[String])] = [
    ("収まれば 1 行", "abc", 5.0, ["abc"]),
    ("改行で分ける", "ab\ncd", 5.0, ["ab", "cd"]),
    ("空の段も 1 行", "a\n\nb", 5.0, ["a", "", "b"]),
    ("空の文字は空の 1 行", "", 5.0, [""]),
    (
      "空白の無い文は文字の境で分ける",
      "あいうえおか",
      2.0,
      ["あい", "うえ", "おか"],
    ),
    ("空白の後ろで分ける", "ab cd", 4.0, ["ab", "cd"]),
    ("最後の空白で分ける", "a b cd e", 5.0, ["a b", "cd e"]),
    // 折り返した所の空白は描く行から外し、次の行の頭に回さない。空白 1 字だけの行も作らない
    (
      "空白の無い長い語は文字で分ける",
      "abcdef gh",
      3.0,
      ["abc", "def", "gh"],
    ),
    ("語で行が埋まった後の空白", "ab cd", 2.0, ["ab", "cd"]),
    ("続く空白も外す", "ab   cd", 2.0, ["ab", "cd"]),
    ("語の中の空白は残す", "a  b", 5.0, ["a  b"]),
    // 段の頭の空白（字下げ）は残し、そこでは分けない。段の末尾の空白も残す
    ("段の頭の空白は残す", "  ab", 5.0, ["  ab"]),
    ("段の頭の空白では分けない", "  ab", 1.0, ["  a", "b"]),
    ("段の末尾の空白は残す", "ab ", 5.0, ["ab "]),
    ("1 文字が幅を超えても 1 行に 1 文字", "ab", 0.5, ["a", "b"]),
  ]
  for c in cases {
    assert_eq(@view.wrap_lines(c.1, c.2, measure), c.3, msg=c.0)
  }
}

///|
test "fit_row_span: 1 行までは既定の高さに戻し、2 行からは中身に合わせた高さを、今の高さを expect にして書く" {
  // (説明, 描く行の数, 今の高さ, 期待（大きさ, expect, fit）)
  let cases : Array[(String, Int32, Double?, (Double?, Double??, Bool))] = [
    ("文字の無い行", 0, Some(30.0), (None, Some(Some(30.0)), false)),
    ("1 行で既定の行", 1, None, (None, Some(None), false)),
    (
      "3 行。手で決めた 40 の行も中身に合わせる",
      3,
      Some(40.0),
      (Some(36.0), Some(Some(40.0)), true),
    ),
  ]
  for c in cases {
    let s = @view.fit_row_span(7, c.1, c.2)
    assert_eq((s.at, s.count), (7, 1), msg=c.0)
    assert_eq((s.to.size, s.to.expect, s.to.fit), c.3, msg=c.0)
  }
}

///|
test "fit_row_lines: 折り返すセルは分けた行の数、ほかは 1、行の中で一番多い数" {
  // 1 文字 10 ピクセル
  let m = (t : String) => t.length().to_double() * 10.0
  // (説明, セル, 期待)
  let cases : Array[
    (String, Array[(String, Bool, Double, (String) -> Double)], Int32),
  ] = [
    ("セルが無い", [], 0),
    (
      "折り返さない長い文字は 1 行",
      [("abcdefghij", false, 30.0, m)],
      1,
    ),
    ("折り返すと幅で分ける", [("abcdefghij", true, 30.0, m)], 4),
    (
      "一番多いセルの数",
      [
        ("ab", true, 30.0, m),
        ("a\nb\nc", true, 30.0, m),
        ("xyz", false, 10.0, m),
      ],
      3,
    ),
  ]
  for c in cases {
    assert_eq(@view.fit_row_lines(c.1), c.2, msg=c.0)
  }
}

///|
/// 画面の canvas（macOS の Chrome、11px の Hiragino Sans）で測った幅（文字、普通の太さ、太字）。普通の太さは立てた字と斜体の広い方、
/// 太字は太字と太字の斜体の広い方。2026-12-16 に測り、千分の 1 で切り捨てた。estimate_px はそれぞれの太さで、これを下回らない。
let canvas_widths : Array[(String, Double, Double)] = [
  ("⬳", 17.731, 17.731),
  ("🝇", 15.436, 15.436),
  ("Æ", 11.923, 13.232),
  ("⇪", 11.0, 12.987),
  ("◽", 14.0, 14.0),
  ("☔", 14.0, 14.0),
  ("Ѹ", 14.056, 14.673),
  ("Ǳ", 13.476, 13.814),
  ("〮", 17.601, 17.601),
  ("\u{3000}", 11.0, 11.0),
  ("Ωαβγ", 44.0, 44.0),
  ("café", 24.408, 27.301),
  ("①②③", 33.0, 33.0),
  ("※○●△▲□■◇◆", 99.0, 99.0),
  ("→←↑↓", 44.0, 44.0),
  ("ｱｲｳｴｵ", 27.5, 27.5),
  ("ＡＢＣ１２３", 66.0, 66.0),
  ("😀👍", 28.0, 28.0),
  ("한국어", 28.544, 28.544),
  ("Lorem ipsum dolor sit amet, consectetur adipiscing elit", 307.669, 339.899),
  ("MMMMWWWW@@@@%%%%", 166.627, 176.219),
  ("!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~", 167.342, 185.767),
  (
    "ABCDEFGHIJKLMNOPQRSTUVWXYZ abcdefghijklmnopqrstuvwxyz 0123456789", 451.604,
    496.638,
  ),
  ("東京都千代田区丸の内一丁目", 143.0, 143.0),
  ("見本の会社\u{3000}営業部", 99.0, 99.0),
  ("テスト用の長い文章で、句読点も含む。", 197.559, 197.669),
  ("Hello, World", 67.242, 73.963),
  ("WWWWWWWWWW", 112.309, 119.019),
  ("iiiiiiiiii", 27.279, 32.119),
  ("1234567890", 74.051, 81.509),
  ("見積もりの合計は 1,234,567 円", 163.668, 169.696),
  ("ﾊﾝｶｸｶﾀｶﾅ", 44.0, 44.0),
  ("The quick brown fox jumps over the lazy dog.", 256.167, 282.017),
  ("AVAVAVAV To Ta", 93.631, 102.882),
  ("【重要】2026年12月9日（水）", 161.82, 167.056),
  // estimate_px が全角（font_px）と数える組ごとの 1 字と、組の境の外の字
  ("‐", 4.102, 11.0),
  ("①", 11.0, 11.0),
  ("⺀", 11.0, 11.0),
  ("〰", 11.0, 15.905),
  ("〱", 11.0, 11.0),
  ("ぁ", 11.0, 11.0),
  ("㄀", 11.0, 11.0),
  ("㐀", 11.0, 11.0),
  ("一", 11.0, 11.0),
  ("豈", 11.0, 11.0),
  ("︰", 11.0, 11.0),
  ("！", 11.0, 11.0),
  ("￠", 11.0, 11.0),
  ("𠀀", 11.0, 11.0),
  ("｡", 5.5, 5.5),
  // full_width の組の両端の字と、組のすぐ外で 11 を超える字（境を 1 つ広げると落ちる）。ラテン文字の補助は表の両端と広い字
  ("\u{2000}", 5.5, 5.5),
  ("\u{2030}", 11.0, 11.0),
  ("\u{2031}", 15.157, 15.651),
  ("\u{2032}", 2.463, 11.0),
  ("\u{2046}", 3.056, 3.663),
  ("\u{2047}", 11.0, 13.438),
  ("\u{2100}", 11.0, 9.173),
  ("\u{2121}", 11.0, 11.0),
  ("\u{2122}", 11.241, 12.132),
  ("\u{214f}", 12.77, 12.77),
  ("\u{2150}", 11.0, 11.0),
  ("\u{217f}", 11.0, 11.0),
  ("\u{2180}", 11.445, 11.902),
  ("\u{2190}", 11.0, 11.0),
  ("\u{21e9}", 11.0, 11.0),
  ("\u{21ea}", 11.0, 12.987),
  ("\u{2200}", 8.359, 11.0),
  ("\u{222f}", 10.162, 10.162),
  ("\u{2230}", 12.826, 12.826),
  ("\u{2460}", 11.0, 11.0),
  ("\u{25fc}", 11.0, 9.514),
  ("\u{25fd}", 14.0, 14.0),
  ("\u{2600}", 11.0, 11.0),
  ("\u{2613}", 6.622, 6.622),
  ("\u{2614}", 14.0, 14.0),
  ("\u{a1}", 3.519, 3.915),
  ("\u{ff}", 6.313, 7.336),
  ("\u{c6}", 11.923, 13.232),
  ("\u{e6}", 10.856, 11.769),
  // 2026-12-16 に full_width へ足した組の字と、NBSP。括弧の続く文は、続く約物を詰めるので字の和より狭い
  ("\u{a0}", 3.662, 3.662),
  ("※", 11.0, 11.0),
  ("℃", 11.0, 11.0),
  ("Ⅻ", 11.0, 11.0),
  ("⇒", 10.24, 11.0),
  ("─┼", 22.0, 22.0),
  ("★☆", 22.0, 22.0),
  ("é", 6.621, 7.27),
  (
    "（注）※印の項目は必須です。「」『』【】・：；？！",
    251.899, 252.009,
  ),
  ("§×÷±°′″", 39.302, 77.0),
]

///|
test "estimate_px: 太さごとに、画面の canvas で測った幅を下回らず、ASCII、かな、漢字では 1 割より広くしない" {
  assert_eq(@view.estimate_px("", Regular), 0.0)
  for c in canvas_widths {
    let (text, regular, bold) = c
    let r = @view.estimate_px(text, Regular)
    let b = @view.estimate_px(text, Bold)
    assert_true(
      r >= regular,
      msg="\{text}: 普通の見積もり \{r} < 測り \{regular}",
    )
    assert_true(
      b >= bold,
      msg="\{text}: 太字の見積もり \{b} < 測り \{bold}",
    )
  }
  // 広すぎると行を多く数え、行が高すぎる。よく使う字の組（ASCII、かな、漢字、全角の記号）は 1 割の内に収める。ハングル、絵文字、
  // 全角の組の外の CJK の記号（〮 と 〰）は 18 と数えるので外す
  // （ASCII の詰め（カーニング）の多い AVAV の並びでも 1 割の内）
  for c in canvas_widths {
    let (text, regular, bold) = c
    if text.iter().all(ch => ch.to_int() < 0x7f || ch.to_int() >= 0x3000) &&
      !text.iter().any(ch => ch.to_int() >= 0xac00 && ch.to_int() < 0xd7a4) &&
      !text.iter().any(ch => ch.to_int() >= 0x1f000) &&
      !text.contains("〮") &&
      !text.contains("〰") {
      for p in [(@view.FontWeight::Regular, regular), (Bold, bold)] {
        let est = @view.estimate_px(text, p.0)
        assert_true(
          est <= p.1 * 1.1,
          msg="\{text}: 見積もり \{est} > 測り \{p.1} の 1.1 倍",
        )
      }
    }
  }
}

///|
test "estimate_px: 普通の太さの文字は普通の表で、太字は太字の表で数える" {
  // 64 ピクセルの列（置ける幅 59）。2026-12-16 に画面の canvas で同じ wrap_lines を回すと、普通の太さで 5 行、太字で 7 行
  let text = "The quick brown fox jumps over the lazy dog."
  let lines = (w : @view.FontWeight) => {
    @view.cell_lines(text, true, 59.0, t => @view.estimate_px(t, w))
  }
  assert_eq((lines(Regular), lines(Bold)), (5, 7))
}

///|
test "TextLayout::of: 表示の文字のあるセルを、隠した行と列と結合の左上でない中を除き、行に分けて描くか（数は分けない）と置ける幅を付けて並べる" {
  let wb = @core.Workbook::new()
  wb.styles.cell_formats.push(@core.CellFormat::new(wrap=true)) // 1
  wb.styles.cell_formats.push(@core.CellFormat::new(num_fmt_id=3)) // 2 は #,##0
  wb.styles.cell_formats.push(@core.CellFormat::new(num_fmt_id=3, wrap=true)) // 3
  let d = @core.SheetDraft::new("S")
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  d.set(at("A1"), @core.Cell::new(Text("a\nb"), style=1)).unwrap()
  d.set(at("B1"), @core.Cell::new(Number(1234.0), style=2)).unwrap()
  // 書式だけのセル、隠した行、隠した列、結合の左上でない中は測らない。結合の左上は、結合した見える列の幅の和で測る
  d.set(at("C1"), @core.Cell::new(Empty, style=1)).unwrap()
  d.set(at("A2"), @core.Cell::new(Text("隠した行"))).unwrap()
  d.set(at("D1"), @core.Cell::new(Text("隠した列"))).unwrap()
  d.set(at("E1"), @core.Cell::new(Text("結合"))).unwrap()
  d.set(at("F1"), @core.Cell::new(Text("結合の中"))).unwrap()
  d.set(at("A3"), @core.Cell::new(Text("c"))).unwrap()
  // 折り返しの書式の数は、行に分けない
  d.set(at("B3"), @core.Cell::new(Number(1234567.0), style=3)).unwrap()
  d.set_row_hidden(1, 1, true).unwrap()
  d.set_column_hidden(3, 3, true).unwrap()
  d.add_merge(@core.Range::parse("E1:F1").unwrap()).unwrap()
  d.sheet().set_column_width(1, 1, Some(20.0)).unwrap()
  let s = d.sheet()
  let _ = wb.add_sheet(d)
  let laid = (l : @view.TextLayout) => {
    l.cells.map(c => (c.at.to_a1(), c.text, c.wrap, c.avail_px))
  }
  // A 列は既定の幅 8.43 で 64 ピクセル、B 列は 20 で 145 ピクセル。左右の余白 2.5 ずつを引く
  // E1:F1 は既定の幅の 2 列で 128 ピクセル
  assert_eq(laid(@view.TextLayout::of(wb, s)), [
    ("A1", "a\nb", true, 59.0),
    ("B1", "1,234", false, 140.0),
    ("E1", "結合", false, 123.0),
    ("A3", "c", false, 59.0),
    ("B3", "1,234,567", false, 140.0),
  ])
  assert_eq(
    laid(
      @view.TextLayout::of(wb, s, within=@core.Range::parse("A2:A3").unwrap()),
    ),
    [("A3", "c", false, 59.0)],
  )
}

///|
test "fit_row_spans: 行ごとに、その行のセルの一番多い描く行の数で、中身に合わせた高さか既定の高さにする" {
  let cell = (a : String, text : String, wrap : Bool) => {
    let c : @view.LaidCell = {
      at: @core.CellRef::parse(a).unwrap(),
      text,
      wrap,
      avail_px: 30.0,
      weight: Regular,
      merge: None,
    }
    c
  }
  let layout : @view.TextLayout = {
    sheet: "S",
    cells: [
      cell("A1", "a\nb", true),
      cell("B1", "x", false),
      cell("A2", "長い文字でも折り返さない", false),
      cell("B3", "abcdefg", true),
    ],
  }
  // 1 文字 10 ピクセル。B3 は 3 文字ずつで 3 行
  let m = (t : String, _ : @view.FontWeight) => t.length().to_double() * 10.0
  let written = (r : Int32) => if r == 1 { Some(40.0) } else { None }
  let spans = @view.fit_row_spans(layout, [0, 1, 2, 3], written, m)
  assert_eq(spans.map(s => (s.at, s.count, s.to.size, s.to.expect, s.to.fit)), [
    (0, 1, Some(25.5), Some(None), true),
    (1, 1, None, Some(Some(40.0)), false),
    (2, 1, Some(36.0), Some(None), true),
    (3, 1, None, Some(None), false),
  ])
}

///|
test "fit_col_width: 一番広い文字に左右の余白と書体の違いの余りを足した幅。文字が無ければ変えない" {
  // (一番広い文字の幅, 期待する列のピクセル。None は送らない)。左右の余白 5 と余り 7 を足し、ピクセルに切り上げる
  let cases : Array[(Double, Double?)] = [
    (0.0, None),
    (198.0, Some(210.0)),
    (197.2, Some(210.0)),
    (3.0, Some(15.0)),
    (5000.0, Some(@view.col_px(255.0))),
  ]
  for c in cases {
    assert_eq(@view.fit_col_width(c.0).map(@view.col_px), c.1, msg="\{c.0}")
  }
}

///|
test "fit_col_spans: 文字の無い列を除き、列ごとに 1 つの範囲にする" {
  let spans = @view.fit_col_spans([(1, 50.0), (2, 0.0), (4, 10.0)])
  assert_eq(spans.map(s => (s.at, s.count, s.to.size, s.to.expect, s.to.fit)), [
    (1, 1, @view.fit_col_width(50.0), None, false),
    (4, 1, @view.fit_col_width(10.0), None, false),
  ])
  assert_eq(@view.fit_col_spans([(0, 0.0)]), [])
}

///|
test "text_px: 改行で分けた段のうち、一番広い段の幅" {
  let m = (t : String) => t.length().to_double() * 10.0
  // (説明, 文字, 期待)
  let cases : Array[(String, String, Double)] = [
    ("1 段", "abc", 30.0),
    ("広い段は 2 段め", "ab\ncdef\ng", 40.0),
    ("空の文字", "", 0.0),
  ]
  for c in cases {
    assert_eq(@view.text_px(c.1, m), c.2, msg=c.0)
  }
}

///|
test "fit_cols: 列ごとに、隠した行と結合の中を除いたセルの一番広い段で幅を決め、隠した列と文字の無い列は変えない" {
  let wb = @core.Workbook::new()
  wb.styles.cell_formats.push(@core.CellFormat::new(wrap=true)) // 1
  let d = @core.SheetDraft::new("S")
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  d.set(at("A1"), @core.Cell::new(Text("abc"))).unwrap()
  d.set(at("A2"), @core.Cell::new(Text("ab\nabcdefgh"), style=1)).unwrap()
  // 隠した行と結合の中は測らない
  d.set(at("A3"), @core.Cell::new(Text("abcdefghijklmnopqrstuvwxyz"))).unwrap()
  d.set(at("A4"), @core.Cell::new(Text("abcdefghijklmnopqrstuvwxyz"))).unwrap()
  d.set(at("B1"), @core.Cell::new(Number(12.0))).unwrap()
  // 広いセルの後ろの狭いセルで、一番広い幅を狭めない
  d.set(at("A5"), @core.Cell::new(Text("a"))).unwrap()
  d.set(at("D1"), @core.Cell::new(Text("隠した列"))).unwrap()
  d.set_row_hidden(2, 2, true).unwrap()
  d.add_merge(@core.Range::parse("A4:B4").unwrap()).unwrap()
  d.set_column_hidden(3, 3, true).unwrap()
  let s = d.sheet()
  let _ = wb.add_sheet(d)
  // 1 文字 10 ピクセル
  let m = (t : String, _ : @view.FontWeight) => t.length().to_double() * 10.0
  let spans = @view.fit_cols(wb, s, 0, 4, m)
  // A は 8 文字の 80 ピクセル、B は 2 文字の 20 ピクセル。C は文字が無く、D は隠した列
  assert_eq(spans.map(s => (s.at, s.to.size)), [
    (0, @view.fit_col_width(80.0)),
    (1, @view.fit_col_width(20.0)),
  ])
}

///|
test "TextLayout::of: 文字の太さは、書式のフォントの太字か、太字にする条件付き書式の規則が掛かるかで決める" {
  let wb = @core.Workbook::new()
  let bold_font = wb.styles.fonts.length()
  wb.styles.fonts.push({ ..@core.Font::default(), bold: true, })
  // 太字の xf の番号を 0（既定の xf）にしない
  wb.styles.cell_formats.push(@core.CellFormat::new())
  let bold_style = wb.styles.cell_formats.length()
  wb.styles.cell_formats.push(@core.CellFormat::new(font_id=bold_font))
  let dxf = (bold : Bool?) => {
    let d : @core.DiffFormat = {
      num_fmt: None,
      bold,
      italic: None,
      font_color: None,
      fill: None,
    }
    d
  }
  wb.styles.dxfs.push(dxf(Some(true))) // 0
  wb.styles.dxfs.push(dxf(Some(false))) // 1
  wb.styles.dxfs.push(dxf(None)) // 2
  let d = @core.SheetDraft::new("S")
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  d
  .set(at("A1"), @core.Cell::new(Text("xf の太字"), style=bold_style))
  .unwrap()
  for a in ["A2", "A3", "A4", "A5", "A6"] {
    d.set(at(a), @core.Cell::new(Text(a))).unwrap()
  }
  let s = d.sheet()
  let rule = (range : String, dxf : Int32?) => {
    s
    .add_conditional_format({
      ranges: [@core.Range::parse(range).unwrap()],
      rules: [
        { kind: Expression("FALSE"), priority: 1, stop_if_true: false, dxf, },
      ],
    })
    .unwrap()
  }
  // 太字にする規則は、式が偽でも、掛かるだけで太字と数える（評価しない）
  rule("A2", Some(0))
  rule("A3", Some(1))
  rule("A4", Some(2))
  rule("A5", None)
  // dxfs に無い番号は太字にしない
  rule("A6", Some(9))
  let _ = wb.add_sheet(d)
  assert_eq(
    @view.TextLayout::of(wb, s).cells.map(c => (c.at.to_a1(), c.weight)),
    [
      ("A1", Bold),
      ("A2", Bold),
      ("A3", Regular),
      ("A4", Regular),
      ("A5", Regular),
      ("A6", Regular),
    ],
  )
}

///|
test "TextLayout::of と row_lines と fit_rows: 結合の左上を結合した見える列の幅の和で測り、行の高さは 1 行の結合だけを数える" {
  let wb = @core.Workbook::new()
  wb.styles.cell_formats.push(@core.CellFormat::new(wrap=true)) // 1
  let d = @core.SheetDraft::new("S")
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  let wrap = (text : String) => @core.Cell::new(Text(text), style=1)
  // 行 1: A1:C1 の結合（B を隠す）。全角 23 字は、64+64-5=123 ピクセルに 11 字ずつで 3 行
  d.set(at("A1"), wrap(String::make(23, 'あ'))).unwrap()
  // 行 3〜4: A3:B4 の 2 行の結合（B を隠しているので A だけの 59 ピクセル）。行の高さには数えない
  d.set(at("A3"), wrap(String::make(50, 'あ'))).unwrap()
  // 左上の列が隠れた結合（E6:F6）は測らない
  d.set(at("E6"), wrap("隠れた左上")).unwrap()
  d.set_column_hidden(1, 1, true).unwrap()
  d.set_column_hidden(4, 4, true).unwrap()
  d.add_merge(@core.Range::parse("A1:C1").unwrap()).unwrap()
  d.add_merge(@core.Range::parse("A3:B4").unwrap()).unwrap()
  d.add_merge(@core.Range::parse("E6:F6").unwrap()).unwrap()
  let s = d.sheet()
  let _ = wb.add_sheet(d)
  let layout = @view.TextLayout::of(wb, s)
  assert_eq(
    layout.cells.map(c => {
      (
        c.at.to_a1(),
        c.merge.map(m => m.start.to_a1() + ":" + m.end.to_a1()),
        c.avail_px,
      )
    }),
    [("A1", Some("A1:C1"), 123.0), ("A3", Some("A3:B4"), 59.0)],
  )
  let m = (t : String, _ : @view.FontWeight) => t.length().to_double() * 11.0
  let lines = layout.row_lines(m)
  assert_eq((lines.get(0), lines.get(2)), (Some(3), None))
  let spans = @view.fit_rows(wb, s, 0, 4, m)
  assert_eq(spans.map(sp => (sp.at, sp.to.size)), [
    (0, Some(36.0)),
    (1, None),
    (2, None),
    (3, None),
  ])
}
