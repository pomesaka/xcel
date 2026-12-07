///|
/// 列 col の first 行目から、値を縦に置いたセル。
fn column_of(
  col : String,
  first : Int32,
  values : Array[@core.Value],
) -> Array[(String, @core.Value)] {
  values.mapi((i, v) => ("\{col}\{first + i}", v))
}

///|
/// 各関数の Microsoft の文書の例（2026-12-06 に読んだ）。結果は文書に出ている桁で ROUND して比べる。
test "統計の関数: 文書の例" {
  let strength = nums([
    1345.0, 1301.0, 1368.0, 1322.0, 1310.0, 1370.0, 1318.0, 1350.0, 1303.0, 1299.0,
  ])
  let env = env_of(
    [
      ..column_of("A", 2, strength),
      // MODE.SNGL の例
      ..column_of("B", 2, nums([5.6, 4.0, 4.0, 3.0, 2.0, 4.0])),
      // RANK の例
      ..column_of("C", 2, nums([7.0, 3.5, 3.5, 1.0, 2.0])),
      // RANK.AVG の例
      ..column_of("D", 2, nums([89.0, 88.0, 92.0, 101.0, 94.0, 97.0, 95.0])),
      // PERCENTILE.INC の例
      ..column_of("E", 2, nums([1.0, 3.0, 2.0, 4.0])),
      // QUARTILE.INC の例
      ..column_of("F", 2, nums([1.0, 2.0, 4.0, 7.0, 8.0, 9.0, 10.0, 12.0])),
      // QUARTILE.EXC の例
      ..column_of(
        "G",
        2,
        nums([6.0, 7.0, 15.0, 36.0, 39.0, 40.0, 41.0, 42.0, 43.0, 47.0, 49.0]),
      ),
      // PERCENTRANK.INC の例
      ..column_of(
        "H",
        2,
        nums([13.0, 12.0, 11.0, 8.0, 4.0, 3.0, 2.0, 1.0, 1.0, 1.0]),
      ),
      // AVERAGEA の例（A7 に当たる空のセルは I7）
      ..column_of("I", 2, [n(10.0), n(7.0), n(9.0), n(2.0), t("Not available")]),
      // MAXA と MINA の例
      ..column_of("J", 2, [n(0.0), n(0.2), n(0.5), n(0.4), b(true)]),
      ..column_of("K", 2, [b(false), n(0.2), n(0.5), n(0.4), n(0.8)]),
      // GEOMEAN、HARMEAN、DEVSQ の例
      ..column_of("L", 2, nums([4.0, 5.0, 8.0, 7.0, 11.0, 4.0, 3.0])),
      // AVEDEV の例
      ..column_of("M", 2, nums([4.0, 5.0, 6.0, 7.0, 5.0, 4.0, 3.0])),
      // PEARSON の例
      ..column_of("N", 3, nums([9.0, 7.0, 5.0, 3.0, 1.0])),
      ..column_of("O", 3, nums([10.0, 6.0, 1.0, 5.0, 3.0])),
      // RSQ、SLOPE（known y と known x）、INTERCEPT の例
      ..column_of("P", 3, nums([2.0, 3.0, 9.0, 1.0, 8.0, 7.0, 5.0])),
      ..column_of("Q", 3, nums([6.0, 5.0, 11.0, 7.0, 5.0, 4.0, 4.0])),
      // FORECAST.LINEAR の例
      ..column_of("R", 2, nums([6.0, 7.0, 9.0, 15.0, 21.0])),
      ..column_of("S", 2, nums([20.0, 28.0, 31.0, 38.0, 40.0])),
      // COVARIANCE.P の例
      ..column_of("T", 2, nums([3.0, 2.0, 4.0, 5.0, 6.0])),
      ..column_of("U", 2, nums([9.0, 7.0, 12.0, 15.0, 17.0])),
      // TRIMMEAN の例
      ..column_of(
        "V",
        2,
        nums([4.0, 5.0, 6.0, 7.0, 2.0, 3.0, 4.0, 5.0, 1.0, 2.0, 3.0]),
      ),
      // KURT と SKEW の例
      ..column_of(
        "W",
        2,
        nums([3.0, 4.0, 5.0, 2.0, 3.0, 4.0, 5.0, 6.0, 4.0, 7.0]),
      ),
      // MODE.MULT の例
      ..column_of(
        "X",
        2,
        nums([1.0, 2.0, 3.0, 4.0, 3.0, 2.0, 1.0, 2.0, 3.0, 5.0, 6.0, 1.0]),
      ),
    ],
  )
  check_table(
    [
      ("ROUND(STDEV.S(A2:A11),8)", n(27.46391572)),
      ("ROUND(STDEV.P(A2:A11),8)", n(26.05455814)),
      ("ROUND(STDEV(A2:A11),5)", n(27.46392)),
      ("ROUND(STDEVP(A2:A11),5)", n(26.05456)),
      ("ROUND(VAR.S(A2:A11),2)", n(754.27)),
      ("ROUND(VAR.P(A2:A11),2)", n(678.84)),
      ("ROUND(VAR(A2:A11),4)", n(754.2667)),
      ("ROUND(VARP(A2:A11),2)", n(678.84)),
      ("ROUND(STDEVA(A2:A11),8)", n(27.46391572)),
      ("ROUND(VARA(A2:A11),5)", n(754.26667)),
      ("MODE.SNGL(B2:B7)", n(4.0)),
      ("MODE(B2:B7)", n(4.0)),
      ("RANK(C3,C2:C6,1)", n(3.0)),
      ("RANK(C2,C2:C6,1)", n(5.0)),
      ("RANK.AVG(94,D2:D8)", n(4.0)),
      ("ROUND(PERCENTILE.INC(E2:E5,0.3),10)", n(1.9)),
      ("QUARTILE.INC(F2:F9,1)", n(3.5)),
      ("QUARTILE.EXC(G2:G12,1)", n(15.0)),
      ("QUARTILE.EXC(G2:G12,3)", n(43.0)),
      ("PERCENTRANK.INC(H2:H11,2)", n(0.333)),
      ("PERCENTRANK.INC(H2:H11,4)", n(0.555)),
      ("PERCENTRANK.INC(H2:H11,8)", n(0.666)),
      ("PERCENTRANK.INC(H2:H11,5)", n(0.583)),
      ("AVERAGEA(I2:I6)", n(5.6)),
      // 文書の例 AVERAGEA(A2:A5,A7) の 5.6 は、空の A7 を 0 と数えた値で、同じ文書の「空のセルは無視する」と食い違う。
      // 実機で確かめていないので入れない（stats.mbt の numbers_a の FIXME）
      ("MAXA(J2:J6)", n(1.0)),
      ("MINA(K2:K6)", n(0.0)),
      ("ROUND(GEOMEAN(L2:L8),6)", n(5.476987)),
      ("ROUND(HARMEAN(L2:L8),6)", n(5.028376)),
      ("DEVSQ(L2:L8)", n(48.0)),
      ("ROUND(AVEDEV(M2:M8),6)", n(1.020408)),
      ("ROUND(PEARSON(N3:N7,O3:O7),6)", n(0.699379)),
      ("ROUND(RSQ(P3:P9,Q3:Q9),5)", n(0.05795)),
      ("ROUND(SLOPE(P3:P9,Q3:Q9),6)", n(0.305556)),
      ("ROUND(INTERCEPT(P3:P7,Q3:Q7),7)", n(0.0483871)),
      ("ROUND(FORECAST.LINEAR(30,R2:R6,S2:S6),6)", n(10.607253)),
      ("ROUND(FORECAST(30,R2:R6,S2:S6),6)", n(10.607253)),
      ("COVARIANCE.P(T2:T6,U2:U6)", n(5.2)),
      ("ROUND(COVARIANCE.S({2,4,8},{5,11,12}),9)", n(9.666666667)),
      ("ROUND(TRIMMEAN(V2:V12,0.2),3)", n(3.778)),
      ("ROUND(STANDARDIZE(42,40,1.5),8)", n(1.33333333)),
      ("ROUND(KURT(W2:W11),9)", n(-0.151799637)),
      ("ROUND(SKEW(W2:W11),6)", n(0.359543)),
      ("ROUND(NORM.DIST(42,40,1.5,TRUE),7)", n(0.9087888)),
      ("ROUND(NORM.DIST(42,40,1.5,FALSE),5)", n(0.10934)),
      ("ROUND(NORM.S.DIST(1.333333,TRUE),9)", n(0.908788726)),
      ("ROUND(NORM.S.DIST(1.333333,FALSE),9)", n(0.164010148)),
      ("ROUND(NORM.INV(0.908789,40,1.5),6)", n(42.000002)),
      ("ROUND(NORM.S.INV(0.908789),7)", n(1.3333347)),
    ],
    env,
  )
  // MODE.MULT は最も多く出る数を、出た順に縦に並べる
  assert_eq(
    @formula.evaluate(@formula.parse("MODE.MULT(X2:X13)"), env, array=true),
    Arr([[n(1.0)], [n(2.0)], [n(3.0)]]),
  )
}

///|
/// 文書の Remarks に書かれたエラーの条件と、引数の数え方。
test "統計の関数: エラーと数え方" {
  let env = env_of([
    ("A1", n(1.0)),
    ("A2", t("x")),
    ("A3", b(true)),
    ("B1", n(2.0)),
    ("B2", n(2.0)),
    ("C1", n(1.0)),
    ("C2", n(2.0)),
    ("C3", n(3.0)),
    ("D1", n(5.0)),
    ("D2", n(6.0)),
    ("E1", err(NA)),
  ])
  check_table(
    [
      // 標本の分散は 2 つ、母集団の分散は 1 つの数が要る
      ("VAR.S(A1:A3)", err(Div0)),
      ("VAR.P(A1:A3)", n(0.0)),
      ("STDEV.S(5)", err(Div0)),
      ("STDEV.P()", err(Value)),
      // 参照の中の文字列と論理値は数えず、直接の引数は数える
      ("VAR.S(A1:A3,3)", n(2.0)),
      ("ROUND(VAR.S(1,TRUE,\"3\"),10)", n(1.3333333333)),
      ("VAR.S(1,\"x\")", err(Value)),
      ("VAR.S(A1:A3,E1)", err(NA)),
      // 末尾が A の関数は、参照の中の文字列を 0、TRUE を 1 とする
      ("AVERAGEA(A1:A3)", n(2.0 / 3.0)),
      ("MAXA(A2)", n(0.0)),
      ("MAXA(Z1:Z3)", n(0.0)),
      ("MINA(Z1:Z3)", n(0.0)),
      ("AVERAGEA(Z1:Z3)", err(Div0)),
      // 重なる数が無ければ #N/A
      ("MODE.SNGL(C1:C3)", err(NA)),
      ("MODE.SNGL(B1:B2)", n(2.0)),
      // 同じ数は、出た順の最初が勝つ（1 と 2 が 2 回ずつ）
      ("MODE({1,2,1,2})", n(1.0)),
      // 直接の値と 1 つのセルの参照は数でなければ #VALUE!（POI の FormulaEvalTestData_Copy.xlsx を Excel で保存した値）
      ("MODE(B1,\"1\",2,3)", err(Value)),
      ("MODE(\"1\",1,#DIV/0!,2,3)", err(Value)),
      ("MODE(B1,2,Z1)", err(Value)),
      ("MODE(A1:A3,1)", n(1.0)),
      // 1 つのセルの論理値と、直に書いた "" は飛ばす（formulas のコーパスを Excel で保存した値）
      ("MODE(A3,C1)", err(NA)),
      ("MODE(A3,B1,B2)", n(2.0)),
      ("MODE.SNGL(B1:B2,\"\")", n(2.0)),
      ("MODE(C1:C3,\"\")", err(NA)),
      ("RANK.AVG(2,B1:C3)", n(3.0)),
      ("RANK.AVG(9,C1:C3)", err(NA)),
      // 百分位と四分位
      ("PERCENTILE.INC(C1:C3,-0.1)", err(Num)),
      ("PERCENTILE.INC(C1:C3,1.1)", err(Num)),
      ("PERCENTILE.INC(Z1:Z3,0.5)", err(Num)),
      ("PERCENTILE.INC(C1:C3,1)", n(3.0)),
      ("PERCENTILE.EXC(C1:C3,0.5)", n(2.0)),
      ("PERCENTILE.EXC(C1:C3,0)", err(Num)),
      ("PERCENTILE.EXC(C1:C3,1)", err(Num)),
      ("PERCENTILE.EXC(C1:C3,0.1)", err(Num)),
      ("QUARTILE.INC(C1:C3,4.9)", n(3.0)),
      ("QUARTILE.INC(C1:C3,5)", err(Num)),
      ("QUARTILE.EXC(C1:C3,0)", err(Num)),
      ("QUARTILE.EXC(C1:C3,4)", err(Num)),
      ("PERCENTRANK.INC(C1:C3,2,0)", err(Num)),
      ("PERCENTRANK.INC(C1:C3,2.5,1)", n(0.7)),
      // 0 以下の数があれば #NUM!
      ("GEOMEAN(C1:C3,0)", err(Num)),
      ("HARMEAN(C1:C3,-1)", err(Num)),
      // 外す数は 2 の倍数に切り捨てる（3 個の 50% は 1.5 個なので外さない）
      ("TRIMMEAN(C1:C3,0.5)", n(2.0)),
      ("TRIMMEAN(C1:C3,1)", err(Num)),
      ("STANDARDIZE(1,0,0)", err(Num)),
      ("KURT(C1:C3)", err(Div0)),
      ("SKEW(C1:C2)", err(Div0)),
      ("SKEW(B1:B2,2)", err(Div0)),
      // 2 つの並びの数が違えば #N/A、ばらつきが無ければ #DIV/0!
      ("CORREL(C1:C3,D1:D2)", err(NA)),
      ("CORREL(B1:B2,D1:D2)", err(Div0)),
      ("CORREL(C1:C2,D1:D2)", n(1.0)),
      ("SLOPE(D1:D2,B1:B2)", err(Div0)),
      ("COVARIANCE.S(C1,D1)", err(Div0)),
      ("COVARIANCE.P(Z1,Z2)", err(Div0)),
      // 片方が数でない組は外す
      ("COVARIANCE.P(A1:A3,C1:C3)", n(0.0)),
      ("NORM.DIST(1,0,0,TRUE)", err(Num)),
      ("NORM.INV(0,0,1)", err(Num)),
      ("NORM.S.INV(1)", err(Num)),
      ("ROUND(NORM.S.INV(0.01),6)", n(-2.326348)),
      ("ROUND(NORMSDIST(-8),15)", n(0.000000000000001)),
    ],
    env,
  )
}

///|
/// FREQUENCY の文書の Remarks（例は画像だけなので、Remarks の決まりで確かめる）。
test "FREQUENCY: bins の区間ごとの数と、最大の bins より大きい数" {
  let env = env_of(
    [
      ..column_of(
        "A",
        1,
        nums([79.0, 85.0, 78.0, 85.0, 50.0, 81.0, 95.0, 88.0, 97.0]),
      ),
      ..column_of("B", 1, nums([70.0, 79.0, 89.0])),
      // bins の順は、並べた順でなくてよい
      ..column_of("C", 1, nums([89.0, 70.0, 79.0])),
      ("D1", t("x")),
      ..column_of("E", 1, nums([-2.0, 0.0, 0.5])),
    ],
  )
  let freq = (f : String) => {
    @formula.evaluate(@formula.parse(f), env, array=true)
  }
  assert_eq(
    freq("FREQUENCY(A1:A9,B1:B3)"),
    Arr([[n(1.0)], [n(2.0)], [n(4.0)], [n(2.0)]]),
  )
  assert_eq(
    freq("FREQUENCY(A1:A9,C1:C3)"),
    Arr([[n(4.0)], [n(1.0)], [n(2.0)], [n(2.0)]]),
  )
  // 「データに数が無ければ 0 の並び」
  assert_eq(
    freq("FREQUENCY(D1,B1:B3)"),
    Arr([[n(0.0)], [n(0.0)], [n(0.0)], [n(0.0)]]),
  )
  // bins に数が無ければ、0 の bins が 1 つあるものとする（Excel が保存した値による。文書の「データの数」と違う）
  assert_eq(freq("FREQUENCY(A1:A9,D1)"), Arr([[n(0.0)], [n(9.0)]]))
  assert_eq(freq("FREQUENCY(E1:E3,F1:F2)"), Arr([[n(2.0)], [n(1.0)]]))
}

///|
/// (array, k) の関数は、k のエラーを array の中のエラーより先に返し、k の範囲の検査は array のエラーの後にする。
/// 根拠: Excel が保存した値（formulas のコーパス）。値は自分で組んだ。
test "PERCENTILE、QUARTILE、LARGE、SMALL: k と array のエラーの先後" {
  let env = env_of([
    ("A1", n(1.0)),
    ("A2", err(Value)),
    ("A3", n(3.0)),
    ("B1", err(NA)),
    ("B2", n(-5.0)),
    ("B3", n(9.0)),
  ])
  check_table(
    [
      // k がエラーなら、array のエラーより先にそれを返す
      ("PERCENTILE(A1:A3,B1)", err(NA)),
      ("PERCENTILE.INC(A1:A3,B1)", err(NA)),
      ("PERCENTILE.EXC(A1:A3,B1)", err(NA)),
      ("QUARTILE(A1:A3,B1)", err(NA)),
      ("QUARTILE.INC(A1:A3,B1)", err(NA)),
      ("QUARTILE.EXC(A1:A3,B1)", err(NA)),
      ("LARGE(A1:A3,B1)", err(NA)),
      ("SMALL(A1:A3,B1)", err(NA)),
      // k が範囲の外の数なら、#NUM! より先に array のエラーを返す
      ("PERCENTILE(A1:A3,B2)", err(Value)),
      ("PERCENTILE.EXC(A1:A3,B2)", err(Value)),
      ("QUARTILE(A1:A3,B2)", err(Value)),
      ("QUARTILE.EXC(A1:A3,B2)", err(Value)),
      ("LARGE(A1:A3,B3)", err(Value)),
      ("SMALL(A1:A3,B2)", err(Value)),
      // array にエラーが無ければ、k の範囲の検査で #NUM!
      ("PERCENTILE(A1,B2)", err(Num)),
      ("QUARTILE(A3,B2)", err(Num)),
      ("LARGE(A1,B3)", err(Num)),
      // エラーが無ければ値
      ("QUARTILE(B2:B3,2)", n(2.0)),
      ("SMALL(B2:B3,1)", n(-5.0)),
    ],
    env,
  )
}

///|
/// 2 つの並びを取る統計の関数は、並びの中の #NULL! をエラーとみなさず、数でない値として除く。
/// 根拠: Excel が保存した値（formulas のコーパス）。値は自分で組んだ。
test "2 つの並びの統計: 並びの中の #NULL!" {
  let env = env_of([
    ("A1", err(Null)),
    ("A2", err(Num)),
    ("A3", n(1.0)),
    ("A4", n(2.0)),
    ("A5", n(4.0)),
    ("B1", err(Ref)),
    ("B2", n(5.0)),
    ("B3", n(2.0)),
    ("B4", n(3.0)),
    ("B5", n(7.0)),
  ])
  check_table(
    [
      // 組 (#NULL!, #REF!) は除き、次の組の #NUM! を返す
      ("COVAR(A1:A2,B1:B2)", err(Num)),
      ("COVARIANCE.S(A1:A2,B1:B2)", err(Num)),
      ("PEARSON(A1:A2,B1:B2)", err(Num)),
      ("RSQ(A1:A2,B1:B2)", err(Num)),
      ("SLOPE(A1:A2,B1:B2)", err(Num)),
      ("INTERCEPT(A1:A2,B1:B2)", err(Num)),
      ("STEYX(A1:A2,B1:B2)", err(Num)),
      ("F.TEST(A1:A2,B1:B2)", err(Num)),
      ("FTEST(A1:A2,B1:B2)", err(Num)),
      // #NULL! の組を除いた残りで計算する
      ("COVAR(A1,B1)", err(Div0)),
      ("SLOPE(A3:A5,B3:B5)=SLOPE(IF(ROW(A3:A5)>0,A3:A5),B3:B5)", b(true)),
      ("F.TEST({1;2;4},B3:B5)=F.TEST(A3:A5,B3:B5)", b(true)),
    ],
    env,
  )
}
