///|
/// Zeta の A1 を見出し、A2:A4 を 1, 2, 4、D1 を見える行だけの合計にする。
fn filter_state(filter? : @core.AutoFilter) -> State {
  let wb = write_book()
  // 口で当て直せないフィルター（解釈しない条件）は、計算を作る前のブックに置く
  if filter is Some(f) {
    wb
    .setup_writer()
    .set_auto_filter(wb.sheet("Zeta").unwrap(), Some(f))
    .unwrap()
  }
  let s = State::new("t.xlsx", Built(wb), 46024.0)
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  s.calc.set_cell("Zeta", at("A1"), @core.Cell::new(Text("n"))) |> ignore
  for p in [("A2", 1.0), ("A3", 2.0), ("A4", 4.0)] {
    s.calc.set_cell("Zeta", at(p.0), @core.Cell::new(Number(p.1))) |> ignore
  }
  s.calc.set_cell(
    "Zeta",
    at("D1"),
    @core.Cell::new(Empty, formula=@core.Formula::normal("SUBTOTAL(109,A2:A4)")),
  )
  |> ignore
  s
}

///|
test "POST /api/autofilter: 条件を当てて行を隠し、before を送り直すと元に戻る" {
  let s = filter_state()
  let e = Edits::new()
  let z = s.book.sheet("Zeta").unwrap()
  let d1 = () => z.get(@core.CellRef::parse("D1").unwrap()).map(c => c.value)
  let filter = "{\"range\":\"A1:A4\",\"columns\":[{\"col\":\"A\",\"values\":[\"2\"],\"blank\":false}]}"
  let (status, reply, changed) = parts_of(
    handle_autofilter(s, e, "{\"sheet\":\"Zeta\",\"filter\":\{filter}}"),
    e,
  )
  assert_eq((status, changed, e.version.now), (200, true, 1))
  // 画面が読む型（@view.FilterReply）で、同じ JSON に読み戻せる
  assert_eq(@view.FilterReply::of_json(reply).map(r => r.to_json()), Ok(reply))
  assert_eq(get(reply, "filter").stringify(), filter)
  assert_eq(get(reply, "rows"), [
    { "at": 1, "count": 1, "hidden": true },
    { "at": 3, "count": 1, "hidden": true },
  ])
  let before = get(reply, "before")
  assert_eq(before, {
    "filter": Json::null(),
    "rows": [
      { "at": 1, "count": 1, "hidden": false },
      { "at": 3, "count": 1, "hidden": false },
    ],
  })
  assert_eq(get(reply, "changed"), 1)
  assert_eq([1, 2, 3].map(r => z.row_hidden(r)), [true, false, true])
  assert_eq(d1(), Some(Number(2.0)))
  // 同じ指定をもう一度送ると、版は上がらず、流さない
  let (status, _, changed) = parts_of(
    handle_autofilter(s, e, "{\"sheet\":\"Zeta\",\"filter\":\{filter}}"),
    e,
  )
  assert_eq((status, changed, e.version.now), (200, false, 1))
  // 元に戻す
  guard before is Object(b) else { fail("before") }
  b["sheet"] = Json::string("Zeta")
  let (status, _, changed) = parts_of(
    handle_autofilter(s, e, Json::object(b).stringify()),
    e,
  )
  assert_eq((status, changed, e.version.now), (200, true, 2))
  assert_eq(z.auto_filter(), None)
  assert_eq([1, 2, 3].map(r => z.row_hidden(r)), [false, false, false])
  assert_eq(d1(), Some(Number(7.0)))
}

///|
test "POST /api/autofilter: 解釈しない条件のフィルターに条件を当て直すのは 409 で断り、外すのは受ける" {
  let kept : @core.AutoFilter = {
    range: @core.Range::parse("A1:A4").unwrap(),
    columns: [{ col: 0, criterion: Kept("<top10 val=\"1\"/>"), }],
  }
  let s = filter_state(filter=kept)
  let e = Edits::new()
  let z = s.book.sheet("Zeta").unwrap()
  let (status, _, changed) = parts_of(
    handle_autofilter(
      s, e, "{\"sheet\":\"Zeta\",\"filter\":{\"range\":\"A1:A4\",\"columns\":[]}}",
    ),
    e,
  )
  assert_eq((status, changed, e.version.now), (409, false, 0))
  assert_eq(z.auto_filter(), Some(kept))
  // 外した返事の before は kept の列を条件の XML ごと運び、送り直すと元のフィルターに戻る
  let (status, reply, _) = parts_of(
    handle_autofilter(s, e, "{\"sheet\":\"Zeta\",\"filter\":null}"),
    e,
  )
  assert_eq(status, 200)
  assert_eq(z.auto_filter(), None)
  guard get(reply, "before") is Object(b) else { fail("before") }
  assert_eq(
    b["filter"].stringify(),
    "{\"range\":\"A1:A4\",\"columns\":[{\"col\":\"A\",\"kept\":true,\"xml\":\"<top10 val=\\\"1\\\"/>\"}]}",
  )
  b["sheet"] = Json::string("Zeta")
  let (status, _, _) = parts_of(
    handle_autofilter(s, e, Json::object(b).stringify()),
    e,
  )
  assert_eq(status, 200)
  assert_eq(z.auto_filter(), Some(kept))
}

///|
test "POST /api/autofilter: 誤った要求は断り、何も変えない" {
  let cases : Array[(String, Int32)] = [
    ("{", 400),
    ("{\"sheet\":\"Zeta\"}", 400),
    (
      "{\"sheet\":\"Zeta\",\"filter\":{\"range\":\"A1:A4\",\"columns\":[{\"col\":\"A\",\"values\":[\"1\"]},{\"col\":\"A\",\"values\":[\"2\"]}]}}",
      400,
    ),
    (
      "{\"sheet\":\"Zeta\",\"filter\":{\"range\":\"A1:A4\",\"columns\":[{\"col\":\"A\",\"kept\":true}]}}",
      400,
    ),
    ("{\"sheet\":\"Nope\",\"filter\":null}", 404),
    ("{\"sheet\":\"Zeta\",\"filter\":null,\"base\":5}", 400),
  ]
  for c in cases {
    let s = filter_state()
    let e = Edits::new()
    let (status, _, changed) = parts_of(handle_autofilter(s, e, c.0), e)
    assert_eq((status, changed, e.version.now), (c.1, false, 0), msg=c.0)
    assert_eq(s.book.sheet("Zeta").unwrap().auto_filter(), None, msg=c.0)
  }
}

///|
test "POST /api/autofilter: expect が今のフィルターと違えば 409 で断り、同じか省けば当てる" {
  let f1 = "{\"range\":\"A1:A4\",\"columns\":[{\"col\":\"A\",\"values\":[\"2\"],\"blank\":false}]}"
  let f2 = "{\"range\":\"A1:A4\",\"columns\":[{\"col\":\"A\",\"values\":[\"1\"],\"blank\":false}]}"
  let kept : @core.AutoFilter = {
    range: @core.Range::parse("A1:A4").unwrap(),
    columns: [{ col: 0, criterion: Kept("<top10 val=\"1\"/>"), }],
  }
  // (今のフィルター, expect の JSON（None は省く）, 状態の番号)
  let cases : Array[(String, @core.AutoFilter?, String?, Int32)] = [
    ("読んだとおり", None, Some(f1), 200),
    ("省けば比べない", None, None, 200),
    ("無いと読んだが、ほかで付いた", None, Some("null"), 409),
    ("ほかで条件が変わった", None, Some(f2), 409),
    (
      "無いと読んだが、解釈しない条件のフィルターがある",
      Some(kept),
      Some("null"),
      409,
    ),
    (
      "解釈しない列は xml 無しで今の条件と比べる",
      Some(kept),
      Some("{\"range\":\"A1:A4\",\"columns\":[{\"col\":\"A\",\"kept\":true}]}"),
      200,
    ),
  ]
  for c in cases {
    // 今のフィルターを置く。kept は条件を当て直せないので計算を作る前のブックに置き、ほかは口で当てる
    let s = filter_state(filter?=c.1)
    let e = Edits::new()
    let z = s.book.sheet("Zeta").unwrap()
    match c.1 {
      Some(_) => ()
      None =>
        assert_eq(
          parts_of(
            handle_autofilter(s, e, "{\"sheet\":\"Zeta\",\"filter\":\{f1}}"),
            e,
          ).0,
          200,
        )
    }
    let now = z.auto_filter()
    let version = e.version.now
    let expect = match c.2 {
      Some(x) => ",\"expect\":\{x}"
      None => ""
    }
    let (status, _, _) = parts_of(
      handle_autofilter(s, e, "{\"sheet\":\"Zeta\",\"filter\":null\{expect}}"),
      e,
    )
    assert_eq(status, c.3, msg=c.0)
    if status == 409 {
      assert_eq((z.auto_filter(), e.version.now), (now, version), msg=c.0)
    } else {
      assert_eq(z.auto_filter(), None, msg=c.0)
    }
  }
}
