///|
fn lookup_env() -> @formula.Env {
  env_of([
    ("L1", n(10.0)),
    ("M1", n(20.0)),
    ("N1", n(30.0)),
    ("L2", t("a")),
    ("M2", t("b")),
    ("N2", t("c")),
    ("P1", t("apple")),
    ("P2", t("Banana")),
    ("P3", t("cherry")),
    ("P4", t("banana")),
    ("Q1", n(1.0)),
    ("Q2", n(2.0)),
    ("Q3", n(3.0)),
    ("Q4", n(4.0)),
    ("R1", n(10.0)),
    ("R2", n(20.0)),
    ("R3", n(30.0)),
    ("R4", n(40.0)),
  ])
}

///|
test "HLOOKUP" {
  check_table(
    [
      ("HLOOKUP(20,L1:N2,2,FALSE)", t("b")),
      // 根拠: HLOOKUP の文書。range_lookup を省くと近似一致で、lookup_value 以下の最大の値
      ("HLOOKUP(25,L1:N2,2)", t("b")),
      ("HLOOKUP(5,L1:N2,2)", err(NA)),
      ("HLOOKUP(25,L1:N2,2,FALSE)", err(NA)),
      // 根拠: HLOOKUP の文書。row_index_num が 1 未満なら #VALUE!、行数より大きければ #REF!
      ("HLOOKUP(20,L1:N2,0,FALSE)", err(Value)),
      ("HLOOKUP(20,L1:N2,3,FALSE)", err(Ref)),
      ("HLOOKUP(\"B\",L2:N2,1,FALSE)", t("b")),
      // 根拠: HLOOKUP の文書。完全一致で lookup_value が文字列ならワイルドカードを使える
      ("HLOOKUP(\"B*\",L2:N2,1,FALSE)", t("b")),
      ("HLOOKUP(3,{1,2,3;\"a\",\"b\",\"c\"},2,TRUE)", t("c")),
    ],
    lookup_env(),
  )
}

///|
test "XLOOKUP" {
  check_table(
    [
      // 文字列は大文字小文字を区別せず、先頭から最初に当たったもの
      ("XLOOKUP(\"banana\",P1:P4,Q1:Q4)", n(2.0)),
      // 根拠: XLOOKUP の文書。search_mode -1 は末尾から
      ("XLOOKUP(\"banana\",P1:P4,Q1:Q4,,0,-1)", n(4.0)),
      // 根拠: XLOOKUP の文書。見つからず if_not_found が無ければ #N/A
      ("XLOOKUP(\"zz\",P1:P4,Q1:Q4)", err(NA)),
      ("XLOOKUP(\"zz\",P1:P4,Q1:Q4,\"none\")", t("none")),
      // ワイルドカードは match_mode 2 だけ（文書はワイルドカードを 2 の説明にだけ書く）
      ("XLOOKUP(\"b*\",P1:P4,Q1:Q4)", err(NA)),
      ("XLOOKUP(\"b*\",P1:P4,Q1:Q4,,2)", n(2.0)),
      // 根拠: XLOOKUP の文書。-1 は一致か次に小さい値、1 は一致か次に大きい値
      ("XLOOKUP(25,R1:R4,Q1:Q4,,-1)", n(2.0)),
      ("XLOOKUP(25,R1:R4,Q1:Q4,,1)", n(3.0)),
      ("XLOOKUP(5,R1:R4,Q1:Q4,,-1)", err(NA)),
      ("XLOOKUP(45,R1:R4,Q1:Q4,,1)", err(NA)),
      ("XLOOKUP(30,R1:R4,Q1:Q4,,0,2)", n(3.0)),
      ("XLOOKUP(30,R1:R4,Q1:Q3)", err(Value)),
      ("XLOOKUP(30,R1:R4,Q1:Q4,,3)", err(Value)),
      ("XLOOKUP(30,R1:R4,Q1:Q4,,0,0)", err(Value)),
      ("XLOOKUP(1,Q1:R4,Q1:Q4)", err(Value)),
      // 縦の並びなら return_array の行を返す
      ("SUM(XLOOKUP(30,R1:R4,Q1:R4))", n(33.0)),
      // 横の並びなら列を返す
      ("XLOOKUP(20,L1:N1,L2:N2)", t("b")),
      ("XLOOKUP(2,{1,2,3},{\"a\",\"b\",\"c\"})", t("b")),
      // 型の違う値には当たらない
      ("XLOOKUP(\"20\",R1:R4,Q1:Q4)", err(NA)),
      ("XLOOKUP(1/0,R1:R4,Q1:Q4)", err(Div0)),
      // 根拠: XLOOKUP の文書の例。参照を返すので `:` でつなげる
      ("SUM(XLOOKUP(20,R1:R4,Q1:Q4):XLOOKUP(40,R1:R4,Q1:Q4))", n(9.0)),
      ("XLOOKUP(20,{40;30;20;10},{4;3;2;1},,0,-2)", n(2.0)),
      // if_not_found は見つからないときだけ評価する
      ("XLOOKUP(2,{1,2},{\"a\",\"b\"},1/0)", t("b")),
      ("XLOOKUP(3,{1,2},{\"a\",\"b\"},1/0)", err(Div0)),
    ],
    lookup_env(),
  )
}

///|
test "XMATCH" {
  check_table(
    [
      ("XMATCH(\"cherry\",P1:P4)", n(3.0)),
      ("XMATCH(\"banana\",P1:P4,0,-1)", n(4.0)),
      ("XMATCH(25,R1:R4,1)", n(3.0)),
      ("XMATCH(25,R1:R4,-1)", n(2.0)),
      ("XMATCH(25,R1:R4)", err(NA)),
      ("XMATCH(\"?an*\",P1:P4,2)", n(2.0)),
      ("XMATCH(20,L1:N1)", n(2.0)),
      ("XMATCH(1,Q1:R4)", err(Value)),
      // 根拠: XMATCH の文書の例
      ("XMATCH(4,{5,4,3,2,1})", n(2.0)),
      ("XMATCH(4.5,{5,4,3,2,1},1)", n(1.0)),
      ("XMATCH(4.5,{5,4,3,2,1},-1)", n(2.0)),
      // 末尾から探しても、位置は先頭から数える
      ("XMATCH(\"x\",{\"x\",\"y\",\"x\"},0,-1)", n(3.0)),
      // 次に小さい値と大きい値は、型の違う値も数、文字、FALSE、TRUE の順で比べる。空の lookup はどれより大きい
      ("XMATCH(\"k\",{TRUE,7,FALSE,9},-1)", n(4.0)),
      ("XMATCH(\"k\",{TRUE,7,FALSE,9},1)", n(3.0)),
      ("XMATCH(Z9,{TRUE,7,FALSE,9},-1)", n(1.0)),
      ("XMATCH(\"k\",{TRUE,7,FALSE,9})", err(NA)),
      // 二分探索。真ん中と比べて半分にする（整列していなくても止まる位置を返す）
      ("XMATCH(3,{1,2,3,4,5},0,2)", n(3.0)),
      ("XMATCH(3.5,{1,2,3,4,5},-1,2)", n(3.0)),
      ("XMATCH(3.5,{1,2,3,4,5},1,2)", n(4.0)),
      ("XMATCH(3.5,{5,4,3,2,1},-1,-2)", n(3.0)),
      ("XMATCH(3.5,{5,4,3,2,1},1,-2)", n(2.0)),
      ("XMATCH(6,{1,9,2,8,3},0,2)", err(NA)),
      ("XMATCH(9,{1,9,2,8,3},0,2)", err(NA)),
      // ワイルドカードは二分探索と組めない
      ("XMATCH(\"a*\",{\"ab\",\"b\"},2,2)", err(Value)),
    ],
    lookup_env(),
  )
}

///|
test "XLOOKUP は、大きさの違うシートの列全体どうしを、切る前の形で比べる" {
  // Sheet2 は 40 行。Sheet1 の列全体と Sheet2 の列全体は、どちらも 1048576 行の形
  let env = env_of(
    [("A3", n(7.0)), ("Sheet2!B3", t("seven")), ("Sheet2!C3", n(70.0))],
    sheet2_rows=40,
  )
  check_table(
    [
      ("XLOOKUP(7,A:A,Sheet2!B:B)", t("seven")),
      ("XMATCH(7,A:A)", n(3.0)),
      ("SUM(XLOOKUP(7,A:A,Sheet2!B:C))", n(70.0)),
      ("XLOOKUP(7,A:A,Sheet2!B1:B40)", err(Value)),
    ],
    env,
  )
}
