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
      // 参照を返し、選ばない引数は評価しない
      ("SUM(CHOOSE(2,D1:D3,E1:E3))", n(6.0)),
      ("CHOOSE(1,\"ok\",1/0)", t("ok")),
      // 根拠: LOOKUP の文書。近似一致で、最小より小さければ #N/A
      ("LOOKUP(2,E1:E3,D1:D3)", t("b")),
      ("LOOKUP(2.5,E1:E3,D1:D3)", t("b")),
      ("LOOKUP(0,E1:E3,D1:D3)", err(NA)),
      ("LOOKUP(3,E1:E3)", n(3.0)),
      // 配列形式。行が列より多くなければ 1 行目を探して最後の行、多ければ 1 列目を探して最後の列
      ("LOOKUP(\"b\",{\"a\",\"b\",\"c\";1,2,3})", n(2.0)),
      ("LOOKUP(2,{1,\"x\";2,\"y\";3,\"z\"})", t("y")),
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
test "TIME、HOUR、MINUTE、SECOND、DAYS" {
  check_table(
    [
      ("TIME(12,0,0)", n(0.5)),
      // 根拠: TIME の文書。分と秒のはみ出しは繰り上げ、24 時を超えた分は捨てる
      ("TIME(0,750,0)=TIME(12,30,0)", b(true)),
      ("TIME(27,0,0)", n(0.125)),
      ("TIME(0,-1,120)=TIME(0,1,0)", b(true)),
      ("TIME(-1,0,0)", err(Num)),
      ("TIME(32768,0,0)", err(Num)),
      ("HOUR(0.75)", n(18.0)),
      ("HOUR(45292.5)", n(12.0)),
      ("HOUR(\"6:45 PM\")", n(18.0)),
      ("MINUTE(\"12:45:30\")", n(45.0)),
      ("SECOND(\"12:45:30\")", n(30.0)),
      ("HOUR(-1)", err(Num)),
      ("HOUR(\"x\")", err(Value)),
      // 根拠: DAYS の文書の例。文字列の日付は日付として読む
      ("DAYS(\"2021/3/15\",\"2021/2/1\")", n(42.0)),
      ("DAYS(\"15-MAR-2021\",\"1-FEB-2021\")", n(42.0)),
      ("DAYS(45292.9,45291)", n(1.0)),
      ("DAYS(1,2)", n(-1.0)),
      ("DAYS(\"x\",1)", err(Value)),
    ],
    env_of([]),
  )
}
