///|
/// LINEST、LOGEST、TREND、GROWTH の文書の例。LINEST と GROWTH は support.microsoft.com の文書（2026-12-06 に読んだ）
/// から写した。LOGEST と TREND の文書は例が画像で読めず、例の値は覚えから写した（LOGEST の 1.4633 だけは文書の文にある）。
/// 覚えから写した値は、この実装と文書の桁まで一致した（TREND の 12 か月目の値は覚え違いで、13〜17 か月目と
/// 同じ直線の上の値に直した）。
/// FIXME: LOGEST と TREND の例の値を、文書で確かめ直す。
test "回帰の関数: 文書の例" {
  let env = env_of(
    [
      // LINEST の例 1
      ..column_of("A", 2, nums([1.0, 9.0, 5.0, 7.0])),
      ..column_of("B", 2, nums([0.0, 4.0, 2.0, 3.0])),
      // LINEST の例 2
      ..column_of("C", 2, nums([1.0, 2.0, 3.0, 4.0, 5.0, 6.0])),
      ..column_of(
        "D",
        2,
        nums([3100.0, 4500.0, 4400.0, 5400.0, 7500.0, 8100.0]),
      ),
      // LINEST の例 3（重回帰）は F2:J12
      ..column_of(
        "F",
        2,
        nums([
          2310.0, 2333.0, 2356.0, 2379.0, 2402.0, 2425.0, 2448.0, 2471.0, 2494.0,
          2517.0, 2540.0,
        ]),
      ),
      ..column_of(
        "G",
        2,
        nums([2.0, 2.0, 3.0, 3.0, 2.0, 4.0, 2.0, 2.0, 3.0, 4.0, 2.0]),
      ),
      ..column_of(
        "H",
        2,
        nums([2.0, 2.0, 1.5, 2.0, 3.0, 2.0, 1.5, 2.0, 3.0, 4.0, 3.0]),
      ),
      ..column_of(
        "I",
        2,
        nums([20.0, 12.0, 33.0, 43.0, 53.0, 23.0, 99.0, 34.0, 23.0, 55.0, 22.0]),
      ),
      ..column_of(
        "J",
        2,
        nums([
          142000.0, 144000.0, 151000.0, 150000.0, 139000.0, 169000.0, 126000.0, 142900.0,
          163000.0, 169000.0, 149000.0,
        ]),
      ),
      // GROWTH と LOGEST の例
      ..column_of("K", 2, nums([11.0, 12.0, 13.0, 14.0, 15.0, 16.0])),
      ..column_of(
        "L",
        2,
        nums([33100.0, 47300.0, 69000.0, 102000.0, 150000.0, 220000.0]),
      ),
      ..column_of("K", 9, nums([17.0, 18.0])),
      // TREND の例
      ..column_of(
        "M",
        2,
        nums([
          133890.0, 135000.0, 135790.0, 137300.0, 138130.0, 139100.0, 139900.0, 141120.0,
          141890.0, 143230.0, 144000.0, 145290.0,
        ]),
      ),
      ..column_of("N", 2, nums([13.0, 14.0, 15.0, 16.0, 17.0])),
    ],
  )
  let lin = "LINEST(J2:J12,F2:I12,TRUE,TRUE)"
  check_table(
    [
      // 例 1: 3 番目の引数（const）を省いているので b を求める。文書の値は 2 と 1
      ("INDEX(LINEST(A2:A5,B2:B5,,FALSE),1,1)", n(2.0)),
      // 形が合わなければ、y に空のセル（A6）があっても #REF!（pycel の stats.xlsx）
      ("LINEST(A2:A6,B2:B5)", err(Ref)),
      ("ROUND(INDEX(LINEST(A2:A5,B2:B5,,FALSE),1,2),10)", n(1.0)),
      ("ROUND(SUM(LINEST(D2:D7,C2:C7)*{9,1}),6)", n(11000.0)),
      ("ROUND(INDEX(\{lin},1,1),7)", n(-234.2371645)),
      ("ROUND(INDEX(\{lin},2,1),8)", n(13.26801148)),
      ("ROUND(INDEX(\{lin},3,1),9)", n(0.996747993)),
      ("ROUND(INDEX(\{lin},4,1),7)", n(459.7536742)),
      ("INDEX(\{lin},4,2)", n(6.0)),
      ("ROUND(INDEX(\{lin},5,1),0)", n(1732393319.0)),
      ("ROWS(\{lin})", n(5.0)),
      ("COLUMNS(\{lin})", n(5.0)),
      ("INDEX(\{lin},3,3)", err(NA)),
      // 例 5 の t 値（年数の係数 / その標準誤差）
      ("ROUND(ABS(INDEX(\{lin},1,1)/INDEX(\{lin},2,1)),1)", n(17.7)),
      ("ROUND(INDEX(GROWTH(L2:L7,K2:K7),1,1),0)", n(32618.0)),
      ("ROUND(INDEX(GROWTH(L2:L7,K2:K7),2,1),0)", n(47729.0)),
      ("ROUND(INDEX(GROWTH(L2:L7,K2:K7),3,1),0)", n(69841.0)),
      ("ROUND(INDEX(GROWTH(L2:L7,K2:K7),4,1),0)", n(102197.0)),
      ("ROUND(INDEX(GROWTH(L2:L7,K2:K7),5,1),0)", n(149542.0)),
      ("ROUND(INDEX(GROWTH(L2:L7,K2:K7),6,1),0)", n(218822.0)),
      ("ROUND(INDEX(GROWTH(L2:L7,K2:K7,K9:K10),1,1),0)", n(320197.0)),
      ("ROUND(INDEX(GROWTH(L2:L7,K2:K7,K9:K10),2,1),0)", n(468536.0)),
      ("ROUND(GROWTH(L2:L7,K2:K7,17),0)", n(320197.0)),
      ("ROUND(INDEX(LOGEST(L2:L7,K2:K7,TRUE,FALSE),1,1),4)", n(1.4633)),
      ("ROUND(INDEX(LOGEST(L2:L7,K2:K7,TRUE,FALSE),1,1),9)", n(1.463275628)),
      ("ROUND(INDEX(LOGEST(L2:L7,K2:K7,TRUE,FALSE),1,2),7)", n(495.3047702)),
      ("ROUND(INDEX(TREND(M2:M13),1,1),4)", n(133953.3333)),
      ("ROUND(INDEX(TREND(M2:M13),12,1),4)", n(145153.3333)),
      ("ROUND(INDEX(TREND(M2:M13,SEQUENCE(12),N2:N6),1,1),4)", n(146171.5152)),
      ("ROUND(INDEX(TREND(M2:M13,,N2:N6),5,1),4)", n(150244.2424)),
    ],
    env,
  )
}

///|
/// 引数の形、const、共線の列、エラー。
test "回帰の関数: 形とエラー" {
  let env = env_of(
    [
      // y = 2x1 + 3x2 + 1 の 5 つの観測。x3 = 2*x1 で共線
      ..column_of("A", 1, nums([1.0, 2.0, 3.0, 4.0, 5.0])),
      ..column_of("B", 1, nums([2.0, 1.0, 4.0, 3.0, 5.0])),
      ..column_of("C", 1, nums([2.0, 4.0, 6.0, 8.0, 10.0])),
      ..column_of("D", 1, nums([9.0, 8.0, 19.0, 18.0, 26.0])),
      ("E1", t("x")),
      ("E2", n(-1.0)),
      ("F1", n(1.0)),
      ("F2", err(NA)),
      ("F3", err(Div0)),
    ],
  )
  check_table(
    [
      ("ROUND(INDEX(LINEST(D1:D5,A1:B5),1,1),10)", n(3.0)),
      ("ROUND(INDEX(LINEST(D1:D5,A1:B5),1,2),10)", n(2.0)),
      ("ROUND(INDEX(LINEST(D1:D5,A1:B5),1,3),10)", n(1.0)),
      // 行の向きでも同じ
      ("ROUND(INDEX(LINEST(TRANSPOSE(D1:D5),TRANSPOSE(A1:B5)),1,1),10)", n(3.0)),
      // 共線の列（C は A の 2 倍）は係数と標準誤差を 0 にし、自由度を 1 つ増やす
      ("ROUND(INDEX(LINEST(D1:D5,A1:C5,TRUE,TRUE),1,1),10)", n(0.0)),
      ("ROUND(INDEX(LINEST(D1:D5,A1:C5,TRUE,TRUE),2,1),10)", n(0.0)),
      ("ROUND(INDEX(LINEST(D1:D5,A1:C5,TRUE,TRUE),1,3),10)", n(2.0)),
      ("INDEX(LINEST(D1:D5,A1:C5,TRUE,TRUE),4,2)", n(2.0)),
      // const が偽なら b は 0 で、se_b は #N/A
      ("INDEX(LINEST({2;4;6},{1;2;3},FALSE),1,2)", n(0.0)),
      ("ROUND(INDEX(LINEST({2;4;6},{1;2;3},FALSE),1,1),10)", n(2.0)),
      ("INDEX(LINEST({2;4;7},{1;2;3},FALSE,TRUE),2,2)", err(NA)),
      ("INDEX(LINEST({2;4;7},{1;2;3},FALSE,TRUE),4,2)", n(2.0)),
      ("INDEX(LOGEST({2;4;8},{1;2;3},FALSE),1,2)", n(1.0)),
      // known_x's を省くと 1, 2, 3, ...
      ("ROUND(INDEX(LINEST({3;5;7}),1,1),10)", n(2.0)),
      ("ROUND(INDEX(LINEST({3;5;7}),1,2),10)", n(1.0)),
      // y が 2 行 2 列なら x も同じ形で 1 つの変数。結果は new_x's と同じ形
      ("ROUND(INDEX(TREND({1,3;5,7},{0,1;2,3},{4,5}),1,2),10)", n(11.0)),
      ("COLUMNS(TREND({1,3;5,7},{0,1;2,3},{4,5}))", n(2.0)),
      ("ROUND(TREND({1;3;5},{1;2;3},4),10)", n(7.0)),
      ("ROUND(TREND({1;3;5},{1;2;3},4,FALSE),10)", n(6.2857142857)),
      ("ROUND(GROWTH({2;4;8},{1;2;3},4),10)", n(16.0)),
      // 形が合わない、数でない値、0 以下の y
      ("LINEST({1;2;3},{1;2})", err(Ref)),
      ("TREND(D1:D5,A1:B5,{1,2,3})", err(Ref)),
      ("LINEST(D1:D2,E1:E2)", err(Value)),
      ("LOGEST({1;0;3})", err(Num)),
      ("GROWTH(E2:E3)", err(Value)),
      ("GROWTH({1;-1})", err(Num)),
      // 引数のどこかにエラー値があれば、そのエラーでなく #VALUE!（Excel が保存した値から）
      ("LINEST(F1:F3)", err(Value)),
      ("LINEST({1;2;3},F1:F3)", err(Value)),
      ("LOGEST({1;2;3},{1;2;3},F2)", err(Value)),
      ("LINEST({1;2;3},{1;2;3},TRUE,F3)", err(Value)),
      ("TREND({1;3;5},{1;2;3},F2)", err(Value)),
      ("GROWTH({2;4;8},{1;2;3},F2:F3)", err(Value)),
      ("TREND({1;3;5},{1;2;3},4,F2)", err(Value)),
    ],
    env,
  )
}
