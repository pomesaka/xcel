///|
/// 工学の関数の、Microsoft の文書の Examples。URL は関数ごとにコメントに書く。
/// 複素数の結果は文字で、文書が書いた桁のとおりに比べる。
test "文書の例: 工学" {
  check_doc_examples([
    // BESSELI: https://support.microsoft.com/en-us/excel/functions/besseli-function
    // 文書の 0.981666428 は 9 桁目で切り捨てたように見える（実装は 0.98166642857…）ので、8 桁で照らす
    doc("BESSELI", "=BESSELI(1.5, 1)", Rounded(0.981666428, 8)),
    // BESSELJ: https://support.microsoft.com/en-us/excel/functions/besselj-function
    // 文書の 0.329925829 は 7 桁目から実装（0.3299257276…）と違う。Excel の近似の誤差と見て、6 桁で照らす
    // FIXME: Excel の BESSELJ の近似の式に合わせるかを決める。いまは級数で真の値に近い値を出す
    doc("BESSELJ", "=BESSELJ(1.9, 2)", Rounded(0.329925829, 6)),
    // BESSELK: https://support.microsoft.com/en-us/excel/functions/besselk-function
    // 文書の 0.277387804 は 9 桁目が実装（0.27738780045…）と違う。Excel の近似の誤差と見て、8 桁で照らす
    doc("BESSELK", "=BESSELK(1.5, 1)", Rounded(0.277387804, 8)),
    // BESSELY: https://support.microsoft.com/en-us/excel/functions/bessely-function
    doc("BESSELY", "=BESSELY(2.5, 1)", Rounded(0.145918138, 9)),
    // BIN2DEC: https://support.microsoft.com/en-us/excel/functions/bin2dec-function
    doc("BIN2DEC", "=BIN2DEC(1100100)", Exact(n(100))),
    doc("BIN2DEC", "=BIN2DEC(1111111111)", Exact(n(-1))),
    // BIN2HEX: https://support.microsoft.com/en-us/excel/functions/bin2hex-function
    doc("BIN2HEX", "=BIN2HEX(11111011, 4)", Exact(t("00FB"))),
    doc("BIN2HEX", "=BIN2HEX(1110)", Exact(t("E"))),
    doc("BIN2HEX", "=BIN2HEX(1111111111)", Exact(t("FFFFFFFFFF"))),
    // BIN2OCT: https://support.microsoft.com/en-us/excel/functions/bin2oct-function
    doc("BIN2OCT", "=BIN2OCT(1001, 3)", Exact(t("011"))),
    doc("BIN2OCT", "=BIN2OCT(1100100)", Exact(t("144"))),
    doc("BIN2OCT", "=BIN2OCT(1111111111)", Exact(t("7777777777"))),
    // BITAND: https://support.microsoft.com/en-us/excel/functions/bitand-function
    doc("BITAND", "=BITAND(1,5)", Exact(n(1))),
    doc("BITAND", "=BITAND(13,25)", Exact(n(9))),
    // BITLSHIFT: https://support.microsoft.com/en-us/excel/functions/bitlshift-function
    doc("BITLSHIFT", "=BITLSHIFT(4,2)", Exact(n(16))),
    // BITOR: https://support.microsoft.com/en-us/excel/functions/bitor-function
    doc("BITOR", "=BITOR(23,10)", Exact(n(31))),
    // BITRSHIFT: https://support.microsoft.com/en-us/excel/functions/bitrshift-function
    doc("BITRSHIFT", "=BITRSHIFT(13,2)", Exact(n(3))),
    // BITXOR: https://support.microsoft.com/en-us/excel/functions/bitxor-function
    doc("BITXOR", "=BITXOR(5,3)", Exact(n(6))),
    // COMPLEX: https://support.microsoft.com/en-us/excel/functions/complex-function
    doc("COMPLEX", "=COMPLEX(3,4)", Exact(t("3+4i"))),
    doc("COMPLEX", "=COMPLEX(3,4,\"j\")", Exact(t("3+4j"))),
    doc("COMPLEX", "=COMPLEX(0,1)", Exact(t("i"))),
    doc("COMPLEX", "=COMPLEX(1,0)", Exact(t("1"))),
    // CONVERT: https://support.microsoft.com/en-us/excel/functions/convert-function
    doc("CONVERT", "=CONVERT(1, \"lbm\", \"kg\")", Rounded(0.4535924, 7)),
    doc("CONVERT", "=CONVERT(68, \"F\", \"C\")", Rounded(20, 9)),
    doc("CONVERT", "=CONVERT(2.5, \"ft\", \"sec\")", Exact(err(NA))),
    doc(
      "CONVERT",
      "=CONVERT(CONVERT(100,\"ft\",\"m\"),\"ft\",\"m\")",
      Rounded(9.290304, 6),
    ),
    // 2 つ目の例は A1 に 6 を置き、結果を説明の括弧に書いている
    doc("CONVERT", "=CONVERT(A1,\"C\",\"F\")", Rounded(42.8, 1), cells=[
      ("A1", n(6)),
    ]),
    doc("CONVERT", "=CONVERT(A1,\"tsp\",\"tbs\")", Rounded(2, 9), cells=[
      ("A1", n(6)),
    ]),
    // 文書の 22.71741274 は、米ガロンの定義（1 ガロン = 3.785411784 リットル）の 6 倍（22.712470704）と合わない。
    // 文書の誤りと見て入れない（実装は 22.712470704 を返す）
    // doc("CONVERT", "=CONVERT(A1,\"gal\",\"l\")", Rounded(22.71741274, 8), cells=[
    //   ("A1", n(6)),
    // ]),
    doc("CONVERT", "=CONVERT(A1,\"mi\",\"km\")", Rounded(9.656064, 6), cells=[
      ("A1", n(6)),
    ]),
    doc("CONVERT", "=CONVERT(A1,\"km\",\"mi\")", Rounded(3.728227153, 9), cells=[
      ("A1", n(6)),
    ]),
    doc("CONVERT", "=CONVERT(A1,\"in\",\"ft\")", Rounded(0.5, 9), cells=[
      ("A1", n(6)),
    ]),
    doc("CONVERT", "=CONVERT(A1,\"cm\",\"in\")", Rounded(2.362204724, 9), cells=[
      ("A1", n(6)),
    ]),
    // DEC2BIN: https://support.microsoft.com/en-us/excel/functions/dec2bin-function
    doc("DEC2BIN", "=DEC2BIN(9, 4)", Exact(t("1001"))),
    doc("DEC2BIN", "=DEC2BIN(-100)", Exact(t("1110011100"))),
    // DEC2HEX: https://support.microsoft.com/en-us/excel/functions/dec2hex-function
    doc("DEC2HEX", "=DEC2HEX(100, 4)", Exact(t("0064"))),
    doc("DEC2HEX", "=DEC2HEX(-54)", Exact(t("FFFFFFFFCA"))),
    doc("DEC2HEX", "=DEC2HEX(28)", Exact(t("1C"))),
    doc("DEC2HEX", "=DEC2HEX(64,1)", Exact(err(Num))),
    // DEC2OCT: https://support.microsoft.com/en-us/excel/functions/dec2oct-function
    doc("DEC2OCT", "=DEC2OCT(58, 3)", Exact(t("072"))),
    doc("DEC2OCT", "=DEC2OCT(-100)", Exact(t("7777777634"))),
    // DELTA: https://support.microsoft.com/en-us/excel/functions/delta-function
    doc("DELTA", "=DELTA(5, 4)", Exact(n(0))),
    doc("DELTA", "=DELTA(5, 5)", Exact(n(1))),
    doc("DELTA", "=DELTA(0.5, 0)", Exact(n(0))),
    // ERF: https://support.microsoft.com/en-us/excel/functions/erf-function
    doc("ERF", "=ERF(0.745)", Rounded(0.70792892, 8)),
    doc("ERF", "=ERF(1)", Rounded(0.84270079, 8)),
    // ERF.PRECISE: https://support.microsoft.com/en-us/excel/functions/erf-precise-function
    doc("ERF.PRECISE", "=ERF.PRECISE(0.745)", Rounded(0.70792892, 8)),
    doc("ERF.PRECISE", "=ERF.PRECISE(1)", Rounded(0.84270079, 8)),
    // ERFC: https://support.microsoft.com/en-us/excel/functions/erfc-function
    doc("ERFC", "=ERFC(1)", Rounded(0.15729921, 8)),
    // ERFC.PRECISE: https://support.microsoft.com/en-us/excel/functions/erfc-precise-function
    doc("ERFC.PRECISE", "=ERFC.PRECISE(1)", Rounded(0.15729921, 8)),
    // GESTEP: https://support.microsoft.com/en-us/excel/functions/gestep-function
    doc("GESTEP", "=GESTEP(5, 4)", Exact(n(1))),
    doc("GESTEP", "=GESTEP(5, 5)", Exact(n(1))),
    doc("GESTEP", "=GESTEP(-4, -5)", Exact(n(1))),
    doc("GESTEP", "=GESTEP(-1)", Exact(n(0))),
    // HEX2BIN: https://support.microsoft.com/en-us/excel/functions/hex2bin-function
    doc("HEX2BIN", "=HEX2BIN(\"F\", 8)", Exact(t("00001111"))),
    doc("HEX2BIN", "=HEX2BIN(\"B7\")", Exact(t("10110111"))),
    doc("HEX2BIN", "=HEX2BIN(\"FFFFFFFFFF\")", Exact(t("1111111111"))),
    // HEX2DEC: https://support.microsoft.com/en-us/excel/functions/hex2dec-function
    doc("HEX2DEC", "=HEX2DEC(\"A5\")", Exact(n(165))),
    doc("HEX2DEC", "=HEX2DEC(\"FFFFFFFF5B\")", Exact(n(-165))),
    // 文書は 1.034E+09 と指数で丸めて見せている
    doc("HEX2DEC", "=HEX2DEC(\"3DA408B9\")", Rounded(1.034e9, -6)),
    // HEX2OCT: https://support.microsoft.com/en-us/excel/functions/hex2oct-function
    doc("HEX2OCT", "=HEX2OCT(\"F\", 3)", Exact(t("017"))),
    doc("HEX2OCT", "=HEX2OCT(\"3B4E\")", Exact(t("35516"))),
    doc("HEX2OCT", "=HEX2OCT(\"FFFFFFFF00\")", Exact(t("7777777400"))),
    // IMABS: https://support.microsoft.com/en-us/excel/functions/imabs-function
    doc("IMABS", "=IMABS(\"5+12i\")", Exact(n(13))),
    // IMAGINARY: https://support.microsoft.com/en-us/excel/functions/imaginary-function
    doc("IMAGINARY", "=IMAGINARY(\"3+4i\")", Exact(n(4))),
    doc("IMAGINARY", "=IMAGINARY(\"0-j\")", Exact(n(-1))),
    doc("IMAGINARY", "=IMAGINARY(4)", Exact(n(0))),
    // IMARGUMENT: https://support.microsoft.com/en-us/excel/functions/imargument-function
    doc("IMARGUMENT", "=IMARGUMENT(\"3+4i\")", Rounded(0.92729522, 8)),
    // IMCONJUGATE: https://support.microsoft.com/en-us/excel/functions/imconjugate-function
    doc("IMCONJUGATE", "=IMCONJUGATE(\"3+4i\")", Exact(t("3-4i"))),
    // IMCOS: https://support.microsoft.com/en-us/excel/functions/imcos-function
    doc(
      "IMCOS",
      "=IMCOS(\"1+i\")",
      Exact(t("0.833730025131149-0.988897705762865i")),
    ),
    // IMCOSH: https://support.microsoft.com/en-us/excel/functions/imcosh-function
    doc(
      "IMCOSH",
      "=IMCOSH(\"4+3i\")",
      Exact(t("-27.0349456030742+3.85115333481178i")),
    ),
    // IMCOT: https://support.microsoft.com/en-us/excel/functions/imcot-function
    doc(
      "IMCOT",
      "=IMCOT(\"4+3i\")",
      Exact(t("0.00490118239430447-0.999266927805902i")),
    ),
    // IMCSC: https://support.microsoft.com/en-us/excel/functions/imcsc-function
    doc(
      "IMCSC",
      "=IMCSC(\"4+3i\")",
      Exact(t("-0.0754898329158637+0.0648774713706355i")),
    ),
    // IMCSCH: https://support.microsoft.com/en-us/excel/functions/imcsch-function
    doc(
      "IMCSCH",
      "=IMCSCH(\"4+3i\")",
      Exact(t("-0.036275889628626-0.0051744731840194i")),
    ),
    // IMDIV: https://support.microsoft.com/en-us/excel/functions/imdiv-function
    doc("IMDIV", "=IMDIV(\"-238+240i\",\"10+24i\")", Exact(t("5+12i"))),
    // IMEXP: https://support.microsoft.com/en-us/excel/functions/imexp-function
    doc(
      "IMEXP",
      "=IMEXP(\"1+i\")",
      Exact(t("1.46869393991589+2.28735528717884i")),
    ),
    // IMLN: https://support.microsoft.com/en-us/excel/functions/imln-function
    doc(
      "IMLN",
      "=IMLN(\"3+4i\")",
      Exact(t("1.6094379124341+0.927295218001612i")),
    ),
    // IMLOG10: https://support.microsoft.com/en-us/excel/functions/imlog10-function
    doc(
      "IMLOG10",
      "=IMLOG10(\"3+4i\")",
      Exact(t("0.698970004336019+0.402719196273373i")),
    ),
    // IMLOG2: https://support.microsoft.com/en-us/excel/functions/imlog2-function
    doc(
      "IMLOG2",
      "=IMLOG2(\"3+4i\")",
      Exact(t("2.32192809488736+1.33780421245098i")),
    ),
    // IMPOWER: https://support.microsoft.com/en-us/excel/functions/impower-function
    // 説明は (-46 + 9i) と書くが、Result の列に従う
    doc("IMPOWER", "=IMPOWER(\"2+3i\", 3)", Exact(t("-46+9.00000000000001i"))),
    // IMPRODUCT: https://support.microsoft.com/en-us/excel/functions/improduct-function
    doc("IMPRODUCT", "=IMPRODUCT(\"3+4i\",\"5-3i\")", Exact(t("27+11i"))),
    doc("IMPRODUCT", "=IMPRODUCT(\"1+2i\",30)", Exact(t("30+60i"))),
    // IMREAL: https://support.microsoft.com/en-us/excel/functions/imreal-function
    doc("IMREAL", "=IMREAL(\"6-9i\")", Exact(n(6))),
    // IMSEC: https://support.microsoft.com/en-us/excel/functions/imsec-function
    doc(
      "IMSEC",
      "=IMSEC(\"4+3i\")",
      Exact(t("-0.0652940278579471-0.0752249603027732i")),
    ),
    // IMSECH: https://support.microsoft.com/en-us/excel/functions/imsech-function
    doc(
      "IMSECH",
      "=IMSECH(\"4+3i\")",
      Exact(t("-0.0362534969158689-0.00516434460775318i")),
    ),
    // IMSIN: https://support.microsoft.com/en-us/excel/functions/imsin-function
    doc(
      "IMSIN",
      "=IMSIN(\"4+3i\")",
      Exact(t("-7.61923172032141-6.548120040911i")),
    ),
    // IMSINH: https://support.microsoft.com/en-us/excel/functions/imsinh-function
    doc(
      "IMSINH",
      "=IMSINH(\"4+3i\")",
      Exact(t("-27.0168132580039+3.85373803791938i")),
    ),
    // IMSQRT: https://support.microsoft.com/en-us/excel/functions/imsqrt-function
    doc(
      "IMSQRT",
      "=IMSQRT(\"1+i\")",
      Exact(t("1.09868411346781+0.455089860562227i")),
    ),
    // IMSUB: https://support.microsoft.com/en-us/excel/functions/imsub-function
    doc("IMSUB", "=IMSUB(\"13+4i\",\"5+3i\")", Exact(t("8+i"))),
    // IMSUM: https://support.microsoft.com/en-us/excel/functions/imsum-function
    doc("IMSUM", "=IMSUM(\"3+6i\",\"5-2i\")", Exact(t("8+4i"))),
    // IMTAN: https://support.microsoft.com/en-us/excel/functions/imtan-function
    doc(
      "IMTAN",
      "=IMTAN(\"4+3i\")",
      Exact(t("0.00490825806749606+1.00070953606723i")),
    ),
    // OCT2BIN: https://support.microsoft.com/en-us/excel/functions/oct2bin-function
    doc("OCT2BIN", "=OCT2BIN(3, 3)", Exact(t("011"))),
    doc("OCT2BIN", "=OCT2BIN(7777777000)", Exact(t("1000000000"))),
    // OCT2DEC: https://support.microsoft.com/en-us/excel/functions/oct2dec-function
    doc("OCT2DEC", "=OCT2DEC(54)", Exact(n(44))),
    doc("OCT2DEC", "=OCT2DEC(7777777533)", Exact(n(-165))),
    // OCT2HEX: https://support.microsoft.com/en-us/excel/functions/oct2hex-function
    doc("OCT2HEX", "=OCT2HEX(100, 4)", Exact(t("0040"))),
    doc("OCT2HEX", "=OCT2HEX(7777777533)", Exact(t("FFFFFFFF5B"))),
  ])
}
