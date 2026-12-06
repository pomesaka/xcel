///|
/// 日付、文字、情報、検索の関数の Microsoft の文書の例（2026-12-06 に読んだ）。
test "日付、文字、情報、検索の関数: 文書の例" {
  let env = env_of(
    [
      // 2012/3/9、2012/1/1、2012/7/30
      ("A2", n(40977.0)),
      ("B2", n(40909.0)),
      ("B3", n(41120.0)),
      // DAYS360 の例: 2011/1/1、2011/1/30、2011/2/1、2011/12/31
      ..column_of("C", 2, nums([40544.0, 40573.0, 40575.0, 40908.0])),
      // REPLACE の例
      ..column_of("D", 2, [t("abcdefghijk"), n(2009.0), n(123456.0)]),
      // T と N の例
      ..column_of("E", 2, [t("Rainfall"), n(19.0), b(true)]),
      ..column_of("F", 2, [n(7.0), t("Even"), b(true), n(40650.0)]),
      // FIXED の例
      ..column_of("G", 2, nums([1234.567, -1234.567, 44.332])),
      // IS 関数の例
      ..column_of("H", 2, [
        t("Gold"),
        t("Region1"),
        err(Ref),
        n(330.92),
        err(NA),
      ]),
      // TYPE と ERROR.TYPE の例
      ("I2", t("Smith")),
      ..column_of("J", 2, [err(Null), err(Div0)]),
      // TRANSPOSE を確かめる 2 行 3 列
      ..column_of("K", 1, nums([1.0, 4.0])),
      ..column_of("L", 1, nums([2.0, 5.0])),
      ..column_of("M", 1, nums([3.0, 6.0])),
    ],
  )
  check_table(
    [
      ("WEEKNUM(A2)", n(10.0)),
      ("WEEKNUM(A2,2)", n(11.0)),
      ("ISOWEEKNUM(A2)", n(10.0)),
      ("ROUND(YEARFRAC(B2,B3),8)", n(0.58055556)),
      ("ROUND(YEARFRAC(B2,B3,1),8)", n(0.57650273)),
      ("ROUND(YEARFRAC(B2,B3,3),8)", n(0.57808219)),
      ("DAYS360(C3,C4)", n(1.0)),
      ("DAYS360(C2,C5)", n(360.0)),
      ("DAYS360(C2,C4)", n(30.0)),
      ("ROUND(TIMEVALUE(\"2:24 AM\"),2)", n(0.1)),
      ("ROUND(TIMEVALUE(\"22-Aug-2011 6:35 AM\"),4)", n(0.2743)),
      ("CHAR(65)", t("A")),
      ("CHAR(33)", t("!")),
      ("CODE(\"A\")", n(65.0)),
      ("CODE(\"!\")", n(33.0)),
      ("CLEAN(CHAR(9)&\"Monthly report\"&CHAR(10))", t("Monthly report")),
      ("REPLACE(D2,6,5,\"*\")", t("abcde*k")),
      ("REPLACE(D3,3,2,\"10\")", t("2010")),
      ("REPLACE(D4,1,3,\"@\")", t("@456")),
      ("T(E2)", t("Rainfall")),
      ("T(E3)", t("")),
      ("T(E4)", t("")),
      ("N(F2)", n(7.0)),
      ("N(F3)", n(0.0)),
      ("N(F4)", n(1.0)),
      ("N(F5)", n(40650.0)),
      ("N(\"7\")", n(0.0)),
      ("UNICHAR(66)", t("B")),
      ("UNICHAR(32)", t(" ")),
      ("UNICHAR(0)", err(Value)),
      ("UNICODE(\" \")", n(32.0)),
      ("UNICODE(\"B\")", n(66.0)),
      ("FIXED(G2,1)", t("1,234.6")),
      ("FIXED(G2,-1)", t("1,230")),
      ("FIXED(G3,-1,TRUE)", t("-1230")),
      ("FIXED(G4)", t("44.33")),
      ("NUMBERVALUE(\"2.500,27\",\",\",\".\")", n(2500.27)),
      ("NUMBERVALUE(\"3.5%\")", n(0.035)),
      ("ISREF(G8)", b(true)),
      ("ISREF(XYZ1)", b(false)),
      ("ISERR(H6)", b(false)),
      ("ISERR(H4)", b(true)),
      ("ISNONTEXT(H2)", b(false)),
      ("ISNONTEXT(H5)", b(true)),
      ("ISNONTEXT(Z1)", b(true)),
      ("TYPE(I2)", n(2.0)),
      ("TYPE(\"Mr. \"&I2)", n(2.0)),
      ("TYPE(2+I2)", n(16.0)),
      ("TYPE({1,2;3,4})", n(64.0)),
      ("TYPE(1)", n(1.0)),
      ("TYPE(TRUE)", n(4.0)),
      ("ERROR.TYPE(J2)", n(1.0)),
      (
        "IF(ERROR.TYPE(J3)<3,CHOOSE(ERROR.TYPE(J3),\"Ranges do not intersect\",\"The divisor is zero\"))",
        t("The divisor is zero"),
      ),
      ("ERROR.TYPE(1)", err(NA)),
      ("ROWS(TRANSPOSE(K1:M2))", n(3.0)),
      ("COLUMNS(TRANSPOSE(K1:M2))", n(2.0)),
      ("INDEX(TRANSPOSE(K1:M2),3,1)", n(3.0)),
      ("INDEX(TRANSPOSE(K1:M2),1,2)", n(4.0)),
      ("ADDRESS(2,3)", t("$C$2")),
      ("ADDRESS(2,3,2)", t("C$2")),
      ("ADDRESS(2,3,2,FALSE)", t("R2C[3]")),
      ("ADDRESS(2,3,1,FALSE,\"[Book1]Sheet1\")", t("'[Book1]Sheet1'!R2C3")),
      ("ADDRESS(2,3,1,FALSE,\"EXCEL SHEET\")", t("'EXCEL SHEET'!R2C3")),
      ("ADDRESS(1,1,,,\"Sheet2\")", t("Sheet2!$A$1")),
    ],
    env,
  )
}

///|
/// 文書の Remarks に書かれたエラーの条件と、境目の値。
test "日付、文字、情報、検索の関数: エラーと境目" {
  check_table(
    [
      ("WEEKNUM(40977,3)", err(Num)),
      // 2021/1/1（金）は ISO では前の年の第 53 週
      ("ISOWEEKNUM(44197)", n(53.0)),
      ("WEEKNUM(44197,21)", n(53.0)),
      ("YEARFRAC(40909,41120,5)", err(Num)),
      // 順を入れ替えても同じ
      ("YEARFRAC(41120,40909,2)=YEARFRAC(40909,41120,2)", b(true)),
      // basis の誤りは日付の誤りより先に出る
      ("YEARFRAC(1/0,200,5)", err(Num)),
      ("YEARFRAC(1/0,200,TRUE)", err(Value)),
      ("YEARFRAC(-1,200,7)", err(Num)),
      // basis 0 は、終わりの日が月末でも翌月にしない（DAYS360 の米国式と違う）
      ("ROUND(YEARFRAC(DATE(2010,3,15),DATE(2011,2,28))*360,6)", n(343.0)),
      ("DAYS360(DATE(2010,3,15),DATE(2011,2,28))", n(346.0)),
      // 始まりが 2 月の末日なら 30 日にする。終わりの 31 日は、始まりが 30 日でなければそのまま
      ("ROUND(YEARFRAC(DATE(2011,2,28),DATE(2012,3,31))*360,6)", n(391.0)),
      ("ROUND(YEARFRAC(DATE(2011,3,30),DATE(2011,5,31))*360,6)", n(60.0)),
      ("DAYS360(DATE(2011,1,31),DATE(2011,3,31),TRUE)", n(60.0)),
      ("TIMEVALUE(\"abc\")", err(Value)),
      ("TIMEVALUE(0.5)", err(Value)),
      ("CHAR(0)", err(Value)),
      ("CHAR(256)", err(Value)),
      ("CODE(\"\")", err(Value)),
      ("CODE(CHAR(128))", n(128.0)),
      ("CLEAN(CHAR(127))", t("\u{7f}")),
      ("UNICHAR(55296)", err(NA)),
      ("NUMBERVALUE(\"\")", n(0.0)),
      ("NUMBERVALUE(\" 3 000 \")", n(3000.0)),
      ("NUMBERVALUE(\"9%%\")", n(0.0009)),
      ("NUMBERVALUE(\"1.2.3\")", err(Value)),
      ("NUMBERVALUE(\"1.2,3\")", err(Value)),
      ("NUMBERVALUE(\"(1.5)\")", n(-1.5)),
      ("NUMBERVALUE(\"(3 000,5%)%\",\",\",\" \")", n(-0.30005)),
      ("NUMBERVALUE(\"(12\")", err(Value)),
      ("NUMBERVALUE(\"(12)3\")", err(Value)),
      ("NUMBERVALUE(\"(-4)\")", err(Value)),
      ("NUMBERVALUE(\"7.5\",\".\",\".\")", err(Value)),
      ("NUMBERVALUE(\"7,5\",\",\")", n(7.5)),
      // 1900 年の初めの曜日は Excel の暦で数える（シリアル値 1 は日曜）
      ("WEEKNUM(0)", n(0.0)),
      ("WEEKNUM(7,1)", n(1.0)),
      ("WEEKNUM(8,1)", n(2.0)),
      ("ISOWEEKNUM(1)", n(52.0)),
      ("ISOWEEKNUM(2)", n(1.0)),
      ("ISOWEEKNUM(9)", n(2.0)),
      ("FIXED(-0.004,2)", t("0.00")),
      ("FIXED(999.996,2)", t("1,000.00")),
      (
        "FIXED(\"98765432109876543210.5\",2)",
        t("98,765,432,109,876,500,000.00"),
      ),
      ("FIXED(-1E+16,0,TRUE)", t("-10000000000000000")),
      ("ADDRESS(0,1)", err(Value)),
      ("ADDRESS(1,1,5)", err(Value)),
      ("ADDRESS(1,1,4,TRUE,\"it's\")", t("'it''s'!A1")),
      ("ADDRESS(1,1,4,TRUE,\"\")", t("!A1")),
      ("ADDRESS(1,1,1,TRUE,\"[Q]Data\")", t("[Q]Data!$A$1")),
      ("ADDRESS(1,1,1,TRUE,\"[Q]a b\")", t("'[Q]a b'!$A$1")),
    ],
    env_of([]),
  )
}

///|
/// ISFORMULA と FORMULATEXT は、Env の cell_formula でセルの式を見る。
test "ISFORMULA と FORMULATEXT" {
  let env = env_of(
    [("A1", n(3.0)), ("A2", n(5.0)), ("B1", n(4.0)), ("Sheet2!C3", n(1.0))],
    formulas=[
      ("A2", "A1+2"),
      ("B1", "TEXTJOIN(\",\",TRUE,A1:A2)&\"_xlfn.\""),
      ("Sheet2!C3", "LET(x,1,x)"),
    ],
  )
  check_table(
    [
      ("ISFORMULA(A2)", b(true)),
      ("ISFORMULA(A1)", b(false)),
      ("ISFORMULA(Z9)", b(false)),
      ("ISFORMULA(A2:A3)", b(true)),
      ("ISFORMULA(Sheet2!C3)", b(true)),
      ("ISFORMULA(1)", err(Value)),
      ("FORMULATEXT(A2)", t("=A1+2")),
      // xlsx の接頭辞は付けず、文字列の中は変えない
      ("FORMULATEXT(B1)", t("=TEXTJOIN(\",\",TRUE,A1:A2)&\"_xlfn.\"")),
      ("FORMULATEXT(Sheet2!C3)", t("=LET(x,1,x)")),
      ("FORMULATEXT(A1)", err(NA)),
      ("FORMULATEXT(\"A2\")", err(Value)),
    ],
    env,
  )
}

///|
/// SHEET と SHEETS。テストのブックは Sheet1 と Sheet2 の 2 枚（env_of）。
/// 根拠: SHEET の文書の例「SHEET("Stuff") は Stuff のシートの番号」、SHEETS の文書の例「SHEETS() はブックのシートの数」。
test "SHEET と SHEETS" {
  check_table(
    [
      ("SHEET()", n(1.0)),
      ("SHEET(\"Sheet2\")", n(2.0)),
      ("SHEET(\"sheet2\")", n(2.0)),
      ("SHEET(Sheet2!A1)", n(2.0)),
      ("SHEET(B3:C4)", n(1.0)),
      ("SHEET(\"badSheetName\")", err(NA)),
      ("SHEET(Nowhere!A1)", err(Ref)),
      ("SHEETS()", n(2.0)),
      ("SHEETS(Sheet2!A1:B2)", n(1.0)),
      ("SHEETS(1)", err(Ref)),
      ("SHEETS(Nowhere!A1)", err(Ref)),
    ],
    env_of([]),
  )
}

///|
/// PHONETIC は、Env の cell_phonetic でセルの読みを見る。
test "PHONETIC" {
  let env = env_of(
    [
      ("A1", t("漢字")),
      ("A2", t("かな")),
      ("A3", n(3.0)),
      ("A4", err(Div0)),
      ("B2", t("山")),
      ("Sheet2!A1", t("東")),
    ],
    phonetics=[
      ("A1", "カンジ"),
      ("B2", "ヤマ"),
      ("Sheet2!A1", "ヒガシ"),
    ],
  )
  check_table(
    [
      ("PHONETIC(A1)", t("カンジ")),
      // 読みの無い文字のセルは文字そのもの
      ("PHONETIC(A2)", t("かな")),
      ("PHONETIC(A3)", t("")),
      ("PHONETIC(Z9)", t("")),
      ("PHONETIC(A4)", err(Div0)),
      // 範囲は左上のセルだけを見る
      ("PHONETIC(A1:B2)", t("カンジ")),
      ("PHONETIC(A2:B2)", t("かな")),
      ("PHONETIC((A1,B2))", err(NA)),
      ("PHONETIC(Sheet2!A1)", t("ヒガシ")),
      ("PHONETIC(OFFSET(A1,0,0))", t("カンジ")),
      ("PHONETIC(\"abc\")", t("abc")),
      ("PHONETIC(1/0)", err(Div0)),
    ],
    env,
  )
}

///|
/// 普通の式のセルの T は、範囲の暗黙の交差でなく左上のセルを見る。
test "T は範囲の左上のセルを見る" {
  let env = env_of(
    [
      ("A1", n(5.0)),
      ("A2", t("二")),
      ("B1", t("右")),
      ("C3", t("下")),
      ("D3", err(NA)),
    ],
    at="H2",
  )
  check_table(
    [
      // 交差すれば A2 の "二" だが、左上の A1 は数
      ("T(A1:A3)", t("")),
      // 交差しない範囲も #VALUE! にしない
      ("T(B1:C3)", t("右")),
      ("T(C3:D3)", t("下")),
      ("T(D3:E4)", err(NA)),
      // 空のセルが左上なら ""
      ("T(B2:C3)", t("")),
    ],
    env,
  )
}
