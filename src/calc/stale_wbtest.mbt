///|
/// Calc に知らせずにブックへ書く（stale）テスト。Calc の書き込み口は calc パッケージの中からだけ見えるので、whitebox に置く。
/// FIXME: 組み立ての関数は helper_test.mbt の写し（blackbox の関数は whitebox から使えない）。3 か所目が要るときに、
/// テストの関数を置ける所（src/testbook など）へ寄せる。

///|
enum Spec {
  V(@core.Value)
  F(String, @core.Value)
}

///|
fn book_of(
  cells : Array[(String, Spec)],
  names~ : Array[(String, Int32?, String)] = [],
) -> @core.Workbook {
  let book = @core.Workbook::new()
  for s in ["Sheet1", "Sheet2"] {
    book.add_sheet(@core.SheetDraft::new(s)).unwrap() |> ignore
  }
  for c in cells {
    let k = key(c.0)
    let cell : @core.Cell = match c.1 {
      V(v) => @core.Cell::new(v)
      F(f, old) => @core.Cell::new(old, formula=@core.Formula::normal(f))
    }
    book.setup_writer().set(book.sheet(k.sheet).unwrap(), k.at, cell).unwrap()
  }
  for n in names {
    book
    .add_defined_name({
      name: n.0,
      local_sheet: n.1,
      formula: n.2,
      hidden: false,
    })
    .unwrap()
  }
  book
}

///|
fn key(s : String) -> CellKey {
  let (sheet, a1) = match s.split("!").map(p => p.to_owned()).collect() {
    [sh, a] => (sh, a)
    _ => ("Sheet1", s)
  }
  { sheet, at: @core.CellRef::parse(a1).unwrap(), }
}

///|
fn value(book : @core.Workbook, s : String) -> @core.Value {
  let k = key(s)
  match book.sheet(k.sheet).unwrap().get(k.at) {
    Some(c) => c.value
    None => Empty
  }
}

///|
fn n(x : Double) -> @core.Value {
  Number(x)
}

///|
fn set_value(calc : Calc, s : String, v : @core.Value) -> Report {
  let k = key(s)
  calc.set_cell(k.sheet, k.at, @core.Cell::new(v)).unwrap()
}

///|
fn set_formula(calc : Calc, s : String, f : String) -> Report {
  let k = key(s)
  calc
  .set_cell(
    k.sheet,
    k.at,
    @core.Cell::new(Empty, formula=@core.Formula::normal(f)),
  )
  .unwrap()
}

///|
/// 計算した後に、式のセルへ古い値（-1）を置き直す。計算されなければ -1 が残る。
/// Calc の書き込み口で直に書き、依存のグラフに知らせない（計算し直したかを値で見分けるため）。
fn stale(calc : Calc, at : String) -> Unit {
  let k = key(at)
  let sheet = calc.book.sheet(k.sheet).unwrap()
  let c = sheet.get(k.at).unwrap()
  calc.writer.set(sheet, k.at, c.with_value(n(-1.0))).unwrap()
}

///|
test "書いたセルが評価で決まった範囲の外なら、計算しない" {
  // (式, 書くセル)
  let cases : Array[(String, String)] = [
    ("SUM(OFFSET(A1,0,0,3,1))", "A4"),
    ("SUM(OFFSET(A1,0,0,3,1))", "Sheet2!A3"),
    // B1 が 0 なので OFFSET の枝を通らない
    ("IF(B1>0,SUM(OFFSET(A1,0,0,3,1)),0)", "A2"),
    ("IFERROR(OFFSET(A1,-1,0),0)", "A2"),
  ]
  for c in cases {
    let (f, at) = c
    let book = book_of([("B1", V(n(0.0))), ("Z1", F(f, Empty))])
    let calc = Calc::new(book, today=0)
    calc.recalc_all() |> ignore
    stale(calc, "Z1")
    let r = set_value(calc, at, n(5.0))
    assert_eq(r.changed, [], msg=f + " " + at)
    assert_eq(value(book, "Z1"), n(-1.0), msg=f + " " + at)
  }
}

///|
test "引数が変わると評価で決まった範囲を覚え直し、古い範囲を忘れる" {
  let book = book_of([
    ("B1", V(n(3.0))),
    ("C1", V(n(1.0))),
    ("Z1", F("SUM(OFFSET(A1,0,0,B1,1))", Empty)),
    ("Y1", F("IF(C1>0,SUM(OFFSET(A1,0,0,2,1)),0)", Empty)),
  ])
  let calc = Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  // 範囲が A1:A2 に縮むと、A3 を書いても Z1 は計算しない
  set_value(calc, "B1", n(2.0)) |> ignore
  stale(calc, "Z1")
  set_value(calc, "A3", n(5.0)) |> ignore
  assert_eq(value(book, "Z1"), n(-1.0))
  // 範囲が A1:A4 に広がると、A4 を書けば計算する
  set_value(calc, "B1", n(4.0)) |> ignore
  assert_eq(value(book, "Z1"), n(5.0))
  set_value(calc, "A4", n(1.0)) |> ignore
  assert_eq(value(book, "Z1"), n(6.0))
  // IF の枝が OFFSET を通らなくなると、範囲を忘れる。通るようになると覚え直す
  set_value(calc, "C1", n(0.0)) |> ignore
  stale(calc, "Y1")
  set_value(calc, "A2", n(1.0)) |> ignore
  assert_eq(value(book, "Y1"), n(-1.0))
  set_value(calc, "C1", n(1.0)) |> ignore
  assert_eq(value(book, "Y1"), n(1.0))
  set_value(calc, "A1", n(2.0)) |> ignore
  assert_eq(value(book, "Y1"), n(3.0))
  // 式を書き換えると、前の式の範囲を忘れる
  set_formula(calc, "Z1", "SUM(OFFSET(C1,0,0,3,1))") |> ignore
  stale(calc, "Z1")
  set_value(calc, "A2", n(7.0)) |> ignore
  assert_eq(value(book, "Z1"), n(-1.0))
}

///|
test "揮発性の関数を含む式は、どのセルを書いても下流まで計算する" {
  let book = book_of(
    [
      ("A2", V(n(1.0))),
      ("B1", F("OFFSET(A1,1,0)+TODAY()*0", Empty)),
      ("C1", F("B1+1", Empty)),
      ("D1", F("A2*1", n(-1.0))),
      ("E1", F("揮発", Empty)),
    ],
    names=[("揮発", None, "TODAY()")],
  )
  let calc = Calc::new(book, today=46000)
  calc.recalc_all() |> ignore
  let r = set_value(calc, "A2", n(7.0))
  assert_eq(value(book, "B1"), n(7.0))
  assert_eq(value(book, "C1"), n(8.0))
  assert_true(r.changed.contains(key("C1")))
  // 揮発性でない D1 に古い値を置き直し、無関係の Z9 を書く。D1 は計算されず古い値が残る
  calc.writer
  .set(
    book.sheet("Sheet1").unwrap(),
    key("D1").at,
    @core.Cell::new(n(-1.0), formula=@core.Formula::normal("A2*1")),
  )
  .unwrap()
  let r2 = set_value(calc, "Z9", n(1.0))
  assert_eq(r2.changed, [])
  assert_eq(value(book, "D1"), n(-1.0))
  assert_eq(value(book, "E1"), n(46000.0))
}

///|
test "OFFSET に揮発性の関数が混ざると、範囲の外を書いても計算する" {
  let book = book_of([
    ("A2", V(n(1.0))),
    ("B1", F("OFFSET(A1,1,0)+TODAY()*0", Empty)),
  ])
  let calc = Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  stale(calc, "B1")
  set_value(calc, "Z9", n(1.0)) |> ignore
  assert_eq(value(book, "B1"), n(1.0))
}

///|
test "まだ評価していない OFFSET の式は、どこを書いても計算し、その後は範囲に従う" {
  let book = book_of([
    ("A1", V(n(1.0))),
    ("Z1", F("SUM(OFFSET(A1,0,0,2,1))", n(-1.0))),
  ])
  let calc = Calc::new(book, today=0)
  set_value(calc, "Z9", n(1.0)) |> ignore
  assert_eq(value(book, "Z1"), n(1.0))
  stale(calc, "Z1")
  set_value(calc, "Z9", n(2.0)) |> ignore
  assert_eq(value(book, "Z1"), n(-1.0))
}

///|
test "NOW は Calc::new の now を返し、省くと today の 0 時。揮発性で、どのセルを書いても計算する" {
  let cases : Array[(String, Double?, Double)] = [
    ("now を渡す", Some(46000.5), 46000.5),
    ("now を省く", None, 46000.0),
  ]
  for c in cases {
    let book = book_of([("A1", F("NOW()", Empty)), ("B1", F("A1+1", Empty))])
    let calc = Calc::new(book, today=46000, now?=c.1)
    calc.recalc_all() |> ignore
    assert_eq(value(book, "A1"), n(c.2), msg=c.0)
    // 古い値に置き直し、無関係のセルを書くと計算し直す
    calc.writer
    .set(
      book.sheet("Sheet1").unwrap(),
      key("A1").at,
      @core.Cell::new(n(0.0), formula=@core.Formula::normal("NOW()")),
    )
    .unwrap()
    let r = set_value(calc, "Z9", n(1.0))
    assert_true(r.changed.contains(key("A1")), msg=c.0)
    assert_eq(value(book, "B1"), n(c.2 + 1.0), msg=c.0)
  }
}

///|
/// サーバー（State）も CLI も Calc::new でブックを持つ。その後の書き込みは Calc の口だけを通す。
test "panic Calc::new はセルの書き込み口を取り、その前に取った組み立ての書き込み口は書けなくなる" {
  let book = book_of([("A1", V(n(1.0)))])
  let sheet = book.sheet("Sheet1").unwrap()
  let setup = book.setup_writer()
  Calc::new(book, today=0) |> ignore
  setup.set(sheet, key("A1").at, @core.Cell::new(n(2.0))) |> ignore
}
