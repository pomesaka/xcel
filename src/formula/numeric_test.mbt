///|
fn numeric_env() -> @formula.Env {
  env_of([
    ("A1", n(3.0)),
    ("A2", n(1.0)),
    ("A3", t("x")),
    ("A4", b(true)),
    ("A5", n(5.0)),
    ("B1", n(10.0)),
    ("B2", n(20.0)),
    ("B3", n(20.0)),
    ("B4", n(30.0)),
    ("B5", err(NA)),
  ])
}

///|
test "MEDIAN、LARGE、SMALL、RANK.EQ、PRODUCT" {
  check_table(
    [
      // 参照の中の文字列と論理値は無視し、直接の引数は変換する
      ("MEDIAN(A1:A6)", n(3.0)),
      // 根拠: MEDIAN の文書。偶数個なら中央の 2 つの平均
      ("MEDIAN(1,2,3,4)", n(2.5)),
      ("MEDIAN(1,TRUE)", n(1.0)),
      ("MEDIAN(\"x\")", err(Value)),
      ("MEDIAN(C1:C2)", err(Num)),
      ("LARGE(B1:B4,1)", n(30.0)),
      ("LARGE(B1:B4,3)", n(20.0)),
      ("SMALL(B1:B4,1)", n(10.0)),
      ("SMALL(A1:A6,2)", n(3.0)),
      // 根拠: LARGE の文書。k が 0 以下か個数より大きいか、数が無ければ #NUM!
      ("LARGE(B1:B4,0)", err(Num)),
      ("LARGE(B1:B4,5)", err(Num)),
      ("LARGE(C1:C2,1)", err(Num)),
      // k の小数は、1 以上で個数以下かを丸める前に確かめ、LARGE は切り上げ、SMALL は切り捨てる
      ("LARGE({1,5,3},1.5)", n(3.0)),
      ("SMALL({1,5,3},1.5)", n(1.0)),
      ("LARGE({1,5,3},2.5)", n(1.0)),
      ("SMALL({1,5,3},2.5)", n(3.0)),
      ("LARGE({1,5,3},0.5)", err(Num)),
      ("SMALL({1,5,3},0.5)", err(Num)),
      ("SMALL({1,5,3},3.5)", err(Num)),
      // 根拠: RANK.EQ の文書。同じ数は同じ順位、order が 0 でなければ小さい順
      ("RANK.EQ(20,B1:B4)", n(2.0)),
      ("RANK.EQ(10,B1:B4)", n(4.0)),
      ("RANK.EQ(20,B1:B4,1)", n(2.0)),
      ("RANK.EQ(30,B1:B4,1)", n(4.0)),
      // ref の中のエラー値も、数でない値として飛ばす
      ("RANK.EQ(20,B1:B5)", n(2.0)),
      ("RANK.EQ(15,B1:B4)", err(NA)),
      ("RANK.EQ(1,{1,2})", err(Value)),
      ("PRODUCT(A1:A6)", n(15.0)),
      ("PRODUCT(2,\"3\")", n(6.0)),
      ("PRODUCT(C1:C2)", n(0.0)),
    ],
    numeric_env(),
  )
}

///|
test "SQRT、POWER、CEILING.MATH、FLOOR.MATH、MROUND、ISEVEN、ISODD" {
  check_table(
    [
      ("SQRT(16)", n(4.0)),
      ("SQRT(-1)", err(Num)),
      ("POWER(2,10)", n(1024.0)),
      ("POWER(0,0)", err(Num)),
      ("POWER(0,-1)", err(Div0)),
      // 根拠: CEILING.MATH の文書の例
      ("CEILING.MATH(24.3,5)", n(25.0)),
      ("CEILING.MATH(6.7)", n(7.0)),
      ("CEILING.MATH(-8.1,2)", n(-8.0)),
      ("CEILING.MATH(-5.5,2,-1)", n(-6.0)),
      ("CEILING.MATH(6.7,0)", n(0.0)),
      // 倍数を掛けた 2 進の誤差は 15 桁で落とす
      ("CEILING.MATH(1.21,0.1)", n(1.3)),
      // significance の符号は見ない
      ("CEILING.MATH(-8.1,-2)", n(-8.0)),
      // 根拠: FLOOR.MATH の文書の例
      ("FLOOR.MATH(24.3,5)", n(20.0)),
      ("FLOOR.MATH(6.7)", n(6.0)),
      ("FLOOR.MATH(-8.1,2)", n(-10.0)),
      ("FLOOR.MATH(-5.5,2,-1)", n(-4.0)),
      // 根拠: MROUND の文書の例
      ("MROUND(10,3)", n(9.0)),
      ("MROUND(-10,-3)", n(-9.0)),
      ("MROUND(1.3,0.2)", n(1.4)),
      ("MROUND(5,-2)", err(Num)),
      ("MROUND(7.5,5)", n(10.0)),
      ("MROUND(5,0)", n(0.0)),
      // 根拠: ISEVEN の文書の例
      ("ISEVEN(2.5)", b(true)),
      ("ISEVEN(-1)", b(false)),
      ("ISODD(-1)", b(true)),
      ("ISEVEN(2.9)", b(true)),
      ("ISEVEN(3)", b(false)),
      ("ISODD(-3.5)", b(true)),
      ("ISEVEN(A6)", b(true)),
      ("ISEVEN(\"4\")", b(true)),
      ("ISEVEN(\"x\")", err(Value)),
      ("ISEVEN(TRUE)", err(Value)),
    ],
    numeric_env(),
  )
}
