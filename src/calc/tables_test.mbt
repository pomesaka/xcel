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
    names.map(c => @core.TableColumn::{ name: c, calculated: None, })
  }
  book
  .add_table("Sheet1", {
    name: "Sales",
    range: @core.Range::parse("B2:D6").unwrap(),
    header_rows: 1,
    totals_rows: 1,
    columns: cols(["a", "b", "c"]),
  })
  .unwrap()
  book
  .add_table("Sheet2", {
    name: "Items",
    range: @core.Range::parse("A1:A3").unwrap(),
    header_rows: 1,
    totals_rows: 0,
    columns: cols(["q"]),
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
test "構造化参照で読む表をずらすか伸び縮みさせる行と列の編集は断り、ほかは通す" {
  // (式, 編集したシート, 編集, 断る表)
  let cases : Array[(String, String, @core.LineEdit, String?)] = [
    // 表の上と中の行の挿入と削除、表の左の列の挿入
    (
      "SUM(Sales[a])",
      "Sheet1",
      Insert(axis=Rows, at=0, count=1, across=Whole),
      Some("Sales"),
    ),
    (
      "SUM(Sales[a])",
      "Sheet1",
      Insert(axis=Rows, at=3, count=1, across=Whole),
      Some("Sales"),
    ),
    (
      "SUM(Sales[a])",
      "Sheet1",
      Delete(axis=Rows, at=3, count=1, across=Whole),
      Some("Sales"),
    ),
    (
      "SUM(Sales[a])",
      "Sheet1",
      Insert(axis=Cols, at=0, count=1, across=Whole),
      Some("Sales"),
    ),
    // 表の名前だけの式と、表の名前を省いた形
    (
      "SUM(Sales)",
      "Sheet1",
      Insert(axis=Rows, at=0, count=1, across=Whole),
      Some("Sales"),
    ),
    (
      "SUM(sales[a])",
      "Sheet1",
      Insert(axis=Rows, at=0, count=1, across=Whole),
      Some("Sales"),
    ),
    // 表の下と右の編集は表を動かさない
    (
      "SUM(Sales[a])",
      "Sheet1",
      Insert(axis=Rows, at=10, count=1, across=Whole),
      None,
    ),
    (
      "SUM(Sales[a])",
      "Sheet1",
      Insert(axis=Cols, at=10, count=1, across=Whole),
      None,
    ),
    // 読まれていない表は動かしてよい
    (
      "SUM(Sales[a])",
      "Sheet2",
      Insert(axis=Rows, at=0, count=1, across=Whole),
      None,
    ),
    ("B3+1", "Sheet1", Insert(axis=Rows, at=0, count=1, across=Whole), None),
  ]
  for c in cases {
    let (f, sheet, edit, want) = c
    let book = table_book([("Z30", F(f, n(0.0)))])
    let calc = @calc.Calc::new(book, today=0)
    calc.recalc_all() |> ignore
    let got = match calc.edit_lines(sheet, edit) {
      Err(ShiftsReadTable(t)) => Some(t)
      Err(_) => fail("想定しない誤り: " + f)
      Ok(_) => None
    }
    assert_eq(got, want, msg=f + " " + sheet)
  }
  // 表の名前を省いた形（表の中の式）も、その表を読む
  let book = table_book([("D3", F("[@a]*2", n(0.0)))])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  assert_true(
    calc.edit_lines("Sheet1", Insert(axis=Rows, at=0, count=1, across=Whole))
    is Err(ShiftsReadTable("Sales")),
  )
}
