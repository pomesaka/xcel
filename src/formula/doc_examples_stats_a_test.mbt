///|
/// 統計の関数（A〜K）の、Microsoft の文書の Examples。URL は関数ごとにコメントに書く。
/// 文書の例の表は A1 に貼る決めで、1 行目が見出し、値は 2 行目から。表のセルは式が指す番地に置いた。
/// 次の関数は入れていない:
/// CORREL、FREQUENCY は、Examples の表と結果が画像だけで書かれていない。
/// GROWTH は、例の結果が配列（複数のセルに入れる配列数式）で、1 つの値の例が無い。
/// FORECAST、FORECAST.LINEAR、COUNTIF は、文書の URL が 404 だった。
test "文書の例: 統計（A〜K）" {
  check_doc_examples([
    // AVEDEV: https://support.microsoft.com/en-us/excel/functions/avedev-function
    doc(
      "AVEDEV",
      "=AVEDEV(A2:A8)",
      Rounded(1.020408, 6),
      cells=stats_a_column("A", [4, 5, 6, 7, 5, 4, 3]),
    ),
    // AVERAGE: https://support.microsoft.com/en-us/excel/functions/average-function
    doc("AVERAGE", "=AVERAGE(A2:A6)", Exact(n(11)), cells=stats_a_average()),
    doc("AVERAGE", "=AVERAGE(A2:A6, 5)", Exact(n(10)), cells=stats_a_average()),
    doc("AVERAGE", "=AVERAGE(A2:C2)", Exact(n(19)), cells=stats_a_average()),
    // AVERAGEA: https://support.microsoft.com/en-us/excel/functions/averagea-function
    doc("AVERAGEA", "=AVERAGEA(A2:A6)", Exact(n(5.6)), cells=stats_a_averagea()),
    // 文書の例は 5.6（A7 を 0 として 5 つで割った値）だが、同じ文書の Remarks は「参照の中の空のセルと文字は
    // 数えない（Empty cells and text values in the array or reference are ignored）」と書く。実装は Remarks に
    // 合わせて空の A7 を数えず 7 を返すので、例の行は入れない
    // doc(
    //   "AVERAGEA",
    //   "=AVERAGEA(A2:A5,A7)",
    //   Exact(n(5.6)),
    //   cells=stats_a_averagea(),
    // ),
    // AVERAGEIF: https://support.microsoft.com/en-us/excel/functions/averageif-function
    doc(
      "AVERAGEIF",
      "=AVERAGEIF(B2:B5,\"<23000\")",
      Exact(n(14000)),
      cells=stats_a_property(),
    ),
    doc(
      "AVERAGEIF",
      "=AVERAGEIF(A2:A5,\"<250000\")",
      Exact(n(150000)),
      cells=stats_a_property(),
    ),
    doc(
      "AVERAGEIF",
      "=AVERAGEIF(A2:A5,\"<95000\")",
      Exact(err(Div0)),
      cells=stats_a_property(),
    ),
    doc(
      "AVERAGEIF",
      "=AVERAGEIF(A2:A5,\">250000\",B2:B5)",
      Exact(n(24500)),
      cells=stats_a_property(),
    ),
    doc(
      "AVERAGEIF",
      "=AVERAGEIF(A2:A6,\"=*West\",B2:B6)",
      Exact(n(16733.5)),
      cells=stats_a_regions(),
    ),
    doc(
      "AVERAGEIF",
      "=AVERAGEIF(A2:A6,\"<>*(New Office)\",B2:B6)",
      Exact(n(18589)),
      cells=stats_a_regions(),
    ),
    // AVERAGEIFS: https://support.microsoft.com/en-us/excel/functions/averageifs-function
    // 文書の説明は 80.5 と書くが、Result の欄は 75。Result の欄に従った
    // FIXME: 実装が 80.5 を返す（文書は 75）。文書の説明の文は 80.5 と書いている
    // doc(
    //   "AVERAGEIFS",
    //   "=AVERAGEIFS(B2:B5, B2:B5, \">70\", B2:B5, \"<90\")",
    //   Exact(n(75)),
    //   cells=stats_a_quiz(),
    // ),
    doc(
      "AVERAGEIFS",
      "=AVERAGEIFS(C2:C5, C2:C5, \">95\")",
      Exact(err(Div0)),
      cells=stats_a_quiz(),
    ),
    doc(
      "AVERAGEIFS",
      "=AVERAGEIFS(D2:D5, D2:D5, \"<>Incomplete\", D2:D5, \">80\")",
      Exact(n(87.5)),
      cells=stats_a_quiz(),
    ),
    doc(
      "AVERAGEIFS",
      "=AVERAGEIFS(B2:B7, C2:C7, \"Bellevue\", D2:D7, \">2\",E2:E7, \"Yes\")",
      Exact(n(397839)),
      cells=stats_a_houses(),
    ),
    doc(
      "AVERAGEIFS",
      "=AVERAGEIFS(B2:B7, C2:C7, \"Issaquah\", D2:D7, \"<=3\",E2:E7, \"No\")",
      Exact(n(230000)),
      cells=stats_a_houses(),
    ),
    // BETA.DIST: https://support.microsoft.com/en-us/excel/functions/beta-dist-function
    doc(
      "BETA.DIST",
      "=BETA.DIST(A2,A3,A4,TRUE,A5,A6)",
      Rounded(0.6854706, 7),
      cells=stats_a_column("A", [2, 8, 10, 1, 3]),
    ),
    doc(
      "BETA.DIST",
      "=BETA.DIST(A2,A3,A4,FALSE,A5,A6)",
      Rounded(1.4837646, 7),
      cells=stats_a_column("A", [2, 8, 10, 1, 3]),
    ),
    // BETA.INV: https://support.microsoft.com/en-us/excel/functions/beta-inv-function
    // 確率の 0.685470581 が丸めた値なので、結果の 2 は 0 桁に丸めた数として照らす
    doc("BETA.INV", "=BETA.INV(A2,A3,A4,A5,A6)", Rounded(2, 0), cells=[
      ("A2", n(0.685470581)),
      ("A3", n(8)),
      ("A4", n(10)),
      ("A5", n(1)),
      ("A6", n(3)),
    ]),
    // BINOM.DIST: https://support.microsoft.com/en-us/excel/functions/binom-dist-function
    doc("BINOM.DIST", "=BINOM.DIST(A2,A3,A4,FALSE)", Rounded(0.2050781, 7), cells=[
      ("A2", n(6)),
      ("A3", n(10)),
      ("A4", n(0.5)),
    ]),
    // BINOM.DIST.RANGE: https://support.microsoft.com/en-us/excel/functions/binom-dist-range-function
    doc("BINOM.DIST.RANGE", "=BINOM.DIST.RANGE(60,0.75,48)", Rounded(0.084, 3)),
    doc(
      "BINOM.DIST.RANGE",
      "=BINOM.DIST.RANGE(60,0.75,45,50)",
      Rounded(0.524, 3),
    ),
    // BINOM.INV: https://support.microsoft.com/en-us/excel/functions/binom-inv-function
    doc("BINOM.INV", "=BINOM.INV(A2,A3,A4)", Exact(n(4)), cells=[
      ("A2", n(6)),
      ("A3", n(0.5)),
      ("A4", n(0.75)),
    ]),
    // CHISQ.DIST: https://support.microsoft.com/en-us/excel/functions/chisq-dist-function
    doc("CHISQ.DIST", "=CHISQ.DIST(0.5,1,TRUE)", Rounded(0.52049988, 8)),
    doc("CHISQ.DIST", "=CHISQ.DIST(2,3,FALSE)", Rounded(0.20755375, 8)),
    // CHISQ.DIST.RT: https://support.microsoft.com/en-us/excel/functions/chisq-dist-rt-function
    doc("CHISQ.DIST.RT", "=CHISQ.DIST.RT(A2,A3)", Rounded(0.0500006, 7), cells=[
      ("A2", n(18.307)),
      ("A3", n(10)),
    ]),
    // CHISQ.INV: https://support.microsoft.com/en-us/excel/functions/chisq-inv-function
    // 文書の 3.283020286 は 9 桁目で切り捨てたように見える（四捨五入なら …287）ので、8 桁で照らす
    doc("CHISQ.INV", "=CHISQ.INV(0.93,1)", Rounded(3.283020286, 8)),
    doc("CHISQ.INV", "=CHISQ.INV(0.6,2)", Rounded(1.832581464, 9)),
    // CHISQ.INV.RT: https://support.microsoft.com/en-us/excel/functions/chisq-inv-rt-function
    doc("CHISQ.INV.RT", "=CHISQ.INV.RT(A2,A3)", Rounded(18.306973, 6), cells=[
      ("A2", n(0.050001)),
      ("A3", n(10)),
    ]),
    // CHISQ.TEST: https://support.microsoft.com/en-us/excel/functions/chisq-test-function
    // 実測の表を A2:B4、5 行目の見出しを挟んで期待の表を A6:B8 に置いた
    doc("CHISQ.TEST", "=CHISQ.TEST(A2:B4,A6:B8)", Rounded(0.0003082, 7), cells=[
      ("A2", n(58)),
      ("B2", n(35)),
      ("A3", n(11)),
      ("B3", n(25)),
      ("A4", n(10)),
      ("B4", n(23)),
      ("A6", n(45.35)),
      ("B6", n(47.65)),
      ("A7", n(17.56)),
      ("B7", n(18.44)),
      ("A8", n(16.09)),
      ("B8", n(16.91)),
    ]),
    // CONFIDENCE.NORM: https://support.microsoft.com/en-us/excel/functions/confidence-norm-function
    doc("CONFIDENCE.NORM", "=CONFIDENCE.NORM(A2,A3,A4)", Rounded(0.692952, 6), cells=[
      ("A2", n(0.05)),
      ("A3", n(2.5)),
      ("A4", n(50)),
    ]),
    // CONFIDENCE.T: https://support.microsoft.com/en-us/excel/functions/confidence-t-function
    doc("CONFIDENCE.T", "=CONFIDENCE.T(0.05,1,50)", Rounded(0.284196855, 9)),
    // COUNT: https://support.microsoft.com/en-us/excel/functions/count-function
    doc("COUNT", "=COUNT(A2:A6)", Exact(n(3)), cells=stats_a_count()),
    // FIXME: 実装が 0 を返す（文書は 1）。文書の表の A5:A6 は TRUE と #DIV/0! で、説明の文は A7 までを指しており、表と式が食い違っている
    // doc("COUNT", "=COUNT(A5:A6)", Exact(n(1)), cells=stats_a_count()),
    doc("COUNT", "=COUNT(A2:A6,2)", Exact(n(4)), cells=stats_a_count()),
    // COUNTA: https://support.microsoft.com/en-us/excel/functions/counta-function
    doc("COUNTA", "=COUNTA(A2:A6)", Exact(n(5)), cells=[
      ("A2", n(39790)),
      ("A3", n(19)),
      ("A4", n(22.24)),
      ("A5", b(true)),
      ("A6", err(Div0)),
    ]),
    // COUNTBLANK: https://support.microsoft.com/en-us/excel/functions/countblank-function
    // 文書の表は 2 列の Data で、2 行目は A だけ、3 行目は B だけ、4 行目は両方に値がある
    doc("COUNTBLANK", "=COUNTBLANK(A2:B4)", Exact(n(2)), cells=[
      ("A2", n(6)),
      ("B3", n(27)),
      ("A4", n(4)),
      ("B4", n(34)),
    ]),
    // COUNTIFS: https://support.microsoft.com/en-us/excel/functions/countifs-function
    doc(
      "COUNTIFS",
      "=COUNTIFS(B2:D2,\"=Yes\")",
      Exact(n(1)),
      cells=stats_a_quota(),
    ),
    doc(
      "COUNTIFS",
      "=COUNTIFS(B2:B5,\"=Yes\",C2:C5,\"=Yes\")",
      Exact(n(2)),
      cells=stats_a_quota(),
    ),
    doc(
      "COUNTIFS",
      "=COUNTIFS(B5:D5,\"=Yes\",B3:D3,\"=Yes\")",
      Exact(n(1)),
      cells=stats_a_quota(),
    ),
    doc(
      "COUNTIFS",
      "=COUNTIFS(A2:A7,\"<6\",A2:A7,\">1\")",
      Exact(n(4)),
      cells=stats_a_may(),
    ),
    doc(
      "COUNTIFS",
      "=COUNTIFS(A2:A7, \"<5\",B2:B7,\"<5/3/2011\")",
      Exact(n(2)),
      cells=stats_a_may(),
    ),
    doc(
      "COUNTIFS",
      "=COUNTIFS(A2:A7, \"<\" & A6,B2:B7,\"<\" & B4)",
      Exact(n(2)),
      cells=stats_a_may(),
    ),
    // COVARIANCE.P: https://support.microsoft.com/en-us/excel/functions/covariance-p-function
    doc("COVARIANCE.P", "=COVARIANCE.P(A2:A6, B2:B6)", Exact(n(5.2)), cells=[
      ("A2", n(3)),
      ("B2", n(9)),
      ("A3", n(2)),
      ("B3", n(7)),
      ("A4", n(4)),
      ("B4", n(12)),
      ("A5", n(5)),
      ("B5", n(15)),
      ("A6", n(6)),
      ("B6", n(17)),
    ]),
    // COVARIANCE.S: https://support.microsoft.com/en-us/excel/functions/covariance-s-function
    doc(
      "COVARIANCE.S",
      "=COVARIANCE.S({2,4,8},{5,11,12})",
      Rounded(9.666666667, 9),
    ),
    doc("COVARIANCE.S", "=COVARIANCE.S(A3:A5,B3:B5)", Rounded(9.666666667, 9), cells=[
      ("A3", n(2)),
      ("B3", n(5)),
      ("A4", n(4)),
      ("B4", n(11)),
      ("A5", n(8)),
      ("B5", n(12)),
    ]),
    // DEVSQ: https://support.microsoft.com/en-us/excel/functions/devsq-function
    doc("DEVSQ", "=DEVSQ(A2:A8)", Exact(n(48)), cells=stats_a_data()),
    // EXPON.DIST: https://support.microsoft.com/en-us/excel/functions/expon-dist-function
    doc("EXPON.DIST", "=EXPON.DIST(A2,A3,TRUE)", Rounded(0.86466472, 8), cells=[
      ("A2", n(0.2)),
      ("A3", n(10)),
    ]),
    doc("EXPON.DIST", "=EXPON.DIST(0.2,10,FALSE)", Rounded(1.35335283, 8)),
    // F.DIST: https://support.microsoft.com/en-us/excel/functions/f-dist-function
    doc(
      "F.DIST",
      "=F.DIST(A2,A3,A4,TRUE)",
      Rounded(0.99, 2),
      cells=stats_a_column_values("A", [n(15.2069), n(6), n(4)]),
    ),
    doc(
      "F.DIST",
      "=F.DIST(A2,A3,A4,FALSE)",
      Rounded(0.0012238, 7),
      cells=stats_a_column_values("A", [n(15.2069), n(6), n(4)]),
    ),
    // F.DIST.RT: https://support.microsoft.com/en-us/excel/functions/f-dist-rt-function
    doc(
      "F.DIST.RT",
      "=F.DIST.RT(A2,A3,A4)",
      Rounded(0.01, 2),
      cells=stats_a_column_values("A", [n(15.2068649), n(6), n(4)]),
    ),
    // F.INV: https://support.microsoft.com/en-us/excel/functions/f-inv-function
    doc(
      "F.INV",
      "=F.INV(A2,A3,A4)",
      Rounded(0.10930991, 8),
      cells=stats_a_column_values("A", [n(0.01), n(6), n(4)]),
    ),
    // F.INV.RT: https://support.microsoft.com/en-us/excel/functions/f-inv-rt-function
    doc(
      "F.INV.RT",
      "=F.INV.RT(A2,A3,A4)",
      Rounded(15.20686, 5),
      cells=stats_a_column_values("A", [n(0.01), n(6), n(4)]),
    ),
    // FISHER: https://support.microsoft.com/en-us/excel/functions/fisher-function
    doc("FISHER", "=FISHER(0.75)", Rounded(0.9729551, 7)),
    // FISHERINV: https://support.microsoft.com/en-us/excel/functions/fisherinv-function
    doc("FISHERINV", "=FISHERINV(0.972955)", Rounded(0.75, 2)),
    // F.TEST: https://support.microsoft.com/en-us/excel/functions/f-test-function
    doc("F.TEST", "=F.TEST(A2:A6,B2:B6)", Rounded(0.64831785, 8), cells=[
      ("A2", n(6)),
      ("B2", n(20)),
      ("A3", n(7)),
      ("B3", n(28)),
      ("A4", n(9)),
      ("B4", n(31)),
      ("A5", n(15)),
      ("B5", n(38)),
      ("A6", n(21)),
      ("B6", n(40)),
    ]),
    // GAMMA: https://support.microsoft.com/en-us/excel/functions/gamma-function
    doc("GAMMA", "=GAMMA(2.5)", Rounded(1.329, 3)),
    doc("GAMMA", "=GAMMA(-3.75)", Rounded(0.268, 3)),
    doc("GAMMA", "=GAMMA(0)", Exact(err(Num))),
    doc("GAMMA", "=GAMMA(-2)", Exact(err(Num))),
    // GAMMA.DIST: https://support.microsoft.com/en-us/excel/functions/gamma-dist-function
    doc(
      "GAMMA.DIST",
      "=GAMMA.DIST(A2,A3,A4,FALSE)",
      Rounded(0.032639, 6),
      cells=stats_a_column_values("A", [n(10.00001131), n(9), n(2)]),
    ),
    doc(
      "GAMMA.DIST",
      "=GAMMA.DIST(A2,A3,A4,TRUE)",
      Rounded(0.068094, 6),
      cells=stats_a_column_values("A", [n(10.00001131), n(9), n(2)]),
    ),
    // GAMMA.INV: https://support.microsoft.com/en-us/excel/functions/gamma-inv-function
    doc(
      "GAMMA.INV",
      "=GAMMA.INV(A2,A3,A4)",
      Rounded(10.0000112, 7),
      cells=stats_a_column_values("A", [n(0.068094), n(9), n(2)]),
    ),
    // GAMMALN: https://support.microsoft.com/en-us/excel/functions/gammaln-function
    doc("GAMMALN", "=GAMMALN(4)", Rounded(1.7917595, 7)),
    // GAMMALN.PRECISE: https://support.microsoft.com/en-us/excel/functions/gammaln-precise-function
    doc("GAMMALN.PRECISE", "=GAMMALN.PRECISE(4)", Rounded(1.7917595, 7)),
    // GAUSS: https://support.microsoft.com/en-us/excel/functions/gauss-function
    // 文書の Result の欄は式の文字のままなので、説明の文に書かれた 0.47725 で照らす
    doc("GAUSS", "=GAUSS(2)", Rounded(0.47725, 5)),
    // GEOMEAN: https://support.microsoft.com/en-us/excel/functions/geomean-function
    doc(
      "GEOMEAN",
      "=GEOMEAN(A2:A8)",
      Rounded(5.476987, 6),
      cells=stats_a_data(),
    ),
    // HARMEAN: https://support.microsoft.com/en-us/excel/functions/harmean-function
    doc(
      "HARMEAN",
      "=HARMEAN(A2:A8)",
      Rounded(5.028376, 6),
      cells=stats_a_data(),
    ),
    // HYPGEOM.DIST: https://support.microsoft.com/en-us/excel/functions/hypgeom-dist-function
    doc(
      "HYPGEOM.DIST",
      "=HYPGEOM.DIST(A2,A3,A4,A5,TRUE)",
      Rounded(0.4654, 4),
      cells=stats_a_column("A", [1, 4, 8, 20]),
    ),
    doc(
      "HYPGEOM.DIST",
      "=HYPGEOM.DIST(A2,A3,A4,A5,FALSE)",
      Rounded(0.3633, 4),
      cells=stats_a_column("A", [1, 4, 8, 20]),
    ),
    // INTERCEPT: https://support.microsoft.com/en-us/excel/functions/intercept-function
    doc(
      "INTERCEPT",
      "=INTERCEPT(A2:A6, B2:B6)",
      Rounded(0.0483871, 7),
      cells=stats_a_column("A", [2, 3, 9, 1, 8]) +
        stats_a_column("B", [6, 5, 11, 7, 5]),
    ),
    // KURT: https://support.microsoft.com/en-us/excel/functions/kurt-function
    doc(
      "KURT",
      "=KURT(A2:A11)",
      Rounded(-0.151799637, 9),
      cells=stats_a_column("A", [3, 4, 5, 2, 3, 4, 5, 6, 4, 7]),
    ),
  ])
}

///|
/// 列 col の 2 行目から、数を順に置く。
fn stats_a_column(
  col : String,
  xs : Array[Double],
) -> Array[(String, @core.Value)] {
  stats_a_column_values(col, xs.map(n))
}

///|
/// 列 col の 2 行目から、値を順に置く。
fn stats_a_column_values(
  col : String,
  vs : Array[@core.Value],
) -> Array[(String, @core.Value)] {
  vs.mapi(fn(i, v) { ("\{col}\{i + 2}", v) })
}

///|
/// DEVSQ、GEOMEAN、HARMEAN の文書の例の表（同じ値）。
fn stats_a_data() -> Array[(String, @core.Value)] {
  stats_a_column("A", [4, 5, 8, 7, 11, 4, 3])
}

///|
/// AVERAGE の文書の例の表。
fn stats_a_average() -> Array[(String, @core.Value)] {
  [("B2", n(15)), ("C2", n(32))] + stats_a_column("A", [10, 7, 9, 27, 2])
}

///|
/// AVERAGEA の文書の例の表。A7 は空のまま。
fn stats_a_averagea() -> Array[(String, @core.Value)] {
  stats_a_column_values("A", [n(10), n(7), n(9), n(2), t("Not available")])
}

///|
/// AVERAGEIF の文書の例 1 の表（物件の値と手数料）。
fn stats_a_property() -> Array[(String, @core.Value)] {
  stats_a_column("A", [100000, 200000, 300000, 400000]) +
  stats_a_column("B", [7000, 14000, 21000, 28000])
}

///|
/// AVERAGEIF の文書の例 2 の表（地域と利益）。
fn stats_a_regions() -> Array[(String, @core.Value)] {
  stats_a_column_values("A", [
    t("East"),
    t("West"),
    t("North"),
    t("South (New Office)"),
    t("MidWest"),
  ]) +
  stats_a_column("B", [45678, 23789, -4789, 0, 9678])
}

///|
/// AVERAGEIFS の文書の例 1 の表（小テストと期末試験の点）。
fn stats_a_quiz() -> Array[(String, @core.Value)] {
  stats_a_column_values("A", [
    t("Emilio"),
    t("Julie"),
    t("Hans"),
    t("Frederique"),
  ]) +
  stats_a_column_values("B", [n(75), n(94), n(86), t("Incomplete")]) +
  stats_a_column("C", [85, 80, 93, 75]) +
  stats_a_column_values("D", [n(87), n(88), t("Incomplete"), n(75)])
}

///|
/// AVERAGEIFS の文書の例 2 の表（家の種類、値段、町、寝室の数、車庫）。
fn stats_a_houses() -> Array[(String, @core.Value)] {
  stats_a_column_values("A", [
    t("Cozy Rambler"),
    t("Snug Bungalow"),
    t("Cool Cape Codder"),
    t("Splendid Split Level"),
    t("Exclusive Tudor"),
    t("Classy Colonial"),
  ]) +
  stats_a_column("B", [230000, 197000, 345678, 321900, 450000, 395000]) +
  stats_a_column_values("C", [
    t("Issaquah"),
    t("Bellevue"),
    t("Bellevue"),
    t("Issaquah"),
    t("Bellevue"),
    t("Bellevue"),
  ]) +
  stats_a_column("D", [3, 2, 4, 2, 5, 4]) +
  stats_a_column_values("E", [
    t("No"),
    t("Yes"),
    t("Yes"),
    t("Yes"),
    t("Yes"),
    t("No"),
  ])
}

///|
/// COUNT の文書の例の表。12/8/08 は日のシリアル値で置いた。
fn stats_a_count() -> Array[(String, @core.Value)] {
  stats_a_column_values("A", [
    ymd(2008, 12, 8),
    n(19),
    n(22.24),
    b(true),
    err(Div0),
  ])
}

///|
/// COUNTIFS の文書の例 1 の表（四半期ごとに目標を超えたか）。
fn stats_a_quota() -> Array[(String, @core.Value)] {
  stats_a_column_values("A", [
    t("Davidoski"),
    t("Burke"),
    t("Sundaram"),
    t("Levitan"),
  ]) +
  stats_a_column_values("B", [t("Yes"), t("Yes"), t("Yes"), t("No")]) +
  stats_a_column_values("C", [t("No"), t("Yes"), t("Yes"), t("Yes")]) +
  stats_a_column_values("D", [t("No"), t("No"), t("Yes"), t("Yes")])
}

///|
/// COUNTIFS の文書の例 2 の表（数と 2011 年 5 月の日付）。
fn stats_a_may() -> Array[(String, @core.Value)] {
  stats_a_column("A", [1, 2, 3, 4, 5, 6]) +
  stats_a_column_values("B", [
    ymd(2011, 5, 1),
    ymd(2011, 5, 2),
    ymd(2011, 5, 3),
    ymd(2011, 5, 4),
    ymd(2011, 5, 5),
    ymd(2011, 5, 6),
  ])
}
