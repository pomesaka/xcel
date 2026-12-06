///|
fn rng(a1 : String) -> @core.Range {
  @core.Range::parse(a1).unwrap()
}

///|
test "sheet_filter_of_json: 直せるフィルターと、解釈しない条件の列を持つフィルター" {
  let editable : Json = {
    "range": "B2:D9",
    "columns": [{ "col": "C", "values": ["x"], "blank": false }],
  }
  assert_eq(
    sheet_filter_of_json(editable),
    Some(
      Editable({
        range: rng("B2:D9"),
        columns: [{ col: 1, criterion: Values(values=["x"], blank=false), }],
      }),
    ),
  )
  let locked : Json = {
    "range": "B2:D9",
    "columns": [
      { "col": "B", "values": ["x"], "blank": false },
      { "col": "D", "kept": true },
    ],
  }
  assert_eq(
    sheet_filter_of_json(locked),
    Some(Locked(range=rng("B2:D9"), kept=[2], conditioned=[0, 2])),
  )
  assert_eq(sheet_filter_of_json(Json::null()), None)
  assert_eq(sheet_filter_of_json({ "range": "x", "columns": [] }), None)
}

///|
test "SheetFilter::button: 条件のある列、無い列、押せない列" {
  let f = Editable({
    range: rng("A1:C5"),
    columns: [{ col: 1, criterion: Values(values=["x"], blank=false), }],
  })
  assert_eq([f.button(0), f.button(1)], [Plain, Filtered])
  let l = Locked(range=rng("A1:C5"), kept=[2], conditioned=[2])
  assert_eq([l.button(0), l.button(2)], [Disabled, Disabled])
}

///|
test "filter_choices: 同じ文字は大文字小文字を問わず 1 つにし、辞書順に並べ、今の条件で印を付ける" {
  let texts = ["b", "Apple", "", "apple", "10", "9", "b"]
  // (名前, 今の条件, 印の付いた文字, 空白の印)
  let cases : Array[(String, @core.FilterCriterion?, Array[String], Bool?)] = [
    ("条件が無い", None, ["10", "9", "Apple", "b"], Some(true)),
    (
      "値の一覧",
      Some(Values(values=["APPLE", "9"], blank=false)),
      ["9", "Apple"],
      Some(false),
    ),
    (
      "比べる条件は全部に印",
      Some(Custom(all=true, conds=[{ op: GreaterThan, value: "1", }])),
      ["10", "9", "Apple", "b"],
      Some(true),
    ),
  ]
  for c in cases {
    let (choices, blank) = filter_choices(texts, c.1)
    assert_eq(choices.map(x => x.text), ["10", "9", "Apple", "b"], msg=c.0)
    assert_eq(choices.filter(x => x.checked).map(x => x.text), c.2, msg=c.0)
    assert_eq(blank.map(b => b.checked), c.3, msg=c.0)
  }
  assert_eq(filter_choices(["a"], None).1, None)
}

///|
test "criterion_of_choices: 全部なら外し、空なら断る" {
  let ch = (t : String, on : Bool) => { text: t, checked: on, }
  assert_eq(
    criterion_of_choices([ch("a", true), ch("b", true)], Some(ch("", true))),
    Ok(None),
  )
  assert_eq(criterion_of_choices([ch("a", true)], None), Ok(None))
  assert_eq(
    criterion_of_choices([ch("a", true), ch("b", false)], Some(ch("", true))),
    Ok(Some(Values(values=["a"], blank=true))),
  )
  assert_eq(
    criterion_of_choices([ch("a", true)], Some(ch("", false))),
    Ok(Some(Values(values=["a"], blank=false))),
  )
  assert_true(
    criterion_of_choices([ch("a", false)], Some(ch("", false))) is Err(_),
  )
}

///|
test "criterion_of_conds: 空の値を除き、1 つも無ければ断る" {
  let c1 : @core.FilterCond = { op: GreaterThanOrEqual, value: "10", }
  let empty : @core.FilterCond = { op: LessThan, value: "", }
  assert_eq(
    criterion_of_conds([c1, empty], true),
    Ok(Some(Custom(all=true, conds=[c1]))),
  )
  assert_true(criterion_of_conds([empty], false) is Err(_))
}

///|
test "with_column: 1 列だけ替え、外し、列の順を保つ" {
  let v = (s : String) => @core.FilterCriterion::Values(values=[s], blank=false)
  let f : @core.AutoFilter = {
    range: rng("A1:D9"),
    columns: [{ col: 0, criterion: v("a"), }, { col: 2, criterion: v("c"), }],
  }
  assert_eq(with_column(f, 1, Some(v("b"))).columns.map(c => c.col), [0, 1, 2])
  assert_eq(with_column(f, 2, Some(v("z"))).columns[1].criterion, v("z"))
  assert_eq(with_column(f, 0, None).columns.map(c => c.col), [2])
}

///|
test "filter_button_rect: 見出しのセルの右下に寄せ、小さいセルでは縮める" {
  assert_eq(
    filter_button_rect(100.0, 20.0, 64.0, 20.0),
    (147.0, 23.0, 16.0, 16.0),
  )
  assert_eq(filter_button_rect(0.0, 0.0, 10.0, 20.0), (1.0, 11.0, 8.0, 8.0))
}

///|
test "filter_undo_of_reply: 返事の before に sheet を足す" {
  let reply : Json = { "sheet": "S", "before": { "filter": null, "rows": [] } }
  assert_eq(
    filter_undo_of_reply(reply),
    Some({ "filter": null, "rows": [], "sheet": "S" }),
  )
  assert_eq(filter_undo_of_reply({ "sheet": "S" }), None)
}

///|
test "criterion_of_form: 値の印と比べる条件を読む" {
  let choices = [{ text: "a", checked: true, }, { text: "b", checked: true, }]
  let blank = Some({ text: "", checked: true, })
  // (名前, form, 期待)
  let cases : Array[(String, Json, Result[@core.FilterCriterion?, String])] = [
    (
      "値を 1 つ外す",
      { "kind": "values", "checked": [true, false], "blank": true },
      Ok(Some(Values(values=["a"], blank=true))),
    ),
    (
      "全部",
      { "kind": "values", "checked": [true, true], "blank": true },
      Ok(None),
    ),
    (
      "比べる。空の 2 つ目は入れない",
      {
        "kind": "custom",
        "all": false,
        "conds": [["greaterThan", " 10 "], ["lessThan", ""]],
      },
      Ok(Some(Custom(all=false, conds=[{ op: GreaterThan, value: "10", }]))),
    ),
    (
      "一覧の数が合わない",
      { "kind": "values", "checked": [true], "blank": true },
      Err("値の一覧が読めない"),
    ),
  ]
  for c in cases {
    assert_eq(criterion_of_form(c.1, choices, blank), c.2, msg=c.0)
  }
}

///|
test "filter_menu_json: 比べる条件の列はその値で埋め、値の列は空の欄にする" {
  let j = filter_menu_json(
    "B",
    Some(Custom(all=false, conds=[{ op: LessThan, value: "5", }])),
    [{ text: "x", checked: true, }],
    None,
  )
  assert_eq(field(j, "kind"), Some("custom"))
  assert_eq(
    field(j, "conds"),
    Some([["lessThan", "5"], ["greaterThanOrEqual", ""]]),
  )
  assert_eq(field(j, "blank"), Some(Json::null()))
  assert_eq(
    field(filter_menu_json("B", None, [], None), "kind"),
    Some("values"),
  )
}

///|
test "filter_toggle: あれば外し、無ければ 2 セル以上はその範囲で付け、1 つのセルと丸ごとの選択は範囲を聞く" {
  let editable = Editable({ range: rng("A1:C9"), columns: [], })
  let locked = Locked(range=rng("A1:C9"), kept=[0], conditioned=[0])
  // (今のフィルター, 選んだ範囲, single, whole, 期待)
  let cases : Array[(SheetFilter?, String, Bool, Bool, FilterToggle)] = [
    // 範囲の外のセルを選んでいても外す
    (Some(editable), "F20:F20", true, false, Remove),
    (Some(locked), "B2:C3", false, false, Remove),
    (Some(editable), "B1:B222", false, true, Remove),
    (None, "A1:C9", false, false, Add(rng("A1:C9"))),
    (None, "A1:A2", false, false, Add(rng("A1:A2"))),
    (None, "B3:B3", true, false, AskRegion(2, 1, within=None)),
    // 1 つの結合だけを選んでいる（結合で広げた範囲は 2 セル以上）
    (None, "B3:C4", true, false, AskRegion(2, 1, within=None)),
    // 列を丸ごと選んでいる。格子の終わりまでの範囲で付けず、値の続く範囲を聞いて列に絞る
    (None, "B1:B222", false, true, AskRegion(2, 1, within=Some(rng("B1:B222")))),
  ]
  for c in cases {
    assert_eq(
      filter_toggle(c.0, rng(c.1), single=c.2, whole=c.3, (2, 1)),
      c.4,
      msg=c.1,
    )
  }
}

///|
test "filter_add_body と filter_remove_body: 付けるときは expect を null、外すときは直せるフィルターだけ expect を送る" {
  assert_eq(filter_add_body("S", rng("A1:C9"), 7).to_json(), {
    "sheet": "S",
    "filter": { "range": "A1:C9", "columns": [] },
    "expect": Json::null(),
    "base": 7,
  })
  let f : @core.AutoFilter = {
    range: rng("A1:C9"),
    columns: [{ col: 1, criterion: Values(values=["x"], blank=false), }],
  }
  assert_eq(filter_remove_body("S", Editable(f), 8).to_json(), {
    "sheet": "S",
    "filter": Json::null(),
    "expect": {
      "range": "A1:C9",
      "columns": [{ "col": "B", "values": ["x"], "blank": false }],
    },
    "base": 8,
  })
  assert_eq(
    filter_remove_body(
      "S",
      Locked(range=rng("A1:C9"), kept=[0], conditioned=[0]),
      8,
    ).to_json(),
    { "sheet": "S", "filter": Json::null(), "base": 8 },
  )
}

///|
test "filter_range_of_region: 2 セル以上の範囲を読み、1 つのセルと読めない返事は断る" {
  let cases : Array[(Json, Result[@core.Range, String])] = [
    ({ "range": "A1:C9", "header": true }, Ok(rng("A1:C9"))),
    ({ "range": "A1:A2", "header": false }, Ok(rng("A1:A2"))),
    (
      { "range": "B3", "header": false },
      Err("フィルターを付ける範囲を選んでから押す"),
    ),
    (
      { "range": "B3:B3", "header": false },
      Err("フィルターを付ける範囲を選んでから押す"),
    ),
    (
      { "header": false },
      Err(
        "フィルターを付ける範囲を決められなかった。範囲を選んでから押す",
      ),
    ),
    (
      { "range": "x" },
      Err(
        "フィルターを付ける範囲を決められなかった。範囲を選んでから押す",
      ),
    ),
  ]
  for c in cases {
    assert_eq(filter_range_of_region(c.0), c.1, msg=c.0.stringify())
  }
}

///|
test "filter_range_of_region: 丸ごと選んだ行か列に絞り、重ならないか 1 つのセルになれば断る" {
  let region : Json = { "range": "A1:C9", "header": true }
  let cases : Array[(String, Result[@core.Range, String])] = [
    // 列 B を丸ごと
    ("B1:B222", Ok(rng("B1:B9"))),
    // 全部
    ("A1:AA222", Ok(rng("A1:C9"))),
    // 行 3:5 を丸ごと
    ("A3:AA5", Ok(rng("A3:C5"))),
    // 重ならない列
    (
      "E1:E222",
      Err("フィルターを付ける範囲を選んでから押す"),
    ),
    // 絞ると 1 つのセル
    ("A9:AA9", Ok(rng("A9:C9"))),
    (
      "C9:C222",
      Err("フィルターを付ける範囲を選んでから押す"),
    ),
  ]
  for c in cases {
    assert_eq(filter_range_of_region(region, within=rng(c.0)), c.1, msg=c.0)
  }
}

///|
test "filter_range_of_region: 打つ先の周りが絞った範囲に重ならなければ、セルのある範囲（used）を絞る" {
  // 全部を選び、打つ先 E4 は値の外（周りは E4 だけ）。値は A1:C10
  let empty_cursor : Json = { "range": "E4", "header": false, "used": "A1:C10" }
  let cases : Array[(Json, String, Result[@core.Range, String])] = [
    (empty_cursor, "A1:AC210", Ok(rng("A1:C10"))),
    // 列 E だけを選んだときは used にも重ならないので断る
    (
      empty_cursor,
      "E1:E210",
      Err("フィルターを付ける範囲を選んでから押す"),
    ),
    // 空のシート
    (
      { "range": "E4", "header": false, "used": Json::null() },
      "A1:AC210",
      Err("フィルターを付ける範囲を選んでから押す"),
    ),
  ]
  for c in cases {
    assert_eq(filter_range_of_region(c.0, within=rng(c.1)), c.2, msg=c.1)
  }
}

///|
test "single_target: 1 つのセルか、1 つの結合とちょうど同じ範囲だけ" {
  let merges : Array[Merge] = [{ r0: 0, c0: 0, r1: 1, c1: 1, }]
  let cases : Array[(Merge, Bool)] = [
    ({ r0: 4, c0: 4, r1: 4, c1: 4, }, true),
    ({ r0: 0, c0: 0, r1: 1, c1: 1, }, true),
    // 結合を含むが、結合より広い
    ({ r0: 0, c0: 0, r1: 2, c1: 1, }, false),
    ({ r0: 4, c0: 4, r1: 5, c1: 4, }, false),
  ]
  for c in cases {
    assert_eq(
      single_target(merges, c.0),
      c.1,
      msg="\{c.0.r0},\{c.0.c0}:\{c.0.r1},\{c.0.c1}",
    )
  }
}
