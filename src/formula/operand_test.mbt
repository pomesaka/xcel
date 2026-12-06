///|
test "演算子の項の 1 つのセルは、括弧で包んで参照を通したときと同じ値になる" {
  let env = env_of(
    [
      ("A1", Number(3.0)),
      ("B1", Text("x")),
      ("C1", Bool(true)),
      ("D1", Error(NA)),
    ],
    at="B2",
  )
  // (式, 括弧で包んだ式)。E1 は空のセル
  let cases : Array[(String, String)] = [
    ("A1+1", "(A1)+1"),
    ("B1&A1", "(B1)&(A1)"),
    ("C1=TRUE", "(C1)=TRUE"),
    ("D1>0", "(D1)>0"),
    ("E1=0", "(E1)=0"),
    ("E1&\"\"", "(E1)&\"\""),
    ("-A1*$A$1", "-(A1)*($A$1)"),
    ("Sheet1!A1+A1", "(Sheet1!A1)+(A1)"),
  ]
  for c in cases {
    for array in [false, true] {
      let a = @formula.evaluate(@formula.parse(c.0), env, array~)
      let b = @formula.evaluate(@formula.parse(c.1), env, array~)
      assert_eq(a, b, msg="\{c.0} array=\{array}")
    }
  }
  // ずらして表の外に出たセルは #REF!
  for c in [("A1+1", (-1, 0)), ("1+A1", (0, -1))] {
    assert_eq(
      @formula.eval_value(@formula.parse(c.0), env, shift=c.1),
      Error(Ref),
      msg=c.0,
    )
  }
}
