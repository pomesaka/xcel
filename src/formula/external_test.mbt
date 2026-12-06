///|
test "外部の参照は、式を写すと相対の番地だけずれ、シートの名前の変更、削除、範囲の移動では変わらない" {
  let f = "[1]Data!A1+[1]Data!$A$1+SUM([1]Data!B1:B3)+Data!A1"
  let e = @formula.parse(f)
  // (書き換え, 期待の綴り)
  let cases : Array[(String, String)] = [
    (
      e.shift(1, 0).to_formula(),
      "[1]Data!A2+[1]Data!$A$1+SUM([1]Data!B2:B4)+Data!A2",
    ),
    (
      e.rename_sheet("Data", Some("X"), sheets=["Sheet1", "Data"]).to_formula(),
      "[1]Data!A1+[1]Data!$A$1+SUM([1]Data!B1:B3)+X!A1",
    ),
    (
      e.rename_sheet("Data", None, sheets=["Sheet1", "Data"]).to_formula(),
      "[1]Data!A1+[1]Data!$A$1+SUM([1]Data!B1:B3)+#REF!",
    ),
    (
      e
      .move_range(
        {
          from_sheet: "Data",
          from: @core.Range::parse("A1:B3").unwrap(),
          to_sheet: "Data",
          to: @core.CellRef::parse("D1").unwrap(),
        },
        home="Sheet1",
        out_home="Sheet1",
      )
      .to_formula(),
      "[1]Data!A1+[1]Data!$A$1+SUM([1]Data!B1:B3)+Data!D1",
    ),
  ]
  for c in cases {
    assert_eq(c.0, c.1)
  }
}

///|
test "外部のブックの 3D 参照は読まない" {
  let r : Result[@formula.Expr, Error] = Ok(@formula.parse("'[1]S1:S3'!A1")) catch {
    e => Err(e)
  }
  assert_true(r is Err(_))
}
