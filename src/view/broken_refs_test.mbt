///|
/// Sheet1 に表 Sales（B2:D6。見出し 2 行目、集計 6 行目、列 a b c）と Bare（F3:F4。見出しも集計も無い、列 x）。
/// cells は (セル, 式)。
fn broken_book(cells : Array[(String, String)]) -> @core.Workbook {
  let wb = @core.Workbook::new()
  let s = @core.SheetDraft::new("Sheet1")
  for c in cells {
    s.set(
      @core.CellRef::parse(c.0).unwrap(),
      @core.Cell::new(Number(0.0), formula=@core.Formula::normal(c.1)),
    )
    |> ignore
  }
  wb.add_sheet(s) |> ignore
  wb.add_sheet(@core.SheetDraft::new("Sheet2")) |> ignore
  let cols = (names : Array[String]) => {
    names.map(c => @core.TableColumn::{
      name: c,
      calculated: None,
      totals_formula: None,
    })
  }
  wb
  .add_table("Sheet1", {
    name: "Sales",
    range: @core.Range::parse("B2:D6").unwrap(),
    header_rows: 1,
    totals_rows: 1,
    columns: cols(["a", "b", "c"]),
    auto_filter: None,
  })
  .unwrap()
  wb
  .add_table("Sheet1", {
    name: "Bare",
    range: @core.Range::parse("F3:F4").unwrap(),
    header_rows: 0,
    totals_rows: 0,
    columns: cols(["x"]),
    auto_filter: None,
  })
  .unwrap()
  wb
}

///|
test "broken_refs は置き場所によらず指す先の無い構造化参照の式だけを出す" {
  // (式のセル, 式, 出る理由。None なら出ない)
  let cases : Array[(String, String, String?)] = [
    ("Z1", "SUM(Sales[a])", None),
    ("Z1", "SUM(sales[A])", None),
    ("Z1", "SUM(Sales[[#All],[a]:[c]])", None),
    ("Z1", "SUM(Nope[a])", Some("表 Nope が無い")),
    ("Z1", "SUM(Sales[zz])", Some("表 Sales に列 zz が無い")),
    ("Z1", "SUM(Sales[[a]:[zz]])", Some("表 Sales に列 zz が無い")),
    (
      "Z1",
      "Bare[#Headers]",
      Some("表 Bare に見出しの行が無いのに #Headers を指す"),
    ),
    (
      "Z1",
      "Bare[[#Totals],[x]]",
      Some("表 Bare に集計の行が無いのに #Totals を指す"),
    ),
    (
      "Z1",
      "SUM([a])",
      Some("表の名前を省いた構造化参照が、表の外にある"),
    ),
    ("D3", "[@a]*2", None),
    ("D3", "[@zz]*2", Some("表 Sales に列 zz が無い")),
    // データの行の外でも、知らない列は #REF! として出す（列を行より先に見る）
    ("Z1", "Sales[@zz]", Some("表 Sales に列 zz が無い")),
    // 表のデータの行の外の #This Row は #VALUE! で、置いた場所の問題なので出さない
    ("Z1", "Sales[@a]", None),
    // 2 つめの参照が指せなければ、それを出す
    ("Z1", "Sales[a]+Nope[a]", Some("表 Nope が無い")),
    // 読めない式と、構造化参照の無い式は出さない
    ("Z1", "SUM(A1:A3", None),
    ("Z1", "A1+1", None),
  ]
  for c in cases {
    let (at, f, want) = c
    let got = @view.broken_refs(broken_book([(at, f)]))
    let expect : Array[@view.BrokenRef] = match want {
      Some(reason) =>
        [
          {
            place: Cell("Sheet1", @core.CellRef::parse(at).unwrap()),
            formula: f,
            reason,
          },
        ]
      None => []
    }
    assert_eq(got, expect, msg=at + " " + f)
  }
}

///|
test "broken_refs は名前の定義も見て、セル、名前の順に出し、JSON に場所と式と理由を出す" {
  let wb = broken_book([("B9", "Sales[zz]"), ("A9", "Nope[a]")])
  for d in [("Good", "Sales[#All]"), ("Bad", "Gone[#All]"), ("Local", "[a]")] {
    wb
    .add_defined_name({
      name: d.0,
      local_sheet: None,
      formula: d.1,
      hidden: false,
    })
    .unwrap()
  }
  let got = @view.broken_refs_json(@view.broken_refs(wb))
  // 名前の定義の、表の名前を省いた形は、引くセルが無いので出さない
  assert_eq(got, [
    {
      "sheet": "Sheet1",
      "at": "A9",
      "formula": "Nope[a]",
      "reason": "表 Nope が無い",
    },
    {
      "sheet": "Sheet1",
      "at": "B9",
      "formula": "Sales[zz]",
      "reason": "表 Sales に列 zz が無い",
    },
    { "name": "Bad", "formula": "Gone[#All]", "reason": "表 Gone が無い" },
  ])
}

///|
test "broken_refs のセルは列より先に行の順に並ぶ" {
  let wb = broken_book([("A10", "Nope[a]"), ("B9", "Sales[zz]")])
  let got = @view.broken_refs(wb).map(b => {
    match b.place {
      Cell(_, at) => at.to_a1()
      Name(n) => n
    }
  })
  assert_eq(got, ["B9", "A10"])
}
