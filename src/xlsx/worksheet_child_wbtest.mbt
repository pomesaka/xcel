///|
test "worksheet_children は 39 の子を CT_Worksheet の順に 1 つずつ持ち、宣言の順と食い違わない" {
  assert_eq(worksheet_children.length(), 39)
  for i in 1..<worksheet_children.length() {
    assert_true(
      worksheet_children[i - 1].1 < worksheet_children[i].1,
      msg=worksheet_children[i].0,
    )
  }
  for p in worksheet_children {
    assert_true(WorksheetChild::parse(p.0) == Some(p.1), msg=p.0)
  }
  assert_true(WorksheetChild::parse("AlternateContent") is None)
}
