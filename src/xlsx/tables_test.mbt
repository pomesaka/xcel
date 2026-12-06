///|
let table_ns : String = "xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\""

///|
test "表の部品を core の Table に読む" {
  let cases : Array[(String, String, @core.Table)] = [
    (
      "見出し 1 行、計算列、_xHHHH_ の列の名前、displayName を名前にする",
      "<table \{table_ns} id=\"1\" name=\"Obj\" displayName=\"Sales\" ref=\"A2:B5\"><tableColumns count=\"2\">" +
      "<tableColumn id=\"1\" name=\"a_x000a_b\"/>" +
      "<tableColumn id=\"2\" name=\"b\"><calculatedColumnFormula>Sales[[#This Row],[a_x000a_b]]*2</calculatedColumnFormula></tableColumn>" +
      "</tableColumns></table>",
      {
        name: "Sales",
        range: @core.Range::parse("A2:B5").unwrap(),
        header_rows: 1,
        totals_rows: 0,
        columns: [
          { name: "a\nb", calculated: None, totals_formula: None, },
          {
            name: "b",
            calculated: Some("Sales[[#This Row],[a_x000a_b]]*2"),
            totals_formula: None,
          },
        ],
      },
    ),
    (
      "見出し無し、集計の行あり、displayName が無ければ name",
      "<table \{table_ns} id=\"1\" name=\"T9\" ref=\"A2:B5\" headerRowCount=\"0\" totalsRowCount=\"1\"><tableColumns count=\"2\">" +
      "<tableColumn id=\"1\" name=\"a\"/><tableColumn id=\"2\" name=\"b\"/></tableColumns></table>",
      {
        name: "T9",
        range: @core.Range::parse("A2:B5").unwrap(),
        header_rows: 0,
        totals_rows: 1,
        columns: [
          { name: "a", calculated: None, totals_formula: None, },
          { name: "b", calculated: None, totals_formula: None, },
        ],
      },
    ),
  ]
  for c in cases {
    let (what, xml, want) = c
    let book = @xlsx.Book::open(@testbook.build(placed_parts(table=xml)))
    assert_eq(book.workbook.sheet("S").unwrap().tables(), [want], msg=what)
  }
}

///|
test "読めない表の部品はモデルに入れず、開いて warnings に出す" {
  let cases : Array[(String, String)] = [
    (
      "列の数が範囲の幅と違う",
      "<table \{table_ns} id=\"1\" displayName=\"T1\" ref=\"A2:B5\"><tableColumns count=\"1\"><tableColumn id=\"1\" name=\"a\"/></tableColumns></table>",
    ),
    (
      "名前が無い",
      "<table \{table_ns} id=\"1\" ref=\"A2:B5\"><tableColumns count=\"2\"><tableColumn id=\"1\" name=\"a\"/><tableColumn id=\"2\" name=\"b\"/></tableColumns></table>",
    ),
    (
      "ref が無い",
      "<table \{table_ns} id=\"1\" displayName=\"T1\"><tableColumns count=\"2\"><tableColumn id=\"1\" name=\"a\"/><tableColumn id=\"2\" name=\"b\"/></tableColumns></table>",
    ),
  ]
  for c in cases {
    let book = @xlsx.Book::open(@testbook.build(placed_parts(table=c.1)))
    assert_eq(book.workbook.sheet("S").unwrap().tables(), [], msg=c.0)
    let w = book.warnings()
    assert_eq(w.length(), 1, msg=c.0)
    assert_true(
      w[0].has_prefix("the table xl/tables/table1.xml is not read: "),
      msg=c.0,
    )
  }
}

///|
/// 編集を当てて保存し、開き直したブックと、保存した table の部品の文字。
fn table_saved(
  table : String,
  edit : (@calc.Calc) -> Unit,
) -> (@xlsx.Book, String) raise {
  let book = @xlsx.Book::open(@testbook.build(placed_parts(table~)))
  let calc = @calc.Calc::new(book.workbook, today=0)
  edit(calc)
  let out = book.save()
  let reopened = @xlsx.Book::open(out)
  assert_eq(
    reopened.workbook.sheet("S").unwrap().tables(),
    book.workbook.sheet("S").unwrap().tables(),
  )
  (reopened, unzip(out).get("xl/tables/table1.xml").unwrap())
}

///|
test "列の挿入と削除で、table の部品の ref、autoFilter、tableColumns を書き直す" {
  let table = "<table \{table_ns} id=\"1\" displayName=\"T1\" ref=\"A2:B5\"><autoFilter ref=\"A2:B5\"><filterColumn colId=\"1\"><filters><filter val=\"3\"/></filters></filterColumn></autoFilter>" +
    "<tableColumns count=\"2\"><tableColumn id=\"1\" name=\"a\"/><tableColumn id=\"7\" name=\"b\"/></tableColumns></table>"
  let cases : Array[(String, @core.LineEdit, Array[String])] = [
    (
      "表の中への列の挿入は、id が最大 + 1 の Column1 を足し、絞り込みの colId を数え直す",
      Insert(axis=Cols, at=1, count=1, across=Whole),
      [
        "ref=\"A2:C5\"><autoFilter ref=\"A2:C5\"><filterColumn colId=\"2\">", "<tableColumns count=\"3\"><tableColumn id=\"1\" name=\"a\"/><tableColumn id=\"8\" name=\"Column1\"/><tableColumn id=\"7\" name=\"b\"/></tableColumns>",
      ],
    ),
    (
      "絞り込みのある列を消すと、その絞り込みと tableColumn を除く",
      Delete(axis=Cols, at=1, count=1, across=Whole),
      [
        "ref=\"A2:A5\"><autoFilter ref=\"A2:A5\"></autoFilter>", "<tableColumns count=\"1\"><tableColumn id=\"1\" name=\"a\"/></tableColumns>",
      ],
    ),
    (
      "左の列を消すと、絞り込みの colId を数え直す",
      Delete(axis=Cols, at=0, count=1, across=Whole),
      [
        "ref=\"A2:A5\"><autoFilter ref=\"A2:A5\"><filterColumn colId=\"0\">", "<tableColumns count=\"1\"><tableColumn id=\"7\" name=\"b\"/></tableColumns>",
      ],
    ),
  ]
  for c in cases {
    let (book, xml) = table_saved(table, calc => {
      calc.edit_lines("S", c.1).unwrap() |> ignore
    })
    for s in c.2 {
      assert_true(xml.contains(s), msg="\{c.0}: \{s} in \{xml}")
    }
    // 見出しのセルの文字と列の名前が同じ
    let t = book.workbook.sheet("S").unwrap().tables()[0]
    if c.1 is Insert(..) {
      assert_eq(
        book.workbook
        .sheet("S")
        .unwrap()
        .get({ row: 1, col: 1, })
        .map(x => x.value),
        Some(Text("Column1")),
        msg=c.0,
      )
    }
    assert_eq(t.columns.length(), t.range.end.col - t.range.start.col + 1)
  }
}

///|
test "見出しのセルを書き換えると列の名前が変わり、行の編集の無い保存でも tableColumn の name を書き直す" {
  let table = "<table \{table_ns} id=\"1\" displayName=\"T1\" ref=\"A2:B5\"><tableColumns count=\"2\"><tableColumn id=\"1\" name=\"a\"/><tableColumn id=\"2\" name=\"b\"/></tableColumns></table>"
  // (書く値, 列の名前と見出しのセルの文字)
  let cases : Array[(@core.Value, String)] = [
    (Text("Price & <Qty>"), "Price &amp; &lt;Qty&gt;"),
    (Text("A"), "A2"), // ほかの列 a と大文字小文字を問わず重なる
    (Empty, "Column1"),
    (Number(3.0), "3"),
  ]
  for c in cases {
    let (book, xml) = table_saved(table, calc => {
      calc.set_cell("S", { row: 1, col: 1, }, @core.Cell::new(c.0)).unwrap()
      |> ignore
    })
    assert_true(
      xml.contains("<tableColumn id=\"2\" name=\"\{c.1}\"/>"),
      msg="\{c.1} in \{xml}",
    )
    let header = book.workbook.sheet("S").unwrap().get({ row: 1, col: 1, })
    assert_eq(
      header.map(x => x.value),
      Some(Text(book.workbook.sheet("S").unwrap().tables()[0].columns[1].name)),
    )
  }
  // 見出しに式は書けない
  let book = @xlsx.Book::open(@testbook.build(placed_parts(table~)))
  let calc = @calc.Calc::new(book.workbook, today=0)
  let refused = calc.set_cell(
    "S",
    { row: 1, col: 1, },
    @core.Cell::new(Empty, formula=@core.Formula::normal("1+1")),
  )
  assert_true(refused is Err(Model(InvalidTable("T1", _))))
}
