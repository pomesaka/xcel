///|
fn vals(values : Array[String], blank~ : Bool = false) -> @core.FilterCriterion {
  Values(values~, blank~)
}

///|
fn cond(op : @core.FilterOp, value : String) -> @core.FilterCond {
  { op, value, }
}

///|
fn custom(all : Bool, conds : Array[@core.FilterCond]) -> @core.FilterCriterion {
  Custom(all~, conds~)
}

///|
test "FilterCriterion::matches: セルの値と表示の文字で条件を判定する" {
  let n = (x : Double) => @core.Value::Number(x)
  let t = (s : String) => @core.Value::Text(s)
  // (名前, 条件, セルの値, 表示の文字, 満たすか)
  let cases : Array[(String, @core.FilterCriterion, @core.Value, String, Bool)] = [
    ("values: 表示の文字で一致", vals(["1.50"]), n(1.5), "1.50", true),
    (
      "values: 値の文字では一致しない",
      vals(["1.5"]),
      n(1.5),
      "1.50",
      false,
    ),
    ("values: 一覧に無い", vals(["東", "西"]), t("南"), "南", false),
    (
      "values: 大文字と小文字を区別しない",
      vals(["abc"]),
      t("ABC"),
      "ABC",
      true,
    ),
    (
      "values: 空のセルは blank が真なら見せる",
      vals(["x"], blank=true),
      Empty,
      "",
      true,
    ),
    (
      "values: 空のセルは blank が偽なら隠す",
      vals(["x"]),
      Empty,
      "",
      false,
    ),
    (
      "values: 空の文字も空とみなす",
      vals([], blank=true),
      t(""),
      "",
      true,
    ),
    (
      "custom: 9 > 10 は偽",
      custom(false, [cond(GreaterThan, "10")]),
      n(9.0),
      "9",
      false,
    ),
    (
      "custom: 10 > 10 は偽",
      custom(false, [cond(GreaterThan, "10")]),
      n(10.0),
      "10",
      false,
    ),
    (
      "custom: 11 > 10 は真",
      custom(false, [cond(GreaterThan, "10")]),
      n(11.0),
      "11",
      true,
    ),
    (
      "custom: 10 >= 10 は真",
      custom(false, [cond(GreaterThanOrEqual, "10")]),
      n(10.0),
      "10",
      true,
    ),
    (
      "custom: 9 >= 10 は偽",
      custom(false, [cond(GreaterThanOrEqual, "10")]),
      n(9.0),
      "9",
      false,
    ),
    (
      "custom: 数は表示でなく値で比べる",
      custom(false, [cond(LessThan, "2")]),
      n(1.5),
      "2",
      true,
    ),
    (
      "custom: 文字を大文字と小文字を区別せずに equal",
      custom(false, [cond(Equal, "abc")]),
      t("Abc"),
      "Abc",
      true,
    ),
    (
      "custom: notEqual",
      custom(false, [cond(NotEqual, "abc")]),
      t("abd"),
      "abd",
      true,
    ),
    (
      "custom: 文字の大小は辞書順",
      custom(false, [cond(LessThan, "b")]),
      t("apple"),
      "apple",
      true,
    ),
    (
      "custom: * は 0 文字以上",
      custom(false, [cond(Equal, "東*")]),
      t("東京"),
      "東京",
      true,
    ),
    (
      "custom: ? は 1 文字",
      custom(false, [cond(Equal, "a?c")]),
      t("abc"),
      "abc",
      true,
    ),
    (
      "custom: ? は 0 文字に当たらない",
      custom(false, [cond(Equal, "a?c")]),
      t("ac"),
      "ac",
      false,
    ),
    (
      "custom: ~ で * を逃がす",
      custom(false, [cond(Equal, "a~*")]),
      t("a*"),
      "a*",
      true,
    ),
    (
      "custom: 逃がした * は記号でない",
      custom(false, [cond(Equal, "a~*")]),
      t("ab"),
      "ab",
      false,
    ),
    (
      "custom: notEqual にもワイルドカード",
      custom(false, [cond(NotEqual, "*x")]),
      t("ax"),
      "ax",
      false,
    ),
    (
      "custom: 数のセルと数でない値の大小は偽",
      custom(false, [cond(GreaterThan, "abc")]),
      n(5.0),
      "5",
      false,
    ),
    (
      "custom: 数のセルと数でない値の equal は表示の文字と照らす",
      custom(false, [cond(Equal, "1*")]),
      n(15.0),
      "15",
      true,
    ),
    (
      "custom: 空のセルの大小は偽",
      custom(false, [cond(LessThan, "10")]),
      Empty,
      "",
      false,
    ),
    (
      "custom: 空のセルの文字の大小も偽",
      custom(false, [cond(LessThan, "b")]),
      Empty,
      "",
      false,
    ),
    (
      "custom: 空のセルは空の equal を満たす",
      custom(false, [cond(Equal, "")]),
      Empty,
      "",
      true,
    ),
    (
      "custom: 真偽値は表示の文字と equal で照らす",
      custom(false, [cond(Equal, "true")]),
      Bool(true),
      "TRUE",
      true,
    ),
    (
      "custom: エラー値の大小は偽",
      custom(false, [cond(GreaterThan, "a")]),
      Error(NA),
      "#N/A",
      false,
    ),
    (
      "custom: 末尾の ~ は捨てる",
      custom(false, [cond(Equal, "a~")]),
      t("a"),
      "a",
      true,
    ),
    (
      "custom: 数のセルと数でない値の notEqual は真",
      custom(false, [cond(NotEqual, "abc")]),
      n(5.0),
      "5",
      true,
    ),
    (
      "custom: 文字のセルと数の値の equal は偽",
      custom(false, [cond(Equal, "10")]),
      t("10"),
      "10",
      false,
    ),
    (
      "custom: 文字のセルと数の値の notEqual は真",
      custom(false, [cond(NotEqual, "10")]),
      t("10"),
      "10",
      true,
    ),
    (
      "custom: all 真で片方だけ満たせば隠す",
      custom(true, [cond(GreaterThan, "1"), cond(LessThan, "5")]),
      n(7.0),
      "7",
      false,
    ),
    (
      "custom: all 真で両方満たせば見せる",
      custom(true, [cond(GreaterThan, "1"), cond(LessThan, "5")]),
      n(3.0),
      "3",
      true,
    ),
    (
      "custom: all 偽で片方だけ満たせば見せる",
      custom(false, [cond(LessThan, "1"), cond(GreaterThan, "5")]),
      n(7.0),
      "7",
      true,
    ),
    (
      "custom: all 偽でどちらも満たさなければ隠す",
      custom(false, [cond(LessThan, "1"), cond(GreaterThan, "5")]),
      n(3.0),
      "3",
      false,
    ),
  ]
  for c in cases {
    assert_eq((c.0, c.1.matches(c.2, c.3)), (c.0, c.4))
  }
}

///|
/// 全部の列の条件を満たす行を見せ、見出しの次の行から最後の行までだけを返す。表示の文字は書式で作る。
test "Workbook::filter_hidden_rows: 全部の列の条件を満たす行だけを見せる" {
  let wb = @core.Workbook::new()
  let s = @core.Sheet::new("S")
  wb.add_sheet(s).unwrap() |> ignore
  // 0.00 の形式（組み込みの 2）
  let two = wb.styles.with_num_fmt(0, 2)
  let rows : Array[(String, Double)] = [
    ("地域", 0.0),
    ("東", 1.5),
    ("西", 2.0),
    ("東", 2.0),
    ("南", 1.5),
  ]
  for i, r in rows {
    s.set({ row: i, col: 1, }, @core.Cell::new(Text(r.0))).unwrap()
    if i > 0 {
      s
      .set({ row: i, col: 2, }, @core.Cell::new(Number(r.1), style=two))
      .unwrap()
    }
  }
  let af : @core.AutoFilter = {
    range: @core.Range::parse("B1:C5").unwrap(),
    columns: [
      { col: 0, criterion: vals(["東", "南"]), },
      { col: 1, criterion: vals(["1.50"]), },
    ],
  }
  assert_eq(wb.filter_hidden_rows(s, af), [
    (1, false),
    (2, true),
    (3, true),
    (4, false),
  ])
  // 条件の無いフィルターは全部の行を見せる
  assert_eq(wb.filter_hidden_rows(s, { ..af, columns: [], }).filter(p => p.1), [])
  // 見出しだけの範囲は行を返さない
  assert_eq(
    wb.filter_hidden_rows(s, {
      ..af,
      range: @core.Range::parse("B1:C1").unwrap(),
    }),
    [],
  )
}

///|
/// 列の編集で、条件の列の位置を数え直し、消えた列の条件は消える。
test "AutoFilter::after_edit: 列の編集で条件の列を数え直す" {
  let af : @core.AutoFilter = {
    range: @core.Range::parse("B1:D9").unwrap(),
    columns: [
      { col: 0, criterion: vals(["a"]), },
      { col: 2, criterion: vals(["c"]), },
    ],
  }
  let cases : Array[(String, @core.LineEdit, @core.AutoFilter?)] = [
    (
      "範囲の左に挿入すると範囲がずれ、位置は変わらない",
      Insert(axis=Cols, at=0, count=1, across=Whole),
      Some({ ..af, range: @core.Range::parse("C1:E9").unwrap(), }),
    ),
    (
      "範囲の中に挿入すると、後ろの列の位置がずれる",
      Insert(axis=Cols, at=2, count=1, across=Whole),
      Some({
        range: @core.Range::parse("B1:E9").unwrap(),
        columns: [
          { col: 0, criterion: vals(["a"]), },
          { col: 3, criterion: vals(["c"]), },
        ],
      }),
    ),
    (
      "条件の列を消すと、その条件が消える",
      Delete(axis=Cols, at=1, count=1, across=Whole),
      Some({
        range: @core.Range::parse("B1:C9").unwrap(),
        columns: [{ col: 1, criterion: vals(["c"]), }],
      }),
    ),
    (
      "範囲を全部消すと無くなる",
      Delete(axis=Cols, at=1, count=3, across=Whole),
      None,
    ),
  ]
  for c in cases {
    assert_eq((c.0, af.after_edit(c.1)), (c.0, c.2))
  }
}

///|
test "AutoFilter::has_kept と body_rows" {
  let af : @core.AutoFilter = {
    range: @core.Range::parse("A3:B9").unwrap(),
    columns: [{ col: 1, criterion: Kept("<top10 val=\"10\"/>"), }],
  }
  assert_true(af.has_kept())
  assert_false({ ..af, columns: [], }.has_kept())
  assert_eq(af.body_rows(), Some((3, 8)))
}
