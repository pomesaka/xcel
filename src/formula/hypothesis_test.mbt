///|
/// 推定と検定の関数の Microsoft の文書の例（2026-12-06 に読んだ）。
test "推定と検定: 文書の例" {
  let f_data = [
    [n(6.0), n(20.0)],
    [n(7.0), n(28.0)],
    [n(9.0), n(31.0)],
    [n(15.0), n(38.0)],
    [n(21.0), n(40.0)],
  ]
  check_table(
    [
      ("ROUND(FISHER(0.75),7)", n(0.9729551)),
      ("ROUND(FISHERINV(0.972955),6)", n(0.75)),
      ("ROUND(GAUSS(2),5)", n(0.47725)),
      ("ROUND(PHI(0.75),9)", n(0.301137432)),
      ("ROUND(CONFIDENCE.NORM(0.05,2.5,50),6)", n(0.692952)),
      ("ROUND(CONFIDENCE(0.05,2.5,50),9)", n(0.692951912)),
      ("ROUND(CONFIDENCE.T(0.05,1,50),9)", n(0.284196855)),
      ("ROUND(F.TEST(A1:A5,B1:B5),8)", n(0.64831785)),
      ("ROUND(FTEST(A1:A5,B1:B5),8)", n(0.64831785)),
    ],
    env_of(cells_of(f_data)),
  )
  let t_data = [
    [n(3.0), n(6.0)],
    [n(4.0), n(19.0)],
    [n(5.0), n(3.0)],
    [n(8.0), n(2.0)],
    [n(9.0), n(14.0)],
    [n(1.0), n(4.0)],
    [n(2.0), n(5.0)],
    [n(4.0), n(17.0)],
    [n(5.0), n(1.0)],
  ]
  check_table(
    [
      ("ROUND(T.TEST(A1:A9,B1:B9,2,1),6)", n(0.196016)),
      ("ROUND(TTEST(A1:A9,B1:B9,2,1),5)", n(0.19602)),
      ("T.TEST(A1:A9,B1:B9,3,1)", err(Num)),
      ("T.TEST(A1:A9,B1:B9,2,4)", err(Num)),
      ("T.TEST(A1:A9,B1:B8,2,1)", err(NA)),
      ("T.TEST(A1:A9,B1:B9,\"a\",1)", err(Value)),
      ("ROUND(T.TEST(A1:A9,B1:B9,1,1)*2-T.TEST(A1:A9,B1:B9,2,1),12)", n(0.0)),
    ],
    env_of(cells_of(t_data)),
  )
  let z_data = [3.0, 6.0, 7.0, 8.0, 6.0, 5.0, 4.0, 2.0, 1.0, 9.0].map(x => {
    [n(x)]
  })
  check_table(
    [
      ("ROUND(Z.TEST(A1:A10,4),6)", n(0.090574)),
      ("ROUND(2*MIN(Z.TEST(A1:A10,4),1-Z.TEST(A1:A10,4)),6)", n(0.181148)),
      ("ROUND(Z.TEST(A1:A10,6),6)", n(0.863043)),
      ("ROUND(ZTEST(A1:A10,6),6)", n(0.863043)),
      ("Z.TEST(A1:A10,6,0)", err(Num)),
      ("Z.TEST(C1:C3,6)", err(NA)),
    ],
    env_of(cells_of(z_data)),
  )
  let chi_data = [
    [n(58.0), n(35.0)],
    [n(11.0), n(25.0)],
    [n(10.0), n(23.0)],
    [Empty, Empty],
    [n(45.35), n(47.65)],
    [n(17.56), n(18.44)],
    [n(16.09), n(16.91)],
  ]
  check_table(
    [
      ("ROUND(CHISQ.TEST(A1:B3,A5:B7),7)", n(0.0003082)),
      ("ROUND(CHITEST(A1:B3,A5:B7),7)", n(0.0003082)),
      ("CHISQ.TEST(A1:B3,A5:B6)", err(NA)),
      ("CHISQ.TEST(A1,A5)", err(NA)),
    ],
    env_of(cells_of(chi_data)),
  )
  let p_data = [
    [n(0.0), n(0.2)],
    [n(1.0), n(0.3)],
    [n(2.0), n(0.1)],
    [n(3.0), n(0.4)],
  ]
  check_table(
    [
      ("PROB(A1:A4,B1:B4,2)", n(0.1)),
      ("ROUND(PROB(A1:A4,B1:B4,1,3),12)", n(0.8)),
      ("PROB(A1:A4,B1:B3,1)", err(NA)),
      ("PROB(A1:A4,{0.2;0.3;0.1;0.3},1)", err(Num)),
    ],
    env_of(cells_of(p_data)),
  )
}

///|
/// 文書の Remarks のエラーの条件。
test "推定と検定: エラー" {
  check_table(
    [
      ("FISHER(1)", err(Num)),
      ("FISHER(-1)", err(Num)),
      ("FISHER(\"a\")", err(Value)),
      ("FISHERINV(\"a\")", err(Value)),
      ("FISHERINV(1000)", n(1.0)),
      ("ROUND(FISHERINV(FISHER(-0.3)),12)", n(-0.3)),
      ("CONFIDENCE.NORM(0,2.5,50)", err(Num)),
      ("CONFIDENCE.NORM(1,2.5,50)", err(Num)),
      ("CONFIDENCE.NORM(0.05,0,50)", err(Num)),
      ("CONFIDENCE.NORM(0.05,2.5,0.9)", err(Num)),
      ("CONFIDENCE.NORM(0.05,2.5,50.9)=CONFIDENCE.NORM(0.05,2.5,50)", b(true)),
      ("CONFIDENCE.T(0.05,1,1)", err(Div0)),
      ("F.TEST({1},{1,2})", err(Div0)),
      ("F.TEST({1,1},{1,2})", err(Div0)),
      // 等分散と不等分散の 2 標本は、分散が同じで数が同じなら同じ値
      (
        "ROUND(T.TEST({1,2,3,4},{2,3,4,5},2,2)-T.TEST({1,2,3,4},{2,3,4,5},2,3),12)",
        n(0.0),
      ),
    ],
    env_of([]),
  )
}

///|
/// 行の並びの表を、A1 から始まるセルの組にする。Empty のセルは置かない。
fn cells_of(rows : Array[Array[@core.Value]]) -> Array[(String, @core.Value)] {
  let out = []
  for r, row in rows {
    for c, v in row {
      if !(v is Empty) {
        out.push((@core.col_to_letters(c) + (r + 1).to_string(), v))
      }
    }
  }
  out
}

///|
/// T.TEST の対の検定（type 1）の、要素のエラー。組を前から見て、array1 の要素のエラー、無ければ array2 の要素の
/// エラーを返し、組のエラーが #NULL! ならその組を除く。根拠: Excel が保存した値（formulas のコーパス）。値は自分で組んだ。
test "T.TEST: 対の検定の要素のエラー" {
  let env = env_of([
    ("A1", n(1.0)),
    ("A2", err(Value)),
    ("A3", n(4.0)),
    ("A4", n(6.0)),
    ("B1", err(NA)),
    ("B2", err(Div0)),
    ("B3", n(2.0)),
    ("B4", n(3.0)),
    ("C1", err(Null)),
    ("C2", err(Num)),
    ("D1", err(Ref)),
    ("D2", n(1.0)),
    ("E1", err(Null)),
    ("E2", n(4.0)),
    ("E3", n(7.0)),
    ("F1", err(Ref)),
    ("F2", n(1.0)),
    ("F3", n(2.0)),
  ])
  check_table(
    [
      // 先の組の array2 のエラーが、後の組の array1 のエラーより先
      ("T.TEST(A1:A2,B1:B2,2,1)", err(NA)),
      ("TTEST(A1:A2,B1:B2,2,1)", err(NA)),
      // 同じ組では array1 のエラーが先
      ("T.TEST(A2:A3,B2:B3,2,1)", err(Value)),
      // 組のエラーが #NULL! なら除き、次の組のエラーを返す
      ("T.TEST(C1:C2,D1:D2,2,1)", err(Num)),
      ("T.TEST(B2:B3,C1:C2,2,1)", err(Div0)),
      // #NULL! の組を除いた残りで検定する
      ("T.TEST(E1:E3,F1:F3,2,1)=T.TEST(E2:E3,F2:F3,2,1)", b(true)),
    ],
    env,
  )
}

///|
/// Z.TEST は x、sigma、array の順に読み、先に出たエラーを返す。根拠: Excel が保存した値（formulas のコーパス）。
/// 値は自分で組んだ。
test "Z.TEST: 引数のエラーの先後" {
  let env = env_of([
    ("A1", n(1.0)),
    ("A2", err(Value)),
    ("B1", err(NA)),
    ("B2", err(Name)),
    ("B3", err(Null)),
  ])
  check_table(
    [
      ("Z.TEST(A1:A2,B1)", err(NA)),
      ("ZTEST(A1:A2,B1)", err(NA)),
      ("Z.TEST(A1:A2,3,B2)", err(Name)),
      ("Z.TEST(A1:A2,B3,B2)", err(Null)),
      // 引数がエラーでなければ array のエラー
      ("Z.TEST(A1:A2,3)", err(Value)),
      ("Z.TEST(A1:A2,3,2)", err(Value)),
      // 数の無い array は #N/A
      ("Z.TEST(B4:B5,3)", err(NA)),
    ],
    env,
  )
}

///|
/// CHISQ.TEST は actual、expected の順に要素のエラーを返し、#NULL! はエラーとみなさない。数の組が無ければ #DIV/0!。
/// 根拠: Excel が保存した値（formulas のコーパス）。値は自分で組んだ。
test "CHISQ.TEST: 要素のエラーと数の組の無い並び" {
  let env = env_of([
    ("A1", n(1.0)),
    ("A2", err(Value)),
    ("B1", err(NA)),
    ("B2", n(2.0)),
    ("C1", err(Null)),
    ("C2", err(Num)),
    ("D1", err(Ref)),
    ("D2", n(1.0)),
    ("E1", t("x")),
    ("E2", n(3.0)),
    ("F1", b(true)),
  ])
  check_table(
    [
      // expected の前のエラーより、actual の後ろのエラーが先
      ("CHISQ.TEST(A1:A2,B1:B2)", err(Value)),
      ("CHITEST(A1:A2,B1:B2)", err(Value)),
      // #NULL! は飛ばす
      ("CHISQ.TEST(C1:C2,D1:D2)", err(Num)),
      // 数の組が 1 つも無ければ #DIV/0!
      ("CHISQ.TEST(E1:E2,F1:F2)", err(Div0)),
      ("CHISQ.TEST({1,2},{3,0})", err(Div0)),
      ("ROUND(CHISQ.TEST({2,8},{5,5}),10)", n(0.0577795711)),
    ],
    env,
  )
}
