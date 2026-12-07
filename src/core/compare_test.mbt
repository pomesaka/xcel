///|
test "CmpOp: name と parse は互いの逆で、holds は 6 つとも compare の結果の符号で決まる" {
  assert_eq(@core.cmp_ops.length(), 6)
  for op in @core.cmp_ops {
    assert_eq(@core.CmpOp::parse(op.name()), Some(op))
  }
  assert_eq(@core.CmpOp::parse("between"), None)
  let table : Array[(@core.CmpOp, Array[Bool])] = [
    (Eq, [false, true, false]),
    (Ne, [true, false, true]),
    (Gt, [false, false, true]),
    (Ge, [false, true, true]),
    (Lt, [true, false, false]),
    (Le, [true, true, false]),
  ]
  assert_eq(table.map(t => t.0), @core.cmp_ops)
  for t in table {
    assert_eq([-1, 0, 1].map(c => t.0.holds(c)), t.1, msg=t.0.name())
  }
}
