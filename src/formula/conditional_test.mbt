///|
fn conditional_env() -> @formula.Env {
  env_of([
    ("A1", n(1.0)),
    ("A2", n(2.0)),
    ("A3", n(3.0)),
    ("A4", t("x")),
    ("B1", n(10.0)),
    ("B2", n(20.0)),
    ("B3", n(30.0)),
    ("B4", n(40.0)),
    ("B5", n(50.0)),
    ("C1", t("a")),
    ("C2", t("b")),
    ("C3", t("A")),
    ("C4", t("b")),
    ("C5", t("a")),
    ("D1", b(true)),
    ("D2", b(false)),
    ("D3", n(5.0)),
    ("F1", err(NA)),
    ("F2", n(7.0)),
    ("G1", n(0.0)),
    ("G2", n(1.0)),
  ])
}

///|
test "SUMIFS" {
  check_table(
    [
      // 条件は大文字小文字を区別しない
      ("SUMIFS(B1:B5,C1:C5,\"a\")", n(90.0)),
      ("SUMIFS(B1:B5,C1:C5,\"a\",A1:A5,\">1\")", n(30.0)),
      // 根拠: SUMIFS の文書。criteria_range は sum_range と同じ行と列の数
      ("SUMIFS(B1:B5,C1:C4,\"a\")", err(Value)),
      ("SUMIFS(B1:B5,C1:C5)", err(Value)),
      ("SUMIFS(B1:B5,C1:C5,\"a\",A1:A5)", err(Value)),
      // 根拠: SUMIFS の文書。sum_range の TRUE は 1、FALSE は 0
      ("SUMIFS(D1:D3,B1:B3,\">0\")", n(6.0)),
      // 当たった位置のエラーは伝わり、当たらない位置のエラーは見ない
      ("SUMIFS(F1:F2,B1:B2,\">0\")", err(NA)),
      ("SUMIFS(F1:F2,B1:B2,20)", n(7.0)),
      // 列全体。シートの大きさの外は空で、足す値が無い
      ("SUMIFS(B:B,C:C,\"b\")", n(60.0)),
      ("SUMIFS(B1:B5,C1:C5,\"z\")", n(0.0)),
    ],
    conditional_env(),
  )
}

///|
test "COUNTIFS と COUNTIF" {
  check_table(
    [
      ("COUNTIFS(C1:C5,\"a\",B1:B5,\">=30\")", n(2.0)),
      ("COUNTIFS(C1:C5,\"a\")", n(3.0)),
      // 根拠: COUNTIFS の文書。追加の範囲は最初の範囲と同じ行と列の数
      ("COUNTIFS(C1:C5,\"a\",B1:B4,\">=30\")", err(Value)),
      ("COUNTIFS(C1:C5)", err(Value)),
      // 根拠: COUNTIFS の文書。空のセルを指す条件は 0 として扱う
      ("COUNTIFS(G1:G2,E1)", n(1.0)),
      ("COUNTIF(G1:G2,E1)", n(1.0)),
      ("COUNTIF(A1:A5,E1)", n(0.0)),
      // 列全体の空のセルは、シートの大きさの外も数える
      ("COUNTIFS(H:H,\"\")", n(1048576.0)),
      ("COUNTIF(H:H,\"\")", n(1048576.0)),
      ("COUNTIFS(A:A,\">0\",B:B,\">0\")", n(3.0)),
      ("COUNTIF({1,2,3},\">1\")", n(2.0)),
      // エラー値の条件は、同じエラー値のセルを数える（POI の FormulaEvalTestData_Copy.xlsx を Excel で保存した値）
      ("COUNTIF(F1:F2,NA())", n(1.0)),
      // 範囲ごとに始まりの行とシートが違っても、左上からのずれが同じセルどうしで照らす。
      // B は 6 行目から、A3 から始まる範囲は A5 から空。シートの大きさ（100 行）の外も数える
      ("COUNTIFS(B1:B200,\"\",A3:A202,\"\")", n(195.0)),
      ("COUNTIFS(B1:B200,\"\",Sheet2!A1:A200,\"\")", n(195.0)),
      ("COUNTIFS(B1:B200,\">0\",C1:C200,\"<>z\")", n(5.0)),
      ("COUNTIFS(H1:H1000,\"\",I5:I1004,\"\")", n(1000.0)),
    ],
    conditional_env(),
  )
}

///|
test "AVERAGEIF と AVERAGEIFS" {
  check_table(
    [
      ("AVERAGEIF(C1:C5,\"a\",B1:B5)", n(30.0)),
      // 根拠: AVERAGEIF の文書。average_range を省くと range を平均する
      ("AVERAGEIF(B1:B5,\">25\")", n(40.0)),
      // 根拠: AVERAGEIF の文書。当たるセルが無ければ #DIV/0!
      ("AVERAGEIF(C1:C5,\"z\",B1:B5)", err(Div0)),
      // 根拠: AVERAGEIF の文書。average_range は左上から range と同じ大きさ
      ("AVERAGEIF(C1:C5,\"a\",B1)", n(30.0)),
      // 根拠: AVERAGEIF の文書。average_range の空のセルは無視する
      ("AVERAGEIF(C1:C5,\"a\",I1:I5)", err(Div0)),
      ("AVERAGEIF(A1:A5,\">=1\")", n(2.0)),
      // 根拠: AVERAGEIF の文書。range の TRUE と FALSE は無視する
      ("AVERAGEIF(D1:D3,\"<>0\")", n(5.0)),
      // 根拠: AVERAGEIFS の文書。当たったセルが数にならなければ #DIV/0!
      ("AVERAGEIFS(C1,B1,\">0\")", err(Div0)),
      ("AVERAGEIFS(B1:B5,C1:C5,\"b\")", n(30.0)),
      ("AVERAGEIFS(B1:B5,C1:C5,\"a\",A1:A5,\"<3\")", n(10.0)),
      // 根拠: AVERAGEIFS の文書。当たるセルが無ければ #DIV/0!、範囲は average_range と同じ大きさ
      ("AVERAGEIFS(B1:B5,C1:C5,\"z\")", err(Div0)),
      ("AVERAGEIFS(B1:B5,C1:C3,\"a\")", err(Value)),
      ("MAXIFS(B1:B5,C1:C5,\"a\")", n(50.0)),
      ("MINIFS(B1:B5,C1:C5,\"a\")", n(10.0)),
      ("MAXIFS(B1:B5,C1:C5,\"z\")", n(0.0)),
      ("MAXIFS(B1:B5,C1:C4,\"a\")", err(Value)),
      // 数でない値は飛ばす
      ("MAXIFS(D1:D3,B1:B3,\">0\")", n(5.0)),
      // 当たったセルのエラーは伝わり、当たらないセルのエラーは見ない
      ("MAXIFS(F1:F2,B1:B2,\">0\")", err(NA)),
      ("MINIFS(F1:F2,B1:B2,20)", n(7.0)),
    ],
    conditional_env(),
  )
}
