///|
test "POST /api/format: 範囲の書式を替え、版を 1 上げ、変わったセルを返す" {
  let s = write_state()
  let e = Edits::new()
  // A1 は値、B1 は式、A2 と B2 は空
  let (status, reply, changed) = parts_of(
    handle_format(
      s, e, "{\"sheet\":\"Zeta\",\"range\":\"A1:B2\",\"bold\":true}",
    ),
    e,
  )
  assert_eq(status, 200)
  assert_true(changed)
  assert_eq(e.version.now, 1)
  // 画面が読む型（@view.FormatReply）で、同じ JSON に読み戻せる
  assert_eq(@view.FormatReply::of_json(reply).map(r => r.to_json()), Ok(reply))
  assert_eq(get(reply, "range"), "A1:B2")
  let st = s.book.styles
  let bold = st.cell_formats.length() - 1
  assert_true(st.fonts[st.cell_formats[bold].font_id].bold)
  let formatted = ["A1", "B1", "A2", "B2"].map(a1 => {
    let j : Json = {
      "at": Json::string(a1),
      "style_before": 0,
      "style_after": Json::number(bold.to_double()),
    }
    j
  })
  assert_eq(get(reply, "formatted"), Json::array(formatted))
  assert_eq(get(reply, "skipped"), [])
  // 表示の形式は変えていないので、文字は返さない
  assert_eq(get(reply, "cells"), [])
  // 値と式は変わらない
  assert_eq(entry_at(s, "Zeta", "A1"), Value(Number(1.0)))
  assert_eq(entry_at(s, "Zeta", "B1"), Formula("A1+1"))
  assert_eq(style_at(s, "B2"), Some(bold))
  // 同じ要求をもう一度送ると、何も変わらず、版も上がらず、流さない
  let (status, reply, changed) = parts_of(
    handle_format(
      s, e, "{\"sheet\":\"Zeta\",\"range\":\"A1:B2\",\"bold\":true}",
    ),
    e,
  )
  assert_eq((status, changed, e.version.now), (200, false, 1))
  assert_eq(get(reply, "formatted"), [])
}

///|
test "POST /api/format: 表示の形式を替えて表示の文字が変わったセルだけ、今の文字を返す" {
  let s = write_state()
  let e = Edits::new()
  // 文字のセルは表示の形式で文字が変わらない
  s.calc.set_cell(
    "Zeta",
    @core.CellRef::parse("A2").unwrap(),
    @core.Cell::new(Text("x")),
  )
  |> ignore
  let (status, reply, _) = parts_of(
    handle_format(
      s, e, "{\"sheet\":\"Zeta\",\"range\":\"A1:A2\",\"num_fmt\":\"0.00\"}",
    ),
    e,
  )
  assert_eq(status, 200)
  assert_eq(get(reply, "cells"), [{ "at": "A1", "text": "1.00" }])
}

///|
test "POST /api/format: num_fmt は組み込みの番号も受ける（言語で文字の変わる日付の 14 を当てる）" {
  let s = write_state()
  let e = Edits::new()
  let (status, reply, _) = parts_of(
    handle_format(s, e, "{\"sheet\":\"Zeta\",\"range\":\"A1\",\"num_fmt\":14}"),
    e,
  )
  assert_eq(status, 200, msg=reply.stringify())
  let f = s.book.styles.cell_formats[style_at(s, "A1").unwrap()]
  assert_eq(f.num_fmt_id, 14)
}

///|
test "POST /api/format: 塗りを外して書式が 0 に戻った書式だけのセルは消える。色は小文字も受ける" {
  let s = write_state()
  let e = Edits::new()
  assert_eq(
    parts_of(
      handle_format(
        s, e, "{\"sheet\":\"Zeta\",\"range\":\"D4\",\"fill\":\"#ff8800\"}",
      ),
      e,
    ).0,
    200,
  )
  let st = s.book.styles
  let filled = style_at(s, "D4").unwrap()
  assert_eq(st.fills[st.cell_formats[filled].fill_id], Solid(Rgb(0xFFFF8800)))
  assert_eq(
    parts_of(
      handle_format(
        s, e, "{\"sheet\":\"Zeta\",\"range\":\"D4\",\"fill\":\"none\"}",
      ),
      e,
    ).0,
    200,
  )
  assert_eq(style_at(s, "D4"), None)
}

///|
test "POST /api/format: 範囲は 65,536 セルまで" {
  let s = write_state()
  let e = Edits::new()
  assert_eq(
    parts_of(
      handle_format(
        s, e, "{\"sheet\":\"Zeta\",\"range\":\"A1:A65536\",\"align\":\"center\"}",
      ),
      e,
    ).0,
    200,
  )
  assert_eq(
    parts_of(
      handle_format(
        s, e, "{\"sheet\":\"Zeta\",\"range\":\"A1:A65537\",\"align\":\"right\"}",
      ),
      e,
    ).0,
    400,
  )
}

///|
test "POST /api/format: 誤った要求は断り、何も変えない" {
  // (本文, 状態の番号)
  let cases : Array[(String, Int32)] = [
    ("{", 400),
    ("{\"sheet\":\"Zeta\",\"range\":\"A1\"}", 400),
    ("{\"sheet\":\"Zeta\"}", 400),
    ("{\"sheet\":\"Zeta\",\"range\":\"A1\",\"bold\":true,\"restore\":[]}", 400),
    ("{\"sheet\":\"Zeta\",\"restore\":[],\"bold\":true}", 400),
    ("{\"sheet\":\"Zeta\",\"range\":\"A1\",\"align\":\"middle\"}", 400),
    ("{\"sheet\":\"Zeta\",\"range\":\"A1\",\"valign\":\"justify\"}", 400),
    ("{\"sheet\":\"Zeta\",\"range\":\"A1\",\"fill\":\"#FF880\"}", 400),
    ("{\"sheet\":\"Zeta\",\"range\":\"A1\",\"fill\":\"FF8800\"}", 400),
    ("{\"sheet\":\"Zeta\",\"range\":\"A1\",\"fill\":\"red\"}", 400),
    ("{\"sheet\":\"Zeta\",\"range\":\"A1\",\"bold\":1}", 400),
    ("{\"sheet\":\"Zeta\",\"range\":\"A1\",\"wrap\":\"yes\"}", 400),
    ("{\"sheet\":\"Zeta\",\"restore\":[],\"wrap\":true}", 400),
    ("{\"sheet\":\"Zeta\",\"range\":\"ZZZ\",\"bold\":true}", 400),
    ("{\"sheet\":\"Zeta\",\"range\":\"A1\",\"num_fmt\":\"[Red\"}", 400),
    ("{\"sheet\":\"Zeta\",\"range\":\"A1\",\"num_fmt\":\"\"}", 400),
    // 番号は組み込みか numFmts にあるものだけ
    ("{\"sheet\":\"Zeta\",\"range\":\"A1\",\"num_fmt\":9999}", 400),
    ("{\"sheet\":\"Zeta\",\"range\":\"A1\",\"num_fmt\":-1}", 400),
    ("{\"sheet\":\"Zeta\",\"range\":\"A1\",\"num_fmt\":1.5}", 400),
    ("{\"sheet\":\"Zeta\",\"range\":\"A1\",\"num_fmt\":true}", 400),
    (
      "{\"sheet\":\"Zeta\",\"restore\":[{\"at\":\"A1\",\"style\":99,\"expect\":0}]}",
      400,
    ),
    ("{\"sheet\":\"Zeta\",\"restore\":[{\"at\":\"A1\"}]}", 400),
    (
      "{\"sheet\":\"Zeta\",\"restore\":[{\"at\":\"A1\",\"style\":0,\"expect\":0},{\"at\":\"A1\",\"style\":0,\"expect\":0}]}",
      400,
    ),
    ("{\"sheet\":\"Zeta\",\"range\":\"A1\",\"border\":\"box\"}", 400),
    (
      "{\"sheet\":\"Zeta\",\"range\":\"A1\",\"border\":\"all\",\"line\":\"thick\"}",
      400,
    ),
    // line と border_color は border と一緒に書く
    ("{\"sheet\":\"Zeta\",\"range\":\"A1\",\"line\":\"thin\"}", 400),
    ("{\"sheet\":\"Zeta\",\"range\":\"A1\",\"border_color\":\"#D9D9D9\"}", 400),
    ("{\"sheet\":\"Zeta\",\"restore\":[],\"border\":\"all\"}", 400),
    // 書式の番号が無ければ、外隣のセルの罫線も替えずに断る
    (
      "{\"sheet\":\"Zeta\",\"range\":\"B2\",\"border\":\"all\",\"num_fmt\":9999}",
      400,
    ),
    ("{\"sheet\":\"Nope\",\"range\":\"A1\",\"bold\":true}", 404),
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    let n = s.book.styles.cell_formats.length()
    let (status, _, changed) = parts_of(handle_format(s, e, c.0), e)
    assert_eq((status, changed, e.version.now), (c.1, false, 0), msg=c.0)
    assert_eq(s.book.styles.cell_formats.length(), n, msg=c.0)
    assert_eq(style_at(s, "A1"), Some(0), msg=c.0)
  }
}

///|
test "POST /api/format: styles.xml の無いブックは 409 で断る" {
  let (s, _) = file_state("<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>")
  let e = Edits::new()
  let (status, _, changed) = parts_of(
    handle_format(s, e, "{\"sheet\":\"S\",\"range\":\"A1\",\"bold\":true}"),
    e,
  )
  assert_eq((status, changed, e.version.now), (409, false, 0))
  // 画面は /api/book の can_format で帯を押せなくする。断る条件と同じ値になる
  assert_eq(get(book_reply(s, e).to_json(), "can_format"), Json::boolean(false))
  assert_eq(
    get(book_reply(write_state(), e).to_json(), "can_format"),
    Json::boolean(true),
  )
}

///|
test "POST /api/format: restore は、今の番号が expect のセルだけを戻す" {
  let s = write_state()
  let e = Edits::new()
  let (_, reply, _) = parts_of(
    handle_format(
      s, e, "{\"sheet\":\"Zeta\",\"range\":\"A1:B1\",\"bold\":true}",
    ),
    e,
  )
  let restore = match get(reply, "formatted") {
    Array(list) =>
      list.map(f => {
        let j : Json = {
          "at": get(f, "at"),
          "style": get(f, "style_before"),
          "expect": get(f, "style_after"),
        }
        j
      })
    _ => abort("formatted が配列でない")
  }
  let body = Json::object({
    "sheet": Json::string("Zeta"),
    "restore": Json::array(restore),
  }).stringify()
  // 間に B1 の書式が替わった
  assert_eq(
    parts_of(
      handle_format(
        s, e, "{\"sheet\":\"Zeta\",\"range\":\"B1\",\"align\":\"right\"}",
      ),
      e,
    ).0,
    200,
  )
  let b1 = style_at(s, "B1").unwrap()
  let (status, reply, changed) = parts_of(handle_format(s, e, body), e)
  assert_eq((status, changed, e.version.now), (200, true, 3))
  assert_eq(style_at(s, "A1"), Some(0))
  assert_eq(style_at(s, "B1"), Some(b1))
  assert_eq(get(reply, "skipped"), [
    { "at": "B1", "why": "changed", "now": Json::number(b1.to_double()) },
  ])
  // 全部 skipped なら版は上がらない
  let (status, _, changed) = parts_of(handle_format(s, e, body), e)
  assert_eq((status, changed, e.version.now), (200, false, 3))
}

///|
test "POST /api/format の後に保存でき、開き直すと同じ書式に読める" {
  let styles = "<fonts count=\"1\"><font><sz val=\"11\"/></font></fonts>" +
    "<fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills>" +
    "<borders count=\"1\"><border/></borders>" +
    "<cellXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/></cellXfs>"
  let bytes = @testbook.build(
    @testbook.with_part(
      @testbook.minimal_parts(styles~),
      "xl/worksheets/sheet1.xml",
      Some(@testbook.sheet_xml("<row r=\"1\"><c r=\"A1\"><v>1.5</v></c></row>")),
    ),
  )
  let book = @xlsx.Book::open(bytes) catch { e => abort("\{e}") }
  let s = State::new(File(place=BookPlace::at("/w/b.xlsx"), book~), 46024.0)
  let e = Edits::new()
  let (status, _, _) = parts_of(
    handle_format(
      s, e, "{\"sheet\":\"S\",\"range\":\"A1:B1\",\"num_fmt\":\"0.000\",\"bold\":true,\"fill\":\"#00FF00\",\"align\":\"center\",\"valign\":\"top\",\"wrap\":true,\"color\":\"#0563C1\",\"underline\":true}",
    ),
    e,
  )
  assert_eq(status, 200)
  let reopened = @xlsx.Book::open(saved_bytes(s)) catch { e => abort("\{e}") }
  let wb = reopened.workbook
  let sheet = wb.sheet("S").unwrap()
  for a1 in ["A1", "B1"] {
    let style = sheet.get(@core.CellRef::parse(a1).unwrap()).unwrap().style
    let f = wb.styles.cell_formats[style]
    assert_eq(wb.styles.num_fmt_code(f.num_fmt_id), Some("0.000"), msg=a1)
    assert_eq(
      wb.styles.fonts[f.font_id],
      {
        ..@core.Font::default(),
        bold: true,
        color: Some(Rgb(0xFF0563C1)),
        underline: Some(Single),
      },
      msg=a1,
    )
    assert_eq(wb.styles.fills[f.fill_id], Solid(Rgb(0xFF00FF00)), msg=a1)
    assert_eq(f.horizontal, Center, msg=a1)
    assert_eq(f.vertical, Top, msg=a1)
    assert_true(f.wrap, msg=a1)
  }
  assert_eq(
    sheet.get(@core.CellRef::parse("A1").unwrap()).map(c => c.value),
    Some(Number(1.5)),
  )
}

///|
/// 罫線を引いた書式だけのブック（styles.xml がある、ファイルから開いたブック）。A1 に 1。
fn border_state() -> State {
  let styles = "<fonts count=\"1\"><font><sz val=\"11\"/></font></fonts>" +
    "<fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills>" +
    "<borders count=\"1\"><border/></borders>" +
    "<cellXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/></cellXfs>"
  let bytes = @testbook.build(
    @testbook.with_part(
      @testbook.minimal_parts(styles~),
      "xl/worksheets/sheet1.xml",
      Some(@testbook.sheet_xml("<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>")),
    ),
  )
  let book = @xlsx.Book::open(bytes) catch { e => abort("\{e}") }
  State::new(File(place=BookPlace::at("/w/b.xlsx"), book~), 46024.0)
}

///|
/// セルの罫線を「上右下左」の文字にする。. は線無し、1 は thin、2 は medium。
fn sides_at(wb : @core.Workbook, a1 : String) -> String {
  let st = wb.styles
  let style = wb
    .sheet_at(0)
    .unwrap()
    .get(@core.CellRef::parse(a1).unwrap())
    .map(c => c.style)
    .unwrap_or(0)
  let b = st.borders[st.cell_formats[style].border_id]
  let c = (s : @core.BorderSide?) => {
    match s {
      None => "."
      Some({ style: Thin, .. }) => "1"
      Some({ style: Medium, .. }) => "2"
      Some(_) => "?"
    }
  }
  "\{c(b.top)}\{c(b.right)}\{c(b.bottom)}\{c(b.left)}"
}

///|
/// 返事の formatted を、元に戻す本文にする（画面の元に戻すと同じ形）。
fn format_restore(reply : Json, sheet : String) -> String {
  let restore = match get(reply, "formatted") {
    Array(list) =>
      list.map(f => {
        let j : Json = {
          "at": get(f, "at"),
          "style": get(f, "style_before"),
          "expect": get(f, "style_after"),
        }
        j
      })
    _ => abort("formatted が配列でない")
  }
  Json::object({ "sheet": Json::string(sheet), "restore": Json::array(restore) }).stringify()
}

///|
test "POST /api/format の border: 範囲に罫線を引き、外隣の向き合う辺を消し、元に戻すと外隣も戻り、保存して開き直しても同じ" {
  let s = border_state()
  let e = Edits::new()
  let cells = ["B1", "A2", "B2", "C2", "B3"]
  let view = (wb : @core.Workbook) => cells.map(a1 => sides_at(wb, a1))
  // B1 の下に細い線を引いておく（B2 の上の外隣）
  let (status, _, _) = parts_of(
    handle_format(
      s, e, "{\"sheet\":\"S\",\"range\":\"B1\",\"border\":\"bottom\"}",
    ),
    e,
  )
  assert_eq(status, 200)
  let before = view(s.book)
  assert_eq(before, ["..1.", "....", "....", "....", "...."])
  // B2 に太い外枠: B2 の 4 辺が medium、外隣の向き合う辺（B1 の下）は消える
  let (status, reply, changed) = parts_of(
    handle_format(
      s, e, "{\"sheet\":\"S\",\"range\":\"B2\",\"border\":\"outside\",\"line\":\"medium\"}",
    ),
    e,
  )
  assert_eq((status, changed), (200, true))
  let drawn = view(s.book)
  assert_eq(drawn, ["....", "....", "2222", "....", "...."])
  // 外隣で替わったのは、線を持っていた B1 だけ（線の無い辺を消してもセルは替わらない）
  let ats = match get(reply, "formatted") {
    Array(list) => list.map(f => get(f, "at").stringify())
    _ => []
  }
  assert_eq(ats, ["\"B1\"", "\"B2\""])
  // 保存して開き直しても同じ罫線
  let reopened = @xlsx.Book::open(saved_bytes(s)) catch { e => abort("\{e}") }
  assert_eq(view(reopened.workbook), drawn)
  // 元に戻すと、外隣の B1 の下も戻る
  let (status, _, _) = parts_of(
    handle_format(s, e, format_restore(reply, "S")),
    e,
  )
  assert_eq(status, 200)
  assert_eq(view(s.book), before)
  // 罫線なしは、範囲の中と外隣の向き合う辺を消す
  parts_of(
    handle_format(
      s, e, "{\"sheet\":\"S\",\"range\":\"B1:C2\",\"border\":\"all\"}",
    ),
    e,
  )
  |> ignore
  parts_of(
    handle_format(
      s, e, "{\"sheet\":\"S\",\"range\":\"B2\",\"border\":\"none\"}",
    ),
    e,
  )
  |> ignore
  assert_eq(view(s.book), ["11.1", "....", "....", "111.", "...."])
}

///|
test "POST /api/format の border_color: 引く辺に色を付け、保存した <border> に <color rgb> が出て、開き直しても同じ色" {
  let s = border_state()
  let e = Edits::new()
  let (status, _, changed) = parts_of(
    handle_format(
      s, e, "{\"sheet\":\"S\",\"range\":\"B2:C2\",\"fill\":\"#F2F2F2\",\"border\":\"all\",\"border_color\":\"#D9D9D9\"}",
    ),
    e,
  )
  assert_eq((status, changed), (200, true))
  let gray : @core.BorderSide? = Some({
    style: Thin,
    color: Some(Rgb(0xFFD9D9D9)),
  })
  let border_of = (wb : @core.Workbook, a1 : String) => {
    let st = wb.styles
    let style = wb
      .sheet_at(0)
      .unwrap()
      .get(@core.CellRef::parse(a1).unwrap())
      .map(c => c.style)
      .unwrap_or(0)
    st.borders[st.cell_formats[style].border_id]
  }
  let boxed : @core.Border = {
    left: gray,
    right: gray,
    top: gray,
    bottom: gray,
  }
  assert_eq(border_of(s.book, "B2"), boxed)
  assert_eq(border_of(s.book, "C2"), boxed)
  let styles = saved_styles(s)
  assert_true(
    styles.contains(
      "<left style=\"thin\"><color rgb=\"FFD9D9D9\"/></left><right style=\"thin\"><color rgb=\"FFD9D9D9\"/></right>",
    ),
    msg=styles,
  )
  let reopened = @xlsx.Book::open(saved_bytes(s)) catch { e => abort("\{e}") }
  assert_eq(border_of(reopened.workbook, "B2"), boxed)
  // 開き直して、離れたセル E5 に同じ色の 4 辺を引いても、読んだ罫線を使い、<borders> は増えない
  let again = State::new(
    File(place=BookPlace::at("/w/b.xlsx"), book=reopened),
    46024.0,
  )
  let before = again.book.styles.borders.length()
  let e2 = Edits::new()
  let (status, _, _) = parts_of(
    handle_format(
      again, e2, "{\"sheet\":\"S\",\"range\":\"E5\",\"border\":\"outside\",\"border_color\":\"#d9d9d9\"}",
    ),
    e2,
  )
  assert_eq(status, 200)
  assert_eq(border_of(again.book, "E5"), boxed)
  assert_eq(again.book.styles.borders.length(), before)
}

///|
/// styles の中身と、シートの行から、ファイルから開いたブックの State を作る。
fn styled_state(styles : String, rows : String) -> State {
  let bytes = @testbook.build(
    @testbook.with_part(
      @testbook.minimal_parts(styles~),
      "xl/worksheets/sheet1.xml",
      Some(@testbook.sheet_xml(rows)),
    ),
  )
  let book = @xlsx.Book::open(bytes) catch { e => abort("\{e}") }
  State::new(File(place=BookPlace::at("/w/b.xlsx"), book~), 46024.0)
}

///|
/// 保存した styles.xml の文字。
fn saved_styles(s : State) -> String {
  let archive = @zip.read_all(saved_bytes(s)) catch { e => abort("\{e}") }
  @utf8.decode_lossy(archive.get("xl/styles.xml").unwrap())
}

///|
test "POST /api/format の border: 斜線などモデルが持たない部分は、引いても残り、4 辺が同じでも持たない罫線を選ばない" {
  // 0: 線無し、1: 斜線だけ、2: 下が細い線、3: 斜線と下の細い線
  let styles = "<fonts count=\"1\"><font><sz val=\"11\"/></font></fonts>" +
    "<fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills>" +
    "<borders count=\"4\"><border><left/><right/><top/><bottom/><diagonal/></border>" +
    "<border diagonalUp=\"1\"><left/><right/><top/><bottom/><diagonal style=\"thin\"/></border>" +
    "<border><left/><right/><top/><bottom style=\"thin\"/><diagonal/></border>" +
    "<border diagonalUp=\"1\"><left/><right/><top/><bottom style=\"thin\"/><diagonal style=\"thin\"/></border></borders>" +
    "<cellXfs count=\"2\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/>" +
    "<xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"1\" xfId=\"0\" applyBorder=\"1\"/></cellXfs>"
  // A1 は斜線のセル、C1 は線の無いセル（間を空け、外隣が重ならないようにする）
  let s = styled_state(
    styles, "<row r=\"1\"><c r=\"A1\" s=\"1\"><v>1</v></c><c r=\"C1\"><v>2</v></c></row>",
  )
  let e = Edits::new()
  let border_id = (a1 : String) => {
    let st = s.book.styles
    let style = s.book
      .sheet_at(0)
      .unwrap()
      .get(@core.CellRef::parse(a1).unwrap())
      .unwrap().style
    st.cell_formats[style].border_id
  }
  // 斜線のセルに下罫線: 斜線と下の線を持つ 3 を選ぶ（4 辺が同じで斜線の無い 2 は選ばない）
  parts_of(
    handle_format(
      s, e, "{\"sheet\":\"S\",\"range\":\"A1\",\"border\":\"bottom\"}",
    ),
    e,
  )
  |> ignore
  assert_eq(border_id("A1"), 3)
  // 線の無いセルに下罫線: 斜線の無い 2 を選ぶ（4 辺が同じ 3 は選ばない）
  parts_of(
    handle_format(
      s, e, "{\"sheet\":\"S\",\"range\":\"C1\",\"border\":\"bottom\"}",
    ),
    e,
  )
  |> ignore
  assert_eq(border_id("C1"), 2)
  // 斜線のセルに左罫線: 表に無いので足し、保存は元の <border> を写して斜線を残す
  parts_of(
    handle_format(
      s, e, "{\"sheet\":\"S\",\"range\":\"A1\",\"border\":\"left\"}",
    ),
    e,
  )
  |> ignore
  assert_eq(border_id("A1"), 4)
  let saved = saved_styles(s)
  assert_true(
    saved.contains("<borders count=\"5\">") &&
    saved.contains(
      "<diagonal style=\"thin\"/></border><border diagonalUp=\"1\"><left style=\"thin\"/><right/><top/><bottom style=\"thin\"/><diagonal style=\"thin\"/></border></borders>",
    ),
    msg=saved,
  )
}

///|
test "POST /api/format の border: <borders> の無い styles.xml でも、引いて保存し、開き直すと同じ罫線" {
  let styles = "<fonts count=\"1\"><font><sz val=\"11\"/></font></fonts>" +
    "<fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills>" +
    "<cellXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" xfId=\"0\"/></cellXfs>"
  let s = styled_state(styles, "<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>")
  let e = Edits::new()
  let (status, _, _) = parts_of(
    handle_format(
      s, e, "{\"sheet\":\"S\",\"range\":\"A1\",\"border\":\"outside\"}",
    ),
    e,
  )
  assert_eq(status, 200)
  let reopened = @xlsx.Book::open(saved_bytes(s)) catch { e => abort("\{e}") }
  assert_eq(sides_at(reopened.workbook, "A1"), "1111")
}

///|
test "POST /api/format の border: 範囲の上限に外隣の 1 行と 1 列も数え、上限いっぱいでも元に戻せる" {
  // 254 × 254 の範囲は、外隣を足して 256 × 256 = 65,536 セルで上限に収まる。255 × 255 は 257 × 257 で断る
  // (範囲, 状態の番号)
  let cases : Array[(String, Int32)] = [("B2:IU255", 200), ("B2:IV256", 400)]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    let (status, reply, _) = parts_of(
      handle_format(
        s,
        e,
        "{\"sheet\":\"Zeta\",\"range\":\"\{c.0}\",\"border\":\"all\"}",
      ),
      e,
    )
    assert_eq(status, c.1, msg="\{c.0} \{reply.stringify()}")
    if status == 200 {
      let (status, back, _) = parts_of(
        handle_format(s, e, format_restore(reply, "Zeta")),
        e,
      )
      assert_eq(status, 200, msg="\{c.0} \{get(back, "error").stringify()}")
      assert_eq(style_at(s, "B2").unwrap_or(0), 0, msg=c.0)
    }
  }
  // 罫線の無い書式は、今まで通り範囲だけを数える
  let s = write_state()
  let e = Edits::new()
  let (status, _, _) = parts_of(
    handle_format(
      s, e, "{\"sheet\":\"Zeta\",\"range\":\"A1:IV256\",\"bold\":true}",
    ),
    e,
  )
  assert_eq(status, 200)
}

///|
test "POST /api/format で当てた表示の形式が、GET /api/cell の format の num_fmt に出る" {
  let s = write_state()
  let e = Edits::new()
  let (status, reply, _) = parts_of(
    handle_format(
      s, e, "{\"sheet\":\"Zeta\",\"range\":\"A1\",\"num_fmt\":\"0.0\"}",
    ),
    e,
  )
  assert_eq(status, 200, msg=reply.stringify())
  let sheet = s.book.sheet("Zeta").unwrap()
  let j = cell_input_json(s, e, sheet, @core.CellRef::parse("A1").unwrap())
  assert_eq(get(get(j, "format"), "num_fmt"), Json::string("0.0"))
}
