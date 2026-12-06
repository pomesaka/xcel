///|
/// 検索の関数は、範囲の参照を並びにせずに読む（lookup_table.mbt）。同じ値を配列の定数で渡したときと結果が同じで、
/// 列全体の参照とシートの大きさの外まで届く範囲も、並びにしたときの形のまま読む。
test "検索の関数は、範囲の参照と同じ値の配列で、同じ結果を返す" {
  let env = env_of([
    ("A1", n(1.0)),
    ("B1", t("a")),
    ("C1", n(10.0)),
    ("A2", n(2.0)),
    ("B2", t("b")),
    ("C2", n(20.0)),
    ("A3", n(3.0)),
    ("B3", t("c")),
    ("C3", n(30.0)),
  ])
  let arr = "{1,\"a\",10;2,\"b\",20;3,\"c\",30}"
  let row = "{1,2,3;\"a\",\"b\",\"c\";10,20,30}"
  // (範囲の参照の式, 配列の定数の式, 期待)
  let cases : Array[(String, String, @core.Value)] = [
    ("VLOOKUP(2,A1:C3,3,FALSE)", "VLOOKUP(2,\{arr},3,FALSE)", n(20.0)),
    ("VLOOKUP(2.5,A1:C3,2)", "VLOOKUP(2.5,\{arr},2)", t("b")),
    ("VLOOKUP(9,A1:C3,2,FALSE)", "VLOOKUP(9,\{arr},2,FALSE)", err(NA)),
    ("VLOOKUP(2,A1:C3,4,FALSE)", "VLOOKUP(2,\{arr},4,FALSE)", err(Ref)),
    ("HLOOKUP(\"b\",A1:C3,3,FALSE)", "HLOOKUP(\"b\",\{row},3,FALSE)", err(NA)),
    ("LOOKUP(3,A1:C3)", "LOOKUP(3,\{arr})", n(30.0)),
    ("LOOKUP(2,A1:C3,C1:C3)", "LOOKUP(2,\{arr},{10;20;30})", n(20.0)),
    ("MATCH(\"c\",B1:B3,0)", "MATCH(\"c\",{\"a\";\"b\";\"c\"},0)", n(3.0)),
    ("XLOOKUP(3,A1:A3,B1:B3)", "XLOOKUP(3,{1;2;3},{\"a\";\"b\";\"c\"})", t("c")),
    ("XMATCH(20,C1:C3)", "XMATCH(20,{10;20;30})", n(2.0)),
  ]
  for c in cases {
    assert_eq(ev(c.0, env), c.2, msg=c.0)
    assert_eq(ev(c.1, env), c.2, msg=c.1)
  }
  // 列全体はシートの大きさで切り、大きさの外まで届く範囲は空として読む
  check_table(
    [
      ("VLOOKUP(3,A:C,2,FALSE)", t("c")),
      ("MATCH(3,A:A,0)", n(3.0)),
      ("MATCH(0,A1:A10)", err(NA)),
      ("LOOKUP(99,A1:A10,C1:C10)", n(30.0)),
      ("VLOOKUP(2,A2:C9,3,FALSE)", n(20.0)),
    ],
    env,
  )
  // 持ち上げの最中（Ctx.grids）は、範囲を 1 回並びにして控えたものを引く
  for
    c in [
      ("SUM(VLOOKUP({1,3},A1:C3,3,FALSE))", 40.0),
      ("SUM(MATCH({1,3},A1:A3,0))", 4.0),
    ] {
    let got = @formula.evaluate(@formula.parse(c.0), env, array=true)
    assert_eq(got, @formula.Val::Scalar(n(c.1)), msg=c.0)
  }
}
