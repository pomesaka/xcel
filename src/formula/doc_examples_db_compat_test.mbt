///|
/// データベースの関数の、Microsoft の文書の Examples。URL は関数ごとにコメントに書く。
/// 文書の例の表は A1 に貼る決めで、1〜3 行目が条件の範囲、その下がデータベース。
/// ページによって、データベースが 4 行目から始まるもの（db_trees(4)）と、4 行目が空で 5 行目から始まるもの（db_trees(5)）がある。
/// 条件のセルの ="=Apple" は、文字の "=Apple" として置いた。
/// 利益の列は、ページによって 76.8 と書くものと $77 と書くものがあり、ページに書かれたほうを置いた。
/// 次の例は入れていない:
/// DAVERAGE と DCOUNTA の条件の書き方の例（Salesperson の表）は、Result の列に式の文字が書かれ、値が説明の文にしか無い。
test "文書の例: データベース" {
  check_doc_examples([
    // DAVERAGE: https://support.microsoft.com/en-us/excel/functions/daverage-function
    doc(
      "DAVERAGE",
      "=DAVERAGE(A4:E10, \"Yield\", A1:B2)",
      Exact(n(12)),
      cells=db_trees(4, pear_profit=76.8),
    ),
    doc(
      "DAVERAGE",
      "=DAVERAGE(A4:E10, 3, A4:E10)",
      Exact(n(13)),
      cells=db_trees(4, pear_profit=76.8),
    ),
    // DCOUNT: https://support.microsoft.com/en-us/excel/functions/dcount-function
    // この例だけ、8 行目の Age が N/A、10 行目が Apple 12 11 6 $45 の表
    doc(
      "DCOUNT",
      "=DCOUNT(A4:E10, \"Age\", A1:F2)",
      Exact(n(1)),
      cells=db_dcount(),
    ),
    // DCOUNTA: https://support.microsoft.com/en-us/excel/functions/dcounta-function
    doc(
      "DCOUNTA",
      "=DCOUNTA(A4:E10, \"Profit\", A1:F2)",
      Exact(n(1)),
      cells=db_trees(4, pear_profit=76.8),
    ),
    // DGET: https://support.microsoft.com/en-us/excel/functions/dget-function
    // この例だけ、A3 が ="Pear"、B3 が >12 の条件
    doc(
      "DGET",
      "=DGET(A4:E10, \"Yield\", A1:A3)",
      Exact(err(Num)),
      cells=db_dget(),
    ),
    doc(
      "DGET",
      "=DGET(A4:E10, \"Yield\", A1:F3)",
      Exact(n(10)),
      cells=db_dget(),
    ),
    // DMAX: https://support.microsoft.com/en-us/excel/functions/dmax-function
    doc(
      "DMAX",
      "=DMAX(A5:E11, \"Profit\", A1:F3)",
      Rounded(96, 0),
      cells=db_trees(5),
    ),
    // DMIN: https://support.microsoft.com/en-us/excel/functions/dmin-function
    doc(
      "DMIN",
      "=DMIN(A5:E11, \"Profit\", A1:F3)",
      Rounded(75, 0),
      cells=db_trees(5),
    ),
    // DPRODUCT: https://support.microsoft.com/en-us/excel/functions/dproduct-function
    // 文書の Result は $800 と通貨の形で書かれている
    doc(
      "DPRODUCT",
      "=DPRODUCT(A5:E11, \"Yield\", A1:F3)",
      Exact(n(800)),
      cells=db_trees(5),
    ),
    // DSTDEV: https://support.microsoft.com/en-us/excel/functions/dstdev-function
    doc(
      "DSTDEV",
      "=DSTDEV(A5:E11, \"Yield\", A1:A3)",
      Rounded(2.96648, 5),
      cells=db_trees(5),
    ),
    // DSTDEVP: https://support.microsoft.com/en-us/excel/functions/dstdevp-function
    doc(
      "DSTDEVP",
      "=DSTDEVP(A5:E11, \"Yield\", A1:A3)",
      Rounded(2.6532998, 7),
      cells=db_trees(5),
    ),
    // DSUM: https://support.microsoft.com/en-us/excel/functions/dsum-function
    doc(
      "DSUM",
      "=DSUM(A5:E11,\"Profit\",A1:A2)",
      Rounded(225, 0),
      cells=db_trees(5),
    ),
    doc(
      "DSUM",
      "=DSUM(A5:E11,\"Profit\", A1:F3)",
      Rounded(248, 0),
      cells=db_trees(5),
    ),
    // DVAR: https://support.microsoft.com/en-us/excel/functions/dvar-function
    doc(
      "DVAR",
      "=DVAR(A4:E10, \"Yield\", A1:A3)",
      Exact(n(8.8)),
      cells=db_trees(4),
    ),
    // DVARP: https://support.microsoft.com/en-us/excel/functions/dvarp-function
    // 実装は 7.040000000000001 を返す。浮動小数の誤差なので、文書の 7.04 の桁で照らす
    doc(
      "DVARP",
      "=DVARP(A4:E10, \"Yield\", A1:A3)",
      Rounded(7.04, 2),
      cells=db_trees(4),
    ),
  ])
}

///|
/// 条件の範囲（A1:F3）。A2 は Apple で高さが 10 より大きく 16 より小さい、A3 は Pear。
fn db_criteria(pear : String) -> Array[(String, @core.Value)] {
  [
    ("A1", t("Tree")),
    ("B1", t("Height")),
    ("C1", t("Age")),
    ("D1", t("Yield")),
    ("E1", t("Profit")),
    ("F1", t("Height")),
    ("A2", t("=Apple")),
    ("B2", t(">10")),
    ("F2", t("<16")),
    ("A3", t(pear)),
  ]
}

///|
/// 条件の範囲と、top 行目から始まる木のデータベース（見出しと 6 行）。
fn db_trees(
  top : Int32,
  pear_profit~ : Double = 77,
) -> Array[(String, @core.Value)] {
  db_table(top, db_criteria("=Pear"), [
    [t("Apple"), n(18), n(20), n(14), n(105)],
    [t("Pear"), n(12), n(12), n(10), n(96)],
    [t("Cherry"), n(13), n(14), n(9), n(105)],
    [t("Apple"), n(14), n(15), n(10), n(75)],
    [t("Pear"), n(9), n(8), n(8), n(pear_profit)],
    [t("Apple"), n(8), n(9), n(6), n(45)],
  ])
}

///|
/// DCOUNT の文書の表。8 行目の Age が N/A、10 行目の値が違う。
fn db_dcount() -> Array[(String, @core.Value)] {
  db_table(4, db_criteria("=Pear"), [
    [t("Apple"), n(18), n(20), n(14), n(105)],
    [t("Pear"), n(12), n(12), n(10), n(96)],
    [t("Cherry"), n(13), n(14), n(9), n(105)],
    [t("Apple"), n(14), t("N/A"), n(10), n(75)],
    [t("Pear"), n(9), n(8), n(8), n(77)],
    [t("Apple"), n(12), n(11), n(6), n(45)],
  ])
}

///|
/// DGET の文書の表。A3 が Pear、B3 が >12 の条件。
fn db_dget() -> Array[(String, @core.Value)] {
  let cells = db_trees(4)
  cells.push(("B3", t(">12")))
  cells.map(c => if c.0 == "A3" { ("A3", t("Pear")) } else { c })
}

///|
/// 条件のセルと、top 行目の見出しから下のデータベースのセル。
fn db_table(
  top : Int32,
  criteria : Array[(String, @core.Value)],
  rows : Array[Array[@core.Value]],
) -> Array[(String, @core.Value)] {
  let cols = ["A", "B", "C", "D", "E"]
  let cells = criteria.copy()
  let head = ["Tree", "Height", "Age", "Yield", "Profit"]
  for i, h in head {
    cells.push(("\{cols[i]}\{top}", t(h)))
  }
  for r, row in rows {
    for i, v in row {
      cells.push(("\{cols[i]}\{top + 1 + r}", v))
    }
  }
  cells
}

///|
/// 互換性の関数の、Microsoft の文書の Examples。URL は関数ごとにコメントに書く。
/// 文書の例の表は A1 に貼る決めで、1 行目が見出し、値は 2 行目から。番地はページに無く、式が指す番地から決めた。
/// 次の関数は入れていない:
/// PERCENTILE は、例のデータと結果が画像だけで書かれていない。
test "文書の例: 互換" {
  check_doc_examples([
    // BETADIST: https://support.microsoft.com/en-us/excel/functions/betadist-function
    doc(
      "BETADIST",
      "=BETADIST(A2,A3,A4,A5,A6)",
      Rounded(0.6854706, 7),
      cells=compat_column(2, [2, 8, 10, 1, 3]),
    ),
    // BETAINV: https://support.microsoft.com/en-us/excel/functions/betainv-function
    doc(
      "BETAINV",
      "=BETAINV(A2,A3,A4,A5,A6)",
      Rounded(2, 0),
      cells=compat_column(2, [0.685470581, 8, 10, 1, 3]),
    ),
    // BINOMDIST: https://support.microsoft.com/en-us/excel/functions/binomdist-function
    doc(
      "BINOMDIST",
      "=BINOMDIST(A2,A3,A4,FALSE)",
      Rounded(0.2050781, 7),
      cells=compat_column(2, [6, 10, 0.5]),
    ),
    // CEILING: https://support.microsoft.com/en-us/excel/functions/ceiling-function
    doc("CEILING", "=CEILING(2.5, 1)", Exact(n(3))),
    doc("CEILING", "=CEILING(-2.5, -2)", Exact(n(-4))),
    doc("CEILING", "=CEILING(-2.5, 2)", Exact(n(-2))),
    doc("CEILING", "=CEILING(1.5, 0.1)", Exact(n(1.5))),
    doc("CEILING", "=CEILING(0.234, 0.01)", Exact(n(0.24))),
    // CHIDIST: https://support.microsoft.com/en-us/excel/functions/chidist-function
    doc(
      "CHIDIST",
      "=CHIDIST(A2,A3)",
      Rounded(0.0500006, 7),
      cells=compat_column(2, [18.307, 10]),
    ),
    // CHIINV: https://support.microsoft.com/en-us/excel/functions/chiinv-function
    doc(
      "CHIINV",
      "=CHIINV(A2,A3)",
      Rounded(18.306973, 6),
      cells=compat_column(2, [0.050001, 10]),
    ),
    // CHITEST: https://support.microsoft.com/en-us/excel/functions/chitest-function
    // 実際の値は A2:B4、期待の値は 5 行目の見出しの下の A6:B8
    doc(
      "CHITEST",
      "=CHITEST(A2:B4,A6:B8)",
      Rounded(0.0003082, 7),
      cells=compat_pairs(2, [(58, 35), (11, 25), (10, 23)]) +
        compat_pairs(6, [(45.35, 47.65), (17.56, 18.44), (16.09, 16.91)]),
    ),
    // CONFIDENCE: https://support.microsoft.com/en-us/excel/functions/confidence-function
    doc(
      "CONFIDENCE",
      "=CONFIDENCE(A2,A3,A4)",
      Rounded(0.692951912, 9),
      cells=compat_column(2, [0.05, 2.5, 50]),
    ),
    // COVAR: https://support.microsoft.com/en-us/excel/functions/covar-function
    doc(
      "COVAR",
      "=COVAR(A2:A6, B2:B6)",
      Exact(n(5.2)),
      cells=compat_pairs(2, [(3, 9), (2, 7), (4, 12), (5, 15), (6, 17)]),
    ),
    // CRITBINOM: https://support.microsoft.com/en-us/excel/functions/critbinom-function
    doc(
      "CRITBINOM",
      "=CRITBINOM(A2,A3,A4)",
      Exact(n(4)),
      cells=compat_column(2, [6, 0.5, 0.75]),
    ),
    // EXPONDIST: https://support.microsoft.com/en-us/excel/functions/expondist-function
    doc(
      "EXPONDIST",
      "=EXPONDIST(A2,A3,TRUE)",
      Rounded(0.86466472, 8),
      cells=compat_column(2, [0.2, 10]),
    ),
    doc("EXPONDIST", "=EXPONDIST(0.2,10,FALSE)", Rounded(1.35335283, 8)),
    // FDIST: https://support.microsoft.com/en-us/excel/functions/fdist-function
    doc(
      "FDIST",
      "=FDIST(A2,A3,A4)",
      Rounded(0.01, 2),
      cells=compat_column(2, [15.20686486, 6, 4]),
    ),
    // FINV: https://support.microsoft.com/en-us/excel/functions/finv-function
    doc(
      "FINV",
      "=FINV(A2,A3,A4)",
      Rounded(15.206865, 6),
      cells=compat_column(2, [0.01, 6, 4]),
    ),
    // FLOOR: https://support.microsoft.com/en-us/excel/functions/floor-function
    doc("FLOOR", "=FLOOR(3.7,2)", Exact(n(2))),
    doc("FLOOR", "=FLOOR(-2.5,-2)", Exact(n(-2))),
    doc("FLOOR", "=FLOOR(2.5,-2)", Exact(err(Num))),
    doc("FLOOR", "=FLOOR(1.58,0.1)", Exact(n(1.5))),
    doc("FLOOR", "=FLOOR(0.234,0.01)", Exact(n(0.23))),
    // FTEST: https://support.microsoft.com/en-us/excel/functions/ftest-function
    doc(
      "FTEST",
      "=FTEST(A2:A6,B2:B6)",
      Rounded(0.64831785, 8),
      cells=compat_pairs(2, [(6, 20), (7, 28), (9, 31), (15, 38), (21, 40)]),
    ),
    // GAMMADIST: https://support.microsoft.com/en-us/excel/functions/gammadist-function
    doc(
      "GAMMADIST",
      "=GAMMADIST(A2,A3,A4,FALSE)",
      Rounded(0.032639, 6),
      cells=compat_column(2, [10.00001131, 9, 2]),
    ),
    doc(
      "GAMMADIST",
      "=GAMMADIST(A2,A3,A4,TRUE)",
      Rounded(0.068094, 6),
      cells=compat_column(2, [10.00001131, 9, 2]),
    ),
    // GAMMAINV: https://support.microsoft.com/en-us/excel/functions/gammainv-function
    doc(
      "GAMMAINV",
      "=GAMMAINV(A2,A3,A4)",
      Rounded(10.0000112, 7),
      cells=compat_column(2, [0.068094, 9, 2]),
    ),
    // HYPGEOMDIST: https://support.microsoft.com/en-us/excel/functions/hypgeomdist-function
    doc(
      "HYPGEOMDIST",
      "=HYPGEOMDIST(A2,A3,A4,A5)",
      Rounded(0.3633, 4),
      cells=compat_column(2, [1, 4, 8, 20]),
    ),
    // LOGINV: https://support.microsoft.com/en-us/excel/functions/loginv-function
    doc(
      "LOGINV",
      "=LOGINV(A2, A3, A4)",
      Rounded(4.0000252, 7),
      cells=compat_column(2, [0.039084, 3.5, 1.2]),
    ),
    // LOGNORMDIST: https://support.microsoft.com/en-us/excel/functions/lognormdist-function
    doc(
      "LOGNORMDIST",
      "=LOGNORMDIST(A2,A3,A4)",
      Rounded(0.0390836, 7),
      cells=compat_column(2, [4, 3.5, 1.2]),
    ),
    // MODE: https://support.microsoft.com/en-us/excel/functions/mode-function
    doc(
      "MODE",
      "=MODE(A2:A7)",
      Exact(n(4)),
      cells=compat_column(2, [5.6, 4, 4, 3, 2, 4]),
    ),
    // NEGBINOMDIST: https://support.microsoft.com/en-us/excel/functions/negbinomdist-function
    doc(
      "NEGBINOMDIST",
      "=NEGBINOMDIST(A2,A3,A4)",
      Rounded(0.05504866, 8),
      cells=compat_column(2, [10, 5, 0.25]),
    ),
    // NORMDIST: https://support.microsoft.com/en-us/excel/functions/normdist-function
    doc(
      "NORMDIST",
      "=NORMDIST(A2,A3,A4,TRUE)",
      Rounded(0.9087888, 7),
      cells=compat_column(2, [42, 40, 1.5]),
    ),
    doc(
      "NORMDIST",
      "=NORMDIST(A2,A3,A4,FALSE)",
      Rounded(0.10934, 5),
      cells=compat_column(2, [42, 40, 1.5]),
    ),
    // NORMINV: https://support.microsoft.com/en-us/excel/functions/norminv-function
    doc(
      "NORMINV",
      "=NORMINV(A2,A3,A4)",
      Rounded(42.000002, 6),
      cells=compat_column(2, [0.908789, 40, 1.5]),
    ),
    // NORMSDIST: https://support.microsoft.com/en-us/excel/functions/normsdist-function
    doc("NORMSDIST", "=NORMSDIST(1.333333)", Rounded(0.908788726, 9)),
    // NORMSINV: https://support.microsoft.com/en-us/excel/functions/normsinv-function
    doc("NORMSINV", "=NORMSINV(0.9088)", Rounded(1.3334, 4)),
    // PERCENTRANK: https://support.microsoft.com/en-us/excel/functions/percentrank-function
    // 結果は桁数の既定の 3 桁で切り捨てた値なので、そのままの値で比べる
    doc(
      "PERCENTRANK",
      "=PERCENTRANK(A2:A11,2)",
      Exact(n(0.333)),
      cells=compat_percentrank(),
    ),
    doc(
      "PERCENTRANK",
      "=PERCENTRANK(A2:A11,4)",
      Exact(n(0.555)),
      cells=compat_percentrank(),
    ),
    doc(
      "PERCENTRANK",
      "=PERCENTRANK(A2:A11,8)",
      Exact(n(0.666)),
      cells=compat_percentrank(),
    ),
    doc(
      "PERCENTRANK",
      "=PERCENTRANK(A2:A11,5)",
      Exact(n(0.583)),
      cells=compat_percentrank(),
    ),
    // POISSON: https://support.microsoft.com/en-us/excel/functions/poisson-function
    doc(
      "POISSON",
      "=POISSON(A2,A3,TRUE)",
      Rounded(0.124652, 6),
      cells=compat_column(2, [2, 5]),
    ),
    doc(
      "POISSON",
      "=POISSON(A2,A3,FALSE)",
      Rounded(0.084224, 6),
      cells=compat_column(2, [2, 5]),
    ),
    // QUARTILE: https://support.microsoft.com/en-us/excel/functions/quartile-function
    doc(
      "QUARTILE",
      "=QUARTILE(A2:A9,1)",
      Exact(n(3.5)),
      cells=compat_column(2, [1, 2, 4, 7, 8, 9, 10, 12]),
    ),
    // RANK: https://support.microsoft.com/en-us/excel/functions/rank-function
    doc(
      "RANK",
      "=RANK(A3,A2:A6,1)",
      Exact(n(3)),
      cells=compat_column(2, [7, 3.5, 3.5, 1, 2]),
    ),
    doc(
      "RANK",
      "=RANK(A2,A2:A6,1)",
      Exact(n(5)),
      cells=compat_column(2, [7, 3.5, 3.5, 1, 2]),
    ),
    // STDEV: https://support.microsoft.com/en-us/excel/functions/stdev-function
    // 表は A1 が Data、A2 が Strength の見出しで、値は 3 行目から
    doc(
      "STDEV",
      "=STDEV(A3:A12)",
      Rounded(27.46392, 5),
      cells=compat_column(3, compat_strength()),
    ),
    // STDEVP: https://support.microsoft.com/en-us/excel/functions/stdevp-function
    // 説明の文は 26.0546 と書くが、Result の列の 26.05456 に従う
    doc(
      "STDEVP",
      "=STDEVP(A3:A12)",
      Rounded(26.05456, 5),
      cells=compat_column(3, compat_strength()),
    ),
    // TDIST: https://support.microsoft.com/en-us/excel/functions/tdist-function
    // 文書の Result は百分率で 5.46% と 2.73%
    doc(
      "TDIST",
      "=TDIST(A2,A3,2)",
      Rounded(0.0546, 4),
      cells=compat_column(2, [1.959999998, 60]),
    ),
    doc(
      "TDIST",
      "=TDIST(A2,A3,1)",
      Rounded(0.0273, 4),
      cells=compat_column(2, [1.959999998, 60]),
    ),
    // TINV: https://support.microsoft.com/en-us/excel/functions/tinv-function
    doc(
      "TINV",
      "=TINV(A2,A3)",
      Rounded(1.96, 2),
      cells=compat_column(2, [0.05464, 60]),
    ),
    // TTEST: https://support.microsoft.com/en-us/excel/functions/ttest-function
    doc(
      "TTEST",
      "=TTEST(A2:A10,B2:B10,2,1)",
      Rounded(0.19602, 5),
      cells=compat_pairs(2, [
        (3, 6),
        (4, 19),
        (5, 3),
        (8, 2),
        (9, 14),
        (1, 4),
        (2, 5),
        (4, 17),
        (5, 1),
      ]),
    ),
    // VAR: https://support.microsoft.com/en-us/excel/functions/var-function
    doc(
      "VAR",
      "=VAR(A2:A11)",
      Rounded(754.2667, 4),
      cells=compat_column(2, compat_strength()),
    ),
    // VARP: https://support.microsoft.com/en-us/excel/functions/varp-function
    doc(
      "VARP",
      "=VARP(A2:A11)",
      Rounded(678.84, 2),
      cells=compat_column(2, compat_strength()),
    ),
    doc(
      "VARP",
      "=VAR(A2:A11)",
      Rounded(754.27, 2),
      cells=compat_column(2, compat_strength()),
    ),
    // WEIBULL: https://support.microsoft.com/en-us/excel/functions/weibull-function
    doc(
      "WEIBULL",
      "=WEIBULL(A2,A3,A4,TRUE)",
      Rounded(0.929581, 6),
      cells=compat_column(2, [105, 20, 100]),
    ),
    doc(
      "WEIBULL",
      "=WEIBULL(A2,A3,A4,FALSE)",
      Rounded(0.035589, 6),
      cells=compat_column(2, [105, 20, 100]),
    ),
    // ZTEST: https://support.microsoft.com/en-us/excel/functions/ztest-function
    doc("ZTEST", "=ZTEST(A2:A11,4)", Rounded(0.090574, 6), cells=compat_ztest()),
    doc(
      "ZTEST",
      "=2 * MIN(ZTEST(A2:A11,4), 1 - ZTEST(A2:A11,4))",
      Rounded(0.181148, 6),
      cells=compat_ztest(),
    ),
    doc("ZTEST", "=ZTEST(A2:A11,6)", Rounded(0.863043, 6), cells=compat_ztest()),
    doc(
      "ZTEST",
      "=2 * MIN(ZTEST(A2:A11,6), 1 - ZTEST(A2:A11,6))",
      Rounded(0.273913, 6),
      cells=compat_ztest(),
    ),
  ])
}

///|
/// A 列の start 行目から下に数を置く。
fn compat_column(
  start : Int32,
  xs : Array[Double],
) -> Array[(String, @core.Value)] {
  xs.mapi((i, x) => ("A\{start + i}", n(x)))
}

///|
/// A 列と B 列の start 行目から下に、数の組を置く。
fn compat_pairs(
  start : Int32,
  xs : Array[(Double, Double)],
) -> Array[(String, @core.Value)] {
  let cells = []
  for i, p in xs {
    cells.push(("A\{start + i}", n(p.0)))
    cells.push(("B\{start + i}", n(p.1)))
  }
  cells
}

///|
/// STDEV、STDEVP、VAR、VARP の文書の、道具の強さの 10 件。
fn compat_strength() -> Array[Double] {
  [1345, 1301, 1368, 1322, 1310, 1370, 1318, 1350, 1303, 1299]
}

///|
fn compat_percentrank() -> Array[(String, @core.Value)] {
  compat_column(2, [13, 12, 11, 8, 4, 3, 2, 1, 1, 1])
}

///|
fn compat_ztest() -> Array[(String, @core.Value)] {
  compat_column(2, [3, 6, 7, 8, 6, 5, 4, 2, 1, 9])
}
