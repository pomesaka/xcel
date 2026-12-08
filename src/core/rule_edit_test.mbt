///|
fn rg(a1 : String) -> @core.Range {
  @core.Range::parse(a1).unwrap()
}

///|
fn list_rule(a1 : String) -> @core.DataValidation {
  {
    ranges: [rg(a1)],
    kind: List("\"a,b\""),
    allow_blank: true,
    show_dropdown: true,
    error_style: Stop,
    show_prompt: false,
    show_error: true,
    prompt: None,
    error: None,
  }
}

///|
fn cf(a1 : String, priority : Int32) -> @core.CfEntry {
  {
    ranges: [rg(a1)],
    rule: { kind: Expression("A1"), priority, stop_if_true: false, dxf: None, },
  }
}

///|
fn dv_ranges(s : @core.Sheet) -> Array[String] {
  s.validations().map(v => v.ranges[0].to_a1())
}

///|
test "put_validation と remove_validation: 足すと末尾、置き換えは位置を保ち、消すと詰まる。重なりと無い index は断る" {
  let s = @core.SheetDraft::new("S")
  assert_eq(s.sheet().put_validation(None, list_rule("A1:A3")), Ok(None))
  assert_eq(s.sheet().put_validation(None, list_rule("B1:B3")), Ok(None))
  assert_eq(dv_ranges(s.sheet()), ["A1:A3", "B1:B3"])
  // 自分と同じ範囲への置き換えは通る
  assert_eq(
    s.sheet().put_validation(Some(0), list_rule("A1:A4")),
    Ok(Some(list_rule("A1:A3"))),
  )
  assert_eq(dv_ranges(s.sheet()), ["A1:A4", "B1:B3"])
  // ほかと 1 セルだけ重なる足しと置き換えは断り、何も変えない
  let refused : Array[(Int32?, String, @core.ModelError)] = [
    (None, "B3:C3", OverlappingValidation(rg("B3:C3"), rg("B1:B3"))),
    (Some(0), "A1:B1", OverlappingValidation(rg("A1:B1"), rg("B1:B3"))),
    (Some(2), "D1", NoRule("2")),
  ]
  for c in refused {
    assert_eq(s.sheet().put_validation(c.0, list_rule(c.1)), Err(c.2), msg=c.1)
    assert_eq(dv_ranges(s.sheet()), ["A1:A4", "B1:B3"], msg=c.1)
  }
  assert_eq(
    s.sheet().put_validation(None, { ..list_rule("D1"), ranges: [], }),
    Err(EmptyRanges),
  )
  assert_eq(s.sheet().remove_validation(0), Ok(list_rule("A1:A4")))
  assert_eq(dv_ranges(s.sheet()), ["B1:B3"])
  assert_eq(s.sheet().remove_validation(1), Err(NoRule("1")))
}

///|
test "put_cf_rule: 既にある priority を指して足すと、その番号以上を後ろへずらす" {
  let cases : Array[(Int32, Array[Int32])] = [
    // (足す priority, 足した後の priority の並び（組の順）)
    (2, [1, 3, 4, 2]),
    (10, [1, 2, 3, 10]),
  ]
  for c in cases {
    let s = @core.SheetDraft::new("S")
    for p in [1, 2, 3] {
      s.sheet().put_cf_rule(None, cf("A1", p)).unwrap() |> ignore
    }
    assert_eq(s.sheet().put_cf_rule(None, cf("B1", c.0)), Ok(None))
    assert_eq(
      s.sheet().conditional_formats().map(f => f.rules[0].priority),
      c.1,
      msg="\{c.0}",
    )
  }
  assert_eq(@core.SheetDraft::new("S").sheet().next_cf_priority(), 1)
}

///|
test "put_cf_rule と remove_cf_rule: 同じ範囲の置き換えは組に残り、範囲が変われば自分の組になる。空になった組は消える" {
  let s = @core.SheetDraft::new("S")
  s
  .sheet()
  .add_conditional_format({
    ranges: [rg("A1:A9")],
    rules: [cf("A1", 1).rule, cf("A1", 2).rule],
  })
  .unwrap()
  let replaced = {
    ..cf("A1:A9", 1),
    rule: { ..cf("A1", 1).rule, stop_if_true: true, },
  }
  assert_eq(s.sheet().put_cf_rule(Some(1), replaced), Ok(Some(cf("A1:A9", 1))))
  assert_eq(s.sheet().conditional_formats().length(), 1)
  assert_eq(s.sheet().conditional_formats()[0].rules[0].stop_if_true, true)
  // 範囲を変えると組から抜けて末尾の組になる
  s.sheet().put_cf_rule(Some(2), cf("C1", 2)).unwrap() |> ignore
  assert_eq(
    s
    .sheet()
    .conditional_formats()
    .map(f => (f.ranges[0].to_a1(), f.rules.length())),
    [("A1:A9", 1), ("C1", 1)],
  )
  assert_eq(s.sheet().cf_rules().map(e => e.rule.priority), [1, 2])
  assert_eq(s.sheet().remove_cf_rule(1).map(e => e.rule.priority), Ok(1))
  assert_eq(s.sheet().conditional_formats().map(f => f.ranges[0].to_a1()), [
    "C1",
  ])
  assert_eq(s.sheet().remove_cf_rule(1), Err(NoRule("1")))
  assert_eq(s.sheet().put_cf_rule(Some(9), cf("A1", 9)), Err(NoRule("9")))
}
