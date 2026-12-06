///|
/// 外部のブック `[1]`（シート Data と、控えを取れなかった Gone）を持つブック。
fn external_book(cells : Array[(String, Spec)]) -> @core.Workbook {
  let book = book_of(cells)
  let at = (a1 : String) => @core.CellRef::parse(a1).unwrap()
  book.add_external(
    Some({
      sheets: ["Data", "Gone"],
      names: [
        { name: "Rate", sheet: None, refers_to: "'Data'!$B$2", },
        { name: "Col", sheet: Some(0), refers_to: "Data!$A$1:$A$3", },
        { name: "Blank", sheet: None, refers_to: "", },
      ],
      cells: [
        {
          values: Map([
            (at("A1"), Number(1.0)),
            (at("A2"), Number(2.0)),
            (at("A3"), Number(4.0)),
            (at("B2"), Number(0.5)),
            (at("C1"), Text("abc")),
          ]),
          refresh_error: false,
        },
        { values: Map([(at("A1"), Number(9.0))]), refresh_error: true, },
      ],
    }),
  )
  book
}

///|
test "外部の参照は、外部のブックの控えの値を読む" {
  // (式, 期待)
  let cases : Array[(String, @core.Value)] = [
    ("[1]Data!A2*10", n(20.0)),
    ("SUM([1]Data!A1:A3)", n(7.0)),
    // 列全体は控えのある所まで
    ("SUM([1]Data!A:A)", n(7.0)),
    ("ISBLANK([1]Data!Z9)", @core.Value::Bool(true)),
    ("[1]!Rate", n(0.5)),
    ("SUM([1]Data!Col)", n(7.0)),
    ("ROWS([1]Data!A1:A3)", n(3.0)),
    // 列全体でない範囲は、控えの端の先も切らない
    ("ROWS([1]Data!A1:A10)", n(10.0)),
    ("COLUMNS([1]Data!A1:D1)", n(4.0)),
    ("COUNTA([1]Data!A1:A10)", n(3.0)),
    // 範囲の中の文字は SUM が飛ばす
    ("SUM([1]Data!A1:C1,1)", n(2.0)),
    ("COUNTA([1]Data!Z9)", n(0.0)),
    ("[1]Data!C1&\"x\"", @core.Value::Text("abcx")),
    // 範囲を取る関数は、閉じたブックの参照で #VALUE!（Microsoft の文書「SUMIF, COUNTIF, COUNTBLANK functions
    // return #VALUE! error」）。xcel は外部の範囲を配列で渡すので、配列を断る関数は同じに #VALUE! になる
    ("COUNTBLANK([1]Data!A1:A10)", @core.Value::Error(Value)),
    // 式の無い名前と無い名前は #NAME?
    ("[1]!Blank", @core.Value::Error(Name)),
    ("[1]!Nope", @core.Value::Error(Name)),
    // 読めなかったシートは、控えのあるセルは控えの値、無いセルは #REF!
    ("[1]Gone!A1", n(9.0)),
    ("[1]Gone!A2", @core.Value::Error(Ref)),
    ("IFERROR([1]Gone!A2,0)", n(0.0)),
    ("SUM(1,IFERROR([1]Gone!A2,0))", n(1.0)),
    // 無いシートと無い外部のブックは #REF!
    ("[1]Nope!A1", @core.Value::Error(Ref)),
    ("[2]Data!A1", @core.Value::Error(Ref)),
  ]
  for c in cases {
    let book = external_book([("Z1", F(c.0, Empty))])
    @calc.Calc::new(book, today=0).recalc_all() |> ignore
    assert_eq(value(book, "Z1"), c.1, msg=c.0)
  }
}

///|
test "外部のブックの関数（アドイン）を呼ぶ式は計算せず、保存された値を残す" {
  let book = external_book([("Z1", F("[1]!ADDIN(\"x\")", n(3.0)))])
  let report = @calc.Calc::new(book, today=0).recalc_all()
  assert_eq(value(book, "Z1"), n(3.0))
  assert_eq(report.skipped.length(), 1)
}

///|
test "外部の参照は、行の挿入で動かない" {
  let book = external_book([("B2", F("[1]Data!A1+[1]Data!$A$1", Empty))])
  let calc = @calc.Calc::new(book, today=0)
  calc.recalc_all() |> ignore
  calc.edit_lines("Sheet1", Insert(axis=Rows, at=0, count=1, across=Whole))
  |> ignore
  let f = book.sheet("Sheet1").unwrap().get(@core.CellRef::parse("B3").unwrap())
  assert_eq(
    f.bind(c => c.formula).map(x => x.text),
    Some("[1]Data!A1+[1]Data!$A$1"),
  )
}
