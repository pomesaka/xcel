///|
/// SUBTOTAL の文書の例（2026-12-06 に読んだ）と、AGGREGATE の文書の例。
/// AGGREGATE の例は、2026-12-06 に文書が読めなかった（403）ので覚えから写した。
/// FIXME: AGGREGATE の例の値を文書で確かめ直す。
test "SUBTOTAL と AGGREGATE: 文書の例" {
  let env = env_of(
    [
      ..column_of("A", 2, nums([120.0, 10.0, 150.0, 23.0])),
      ..column_of("C", 1, [
        err(Div0),
        n(72.0),
        n(30.0),
        err(Num),
        n(31.0),
        n(96.0),
        n(32.0),
        n(81.0),
        n(33.0),
        n(53.0),
        n(34.0),
      ]),
      ..column_of(
        "D",
        1,
        nums([82.0, 65.0, 95.0, 63.0, 53.0, 71.0, 55.0, 83.0, 100.0, 91.0, 89.0]),
      ),
    ],
  )
  check_table(
    [
      ("SUBTOTAL(9,A2:A5)", n(303.0)),
      ("SUBTOTAL(1,A2:A5)", n(75.75)),
      ("AGGREGATE(4,6,C1:C11)", n(96.0)),
      ("AGGREGATE(14,6,C1:C11,3)", n(72.0)),
      ("AGGREGATE(15,6,C1:C11)", err(Value)),
      ("AGGREGATE(12,6,C1:C11,D1:D11)", n(68.0)),
      ("MAX(C1:C2)", err(Div0)),
    ],
    env,
  )
}

///|
/// 番号ごとの集計と、エラー値、文字列、論理値、空のセルの扱い。
test "SUBTOTAL と AGGREGATE: 番号ごとの集計" {
  // B1:B6 は 2, 4, "x", TRUE, 空, 6
  let env = env_of(
    [
      ..column_of("B", 1, [n(2.0), n(4.0), t("x"), b(true)]),
      ("B6", n(6.0)),
      ..column_of("E", 1, [n(1.0), err(NA), n(3.0)]),
    ],
  )
  check_table(
    [
      ("SUBTOTAL(1,B1:B6)", n(4.0)),
      ("SUBTOTAL(101,B1:B6)", n(4.0)),
      ("SUBTOTAL(2,B1:B6)", n(3.0)),
      ("SUBTOTAL(3,B1:B6)", n(5.0)),
      ("SUBTOTAL(4,B1:B6)", n(6.0)),
      ("SUBTOTAL(5,B1:B6)", n(2.0)),
      ("SUBTOTAL(6,B1:B6)", n(48.0)),
      ("SUBTOTAL(7,B1:B6)", n(2.0)),
      ("ROUND(SUBTOTAL(8,B1:B6),10)", n(1.6329931619)),
      ("SUBTOTAL(9,B1:B6)", n(12.0)),
      ("SUBTOTAL(10,B1:B6)", n(4.0)),
      ("ROUND(SUBTOTAL(11,B1:B6),10)", n(2.6666666667)),
      ("SUBTOTAL(109,B1:B2,B6)", n(12.0)),
      // 番号の外
      ("SUBTOTAL(0,B1:B6)", err(Value)),
      ("SUBTOTAL(12,B1:B6)", err(Value)),
      ("SUBTOTAL(112,B1:B6)", err(Value)),
      ("SUBTOTAL(9)", err(Value)),
      // 数の無い集計
      ("SUBTOTAL(1,B5)", err(Div0)),
      ("SUBTOTAL(4,B5)", n(0.0)),
      ("SUBTOTAL(6,B5)", n(0.0)),
      ("SUBTOTAL(7,B1)", err(Div0)),
      // エラー値は、COUNT と COUNTA を除いて伝わる
      ("SUBTOTAL(9,E1:E3)", err(NA)),
      ("SUBTOTAL(2,E1:E3)", n(2.0)),
      ("SUBTOTAL(3,E1:E3)", n(3.0)),
      // AGGREGATE の options: 0 と 4 はエラー値を伝え、6 は飛ばす
      ("AGGREGATE(9,0,E1:E3)", err(NA)),
      ("AGGREGATE(9,4,E1:E3)", err(NA)),
      ("AGGREGATE(9,6,E1:E3)", n(4.0)),
      ("AGGREGATE(9,,E1:E3)", err(NA)),
      ("AGGREGATE(3,6,E1:E3)", n(2.0)),
      ("AGGREGATE(9,8,E1:E3)", err(Value)),
      ("AGGREGATE(20,6,E1:E3)", err(Value)),
      ("AGGREGATE(13,6,B1:B6)", err(NA)),
      ("AGGREGATE(12,6,B1:B6)", n(4.0)),
      // 配列の形（14〜19）は配列も取る
      ("AGGREGATE(15,6,{5,1,4},2)", n(4.0)),
      ("AGGREGATE(14,6,{5,1,4},4)", err(Num)),
      ("AGGREGATE(16,6,{1,2,3,4,5},0.25)", n(2.0)),
      ("AGGREGATE(17,6,{1,2,3,4,5},3)", n(4.0)),
      ("AGGREGATE(18,6,{1,2,3,4,5},0.5)", n(3.0)),
      ("AGGREGATE(19,6,{1,2,3,4,5},2)", n(3.0)),
      ("AGGREGATE(19,6,{1,2,3,4,5},4)", err(Num)),
      ("AGGREGATE(14,6,E1:E3,1)", n(3.0)),
      ("AGGREGATE(14,4,E1:E3,1)", err(NA)),
    ],
    env,
  )
}

///|
/// 行列の関数の例。MMULT、MDETERM、MINVERSE の値は、文書が読めなかった（403）ので覚えから写し、手で計算して確かめた。
test "行列の関数" {
  let env = env_of(
    [
      ..column_of("A", 1, [n(1.0), n(7.0)]),
      ..column_of("B", 1, [n(3.0), n(2.0)]),
      ("C1", t("x")),
    ],
  )
  check_table(
    [
      ("INDEX(MMULT(A1:B2,{2,0;0,2}),1,1)", n(2.0)),
      ("INDEX(MMULT(A1:B2,{2,0;0,2}),1,2)", n(6.0)),
      ("INDEX(MMULT(A1:B2,{2,0;0,2}),2,1)", n(14.0)),
      ("INDEX(MMULT(A1:B2,{2,0;0,2}),2,2)", n(4.0)),
      ("MMULT({1,2,3},{4;5;6})", n(32.0)),
      ("ROWS(MMULT({1;2},{3,4}))", n(2.0)),
      ("MMULT({1,2},{1,2})", err(Value)),
      ("MMULT(A1:C1,{1;2;3})", err(Value)),
      ("MMULT({1,2},{1;#N/A})", err(NA)),
      ("ROUND(MDETERM({1,3,8,5;1,3,6,1;1,1,1,0;7,3,10,2}),8)", n(88.0)),
      ("ROUND(MDETERM({3,6,1;1,1,0;3,10,2}),8)", n(1.0)),
      ("ROUND(MDETERM({3,6;1,1}),8)", n(-3.0)),
      ("MDETERM({1,3,8,5;1,3,6,1})", err(Value)),
      ("MDETERM({1,2;2,4})", n(0.0)),
      ("ROUND(INDEX(MINVERSE({4,-1;2,0}),1,2),10)", n(0.5)),
      ("ROUND(INDEX(MINVERSE({4,-1;2,0}),2,1),10)", n(-1.0)),
      ("ROUND(INDEX(MINVERSE({4,-1;2,0}),2,2),10)", n(2.0)),
      ("ROUND(INDEX(MINVERSE({1,2,1;3,4,-1;0,2,0}),1,3),10)", n(-0.75)),
      ("ROUND(INDEX(MINVERSE({1,2,1;3,4,-1;0,2,0}),3,1),10)", n(0.75)),
      ("MINVERSE({1,2;2,4})", err(Num)),
      ("MINVERSE({1,2,3})", err(Value)),
      ("SUM(MUNIT(3))", n(3.0)),
      ("INDEX(MUNIT(3),2,2)", n(1.0)),
      ("INDEX(MUNIT(3),2,3)", n(0.0)),
      ("MUNIT(1)", n(1.0)),
      ("MUNIT(0)", err(Value)),
      // 行列と逆行列の積は単位行列
      ("ROUND(SUM(MMULT({2,1;1,3},MINVERSE({2,1;1,3}))-MUNIT(2)),10)", n(0.0)),
    ],
    env,
  )
}

///|
/// 乱数の関数は、値の範囲と形を確かめる（値そのものは毎回変わる）。
test "乱数の関数" {
  let env = env_of([])
  for _ in 0..<50 {
    check_table(
      [
        ("AND(RAND()>=0,RAND()<1)", b(true)),
        ("LET(x,RANDBETWEEN(1,3),AND(x>=1,x<=3,x=INT(x)))", b(true)),
        ("LET(x,RANDBETWEEN(-2.5,-1.5),x=-2)", b(true)),
        (
          "LET(a,RANDARRAY(4,3,5,7,TRUE),AND(ROWS(a)=4,COLUMNS(a)=3,MIN(a)>=5,MAX(a)<=7,SUM(MAP(a,LAMBDA(x,x-INT(x))))=0))",
          b(true),
        ),
        ("LET(a,RANDARRAY(3,2,-1,1),AND(MIN(a)>=-1,MAX(a)<1))", b(true)),
      ],
      env,
    )
  }
  check_table(
    [
      ("RANDBETWEEN(3,1)", err(Num)),
      ("RANDBETWEEN(1.2,1.8)", err(Num)),
      ("RANDARRAY(0)", err(Calc)),
      ("RANDARRAY(-1)", err(Value)),
      ("RANDARRAY(1,1,2,1)", err(Value)),
      ("RANDARRAY(1,1,0.5,2,TRUE)", err(Value)),
      ("RAND(1)", err(Value)),
    ],
    env,
  )
  assert_true(@formula.parse("1+RANDARRAY(2)").is_volatile())
}

///|
/// 範囲の中の SUBTOTAL と AGGREGATE の式のセルと、隠れた行を除く。
/// 根拠: SUBTOTAL の文書「入れ子の小計は無視する」「1〜11 は手で隠した行を含め、101〜111 は除く」、
/// AGGREGATE の文書の options の表。
test "SUBTOTAL と AGGREGATE: 入れ子の集計と隠れた行を除く" {
  // A1:A6 は 1, 2, 小計 3, 4, 5, 小計 9。行 4（値 4）を隠す
  let env = env_of(
    [
      ..column_of("A", 1, nums([1.0, 2.0, 3.0, 4.0, 5.0, 9.0])),
      ("B1", n(10.0)),
      ("B2", n(20.0)),
      ("C1", err(Div0)),
      ("C2", n(7.0)),
    ],
    formulas=[
      ("A3", "SUBTOTAL(9,A1:A2)"),
      ("A6", "AGGREGATE(9,0,A4:A5)"),
      ("B2", "SUM(B1)*2"),
    ],
    hidden_rows=[4],
  )
  check_table(
    [
      ("SUBTOTAL(9,A1:A6)", n(12.0)),
      ("SUBTOTAL(109,A1:A6)", n(8.0)),
      ("SUBTOTAL(103,A1:A6)", n(3.0)),
      // ほかの関数の式は除かない
      ("SUBTOTAL(9,B1:B2)", n(30.0)),
      // SUM は除かない
      ("SUM(A1:A6)", n(24.0)),
      // 配列は除かない
      ("SUBTOTAL(109,{1,2})", n(3.0)),
      // options: 0 は入れ子を除き、隠れた行は数える。1 は両方を除く。4 は何も除かない。5 は隠れた行だけを除く
      ("AGGREGATE(9,0,A1:A6)", n(12.0)),
      ("AGGREGATE(9,1,A1:A6)", n(8.0)),
      ("AGGREGATE(9,4,A1:A6)", n(24.0)),
      ("AGGREGATE(9,5,A1:A6)", n(20.0)),
      ("AGGREGATE(9,3,A1:A6,C1:C2)", n(15.0)),
      ("AGGREGATE(9,7,A1:A6,C1:C2)", n(27.0)),
      // 配列の形は隠れた行を見ない
      ("AGGREGATE(14,7,A1:A6,1)", n(9.0)),
    ],
    env,
  )
}

///|
/// フィルターで隠れた行は、SUBTOTAL ではどの番号でも除き、AGGREGATE では隠れた行を除く options のときだけ除く。
/// 根拠: SUBTOTAL の文書「フィルターの結果に入らない行は、function_num によらず無視する」。
test "SUBTOTAL と AGGREGATE: フィルターで隠れた行" {
  // A1:A4 は 1, 2, 4, 8。行 2 を手で隠し、行 3 をフィルターで隠す
  let env = env_of(
    column_of("A", 1, nums([1.0, 2.0, 4.0, 8.0])),
    hidden_rows=[2],
    filtered_rows=[3],
  )
  check_table(
    [
      ("SUBTOTAL(9,A1:A4)", n(11.0)),
      ("SUBTOTAL(109,A1:A4)", n(9.0)),
      ("AGGREGATE(9,4,A1:A4)", n(15.0)),
      ("AGGREGATE(9,5,A1:A4)", n(9.0)),
      ("SUM(A1:A4)", n(15.0)),
    ],
    env,
  )
}
