///|
test "CHOOSE、LOOKUP、INDIRECT" {
  let env = env_of(
    [
      ("D1", t("a")),
      ("D2", t("b")),
      ("D3", t("c")),
      ("E1", n(1.0)),
      ("E2", n(2.0)),
      ("E3", n(3.0)),
      ("Sheet2!A1", n(99.0)),
    ],
    names=[("rng", "Sheet1!$E$1:$E$3")],
  )
  check_table(
    [
      // 根拠: CHOOSE の文書。小数は切り捨て、範囲の外は #VALUE!
      ("CHOOSE(2,\"x\",\"y\",\"z\")", t("y")),
      ("CHOOSE(2.9,\"x\",\"y\")", t("y")),
      ("CHOOSE(0,\"x\")", err(Value)),
      ("CHOOSE(3,\"x\",\"y\")", err(Value)),
      // 整数に収まらない数も、範囲の外として #VALUE!
      ("CHOOSE(1E10,\"x\")", err(Value)),
      ("CHOOSE(-0.5,\"x\")", err(Value)),
      // 参照を返し、選ばない引数は評価しない
      ("SUM(CHOOSE(2,D1:D3,E1:E3))", n(6.0)),
      ("CHOOSE(1,\"ok\",1/0)", t("ok")),
      // 根拠: LOOKUP の文書。近似一致で、最小より小さければ #N/A
      ("LOOKUP(2,E1:E3,D1:D3)", t("b")),
      ("LOOKUP(2.5,E1:E3,D1:D3)", t("b")),
      ("LOOKUP(0,E1:E3,D1:D3)", err(NA)),
      ("LOOKUP(3,E1:E3)", n(3.0)),
      // 配列形式。列が行より多ければ 1 行目を探して最後の行、そうでなければ 1 列目を探して最後の列
      ("LOOKUP(\"b\",{\"a\",\"b\",\"c\";1,2,3})", n(2.0)),
      ("LOOKUP(2,{1,\"x\";2,\"y\";3,\"z\"})", t("y")),
      // 根拠: LOOKUP の文書。正方形の配列は 1 列目を探す
      ("LOOKUP(2,{1,\"x\";2,\"y\"})", t("y")),
      // 3 つの引数で検索の範囲が 2 次元なら、1 列目を探して result_vector の同じ位置（pycel の lookup.xlsx）
      ("LOOKUP(2,E1:F3,D1:D3)", t("b")),
      ("LOOKUP(2.5,{1,\"x\";2,\"y\";3,\"z\"},D1:D3)", t("b")),
      ("INDIRECT(\"E2\")", n(2.0)),
      ("INDIRECT(\"Sheet2!A1\")", n(99.0)),
      ("SUM(INDIRECT(\"E1:E3\"))", n(6.0)),
      ("SUM(INDIRECT(\"rng\"))", n(6.0)),
      // 根拠: INDIRECT の文書。正しい参照でなければ #REF!
      ("INDIRECT(\"1+1\")", err(Ref)),
      ("INDIRECT(\"nope!!\")", err(Ref)),
      ("INDIRECT(\"Nosheet!A1\")", err(Ref)),
      ("INDIRECT(\"nosuchname\")", err(Ref)),
      ("INDIRECT(\"R1C1\",FALSE)", err(Ref)),
    ],
    env,
  )
}

///|
test "CHOOSE が返す参照は、単一の値として使うと暗黙の交差になる" {
  let env = env_of([("E1", n(1.0)), ("E2", n(2.0)), ("E3", n(3.0))], at="A2")
  check_table(
    [("CHOOSE(1,E1:E3)", n(2.0)), ("CHOOSE(1,E1:F1)", err(Value))],
    env,
  )
}
