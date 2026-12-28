///|
/// 段 B の規則のテスト。設計表は test-designer が仕様から作った（規則ごとの当たる・当たらないの境目）。

///|
/// シートを name の順に足したブック。setup で下書きに隠れ、結合、フィルターを書く。
fn draft_book(
  sheets : Array[(String, Array[SCell], (@core.SheetDraft) -> Unit)],
) -> @core.Workbook {
  let wb = @core.Workbook::new()
  for sh in sheets {
    let d = @core.SheetDraft::new(sh.0)
    for c in sh.1 {
      let at = @core.CellRef::parse(c.at).unwrap()
      let cell = if c.text.has_prefix("=") {
        @core.Cell::new(
          c.value,
          formula=@core.Formula::normal(c.text.clamped_view(start=1).to_owned()),
        )
      } else {
        @core.Cell::new(Text(c.text))
      }
      d.set(at, cell).unwrap()
    }
    (sh.2)(d)
    wb.add_sheet(d) |> ignore
  }
  wb
}

///|
/// 1 つの規則だけを当てた提案を、`シート 番地 件数 [見本]` の短い文にする。
fn only(
  wb : @core.Workbook,
  rule : @view.CheckRule,
  links~ : Array[(@core.Range, String)] = [],
) -> Array[String] {
  let options : @view.CheckOptions = {
    ..@view.CheckOptions::default(),
    rules: [rule],
    no_rules: [InconsistentFormula, OmitsAdjacent],
  }
  @view.suggestions(hyperlinks=_ => links, wb, options).found.map(s => {
    guard s.to_json() is Object(o) else { return "?" }
    let str = (k : String) => {
      match o.get(k) {
        Some(String(v)) => " " + v
        Some(Number(n, ..)) => " " + n.to_int().to_string()
        Some(Array(a)) =>
          " [" +
          a
          .map(x => {
            match x {
              String(v) => v
              _ => "?"
            }
          })
          .join(",") +
          "]"
        _ => ""
      }
    }
    "\{str("sheet").trim_start()}\{str("at")}\{str("count")}\{str("samples")}\{str("unit")}"
  })
}

///|
/// 値の無いセルの組で、シートを 1 つ持つブック。
fn one_sheet(
  cells : Array[SCell],
  setup~ : (@core.SheetDraft) -> Unit = _ => (),
) -> @core.Workbook {
  draft_book([("S", cells, setup)])
}

///|
/// ブックの S の at に、値 v と書式 style のセルを書く。
fn put(
  wb : @core.Workbook,
  at : String,
  v : @core.Value,
  style : Int32,
) -> Unit {
  let w = wb.setup_writer()
  w.set(
    wb.sheet("S").unwrap(),
    @core.CellRef::parse(at).unwrap(),
    @core.Cell::new(v, style~),
  )
  |> ignore
}

///|
/// 書式の差分を当てた書式の番号。
fn styled(wb : @core.Workbook, patch : @core.FormatPatch) -> Int32 {
  wb.styles.with_format(0, patch).unwrap().value
}

///|
fn num_fmt(code : String) -> @core.FormatPatch {
  { ..@core.FormatPatch::none(), num_fmt: Some(Code(code)), }
}

///|
test "merged-cells: 結合の数と最初の 5 つの範囲" {
  let none = one_sheet([sc("A1", "x")])
  assert_eq(only(none, MergedCells), [])
  let merged = one_sheet([sc("A1", "x")], setup=d => {
    for r in ["A1:C1", "A3:A5", "B7:C8", "E1:F1", "E3:F3", "H1:I1"] {
      d.add_merge(@core.Range::parse(r).unwrap()).unwrap()
    }
  })
  assert_eq(only(merged, MergedCells), ["S 6 [A1:C1,A3:A5,B7:C8,E1:F1,E3:F3]"])
}

///|
test "hidden-lines: 手で隠した行と列を数え、条件のあるオートフィルターで隠れた行は数えない" {
  let filter = (values : Array[String]) => {
    Some(@core.AutoFilter::{
      range: @core.Range::parse("A1:A20").unwrap(),
      columns: if values.is_empty() {
        []
      } else {
        [{ col: 0, criterion: Values(values~, blank=false), }]
      },
    })
  }
  // (名前, 下書きへの書き込み, 期待)
  let cases : Array[(String, (@core.SheetDraft) -> Unit, Array[String])] = [
    ("隠れなし", _ => (), []),
    ("行 3〜5", d => d.set_row_hidden(2, 4, true).unwrap(), ["S 3 [3:5]"]),
    ("列 C〜D", d => d.set_column_hidden(2, 3, true).unwrap(), ["S 2 [C:D]"]),
    (
      "飛んだ行と列（行を先）",
      d => {
        d.set_column_hidden(1, 1, true).unwrap()
        d.set_row_hidden(2, 2, true).unwrap()
        d.set_row_hidden(6, 6, true).unwrap()
      },
      ["S 3 [3,7,B]"],
    ),
    (
      "条件のあるフィルターの中で隠れた行",
      d => {
        d.set_auto_filter(filter(["a"])).unwrap()
        d.set_row_hidden(2, 4, true).unwrap()
      },
      [],
    ),
    (
      "条件のあるフィルターの外の行は数える",
      d => {
        d.set_auto_filter(filter(["a"])).unwrap()
        d.set_row_hidden(2, 2, true).unwrap()
        d.set_row_hidden(29, 29, true).unwrap()
      },
      ["S 1 [30]"],
    ),
    (
      "条件の無いフィルター（▼ だけ）の中の隠れは手で隠したもの",
      d => {
        d.set_auto_filter(filter([])).unwrap()
        d.set_row_hidden(2, 2, true).unwrap()
      },
      ["S 1 [3]"],
    ),
    (
      "隠れた範囲 6 つは見本 5 つ、件数は全部",
      d => {
        for r in [1, 3, 5, 7, 9, 11] {
          d.set_row_hidden(r, r, true).unwrap()
        }
      },
      ["S 6 [2,4,6,8,10]"],
    ),
  ]
  for c in cases {
    let wb = one_sheet([sc("A1", "x")], setup=c.1)
    assert_eq(only(wb, HiddenLines), c.2, msg=c.0)
  }
}

///|
test "default-sheet-name: Sheet と ASCII の数字だけの名前" {
  let cases : Array[(String, Bool)] = [
    ("Sheet1", true),
    ("sheet12", true),
    ("SHEET3", true),
    ("Sheet0", true),
    ("Sheet", false),
    ("Sheet1a", false),
    ("Sheet 1", false),
    ("Sheet１", false),
    ("MySheet1", false),
    ("売上", false),
  ]
  for c in cases {
    let wb = draft_book([(c.0, [sc("A1", "x")], _ => ())])
    let want = if c.1 { ["\{c.0} 1 []"] } else { [] }
    assert_eq(only(wb, DefaultSheetName), want, msg=c.0)
  }
}

///|
test "empty-sheet: 値も式も図も無いワークシート。シートが 1 つだけのブックとグラフのシートは出さない" {
  let filled = ("A", [sc("A1", "x")], (_ : @core.SheetDraft) => ())
  let empty = (name : String) => (name, [], (_ : @core.SheetDraft) => ())
  assert_eq(only(draft_book([filled, empty("T")]), EmptySheet), ["T 1 []"])
  assert_eq(only(draft_book([empty("T")]), EmptySheet), [])
  assert_eq(
    only(draft_book([filled, ("F", [sc("A1", "=1+1")], _ => ())]), EmptySheet),
    [],
  )
  assert_eq(
    only(
      draft_book([
        filled,
        (
          "M",
          [],
          d => d.add_merge(@core.Range::parse("A1:B1").unwrap()).unwrap(),
        ),
      ]),
      EmptySheet,
    ),
    ["M 1 []"],
  )
  assert_eq(only(draft_book([empty("T"), filled, empty("U")]), EmptySheet), [
    "T 1 []", "U 1 []",
  ])
  assert_eq(
    only(
      draft_book([filled, ("D", [], d => d.set_has_drawings(true))]),
      EmptySheet,
    ),
    [],
  )
  let chart = draft_book([filled, empty("C")])
  chart.sheet("C").unwrap().set_kind(Chart)
  assert_eq(only(chart, EmptySheet), [])
}

///|
test "number-as-text: 打ち直せば数になる文字の列。文字で持つのが正しい綴りは当てない" {
  // (名前, A2 の文字, 当たるか)。A1 は見出し
  let cases : Array[(String, String, Bool)] = [
    ("整数", "123", true),
    ("負の小数", "-1.5", true),
    ("桁区切り", "1,234", true),
    ("指数", "1e3", true),
    ("前後の空白", " 42 ", true),
    ("0", "0", true),
    ("0.5", "0.5", true),
    ("百分率", "30%", true),
    ("通貨", "$1,234", true),
    ("先頭が 0 の符号", "007", false),
    ("00", "00", false),
    ("16 桁の番号", "1234567890123456", false),
    ("15 桁は数", "123456789012345", true),
    ("末尾の 0 は有効桁に数えない", "1000000000000000000", true),
    ("小数の末尾の 0 も数えない", "1.0000000000000000", true),
    ("ハイフンを含む電話番号", "03-1234-5678", false),
    ("全角の数字", "１２３", false),
    ("文字", "abc", false),
    ("12a", "12a", false),
    ("NaN", "NaN", false),
    ("Infinity", "Infinity", false),
    ("位置の違う桁区切り", "1,23", false),
  ]
  for c in cases {
    let wb = one_sheet([sc("A1", "金額"), sc("A2", c.1)])
    let want = if c.2 { ["S A:A 1 [A2]"] } else { [] }
    assert_eq(only(wb, NumberAsText), want, msg=c.0)
  }
}

///|
test "number-as-text: 見出しが番号やコードの列、式のセル、文字の形式のセルは当てない" {
  let labels : Array[(String, Bool)] = [
    ("社員番号", false),
    ("商品コード", false),
    ("ID", false),
    ("No.", false),
    ("郵便", false),
    ("TEL", false),
    ("Item Code", false),
    ("ｉｄ", false),
    ("金額", true),
    ("Width", true),
    ("Notes", true),
    ("Hotel", true),
    ("Amount Paid", true),
  ]
  for l in labels {
    let wb = one_sheet([sc("A1", l.0), sc("A2", "123"), sc("A3", "456")])
    let want = if l.1 { ["S A:A 2 [A2:A3]"] } else { [] }
    assert_eq(only(wb, NumberAsText), want, msg=l.0)
  }
  let formula = one_sheet([sc("A1", "=\"123\"", value=Text("123"))])
  assert_eq(only(formula, NumberAsText), [])
  let text_fmt = one_sheet([])
  put(text_fmt, "A1", Text("123"), styled(text_fmt, num_fmt("@")))
  assert_eq(only(text_fmt, NumberAsText), [])
}

///|
test "padding-spaces: 文字の先頭か末尾の半角か全角の空白" {
  let cases : Array[(String, String, Bool)] = [
    ("先頭", " 売上", true),
    ("末尾", "売上 ", true),
    ("全角", "\u{3000}売上", true),
    ("両端", " a b ", true),
    ("中ほどだけ", "a b", false),
    ("空白だけ", " ", false),
    ("全角の空白だけ", "\u{3000}\u{3000}", false),
  ]
  for c in cases {
    let wb = one_sheet([sc("B2", c.1)])
    let want = if c.2 { ["S B:B 1 [B2]"] } else { [] }
    assert_eq(only(wb, PaddingSpaces), want, msg=c.0)
  }
  let formula = one_sheet([sc("B2", "=\" a\"", value=Text(" a"))])
  assert_eq(only(formula, PaddingSpaces), [])
}

///|
test "leading-decimal-point: 1 未満の絶対値を、整数の部分に 0 を出さずに見せるセル" {
  // (名前, 値, 表示の形式, 当たるか)
  let cases : Array[(String, Double, String, Bool)] = [
    ("#.00", 0.5, "#.00", true),
    (".00 の負の数", -0.25, ".00", true),
    ("#,###.##", 0.75, "#,###.##", true),
    ("0.00", 0.5, "0.00", false),
    ("General", 0.5, "General", false),
    ("日付", 0.5, "yyyy/mm/dd", false),
    ("1", 1.0, "#.00", false),
    ("0", 0.0, "#.00", false),
    ("1.5", 1.5, "#.00", false),
  ]
  for c in cases {
    let wb = one_sheet([])
    put(wb, "C2", Number(c.1), styled(wb, num_fmt(c.2)))
    let want = if c.3 { ["S C:C 1 [C2]"] } else { [] }
    assert_eq(only(wb, LeadingDecimalPoint), want, msg=c.0)
  }
  // 列ごとに 1 件で、続いたセルを範囲にまとめる
  let wb = one_sheet([])
  let s = styled(wb, num_fmt("#.00"))
  for at in ["C2", "C3", "C5", "E2"] {
    put(wb, at, Number(0.5), s)
  }
  assert_eq(only(wb, LeadingDecimalPoint), [
    "S C:C 3 [C2:C3,C5]", "S E:E 1 [E2]",
  ])
}

///|
test "missing-thousands-separator: 1000 以上の数に桁区切りが無い。年の列は外す" {
  // (名前, 値, 表示の形式, 当たるか)
  let cases : Array[(String, Double, String, Bool)] = [
    ("General", 1000.0, "General", true),
    ("負の数", -1000.0, "0", true),
    ("0.00", 12345.6, "0.00", true),
    ("単位を書いた形式", 5000.0, "0\"円\"", true),
    ("999.99", 999.99, "General", false),
    ("桁区切り", 1000.0, "#,##0", false),
    ("日付", 45000.0, "yyyy/mm/dd", false),
    ("百分率", 1000.0, "0%", false),
    ("指数", 1000.0, "0.00E+00", false),
  ]
  for c in cases {
    let wb = one_sheet([])
    put(wb, "B2", Number(c.1), styled(wb, num_fmt(c.2)))
    let want = if c.3 { ["S B:B 1 [B2]"] } else { [] }
    assert_eq(only(wb, MissingThousandsSeparator), want, msg=c.0)
  }
  // (名前, 列の値, 期待)
  let years : Array[(String, Array[Double], Array[String])] = [
    ("年だけ", [1900.0, 2100.0], []),
    ("1899", [1899.0], ["S B:B 1 [B2]"]),
    ("2101", [2101.0], ["S B:B 1 [B2]"]),
    ("小数", [2000.5], ["S B:B 1 [B2]"]),
    ("年と金額", [2000.0, 15000.0], ["S B:B 2 [B2:B3]"]),
  ]
  for c in years {
    let wb = one_sheet([])
    for i, v in c.1 {
      put(wb, "B\{i + 2}", Number(v), 0)
    }
    assert_eq(only(wb, MissingThousandsSeparator), c.2, msg=c.0)
  }
}

///|
test "unit-in-cell: 列に同じ単位の「数＋単位」の文字が 2 つ以上" {
  // (名前, 列の文字, 期待)
  let cases : Array[(String, Array[String], Array[String])] = [
    ("円", ["100円", "200円"], ["S A:A 2 [A1:A2] 円"]),
    ("空白を挟んだ kg", ["5 kg", "7 kg"], ["S A:A 2 [A1:A2] kg"]),
    ("空白を挟んだ %", ["30 %", "40 %"], ["S A:A 2 [A1:A2] %"]),
    ("1 つだけ", ["100円"], []),
    ("一覧に無い語", ["100ほど", "200ほど"], []),
    ("空白の無い % は数", ["30%", "40%"], []),
    ("混ざれば多い方", ["1円", "2円", "3kg"], ["S A:A 2 [A1:A2] 円"]),
    ("どの単位も 1 つ", ["1円", "2kg"], []),
    (
      "同じ数なら単位の一覧の先",
      ["1kg", "2kg", "3円", "4円"],
      ["S A:A 2 [A3:A4] 円"],
    ),
  ]
  for c in cases {
    let wb = one_sheet(c.1.mapi((i, t) => sc("A\{i + 1}", t)))
    assert_eq(only(wb, UnitInCell), c.2, msg=c.0)
  }
}

///|
test "italic-or-underline: 値か式のあるセルで斜体のもの" {
  let italic = { ..@core.FormatPatch::none(), italic: Some(true), }
  let bold = { ..@core.FormatPatch::none(), bold: Some(true), }
  let wb = one_sheet([])
  put(wb, "A1", Text("注"), styled(wb, italic))
  put(wb, "B1", Number(1.0), styled(wb, italic))
  put(wb, "C1", Empty, styled(wb, italic))
  put(wb, "D1", Text("太字"), styled(wb, bold))
  put(wb, "E1", Text("ふつう"), 0)
  assert_eq(only(wb, ItalicOrUnderline), ["S 2 [A1:B1]"])
}

///|
/// ブックの S の at に、式 formula（= を付けない）と書式 style のセルを書く。
fn put_formula(
  wb : @core.Workbook,
  at : String,
  formula : String,
  style : Int32,
) -> Unit {
  let w = wb.setup_writer()
  w.set(
    wb.sheet("S").unwrap(),
    @core.CellRef::parse(at).unwrap(),
    @core.Cell::new(
      Text("表示"),
      formula=@core.Formula::normal(formula),
      style~,
    ),
  )
  |> ignore
}

///|
test "unstyled-link: いちばん外が HYPERLINK の式か、ハイパーリンクの部品の中の、下線の無い値のセル" {
  let underline = { ..@core.FormatPatch::none(), underline: Some(true), }
  let blue = {
    ..@core.FormatPatch::none(),
    font_color: Some(SetColor(Rgb(0xFF0563C1))),
  }
  let wb = one_sheet([])
  let u = styled(wb, underline)
  // 1 行目: 式。A1 は書式なし、B1 は括弧で包んだ式、C1 は下線あり、D1 は青だけ（下線なし）、E1 は IF の中の HYPERLINK
  put_formula(wb, "A1", "HYPERLINK(\"https://example.com\",\"表示\")", 0)
  put_formula(wb, "B1", "(HYPERLINK(\"#S!A9\"))", 0)
  put_formula(wb, "C1", "HYPERLINK(\"https://example.com\")", u)
  put_formula(wb, "D1", "HYPERLINK(\"https://example.com\")", styled(wb, blue))
  put_formula(wb, "E1", "IF(TRUE,HYPERLINK(\"https://example.com\"))", 0)
  // 3 行目: 部品のリンク。A3 は書式なし、B3 は下線あり、C3 は部品の範囲の中で値が無い
  put(wb, "A3", Text("資料"), 0)
  put(wb, "B3", Text("資料"), u)
  put(wb, "C3", Empty, 0)
  // 5 行目: リンクでない。A5 は下線だけ、B5 は URL の文字
  put(wb, "A5", Text("強調"), u)
  put(wb, "B5", Text("https://example.com"), 0)
  let links = [(@core.Range::parse("A3:C3").unwrap(), "#S!A1")]
  assert_eq(only(wb, UnstyledLink, links~), ["S 4 [A1:B1,D1,A3]"])
  // 部品の範囲がセルの数より大きい（値のセルを範囲と比べる側）。範囲の中の、下線の無い値のセルが全部リンク
  // （E1 の IF の中の HYPERLINK と B5 の URL の文字も、部品の中なので入る）
  let wide = [(@core.Range::parse("A1:Z1000").unwrap(), "#S!A1")]
  assert_eq(only(wb, UnstyledLink, links=wide), ["S 6 [A1:B1,D1:E1,A3,B5]"])
  // 部品を渡さなければ、部品のリンクは見えない
  assert_eq(only(wb, UnstyledLink), ["S 3 [A1:B1,D1]"])
  // 機械に渡す表（data）の既定には入らない
  assert_eq(@view.CheckRule::UnstyledLink.spec().profiles, [
    @view.Profile::Report,
  ])
}

///|
/// 罫線 b の書式の番号を足す。
fn bordered(wb : @core.Workbook, b : @core.Border) -> Int32 {
  let st = wb.styles
  st.borders.push(b)
  st.cell_formats.push(@core.CellFormat::new(border_id=st.borders.length() - 1))
  st.cell_formats.length() - 1
}

///|
test "heavy-borders: 太い線の辺のあるセル" {
  let side = (s : @core.LineStyle) => {
    Some(@core.BorderSide::{ style: s, color: None, })
  }
  let heavy : Array[@core.LineStyle] = [
    Medium,
    Thick,
    Double,
    MediumDashed,
    MediumDashDot,
    MediumDashDotDot,
    SlantDashDot,
  ]
  let thin : Array[@core.LineStyle] = [
    Thin,
    Hair,
    Dotted,
    Dashed,
    DashDot,
    DashDotDot,
  ]
  for i, s in heavy {
    let wb = one_sheet([])
    put(
      wb,
      "B2",
      Text("x"),
      bordered(wb, { ..@core.Border::none(), bottom: side(s), }),
    )
    assert_eq(only(wb, HeavyBorders), ["S 1 [B2]"], msg="#\{i}")
  }
  for i, s in thin {
    let wb = one_sheet([])
    put(
      wb,
      "B2",
      Text("x"),
      bordered(wb, { ..@core.Border::none(), bottom: side(s), }),
    )
    assert_eq(only(wb, HeavyBorders), [], msg="#\{i}")
  }
}

///|
test "heavy-borders: 値のあるセル 20 以上の 9 割以上が 4 辺とも線なら格子" {
  let side = Some(@core.BorderSide::{ style: Thin, color: None, })
  let boxed : @core.Border = {
    left: side,
    right: side,
    top: side,
    bottom: side,
  }
  let three : @core.Border = { ..boxed, bottom: None, }
  // (名前, 値のあるセルの数, 4 辺とも線のセルの数, 格子か)
  let cases : Array[(String, Int32, Int32, Bool)] = [
    ("20 のうち 18（9 割ちょうど）", 20, 18, true),
    ("20 のうち 17", 20, 17, false),
    ("19 の全部", 19, 19, false),
  ]
  for c in cases {
    let wb = one_sheet([])
    let b = bordered(wb, boxed)
    let t = bordered(wb, three)
    // 1 行おきに置き、隣のセルの辺が混ざらないようにする
    for i = 0; i < c.1; i = i + 1 {
      put(wb, "A\{i * 2 + 1}", Number(1.0), if i < c.2 { b } else { t })
    }
    let got = only(wb, HeavyBorders)
    assert_eq(got.length(), if c.3 { 1 } else { 0 }, msg=c.0)
  }
  // 隣のセルの向かいの辺も数える（A1 の下の辺は A2 の上の辺が引く）
  let wb = one_sheet([])
  let top_only = bordered(wb, { ..boxed, bottom: None, })
  let all = bordered(wb, boxed)
  for i = 0; i < 20; i = i + 1 {
    put(wb, "A\{i + 1}", Number(1.0), if i < 19 { top_only } else { all })
  }
  assert_eq(only(wb, HeavyBorders), ["S 20 [A1,A2,A3,A4,A5]"])
}

///|
test "low-contrast: 文字と塗りのコントラスト比が 3:1 より小さいセル" {
  let st_with = (wb : @core.Workbook, fg : @core.Color?, fill : @core.Fill) => {
    let st = wb.styles
    st.fonts.push({ ..@core.Font::default(), color: fg, })
    st.fills.push(fill)
    st.cell_formats.push(
      @core.CellFormat::new(
        font_id=st.fonts.length() - 1,
        fill_id=st.fills.length() - 1,
      ),
    )
    st.cell_formats.length() - 1
  }
  // (名前, 文字の色, 塗り, 当たるか)
  let cases : Array[(String, @core.Color?, @core.Fill, Bool)] = [
    ("白の文字に塗りなし", Some(Rgb(0xFFFFFFFF)), NoFill, true),
    ("薄い灰 #CCCCCC に塗りなし", Some(Rgb(0xFFCCCCCC)), NoFill, true),
    // #959595 は白に 2.99:1、#949494 は 3.03:1
    ("閾値のすぐ下", Some(Rgb(0xFF959595)), NoFill, true),
    ("閾値のすぐ上", Some(Rgb(0xFF949494)), NoFill, false),
    ("自動の文字に塗りなし", None, NoFill, false),
    ("黒の文字に黄の塗り", Some(Auto), Solid(Rgb(0xFFFFFF00)), false),
    ("番号の色 9（白）に塗りなし", Some(Indexed(9)), NoFill, true),
    ("範囲の外のテーマの番号", Some(Theme(99, 0.0)), NoFill, false),
    ("模様の塗り", Some(Rgb(0xFFFFFFFF)), Other("gray125"), false),
  ]
  for c in cases {
    let wb = one_sheet([])
    put(wb, "A1", Text("x"), st_with(wb, c.1, c.2))
    let want = if c.3 { ["S 1 [A1]"] } else { [] }
    assert_eq(only(wb, LowContrast), want, msg=c.0)
  }
  // 値の無いセルは見ない
  let wb = one_sheet([])
  put(wb, "A1", Empty, st_with(wb, Some(Rgb(0xFFFFFFFF)), NoFill))
  assert_eq(only(wb, LowContrast), [])
}

///|
test "to_json: シートの単位は count と samples、列の単位は C:C、隠れは行と列の名前" {
  let h : @view.SheetHits = {
    sheet: "S",
    count: 3,
    samples: [@core.Range::parse("A1:C1").unwrap()],
  }
  let c : @view.ColumnHits = {
    sheet: "S",
    col: 2,
    count: 2,
    samples: [@core.Range::parse("C2:C3").unwrap()],
  }
  let cases : Array[(@view.Suggestion, Json)] = [
    (
      MergedCells(h),
      {
        "rule": "merged-cells",
        "sheet": "S",
        "count": 3,
        "samples": ["A1:C1"],
        "fix": "propose",
      },
    ),
    (
      HiddenLines(sheet="S", count=4, lines=["3:5", "C"]),
      {
        "rule": "hidden-lines",
        "sheet": "S",
        "count": 4,
        "samples": ["3:5", "C"],
        "fix": "propose",
      },
    ),
    (
      DefaultSheetName(sheet="Sheet1"),
      {
        "rule": "default-sheet-name",
        "sheet": "Sheet1",
        "count": 1,
        "samples": [],
        "fix": "propose",
      },
    ),
    (
      NumberAsText(c),
      {
        "rule": "number-as-text",
        "sheet": "S",
        "at": "C:C",
        "count": 2,
        "samples": ["C2:C3"],
        "fix": "fix-values",
      },
    ),
    (
      UnitInCell(c, unit="円"),
      {
        "rule": "unit-in-cell",
        "sheet": "S",
        "at": "C:C",
        "count": 2,
        "samples": ["C2:C3"],
        "unit": "円",
        "fix": "propose",
      },
    ),
    (
      HeavyBorders(h),
      {
        "rule": "heavy-borders",
        "sheet": "S",
        "count": 3,
        "samples": ["A1:C1"],
        "fix": "fix",
      },
    ),
  ]
  for x in cases {
    assert_eq(x.0.to_json(), x.1)
  }
}

///|
test "並び: シートの単位を頭に規則の順、列の単位を列の順に。上限は規則ごと" {
  let filled = ("A", [sc("A1", "x")], (_ : @core.SheetDraft) => ())
  let wb = draft_book([
    (
      "Sheet1",
      [sc("A1", "1"), sc("A2", "2"), sc("C1", " a"), sc("B1", "12")],
      d => d.add_merge(@core.Range::parse("E1:F1").unwrap()).unwrap(),
    ),
    filled,
    ("T", [], _ => ()),
    ("U", [], _ => ()),
    ("V", [], _ => ()),
  ])
  let options : @view.CheckOptions = {
    ..@view.CheckOptions::default(),
    profile: Data,
    limit: 2,
  }
  let got = @view.suggestions(hyperlinks=_ => [], wb, options)
  assert_eq(
    got.found.map(s => {
      guard s.to_json() is Object(o) &&
        o.get("rule") is Some(String(r)) &&
        o.get("sheet") is Some(String(sh)) else {
        return "?"
      }
      match o.get("at") {
        Some(String(at)) => "\{r} \{sh}!\{at}"
        _ => "\{r} \{sh}"
      }
    }),
    [
      "merged-cells Sheet1", "default-sheet-name Sheet1", "number-as-text Sheet1!A:A",
      "number-as-text Sheet1!B:B", "padding-spaces Sheet1!C:C", "empty-sheet T",
      "empty-sheet U",
    ],
  )
  assert_eq(got.summary.filter(p => p.0 is (EmptySheet | NumberAsText)), [
    (EmptySheet, 3),
    (NumberAsText, 2),
  ])
  assert_eq(got.truncated, true)
}

///|
/// number-in-text-column のテストの、列 A の上から 1 つのセル。
priv enum ColCell {
  /// 文字
  T(String)
  /// 揃えが標準の数
  N(Double)
  /// 右揃えの数
  R(Double)
  /// 日付の形式の数
  D(Double)
  /// 式とその結果
  F(String, @core.Value)
  /// 真偽かエラー
  V(@core.Value)
  /// セルが無い
  Blank
  /// 書式だけのセル（値も式も無い）
  StyleOnly
}

///|
/// 列 col に cells を上から並べたシート S のブック。setup で下書きに隠れと結合を書く。
fn column_book(
  wb_cols : Array[(String, Array[ColCell])],
  setup~ : (@core.SheetDraft) -> Unit = _ => (),
) -> @core.Workbook {
  let formulas = []
  for col in wb_cols {
    for i, c in col.1 {
      if c is F(f, v) {
        formulas.push(sc("\{col.0}\{i + 1}", "=" + f, value=v))
      }
    }
  }
  let wb = one_sheet(formulas, setup~)
  let right = styled(wb, {
    ..@core.FormatPatch::none(),
    horizontal: Some(@core.HAlign::Right),
  })
  let left = styled(wb, {
    ..@core.FormatPatch::none(),
    horizontal: Some(@core.HAlign::Left),
  })
  let date = styled(wb, num_fmt("yyyy/mm/dd"))
  for col in wb_cols {
    for i, c in col.1 {
      let at = "\{col.0}\{i + 1}"
      match c {
        T(t) => put(wb, at, Text(t), 0)
        N(n) => put(wb, at, Number(n), 0)
        R(n) => put(wb, at, Number(n), right)
        D(n) => put(wb, at, Number(n), date)
        V(v) => put(wb, at, v, 0)
        StyleOnly => put(wb, at, Empty, left)
        F(_, _) | Blank => ()
      }
    }
  }
  wb
}

///|
test "number-in-text-column: 空のセルで区切った連なりで文字が数より多ければ、揃えが標準の数を当てる" {
  let hide_row = (r : Int32) => {
    (d : @core.SheetDraft) => d.set_row_hidden(r - 1, r - 1, true).unwrap()
  }
  let cases : Array[
    (String, Array[ColCell], (@core.SheetDraft) -> Unit, Array[String]),
  ] = [
    // 見出しも数える。見出しを外すと文字 1 と数 1 で当たらない
    (
      "文字 2 と数 1",
      [T("品名"), T("a"), N(1.0)],
      _ => (),
      ["S A:A 1 [A3]"],
    ),
    (
      "文字 2 と数 2 は同じ数",
      [T("品名"), T("a"), N(1.0), N(2.0)],
      _ => (),
      [],
    ),
    (
      "縦に積んだ 2 つの表の、下の数の表は当たらない",
      [
        T("品名"),
        T("りんご"),
        T("みかん"),
        Blank,
        T("金額"),
        N(100.0),
        N(200.0),
      ],
      _ => (),
      [],
    ),
    (
      "空の行を除いて詰めれば、1 つの連なりで当たる",
      [
        T("品名"),
        T("りんご"),
        T("みかん"),
        T("金額"),
        N(100.0),
        N(200.0),
      ],
      _ => (),
      ["S A:A 2 [A5:A6]"],
    ),
    (
      "上の文字の表の数だけ当たる",
      [T("品名"), T("りんご"), N(5.0), Blank, T("金額"), N(100.0)],
      _ => (),
      ["S A:A 1 [A3]"],
    ),
    (
      "書式だけのセルは空で区切る",
      [T("a"), T("b"), StyleOnly, N(1.0)],
      _ => (),
      [],
    ),
    (
      "=\"\" の式は空でなく文字",
      [T("a"), F("\"\"", Text("")), N(1.0)],
      _ => (),
      ["S A:A 1 [A3]"],
    ),
    (
      "隠した行の文字は数えない",
      [T("a"), T("b"), N(1.0)],
      hide_row(2),
      [],
    ),
    (
      "隠した空の行では区切らない",
      [T("a"), T("b"), Blank, N(1.0)],
      hide_row(3),
      ["S A:A 1 [A4]"],
    ),
    (
      "結合の中の空では区切らない",
      [T("a"), T("b"), Blank, N(1.0)],
      d => d.add_merge(@core.Range::parse("A2:A3").unwrap()).unwrap(),
      ["S A:A 1 [A4]"],
    ),
    (
      "隠した列は見ない",
      [T("品名"), T("a"), N(1.0)],
      d => d.set_column_hidden(0, 0, true).unwrap(),
      [],
    ),
    // 数に数えなければ 2 対 1 で当たる
    (
      "数に読める文字は数に数える",
      [T("a"), T("b"), T("123"), N(1.0)],
      _ => (),
      [],
    ),
    (
      "列をまたぐ結合の左上の数は、ほかの列を区切らない",
      [T("a"), N(1.0), T("b")],
      d => d.add_merge(@core.Range::parse("A2:C2").unwrap()).unwrap(),
      ["S A:A 1 [A2]"],
    ),
    // 文字に数えれば 2 対 1 で当たる
    (
      "数に読める文字は文字に数えない",
      [T("a"), T("123"), N(1.0)],
      _ => (),
      [],
    ),
    (
      "真偽とエラーは数えず、区切りにもしない",
      [T("a"), T("b"), V(Bool(true)), V(Error(NA)), N(1.0), N(2.0)],
      _ => (),
      [],
    ),
    (
      "真偽を挟んでも同じ連なり",
      [T("a"), T("b"), V(Bool(true)), N(1.0)],
      _ => (),
      ["S A:A 1 [A4]"],
    ),
    (
      "式の結果の文字と数も数える",
      [F("\"x\"", Text("x")), F("\"y\"", Text("y")), F("1+1", Number(2.0))],
      _ => (),
      ["S A:A 1 [A3]"],
    ),
    ("日付も数", [T("a"), T("b"), D(45000.0)], _ => (), ["S A:A 1 [A3]"]),
    (
      "右揃えの数は当てない",
      [T("a"), T("b"), T("c"), R(1.0), N(2.0)],
      _ => (),
      ["S A:A 1 [A5]"],
    ),
    (
      "右揃えの数も数には数える",
      [T("a"), T("b"), R(1.0), N(2.0)],
      _ => (),
      [],
    ),
  ]
  for c in cases {
    let wb = column_book([("A", c.1)], setup=c.2)
    assert_eq(only(wb, NumberInTextColumn), c.3, msg=c.0)
  }
  // 件数と見本は列ごとに 1 件、列の順
  let wb = column_book([
    (
      "A",
      [T("a"), T("b"), T("c"), T("d"), T("e"), N(1.0), N(2.0), T("f"), N(3.0)],
    ),
    ("C", [T("a"), T("b"), N(1.0)]),
  ])
  assert_eq(only(wb, NumberInTextColumn), ["S A:A 3 [A6:A7,A9]", "S C:C 1 [C3]"])
}

///|
/// doubled-bottom-border のテストの行の書式。D は左の細い線だけ（下の辺なし）、T は左と下の細い線、L は左の細い線と
/// 下の中の線（閉じの線）、M は L に表示の形式を足したもの、H は L の右にも線のある見出し。
fn bottom_styles(wb : @core.Workbook) -> Map[String, Int32] {
  let side = (s : @core.LineStyle) => {
    Some(@core.BorderSide::{ style: s, color: None, })
  }
  let left = { ..@core.Border::none(), left: side(Thin), }
  let l = bordered(wb, { ..left, bottom: side(Medium), })
  {
    "D": bordered(wb, left),
    "T": bordered(wb, { ..left, bottom: side(Thin), }),
    "L": l,
    "M": wb.styles.with_format(l, num_fmt("0.00")).unwrap().value,
    "H": bordered(wb, { ..left, right: side(Thin), bottom: side(Medium), }),
  }
}

///|
/// 1 行目から rows の順に、A 列（cols が 2 なら A と B）へ書式の名前の行を書いたブック。
fn bottom_book(rows : Array[String], cols~ : Int32 = 1) -> @core.Workbook {
  let wb = one_sheet([])
  let st = bottom_styles(wb)
  for r, kinds in rows {
    for c in 0..<cols {
      let k = kinds.get_char(c.min(kinds.length() - 1)).unwrap().to_string()
      let at = @core.CellRef::{ row: r, col: c, }.to_a1()
      put(wb, at, Text("x"), st.get(k).unwrap())
    }
  }
  wb
}

///|
test "doubled-bottom-border: 同じ書式の 2 行の上の行に、内側と違う閉じの線がある" {
  let cases : Array[(String, Array[String], Array[String])] = [
    (
      "内側に線の無い表の閉じの線が 2 本",
      ["D", "D", "L", "L"],
      ["S 3:3 1 [A3]"],
    ),
    ("内側が細い線", ["T", "T", "L", "L"], ["S 3:3 1 [A3]"]),
    (
      "足した行に表示の形式が付いても当たる",
      ["D", "L", "M"],
      ["S 2:2 1 [A2]"],
    ),
    (
      "3 行続くと、最後の行のほかを全部当てる",
      ["D", "L", "L", "L"],
      ["S 2:2 1 [A2]", "S 3:3 1 [A3]"],
    ),
    ("1 行目は当たらない", ["L", "L"], []),
    ("下の行の書式が違う", ["D", "L", "D"], []),
    ("全部の行に同じ下線", ["T", "T", "T"], []),
    ("下の辺の無い行は当たらない", ["D", "D", "D"], []),
    (
      "見出しの下の最初のデータ行は当たらない",
      ["H", "T", "T", "L"],
      [],
    ),
    ("閉じの線が 1 本なら当たらない", ["D", "D", "L"], []),
  ]
  for c in cases {
    let (name, rows, want) = c
    assert_eq(only(bottom_book(rows), DoubledBottomBorder), want, msg=name)
  }
  // 1 行の中で当たる列は横に続いた範囲にまとめ、行の単位で 1 件
  assert_eq(
    only(bottom_book(["DD", "LL", "LL"], cols=2), DoubledBottomBorder),
    ["S 2:2 2 [A2:B2]"],
  )
  // A は当たり B は当たらない（B は下の行の書式が違う）
  assert_eq(
    only(bottom_book(["DD", "LL", "LD"], cols=2), DoubledBottomBorder),
    ["S 2:2 1 [A2]"],
  )
  let wb = bottom_book(["D", "L", "L"])
  let found = @view.suggestions(hyperlinks=_ => [], wb, {
      ..@view.CheckOptions::default(),
      rules: [DoubledBottomBorder],
      no_rules: [InconsistentFormula, OmitsAdjacent],
    }).found
  assert_eq(found.map(s => s.to_json()), [
    {
      "rule": "doubled-bottom-border",
      "sheet": "S",
      "at": "2:2",
      "count": 1,
      "samples": ["A2"],
      "fix": "fix",
    },
  ])
}
