///|
/// fix のテストのブック。Zeta の A3 に数に読める文字、A4 に空白付きの文字、D1 に A3 を読む SUM、E1 に斜体の文字。
fn fix_state() -> State {
  let s = write_state()
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  let put = (a : String, cell : @core.Cell) => {
    s.calc.set_cell("Zeta", at(a), cell) |> ignore
  }
  put("A3", @core.Cell::new(Text("1,234")))
  put("A4", @core.Cell::new(Text(" x ")))
  put("D1", @core.Cell::new(Empty, formula=@core.Formula::normal("SUM(A3)")))
  let italic = s.book.styles
    .with_format(0, { ..@core.FormatPatch::none(), italic: Some(true), })
    .unwrap()
  put("E1", @core.Cell::new(Text("注"), style=italic.value))
  s
}

///|
/// 返事は、画面が読む @view.FixReply で読み戻して同じになることも確かめる。
fn fix_send(s : State, e : Edits, body : String) -> (Int32, Json, Bool) raise {
  let (status, reply, changed) = parts_of(
    handle_fix(s, e, body, writer=Agent),
    e,
  )
  if status == 200 {
    assert_eq(@view.FixReply::of_json(reply).map(r => r.to_json()), Ok(reply))
  }
  (status, reply, changed)
}

///|
/// fixed の各項目の `規則 番地`。
fn fixed_ats(reply : Json) -> Array[String] {
  match get(reply, "fixed") {
    Array(list) =>
      list.map(f => {
        let rules = match get(f, "rules") {
          Array(rs) =>
            rs
            .map(r => {
              guard r is String(n) else { "?" }
              n
            })
            .join(",")
          _ => "?"
        }
        guard get(f, "at") is String(a) else { return "?" }
        "\{rules} \{a}"
      })
    _ => []
  }
}

///|
test "POST /api/fix: 値と書式を 1 つの版で直し、値を読む式も直した値で計算し直す" {
  let s = fix_state()
  let e = Edits::new()
  assert_eq(shown(s, "Zeta", "D1"), "0")
  let (status, reply, changed) = fix_send(
    s, e, "{\"sheet\":\"Zeta\",\"rules\":[\"number-as-text\",\"padding-spaces\",\"italic-or-underline\"]}",
  )
  assert_eq(status, 200, msg=reply.stringify())
  assert_true(changed)
  assert_eq(e.version.now, 1)
  assert_eq(fixed_ats(reply), [
    "italic-or-underline E1", "number-as-text A3", "padding-spaces A4",
  ])
  assert_eq(get(reply, "sheet"), "Zeta")
  assert_eq(entry_at(s, "Zeta", "A3"), Value(Number(1234.0)))
  assert_eq(entry_at(s, "Zeta", "A4"), Value(Text("x")))
  assert_eq(shown(s, "Zeta", "D1"), "1234")
  let italic_now = s.book.styles.cell_formats[style_at(s, "E1").unwrap()]
  assert_false(s.book.styles.fonts[italic_now.font_id].italic)
  // 値の直しはエージェントの書き込みとして記録に入る
  let (agent, _) = logs_of(s, e, "")
  assert_true(agent.contains("\"A3\""), msg=agent)
  // 直した後は同じ規則で当たらず、2 回目は何も直さず版を上げない
  let (status, reply, changed) = fix_send(
    s, e, "{\"sheet\":\"Zeta\",\"rules\":[\"number-as-text\",\"padding-spaces\",\"italic-or-underline\"]}",
  )
  assert_eq((status, changed, e.version.now), (200, false, 1))
  assert_eq(get(reply, "fixed"), [])
}

///|
test "POST /api/fix: dry_run は版もブックも書式の表も変えず、続けて当てると同じ直しを返す" {
  let s = fix_state()
  let e = Edits::new()
  let formats = s.book.styles.cell_formats.length()
  let body = "{\"rules\":[\"number-as-text\",\"italic-or-underline\"],\"dry_run\":true}"
  let (status, dry, changed) = fix_send(s, e, body)
  assert_eq((status, changed, e.version.now), (200, false, 0))
  assert_eq(get(dry, "dry_run"), Json::boolean(true))
  assert_eq(entry_at(s, "Zeta", "A3"), Value(Text("1,234")))
  assert_eq(s.book.styles.cell_formats.length(), formats)
  let (_, applied, _) = fix_send(
    s, e, "{\"rules\":[\"number-as-text\",\"italic-or-underline\"]}",
  )
  assert_eq(fixed_ats(applied), fixed_ats(dry))
}

///|
test "POST /api/fix: 断るときは何も変えない" {
  let cases : Array[(String, String, Int32)] = [
    ("直せない規則", "{\"rules\":[\"merged-cells\"]}", 400),
    ("直し方を出さない規則", "{\"rules\":[\"too-many-lines\"]}", 400),
    ("知らない規則", "{\"rules\":[\"nope\"]}", 400),
    ("空の規則", "{\"rules\":[]}", 400),
    (
      "知らないシート", "{\"sheet\":\"X\",\"rules\":[\"padding-spaces\"]}",
      404,
    ),
    (
      "今より新しい base", "{\"rules\":[\"padding-spaces\"],\"base\":5}", 400,
    ),
  ]
  for c in cases {
    let s = fix_state()
    let e = Edits::new()
    let (status, _, changed) = fix_send(s, e, c.1)
    assert_eq((status, changed, e.version.now), (c.2, false, 0), msg=c.0)
    assert_eq(entry_at(s, "Zeta", "A4"), Value(Text(" x ")), msg=c.0)
  }
}

///|
test "POST /api/fix: styles.xml の無いブックは、書式の直しを含めば 409 で値も直さず、値だけなら直す" {
  let rows = "<row r=\"1\"><c r=\"A1\" t=\"inlineStr\"><is><t> x </t></is></c><c r=\"B1\"><v>12345</v></c></row>"
  let (s, _) = file_state(rows)
  let e = Edits::new()
  let (status, _, changed) = fix_send(
    s, e, "{\"rules\":[\"padding-spaces\",\"missing-thousands-separator\"]}",
  )
  assert_eq((status, changed, e.version.now), (409, false, 0))
  assert_eq(entry_at(s, "S", "A1"), Value(Text(" x ")))
  let (status, _, changed) = fix_send(s, e, "{\"rules\":[\"padding-spaces\"]}")
  assert_eq((status, changed, e.version.now), (200, true, 1))
  assert_eq(entry_at(s, "S", "A1"), Value(Text("x")))
}

///|
test "POST /api/fix: シートをまたいで表示の形式と罫線を直し、style_before を format の restore に渡すと戻る" {
  let s = fix_state()
  let e = Edits::new()
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  let st = s.book.styles
  st.borders.push({
    ..@core.Border::none(),
    bottom: Some({ style: Medium, color: None, }),
  })
  st.cell_formats.push(@core.CellFormat::new(border_id=st.borders.length() - 1))
  let medium = st.cell_formats.length() - 1
  s.calc.set_cell("Zeta", at("F1"), @core.Cell::new(Number(12345.0))) |> ignore
  s.calc.set_cell("Zeta", at("G1"), @core.Cell::new(Text("計"), style=medium))
  |> ignore
  s.calc.set_cell("Alpha", at("B5"), @core.Cell::new(Text(" y"))) |> ignore
  let (status, reply, changed) = fix_send(
    s, e, "{\"rules\":[\"padding-spaces\",\"missing-thousands-separator\",\"heavy-borders\"]}",
  )
  assert_eq(
    (status, changed, e.version.now),
    (200, true, 1),
    msg=reply.stringify(),
  )
  // 並びはシートの順、番地の順（dry_run と同じ計画の順）
  assert_eq(fixed_ats(reply), [
    "missing-thousands-separator F1", "heavy-borders G1", "padding-spaces A4", "padding-spaces B5",
  ])
  assert_eq(get(reply, "sheet"), "Zeta")
  assert_eq(get(reply, "failed"), [])
  assert_eq(shown(s, "Zeta", "F1"), "12,345")
  assert_eq(entry_at(s, "Alpha", "B5"), Value(Text("y")))
  let g1 = st.cell_formats[style_at(s, "G1").unwrap()]
  assert_eq(
    st.borders[g1.border_id].bottom,
    Some({ style: Thin, color: None, }),
  )
  // F1 の書式を、返事の style_before と style_after で戻す
  guard get(reply, "fixed") is Array([f1, ..]) else { fail("fixed が無い") }
  let restore = "{\"sheet\":\"Zeta\",\"restore\":[{\"at\":\"F1\",\"style\":\{get(f1, "style_before").stringify()},\"expect\":\{get(f1, "style_after").stringify()}}]}"
  let (status, _, _) = parts_of(handle_format(s, e, restore), e)
  assert_eq(status, 200)
  assert_eq(shown(s, "Zeta", "F1"), "12345")
}

///|
/// 段 C の直しのテストのブック。Zeta の G 列は幅 120 で長い文字（G1）、H3 は右に値のある長い文字、9 行目は手で決めた
/// 高さ 80 の 1 行の行、J5 は 3 行に折り返す文字で、隣の K5 は下揃え。
fn layout_state() -> State {
  let s = write_state()
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  let put = (a : String, cell : @core.Cell) => {
    s.calc.set_cell("Zeta", at(a), cell) |> ignore
  }
  let zen = (n : Int32) => String::make(n, 'あ')
  let wrap = s.book.styles
    .with_format(0, { ..@core.FormatPatch::none(), wrap: Some(true), })
    .unwrap()
  put("G1", @core.Cell::new(Text(zen(40))))
  put("H3", @core.Cell::new(Text(zen(8))))
  put("I3", @core.Cell::new(Text("x")))
  put("G9", @core.Cell::new(Text("y")))
  put("J5", @core.Cell::new(Text(zen(15)), style=wrap.value))
  put("K5", @core.Cell::new(Text("z")))
  let sheet = s.book.sheet("Zeta").unwrap()
  sheet
  .set_sizes([
    ColumnWidth(min=6, max=6, width=Some(120.0)),
    RowHeight(first=8, last=8, height=Some(Custom(80.0))),
  ])
  .unwrap()
  s
}

///|
/// 段 C の直せる 4 規則の check の件数（report の閾値は既定）。
fn layout_left(s : State) -> Array[Int32] {
  let options : @view.CheckOptions = {
    ..@view.CheckOptions::default(),
    profile: Report,
  }
  let found = @view.suggestions(hyperlinks=_ => [], s.book, options)
  ["column-too-wide", "row-height-off", "text-clipped", "wrap-bottom-aligned"].map(n => {
      found.summary
      .iter()
      .find_first(p => p.0.spec().name == n)
      .map(p => p.1)
      .unwrap_or(-1)
    },
  )
}

///|
test "POST /api/fix: 段 C の 4 規則を 1 つの版で直すと、check に残らず、2 回目は何も直さない" {
  let s = layout_state()
  let e = Edits::new()
  assert_eq(layout_left(s).map(n => n > 0), [true, true, true, true])
  let body = "{\"sheet\":\"Zeta\",\"rules\":[\"column-too-wide\",\"row-height-off\",\"text-clipped\",\"wrap-bottom-aligned\"]"
  let (status, dry, changed) = fix_send(s, e, body + ",\"dry_run\":true}")
  assert_eq(
    (status, changed, e.version.now),
    (200, false, 0),
    msg=dry.stringify(),
  )
  let (status, reply, changed) = fix_send(s, e, body + "}")
  assert_eq(
    (status, changed, e.version.now),
    (200, true, 1),
    msg=reply.stringify(),
  )
  assert_eq(get(reply, "failed"), [])
  // dry_run の返事は、当てた返事と同じ直し（高さは折り返しを当てた後で数えた値）
  assert_eq(fixed_ats(reply), fixed_ats(dry))
  // 1 行目は、G1 を折り返すと 2 行になるので、同じ行の下揃えのセルも上揃えにする。H3 は H 列を広げれば収まるので折り返さない
  assert_eq(fixed_ats(reply), [
    "wrap-bottom-aligned A1", "wrap-bottom-aligned B1", "wrap-bottom-aligned C1",
    "column-too-wide G1", "wrap-bottom-aligned K5", "column-too-wide G:G", "text-clipped H:H",
    "column-too-wide 1:1", "row-height-off 5:5", "row-height-off 9:9",
  ])
  assert_eq(layout_left(s), [0, 0, 0, 0])
  let sheet = s.book.sheet("Zeta").unwrap()
  assert_eq(
    sheet.custom_column_width(6),
    Some(@view.LayoutLimits::default().max_col_width()),
  )
  assert_eq(sheet.row_height_kind(8), None)
  let (status, again, changed) = fix_send(s, e, body + "}")
  assert_eq((status, changed, e.version.now), (200, false, 1))
  assert_eq(get(again, "fixed"), [])
}

///|
/// unstyled-link のテストのブック。S の A1 はハイパーリンクの部品のセル、A2 は HYPERLINK の式のセル、A3 はリンクでない
/// 文字。どれも書式は無い。
fn link_state() -> State {
  let styles = "<fonts count=\"1\"><font><sz val=\"11\"/></font></fonts>" +
    "<fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills>" +
    "<borders count=\"1\"><border/></borders>" +
    "<cellXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/></cellXfs>"
  let rows = "<row r=\"1\"><c r=\"A1\" t=\"inlineStr\"><is><t>資料</t></is></c></row>" +
    "<row r=\"2\"><c r=\"A2\" t=\"str\"><f>HYPERLINK(\"https://example.com\",\"表示\")</f><v>表示</v></c></row>" +
    "<row r=\"3\"><c r=\"A3\" t=\"inlineStr\"><is><t>ふつう</t></is></c></row>"
  let bytes = @testbook.build(
    @testbook.with_part(
      @testbook.minimal_parts(styles~),
      "xl/worksheets/sheet1.xml",
      Some(
        @testbook.sheet_xml(
          rows,
          after="<hyperlinks><hyperlink ref=\"A1\" location=\"S!A3\"/></hyperlinks>",
        ),
      ),
    ),
  )
  let book = @xlsx.Book::open(bytes) catch { e => abort("\{e}") }
  State::new(File(place=BookPlace::at("/w/b.xlsx"), book~), 46024.0)
}

///|
/// unstyled-link だけを見た POST /api/read の check の、当たったセルの数（シートの単位の count）。
fn unstyled_links_left(s : State, e : Edits) -> Json {
  let query = @view.ReadQuery::Check(options={
    ..@view.CheckOptions::default(),
    rules: [UnstyledLink],
    no_rules: [InconsistentFormula, OmitsAdjacent],
  })
  let (status, j) = read_reply(s, e, query.to_json().stringify())
  assert_eq(status, 200, msg=j.stringify()) catch {
    err => abort("\{err}")
  }
  match get(j, "suggestions") {
    Array([]) => Json::number(0.0)
    Array([one]) => get(one, "count")
    other =>
      abort(
        "unstyled-link の提案が 2 件以上ある: \{other.stringify()}",
      )
  }
}

///|
test "POST /api/fix の unstyled-link: 部品と HYPERLINK の式のセルに下線とリンクの色を当て、check に残らない" {
  let s = link_state()
  let e = Edits::new()
  assert_eq(unstyled_links_left(s, e), Json::number(2.0))
  let name = s.book.sheet_at(0).unwrap().name()
  let (status, reply, changed) = fix_send(
    s,
    e,
    Json::object({ "sheet": Json::string(name), "rules": ["unstyled-link"] }).stringify(),
  )
  assert_eq((status, changed), (200, true), msg=reply.stringify())
  assert_eq(fixed_ats(reply), ["unstyled-link A1", "unstyled-link A2"])
  let font_at = (a1 : String) => {
    let style = s.book
      .sheet_at(0)
      .unwrap()
      .get(@core.CellRef::parse(a1).unwrap())
      .unwrap().style
    s.book.styles.fonts[s.book.styles.cell_formats[style].font_id]
  }
  for a1 in ["A1", "A2"] {
    let f = font_at(a1)
    assert_eq(
      (f.underline, f.color),
      (Some(Single), Some(Rgb(0xFF0563C1))),
      msg=a1,
    )
  }
  assert_eq(font_at("A3").underline, None)
  assert_eq(unstyled_links_left(s, e), Json::number(0.0))
}

///|
/// 表のブック。S の A1:B4 は左の細い線、A4:B4（最後の行）だけ下に中の線（閉じの線）。
fn closed_table_state() -> State {
  let wb = @core.Workbook::new()
  let st = wb.styles
  let side = (s : @core.LineStyle) => {
    Some(@core.BorderSide::{ style: s, color: None, })
  }
  let style = (b : @core.Border) => {
    st.borders.push(b)
    st.cell_formats.push(
      @core.CellFormat::new(border_id=st.borders.length() - 1),
    )
    st.cell_formats.length() - 1
  }
  let left = { ..@core.Border::none(), left: side(Thin), }
  let inner = style(left)
  let last = style({ ..left, bottom: side(Medium), })
  let d = @core.SheetDraft::new("S")
  for r in 0..<4 {
    for c in 0..<2 {
      d
      .set(
        { row: r, col: c, },
        @core.Cell::new(Text("x"), style=if r == 3 { last } else { inner }),
      )
      .unwrap()
    }
  }
  wb.add_sheet(d) |> ignore
  State::new(Built(wb), 46024.0)
}

///|
test "表の最後の行の下に insert-rows で足すと閉じの線が 2 本以上になり、check が当て、fix で 1 本に戻す" {
  // (足す行の数, check の当たり, fix で直すセル, 下の辺を見るセル, その下の辺)
  let cases : Array[
    (
      Int32,
      Array[String],
      Array[String],
      Array[String],
      Array[@core.LineStyle?],
    ),
  ] = [
    (
      1,
      [
        "{\"rule\":\"doubled-bottom-border\",\"sheet\":\"S\",\"at\":\"4:4\",\"count\":2,\"samples\":[\"A4:B4\"],\"fix\":\"fix\"}",
      ],
      ["doubled-bottom-border A4", "doubled-bottom-border B4"],
      ["A3", "A4", "A5"],
      [None, None, Some(Medium)],
    ),
    (
      2,
      [
        "{\"rule\":\"doubled-bottom-border\",\"sheet\":\"S\",\"at\":\"4:4\",\"count\":2,\"samples\":[\"A4:B4\"],\"fix\":\"fix\"}",
        "{\"rule\":\"doubled-bottom-border\",\"sheet\":\"S\",\"at\":\"5:5\",\"count\":2,\"samples\":[\"A5:B5\"],\"fix\":\"fix\"}",
      ],
      [
        "doubled-bottom-border A4", "doubled-bottom-border B4", "doubled-bottom-border A5",
        "doubled-bottom-border B5",
      ],
      ["A4", "A5", "A6"],
      [None, None, Some(Medium)],
    ),
  ]
  for c in cases {
    let (count, found, fixed, at, bottoms) = c
    let s = closed_table_state()
    let e = Edits::new()
    let cs = @comment.Comments::new()
    let left = () => {
      let options : @view.CheckOptions = {
        ..@view.CheckOptions::default(),
        rules: [DoubledBottomBorder],
      }
      @view.suggestions(hyperlinks=_ => [], s.book, options).found.map(f => {
        f.to_json().stringify()
      })
    }
    assert_eq(left(), [])
    let (status, _, _) = send_rows(
      s,
      e,
      cs,
      "insert",
      "{\"sheet\":\"S\",\"at\":4,\"count\":\{count}}",
    )
    assert_eq(status, 200)
    assert_eq(left(), found, msg="count \{count}")
    let body = "{\"sheet\":\"S\",\"rules\":[\"doubled-bottom-border\"]}"
    let (status, reply, changed) = fix_send(s, e, body)
    assert_eq((status, changed), (200, true), msg=reply.stringify())
    assert_eq(fixed_ats(reply), fixed, msg="count \{count}")
    assert_eq(left(), [], msg="count \{count}")
    // 足した最後の行に閉じの線が残り、その上の下の辺は消える
    let sheet = s.book.sheet("S").unwrap()
    let bottom = (a : String) => {
      let style = sheet.get(@core.CellRef::parse(a).unwrap()).unwrap().style
      let st = s.book.styles
      st.borders[st.cell_formats[style].border_id].bottom.map(b => b.style)
    }
    assert_eq(at.map(bottom), bottoms, msg="count \{count}")
    let version = e.version.now
    let (status, again, changed) = fix_send(s, e, body)
    assert_eq((status, changed, e.version.now), (200, false, version))
    assert_eq(get(again, "fixed"), [])
  }
}
