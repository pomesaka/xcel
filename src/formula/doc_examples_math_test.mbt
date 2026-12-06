///|
/// 数学の関数の、Microsoft の文書の Examples。URL は関数ごとにコメントに書く。
/// 次の関数は、Examples の表か結果が画像だけで値が書かれていないので入れていない:
/// MINVERSE、MMULT、MUNIT、PERCENTOF、SEQUENCE、SUM、SUMPRODUCT。
/// 浮動小数の誤差が出る式（度への換算、行列式、TAN(45 度)）で文書が整数で書いた値は、小数 9 桁に丸めて比べる。
test "文書の例: 数学" {
  check_doc_examples([
    // ABS: https://support.microsoft.com/en-us/excel/functions/abs-function
    doc("ABS", "=ABS(2)", Exact(n(2))),
    doc("ABS", "=ABS(-2)", Exact(n(2))),
    doc("ABS", "=ABS(A2)", Exact(n(4)), cells=[("A2", n(-4))]),
    // ACOS: https://support.microsoft.com/en-us/excel/functions/acos-function
    doc("ACOS", "=ACOS(-0.5)", Rounded(2.094395102, 9)),
    doc("ACOS", "=ACOS(-0.5)*180/PI()", Rounded(120, 9)),
    doc("ACOS", "=DEGREES(ACOS(-0.5))", Rounded(120, 9)),
    // ACOSH: https://support.microsoft.com/en-us/excel/functions/acosh-function
    doc("ACOSH", "=ACOSH(1)", Exact(n(0))),
    doc("ACOSH", "=ACOSH(10)", Rounded(2.9932228, 7)),
    // ACOT: https://support.microsoft.com/en-us/excel/functions/acot-function
    doc("ACOT", "=ACOT(2)", Rounded(0.4636, 4)),
    // ACOTH: https://support.microsoft.com/en-us/excel/functions/acoth-function
    doc("ACOTH", "=ACOTH(6)", Rounded(0.168, 3)),
    // AGGREGATE: https://support.microsoft.com/en-us/excel/functions/aggregate-function
    // 例の表は番地が書かれていないので、式の A1:A11 と B1:B11 に置いた
    doc(
      "AGGREGATE",
      "=AGGREGATE(4, 6, A1:A11)",
      Exact(n(96)),
      cells=math_aggregate(),
    ),
    doc(
      "AGGREGATE",
      "=AGGREGATE(14, 6, A1:A11, 3)",
      Exact(n(72)),
      cells=math_aggregate(),
    ),
    doc(
      "AGGREGATE",
      "=AGGREGATE(15, 6, A1:A11)",
      Exact(err(Value)),
      cells=math_aggregate(),
    ),
    doc(
      "AGGREGATE",
      "=AGGREGATE(12, 6, A1:A11, B1:B11)",
      Exact(n(68)),
      cells=math_aggregate(),
    ),
    doc("AGGREGATE", "=MAX(A1:A2)", Exact(err(Div0)), cells=math_aggregate()),
    // ARABIC: https://support.microsoft.com/en-us/excel/functions/arabic-function
    doc("ARABIC", "=ARABIC(\"LVII\")", Exact(n(57))),
    doc("ARABIC", "=ARABIC(B1)", Exact(n(1912)), cells=[("B1", t("mcmxii"))]),
    // ASIN: https://support.microsoft.com/en-us/excel/functions/asin-function
    doc("ASIN", "=ASIN(-0.5)", Rounded(-0.523598776, 9)),
    doc("ASIN", "=ASIN(-0.5)*180/PI()", Rounded(-30, 9)),
    doc("ASIN", "=DEGREES(ASIN(-0.5))", Rounded(-30, 9)),
    // ASINH: https://support.microsoft.com/en-us/excel/functions/asinh-function
    doc("ASINH", "=ASINH(-2.5)", Rounded(-1.647231146, 9)),
    doc("ASINH", "=ASINH(10)", Rounded(2.99822295, 8)),
    // ATAN: https://support.microsoft.com/en-us/excel/functions/atan-function
    doc("ATAN", "=ATAN(1)", Rounded(0.785398163, 9)),
    doc("ATAN", "=ATAN(1)*180/PI()", Exact(n(45))),
    doc("ATAN", "=DEGREES(ATAN(1))", Exact(n(45))),
    // ATAN2: https://support.microsoft.com/en-us/excel/functions/atan2-function
    doc("ATAN2", "=ATAN2(1, 1)", Rounded(0.785398163, 9)),
    doc("ATAN2", "=ATAN2(-1, -1)", Rounded(-2.35619449, 8)),
    doc("ATAN2", "=ATAN2(-1, -1)*180/PI()", Exact(n(-135))),
    doc("ATAN2", "=DEGREES(ATAN2(-1, -1))", Exact(n(-135))),
    // ATANH: https://support.microsoft.com/en-us/excel/functions/atanh-function
    doc("ATANH", "=ATANH(0.76159416)", Rounded(1.00000001, 8)),
    doc("ATANH", "=ATANH(-0.1)", Rounded(-0.100335348, 9)),
    // BASE: https://support.microsoft.com/en-us/excel/functions/base-function
    doc("BASE", "=BASE(7,2)", Exact(t("111"))),
    doc("BASE", "=BASE(100,16)", Exact(t("64"))),
    doc("BASE", "=BASE(15,2,10)", Exact(t("0000001111"))),
    // CEILING.MATH: https://support.microsoft.com/en-us/excel/functions/ceiling-math-function
    doc("CEILING.MATH", "=CEILING.MATH(24.3,5)", Exact(n(25))),
    doc("CEILING.MATH", "=CEILING.MATH(6.7)", Exact(n(7))),
    doc("CEILING.MATH", "=CEILING.MATH(-8.1,2)", Exact(n(-8))),
    doc("CEILING.MATH", "=CEILING.MATH(-5.5,2,-1)", Exact(n(-6))),
    // CEILING.PRECISE: https://support.microsoft.com/en-us/excel/functions/ceiling-precise-function
    doc("CEILING.PRECISE", "=CEILING.PRECISE(4.3)", Exact(n(5))),
    doc("CEILING.PRECISE", "=CEILING.PRECISE(-4.3)", Exact(n(-4))),
    doc("CEILING.PRECISE", "=CEILING.PRECISE(4.3, 2)", Exact(n(6))),
    doc("CEILING.PRECISE", "=CEILING.PRECISE(4.3,-2)", Exact(n(6))),
    doc("CEILING.PRECISE", "=CEILING.PRECISE(-4.3,2)", Exact(n(-4))),
    doc("CEILING.PRECISE", "=CEILING.PRECISE(-4.3,-2)", Exact(n(-4))),
    // COMBIN: https://support.microsoft.com/en-us/excel/functions/combin-function
    doc("COMBIN", "=COMBIN(8,2)", Exact(n(28))),
    // COMBINA: https://support.microsoft.com/en-us/excel/functions/combina-function
    doc("COMBINA", "=COMBINA(4,3)", Exact(n(20))),
    doc("COMBINA", "=COMBINA(10,3)", Exact(n(220))),
    // COS: https://support.microsoft.com/en-us/excel/functions/cos-function
    doc("COS", "=COS(1.047)", Rounded(0.5001711, 7)),
    doc("COS", "=COS(60*PI()/180)", Rounded(0.5, 9)),
    doc("COS", "=COS(RADIANS(60))", Rounded(0.5, 9)),
    // COSH: https://support.microsoft.com/en-us/excel/functions/cosh-function
    doc("COSH", "=COSH(4)", Rounded(27.308233, 6)),
    doc("COSH", "=COSH(EXP(1))", Rounded(7.6101251, 7)),
    // COT: https://support.microsoft.com/en-us/excel/functions/cot-function
    doc("COT", "=COT(30)", Rounded(-0.156, 3)),
    doc("COT", "=COT(A5)", Rounded(0.617, 3), cells=[("A5", n(45))]),
    // COTH: https://support.microsoft.com/en-us/excel/functions/coth-function
    doc("COTH", "=COTH(2)", Rounded(1.037, 3)),
    // CSC: https://support.microsoft.com/en-us/excel/functions/csc-function
    doc("CSC", "=CSC(15)", Rounded(1.538, 3)),
    // CSCH: https://support.microsoft.com/en-us/excel/functions/csch-function
    doc("CSCH", "=CSCH(1.5)", Rounded(0.4696, 4)),
    // DECIMAL: https://support.microsoft.com/en-us/excel/functions/decimal-function
    // 文書の Result の欄は式の写しで、値は説明の文のカッコの中にある
    doc("DECIMAL", "=DECIMAL(\"FF\",16)", Exact(n(255))),
    doc("DECIMAL", "=DECIMAL(111,2)", Exact(n(7))),
    doc("DECIMAL", "=DECIMAL(\"zap\",36)", Exact(n(45745))),
    // DEGREES: https://support.microsoft.com/en-us/excel/functions/degrees-function
    doc("DEGREES", "=DEGREES(PI())", Exact(n(180))),
    // EVEN: https://support.microsoft.com/en-us/excel/functions/even-function
    doc("EVEN", "=EVEN(1.5)", Exact(n(2))),
    doc("EVEN", "=EVEN(3)", Exact(n(4))),
    doc("EVEN", "=EVEN(2)", Exact(n(2))),
    doc("EVEN", "=EVEN(-1)", Exact(n(-2))),
    // EXP: https://support.microsoft.com/en-us/excel/functions/exp-function
    doc("EXP", "=EXP(1)", Rounded(2.71828183, 8)),
    doc("EXP", "=EXP(2)", Rounded(7.3890561, 7)),
    // FACT: https://support.microsoft.com/en-us/excel/functions/fact-function
    doc("FACT", "=FACT(5)", Exact(n(120))),
    doc("FACT", "=FACT(1.9)", Exact(n(1))),
    doc("FACT", "=FACT(0)", Exact(n(1))),
    doc("FACT", "=FACT(-1)", Exact(err(Num))),
    doc("FACT", "=FACT(1)", Exact(n(1))),
    // FACTDOUBLE: https://support.microsoft.com/en-us/excel/functions/factdouble-function
    doc("FACTDOUBLE", "=FACTDOUBLE(6)", Exact(n(48))),
    doc("FACTDOUBLE", "=FACTDOUBLE(7)", Exact(n(105))),
    // FLOOR.MATH: https://support.microsoft.com/en-us/excel/functions/floor-math-function
    doc("FLOOR.MATH", "=FLOOR.MATH(24.3,5)", Exact(n(20))),
    doc("FLOOR.MATH", "=FLOOR.MATH(6.7)", Exact(n(6))),
    doc("FLOOR.MATH", "=FLOOR.MATH(-8.1,2)", Exact(n(-10))),
    doc("FLOOR.MATH", "=FLOOR.MATH(-5.5,2,-1)", Exact(n(-4))),
    // FLOOR.PRECISE: https://support.microsoft.com/en-us/excel/functions/floor-precise-function
    doc("FLOOR.PRECISE", "=FLOOR.PRECISE(-3.2,-1)", Exact(n(-4))),
    doc("FLOOR.PRECISE", "=FLOOR.PRECISE(3.2, 1)", Exact(n(3))),
    doc("FLOOR.PRECISE", "=FLOOR.PRECISE(-3.2, 1)", Exact(n(-4))),
    doc("FLOOR.PRECISE", "=FLOOR.PRECISE(3.2,-1)", Exact(n(3))),
    doc("FLOOR.PRECISE", "=FLOOR.PRECISE(3.2)", Exact(n(3))),
    // GCD: https://support.microsoft.com/en-us/excel/functions/gcd-function
    doc("GCD", "=GCD(5, 2)", Exact(n(1))),
    doc("GCD", "=GCD(24, 36)", Exact(n(12))),
    doc("GCD", "=GCD(7, 1)", Exact(n(1))),
    doc("GCD", "=GCD(5, 0)", Exact(n(5))),
    // INT: https://support.microsoft.com/en-us/excel/functions/int-function
    doc("INT", "=INT(8.9)", Exact(n(8))),
    doc("INT", "=INT(-8.9)", Exact(n(-9))),
    doc("INT", "=A2-INT(A2)", Exact(n(0.5)), cells=[("A2", n(19.5))]),
    // ISO.CEILING: https://support.microsoft.com/en-us/excel/functions/iso-ceiling-function
    doc("ISO.CEILING", "=ISO.CEILING(4.3)", Exact(n(5))),
    doc("ISO.CEILING", "=ISO.CEILING(-4.3)", Exact(n(-4))),
    doc("ISO.CEILING", "=ISO.CEILING(4.3, 2)", Exact(n(6))),
    doc("ISO.CEILING", "=ISO.CEILING(4.3,-2)", Exact(n(6))),
    doc("ISO.CEILING", "=ISO.CEILING(-4.3,2)", Exact(n(-4))),
    doc("ISO.CEILING", "=ISO.CEILING(-4.3,-2)", Exact(n(-4))),
    // LCM: https://support.microsoft.com/en-us/excel/functions/lcm-function
    doc("LCM", "=LCM(5, 2)", Exact(n(10))),
    doc("LCM", "=LCM(24, 36)", Exact(n(72))),
    // LN: https://support.microsoft.com/en-us/excel/functions/ln-function
    doc("LN", "=LN(86)", Rounded(4.4543473, 7)),
    // 2.7182818 は e を丸めた数なので、文書の 1 は小数 0 桁に丸めて見せた数として比べる
    doc("LN", "=LN(2.7182818)", Rounded(1, 0)),
    doc("LN", "=LN(EXP(3))", Exact(n(3))),
    // LOG: https://support.microsoft.com/en-us/excel/functions/log-function
    doc("LOG", "=LOG(10)", Exact(n(1))),
    doc("LOG", "=LOG(8, 2)", Exact(n(3))),
    doc("LOG", "=LOG(86, 2.7182818)", Rounded(4.4543473, 7)),
    // LOG10: https://support.microsoft.com/en-us/excel/functions/log10-function
    doc("LOG10", "=LOG10(86)", Rounded(1.9345, 4)),
    doc("LOG10", "=LOG10(10)", Exact(n(1))),
    doc("LOG10", "=LOG10(100000)", Exact(n(5))),
    doc("LOG10", "=LOG10(10^5)", Exact(n(5))),
    // MDETERM: https://support.microsoft.com/en-us/excel/functions/mdeterm-function
    doc("MDETERM", "=MDETERM(A2:D5)", Rounded(88, 9), cells=math_mdeterm()),
    doc("MDETERM", "=MDETERM({3,6,1;1,1,0;3,10,2})", Rounded(1, 9)),
    doc("MDETERM", "=MDETERM({3,6;1,1})", Exact(n(-3))),
    doc("MDETERM", "=MDETERM({1,3,8,5;1,3,6,1})", Exact(err(Value))),
    // MOD: https://support.microsoft.com/en-us/excel/functions/mod-function
    doc("MOD", "=MOD(3, 2)", Exact(n(1))),
    doc("MOD", "=MOD(-3, 2)", Exact(n(1))),
    doc("MOD", "=MOD(3, -2)", Exact(n(-1))),
    doc("MOD", "=MOD(-3, -2)", Exact(n(-1))),
    // MROUND: https://support.microsoft.com/en-us/excel/functions/mround-function
    doc("MROUND", "=MROUND(10, 3)", Exact(n(9))),
    doc("MROUND", "=MROUND(-10, -3)", Exact(n(-9))),
    doc("MROUND", "=MROUND(1.3, 0.2)", Exact(n(1.4))),
    doc("MROUND", "=MROUND(5, -2)", Exact(err(Num))),
    // MULTINOMIAL: https://support.microsoft.com/en-us/excel/functions/multinomial-function
    doc("MULTINOMIAL", "=MULTINOMIAL(2, 3, 4)", Exact(n(1260))),
    // ODD: https://support.microsoft.com/en-us/excel/functions/odd-function
    doc("ODD", "=ODD(1.5)", Exact(n(3))),
    doc("ODD", "=ODD(3)", Exact(n(3))),
    doc("ODD", "=ODD(2)", Exact(n(3))),
    doc("ODD", "=ODD(-1)", Exact(n(-1))),
    doc("ODD", "=ODD(-2)", Exact(n(-3))),
    // PI: https://support.microsoft.com/en-us/excel/functions/pi-function
    doc("PI", "=PI()", Rounded(3.141592654, 9)),
    doc("PI", "=PI()/2", Rounded(1.570796327, 9)),
    doc("PI", "=PI()*(A3^2)", Rounded(28.27433388, 8), cells=[("A3", n(3))]),
    // POWER: https://support.microsoft.com/en-us/excel/functions/power-function
    doc("POWER", "=POWER(5,2)", Exact(n(25))),
    doc("POWER", "=POWER(98.6,3.2)", Rounded(2401077.222, 3)),
    doc("POWER", "=POWER(4,5/4)", Rounded(5.656854249, 9)),
    // PRODUCT: https://support.microsoft.com/en-us/excel/functions/product-function
    doc("PRODUCT", "=PRODUCT(A2:A4)", Exact(n(2250)), cells=math_product()),
    doc("PRODUCT", "=PRODUCT(A2:A4, 2)", Exact(n(4500)), cells=math_product()),
    doc("PRODUCT", "=A2*A3*A4", Exact(n(2250)), cells=math_product()),
    // QUOTIENT: https://support.microsoft.com/en-us/excel/functions/quotient-function
    doc("QUOTIENT", "=QUOTIENT(5, 2)", Exact(n(2))),
    doc("QUOTIENT", "=QUOTIENT(4.5, 3.1)", Exact(n(1))),
    doc("QUOTIENT", "=QUOTIENT(-10, 3)", Exact(n(-3))),
    // RADIANS: https://support.microsoft.com/en-us/excel/functions/radians-function
    doc("RADIANS", "=RADIANS(270)", Rounded(4.712389, 6)),
    // ROMAN: https://support.microsoft.com/en-us/excel/functions/roman-function
    doc("ROMAN", "=ROMAN(499,0)", Exact(t("CDXCIX"))),
    doc("ROMAN", "=ROMAN(499,1)", Exact(t("LDVLIV"))),
    doc("ROMAN", "=ROMAN(499,2)", Exact(t("XDIX"))),
    doc("ROMAN", "=ROMAN(499,3)", Exact(t("VDIV"))),
    doc("ROMAN", "=ROMAN(499,4)", Exact(t("ID"))),
    // ROUND: https://support.microsoft.com/en-us/excel/functions/round-function
    doc("ROUND", "=ROUND(2.15, 1)", Exact(n(2.2))),
    doc("ROUND", "=ROUND(2.149, 1)", Exact(n(2.1))),
    doc("ROUND", "=ROUND(-1.475, 2)", Exact(n(-1.48))),
    doc("ROUND", "=ROUND(21.5, -1)", Exact(n(20))),
    doc("ROUND", "=ROUND(626.3,-3)", Exact(n(1000))),
    doc("ROUND", "=ROUND(1.98,-1)", Exact(n(0))),
    doc("ROUND", "=ROUND(-50.55,-2)", Exact(n(-100))),
    // ROUNDDOWN: https://support.microsoft.com/en-us/excel/functions/rounddown-function
    doc("ROUNDDOWN", "=ROUNDDOWN(3.2, 0)", Exact(n(3))),
    doc("ROUNDDOWN", "=ROUNDDOWN(76.9,0)", Exact(n(76))),
    doc("ROUNDDOWN", "=ROUNDDOWN(3.14159, 3)", Exact(n(3.141))),
    doc("ROUNDDOWN", "=ROUNDDOWN(-3.14159, 1)", Exact(n(-3.1))),
    doc("ROUNDDOWN", "=ROUNDDOWN(31415.92654, -2)", Exact(n(31400))),
    // ROUNDUP: https://support.microsoft.com/en-us/excel/functions/roundup-function
    doc("ROUNDUP", "=ROUNDUP(3.2,0)", Exact(n(4))),
    doc("ROUNDUP", "=ROUNDUP(76.9,0)", Exact(n(77))),
    doc("ROUNDUP", "=ROUNDUP(3.14159, 3)", Exact(n(3.142))),
    doc("ROUNDUP", "=ROUNDUP(-3.14159, 1)", Exact(n(-3.2))),
    doc("ROUNDUP", "=ROUNDUP(31415.92654, -2)", Exact(n(31500))),
    // SEC: https://support.microsoft.com/en-us/excel/functions/sec-function
    doc("SEC", "=SEC(45)", Rounded(1.90359, 5)),
    doc("SEC", "=SEC(30)", Rounded(6.48292, 5)),
    // SECH: https://support.microsoft.com/en-us/excel/functions/sech-function
    // 文書の値は 5.73E-20 と 1.87E-13。有効数字 3 桁に合わせた桁で比べる
    doc("SECH", "=SECH(45)", Rounded(5.73e-20, 22)),
    doc("SECH", "=SECH(30)", Rounded(1.87e-13, 15)),
    // SERIESSUM: https://support.microsoft.com/en-us/excel/functions/seriessum-function
    // 例の表は 1 行目が見出し、2 行目が列の見出しで、係数は 3 行目から（式が A3 と A4:A7 を指す）
    doc("SERIESSUM", "=SERIESSUM(A3,0,2,A4:A7)", Rounded(0.707103, 6), cells=[
      ("A3", n(0.785398163)),
      ("A4", n(1)),
      ("A5", n(-0.5)),
      ("A6", n(0.041666667)),
      ("A7", n(-0.001388889)),
    ]),
    // SIGN: https://support.microsoft.com/en-us/excel/functions/sign-function
    doc("SIGN", "=SIGN(10)", Exact(n(1))),
    doc("SIGN", "=SIGN(4-4)", Exact(n(0))),
    doc("SIGN", "=SIGN(-0.00001)", Exact(n(-1))),
    // SIN: https://support.microsoft.com/en-us/excel/functions/sin-function
    doc("SIN", "=SIN(PI())", Rounded(0, 1)),
    doc("SIN", "=SIN(PI()/2)", Rounded(1, 1)),
    doc("SIN", "=SIN(30*PI()/180)", Rounded(0.5, 1)),
    doc("SIN", "=SIN(RADIANS(30))", Rounded(0.5, 1)),
    // SINH: https://support.microsoft.com/en-us/excel/functions/sinh-function
    doc("SINH", "=2.868*SINH(0.0342*1.03)", Rounded(0.1010491, 7)),
    // SQRT: https://support.microsoft.com/en-us/excel/functions/sqrt-function
    doc("SQRT", "=SQRT(16)", Exact(n(4))),
    doc("SQRT", "=SQRT(A2)", Exact(err(Num)), cells=[("A2", n(-16))]),
    doc("SQRT", "=SQRT(ABS(A2))", Exact(n(4)), cells=[("A2", n(-16))]),
    // SQRTPI: https://support.microsoft.com/en-us/excel/functions/sqrtpi-function
    doc("SQRTPI", "=SQRTPI(1)", Rounded(1.772454, 6)),
    doc("SQRTPI", "=SQRTPI(2)", Rounded(2.506628, 6)),
    // SUBTOTAL: https://support.microsoft.com/en-us/excel/functions/subtotal-function
    doc("SUBTOTAL", "=SUBTOTAL(9,A2:A5)", Exact(n(303)), cells=math_subtotal()),
    doc(
      "SUBTOTAL",
      "=SUBTOTAL(1,A2:A5)",
      Exact(n(75.75)),
      cells=math_subtotal(),
    ),
    // SUMIF: https://support.microsoft.com/en-us/excel/functions/sumif-function
    doc(
      "SUMIF",
      "=SUMIF(A2:A5,\">160000\",B2:B5)",
      Exact(n(63000)),
      cells=math_commission(),
    ),
    doc(
      "SUMIF",
      "=SUMIF(A2:A5,\">160000\")",
      Exact(n(900000)),
      cells=math_commission(),
    ),
    doc(
      "SUMIF",
      "=SUMIF(A2:A5,300000,B2:B5)",
      Exact(n(21000)),
      cells=math_commission(),
    ),
    doc(
      "SUMIF",
      "=SUMIF(A2:A5,\">\" & C2,B2:B5)",
      Exact(n(49000)),
      cells=math_commission(),
    ),
    doc(
      "SUMIF",
      "=SUMIF(A2:A7,\"Fruits\",C2:C7)",
      Exact(n(2000)),
      cells=math_food(),
    ),
    doc(
      "SUMIF",
      "=SUMIF(A2:A7,\"Vegetables\",C2:C7)",
      Exact(n(12000)),
      cells=math_food(),
    ),
    doc(
      "SUMIF",
      "=SUMIF(B2:B7,\"*es\",C2:C7)",
      Exact(n(4300)),
      cells=math_food(),
    ),
    doc("SUMIF", "=SUMIF(A2:A7,\"\",C2:C7)", Exact(n(400)), cells=math_food()),
    // SUMIFS: https://support.microsoft.com/en-us/excel/functions/sumifs-function
    doc(
      "SUMIFS",
      "=SUMIFS(A2:A9, B2:B9, \"=A*\", C2:C9, \"Tom\")",
      Exact(n(20)),
      cells=math_sold(),
    ),
    doc(
      "SUMIFS",
      "=SUMIFS(A2:A9, B2:B9, \"<>Bananas\", C2:C9, \"Tom\")",
      Exact(n(30)),
      cells=math_sold(),
    ),
    // SUMSQ: https://support.microsoft.com/en-us/excel/functions/sumsq-function
    doc("SUMSQ", "=SUMSQ(3, 4)", Exact(n(25))),
    // SUMX2MY2: https://support.microsoft.com/en-us/excel/functions/sumx2my2-function
    doc(
      "SUMX2MY2",
      "=SUMX2MY2(A2:A8,B2:B8)",
      Exact(n(-55)),
      cells=math_two_arrays(2),
    ),
    doc(
      "SUMX2MY2",
      "=SUMX2MY2({2, 3, 9, 1, 8, 7, 5}, {6, 5, 11, 7, 5, 4, 4})",
      Exact(n(-55)),
    ),
    // SUMX2PY2: https://support.microsoft.com/en-us/excel/functions/sumx2py2-function
    // 表の番地は書かれていないので、式が指す A3:A9 と B3:B9 に置いた
    doc(
      "SUMX2PY2",
      "=SUMX2PY2(A3:A9,B3:B9)",
      Exact(n(521)),
      cells=math_two_arrays(3),
    ),
    doc(
      "SUMX2PY2",
      "=SUMX2PY2({2,3,9,1,8,7,5}, {6,5,11,7,5,4,4})",
      Exact(n(521)),
    ),
    // SUMXMY2: https://support.microsoft.com/en-us/excel/functions/sumxmy2-function
    // この文書の表は見出しが 2 行あり、値は 3 行目から（式が A3:A9 を指す）
    doc(
      "SUMXMY2",
      "=SUMXMY2(A3:A9,B3:B9)",
      Exact(n(79)),
      cells=math_two_arrays(3),
    ),
    doc(
      "SUMXMY2",
      "=SUMXMY2({2, 3, 9, 1, 8, 7, 5}, {6, 5, 11, 7, 5, 4, 4})",
      Exact(n(79)),
    ),
    // TAN: https://support.microsoft.com/en-us/excel/functions/tan-function
    doc("TAN", "=TAN(0.785)", Rounded(0.99920, 5)),
    doc("TAN", "=TAN(45*PI()/180)", Rounded(1, 9)),
    doc("TAN", "=TAN(RADIANS(45))", Rounded(1, 9)),
    // TANH: https://support.microsoft.com/en-us/excel/functions/tanh-function
    doc("TANH", "=TANH(-2)", Rounded(-0.964028, 6)),
    doc("TANH", "=TANH(0)", Exact(n(0))),
    doc("TANH", "=TANH(0.5)", Rounded(0.462117, 6)),
    // TRUNC: https://support.microsoft.com/en-us/excel/functions/trunc-function
    doc("TRUNC", "=TRUNC(8.9)", Exact(n(8))),
    doc("TRUNC", "=TRUNC(-8.9)", Exact(n(-8))),
    doc("TRUNC", "=TRUNC(0.45)", Exact(n(0))),
  ])
}

///|
/// AGGREGATE の文書の例の表。
fn math_aggregate() -> Array[(String, @core.Value)] {
  [
    ("A1", err(Div0)),
    ("B1", n(82)),
    ("A2", n(72)),
    ("B2", n(65)),
    ("A3", n(30)),
    ("B3", n(95)),
    ("A4", err(Num)),
    ("B4", n(63)),
    ("A5", n(31)),
    ("B5", n(53)),
    ("A6", n(96)),
    ("B6", n(71)),
    ("A7", n(32)),
    ("B7", n(55)),
    ("A8", n(81)),
    ("B8", n(83)),
    ("A9", n(33)),
    ("B9", n(100)),
    ("A10", n(53)),
    ("B10", n(91)),
    ("A11", n(34)),
    ("B11", n(89)),
  ]
}

///|
/// MDETERM の文書の例の表。見出しが 1 行目にあり、式が A2:D5 を指す。
fn math_mdeterm() -> Array[(String, @core.Value)] {
  let rows : Array[Array[Double]] = [
    [1, 3, 8, 5],
    [1, 3, 6, 1],
    [1, 1, 1, 0],
    [7, 3, 10, 2],
  ]
  let cols = ["A", "B", "C", "D"]
  let out = []
  for i, row in rows {
    for j, x in row {
      out.push(("\{cols[j]}\{i + 2}", n(x)))
    }
  }
  out
}

///|
/// PRODUCT の文書の例の表。
fn math_product() -> Array[(String, @core.Value)] {
  [("A2", n(5)), ("A3", n(15)), ("A4", n(30))]
}

///|
/// SUBTOTAL の文書の例の表。
fn math_subtotal() -> Array[(String, @core.Value)] {
  [("A2", n(120)), ("A3", n(10)), ("A4", n(150)), ("A5", n(23))]
}

///|
/// SUMIF の文書の例 1 の表。
fn math_commission() -> Array[(String, @core.Value)] {
  [
    ("A2", n(100000)),
    ("B2", n(7000)),
    ("C2", n(250000)),
    ("A3", n(200000)),
    ("B3", n(14000)),
    ("A4", n(300000)),
    ("B4", n(21000)),
    ("A5", n(400000)),
    ("B5", n(28000)),
  ]
}

///|
/// SUMIF の文書の例 2 の表。A5 の分類は空。
fn math_food() -> Array[(String, @core.Value)] {
  [
    ("A2", t("Vegetables")),
    ("B2", t("Tomatoes")),
    ("C2", n(2300)),
    ("A3", t("Vegetables")),
    ("B3", t("Celery")),
    ("C3", n(5500)),
    ("A4", t("Fruits")),
    ("B4", t("Oranges")),
    ("C4", n(800)),
    ("B5", t("Butter")),
    ("C5", n(400)),
    ("A6", t("Vegetables")),
    ("B6", t("Carrots")),
    ("C6", n(4200)),
    ("A7", t("Fruits")),
    ("B7", t("Apples")),
    ("C7", n(1200)),
  ]
}

///|
/// SUMIFS の文書の例の表。
fn math_sold() -> Array[(String, @core.Value)] {
  let rows = [
    (5, "Apples", "Tom"),
    (4, "Apples", "Sarah"),
    (15, "Artichokes", "Tom"),
    (3, "Artichokes", "Sarah"),
    (22, "Bananas", "Tom"),
    (12, "Bananas", "Sarah"),
    (10, "Carrots", "Tom"),
    (33, "Carrots", "Sarah"),
  ]
  let out = []
  for i, r in rows {
    let row = i + 2
    out.push(("A\{row}", n(r.0.to_double())))
    out.push(("B\{row}", t(r.1)))
    out.push(("C\{row}", t(r.2)))
  }
  out
}

///|
/// SUMX2MY2、SUMX2PY2、SUMXMY2 の文書の例の 2 つの配列。文書によって値の始まる行が違うので、first に始まりの行を渡す。
fn math_two_arrays(first : Int32) -> Array[(String, @core.Value)] {
  let xs : Array[Double] = [2, 3, 9, 1, 8, 7, 5]
  let ys : Array[Double] = [6, 5, 11, 7, 5, 4, 4]
  let out = []
  for i, x in xs {
    out.push(("A\{first + i}", n(x)))
    out.push(("B\{first + i}", n(ys[i])))
  }
  out
}
