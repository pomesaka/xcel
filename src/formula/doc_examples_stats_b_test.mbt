///|
/// 統計の関数（L〜Z）の、Microsoft の文書の Examples。URL は関数ごとにコメントに書く。
/// 次の関数は入れていない:
/// LOGEST、PERCENTILE.EXC、TREND は、Examples の表が画像だけで値が文に書かれていない。
/// MODE.MULT は、結果が配列（こぼれる式）で 1 つの値にまとめた例が無い。
/// LINEST は、例 1 と例 3 の結果が配列（例 3 は値に名前も無い）。例 2 の `=SUM(LINEST(B1:B6, A1:A6)*{9,1})` は
/// Result を「$11,000」と丸めて書いており、比べる桁が読めないので入れていない。
test "文書の例: 統計（L〜Z）" {
  check_doc_examples([
    // LARGE: https://support.microsoft.com/en-us/excel/functions/large-function
    doc("LARGE", "=LARGE(A2:B6,3)", Exact(n(5)), cells=stats_b_large()),
    doc("LARGE", "=LARGE(A2:B6,7)", Exact(n(4)), cells=stats_b_large()),
    // LOGNORM.DIST: https://support.microsoft.com/en-us/excel/functions/lognorm-dist-function
    doc(
      "LOGNORM.DIST",
      "=LOGNORM.DIST(A2,A3,A4,TRUE)",
      Rounded(0.0390836, 7),
      cells=stats_b_col("A", 2, [4, 3.5, 1.2]),
    ),
    doc(
      "LOGNORM.DIST",
      "=LOGNORM.DIST(A2,A3,A4,FALSE)",
      Rounded(0.0176176, 7),
      cells=stats_b_col("A", 2, [4, 3.5, 1.2]),
    ),
    // LOGNORM.INV: https://support.microsoft.com/en-us/excel/functions/lognorm-inv-function
    doc(
      "LOGNORM.INV",
      "=LOGNORM.INV(A2, A3, A4)",
      Rounded(4.0000252, 7),
      cells=stats_b_col("A", 2, [0.039084, 3.5, 1.2]),
    ),
    // MAX: https://support.microsoft.com/en-us/excel/functions/max-function
    doc(
      "MAX",
      "=MAX(A2:A6)",
      Exact(n(27)),
      cells=stats_b_col("A", 2, [10, 7, 9, 27, 2]),
    ),
    doc(
      "MAX",
      "=MAX(A2:A6, 30)",
      Exact(n(30)),
      cells=stats_b_col("A", 2, [10, 7, 9, 27, 2]),
    ),
    // MAXA: https://support.microsoft.com/en-us/excel/functions/maxa-function
    doc("MAXA", "=MAXA(A2:A6)", Exact(n(1)), cells=[
      ("A2", n(0)),
      ("A3", n(0.2)),
      ("A4", n(0.5)),
      ("A5", n(0.4)),
      ("A6", b(true)),
    ]),
    // MAXIFS: https://support.microsoft.com/en-us/excel/functions/maxifs-function
    doc(
      "MAXIFS",
      "=MAXIFS(A2:A7,B2:B7,1)",
      Exact(n(91)),
      cells=stats_b_col("A", 2, [89, 93, 96, 85, 91, 88]) +
        stats_b_col("B", 2, [1, 2, 2, 3, 1, 1]),
    ),
    doc(
      "MAXIFS",
      "=MAXIFS(A2:A5,B3:B6,\"a\")",
      Exact(n(10)),
      cells=stats_b_grades([10, 1, 100, 1, 1, 1], "baabaa"),
    ),
    doc(
      "MAXIFS",
      "=MAXIFS(A2:A7,B2:B7,\"b\",D2:D7,\">100\")",
      Exact(n(50)),
      cells=stats_b_grades([10, 1, 100, 1, 1, 50], "baabab") +
        stats_b_col("D", 2, [100, 100, 200, 300, 100, 400]),
    ),
    // A8 は空のセルで、条件は 0 として扱われる
    doc(
      "MAXIFS",
      "=MAXIFS(A2:A7,B2:B7,\"b\",D2:D7,A8)",
      Exact(n(12)),
      cells=stats_b_grades([10, 1, 100, 11, 1, 12], "baabab") +
        stats_b_col("D", 2, [8, 8, 8, 0, 8, 0]),
    ),
    doc(
      "MAXIFS",
      "=MAXIFS(A2:A5,B2:c6,\"a\")",
      Exact(err(Value)),
      cells=stats_b_grades([10, 1, 100, 1, 1, 1], "baabaa"),
    ),
    doc(
      "MAXIFS",
      "=MAXIFS(A2:A6,B2:B6,\"a\",D2:D6,\">200\")",
      Exact(n(0)),
      cells=stats_b_grades([10, 1, 100, 1, 1, 1], "baabaa") +
        stats_b_col("D", 2, [100, 100, 200, 300, 100, 400]),
    ),
    // MEDIAN: https://support.microsoft.com/en-us/excel/functions/median-function
    doc(
      "MEDIAN",
      "=MEDIAN(A2:A6)",
      Exact(n(3)),
      cells=stats_b_col("A", 2, [1, 2, 3, 4, 5, 6]),
    ),
    doc(
      "MEDIAN",
      "=MEDIAN(A2:A7)",
      Exact(n(3.5)),
      cells=stats_b_col("A", 2, [1, 2, 3, 4, 5, 6]),
    ),
    // MIN: https://support.microsoft.com/en-us/excel/functions/min-function
    doc(
      "MIN",
      "=MIN(A2:A6)",
      Exact(n(2)),
      cells=stats_b_col("A", 2, [10, 7, 9, 27, 2]),
    ),
    doc(
      "MIN",
      "=MIN(A2:A6,0)",
      Exact(n(0)),
      cells=stats_b_col("A", 2, [10, 7, 9, 27, 2]),
    ),
    // MINIFS: https://support.microsoft.com/en-us/excel/functions/minifs-function
    doc(
      "MINIFS",
      "=MINIFS(A2:A7,B2:B7,1)",
      Exact(n(88)),
      cells=stats_b_col("A", 2, [89, 93, 96, 85, 91, 88]) +
        stats_b_col("B", 2, [1, 2, 2, 3, 1, 1]),
    ),
    doc(
      "MINIFS",
      "=MINIFS(A2:A5,B3:B6,\"a\")",
      Exact(n(10)),
      cells=stats_b_grades([10, 11, 100, 111, 1, 1], "baabaa"),
    ),
    doc(
      "MINIFS",
      "=MINIFS(A2:A7,B2:B7,\"b\",D2:D7,\">100\")",
      Exact(n(13)),
      cells=stats_b_grades([10, 11, 12, 13, 14, 15], "baabbb") +
        stats_b_col("D", 2, [100, 100, 200, 300, 300, 400]),
    ),
    // A8 は空のセルで、条件は 0 として扱われる
    doc(
      "MINIFS",
      "=MINIFS(A2:A7,B2:B7,\"b\",D2:D7,A8)",
      Exact(n(1)),
      cells=stats_b_grades([10, 1, 100, 11, 1, 1], "baabab") +
        stats_b_col("D", 2, [8, 8, 8, 0, 8, 0]),
    ),
    doc(
      "MINIFS",
      "=MINIFS(A2:A5,B2:C6,\"a\")",
      Exact(err(Value)),
      cells=stats_b_grades([10, 1, 100, 1, 1, 1], "baabaa"),
    ),
    doc(
      "MINIFS",
      "=MINIFS(A2:A6,B2:B6,\"a\",D2:D6,\">200\")",
      Exact(n(0)),
      cells=stats_b_grades([10, 1, 100, 1, 1, 1], "baabaa") +
        stats_b_col("D", 2, [100, 100, 200, 300, 100, 400]),
    ),
    // MINA: https://support.microsoft.com/en-us/excel/functions/mina-function
    doc("MINA", "=MINA(A2:A6)", Exact(n(0)), cells=[
      ("A2", b(false)),
      ("A3", n(0.2)),
      ("A4", n(0.5)),
      ("A5", n(0.4)),
      ("A6", n(0.8)),
    ]),
    // MODE.SNGL: https://support.microsoft.com/en-us/excel/functions/mode-sngl-function
    doc(
      "MODE.SNGL",
      "=MODE.SNGL(A2:A7)",
      Exact(n(4)),
      cells=stats_b_col("A", 2, [5.6, 4, 4, 3, 2, 4]),
    ),
    // NEGBINOM.DIST: https://support.microsoft.com/en-us/excel/functions/negbinom-dist-function
    doc(
      "NEGBINOM.DIST",
      "=NEGBINOM.DIST(A2,A3,A4,TRUE)",
      Rounded(0.3135141, 7),
      cells=stats_b_col("A", 2, [10, 5, 0.25]),
    ),
    doc(
      "NEGBINOM.DIST",
      "=NEGBINOM.DIST(A2,A3,A4,FALSE)",
      Rounded(0.0550487, 7),
      cells=stats_b_col("A", 2, [10, 5, 0.25]),
    ),
    // NORM.DIST: https://support.microsoft.com/en-us/excel/functions/norm-dist-function
    doc(
      "NORM.DIST",
      "=NORM.DIST(A2,A3,A4,TRUE)",
      Rounded(0.9087888, 7),
      cells=stats_b_col("A", 2, [42, 40, 1.5]),
    ),
    doc(
      "NORM.DIST",
      "=NORM.DIST(A2,A3,A4,FALSE)",
      Rounded(0.10934, 5),
      cells=stats_b_col("A", 2, [42, 40, 1.5]),
    ),
    // NORM.INV: https://support.microsoft.com/en-us/excel/functions/norm-inv-function
    doc(
      "NORM.INV",
      "=NORM.INV(A2,A3,A4)",
      Rounded(42.000002, 6),
      cells=stats_b_col("A", 2, [0.908789, 40, 1.5]),
    ),
    // NORM.S.DIST: https://support.microsoft.com/en-us/excel/functions/norm-s-dist-function
    doc("NORM.S.DIST", "=NORM.S.DIST(1.333333,TRUE)", Rounded(0.908788726, 9)),
    doc("NORM.S.DIST", "=NORM.S.DIST(1.333333,FALSE)", Rounded(0.164010148, 9)),
    // NORM.S.INV: https://support.microsoft.com/en-us/excel/functions/norm-s-inv-function
    doc("NORM.S.INV", "=NORM.S.INV(0.908789)", Rounded(1.3333347, 7)),
    // PEARSON: https://support.microsoft.com/en-us/excel/functions/pearson-function
    // 例の表は 1 行目が「Data」、2 行目が列の名前で、値は 3 行目から
    doc(
      "PEARSON",
      "=PEARSON(A3:A7,B3:B7)",
      Rounded(0.699379, 6),
      cells=stats_b_col("A", 3, [9, 7, 5, 3, 1]) +
        stats_b_col("B", 3, [10, 6, 1, 5, 3]),
    ),
    // PERCENTILE.INC: https://support.microsoft.com/en-us/excel/functions/percentile-inc-function
    doc(
      "PERCENTILE.INC",
      "=PERCENTILE.INC(A2:A5,0.3)",
      Rounded(1.9, 1),
      cells=stats_b_col("A", 2, [1, 3, 2, 4]),
    ),
    // PERCENTRANK.EXC: https://support.microsoft.com/en-us/excel/functions/percentrank-exc-function
    doc(
      "PERCENTRANK.EXC",
      "=PERCENTRANK.EXC(A2:A10, 7)",
      Rounded(0.7, 1),
      cells=stats_b_percentrank_exc(),
    ),
    doc(
      "PERCENTRANK.EXC",
      "=PERCENTRANK.EXC(A2:A10,5.43)",
      Rounded(0.381, 3),
      cells=stats_b_percentrank_exc(),
    ),
    doc(
      "PERCENTRANK.EXC",
      "=PERCENTRANK.EXC(A2:A10,5.43,1)",
      Rounded(0.3, 1),
      cells=stats_b_percentrank_exc(),
    ),
    // PERCENTRANK.INC: https://support.microsoft.com/en-us/excel/functions/percentrank-inc-function
    doc(
      "PERCENTRANK.INC",
      "=PERCENTRANK.INC(A2:A11,2)",
      Rounded(0.333, 3),
      cells=stats_b_percentrank_inc(),
    ),
    doc(
      "PERCENTRANK.INC",
      "=PERCENTRANK.INC(A2:A11,4)",
      Rounded(0.555, 3),
      cells=stats_b_percentrank_inc(),
    ),
    doc(
      "PERCENTRANK.INC",
      "=PERCENTRANK.INC(A2:A11,8)",
      Rounded(0.666, 3),
      cells=stats_b_percentrank_inc(),
    ),
    doc(
      "PERCENTRANK.INC",
      "=PERCENTRANK.INC(A2:A11,5)",
      Rounded(0.583, 3),
      cells=stats_b_percentrank_inc(),
    ),
    // PERMUT: https://support.microsoft.com/en-us/excel/functions/permut-function
    doc(
      "PERMUT",
      "=PERMUT(A2,A3)",
      Exact(n(970200)),
      cells=stats_b_col("A", 2, [100, 3]),
    ),
    doc("PERMUT", "=PERMUT(3,2)", Exact(n(6))),
    // PERMUTATIONA: https://support.microsoft.com/en-us/excel/functions/permutationa-function
    doc("PERMUTATIONA", "=PERMUTATIONA(3,2)", Exact(n(9))),
    doc("PERMUTATIONA", "=PERMUTATIONA(2,2)", Exact(n(4))),
    // PHI: https://support.microsoft.com/en-us/excel/functions/phi-function
    doc("PHI", "=PHI(0.75)", Rounded(0.301137432, 9)),
    // POISSON.DIST: https://support.microsoft.com/en-us/excel/functions/poisson-dist-function
    doc(
      "POISSON.DIST",
      "=POISSON.DIST(A2,A3,TRUE)",
      Rounded(0.124652, 6),
      cells=stats_b_col("A", 2, [2, 5]),
    ),
    doc(
      "POISSON.DIST",
      "=POISSON.DIST(A2,A3,FALSE)",
      Rounded(0.084224, 6),
      cells=stats_b_col("A", 2, [2, 5]),
    ),
    // PROB: https://support.microsoft.com/en-us/excel/functions/prob-function
    // 式が A3:A6 を指すので、値を 3 行目から置いた
    doc(
      "PROB",
      "=PROB(A3:A6,B3:B6,2)",
      Rounded(0.1, 1),
      cells=stats_b_col("A", 3, [0, 1, 2, 3]) +
        stats_b_col("B", 3, [0.2, 0.3, 0.1, 0.4]),
    ),
    doc(
      "PROB",
      "=PROB(A3:A6,B3:B6,1,3)",
      Rounded(0.8, 1),
      cells=stats_b_col("A", 3, [0, 1, 2, 3]) +
        stats_b_col("B", 3, [0.2, 0.3, 0.1, 0.4]),
    ),
    // QUARTILE.EXC: https://support.microsoft.com/en-us/excel/functions/quartile-exc-function
    doc(
      "QUARTILE.EXC",
      "=QUARTILE.EXC(A2:A12,1)",
      Exact(n(15)),
      cells=stats_b_col("A", 2, [6, 7, 15, 36, 39, 40, 41, 42, 43, 47, 49]),
    ),
    doc(
      "QUARTILE.EXC",
      "=QUARTILE.EXC(A2:A12,3)",
      Exact(n(43)),
      cells=stats_b_col("A", 2, [6, 7, 15, 36, 39, 40, 41, 42, 43, 47, 49]),
    ),
    // QUARTILE.INC: https://support.microsoft.com/en-us/excel/functions/quartile-inc-function
    doc(
      "QUARTILE.INC",
      "=QUARTILE.INC(A2:A9,1)",
      Rounded(3.5, 1),
      cells=stats_b_col("A", 2, [1, 2, 4, 7, 8, 9, 10, 12]),
    ),
    // RANK.AVG: https://support.microsoft.com/en-us/excel/functions/rank-avg-function
    // 式が指さない日付の列（A）は置いていない
    doc(
      "RANK.AVG",
      "=RANK.AVG(94,B2:B8)",
      Exact(n(4)),
      cells=stats_b_col("B", 2, [89, 88, 92, 101, 94, 97, 95]),
    ),
    // RANK.EQ: https://support.microsoft.com/en-us/excel/functions/rank-eq-function
    doc(
      "RANK.EQ",
      "=RANK.EQ(A2,A2:A6,1)",
      Exact(n(5)),
      cells=stats_b_col("A", 2, [7, 3.5, 3.5, 1, 2]),
    ),
    doc(
      "RANK.EQ",
      "=RANK.EQ(A6,A2:A6)",
      Exact(n(4)),
      cells=stats_b_col("A", 2, [7, 3.5, 3.5, 1, 2]),
    ),
    doc(
      "RANK.EQ",
      "=RANK.EQ(A3,A2:A6,1)",
      Exact(n(3)),
      cells=stats_b_col("A", 2, [7, 3.5, 3.5, 1, 2]),
    ),
    // RSQ: https://support.microsoft.com/en-us/excel/functions/rsq-function
    // RSQ、SLOPE、STEYX の例の表は 1 行目が「Data」、2 行目が列の名前で、値は 3 行目から
    doc("RSQ", "=RSQ(A3:A9, B3:B9)", Rounded(0.05795, 5), cells=stats_b_known()),
    // SKEW: https://support.microsoft.com/en-us/excel/functions/skew-function
    doc(
      "SKEW",
      "=SKEW(A2:A11)",
      Rounded(0.359543, 6),
      cells=stats_b_col("A", 2, [3, 4, 5, 2, 3, 4, 5, 6, 4, 7]),
    ),
    // SKEW.P: https://support.microsoft.com/en-us/excel/functions/skew-p-function
    doc(
      "SKEW.P",
      "=SKEW.P(A2:A11)",
      Rounded(0.303193, 6),
      cells=stats_b_col("A", 2, [3, 4, 5, 2, 3, 4, 5, 6, 4, 7]),
    ),
    // SLOPE: https://support.microsoft.com/en-us/excel/functions/slope-function
    // 文書の Known y は 1900 年 1 月の日付（1/2/1900 など）で見せているので、その日のシリアル値を置いた
    doc("SLOPE", "=SLOPE(A3:A9,B3:B9)", Rounded(0.305556, 6), cells=[
      ("A3", ymd(1900, 1, 2)),
      ("A4", ymd(1900, 1, 3)),
      ("A5", ymd(1900, 1, 9)),
      ("A6", ymd(1900, 1, 1)),
      ("A7", ymd(1900, 1, 8)),
      ("A8", ymd(1900, 1, 7)),
      ("A9", ymd(1900, 1, 5)),
      ("B3", n(6)),
      ("B4", n(5)),
      ("B5", n(11)),
      ("B6", n(7)),
      ("B7", n(5)),
      ("B8", n(4)),
      ("B9", n(4)),
    ]),
    // SMALL: https://support.microsoft.com/en-us/excel/functions/small-function
    doc(
      "SMALL",
      "=SMALL(A2:A10,4)",
      Exact(n(4)),
      cells=stats_b_col("A", 2, [3, 4, 5, 2, 3, 4, 6, 4, 7]),
    ),
    doc(
      "SMALL",
      "=SMALL(B2:B10,2)",
      Exact(n(3)),
      cells=stats_b_col("B", 2, [1, 4, 8, 3, 7, 12, 54, 8, 23]),
    ),
    // STANDARDIZE: https://support.microsoft.com/en-us/excel/functions/standardize-function
    doc(
      "STANDARDIZE",
      "=STANDARDIZE(A2,A3,A4)",
      Rounded(1.33333333, 8),
      cells=stats_b_col("A", 2, [42, 40, 1.5]),
    ),
    // STDEV.P: https://support.microsoft.com/en-us/excel/functions/stdev-p-function
    // STDEV.P、STDEVA、STDEVPA の例の表は 1 行目が「Data」、2 行目が「Strength」で、値は 3 行目から
    doc(
      "STDEV.P",
      "=STDEV.P(A3:A12)",
      Rounded(26.05455814, 8),
      cells=stats_b_strength(3),
    ),
    // STDEV.S: https://support.microsoft.com/en-us/excel/functions/stdev-s-function
    // 表は STDEV.P と同じ形だが、式が A2:A11 を指すので、値を 2 行目から置いた
    doc(
      "STDEV.S",
      "=STDEV.S(A2:A11)",
      Rounded(27.46391572, 8),
      cells=stats_b_strength(2),
    ),
    // STDEVA: https://support.microsoft.com/en-us/excel/functions/stdeva-function
    doc(
      "STDEVA",
      "=STDEVA(A3:A12)",
      Rounded(27.46391572, 8),
      cells=stats_b_strength(3),
    ),
    // STDEVPA: https://support.microsoft.com/en-us/excel/functions/stdevpa-function
    doc(
      "STDEVPA",
      "=STDEVPA(A3:A12)",
      Rounded(26.05456, 5),
      cells=stats_b_strength(3),
    ),
    // STEYX: https://support.microsoft.com/en-us/excel/functions/steyx-function
    doc(
      "STEYX",
      "=STEYX(A3:A9,B3:B9)",
      Rounded(3.305719, 6),
      cells=stats_b_known(),
    ),
    // T.DIST: https://support.microsoft.com/en-us/excel/functions/t-dist-function
    doc("T.DIST", "=T.DIST(60,1,TRUE)", Rounded(0.99469533, 8)),
    doc("T.DIST", "=T.DIST(8,3,FALSE)", Rounded(0.00073691, 8)),
    // T.DIST.2T: https://support.microsoft.com/en-us/excel/functions/t-dist-2t-function
    // Result は「5.46%」
    doc(
      "T.DIST.2T",
      "=T.DIST.2T(A2,A3)",
      Rounded(0.0546, 4),
      cells=stats_b_col("A", 2, [1.959999998, 60]),
    ),
    // T.DIST.RT: https://support.microsoft.com/en-us/excel/functions/t-dist-rt-function
    doc(
      "T.DIST.RT",
      "=T.DIST.RT(A2,A3)",
      Rounded(0.027322, 6),
      cells=stats_b_col("A", 2, [1.959999998, 60]),
    ),
    // T.INV: https://support.microsoft.com/en-us/excel/functions/t-inv-function
    doc("T.INV", "=T.INV(0.75,2)", Rounded(0.8164966, 7)),
    // T.INV.2T: https://support.microsoft.com/en-us/excel/functions/t-inv-2t-function
    doc(
      "T.INV.2T",
      "=T.INV.2T(A2,A3)",
      Rounded(0.606533, 6),
      cells=stats_b_col("A", 2, [0.546449, 60]),
    ),
    // TRIMMEAN: https://support.microsoft.com/en-us/excel/functions/trimmean-function
    doc(
      "TRIMMEAN",
      "=TRIMMEAN(A2:A12,0.2)",
      Rounded(3.778, 3),
      cells=stats_b_col("A", 2, [4, 5, 6, 7, 2, 3, 4, 5, 1, 2, 3]),
    ),
    // T.TEST: https://support.microsoft.com/en-us/excel/functions/t-test-function
    doc(
      "T.TEST",
      "=T.TEST(A2:A10,B2:B10,2,1)",
      Rounded(0.196016, 6),
      cells=stats_b_col("A", 2, [3, 4, 5, 8, 9, 1, 2, 4, 5]) +
        stats_b_col("B", 2, [6, 19, 3, 2, 14, 4, 5, 17, 1]),
    ),
    // VAR.P: https://support.microsoft.com/en-us/excel/functions/var-p-function
    // VAR.P と VAR.S の文書は、互いの式も 1 行ずつ載せている。同じ行なので 1 回だけ入れた
    doc(
      "VAR.P",
      "=VAR.P(A2:A11)",
      Rounded(678.84, 2),
      cells=stats_b_strength(2),
    ),
    // VAR.S: https://support.microsoft.com/en-us/excel/functions/var-s-function
    doc(
      "VAR.S",
      "=VAR.S(A2:A11)",
      Rounded(754.27, 2),
      cells=stats_b_strength(2),
    ),
    // VARA: https://support.microsoft.com/en-us/excel/functions/vara-function
    doc(
      "VARA",
      "=VARA(A2:A11)",
      Rounded(754.26667, 5),
      cells=stats_b_strength(2),
    ),
    // VARPA: https://support.microsoft.com/en-us/excel/functions/varpa-function
    // 文書の 2 行目の VAR はこの表の関数でないので入れていない
    doc(
      "VARPA",
      "=VARPA(A2:A11)",
      Rounded(678.84, 2),
      cells=stats_b_strength(2),
    ),
    // WEIBULL.DIST: https://support.microsoft.com/en-us/excel/functions/weibull-dist-function
    doc(
      "WEIBULL.DIST",
      "=WEIBULL.DIST(A2,A3,A4,TRUE)",
      Rounded(0.929581, 6),
      cells=stats_b_col("A", 2, [105, 20, 100]),
    ),
    doc(
      "WEIBULL.DIST",
      "=WEIBULL.DIST(A2,A3,A4,FALSE)",
      Rounded(0.035589, 6),
      cells=stats_b_col("A", 2, [105, 20, 100]),
    ),
    // Z.TEST: https://support.microsoft.com/en-us/excel/functions/z-test-function
    doc("Z.TEST", "=Z.TEST(A2:A11,4)", Rounded(0.090574, 6), cells=stats_b_z()),
    doc(
      "Z.TEST",
      "=2 * MIN(Z.TEST(A2:A11,4), 1 - Z.TEST(A2:A11,4))",
      Rounded(0.181148, 6),
      cells=stats_b_z(),
    ),
    doc("Z.TEST", "=Z.TEST(A2:A11,6)", Rounded(0.863043, 6), cells=stats_b_z()),
    doc(
      "Z.TEST",
      "=2 * MIN(Z.TEST(A2:A11,6), 1 - Z.TEST(A2:A11,6))",
      Rounded(0.273913, 6),
      cells=stats_b_z(),
    ),
  ])
}

///|
/// 1 つの列に、first 行目から数を縦に置く。
fn stats_b_col(
  col : String,
  first : Int32,
  xs : Array[Double],
) -> Array[(String, @core.Value)] {
  xs.mapi(fn(i, x) { ("\{col}\{first + i}", n(x)) })
}

///|
/// MAXIFS と MINIFS の文書の例の表の、A 列（Weight）と B 列（Grade）。grades は 1 文字ずつ B2 から置く。
fn stats_b_grades(
  weights : Array[Double],
  grades : String,
) -> Array[(String, @core.Value)] {
  let out = stats_b_col("A", 2, weights)
  for i, c in grades.to_array() {
    out.push(("B\{2 + i}", t(c.to_string())))
  }
  out
}

///|
/// LARGE の文書の例の表。
fn stats_b_large() -> Array[(String, @core.Value)] {
  stats_b_col("A", 2, [3, 5, 3, 5, 4]) + stats_b_col("B", 2, [4, 2, 4, 6, 7])
}

///|
/// PERCENTRANK.EXC の文書の例の表。
fn stats_b_percentrank_exc() -> Array[(String, @core.Value)] {
  stats_b_col("A", 2, [1, 2, 3, 6, 6, 6, 7, 8, 9])
}

///|
/// PERCENTRANK.INC の文書の例の表。
fn stats_b_percentrank_inc() -> Array[(String, @core.Value)] {
  stats_b_col("A", 2, [13, 12, 11, 8, 4, 3, 2, 1, 1, 1])
}

///|
/// RSQ と STEYX の文書の例の表（Known y が A3:A9、Known x が B3:B9）。
fn stats_b_known() -> Array[(String, @core.Value)] {
  stats_b_col("A", 3, [2, 3, 9, 1, 8, 7, 5]) +
  stats_b_col("B", 3, [6, 5, 11, 7, 5, 4, 4])
}

///|
/// STDEV と VAR の仲間の文書の例の表（道具の強さ 10 件）。first 行目から置く。
fn stats_b_strength(first : Int32) -> Array[(String, @core.Value)] {
  stats_b_col("A", first, [
    1345, 1301, 1368, 1322, 1310, 1370, 1318, 1350, 1303, 1299,
  ])
}

///|
/// Z.TEST の文書の例の表。
fn stats_b_z() -> Array[(String, @core.Value)] {
  stats_b_col("A", 2, [3, 6, 7, 8, 6, 5, 4, 2, 1, 9])
}
