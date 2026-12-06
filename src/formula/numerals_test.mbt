///|
/// ローマ数字、n 進の文字、数学の残りの Microsoft の文書の例（2026-12-06 に読んだ）。
test "数の書き方と数学の残り: 文書の例" {
  let env = env_of(
    [
      ("B1", t("mcmxii")),
      // SERIESSUM の例
      ("A3", n(0.785398163)),
      ..column_of("A", 4, nums([1.0, -0.5, 0.041666667, -0.001388889])),
    ],
  )
  check_table(
    [
      ("ROMAN(499,0)", t("CDXCIX")),
      ("ROMAN(499,1)", t("LDVLIV")),
      ("ROMAN(499,2)", t("XDIX")),
      ("ROMAN(499,3)", t("VDIV")),
      ("ROMAN(499,4)", t("ID")),
      ("ARABIC(\"LVII\")", n(57.0)),
      ("ARABIC(B1)", n(1912.0)),
      ("ARABIC(\"mxmvii\")", n(1997.0)),
      ("ARABIC(\"MXMVII\")", n(1997.0)),
      ("ARABIC(\"-MMXI\")", n(-2011.0)),
      // 右の文字の最も大きい値より小さい文字は引く。すぐ右の文字とだけ比べるのではない
      ("ARABIC(\"IIIV\")", n(2.0)),
      ("ARABIC(\"xIIc\")", n(88.0)),
      ("ARABIC(\"\")", n(0.0)),
      ("BASE(7,2)", t("111")),
      ("BASE(100,16)", t("64")),
      ("BASE(15,2,10)", t("0000001111")),
      ("BASE(16,2)", t("10000")),
      ("BASE(16,2,8)", t("00010000")),
      ("DECIMAL(\"FF\",16)", n(255.0)),
      ("DECIMAL(111,2)", n(7.0)),
      ("DECIMAL(\"zap\",36)", n(45745.0)),
      ("MULTINOMIAL(2,3,4)", n(1260.0)),
      ("ROUND(SERIESSUM(A3,0,2,A4:A7),6)", n(0.707103)),
      ("ROUND(SQRTPI(1),6)", n(1.772454)),
      ("ROUND(SQRTPI(2),6)", n(2.506628)),
    ],
    env,
  )
}

///|
/// 文書の Remarks に書かれたエラーの条件と、境目の値。
test "数の書き方と数学の残り: エラーと境目" {
  check_table(
    [
      ("ROMAN(-1)", err(Value)),
      ("ROMAN(4000)", err(Value)),
      ("ROMAN(3999)", t("MMMCMXCIX")),
      ("ROMAN(0)", t("")),
      ("ROMAN(1994,TRUE)", t("MCMXCIV")),
      ("ROMAN(499,FALSE)", t("ID")),
      ("ROMAN(1,5)", err(Value)),
      ("ARABIC(\"ABC\")", err(Value)),
      ("ARABIC(12)", err(Value)),
      ("ARABIC(\"  xiv \")", n(14.0)),
      ("ARABIC(ROMAN(1499,3))", n(1499.0)),
      ("BASE(-1,2)", err(Num)),
      ("BASE(2^53,2)", err(Num)),
      ("BASE(5,1)", err(Num)),
      ("BASE(5,37)", err(Num)),
      ("BASE(5,2,256)", err(Num)),
      ("BASE(\"x\",2)", err(Value)),
      ("BASE(7.9,2.9)", t("111")),
      ("BASE(35,36)", t("Z")),
      ("BASE(0,2)", t("0")),
      ("DECIMAL(\"2\",2)", err(Num)),
      ("DECIMAL(\"1\",37)", err(Num)),
      ("DECIMAL(\"ff\",16)", n(255.0)),
      ("MULTINOMIAL(-1,2)", err(Num)),
      ("MULTINOMIAL(\"a\")", err(Value)),
      ("MULTINOMIAL(3)", n(1.0)),
      ("SERIESSUM(2,1,1,{1,1,1})", n(14.0)),
      ("SERIESSUM(2,1,1,{1,\"a\"})", err(Value)),
      ("SQRTPI(-1)", err(Num)),
      ("SQRTPI(0)", n(0.0)),
    ],
    env_of([]),
  )
}
