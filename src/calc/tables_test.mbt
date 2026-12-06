///|
/// Sales は Sheet1!B2:D6（見出し 2 行目、データ 3〜5 行目、集計 6 行目、列 a b c）、Items は Sheet2!A1:A3（列 q、集計なし）。
fn table_book(cells : Array[(String, Spec)]) -> @core.Workbook {
  let book = book_of(
    [
      ("B3", V(n(1.0))),
      ("B4", V(n(2.0))),
      ("B5", V(n(4.0))),
      ("Sheet2!A2", V(n(10.0))),
      ("Sheet2!A3", V(n(20.0))),
      ..cells,
    ],
  )
  let cols = (names : Array[String]) => {
    names.map(c => @core.TableColumn::{
      name: c,
      calculated: None,
      totals_formula: None,
    })
  }
  book
  .add_table("Sheet1", {
    name: "Sales",
    range: @core.Range::parse("B2:D6").unwrap(),
    header_rows: 1,
    totals_rows: 1,
    columns: cols(["a", "b", "c"]),
    auto_filter: None,
  })
  .unwrap()
  book
  .add_table("Sheet2", {
    name: "Items",
    range: @core.Range::parse("A1:A3").unwrap(),
    header_rows: 1,
    totals_rows: 0,
    columns: cols(["q"]),
    auto_filter: None,
  })
  .unwrap()
  book
}

///|
test "構造化参照の式を計算し、表のデータのセルを書けば計算し直し、集計の行と表の外では計算し直さない" {
  let book = table_book([("Z1", F("SUM(Sales[a])", n(0.0)))])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  assert_eq(value(book, "Z1"), n(7.0))
  assert_eq(calc.computed("Sheet1", key("Z1").at), true)
  let r = set_value(calc, "B4", n(5.0))
  assert_eq(value(book, "Z1"), n(10.0))
  assert_eq(r.changed, keys(["Z1"]))
  let r = set_value(calc, "B6", n(100.0))
  assert_eq(r.changed, [])
  let r = set_value(calc, "B8", n(100.0))
  assert_eq(r.changed, [])
}

///|
test "表の名前を省いた構造化参照は式のセルの表を引き、表の外では #REF!" {
  let book = table_book([
    ("B6", F("SUBTOTAL(109,[a])", n(0.0))),
    ("D3", F("[@a]*2", n(0.0))),
    ("Z1", F("SUM([a])", n(0.0))),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  assert_eq(value(book, "B6"), n(7.0))
  assert_eq(value(book, "D3"), n(2.0))
  assert_eq(value(book, "Z1"), Error(Ref))
  let r = set_value(calc, "B3", n(3.0))
  assert_eq(value(book, "B6"), n(9.0))
  assert_eq(value(book, "D3"), n(6.0))
  // 計算する順は依存の順なので、組で比べる
  let changed = r.changed.copy()
  changed.sort_by((x, y) => compare((x.at.row, x.at.col), (y.at.row, y.at.col)))
  assert_eq(changed, keys(["D3", "B6"]))
}

///|
test "表の名前だけは、定義された名前が無ければ表のデータ。LET の名前が先" {
  let book = table_book([
    ("Z1", F("ROWS(Sales)", n(0.0))),
    ("Z2", F("SUM(sales)", n(0.0))),
    ("Z3", F("LET(Sales,1,Sales)", n(0.0))),
    ("Z4", F("SUM(Items[q])", n(0.0))),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  assert_eq(value(book, "Z1"), n(3.0))
  assert_eq(value(book, "Z2"), n(7.0))
  assert_eq(value(book, "Z3"), n(1.0))
  assert_eq(value(book, "Z4"), n(30.0))
  let r = set_value(calc, "B3", n(2.0))
  assert_eq(value(book, "Z2"), n(8.0))
  assert_eq(r.changed, keys(["Z2"]))
  // 別のシートの表
  let r = set_value(calc, "Sheet2!A2", n(11.0))
  assert_eq(value(book, "Z4"), n(31.0))
  assert_eq(r.changed, keys(["Z4"]))
}

///|
test "行の編集は構造化参照の式を書き換えずに通し、計算し続ける" {
  let book = table_book([
    ("B20", V(n(100.0))),
    ("Z1", F("SUM(Sales[a])+B20", n(0.0))),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  calc
  .edit_lines("Sheet1", Insert(axis=Rows, at=10, count=1, across=Whole))
  .unwrap()
  |> ignore
  let f = book.sheet("Sheet1").unwrap().get(key("Z1").at).unwrap().formula
  assert_eq(f.map(x => x.text), Some("SUM(Sales[a])+B21"))
  assert_eq(value(book, "Z1"), n(107.0))
  assert_eq(calc.computed("Sheet1", key("Z1").at), true)
  let r = set_value(calc, "B21", n(200.0))
  assert_eq(value(book, "Z1"), n(207.0))
  assert_eq(r.changed, keys(["Z1"]))
}

///|
test "行と列の編集で表がずれ、伸び縮みしても、構造化参照は表の今の範囲を読む" {
  // (式, 編集, 編集の後の式のセル, 期待)
  let cases : Array[(String, @core.LineEdit, String, @core.Value)] = [
    // 表の上に行を足す: 表は 1 行下へずれる
    (
      "SUM(Sales[a])",
      Insert(axis=Rows, at=0, count=1, across=Whole),
      "Z31",
      n(7.0),
    ),
    // 表のデータの中に行を足す: 表が伸び、足した行も数える（空なので和は同じ、行の数は 4）
    (
      "ROWS(Sales[a])",
      Insert(axis=Rows, at=3, count=1, across=Whole),
      "Z31",
      n(4.0),
    ),
    // 表のデータの行を消す: 4 行目（値 2）が抜ける
    (
      "SUM(Sales[a])",
      Delete(axis=Rows, at=3, count=1, across=Whole),
      "Z29",
      n(5.0),
    ),
    // 表の左に列を足す: 表は 1 列右へずれる
    (
      "SUM(Sales[a])",
      Insert(axis=Cols, at=0, count=1, across=Whole),
      "AA30",
      n(7.0),
    ),
    // 表の名前だけ
    (
      "SUM(Sales)",
      Insert(axis=Rows, at=0, count=1, across=Whole),
      "Z31",
      n(7.0),
    ),
  ]
  for c in cases {
    let (f, edit, at, want) = c
    let book = table_book([("Z30", F(f, n(0.0)))])
    let calc = @calc.Calc::new(book, today=0)
    calc.recalc_all() |> ignore
    calc.edit_lines("Sheet1", edit).unwrap() |> ignore
    assert_eq(value(book, at), want, msg=f + " " + at)
  }
}

///|
test "表をずらした後に書いた構造化参照も、表の今の範囲を読み、表の値を書けば計算し直す" {
  let book = table_book([])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  // 構造化参照の式が無い間に、表を 1 行下、1 列右へずらす（Sales は C3:E7、データは C4:C6）
  calc
  .edit_lines("Sheet1", Insert(axis=Rows, at=0, count=1, across=Whole))
  .unwrap()
  |> ignore
  calc
  .edit_lines("Sheet1", Insert(axis=Cols, at=0, count=1, across=Whole))
  .unwrap()
  |> ignore
  set_formula(calc, "Z1", "SUM(Sales[a])") |> ignore
  set_formula(calc, "Z5", "Sales[@a]") |> ignore
  assert_eq(value(book, "Z1"), n(7.0))
  assert_eq(value(book, "Z5"), n(2.0))
  let r = set_value(calc, "C5", n(10.0))
  assert_eq(value(book, "Z1"), n(15.0))
  assert_eq(value(book, "Z5"), n(10.0))
  assert_eq(r.changed.length(), 2)
}

///|
fn formula_text(book : @core.Workbook, a1 : String) -> String? {
  let k = key(a1)
  book.sheet(k.sheet).unwrap().get(k.at).bind(c => c.formula).map(f => f.text)
}

///|
test "表の見出しを書き換えると列の名前が変わり、名指す式の綴りを直して計算し続ける" {
  let book = table_book([
    ("Z1", F("SUM(Sales[a])", n(0.0))),
    ("D3", F("[@a]*2", n(0.0))),
    ("Z2", F("SUM([a])", n(0.0))),
    ("Sheet2!B1", F("SUM(Sales[[a]:[b]])", n(0.0))),
  ])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  let r = calc
    .set_cell("Sheet1", key("B2").at, @core.Cell::new(Text("Qty")))
    .unwrap()
  assert_eq(r.changed, [])
  assert_eq(formula_text(book, "Z1"), Some("SUM(Sales[Qty])"))
  assert_eq(formula_text(book, "D3"), Some("[[#This Row],[Qty]]*2"))
  // 表の外の、名前を省いた参照は表を指さないので変えない
  assert_eq(formula_text(book, "Z2"), Some("SUM([a])"))
  assert_eq(formula_text(book, "Sheet2!B1"), Some("SUM(Sales[[Qty]:[b]])"))
  assert_eq(
    book.sheet("Sheet1").unwrap().tables()[0].columns.map(c => c.name),
    ["Qty", "b", "c"],
  )
  // 読み直した式で計算し続ける
  set_value(calc, "B3", n(11.0)) |> ignore
  assert_eq(value(book, "Z1"), n(17.0))
  assert_eq(value(book, "D3"), n(22.0))
}

///|
test "表の見出しの書き換えで直せない式があれば、断って見出しも表も式も変えない" {
  let book = table_book([("Z1", F("SUM(Sales[a])", n(0.0)))])
  // 名前を省いた参照は、定義された名前ではどの表を指すか決められない
  book
  .add_defined_name({
    name: "N",
    local_sheet: None,
    formula: "SUM([a])",
    hidden: false,
  })
  .unwrap()
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  let header = value(book, "B2")
  let got = calc.set_cell("Sheet1", key("B2").at, @core.Cell::new(Text("Qty")))
  assert_true(got is Err(Model(InvalidTable("Sales", _))))
  assert_eq(value(book, "B2"), header)
  assert_eq(formula_text(book, "Z1"), Some("SUM(Sales[a])"))
  assert_eq(book.sheet("Sheet1").unwrap().tables()[0].columns[0].name, "a")
}

///|
test "表の列を消す編集は、消える列を名指す式があれば断ってブックを変えず、無ければ通す" {
  // (説明, 式のセル, 式, 断るか)。消すのは表 Sales の列 b（C 列）
  let cases : Array[(String, String, String, Bool)] = [
    ("表の名前の付いた参照", "Z1", "SUM(Sales[b])", true),
    ("列の範囲の端", "Z1", "SUM(Sales[[a]:[b]])", true),
    ("表の中の、名前を省いた参照", "D3", "[@b]*2", true),
    ("ほかのシート", "Sheet2!B1", "SUM(Sales[b])", true),
    ("ほかの列", "Z1", "SUM(Sales[c])", false),
    ("列の範囲の間の列", "Z1", "SUM(Sales[[a]:[c]])", false),
    ("表の外の、名前を省いた参照", "Z1", "SUM([b])", false),
  ]
  for c in cases {
    let (why, at, f, refused) = c
    let book = table_book([(at, F(f, n(0.0)))])
    let calc = @calc.Calc::new(book, today=0)
    calc.recalc_all() |> ignore
    let got = calc.edit_lines(
      "Sheet1",
      Delete(axis=Cols, at=2, count=1, across=Whole),
    )
    if refused {
      assert_true(got is Err(Model(InvalidTable("Sales", _))), msg=why)
      assert_eq(
        book.sheet("Sheet1").unwrap().tables()[0].columns.length(),
        3,
        msg=why,
      )
      assert_eq(formula_text(book, at), Some(f), msg=why)
    } else {
      assert_true(got is Ok(_), msg=why)
      assert_eq(
        book.sheet("Sheet1").unwrap().tables()[0].columns.map(x => x.name),
        ["a", "c"],
        msg=why,
      )
    }
  }
}
