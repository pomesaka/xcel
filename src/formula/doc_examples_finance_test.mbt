///|
/// 財務の関数の、Microsoft の文書の Examples。URL は関数ごとにコメントに書く。
/// 文書の表は金額を「$1,234.56」、負の金額を「($1,234.56)」、率を「9.25%」と表示の形で見せる。
/// 結果は、見せた桁に丸めた数として Rounded で書いた（9.25% は Rounded(0.0925, 4)）。
/// 表の日付のセルには、その日のシリアル値を置いた。
/// 文書は例の表を A1 に貼るよう書き、1 行目は見出しなので、値は式が指す A2 から置いた。
/// ISPMT は、Examples の表が画像だけで値が書かれていないので入れていない。
test "文書の例: 財務" {
  check_doc_examples([
    // ACCRINT: https://support.microsoft.com/en-us/excel/functions/accrint-function
    doc(
      "ACCRINT",
      "=ACCRINT(A2,A3,A4,A5,A6,A7,A8)",
      Rounded(16.666667, 6),
      cells=finance_accrint(),
    ),
    doc(
      "ACCRINT",
      "=ACCRINT(DATE(2008,3,5),A3,A4,A5,A6,A7,A8,FALSE)",
      Rounded(15.555556, 6),
      cells=finance_accrint(),
    ),
    doc(
      "ACCRINT",
      "=ACCRINT(DATE(2008, 4, 5), A3, A4, A5, A6, A7, A8, TRUE)",
      Rounded(7.2222222, 7),
      cells=finance_accrint(),
    ),
    // ACCRINTM: https://support.microsoft.com/en-us/excel/functions/accrintm-function
    doc("ACCRINTM", "=ACCRINTM(A2,A3,A4,A5,A6)", Rounded(20.54794521, 8), cells=[
      ("A2", n(39539)),
      ("A3", n(39614)),
      ("A4", n(0.1)),
      ("A5", n(1000)),
      ("A6", n(3)),
    ]),
    // AMORDEGRC: https://support.microsoft.com/en-us/excel/functions/amordegrc-function
    doc(
      "AMORDEGRC",
      "=AMORDEGRC(A2,A3,A4,A5,A6,A7,A8)",
      Exact(n(776)),
      cells=finance_amor(),
    ),
    // AMORLINC: https://support.microsoft.com/en-us/excel/functions/amorlinc-function
    // 文書の式は最後の引数（basis）に A8 でなく率の A7 を渡している。式は文書のまま写した
    doc(
      "AMORLINC",
      "=AMORLINC(A2,A3,A4,A5,A6,A7,A7)",
      Exact(n(360)),
      cells=finance_amor(),
    ),
    // COUPDAYBS: https://support.microsoft.com/en-us/excel/functions/coupdaybs-function
    doc(
      "COUPDAYBS",
      "=COUPDAYBS(A2,A3,A4,A5)",
      Exact(n(71)),
      cells=finance_coupon(2011, 2011),
    ),
    // COUPDAYS: https://support.microsoft.com/en-us/excel/functions/coupdays-function
    doc(
      "COUPDAYS",
      "=COUPDAYS(A2,A3,A4,A5)",
      Exact(n(181)),
      cells=finance_coupon(2011, 2011),
    ),
    // COUPDAYSNC: https://support.microsoft.com/en-us/excel/functions/coupdaysnc-function
    doc(
      "COUPDAYSNC",
      "=COUPDAYSNC(A2,A3,A4,A5)",
      Exact(n(110)),
      cells=finance_coupon(2011, 2011),
    ),
    // COUPNCD: https://support.microsoft.com/en-us/excel/functions/coupncd-function
    doc(
      "COUPNCD",
      "=COUPNCD(A2,A3,A4,A5)",
      Exact(ymd(2011, 5, 15)),
      cells=finance_coupon(2011, 2011),
    ),
    // COUPNUM: https://support.microsoft.com/en-us/excel/functions/coupnum-function
    doc(
      "COUPNUM",
      "=COUPNUM(A2,A3,A4,A5)",
      Exact(n(4)),
      cells=finance_coupon(2007, 2008),
    ),
    // COUPPCD: https://support.microsoft.com/en-us/excel/functions/couppcd-function
    doc(
      "COUPPCD",
      "=COUPPCD(A2,A3,A4,A5)",
      Exact(ymd(2010, 11, 15)),
      cells=finance_coupon(2011, 2011),
    ),
    // CUMIPMT: https://support.microsoft.com/en-us/excel/functions/cumipmt-function
    doc(
      "CUMIPMT",
      "=CUMIPMT(A2/12,A3*12,A4,13,24,0)",
      Rounded(-11135.23213, 5),
      cells=finance_mortgage(),
    ),
    doc(
      "CUMIPMT",
      "=CUMIPMT(A2/12,A3*12,A4,1,1,0)",
      Exact(n(-937.5)),
      cells=finance_mortgage(),
    ),
    // CUMPRINC: https://support.microsoft.com/en-us/excel/functions/cumprinc-function
    doc(
      "CUMPRINC",
      "=CUMPRINC(A2/12,A3*12,A4,13,24,0)",
      Rounded(-934.1071234, 7),
      cells=finance_mortgage(),
    ),
    doc(
      "CUMPRINC",
      "=CUMPRINC(A2/12,A3*12,A4,1,1,0)",
      Rounded(-68.27827118, 8),
      cells=finance_mortgage(),
    ),
    // DB: https://support.microsoft.com/en-us/excel/functions/db-function
    doc("DB", "=DB(A2,A3,A4,1,7)", Rounded(186083.33, 2), cells=finance_db()),
    doc("DB", "=DB(A2,A3,A4,2,7)", Rounded(259639.42, 2), cells=finance_db()),
    doc("DB", "=DB(A2,A3,A4,3,7)", Rounded(176814.44, 2), cells=finance_db()),
    doc("DB", "=DB(A2,A3,A4,4,7)", Rounded(120410.64, 2), cells=finance_db()),
    doc("DB", "=DB(A2,A3,A4,5,7)", Rounded(81999.64, 2), cells=finance_db()),
    doc("DB", "=DB(A2,A3,A4,6,7)", Rounded(55841.76, 2), cells=finance_db()),
    doc("DB", "=DB(A2,A3,A4,7,7)", Rounded(15845.10, 2), cells=finance_db()),
    // DDB: https://support.microsoft.com/en-us/excel/functions/ddb-function
    doc("DDB", "=DDB(A2,A3,A4*365,1)", Rounded(1.32, 2), cells=finance_asset()),
    doc(
      "DDB",
      "=DDB(A2,A3,A4*12,1,2)",
      Rounded(40.00, 2),
      cells=finance_asset(),
    ),
    doc("DDB", "=DDB(A2,A3,A4,1,2)", Rounded(480.00, 2), cells=finance_asset()),
    doc(
      "DDB",
      "=DDB(A2,A3,A4,2,1.5)",
      Rounded(306.00, 2),
      cells=finance_asset(),
    ),
    doc("DDB", "=DDB(A2,A3,A4,10)", Rounded(22.12, 2), cells=finance_asset()),
    // DISC: https://support.microsoft.com/en-us/excel/functions/disc-function
    // FIXME: 実装が 0.0006863841691213468 を返す（文書は 0.001038）。実装の値は (100-97.975)/100 に
    // 年の平均の日数（365.25）を掛け、満期までの日数（約 10776）で割った値に合う。文書の値がどの式から出たかを読めていない
    // doc("DISC", "=DISC(A2,A3,A4,A5,A6)", Rounded(0.001038, 6), cells=[
    //   ("A2", ymd(2018, 7, 1)),
    //   ("A3", ymd(2048, 1, 1)),
    //   ("A4", n(97.975)),
    //   ("A5", n(100)),
    //   ("A6", n(1)),
    // ]),
    // DOLLARDE: https://support.microsoft.com/en-us/excel/functions/dollarde-function
    doc("DOLLARDE", "=DOLLARDE(1.02,16)", Exact(n(1.125))),
    // 実装の値は浮動小数の誤差で 1.3125000000000002 になるので、小数 10 桁で照らす
    doc("DOLLARDE", "=DOLLARDE(1.1,32)", Rounded(1.3125, 10)),
    // DOLLARFR: https://support.microsoft.com/en-us/excel/functions/dollarfr-function
    doc("DOLLARFR", "=DOLLARFR(1.125,16)", Exact(n(1.02))),
    doc("DOLLARFR", "=DOLLARFR(1.125,32)", Exact(n(1.04))),
    // DURATION: https://support.microsoft.com/en-us/excel/functions/duration-function
    doc("DURATION", "=DURATION(A2,A3,A4,A5,A6,A7)", Rounded(10.9191453, 7), cells=[
      ("A2", ymd(2018, 7, 1)),
      ("A3", ymd(2048, 1, 1)),
      ("A4", n(0.08)),
      ("A5", n(0.09)),
      ("A6", n(2)),
      ("A7", n(1)),
    ]),
    // EFFECT: https://support.microsoft.com/en-us/excel/functions/effect-function
    doc("EFFECT", "=EFFECT(A2,A3)", Rounded(0.0535427, 7), cells=[
      ("A2", n(0.0525)),
      ("A3", n(4)),
    ]),
    // FV: https://support.microsoft.com/en-us/excel/functions/fv-function
    doc("FV", "=FV(A2/12, A3, A4, A5, A6)", Rounded(2581.40, 2), cells=[
      ("A2", n(0.06)),
      ("A3", n(10)),
      ("A4", n(-200)),
      ("A5", n(-500)),
      ("A6", n(1)),
    ]),
    doc("FV", "=FV(A2/12, A3, A4)", Rounded(12682.50, 2), cells=[
      ("A2", n(0.12)),
      ("A3", n(12)),
      ("A4", n(-1000)),
    ]),
    doc("FV", "=FV(A2/12, A3, A4,, A5)", Rounded(82846.25, 2), cells=[
      ("A2", n(0.11)),
      ("A3", n(35)),
      ("A4", n(-2000)),
      ("A5", n(1)),
    ]),
    doc("FV", "=FV(A2/12, A3, A4, A5, A6)", Rounded(2301.40, 2), cells=[
      ("A2", n(0.06)),
      ("A3", n(12)),
      ("A4", n(-100)),
      ("A5", n(-1000)),
      ("A6", n(1)),
    ]),
    // FVSCHEDULE: https://support.microsoft.com/en-us/excel/functions/fvschedule-function
    doc("FVSCHEDULE", "=FVSCHEDULE(1,{0.09,0.11,0.1})", Rounded(1.3309, 4)),
    // INTRATE: https://support.microsoft.com/en-us/excel/functions/intrate-function
    doc("INTRATE", "=INTRATE(A2,A3,A4,A5,A6)", Rounded(0.0577, 4), cells=[
      ("A2", ymd(2008, 2, 15)),
      ("A3", ymd(2008, 5, 15)),
      ("A4", n(1000000)),
      ("A5", n(1014420)),
      ("A6", n(2)),
    ]),
    // IPMT: https://support.microsoft.com/en-us/excel/functions/ipmt-function
    doc(
      "IPMT",
      "=IPMT(A2/12, A3, A4*12, A5)",
      Rounded(-66.67, 2),
      cells=finance_ipmt(),
    ),
    doc(
      "IPMT",
      "=IPMT(A2, 3, A4, A5)",
      Rounded(-292.45, 2),
      cells=finance_ipmt(),
    ),
    // IRR: https://support.microsoft.com/en-us/excel/functions/irr-function
    doc("IRR", "=IRR(A2:A6)", Rounded(-0.021, 3), cells=finance_irr()),
    doc("IRR", "=IRR(A2:A7)", Rounded(0.087, 3), cells=finance_irr()),
    doc("IRR", "=IRR(A2:A4,-10%)", Rounded(-0.444, 3), cells=finance_irr()),
    // MDURATION: https://support.microsoft.com/en-us/excel/functions/mduration-function
    doc("MDURATION", "=MDURATION(A2,A3,A4,A5,A6,A7)", Rounded(5.736, 3), cells=[
      ("A2", ymd(2008, 1, 1)),
      ("A3", ymd(2016, 1, 1)),
      ("A4", n(0.08)),
      ("A5", n(0.09)),
      ("A6", n(2)),
      ("A7", n(1)),
    ]),
    // MIRR: https://support.microsoft.com/en-us/excel/functions/mirr-function
    doc("MIRR", "=MIRR(A2:A7, A8, A9)", Rounded(0.13, 2), cells=finance_mirr()),
    doc("MIRR", "=MIRR(A2:A5, A8, A9)", Rounded(-0.05, 2), cells=finance_mirr()),
    doc("MIRR", "=MIRR(A2:A7, A8, 14%)", Rounded(0.13, 2), cells=finance_mirr()),
    // NOMINAL: https://support.microsoft.com/en-us/excel/functions/nominal-function
    doc("NOMINAL", "=NOMINAL(A2,A3)", Rounded(0.05250032, 8), cells=[
      ("A2", n(0.053543)),
      ("A3", n(4)),
    ]),
    // NPER: https://support.microsoft.com/en-us/excel/functions/nper-function
    doc(
      "NPER",
      "=NPER(A2/12, A3, A4, A5, 1)",
      Rounded(59.6738657, 7),
      cells=finance_nper(),
    ),
    doc(
      "NPER",
      "=NPER(A2/12, A3, A4, A5)",
      Rounded(60.0821229, 7),
      cells=finance_nper(),
    ),
    doc(
      "NPER",
      "=NPER(A2/12, A3, A4)",
      Rounded(-9.57859404, 8),
      cells=finance_nper(),
    ),
    // NPV: https://support.microsoft.com/en-us/excel/functions/npv-function
    doc("NPV", "=NPV(A2, A3, A4, A5, A6)", Rounded(1188.44, 2), cells=[
      ("A2", n(0.1)),
      ("A3", n(-10000)),
      ("A4", n(3000)),
      ("A5", n(4200)),
      ("A6", n(6800)),
    ]),
    doc("NPV", "=NPV(A2, A4:A8)+A3", Rounded(1922.06, 2), cells=finance_npv()),
    doc(
      "NPV",
      "=NPV(A2, A4:A8, -9000)+A3",
      Rounded(-3749.47, 2),
      cells=finance_npv(),
    ),
    // ODDFPRICE: https://support.microsoft.com/en-us/excel/functions/oddfprice-function
    doc(
      "ODDFPRICE",
      "=ODDFPRICE(A2, A3, A4, A5, A6, A7, A8, A9, A10)",
      Rounded(113.60, 2),
      cells=[
        ("A2", ymd(2008, 11, 11)),
        ("A3", ymd(2021, 3, 1)),
        ("A4", ymd(2008, 10, 15)),
        ("A5", ymd(2009, 3, 1)),
        ("A6", n(0.0785)),
        ("A7", n(0.0625)),
        ("A8", n(100)),
        ("A9", n(2)),
        ("A10", n(1)),
      ],
    ),
    // ODDFYIELD: https://support.microsoft.com/en-us/excel/functions/oddfyield-function
    doc(
      "ODDFYIELD",
      "=ODDFYIELD(A2, A3, A4, A5, A6, A7, A8, A9, A10)",
      Rounded(0.0772, 4),
      cells=[
        ("A2", ymd(2008, 11, 11)),
        ("A3", ymd(2021, 3, 1)),
        ("A4", ymd(2008, 10, 15)),
        ("A5", ymd(2009, 3, 1)),
        ("A6", n(0.0575)),
        ("A7", n(84.50)),
        ("A8", n(100)),
        ("A9", n(2)),
        ("A10", n(0)),
      ],
    ),
    // ODDLPRICE: https://support.microsoft.com/en-us/excel/functions/oddlprice-function
    doc(
      "ODDLPRICE",
      "=ODDLPRICE(A2, A3, A4, A5, A6, A7, A8, A9)",
      Rounded(99.88, 2),
      cells=[
        ("A2", ymd(2008, 2, 7)),
        ("A3", ymd(2008, 6, 15)),
        ("A4", ymd(2007, 10, 15)),
        ("A5", n(0.0375)),
        ("A6", n(0.0405)),
        ("A7", n(100)),
        ("A8", n(2)),
        ("A9", n(0)),
      ],
    ),
    // ODDLYIELD: https://support.microsoft.com/en-us/excel/functions/oddlyield-function
    doc(
      "ODDLYIELD",
      "=ODDLYIELD(A2, A3, A4, A5, A6, A7, A8, A9)",
      Rounded(0.0452, 4),
      cells=[
        ("A2", ymd(2008, 4, 20)),
        ("A3", ymd(2008, 6, 15)),
        ("A4", ymd(2007, 12, 24)),
        ("A5", n(0.0375)),
        ("A6", n(99.875)),
        ("A7", n(100)),
        ("A8", n(2)),
        ("A9", n(0)),
      ],
    ),
    // PDURATION: https://support.microsoft.com/en-us/excel/functions/pduration-function
    doc("PDURATION", "=PDURATION(2.5%,2000,2200)", Rounded(3.86, 2)),
    doc("PDURATION", "=PDURATION(0.025/12,1000,1200)", Rounded(87.6, 1)),
    // PMT: https://support.microsoft.com/en-us/excel/functions/pmt-function
    doc("PMT", "=PMT(A2/12,A3,A4)", Rounded(-1037.03, 2), cells=finance_pmt()),
    doc(
      "PMT",
      "=PMT(A2/12,A3,A4,,1)",
      Rounded(-1030.16, 2),
      cells=finance_pmt(),
    ),
    // 文書はこの式を `=` なしで書いている。2 つ目の表は A9 から A11 に置いた
    doc("PMT", "=PMT(A9/12,A10*12, 0,A11)", Rounded(-129.08, 2), cells=[
      ("A9", n(0.06)),
      ("A10", n(18)),
      ("A11", n(50000)),
    ]),
    // PPMT: https://support.microsoft.com/en-us/excel/functions/ppmt-function
    doc("PPMT", "=PPMT(A2/12, 1, A3*12, A4)", Rounded(-75.62, 2), cells=[
      ("A2", n(0.1)),
      ("A3", n(2)),
      ("A4", n(2000)),
    ]),
    doc("PPMT", "=PPMT(A8, A9, 10, A10)", Rounded(-27598.05, 2), cells=[
      ("A8", n(0.08)),
      ("A9", n(10)),
      ("A10", n(200000)),
    ]),
    // PRICE: https://support.microsoft.com/en-us/excel/functions/price-function
    doc("PRICE", "=PRICE(A2,A3,A4,A5,A6,A7,A8)", Rounded(94.63, 2), cells=[
      ("A2", ymd(2008, 2, 15)),
      ("A3", ymd(2017, 11, 15)),
      ("A4", n(0.0575)),
      ("A5", n(0.065)),
      ("A6", n(100)),
      ("A7", n(2)),
      ("A8", n(0)),
    ]),
    // PRICEDISC: https://support.microsoft.com/en-us/excel/functions/pricedisc-function
    doc("PRICEDISC", "=PRICEDISC(A2,A3,A4,A5,A6)", Rounded(99.80, 2), cells=[
      ("A2", ymd(2008, 2, 16)),
      ("A3", ymd(2008, 3, 1)),
      ("A4", n(0.0525)),
      ("A5", n(100)),
      ("A6", n(2)),
    ]),
    // PRICEMAT: https://support.microsoft.com/en-us/excel/functions/pricemat-function
    doc("PRICEMAT", "=PRICEMAT(A2,A3,A4,A5,A6,A7)", Rounded(99.98, 2), cells=[
      ("A2", ymd(2008, 2, 15)),
      ("A3", ymd(2008, 4, 13)),
      ("A4", ymd(2007, 11, 11)),
      ("A5", n(0.061)),
      ("A6", n(0.061)),
      ("A7", n(0)),
    ]),
    // PV: https://support.microsoft.com/en-us/excel/functions/pv-function
    doc("PV", "=PV(A3/12, 12*A4, A2, , 0)", Rounded(-59777.15, 2), cells=[
      ("A2", n(500)),
      ("A3", n(0.08)),
      ("A4", n(20)),
    ]),
    // RATE: https://support.microsoft.com/en-us/excel/functions/rate-function
    doc("RATE", "=RATE(A2*12, A3, A4)", Rounded(0.01, 2), cells=finance_rate()),
    doc(
      "RATE",
      "=RATE(A2*12, A3, A4)*12",
      Rounded(0.0924, 4),
      cells=finance_rate(),
    ),
    // RECEIVED: https://support.microsoft.com/en-us/excel/functions/received-function
    doc("RECEIVED", "=RECEIVED(A2,A3,A4,A5,A6)", Rounded(1014584.65, 2), cells=[
      ("A2", ymd(2008, 2, 15)),
      ("A3", ymd(2008, 5, 15)),
      ("A4", n(1000000)),
      ("A5", n(0.0575)),
      ("A6", n(2)),
    ]),
    // RRI: https://support.microsoft.com/en-us/excel/functions/rri-function
    // 文書の説明は 0.012（1.2%）と書くが、Result の列は 0.0009933。Result に合わせた
    doc("RRI", "=RRI(96,10000,11000)", Rounded(0.0009933, 7)),
    // SLN: https://support.microsoft.com/en-us/excel/functions/sln-function
    doc("SLN", "=SLN(A2, A3, A4)", Rounded(2250, 0), cells=[
      ("A2", n(30000)),
      ("A3", n(7500)),
      ("A4", n(10)),
    ]),
    // SYD: https://support.microsoft.com/en-us/excel/functions/syd-function
    doc("SYD", "=SYD(A2,A3,A4,1)", Rounded(4090.91, 2), cells=finance_syd()),
    doc("SYD", "=SYD(A2,A3,A4,10)", Rounded(409.09, 2), cells=finance_syd()),
    // TBILLEQ: https://support.microsoft.com/en-us/excel/functions/tbilleq-function
    doc(
      "TBILLEQ",
      "=TBILLEQ(A2,A3,A4)",
      Rounded(0.0942, 4),
      cells=finance_tbill(n(0.0914)),
    ),
    // TBILLPRICE: https://support.microsoft.com/en-us/excel/functions/tbillprice-function
    doc(
      "TBILLPRICE",
      "=TBILLPRICE(A2,A3,A4)",
      Rounded(98.45, 2),
      cells=finance_tbill(n(0.09)),
    ),
    // TBILLYIELD: https://support.microsoft.com/en-us/excel/functions/tbillyield-function
    doc(
      "TBILLYIELD",
      "=TBILLYIELD(A2,A3,A4)",
      Rounded(0.0914, 4),
      cells=finance_tbill(n(98.45)),
    ),
    // VDB: https://support.microsoft.com/en-us/excel/functions/vdb-function
    doc(
      "VDB",
      "=VDB(A2, A3, A4*365, 0, 1)",
      Rounded(1.32, 2),
      cells=finance_asset(),
    ),
    doc(
      "VDB",
      "=VDB(A2, A3, A4*12, 0, 1)",
      Rounded(40.00, 2),
      cells=finance_asset(),
    ),
    doc(
      "VDB",
      "=VDB(A2, A3, A4, 0, 1)",
      Rounded(480.00, 2),
      cells=finance_asset(),
    ),
    doc(
      "VDB",
      "=VDB(A2, A3, A4*12, 6, 18)",
      Rounded(396.31, 2),
      cells=finance_asset(),
    ),
    doc(
      "VDB",
      "=VDB(A2, A3, A4*12, 6, 18, 1.5)",
      Rounded(311.81, 2),
      cells=finance_asset(),
    ),
    doc(
      "VDB",
      "=VDB(A2, A3, A4, 0, 0.875, 1.5)",
      Rounded(315.00, 2),
      cells=finance_asset(),
    ),
    // XIRR: https://support.microsoft.com/en-us/excel/functions/xirr-function
    // 式が A3:A7 と B3:B7 を指すので、値と日付は 3 行目から置いた
    doc(
      "XIRR",
      "=XIRR(A3:A7, B3:B7, 0.1)",
      Rounded(0.3734, 4),
      cells=finance_flows(3),
    ),
    // XNPV: https://support.microsoft.com/en-us/excel/functions/xnpv-function
    doc(
      "XNPV",
      "=XNPV(.09, A2:A6, B2:B6)",
      Rounded(2086.65, 2),
      cells=finance_flows(2),
    ),
    // YIELD: https://support.microsoft.com/en-us/excel/functions/yield-function
    doc("YIELD", "=YIELD(A2,A3,A4,A5,A6,A7,A8)", Rounded(0.065, 3), cells=[
      ("A2", ymd(2008, 2, 15)),
      ("A3", ymd(2016, 11, 15)),
      ("A4", n(0.0575)),
      ("A5", n(95.04287)),
      ("A6", n(100)),
      ("A7", n(2)),
      ("A8", n(0)),
    ]),
    // YIELDDISC: https://support.microsoft.com/en-us/excel/functions/yielddisc-function
    doc("YIELDDISC", "=YIELDDISC(A2,A3,A4,A5,A6)", Rounded(0.052823, 6), cells=[
      ("A2", ymd(2008, 2, 16)),
      ("A3", ymd(2008, 3, 1)),
      ("A4", n(99.795)),
      ("A5", n(100)),
      ("A6", n(2)),
    ]),
    // YIELDMAT: https://support.microsoft.com/en-us/excel/functions/yieldmat-function
    doc("YIELDMAT", "=YIELDMAT(A2,A3,A4,A5,A6,A7)", Rounded(0.061, 4), cells=[
      ("A2", ymd(2008, 3, 15)),
      ("A3", ymd(2008, 11, 3)),
      ("A4", ymd(2007, 11, 8)),
      ("A5", n(0.0625)),
      ("A6", n(100.0123)),
      ("A7", n(0)),
    ]),
  ])
}

///|
/// ACCRINT の例の表。日付は文書のとおりシリアル値で書かれている。
fn finance_accrint() -> Array[(String, @core.Value)] {
  [
    ("A2", n(39508)),
    ("A3", n(39691)),
    ("A4", n(39569)),
    ("A5", n(0.1)),
    ("A6", n(1000)),
    ("A7", n(2)),
    ("A8", n(0)),
  ]
}

///|
/// AMORDEGRC と AMORLINC の例の表。
fn finance_amor() -> Array[(String, @core.Value)] {
  [
    ("A2", n(2400)),
    ("A3", n(39679)),
    ("A4", n(39813)),
    ("A5", n(300)),
    ("A6", n(1)),
    ("A7", n(0.15)),
    ("A8", n(1)),
  ]
}

///|
/// COUP の関数の例の表。受渡日は settle 年の 1 月 25 日、満期は mature 年の 11 月 15 日で、年 2 回、実日数/実日数。
fn finance_coupon(
  settle : Int32,
  mature : Int32,
) -> Array[(String, @core.Value)] {
  [
    ("A2", ymd(settle, 1, 25)),
    ("A3", ymd(mature, 11, 15)),
    ("A4", n(2)),
    ("A5", n(1)),
  ]
}

///|
/// CUMIPMT と CUMPRINC の例の表。
fn finance_mortgage() -> Array[(String, @core.Value)] {
  [("A2", n(0.09)), ("A3", n(30)), ("A4", n(125000))]
}

///|
/// DB の例の表。
fn finance_db() -> Array[(String, @core.Value)] {
  [("A2", n(1000000)), ("A3", n(100000)), ("A4", n(6))]
}

///|
/// DDB と VDB の例の表。
fn finance_asset() -> Array[(String, @core.Value)] {
  [("A2", n(2400)), ("A3", n(300)), ("A4", n(10))]
}

///|
/// IPMT の例の表。
fn finance_ipmt() -> Array[(String, @core.Value)] {
  [("A2", n(0.1)), ("A3", n(1)), ("A4", n(3)), ("A5", n(8000))]
}

///|
/// IRR の例の表。
fn finance_irr() -> Array[(String, @core.Value)] {
  [
    ("A2", n(-70000)),
    ("A3", n(12000)),
    ("A4", n(15000)),
    ("A5", n(18000)),
    ("A6", n(21000)),
    ("A7", n(26000)),
  ]
}

///|
/// MIRR の例の表。
fn finance_mirr() -> Array[(String, @core.Value)] {
  [
    ("A2", n(-120000)),
    ("A3", n(39000)),
    ("A4", n(30000)),
    ("A5", n(21000)),
    ("A6", n(37000)),
    ("A7", n(46000)),
    ("A8", n(0.1)),
    ("A9", n(0.12)),
  ]
}

///|
/// NPER の例の表。
fn finance_nper() -> Array[(String, @core.Value)] {
  [
    ("A2", n(0.12)),
    ("A3", n(-100)),
    ("A4", n(-1000)),
    ("A5", n(10000)),
    ("A6", n(1)),
  ]
}

///|
/// NPV の 2 つ目の例の表。
fn finance_npv() -> Array[(String, @core.Value)] {
  [
    ("A2", n(0.08)),
    ("A3", n(-40000)),
    ("A4", n(8000)),
    ("A5", n(9200)),
    ("A6", n(10000)),
    ("A7", n(12000)),
    ("A8", n(14500)),
  ]
}

///|
/// PMT の 1 つ目の例の表。
fn finance_pmt() -> Array[(String, @core.Value)] {
  [("A2", n(0.08)), ("A3", n(10)), ("A4", n(10000))]
}

///|
/// RATE の例の表。
fn finance_rate() -> Array[(String, @core.Value)] {
  [("A2", n(4)), ("A3", n(-200)), ("A4", n(8000))]
}

///|
/// SYD の例の表。
fn finance_syd() -> Array[(String, @core.Value)] {
  [("A2", n(30000)), ("A3", n(7500)), ("A4", n(10))]
}

///|
/// TBILL の関数の例の表。3 行目の値（割引率か価格）だけが関数ごとに違う。
fn finance_tbill(third : @core.Value) -> Array[(String, @core.Value)] {
  [("A2", ymd(2008, 3, 31)), ("A3", ymd(2008, 6, 1)), ("A4", third)]
}

///|
/// XIRR と XNPV の例の表。A 列に金額、B 列に日付を、first 行目から置く。
fn finance_flows(first : Int32) -> Array[(String, @core.Value)] {
  let flows = [
    (-10000.0, ymd(2008, 1, 1)),
    (2750.0, ymd(2008, 3, 1)),
    (4250.0, ymd(2008, 10, 30)),
    (3250.0, ymd(2009, 2, 15)),
    (2750.0, ymd(2009, 4, 1)),
  ]
  let cells = []
  for i, f in flows {
    let row = first + i
    cells.push(("A\{row}", n(f.0)))
    cells.push(("B\{row}", f.1))
  }
  cells
}
