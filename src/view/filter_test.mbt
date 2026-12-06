///|
test "filter の JSON: 書く形と読む形が同じ" {
  let cases = [
    "{\"range\":\"B2:D9\",\"columns\":[{\"col\":\"B\",\"values\":[\"東\",\"西\"],\"blank\":true}]}",
    "{\"range\":\"B2:D9\",\"columns\":[{\"col\":\"C\",\"custom\":{\"all\":true,\"conds\":[{\"op\":\"greaterThan\",\"value\":\"1\"},{\"op\":\"lessThan\",\"value\":\"5\"}]}}]}",
    "{\"range\":\"A1:C3\",\"columns\":[]}",
  ]
  for text in cases {
    let f = @view.parse_filter(@json.parse(text), None, allow_kept=false).unwrap()
    assert_eq(f.map(x => @view.filter_to_json(x)).unwrap().stringify(), text)
  }
  assert_eq(@view.parse_filter(Json::null(), None, allow_kept=false), Ok(None))
}

///|
test "filter の JSON: 列は名前の順に並べ、小文字の列の名前も受ける" {
  let f = @view.parse_filter(
      @json.parse(
        "{\"range\":\"A1:D9\",\"columns\":[{\"col\":\"d\",\"values\":[\"x\"]},{\"col\":\"B\",\"values\":[\"y\"]}]}",
      ),
      None,
      allow_kept=false,
    )
    .unwrap()
    .unwrap()
  assert_eq(f.columns.map(c => c.col), [1, 3])
}

///|
/// kept の列は、元に戻すとき（allow_kept）に、今のフィルターの同じ列が kept のときだけ受け、その条件を写す。
test "filter の JSON: kept の列" {
  let current : @core.AutoFilter = {
    range: @core.Range::parse("B1:D9").unwrap(),
    columns: [{ col: 1, criterion: Kept("<top10 val=\"3\"/>"), }],
  }
  assert_eq(
    @view.filter_to_json(current).stringify(),
    "{\"range\":\"B1:D9\",\"columns\":[{\"col\":\"C\",\"kept\":true}]}",
  )
  let text = "{\"range\":\"B1:D9\",\"columns\":[{\"col\":\"C\",\"kept\":true}]}"
  assert_eq(
    @view.parse_filter(@json.parse(text), Some(current), allow_kept=true),
    Ok(Some(current)),
  )
  assert_true(
    @view.parse_filter(@json.parse(text), Some(current), allow_kept=false)
    is Err(_),
  )
  // xml を書けば、今のフィルターが無くても受ける（外した後に元に戻す）。XML として読めなければ断る
  let with_xml = "{\"range\":\"B1:D9\",\"columns\":[{\"col\":\"C\",\"kept\":true,\"xml\":\"<top10 val=\\\"3\\\"/>\"}]}"
  assert_eq(
    @view.parse_filter(@json.parse(with_xml), None, allow_kept=true),
    Ok(Some(current)),
  )
  assert_eq(@view.filter_to_json(current, with_xml=true).stringify(), with_xml)
  let broken = "{\"range\":\"B1:D9\",\"columns\":[{\"col\":\"C\",\"kept\":true,\"xml\":\"<top10\"}]}"
  assert_true(
    @view.parse_filter(@json.parse(broken), None, allow_kept=true) is Err(_),
  )
  // 今のフィルターの同じ列が kept でない
  let other = "{\"range\":\"B1:D9\",\"columns\":[{\"col\":\"D\",\"kept\":true}]}"
  assert_true(
    @view.parse_filter(@json.parse(other), Some(current), allow_kept=true)
    is Err(_),
  )
}

///|
test "filter の JSON: 矛盾した指定を断る" {
  let bad = [
    "[]", "{\"columns\":[]}", "{\"range\":\"A1:\"}", "{\"range\":\"A1:C9\",\"columns\":{}}",
    "{\"range\":\"A1:C9\",\"columns\":[{\"col\":\"D\",\"values\":[\"x\"]}]}", "{\"range\":\"A1:C9\",\"columns\":[{\"col\":\"1\",\"values\":[\"x\"]}]}",
    "{\"range\":\"A1:C9\",\"columns\":[{\"col\":\"B\",\"values\":[\"x\"]},{\"col\":\"B\",\"values\":[\"y\"]}]}",
    "{\"range\":\"A1:C9\",\"columns\":[{\"col\":\"B\"}]}", "{\"range\":\"A1:C9\",\"columns\":[{\"col\":\"B\",\"values\":[\"x\"],\"custom\":{\"conds\":[{\"op\":\"equal\",\"value\":\"x\"}]}}]}",
    "{\"range\":\"A1:C9\",\"columns\":[{\"col\":\"B\",\"values\":[]}]}", "{\"range\":\"A1:C9\",\"columns\":[{\"col\":\"B\",\"values\":[1]}]}",
    "{\"range\":\"A1:C9\",\"columns\":[{\"col\":\"B\",\"custom\":{\"conds\":[]}}]}",
    "{\"range\":\"A1:C9\",\"columns\":[{\"col\":\"B\",\"custom\":{\"conds\":[{\"op\":\"equal\",\"value\":\"a\"},{\"op\":\"equal\",\"value\":\"b\"},{\"op\":\"equal\",\"value\":\"c\"}]}}]}",
    "{\"range\":\"A1:C9\",\"columns\":[{\"col\":\"B\",\"custom\":{\"conds\":[{\"op\":\"contains\",\"value\":\"a\"}]}}]}",
    "{\"range\":\"A1:C9\",\"columns\":[{\"col\":\"B\",\"custom\":{\"conds\":[{\"op\":\"equal\",\"value\":1}]}}]}",
  ]
  for text in bad {
    assert_true(
      @view.parse_filter(@json.parse(text), None, allow_kept=false) is Err(_),
      msg=text,
    )
  }
  // 空の values でも blank が真なら受ける
  assert_true(
    @view.parse_filter(
      @json.parse(
        "{\"range\":\"A1:C9\",\"columns\":[{\"col\":\"B\",\"values\":[],\"blank\":true}]}",
      ),
      None,
      allow_kept=false,
    )
    is Ok(_),
  )
}

///|
test "parse_autofilter_body: rows と base を読み、本文に書き戻す" {
  let text = "{\"sheet\":\"S\",\"filter\":null,\"rows\":[{\"at\":2,\"count\":3,\"hidden\":true}],\"base\":4}"
  let body = @view.parse_autofilter_body(@json.parse(text), _ => None).unwrap()
  assert_eq(body, {
    sheet: "S",
    filter: None,
    rows: Some([(2, 4, true)]),
    base: Some(4),
  })
  assert_eq(body.to_json().stringify(), text)
  let bad = [
    "{\"filter\":null}", "{\"sheet\":\"S\"}", "{\"sheet\":\"S\",\"filter\":null,\"rows\":[{\"at\":0,\"count\":0,\"hidden\":true}]}",
    "{\"sheet\":\"S\",\"filter\":null,\"rows\":[{\"at\":0,\"count\":1,\"hidden\":1}]}",
    "{\"sheet\":\"S\",\"filter\":null,\"rows\":[{\"at\":1048575,\"count\":2,\"hidden\":true}]}",
    "{\"sheet\":\"S\",\"filter\":null,\"base\":\"x\"}",
  ]
  for t in bad {
    assert_true(
      @view.parse_autofilter_body(@json.parse(t), _ => None) is Err(_),
      msg=t,
    )
  }
}
