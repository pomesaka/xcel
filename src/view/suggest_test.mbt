///|
/// テストのセル。text が `=` で始まれば式（値は value）、ほかは数か文字の値。
priv struct SCell {
  at : String
  text : String
  value : @core.Value
}

///|
fn sc(at : String, text : String, value~ : @core.Value = Number(1.0)) -> SCell {
  { at, text, value, }
}

///|
/// シートを name の順に足したブック。
fn suggest_book(sheets : Array[(String, Array[SCell])]) -> @core.Workbook {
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
        match (Some(@string.parse_int(c.text, radix=10)) catch { _ => None }) {
          Some(n) => @core.Cell::new(Number(n.to_double()))
          None => @core.Cell::new(Text(c.text))
        }
      }
      d.set(at, cell).unwrap()
    }
    wb.add_sheet(d) |> ignore
  }
  wb
}

///|
/// 提案を 1 件 1 行の短い文にする。
fn brief(s : @view.Suggestion) -> String {
  match s {
    InconsistentFormula(sheet~, at~, expected~, formula~) =>
      "inconsistent \{sheet}!\{at.to_a1()} \{formula} -> \{expected}"
    OmitsAdjacent(sheet~, at~, adjacent~, ..) =>
      "omits \{sheet}!\{at.to_a1()} \{adjacent.to_a1()}"
    // 段 B の規則は返事の JSON を 1 行で（規則ごとのテストは suggest_sheet_test.mbt）
    _ => s.to_json().stringify()
  }
}

///|
fn found_of(cells : Array[SCell]) -> Array[String] {
  @view.suggestions(
    hyperlinks=_ => [],
    suggest_book([("S", cells)]),
    @view.CheckOptions::default(),
  ).found.map(brief)
}

///|
test "inconsistent-formula: 上と下が同じ形でこのセルだけ違えば出し、ほかは出さない" {
  let col = (b1 : String, b2 : String, b3 : String) => {
    [
      sc("A1", "1"),
      sc("A2", "2"),
      sc("A3", "3"),
      sc("B2", "=" + b1),
      sc("B3", "=" + b2),
      sc("B4", "=" + b3),
    ]
  }
  let cases : Array[(String, Array[SCell], Array[String])] = [
    ("縦", col("A1*2", "A2*3", "A3*2"), ["inconsistent S!B3 A2*3 -> A2*2"]),
    ("参照の無い式の並び", col("1+2", "2-1", "1+2"), []),
    (
      "名前だけの式の並び",
      col("Rate*2", "Rate*3", "Rate*2"),
      ["inconsistent S!B3 Rate*3 -> Rate*2"],
    ),
    (
      "横",
      [sc("A1", "=A5*2"), sc("B1", "=B5*3"), sc("C1", "=C5*2")],
      ["inconsistent S!B1 B5*3 -> B5*2"],
    ),
    (
      "縦と横の両方で当たっても 1 件",
      [
        sc("B1", "=B8+1"),
        sc("A2", "=A9+1"),
        sc("B2", "=B9+2"),
        sc("C2", "=C9+1"),
        sc("B3", "=B10+1"),
      ],
      ["inconsistent S!B2 B9+2 -> B9+1"],
    ),
    ("上と下の形が違う", col("A1*2", "A2*3", "A3*4"), []),
    ("同じ形", col("A1*2", "A2*2", "A3*2"), []),
    ("上が値", [sc("B1", "5"), sc("B2", "=A2*3"), sc("B3", "=A3*2")], []),
    ("下が空", [sc("B1", "=A1*2"), sc("B2", "=A2*3")], []),
    (
      "絶対参照",
      col("$A$1*2", "$A$1*3", "$A$1*2"),
      ["inconsistent S!B3 $A$1*3 -> $A$1*2"],
    ),
    ("全部 $A$1 は同じ形", col("$A$1*2", "$A$1*2", "$A$1*2"), []),
    (
      "ほかのシートの参照も写すとずれる",
      col("T!A1", "T!A9", "T!A3"),
      ["inconsistent S!B3 T!A9 -> T!A2"],
    ),
    (
      "ほかのシートの参照を写した列は同じ形",
      col("T!A1", "T!A2", "T!A3"),
      [],
    ),
    (
      "ほかのシートの同じセルを読む列は、写した形でない",
      col("T!A1", "T!A9", "T!A1"),
      [],
    ),
    (
      "綴りの違い（小文字、空白）は同じ形",
      col("A1*2", "a2 * 2", "A3*2"),
      [],
    ),
    (
      "全列の参照",
      col("SUM(A:A)", "SUM(B:B)", "SUM(A:A)"),
      ["inconsistent S!B3 SUM(B:B) -> SUM(A:A)"],
    ),
  ]
  for c in cases {
    assert_eq((c.0, found_of(c.1)), (c.0, c.2))
  }
}

///|
test "inconsistent-formula: 配列数式とこぼれる式、表の計算列のセルは出さない" {
  let wb = suggest_book([
    ("S", [sc("B1", "=A1*2"), sc("B2", "=A2*3"), sc("B3", "=A3*2")]),
  ])
  let sheet = wb.sheet("S").unwrap()
  let w = wb.setup_writer()
  let b2 = @core.CellRef::parse("B2").unwrap()
  let kinds : Array[(String, @core.Formula)] = [
    (
      "配列数式",
      { text: "A2*3", kind: Array(@core.Range::parse("B2").unwrap()), },
    ),
    ("こぼれる式", @core.Formula::spill("A2*3", b2)),
  ]
  for k in kinds {
    w.set(sheet, b2, @core.Cell::new(Number(1.0), formula=k.1)) |> ignore
    let got = @view.suggestions(
        hyperlinks=_ => [],
        wb,
        @view.CheckOptions::default(),
      ).found
    assert_eq((k.0, got.length()), (k.0, 0))
  }
  let calc = suggest_book([
    ("S", [sc("B2", "=A2*2"), sc("B3", "=A3*3"), sc("B4", "=A4*2")]),
  ])
  calc
  .add_table("S", {
    name: "T",
    range: @core.Range::parse("A1:B5").unwrap(),
    header_rows: 1,
    totals_rows: 0,
    columns: [
      { name: "a", calculated: None, totals_formula: None, },
      { name: "b", calculated: Some("A2*2"), totals_formula: None, },
    ],
    auto_filter: None,
  })
  .unwrap()
  assert_eq(
    @view.suggestions(hyperlinks=_ => [], calc, @view.CheckOptions::default()).found.length(),
    0,
  )
}

///|
test "omits-adjacent: 範囲の端のすぐ外が数なら出し、文字、空、小計、循環の手前は出さない" {
  let nums = [sc("A1", "1"), sc("A2", "2"), sc("A3", "3"), sc("A4", "4")]
  let plus = (cells : Array[SCell]) => [..nums, ..cells]
  let cases : Array[(String, Array[SCell], Array[String])] = [
    ("下の外", plus([sc("A6", "=SUM(A1:A3)")]), ["omits S!A6 A4"]),
    (
      "上の外（下の外は式のセル自身）",
      plus([sc("A5", "=SUM(A2:A4)")]),
      ["omits S!A5 A1"],
    ),
    (
      "上と下の両方が数なら下の 1 件",
      plus([sc("A9", "=SUM(A2:A3)")]),
      ["omits S!A9 A4"],
    ),
    (
      "横",
      [sc("A1", "1"), sc("B1", "2"), sc("C1", "3"), sc("E1", "=SUM(A1:B1)")],
      ["omits S!E1 C1"],
    ),
    (
      "外が数を返す式",
      [sc("A1", "1"), sc("A2", "2"), sc("A3", "=A1*2"), sc("A5", "=SUM(A1:A2)")],
      ["omits S!A5 A3"],
    ),
    ("絶対参照", plus([sc("A6", "=SUM($A$1:$A$3)")]), ["omits S!A6 A4"]),
    (
      "数を足した集計",
      plus([sc("A6", "=SUM(A1:A3,5)")]),
      ["omits S!A6 A4"],
    ),
    (
      "SUBTOTAL の番号は範囲と数えない",
      plus([sc("A6", "=SUBTOTAL(9,A1:A3)")]),
      ["omits S!A6 A4"],
    ),
    (
      "AGGREGATE の 2 つの番号は範囲と数えない",
      plus([sc("A6", "=AGGREGATE(9,6,A1:A3)")]),
      ["omits S!A6 A4"],
    ),
    (
      "入れ子の集計",
      plus([sc("A6", "=IF(B1,SUM(A1:A3),0)")]),
      ["omits S!A6 A4"],
    ),
    (
      "外が文字（見出し）",
      [
        sc("A1", "見出し"),
        sc("A2", "2"),
        sc("A3", "3"),
        sc("A5", "=SUM(A2:A3)"),
      ],
      [],
    ),
    (
      "外がエラー",
      [
        sc("A1", "1"),
        sc("A2", "2"),
        sc("A3", "=1/0", value=Error(Div0)),
        sc("A5", "=SUM(A1:A2)"),
      ],
      [],
    ),
    (
      "外の式が集計（小計の段）",
      [
        sc("A1", "1"),
        sc("A2", "2"),
        sc("A3", "=SUM(A1:A2)"),
        sc("A5", "=SUM(A1:A2)"),
      ],
      [],
    ),
    (
      "外の式がこの式のセルを読む",
      [sc("A1", "1"), sc("A2", "2"), sc("A3", "=A5*2"), sc("A5", "=SUM(A1:A2)")],
      [],
    ),
    ("1 セルの範囲", plus([sc("A6", "=SUM(A2:A2)")]), []),
    ("2 列の範囲", plus([sc("A6", "=SUM(A1:B3)")]), []),
    ("範囲が 2 つ", plus([sc("A6", "=SUM(A1:A2,A3:A3)")]), []),
    ("全列の参照", plus([sc("C1", "=SUM(A:A)")]), []),
    ("ほかのシートの範囲", plus([sc("A6", "=SUM(T!A1:A3)")]), []),
    (
      "同じシートを名前で書いた範囲（大文字と小文字は区別しない）",
      plus([sc("A6", "=SUM(s!A1:A3)")]),
      ["omits S!A6 A4"],
    ),
    (
      "外のセルを同じ式のほかの範囲が含む",
      [
        sc("A1", "1"),
        sc("A2", "2"),
        sc("A3", "3"),
        sc("A4", "4"),
        sc("B1", "=SUM(A1:A2)-SUM(A3:A4)"),
      ],
      [],
    ),
    (
      "動く窓の集計",
      [
        sc("A1", "1"),
        sc("A2", "2"),
        sc("A3", "3"),
        sc("A4", "4"),
        sc("A5", "5"),
        sc("B1", "=SUM(A1:A3)"),
        sc("B2", "=SUM(A2:A4)"),
        sc("B3", "=SUM(A3:A5)"),
      ],
      [],
    ),
    (
      "絶対の範囲にほかの相対の参照を掛けた集計は動く窓でない",
      [
        sc("A1", "1"),
        sc("A2", "2"),
        sc("A3", "3"),
        sc("B5", "=SUM($A$1:$A$2)*C5"),
        sc("B6", "=SUM($A$1:$A$2)*C6"),
      ],
      ["omits S!B5 A3", "omits S!B6 A3"],
    ),
    (
      "絶対の範囲を写した集計は動く窓でない",
      [
        sc("A1", "1"),
        sc("A2", "2"),
        sc("A3", "3"),
        sc("B5", "=SUM($A$1:$A$2)"),
        sc("B6", "=SUM($A$1:$A$2)"),
      ],
      ["omits S!B5 A3", "omits S!B6 A3"],
    ),
    (
      "外が真偽値",
      [
        sc("A1", "1"),
        sc("A2", "2"),
        sc("A3", "=TRUE()", value=Bool(true)),
        sc("A5", "=SUM(A1:A2)"),
      ],
      [],
    ),
    ("名前と並べた集計", plus([sc("A6", "=SUM(A1:A3,売上)")]), []),
    (
      "範囲の和と並べた集計",
      plus([sc("A6", "=SUM(A1:A3,(C1,C2))")]),
      [],
    ),
    (
      "OFFSET と並べた集計",
      plus([sc("A6", "=SUM(A1:A3,OFFSET(C1,0,0))")]),
      [],
    ),
    (
      "外の式がこの式のセルを、シートの名前を付けて読む",
      [
        sc("A1", "1"),
        sc("A2", "2"),
        sc("A3", "=S!A5*2"),
        sc("A5", "=SUM(A1:A2)"),
      ],
      [],
    ),
    (
      "条件付きの集計は見ない",
      plus([sc("A6", "=SUMIF(A1:A3,\">0\")")]),
      [],
    ),
  ]
  for c in cases {
    assert_eq((c.0, found_of(c.1)), (c.0, c.2))
  }
}

///|
test "suggestions: シートの順、行、列、規則の順に並べ、規則ごとに上限で切って summary に切る前の数を出す" {
  // Z と A の 2 シート。どちらも B2 に 2 つの規則が当たり、C1 に omits-adjacent が当たる
  let sheet = [
    sc("A1", "1"),
    sc("A2", "2"),
    sc("A3", "3"),
    sc("A4", "4"),
    sc("B1", "=A1*2"),
    sc("B2", "=SUM(A2:A3)"),
    sc("B3", "=A3*2"),
    sc("C1", "=SUM(A1:A2)"),
  ]
  let wb = suggest_book([("Z", sheet), ("A", sheet)])
  let all = @view.suggestions(
    hyperlinks=_ => [],
    wb,
    @view.CheckOptions::default(),
  )
  assert_eq(all.found.map(brief), [
    "omits Z!C1 A3", "inconsistent Z!B2 SUM(A2:A3) -> A2*2", "omits Z!B2 A4", "omits A!C1 A3",
    "inconsistent A!B2 SUM(A2:A3) -> A2*2", "omits A!B2 A4",
  ])
  // (上限, 切ったか)。summary はいつも切る前の数（inconsistent 2、omits 4）
  let cases : Array[(Int32, Bool)] = [(1, true), (2, true), (4, false)]
  for c in cases {
    let got = @view.suggestions(hyperlinks=_ => [], wb, {
      ..@view.CheckOptions::default(),
      limit: c.0,
    })
    let per = [@view.CheckRule::InconsistentFormula, OmitsAdjacent].map(r => {
      got.found.filter(s => s.rule() == r).length()
    })
    assert_eq(
      (per, got.summary.map(p => p.1), got.truncated),
      ([@cmp.minimum(c.0, 2), @cmp.minimum(c.0, 4)], [2, 4], c.1),
      msg="limit \{c.0}",
    )
  }
  let only = @view.suggestions(hyperlinks=_ => [], wb, {
    ..@view.CheckOptions::default(),
    no_rules: [InconsistentFormula],
  })
  assert_eq(only.summary, [(OmitsAdjacent, 4)])
  assert_true(only.found.iter().all(s => s.rule() == OmitsAdjacent))
}

///|
test "omits-adjacent: 範囲の上の外が日付の見出しなら出さない" {
  let wb = suggest_book([
    ("S", [sc("A2", "1"), sc("A3", "2"), sc("A5", "=SUM(A2:A3)")]),
  ])
  let sheet = wb.sheet("S").unwrap()
  let date_style = wb.styles.with_num_fmt(0, 14).value
  let w = wb.setup_writer()
  let a1 = @core.CellRef::parse("A1").unwrap()
  w.set(sheet, a1, @core.Cell::new(Number(45383.0), style=date_style)) |> ignore
  assert_eq(
    @view.suggestions(hyperlinks=_ => [], wb, @view.CheckOptions::default()).found.map(
      brief,
    ),
    [],
  )
  w.set(sheet, a1, @core.Cell::new(Number(45383.0))) |> ignore
  assert_eq(
    @view.suggestions(hyperlinks=_ => [], wb, @view.CheckOptions::default()).found.map(
      brief,
    ),
    ["omits S!A5 A1"],
  )
}
