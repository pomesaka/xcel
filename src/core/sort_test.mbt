///|
fn order(sheet : String, range : String, rows : Array[Int32]) -> @core.RowOrder {
  // rows は 1 から数えた行（A1 の綴りと同じ）で書き、0 からに直す
  { sheet, range: rng(range), rows: rows.map(r => r - 1), }
}

///|
test "RowOrder::check は置換と上限の中だけを通す" {
  // (範囲, rows, 通るか)
  let cases : Array[(String, Array[Int32], Bool)] = [
    ("A1:B3", [3, 1, 2], true),
    ("A1:B3", [1, 2, 3], true),
    ("A1:B3", [1, 1, 3], false),
    ("A1:B3", [1, 2], false),
    ("A1:B3", [1, 2, 3, 4], false),
    ("A2:B4", [1, 2, 3], false),
    ("A1:B3", [0, 1, 2], false),
  ]
  for c in cases {
    assert_eq(
      order("S", c.0, c.1).check() is Ok(_),
      c.2,
      msg="\{c.0} \{c.1.length()}",
    )
  }
  let last = @core.MAX_ROWS
  let out : @core.RowOrder = {
    sheet: "S",
    range: { start: { row: last - 1, col: 0, }, end: { row: last, col: 0, }, },
    rows: [last, last - 1],
  }
  assert_true(out.check() is Err(OutOfBounds(_)))
}

///|
test "RowOrder の inverse、moved、is_identity、moved_rows" {
  let o = order("S", "B2:C4", [4, 2, 3])
  assert_eq(o.inverse(), order("S", "B2:C4", [3, 4, 2]))
  assert_eq(o.inverse().inverse(), o)
  // 4 行目は 2 行目へ、2 行目は 3 行目へ
  assert_eq(o.moved("S", at("B4")), Some(at("B2")))
  assert_eq(o.moved("s", at("C2")), Some(at("C3")))
  assert_eq(o.moved("S", at("A4")), None)
  assert_eq(o.moved("S", at("B5")), None)
  assert_eq(o.moved("T", at("B4")), None)
  let p = order("S", "A1:A3", [1, 3, 2])
  assert_eq(p.moved("S", at("A1")), None)
  assert_eq(p.moved_rows(), 2)
  assert_false(p.is_identity())
  assert_true(order("S", "A1:A3", [1, 2, 3]).is_identity())
  assert_eq(order("S", "A1:A3", [1, 2, 3]).moved_rows(), 0)
}

///|
/// 並べ替えの試しのシート。A1:B3 に値と書式、C 列に範囲の外の値、行の高さと隠れ、規則と名前を持つ。
fn sort_book() -> @core.Workbook {
  let book = @core.Workbook::new()
  let s = @core.SheetDraft::new("S")
  for i in 0..<3 {
    let n = (i + 1).to_double()
    s.set({ row: i, col: 0, }, @core.Cell::new(Number(n), style=i + 1)).unwrap()
    s.set({ row: i, col: 1, }, @core.Cell::new(Number(n * 10.0))).unwrap()
    s.set({ row: i, col: 2, }, @core.Cell::new(Number(n * 100.0))).unwrap()
  }
  s.sheet().set_row_height(0, 0, Some(Custom(30.0))).unwrap()
  s.set_row_hidden(2, 2, true).unwrap()
  s
  .sheet()
  .add_conditional_format({
    ranges: [rng("A1:A1")],
    rules: [
      {
        priority: 1,
        stop_if_true: false,
        kind: Expression("A1>1"),
        dxf: Some(0),
      },
    ],
  })
  .unwrap()
  s.sheet().add_validation({ ..dv(AnyValue), ranges: [rng("B2")], }).unwrap()
  book.add_sheet(s).unwrap() |> ignore
  book
}

///|
test "apply_row_order はセルを書式ごと動かし、範囲の外、行の情報、規則を変えない" {
  let book = sort_book()
  let s = book.sheet("S").unwrap()
  let cfs = s.conditional_formats()
  let dvs = s.validations()
  let report = book
    .setup_writer()
    .apply_row_order(order("S", "A1:B3", [3, 1, 2]), keep_formulas)
    .unwrap()
  assert_eq(report.changed, rng("A1:B3"))
  assert_eq(report.rewritten, [])
  assert_eq(numbers(s), [
    "A1=3/3", "B1=30/0", "C1=100/0", "A2=1/1", "B2=10/0", "C2=200/0", "A3=2/2", "B3=20/0",
    "C3=300/0",
  ])
  assert_eq(s.row_info(0).bind(r => r.height), Some(Custom(30.0)))
  assert_true(s.row_hidden(2))
  assert_eq(s.conditional_formats(), cfs)
  assert_eq(s.validations(), dvs)
  assert_eq(book.range_moves(), 1)
}

///|
test "apply_row_order は動いたセルの式にだけ rewrite を行の差で呼ぶ" {
  let book = @core.Workbook::new()
  let s = @core.SheetDraft::new("S")
  let f = (text : String) => {
    @core.Cell::new(Empty, formula=@core.Formula::normal(text))
  }
  s.set(at("A1"), f("ONE")).unwrap()
  s.set(at("A2"), f("TWO")).unwrap()
  s.set(at("A3"), f("THREE")).unwrap()
  s.set(at("D1"), f("SUM(A1:A3)")).unwrap()
  book.add_sheet(s).unwrap() |> ignore
  let calls : Array[String] = []
  let rewrite = (text : String, home : String, dr : Int32, dc : Int32) => {
    calls.push("\{text} \{home} \{dr} \{dc}")
    Some(if text == "TWO" { "TWO!" } else { text })
  }
  let report = book
    .setup_writer()
    .apply_row_order(order("S", "A1:A3", [1, 3, 2]), rewrite)
    .unwrap()
  assert_eq(calls, ["THREE S -1 0", "TWO S 1 0"])
  assert_eq(report.rewritten, [
    {
      sheet: "S",
      at: at("A3"),
      before_sheet: "S",
      before_at: at("A2"),
      before: "TWO",
    },
  ])
  assert_eq(
    s.sheet().get(at("A3")).bind(c => c.formula).map(f => f.text),
    Some("TWO!"),
  )
  assert_eq(
    s.sheet().get(at("D1")).bind(c => c.formula).map(f => f.text),
    Some("SUM(A1:A3)"),
  )
}

///|
test "apply_row_order を断るときは、何も変えない" {
  let book = @core.Workbook::new()
  let s = @core.SheetDraft::new("S")
  for i in 0..<6 {
    s.set({ row: i, col: 0, }, @core.Cell::new(Number(i.to_double()))).unwrap()
  }
  s.sheet().add_merge(rng("B2:B3")).unwrap()
  s
  .set(
    at("D1"),
    @core.Cell::new(Number(1.0), formula={
      text: "SEQUENCE(2)",
      kind: Spill(rng("D1:D2")),
    }),
  )
  .unwrap()
  s
  .set(
    at("E5"),
    @core.Cell::new(Number(1.0), formula={
      text: "{1;2}",
      kind: Array(rng("E5:E6")),
    }),
  )
  .unwrap()
  s
  .set(at("A6"), @core.Cell::new(Empty, formula=@core.Formula::normal("BAD")))
  .unwrap()
  book.add_sheet(s).unwrap() |> ignore
  let bad = (text : String, _h : String, _r : Int32, _c : Int32) => {
    if text == "BAD" {
      None
    } else {
      Some(text)
    }
  }
  let before = numbers(s.sheet())
  // (並べ替え, 断る理由の印)
  let cases : Array[(@core.RowOrder, String)] = [
    (order("Nope", "A1:A2", [2, 1]), "NoSheet"),
    (order("S", "A1:A2", [1, 1]), "OutOfBounds"),
    (order("S", "A2:B3", [3, 2]), "SplitsMerge"),
    (order("S", "B3:B4", [4, 3]), "SplitsMerge"),
    (order("S", "D2:D3", [3, 2]), "SplitsArray"),
    (order("S", "E4:E5", [5, 4]), "SplitsArray"),
    (order("S", "A5:A6", [6, 5]), "UnreadableFormula"),
  ]
  for c in cases {
    let got = match book.setup_writer().apply_row_order(c.0, bad) {
      Ok(_) => "Ok"
      Err(NoSheet(_)) => "NoSheet"
      Err(OutOfBounds(_)) => "OutOfBounds"
      Err(SplitsMerge(_)) => "SplitsMerge"
      Err(SplitsArray(_)) => "SplitsArray"
      Err(UnreadableFormula(_)) => "UnreadableFormula"
      Err(_) => "other"
    }
    assert_eq(got, c.1, msg="\{c.0.range.to_a1()}")
    assert_eq(numbers(s.sheet()), before)
  }
  assert_eq(book.range_moves(), 0)
}

///|
test "1 つのセルの配列数式とこぼれる式は、行と一緒に動く" {
  let book = @core.Workbook::new()
  let s = @core.SheetDraft::new("S")
  s
  .set(
    at("A1"),
    @core.Cell::new(Number(1.0), formula={
      text: "{1}",
      kind: Array(rng("A1")),
    }),
  )
  .unwrap()
  s
  .set(
    at("A2"),
    @core.Cell::new(Number(2.0), formula={ text: "2", kind: Spill(rng("A2")), }),
  )
  .unwrap()
  book.add_sheet(s).unwrap() |> ignore
  book
  .setup_writer()
  .apply_row_order(order("S", "A1:A2", [2, 1]), keep_formulas)
  .unwrap()
  |> ignore
  assert_eq(
    s.sheet().get(at("A1")).bind(c => c.formula).map(f => f.kind),
    Some(Spill(rng("A1"))),
  )
  assert_eq(
    s.sheet().get(at("A2")).bind(c => c.formula).map(f => f.kind),
    Some(Array(rng("A2"))),
  )
}

///|
test "置換と逆の置換を当てると、セルが元に戻る（乱数）" {
  let rand = @random.Rand::chacha8()
  for _ in 0..<50 {
    let book = @core.Workbook::new()
    let s = @core.SheetDraft::new("S")
    let height = rand.int(limit=8) + 1
    for i in 0..<height {
      for j in 0..<3 {
        if rand.int(limit=4) != 0 {
          s
          .set(
            { row: i, col: j, },
            @core.Cell::new(
              Number(rand.int(limit=100).to_double()),
              style=rand.int(limit=3),
            ),
          )
          .unwrap()
        }
      }
    }
    book.add_sheet(s).unwrap() |> ignore
    let rows = Array::makei(height, i => i)
    rand.shuffle(height, (i, j) => {
      let t = rows[i]
      rows[i] = rows[j]
      rows[j] = t
    })
    let o : @core.RowOrder = {
      sheet: "S",
      range: { start: { row: 0, col: 0, }, end: { row: height - 1, col: 1, }, },
      rows,
    }
    let before = numbers(s.sheet())
    book.setup_writer().apply_row_order(o, keep_formulas).unwrap() |> ignore
    book.setup_writer().apply_row_order(o.inverse(), keep_formulas).unwrap()
    |> ignore
    assert_eq(numbers(s.sheet()), before, msg="\{rows.length()}")
  }
}
