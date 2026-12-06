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
