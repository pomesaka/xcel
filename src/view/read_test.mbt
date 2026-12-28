///|
/// 計算を使わない問い（sheets、read、table、check）に答える ReadSource。評価器は呼ばれれば止める。
fn plain_source(
  origin : @view.ReadOrigin,
  book : @core.Workbook,
  circular~ : Array[(String, @core.CellRef)] = [],
  computed~ : Array[String] = [],
) -> @view.ReadSource {
  {
    origin,
    book,
    cf_evaluator: _ => abort("cf_evaluator は呼ばない"),
    validation_evaluator: _ => abort("validation_evaluator は呼ばない"),
    is_spilled: (_, _) => false,
    circular: () => circular,
    computed: (_, at) => computed.contains(at.to_a1()),
    shared_anchor: (_, _) => None,
    rule_extensions: _ => false,
    warnings: [],
    hyperlinks: _ => [],
    drawing: _ => None,
    unplaced_media: () => [],
  }
}

///|
fn small_book() -> @core.Workbook {
  let wb = @core.Workbook::new()
  let s = @core.SheetDraft::new("S")
  s.set(@core.CellRef::parse("A1").unwrap(), @core.Cell::new(Number(1.0)))
  |> ignore
  s.set(
    @core.CellRef::parse("B1").unwrap(),
    @core.Cell::new(Number(2.0), formula=@core.Formula::normal("A1+1")),
  )
  |> ignore
  wb.add_sheet(s) |> ignore
  wb
}

///|
test "ReadQuery の JSON は往復で同じ問いに戻る" {
  let r = @core.Range::parse("A1:C9")
  let find : @view.FindQuery = {
    text: "x",
    look_in: Formulas,
    match_case: true,
    whole_cell: true,
  }
  let cases : Array[@view.ReadQuery] = [
    Sheets,
    Read(sheet=None, range=None, with_empty_formulas=false, with_format=false),
    Read(sheet=Some("S"), range=r, with_empty_formulas=true, with_format=false),
    Read(sheet=None, range=None, with_empty_formulas=false, with_format=true),
    Table(sheet=None, header=None, range=None, key=None, xwb=false),
    Table(
      sheet=Some("S"),
      header=Some({ first: 1, last: 2, }),
      range=r,
      key=Some("ID"),
      xwb=true,
    ),
    Cf(sheet=None, range=None, header_row=None, rule=None),
    Cf(sheet=Some("S"), range=r, header_row=Some(0), rule=Some(3)),
    CfRules(sheet=Some("S")),
    Validations(sheet=None),
    Drawing(sheet=None, graph=false),
    Drawing(sheet=Some("S"), graph=false),
    Drawing(sheet=Some("S"), graph=true),
    Find(sheet=None, query={ ..find, look_in: Values, match_case: false, }),
    Find(sheet=Some("S"), query=find),
    Check(options=@view.CheckOptions::default()),
    Check(options={
      profile: Report,
      rules: [OmitsAdjacent],
      no_rules: [InconsistentFormula],
      limit: 5,
      limits: { max_col_chars: 10, max_lines: 3, height_slack_lines: 0, },
    }),
  ]
  for q in cases {
    let j = q.to_json()
    assert_eq(@view.parse_read_query(j), Ok(q), msg=j.stringify())
    // 文字にして送っても同じ
    assert_eq(
      @view.parse_read_query(@json.parse(j.stringify())),
      Ok(q),
      msg=j.stringify(),
    )
  }
}

///|
test "parse_read_query: check の欄の無い問いは既定の選び方" {
  assert_eq(
    @view.parse_read_query({ "command": "check" }),
    Ok(Check(options=@view.CheckOptions::default())),
  )
}

///|
test "parse_read_query は知らない command、型の違う欄、読めない範囲を断る" {
  let cases : Array[(String, Json)] = [
    ("object でない", Json::array([])),
    ("command が無い", { "sheet": "S" }),
    ("知らない command", { "command": "bogus" }),
    ("sheet が文字でない", { "command": "read", "sheet": 1 }),
    (
      "drawing の sheet が文字でない",
      { "command": "drawing", "sheet": 1 },
    ),
    (
      "drawing の graph が真偽値でない",
      { "command": "drawing", "graph": "yes" },
    ),
    ("範囲が読めない", { "command": "read", "range": "A1:" }),
    ("max_col_chars が 0", { "command": "check", "max_col_chars": 0 }),
    ("max_lines が整数でない", { "command": "check", "max_lines": 1.5 }),
    ("height_slack が負", { "command": "check", "height_slack": -1 }),
    ("真偽値でない", { "command": "read", "with_empty_formulas": "yes" }),
    (
      "with_format が真偽値でない",
      { "command": "read", "with_format": "yes" },
    ),
    ("rule が整数でない", { "command": "cf", "rule": 1.5 }),
    ("header_rows が逆", { "command": "table", "header_rows": [3, 1] }),
    ("find の条件が無い", { "command": "find" }),
    ("探す文字が空", { "command": "find", "find": { "q": "" } }),
    ("知らない profile", { "command": "check", "profile": "bogus" }),
    ("知らない規則", { "command": "check", "rules": ["bogus"] }),
    (
      "rules が配列でない",
      { "command": "check", "rules": "omits-adjacent" },
    ),
    ("limit が整数でない", { "command": "check", "limit": 1.5 }),
    ("limit が 0", { "command": "check", "limit": 0 }),
  ]
  for c in cases {
    assert_true(@view.parse_read_query(c.1) is Err(_), msg=c.0)
  }
}

///|
test "source は object の答えに付き、sheets と table --as xwb には付かない" {
  let source_of = (q : @view.ReadQuery, origin : @view.ReadOrigin) => {
    match @view.answer(q, plain_source(origin, small_book())) {
      Object(o) => o.get("source")
      _ => None
    }
  }
  let read : @view.ReadQuery = Read(
    sheet=None,
    range=None,
    with_empty_formulas=false,
    with_format=false,
  )
  let table = (xwb : Bool) => {
    @view.ReadQuery::Table(sheet=None, header=None, range=None, key=None, xwb~)
  }
  // (問い, 読んだ所, 付く source)
  let cases : Array[(@view.ReadQuery, @view.ReadOrigin, Json?)] = [
    (read, Server, Some("server")),
    (read, File, Some("file")),
    (Check(options=@view.CheckOptions::default()), Server, Some("server")),
    (Check(options=@view.CheckOptions::default()), File, Some("file")),
    (table(false), Server, Some("server")),
    (table(true), Server, None),
    (Drawing(sheet=None, graph=false), Server, Some("server")),
    (Drawing(sheet=None, graph=false), File, Some("file")),
    (Sheets, Server, None),
  ]
  for c in cases {
    assert_eq(source_of(c.0, c.1), c.2, msg=c.0.to_json().stringify())
  }
}

///|
test "read の computed は印のある値のセルにだけ付き、check は循環を返す" {
  let src = plain_source(File, small_book(), computed=["B1", "C9"], circular=[
    ("S", @core.CellRef::parse("B1").unwrap()),
  ])
  let read = @view.answer(
    Read(sheet=None, range=None, with_empty_formulas=false, with_format=false),
    src,
  )
  guard read is Object(o) && o.get("cells") is Some(Array(cells)) else {
    fail("cells が無い")
  }
  let marked = cells.filter_map(c => {
    guard c is Object(c) && c.get("ref") is Some(String(r)) else { None }
    if c.get("computed") is Some(True) {
      Some(r)
    } else {
      None
    }
  })
  assert_eq(marked, ["B1"])
  let check = @view.answer(Check(options=@view.CheckOptions::default()), src)
  assert_eq(check, {
    "circular": [{ "sheet": "S", "at": "B1" }],
    "broken_refs": [],
    "warnings": [],
    "suggestions": [],
    "summary": { "inconsistent-formula": 0, "omits-adjacent": 0 },
    "suggestions_truncated": false,
    "source": "file",
  })
}

///|
test "answer は無いシートを断る" {
  let src = plain_source(Server, small_book())
  let cases : Array[@view.ReadQuery] = [
    Read(
      sheet=Some("Nope"),
      range=None,
      with_empty_formulas=false,
      with_format=false,
    ),
    Table(sheet=Some("Nope"), header=None, range=None, key=None, xwb=false),
    Validations(sheet=Some("Nope")),
  ]
  for q in cases {
    let got = try @view.answer(q, src) catch {
      @view.ReadError(m) => m
    } noraise {
      _ => "答えた"
    }
    assert_eq(got, "no sheet named Nope")
  }
}

///|
test "read_failed は check が循環か指す先の無い構造化参照を見つけたときだけ真" {
  let read : @view.ReadQuery = Read(
    sheet=None,
    range=None,
    with_empty_formulas=false,
    with_format=false,
  )
  let cases : Array[(@view.ReadQuery, Json, Bool)] = [
    (
      Check(options=@view.CheckOptions::default()),
      { "circular": [{ "sheet": "S", "at": "A1" }] },
      true,
    ),
    (Check(options=@view.CheckOptions::default()), { "circular": [] }, false),
    (
      Check(options=@view.CheckOptions::default()),
      {
        "circular": [],
        "broken_refs": [],
        "suggestions": [{ "rule": "omits-adjacent" }],
      },
      false,
    ),
    (
      Check(options=@view.CheckOptions::default()),
      { "circular": [], "broken_refs": [{ "sheet": "S", "at": "A1" }] },
      true,
    ),
    (
      Check(options=@view.CheckOptions::default()),
      { "circular": [], "broken_refs": [] },
      false,
    ),
    (read, { "circular": [{ "sheet": "S", "at": "A1" }] }, false),
    (Check(options=@view.CheckOptions::default()), { "error": "x" }, false),
  ]
  for c in cases {
    assert_eq(@view.read_failed(c.0, c.1), c.2, msg=c.1.stringify())
  }
}

///|
test "read の notes は、範囲の中のメモだけを並べ、範囲が無ければ全部" {
  let wb = small_book()
  let s = wb.sheet("S").unwrap()
  let memo : @core.Note = Memo({ author: "x", at: None, text: "n", })
  wb
  .setup_writer()
  .set(
    s,
    @core.CellRef::parse("A1").unwrap(),
    @core.Cell::new(Number(1.0), note=memo),
  )
  .unwrap()
  wb
  .setup_writer()
  .set(
    s,
    @core.CellRef::parse("F9").unwrap(),
    @core.Cell::new(Empty, note=memo),
  )
  .unwrap()
  let refs = (range : @core.Range?) => {
    let j = @view.answer(
      Read(sheet=None, range~, with_empty_formulas=false, with_format=false),
      plain_source(File, wb),
    )
    guard j is Object({ "notes": Array(a), .. }) else { return [] }
    a.map(x => {
      match x {
        Object({ "ref": String(r), .. }) => r
        _ => ""
      }
    })
  }
  assert_eq(refs(None), ["A1", "F9"])
  assert_eq(refs(Some(@core.Range::parse("A1:B2").unwrap())), ["A1"])
}
