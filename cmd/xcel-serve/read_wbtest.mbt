///|
/// POST /api/read で sheet の read を聞き、（状態, 番地から（値, 計算した印））と source を返す。
fn read_cells(
  s : State,
  sheet : String,
) -> (Int32, Map[String, (Json, Bool)], Json?) {
  let body = @view.ReadQuery::Read(
    sheet=Some(sheet),
    range=None,
    with_empty_formulas=false,
    with_format=false,
  ).to_json()
  let (status, j) = read_reply(s, Edits::new(), body.stringify())
  let out : Map[String, (Json, Bool)] = Map([])
  guard j is Object(o) else { return (status, out, None) }
  if o.get("cells") is Some(Array(cells)) {
    for c in cells {
      if c is Object(c) &&
        c.get("ref") is Some(String(r)) &&
        c.get("value") is Some(v) {
        out[r] = (v, c.get("computed") is Some(True))
      }
    }
  }
  (status, out, o.get("source"))
}

///|
test "POST /api/read: 保存していない書き込みと、計算した下流の印を source: server で返す" {
  let s = write_state()
  let e = Edits::new()
  let (status, _, _) = send(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":5}]}",
  )
  assert_eq(status, 200)
  let (status, cells, source) = read_cells(s, "Zeta")
  assert_eq(status, 200)
  assert_eq(source, Some("server"))
  // 書いた定数は印が無く、下流の式は計算した印が付く
  assert_eq(cells.get("A1"), Some((5, false)))
  assert_eq(cells.get("B1"), Some((6, true)))
  let (_, cells, _) = read_cells(s, "Alpha")
  assert_eq(cells.get("A1"), Some((50, true)))
}

///|
test "POST /api/read: シートの名前を変えても、計算した印が残る" {
  let s = write_state()
  let e = Edits::new()
  let hub = @comment.Comments::new()
  send(s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":5}]}")
  |> ignore
  let (status, reply, _) = parts_of(
    handle_sheet(
      s,
      e,
      hub,
      RenameSheet,
      "{\"sheet\":\"Zeta\",\"name\":\"Zed\"}",
    ),
    e,
  )
  assert_eq(status, 200, msg=reply.stringify())
  let (_, cells, _) = read_cells(s, "Zed")
  assert_eq(cells.get("B1"), Some((6, true)))
}

///|
test "POST /api/read: check は書き込みで作った循環を返す" {
  let s = write_state()
  let e = Edits::new()
  send(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"formula\":\"B1\"}]}",
  )
  |> ignore
  let (status, j) = read_reply(s, e, "{\"command\":\"check\"}")
  assert_eq(status, 200)
  assert_eq(j, {
    "circular": [
      { "sheet": "Zeta", "at": "A1" },
      { "sheet": "Zeta", "at": "B1" },
    ],
    "broken_refs": [],
    "warnings": [],
    "suggestions": [],
    "summary": { "inconsistent-formula": 0, "omits-adjacent": 0 },
    "suggestions_truncated": false,
    "source": "server",
  })
}

///|
test "POST /api/read: 読めない本文と無いシートは 400 の error" {
  let s = write_state()
  let cases : Array[(String, String)] = [
    ("JSON でない", "{"),
    ("知らない command", "{\"command\":\"bogus\"}"),
    ("無いシート", "{\"command\":\"read\",\"sheet\":\"Nope\"}"),
  ]
  for c in cases {
    let (status, j) = read_reply(s, Edits::new(), c.1)
    assert_eq(status, 400, msg=c.0)
    assert_true(j is Object(o) && o.get("error") is Some(String(_)), msg=c.0)
  }
}

///|
test "POST /api/read: cf は同じ版の同じ問いに前の答えを返し、書き込みの後は評価し直す" {
  let (s, e) = bold_rule_state()
  let cf = (rule : Int32?) => {
    let body = @view.ReadQuery::Cf(
      sheet=Some("Zeta"),
      range=None,
      header_row=None,
      rule~,
    ).to_json()
    let (status, j) = read_reply(s, e, body.stringify())
    assert_eq(status, 200, msg=j.stringify())
    j
  }
  let first = cf(None)
  // 同じ版の同じ問いは、評価し直さずに同じ答えの物を返す
  assert_true(physical_equal(cf(None), first))
  send(s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":9}]}")
  |> ignore
  // 版が上がれば、同じ問いでも評価し直し、書いた値で塗る
  let after = cf(None)
  assert_not_eq(after, first)
  // 問いが違えば控えを使わない
  assert_false(physical_equal(cf(Some(1)), after))
}

///|
test "POST /api/read: drawing は、行の挿入とシートの名前の変更の後の今の番地と名前で答え、足したシートには図が無い" {
  let rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
  let mark = (tag : String, n : Int32) => {
    "<xdr:\{tag}><xdr:col>\{n}</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>\{n}</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:\{tag}>"
  }
  let sp = "<xdr:sp><xdr:nvSpPr><xdr:cNvPr id=\"2\" name=\"箱\"/><xdr:cNvSpPr/></xdr:nvSpPr><xdr:spPr/></xdr:sp>"
  let mut parts = @testbook.with_part(
    @testbook.minimal_parts(),
    "xl/worksheets/sheet1.xml",
    Some(
      @testbook.sheet_xml(
        "<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>",
        after="<drawing r:id=\"rId1\"/>",
      ),
    ),
  )
  parts = @testbook.with_part(
    parts,
    "xl/worksheets/_rels/sheet1.xml.rels",
    Some(
      "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"\{rel}/drawing\" Target=\"../drawings/drawing1.xml\"/></Relationships>",
    ),
  )
  parts = @testbook.with_part(
    parts,
    "xl/drawings/drawing1.xml",
    Some(
      "<xdr:wsDr xmlns:xdr=\"http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing\"><xdr:twoCellAnchor>\{mark("from", 1)}\{mark("to", 3)}\{sp}<xdr:clientData/></xdr:twoCellAnchor></xdr:wsDr>",
    ),
  )
  let book = @xlsx.Book::open(@testbook.build(parts)) catch {
    err => abort("\{err}")
  }
  let s = State::new(File(place=BookPlace::at("/w/b.xlsx"), book~), 46024)
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let ask = (sheet : String) => {
    let (status, j) = read_reply(
      s,
      e,
      @view.ReadQuery::Drawing(sheet=Some(sheet), graph=false)
      .to_json()
      .stringify(),
    )
    assert_eq(status, 200, msg=j.stringify())
    guard j is Object(o) &&
      o.get("source") is Some(String("server")) &&
      o.get("sheets") is Some(Array([Object(one)])) &&
      one.get("objects") is Some(Array(objects)) else {
      abort(j.stringify())
    }
    objects.map(x => {
      guard x is Object(x) && x.get("anchor") is Some(Object(a)) else {
        abort("anchor が無い")
      }
      (a.get("from"), a.get("to"))
    })
  }
  assert_eq(ask("S"), [(Some("B2"), Some("D4"))])
  assert_eq(send_rows(s, e, cs, "insert", "{\"sheet\":\"S\",\"at\":0}").0, 200)
  assert_eq(ask("S"), [(Some("B3"), Some("D5"))])
  let (status, _, _) = parts_of(
    handle_sheet(s, e, cs, RenameSheet, "{\"sheet\":\"S\",\"name\":\"T\"}"),
    e,
  )
  assert_eq(status, 200)
  assert_eq(ask("T"), [(Some("B3"), Some("D5"))])
  let (status, _, _) = parts_of(
    handle_sheet(s, e, cs, AddSheet, "{\"name\":\"S\"}"),
    e,
  )
  assert_eq(status, 200)
  assert_eq(ask("S"), [])
}
