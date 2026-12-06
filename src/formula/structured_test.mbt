///|
/// テスト用の表。Sales は Sheet1!B2:D6（見出し 2 行目、データ 3〜5 行目、集計 6 行目、列 a b c）、
/// Bare は Sheet1!F3:F4（見出しも集計も無い、列 x）、Items は Sheet2!A1:E3（データは 2 行目だけ。列の名前に逃がす文字と空白）。
fn test_tables() -> Array[@core.SheetTable] {
  let table = (
    name : String,
    a1 : String,
    header : Int32,
    totals : Int32,
    cols : Array[String],
  ) => @core.SheetTable::{
    sheet: if name == "Items" {
      "Sheet2"
    } else {
      "Sheet1"
    },
    table: {
      name,
      range: @core.Range::parse(a1).unwrap(),
      header_rows: header,
      totals_rows: totals,
      columns: cols.map(c => @core.TableColumn::{
        name: c,
        calculated: None,
        totals_formula: None,
      }),
      auto_filter: None,
    },
  }
  [
    table("Sales", "B2:D6", 1, 1, ["a", "b", "c"]),
    table("Bare", "F3:F4", 0, 0, ["x"]),
    table("Items", "A1:E3", 1, 1, ["a[1]", "Unit Price", "#n", "it's", "@x"]),
  ]
}

///|
fn sref(
  table : String?,
  items : @formula.TableItems,
  cols : (String, String)?,
) -> @formula.Expr {
  Structured({ table, items, cols, })
}

///|
test "構造化参照を読む" {
  let sales = Some("Sales")
  let cases : Array[(String, @formula.Expr)] = [
    ("Sales[a]", sref(sales, Data, Some(("a", "a")))),
    ("Sales[[a]]", sref(sales, Data, Some(("a", "a")))),
    ("Sales[]", sref(sales, Data, None)),
    ("Sales[#Data]", sref(sales, Data, None)),
    ("Sales[#All]", sref(sales, All, None)),
    ("Sales[#Headers]", sref(sales, Headers, None)),
    ("Sales[#Totals]", sref(sales, Totals, None)),
    ("Sales[#This Row]", sref(sales, ThisRow, None)),
    ("Sales[[#Headers],[#Data]]", sref(sales, HeadersData, None)),
    ("Sales[[#Data],[#Totals]]", sref(sales, DataTotals, None)),
    ("Sales[[#Totals],[b]]", sref(sales, Totals, Some(("b", "b")))),
    ("Sales[[a]:[b]]", sref(sales, Data, Some(("a", "b")))),
    ("Sales[[b]:[a]]", sref(sales, Data, Some(("b", "a")))),
    ("Sales[[#Data],[a]:[b]]", sref(sales, Data, Some(("a", "b")))),
    (
      "Sales[[#Headers],[#Data],[a]:[b]]",
      sref(sales, HeadersData, Some(("a", "b"))),
    ),
    ("[a]", sref(None, Data, Some(("a", "a")))),
    ("[[#This Row],[a]]", sref(None, ThisRow, Some(("a", "a")))),
    // 画面の `@` の綴りは #This Row の組
    ("Sales[@a]", sref(sales, ThisRow, Some(("a", "a")))),
    ("[@a]", sref(None, ThisRow, Some(("a", "a")))),
    // セルの番地に読める綴りの表の名前も、後ろに `[` があれば表の名前
    ("T1[q]", sref(Some("T1"), Data, Some(("q", "q")))),
    ("SUM(T1[q])", Call("SUM", [sref(Some("T1"), Data, Some(("q", "q")))])),
    ("Sales[@[a]:[b]]", sref(sales, ThisRow, Some(("a", "b")))),
    ("Sales[@]", sref(sales, ThisRow, None)),
    ("[@[Unit Price]]", sref(None, ThisRow, Some(("Unit Price", "Unit Price")))),
    // 逃がす文字、列の名前の中の空白、括弧とコンマの前後の空白、大文字小文字
    ("Items[a'[1']]", sref(Some("Items"), Data, Some(("a[1]", "a[1]")))),
    ("Items['#n]", sref(Some("Items"), Data, Some(("#n", "#n")))),
    ("Items[it''s]", sref(Some("Items"), Data, Some(("it's", "it's")))),
    ("Items['@x]", sref(Some("Items"), Data, Some(("@x", "@x")))),
    (
      "Items[Unit Price]",
      sref(Some("Items"), Data, Some(("Unit Price", "Unit Price"))),
    ),
    ("Sales[[#This Row], [a]]", sref(sales, ThisRow, Some(("a", "a")))),
    ("Sales[ [a] ]", sref(sales, Data, Some(("a", "a")))),
    ("Sales[#all]", sref(sales, All, None)),
    ("Sales[[#this row],[a]]", sref(sales, ThisRow, Some(("a", "a")))),
    ("sales[a]", sref(Some("sales"), Data, Some(("a", "a")))),
    // 表の名前だけは、構文では定義された名前と同じ
    ("Sales", Name("Sales")),
    // LAMBDA の計算の式（最後の引数）の `[y]` は構造化参照、引数の位置の `[y]` は省ける引数
    (
      "LAMBDA(x,[y])",
      Call("LAMBDA", [Name("x"), sref(None, Data, Some(("y", "y")))]),
    ),
    (
      "SUM(Sales[a],1)",
      Call("SUM", [sref(sales, Data, Some(("a", "a"))), Number(1.0)]),
    ),
  ]
  for c in cases {
    assert_eq(@formula.parse(c.0), c.1, msg=c.0)
  }
}

///|
test "許されない構造化参照を断る" {
  let cases = [
    "Sales[a:b]", "Sales[[#This Row],[#Data]]", "Sales[[#Headers],[#This Row]]",
    "Sales[[#All],[#Data]]", "Sales[[#Headers],[#Totals]]", "Sales[[#Data],[#Headers]]",
    "Sales[[a],[b]]", "Sales[[a]:[b]:[c]]", "Sales[#Foo]", "Sales[a", "Sales[[a]",
    "Sales[a]]", "Sales[[a],[#Data]]", "Sales[a,b]",
  ]
  for src in cases {
    let ok = try {
      @formula.parse(src) |> ignore
      true
    } catch {
      _ => false
    }
    if ok {
      fail("読めてしまった: \{src}")
    }
  }
}

///|
test "構造化参照をファイルの綴りで書く" {
  let cases = [
    ("Sales[@a]", "Sales[[#This Row],[a]]"),
    ("Sales[@]", "Sales[#This Row]"),
    ("[@a]", "[[#This Row],[a]]"),
    ("Sales[@[a]:[b]]", "Sales[[#This Row],[a]:[b]]"),
    ("Sales[[#This Row], [a]]", "Sales[[#This Row],[a]]"),
    ("Sales[#all]", "Sales[#All]"),
    ("Sales[a'[1']]", "Sales[a'[1']]"),
    ("Sales[[b]:[a]]", "Sales[[b]:[a]]"),
    ("Sales[[a]]", "Sales[a]"),
    // `Sales[a]` の形で書けない名前は `Sales[[a]]` の形で書く
    ("Sales[[a:b]]", "Sales[[a:b]]"),
    ("Sales[[ a]]", "Sales[[ a]]"),
    ("Sales[#Data]", "Sales[]"),
    ("Sales[[#Headers],[#Data],[a]]", "Sales[[#Headers],[#Data],[a]]"),
    ("SUM(Sales[a])+[@b]", "SUM(Sales[a])+[[#This Row],[b]]"),
  ]
  for c in cases {
    assert_eq(@formula.parse(c.0).to_formula(), c.1, msg=c.0)
  }
}

///|
test "構造化参照は、書いて読むと同じ式に戻る" {
  let names = [
    "a", "Unit Price", "x'y", "[1]", "#n", "@z", "b]", "a:b", "a,b", " a", "a ",
  ]
  let items : Array[@formula.TableItems] = [
    Data,
    All,
    Headers,
    Totals,
    ThisRow,
    HeadersData,
    DataTotals,
  ]
  let tables : Array[String?] = [Some("Sales"), Some("T1"), None]
  for t in tables {
    for it in items {
      let colss : Array[(String, String)?] = [None]
      for i, a in names {
        colss.push(Some((a, a)))
        colss.push(Some((a, names[(i + 1) % names.length()])))
      }
      for cols in colss {
        let e = sref(t, it, cols)
        let back = @formula.parse(e.to_formula())
        assert_eq(back, e, msg=e.to_formula())
      }
    }
  }
}

///|
test "structured_refs は名指す（表, 列）を出た順に、同じ組を 1 つにまとめて返す" {
  let cases : Array[(String, Array[(String?, String)])] = [
    ("Sales[a]", [(Some("Sales"), "a")]),
    ("Sales[[a]:[c]]", [(Some("Sales"), "a"), (Some("Sales"), "c")]),
    ("[@b]", [(None, "b")]),
    ("Sales[#All]", []),
    ("Sales[a]+Sales[a]", [(Some("Sales"), "a")]),
    (
      "SUM(Sales[a],Items[Unit Price])",
      [(Some("Sales"), "a"), (Some("Items"), "Unit Price")],
    ),
    ("Sales", []),
  ]
  for c in cases {
    assert_eq(@formula.parse(c.0).structured_refs(), c.1, msg=c.0)
  }
}

///|
/// 式を at のセルで評価した参照か値。参照は (シート, A1 の範囲) で比べる。
fn eval_ref(
  f : String,
  at : String,
) -> Result[(String, String), @core.Value] raise {
  let got : Array[(String, @core.Range)] = []
  let env = {
    ..env_of([], at~, tables=test_tables()),
    dynamic_ref: (s, r) => got.push((s, r)),
  }
  match @formula.evaluate(@formula.parse(f), env) {
    Ref(s, r) => {
      // 評価で決まる範囲として知らせる
      assert_eq(got, [(s, r)], msg=f)
      Ok((s, r.to_a1()))
    }
    Scalar(v) => Err(v)
    _ => fail("参照でも値でもない: " + f)
  }
}

///|
test "構造化参照は表の行と列の範囲を返す" {
  let s1 = (a1 : String) => Ok(("Sheet1", a1))
  let cases : Array[(String, String, Result[(String, String), @core.Value])] = [
    // 行の選び方
    ("Sales[]", "Z100", s1("B3:D5")),
    ("Sales[#All]", "Z100", s1("B2:D6")),
    ("Sales[#Headers]", "Z100", s1("B2:D2")),
    ("Sales[#Totals]", "Z100", s1("B6:D6")),
    ("Sales[[#Headers],[#Data]]", "Z100", s1("B2:D5")),
    ("Sales[[#Data],[#Totals]]", "Z100", s1("B3:D6")),
    ("Sales[[#Totals],[b]]", "Z100", s1("C6")),
    // 列の選び方。左右の逆、大文字小文字
    ("Sales[a]", "Z100", s1("B3:B5")),
    ("Sales[[a]:[b]]", "Z100", s1("B3:C5")),
    ("Sales[[c]:[a]]", "Z100", s1("B3:D5")),
    ("Sales[[#Headers],[#Data],[b]:[c]]", "Z100", s1("C2:D5")),
    ("sales[A]", "Z100", s1("B3:B5")),
    ("Items[a'[1']]", "Z100", Ok(("Sheet2", "A2"))),
    ("Items[[#Totals],['#n]]", "Z100", Ok(("Sheet2", "C3"))),
    // #This Row は式のセルの行。データの行の外は #VALUE!
    ("Sales[@b]", "Z3", s1("C3")),
    ("Sales[@b]", "Z5", s1("C5")),
    ("Sales[@]", "Z4", s1("B4:D4")),
    ("Sales[@b]", "Z2", Err(Error(Value))),
    ("Sales[@b]", "Z6", Err(Error(Value))),
    ("Sales[@b]", "Z7", Err(Error(Value))),
    ("Sales[@b]", "Z1", Err(Error(Value))),
    // 表の名前を省いた形は式のセルを含む表。表の外は #REF!
    ("[a]", "C4", s1("B3:B5")),
    ("[@a]", "C4", s1("B4")),
    ("[a]", "D6", s1("B3:B5")),
    ("[a]", "Z4", Err(Error(Ref))),
    ("[@a]", "Z4", Err(Error(Ref))),
    // 見出しと集計の無い表
    ("Bare[#Headers]", "Z100", Err(Error(Ref))),
    ("Bare[#Totals]", "Z100", Err(Error(Ref))),
    ("Bare[[#Data],[#Totals]]", "Z100", s1("F3:F4")),
    ("Bare[[#Headers],[#Data]]", "Z100", s1("F3:F4")),
    ("Bare[#All]", "Z100", s1("F3:F4")),
    // 知らない表と列
    ("Nope[a]", "Z100", Err(Error(Ref))),
    ("Sales[zz]", "Z100", Err(Error(Ref))),
    // データの行の外の知らない列は、#This Row の外（#VALUE!）より先に知らない列（#REF!）で決まる。Excel では未確認
    ("Sales[@zz]", "Z1", Err(Error(Ref))),
    ("Sales[[a]:[zz]]", "Z100", Err(Error(Ref))),
  ]
  for c in cases {
    assert_eq(eval_ref(c.0, c.1), c.2, msg="\{c.0} @ \{c.1}")
  }
}

///|
test "構造化参照を 1 つの値として使うと暗黙の交差、集計の関数は範囲として読む" {
  let cells = [("B3", n(1.0)), ("B4", n(2.0)), ("B5", n(4.0)), ("B6", n(100.0))]
  let at = (cell : String) => env_of(cells, at=cell, tables=test_tables())
  check_table([("Sales[a]", n(2.0)), ("Sales[a]*10", n(20.0))], at("Z4"))
  check_table([("Sales[a]", err(Value))], at("Z7"))
  check_table(
    [
      ("SUM(Sales[a])", n(7.0)),
      ("SUM(Sales[#Totals])", n(100.0)),
      ("ROWS(Sales[#All])", n(5.0)),
      // 引数の位置の `[y]` でない、LAMBDA の計算の式の構造化参照
      ("LAMBDA(x,[a])(1)", err(Ref)),
    ],
    at("Z100"),
  )
}
