///|
test "集計の関数は参照の中の文字列と論理値を無視し、直接の引数は変換する" {
  let env = env_of([
    ("A1", t("1")),
    ("A2", b(true)),
    ("A3", n(2.0)),
    ("B1", n(5.0)),
    ("B2", err(NA)),
    ("C1", t("")),
    ("C2", t("x")),
  ])
  check_table(
    [
      ("SUM(A1:A3)", n(2.0)),
      ("SUM(\"1\",TRUE,2)", n(4.0)),
      ("SUM(\"a\")", err(Value)),
      ("SUM(A1:B2)", err(NA)),
      ("SUM({1,\"2\",TRUE})", n(1.0)),
      ("SUM()", n(0.0)),
      // 根拠: COUNT の文書。直接の数値の文字列と論理値は数え、参照の中は数値だけ
      ("COUNT(A1:A3)", n(1.0)),
      ("COUNT(\"1\",TRUE,\"a\")", n(2.0)),
      ("COUNT(A1:C3)", n(2.0)),
      ("AVERAGE(A1:A3,B1)", n(3.5)),
      ("AVERAGE(C1:C2)", err(Div0)),
      // 根拠: MIN と MAX の文書。数値が無ければ 0
      ("MIN(C1:C2)", n(0.0)),
      ("MAX(A1:A3,B1)", n(5.0)),
      ("MIN(A3,B1,-1)", n(-1.0)),
      ("MAX(\"7\",1)", n(7.0)),
      // 根拠: COUNTA の文書。エラー値と空の文字列も数え、空のセルは数えない
      ("COUNTA(A1:C3)", n(7.0)),
      ("COUNTBLANK(C1:C3)", n(2.0)),
      ("COUNTBLANK(A1:A3)", n(0.0)),
      // シートの大きさ（100 行）の外も空として数える
      ("COUNTBLANK(A:A)", n(1048573.0)),
      ("SUMPRODUCT({1,2},{3,4})", n(11.0)),
      ("SUMPRODUCT(A1:A3,A1:A3)", n(4.0)),
      ("SUMPRODUCT({1,2},{3,4,5})", err(Value)),
      ("SUMPRODUCT((A1:A3=2)*1)", n(1.0)),
      // 明示した範囲はシートの大きさ（100 行）の外へ出ても形を保つ
      ("SUMPRODUCT(A99:A101,C3:C5)", n(0.0)),
      ("SUMPRODUCT(A99:A101,C3:C4)", err(Value)),
      ("ROWS(A99:A101)", n(3.0)),
    ],
    env,
  )
}

///|
test "条件付きの集計" {
  let env = env_of([
    ("A1", n(5.0)),
    ("A2", n(4.0)),
    ("A3", t("5")),
    ("A4", t("Abc")),
    ("A5", t("aXc")),
    ("A6", t("*")),
    ("A7", t("")),
    ("A8", b(true)),
    ("B1", n(1.0)),
    ("B2", n(2.0)),
    ("B3", n(4.0)),
    ("B4", n(8.0)),
    ("B5", n(16.0)),
    ("C1", t("a?c")),
  ])
  check_table(
    [
      ("COUNTIF(A1:A9,\">=5\")", n(2.0)),
      ("COUNTIF(A1:A9,\">4\")", n(2.0)),
      ("COUNTIF(A1:A9,5)", n(2.0)),
      ("COUNTIF(A1:A9,\"5\")", n(2.0)),
      // 根拠: COUNTIF の文書。大文字小文字を区別せず、? は 1 文字、* は任意の並び、~ で逃がす
      ("COUNTIF(A1:A9,\"abc\")", n(1.0)),
      ("COUNTIF(A1:A9,\"a*\")", n(2.0)),
      ("COUNTIF(A1:A9,C1)", n(2.0)),
      ("COUNTIF(A1:A9,\"~*\")", n(1.0)),
      // "*" は空の文字列にも当たるとした（実機で未確認。空の文字列を除くには "?*" と書く）
      ("COUNTIF(A1:A9,\"*\")", n(5.0)),
      ("COUNTIF(A1:A9,\"?*\")", n(4.0)),
      ("COUNTIF(A1:A9,\"<>a*\")", n(7.0)),
      ("COUNTIF(A1:A9,\"\")", n(2.0)),
      ("COUNTIF(A1:A9,\"=\")", n(1.0)),
      ("COUNTIF(A1:A9,\"<>\")", n(8.0)),
      ("COUNTIF(A1:A9,TRUE)", n(1.0)),
      ("COUNTIF(A1:A9,\"<b\")", n(5.0)),
      ("COUNTIF(A1:A9,\">=abc\")", n(2.0)),
      ("COUNTIF(A:A,\">\"&A2)", n(2.0)),
      ("SUMIF(A1:A5,\">=5\",B1:B5)", n(5.0)),
      ("SUMIF(B1:B5,\">2\")", n(28.0)),
      ("SUMIF(A1:A5,\"a*\",B1)", n(24.0)),
      ("COUNTIF(C1:C2,\"a~?c\")", n(1.0)),
      ("COUNTIF(C1:C2,\"a~~c\")", n(0.0)),
    ],
    env,
  )
}

///|
test "論理の関数" {
  let env = env_of([("A1", t("x")), ("A2", b(true)), ("A3", n(0.0))])
  check_table(
    [
      ("IF(TRUE,1,1/0)", n(1.0)),
      ("IF(FALSE,1/0,2)", n(2.0)),
      ("IF(FALSE,1)", b(false)),
      ("IF(TRUE)", b(true)),
      ("IF(TRUE,,2)", n(0.0)),
      ("IF(FALSE,1,)", n(0.0)),
      ("IF(\"abc\",1,2)", err(Value)),
      ("IF(\"true\",1,2)", n(1.0)),
      ("IF(#N/A,1,2)", err(NA)),
      ("IF(2,\"y\",\"n\")", t("y")),
      ("SUM(IF(TRUE,A2:A3,0))", n(0.0)),
      // 根拠: AND と OR の文書。参照の中の文字列と空は無視し、論理値が無ければ #VALUE!
      ("OR(A1:A3)", b(true)),
      ("AND(A1:A3)", b(false)),
      ("AND(A1)", err(Value)),
      ("OR(A9)", err(Value)),
      ("AND(1,0)", b(false)),
      ("AND(\"TRUE\",1)", b(true)),
      ("AND(\"x\")", err(Value)),
      ("OR(FALSE,#N/A)", err(NA)),
      ("NOT(0)", b(true)),
      ("NOT(\"x\")", err(Value)),
      ("IFERROR(1/0,9)", n(9.0)),
      ("IFERROR(1,9)", n(1.0)),
      ("IFERROR(A9,9)", n(0.0)),
      ("IFNA(#DIV/0!,9)", err(Div0)),
      ("IFNA(#N/A,9)", n(9.0)),
    ],
    env,
  )
}

///|
test "情報の関数" {
  let env = env_of(
    [("A1", n(1.0)), ("A2", t("1")), ("A3", t("")), ("A4", err(NA))],
    formats=[
      ("A1", "0.00"),
      ("A2", "yyyy/mm/dd"),
      ("A3", "m/d"),
      ("A4", "ddd"),
      ("B1", "# ?/?"),
    ],
  )
  check_table(
    [
      // 根拠: IS 関数の文書。ISNUMBER は変換しないので ISNUMBER("19") は FALSE
      ("ISNUMBER(A1)", b(true)),
      ("ISNUMBER(A2)", b(false)),
      ("ISNUMBER(\"19\")", b(false)),
      ("ISTEXT(A2)", b(true)),
      ("ISBLANK(A5)", b(true)),
      ("ISBLANK(A3)", b(false)),
      ("ISERROR(A4)", b(true)),
      ("ISERROR(1/0)", b(true)),
      ("ISERROR(A1)", b(false)),
      ("ISNA(A4)", b(true)),
      ("CELL(\"row\",B3)", n(3.0)),
      ("CELL(\"col\",B3)", n(2.0)),
      ("CELL(\"address\",B3)", t("$B$3")),
      ("CELL(\"contents\",A2)", t("1")),
      ("CELL(\"type\",A5)", t("b")),
      ("CELL(\"type\",A2)", t("l")),
      ("CELL(\"type\",A1)", t("v")),
      ("CELL(\"format\",A1)", t("F2")),
      ("CELL(\"format\",A5)", t("G")),
      ("LEFT(CELL(\"format\",A2),1)", t("D")),
      ("LEFT(CELL(\"format\",A3),1)", t("D")),
      ("LEFT(CELL(\"format\",A4),1)", t("D")),
      ("CELL(\"row\")", n(100.0)),
      ("CELL(\"nosuch\",A1)", err(Value)),
      // 根拠: CELL の文書の表で、分数の書式は G
      ("CELL(\"format\",B1)", t("G")),
    ],
    env,
  )
}

///|
test "CELL の format の分類" {
  // 根拠: CELL の文書の format の表
  let cases = [
    ("General", "G"),
    ("0", "F0"),
    ("#,##0", ",0"),
    ("0.00", "F2"),
    ("#,##0.00", ",2"),
    ("$#,##0_);($#,##0)", "C0"),
    ("$#,##0_);[Red]($#,##0)", "C0-"),
    ("$#,##0.00_);($#,##0.00)", "C2"),
    ("$#,##0.00_);[Red]($#,##0.00)", "C2-"),
    // 打った $ に当てる書式の文字（記号を引用符で囲む）
    ("\"$\"#,##0", "C0"),
    ("\"$\"#,##0.00", "C2"),
    ("0%", "P0"),
    ("0.00%", "P2"),
    ("0.00E+00", "S2"),
    ("m/d/yy", "D4"),
    ("m/d/yy h:mm", "D4"),
    ("mm/dd/yy", "D4"),
    ("d-mmm-yy", "D1"),
    ("dd-mmm-yy", "D1"),
    ("d-mmm", "D2"),
    ("mmm-yy", "D3"),
    ("mm/dd", "D5"),
    ("h:mm AM/PM", "D7"),
    ("h:mm:ss AM/PM", "D6"),
    ("h:mm", "D9"),
    ("h:mm:ss", "D8"),
    ("@", "@"),
    ("yyyy/mm/dd", "D4"),
  ]
  for c in cases {
    assert_eq(
      @formula.cell_format_code(@core.NumFmt::parse(c.0).unwrap()),
      c.1,
      msg=c.0,
    )
  }
}

///|
test "日付の関数" {
  // 2024-01-01 はシリアル値 45292 で月曜
  let env = env_of(
    [("A1", n(45292.0)), ("H1", n(45293.0)), ("H2", n(45298.0)), ("H3", t("x"))],
    today=46027,
  )
  check_table(
    [
      ("TODAY()", n(46027.0)),
      // 根拠: NOW の文書。今の日付と時刻のシリアル値で、小数部が時刻（env_of は today の 18 時）
      ("NOW()", n(46027.75)),
      ("INT(NOW())=TODAY()", b(true)),
      ("NOW(1)", err(Value)),
      ("MONTH(60)", n(2.0)),
      ("DAY(60)", n(29.0)),
      ("YEAR(0)", n(1900.0)),
      ("MONTH(45292.75)", n(1.0)),
      ("MONTH(\"2026/3/4\")", n(3.0)),
      ("YEAR(-1)", err(Num)),
      ("DAY(\"x\")", err(Value)),
      ("DATE(2024,1,1)", n(45292.0)),
      ("DATE(2024,13,1)", n(45658.0)),
      ("DATE(2024,3,0)", n(45351.0)),
      ("YEAR(DATE(24,1,1))", n(1924.0)),
      ("DATE(-1,1,1)", err(Num)),
      ("DATE(10000,1,1)", err(Num)),
      // 根拠: EOMONTH の文書。months の小数は切り捨て、無効な日付は #NUM!
      ("EOMONTH(A1,1)", n(45351.0)),
      ("EOMONTH(A1,-1)", n(45291.0)),
      ("EOMONTH(A1,1.9)", n(45351.0)),
      ("EOMONTH(-1,0)", err(Num)),
      // 根拠: WEEKDAY の文書の return_type の表
      ("WEEKDAY(1)", n(1.0)),
      ("WEEKDAY(A1)", n(2.0)),
      ("WEEKDAY(A1,2)", n(1.0)),
      ("WEEKDAY(A1,3)", n(0.0)),
      ("WEEKDAY(A1,11)", n(1.0)),
      ("WEEKDAY(A1,12)", n(7.0)),
      ("WEEKDAY(A1,13)", n(6.0)),
      ("WEEKDAY(A1,14)", n(5.0)),
      ("WEEKDAY(A1,15)", n(4.0)),
      ("WEEKDAY(A1,16)", n(3.0)),
      ("WEEKDAY(A1,17)", n(2.0)),
      ("WEEKDAY(A1,4)", err(Num)),
      ("WEEKDAY(-1)", err(Num)),
      ("NETWORKDAYS(A1,A1+6)", n(5.0)),
      ("NETWORKDAYS(A1,A1+6,H1:H2)", n(4.0)),
      ("NETWORKDAYS(A1,A1+6,{45293,45293})", n(4.0)),
      ("NETWORKDAYS(A1+6,A1)", n(-5.0)),
      ("NETWORKDAYS(A1,A1+28)", n(21.0)),
      ("NETWORKDAYS(A1+5,A1+6)", n(0.0)),
      ("NETWORKDAYS(A1,A1+6,H3)", err(Value)),
      // A1 は 2024-01-01（月）。根拠: WORKDAY と NETWORKDAYS.INTL の文書の決まり
      ("WORKDAY(A1,1)", n(45293.0)),
      ("WORKDAY(A1,5)", n(45299.0)), // 金曜の次は月曜
      ("WORKDAY(A1,0)", n(45292.0)),
      ("WORKDAY(A1,-1)", n(45289.0)), // 前の金曜
      ("WORKDAY(A1+5,1)", n(45299.0)), // 土曜から数え始める
      ("WORKDAY(A1,1.9)", n(45293.0)), // 小数は切り捨て
      ("WORKDAY(A1,-1.9)", n(45289.0)),
      ("WORKDAY(A1,1,{45293})", n(45294.0)), // 休日を飛ばす
      ("WORKDAY(-1,1)", err(Num)),
      ("WORKDAY.INTL(A1,1,1)", n(45293.0)),
      ("WORKDAY.INTL(A1,5,11)", n(45297.0)), // 日曜だけ休み: 5 日めは土曜
      ("WORKDAY.INTL(A1,1,\"0100000\")", n(45294.0)), // 火曜が休み
      ("WORKDAY.INTL(A1,1,\"1111111\")", err(Value)),
      ("WORKDAY.INTL(A1,1,\"01\")", err(Value)),
      ("WORKDAY.INTL(A1,1,8)", err(Num)),
      ("NETWORKDAYS.INTL(A1,A1+6)", n(5.0)),
      ("NETWORKDAYS.INTL(A1,A1+6,7)", n(5.0)), // 金土が休み
      ("NETWORKDAYS.INTL(A1,A1+6,11)", n(6.0)),
      ("NETWORKDAYS.INTL(A1,A1+6,2,{45292})", n(5.0)), // 日月が休み。月曜の休日は週末と重なるので引かない
      ("NETWORKDAYS.INTL(A1,A1+6,\"0000011\",H1:H2)", n(4.0)),
      // 根拠: DATEVALUE の文書の例 DATEVALUE("2011/02/23") は 40597、"8/22/2011" は 40777、
      // "22-MAY-2011" は 40685。年を省くと今年。時刻は無視する
      ("DATEVALUE(\"2011/02/23\")", n(40597.0)),
      ("DATEVALUE(\"8/22/2011\")", n(40777.0)),
      ("DATEVALUE(\"22-MAY-2011\")", n(40685.0)),
      ("DATEVALUE(\"5-JUL\")", n(46208.0)),
      ("DATEVALUE(\"1/5\")", n(46027.0)),
      ("DATEVALUE(\"2026年1月5日\")", n(46027.0)),
      ("DATEVALUE(\"2026-01-05 13:30\")", n(46027.0)),
      ("DATEVALUE(\"Jan 5, 2026\")", n(46027.0)),
      ("DATEVALUE(\"2026/2/30\")", err(Value)),
      ("DATEVALUE(\"x\")", err(Value)),
      ("DATEVALUE(45292)", err(Value)),
      ("ISERROR(DATEVALUE(\"2026/13/1\"))", b(true)),
    ],
    env,
  )
}

///|
test "文字列の関数" {
  let env = env_of([("A1", t("a")), ("A3", t("c"))])
  check_table(
    [
      ("LEFT(\"abc\")", t("a")),
      ("LEFT(\"abc\",2)", t("ab")),
      ("LEFT(\"abc\",5)", t("abc")),
      ("LEFT(\"abc\",-1)", err(Value)),
      ("LEFT(12345,2)", t("12")),
      ("RIGHT(\"abc\",2)", t("bc")),
      ("RIGHT(\"abc\",0)", t("")),
      // 根拠: MID の文書。start_num が 1 未満なら #VALUE!、長さより後なら ""
      ("MID(\"abcde\",2,3)", t("bcd")),
      ("MID(\"abc\",0,1)", err(Value)),
      ("MID(\"abc\",4,1)", t("")),
      ("MID(\"abc\",2,-1)", err(Value)),
      ("LEN(\"日本\")", n(2.0)),
      ("LEN(A9)", n(0.0)),
      ("UPPER(\"aB\")", t("AB")),
      ("LOWER(\"aB\")", t("ab")),
      ("TRIM(\"  a   b \")", t("a b")),
      ("CONCATENATE(\"a\",1,TRUE)", t("a1TRUE")),
      ("TEXTJOIN(\",\",TRUE,A1:A3)", t("a,c")),
      ("TEXTJOIN(\",\",FALSE,A1:A3)", t("a,,c")),
      ("TEXTJOIN({\"-\",\"+\"},TRUE,1,2,3)", t("1-2+3")),
      ("_xlfn.TEXTJOIN(\"\",TRUE,\"x\",\"y\")", t("xy")),
      ("VALUE(\"1,000\")", n(1000.0)),
      ("VALUE(\"a\")", err(Value)),
      ("VALUE(3)", n(3.0)),
      ("VALUE(TRUE)", err(Value)),
      ("VALUE(1=2)", err(Value)),
    ],
    env,
  )
}

///|
test "数の関数" {
  check_table(
    [
      // 根拠: ROUND の文書の例
      ("ROUND(2.15,1)", n(2.2)),
      ("ROUND(-1.475,2)", n(-1.48)),
      ("ROUND(-50.55,-2)", n(-100.0)),
      ("ROUND(2.5,0)", n(3.0)),
      ("ROUND(-2.5,0)", n(-3.0)),
      ("ROUND(1.005,2)", n(1.01)),
      ("ROUND(1234,-2)", n(1200.0)),
      ("ROUNDUP(-1.1,0)", n(-2.0)),
      ("ROUNDUP(1.01,1)", n(1.1)),
      ("ROUNDDOWN(-1.9,0)", n(-1.0)),
      ("INT(-1.5)", n(-2.0)),
      ("ABS(-3)", n(3.0)),
      ("MOD(-3,2)", n(1.0)),
      ("MOD(3,-2)", n(-1.0)),
      ("MOD(1,0)", err(Div0)),
      ("ROUND(1,-400)", n(0.0)),
    ],
    env_of([]),
  )
}

///|
test "参照と検索の関数" {
  let env = env_of(
    [
      ("A1", n(1.0)),
      ("A2", n(3.0)),
      ("A3", n(5.0)),
      ("B1", t("one")),
      ("B2", t("three")),
      ("B3", t("five")),
      ("C1", n(30.0)),
      ("C2", n(20.0)),
      ("C3", n(10.0)),
    ],
    at="E7",
  )
  check_table(
    [
      ("SUM(OFFSET(A1,1,0,2,1))", n(8.0)),
      ("OFFSET(A1,2,1)", t("five")),
      ("OFFSET(A1,1,0)+1", n(4.0)),
      ("OFFSET(A1,5,0)+1", n(1.0)),
      ("OFFSET($A$1,0,0)+1", n(2.0)),
      ("OFFSET(D1,1,0)+1", n(1.0)),
      ("SUM(OFFSET(A1:A3,0,2))", n(60.0)),
      ("SUM(OFFSET($A$1,0,0,COUNTA($A:$A),1))", n(9.0)),
      ("OFFSET(A1,-1,0)", err(Ref)),
      ("OFFSET(A1,0,0,0,1)", err(Ref)),
      ("OFFSET(1,0,0)", err(Value)),
      ("ROW()", n(7.0)),
      ("COLUMN()", n(5.0)),
      ("ROW(A3)", n(3.0)),
      ("ROW(B2:C5)", n(2.0)),
      ("COLUMN(C1)", n(3.0)),
      ("ROWS(A1:B3)", n(3.0)),
      ("COLUMNS({1,2,3})", n(3.0)),
      ("ROW(INDEX(A:A,3))", n(3.0)),
      ("INDEX(A1:B3,2,2)", t("three")),
      ("INDEX(A1:A3,3)", n(5.0)),
      ("INDEX({1,2,3},2)", n(2.0)),
      ("SUM(INDEX(A1:C3,0,3))", n(60.0)),
      ("INDEX(A1:B3,4,1)", err(Ref)),
      // 負の番号は #VALUE!
      ("INDEX(A1:B3,-1,1)", err(Value)),
      ("INDEX({1,2;3,4},,-1)", err(Value)),
      ("INDEX({1,2;3,4},1,3)", err(Ref)),
      // array は、普通の式でも配列として評価する
      ("INDEX(ROW(A1:A3),2)", n(2.0)),
      ("INDEX(COLUMN(A1:C1),1,3)", n(3.0)),
      // 近似の探し方では、空のセルの検索の値を 0 として探す
      ("VLOOKUP(Z99,{0,\"a\";1,\"b\"},2)", t("a")),
      ("MATCH(Z99,{0,1,2})", n(1.0)),
      // SWITCH の空のセルは 0 と一致し、FALSE とも "" とも一致しない
      ("SWITCH(Z99,FALSE,1,\"\",2,0,3,\"no\")", n(3.0)),
      ("SWITCH(Z99,FALSE,1,\"\",2,\"no\")", t("no")),
      ("SWITCH(0,Z99,1,\"no\")", n(1.0)),
      ("SWITCH(FALSE,Z99,1,\"no\")", t("no")),
      // 根拠: VLOOKUP の文書
      ("VLOOKUP(3,A1:B3,2,FALSE)", t("three")),
      ("VLOOKUP(4,A1:B3,2,FALSE)", err(NA)),
      ("VLOOKUP(4,A1:B3,2)", t("three")),
      ("VLOOKUP(0,A1:B3,2)", err(NA)),
      ("VLOOKUP(9,A1:B3,2,TRUE)", t("five")),
      ("VLOOKUP(1,A1:B3,3,FALSE)", err(Ref)),
      ("VLOOKUP(1,A1:B3,0,FALSE)", err(Value)),
      // 根拠: MATCH の文書。0 は完全一致でワイルドカードを使え、1 は以下で最大、-1 は以上で最小
      ("MATCH(5,A1:A3,0)", n(3.0)),
      ("MATCH(\"T*\",B1:B3,0)", n(2.0)),
      ("MATCH(\"THREE\",B1:B3,0)", n(2.0)),
      ("MATCH(4,A1:A3)", n(2.0)),
      ("MATCH(4,A1:A3,1)", n(2.0)),
      ("MATCH(25,C1:C3,-1)", n(1.0)),
      ("MATCH(10,C1:C3,-1)", n(3.0)),
      ("MATCH(0,A1:A3,1)", err(NA)),
      ("MATCH(2,A1:A3,0)", err(NA)),
      // 1 は二分探索で探す。整列していない並びでも、真ん中から半分ずつ絞った位置を返す
      ("MATCH(6,{7,5,8,2})", n(2.0)),
      ("LOOKUP(6,{7,5,8,2})", n(5.0)),
      ("MATCH(5,{1,\"x\",TRUE,9})", n(1.0)),
      // 真ん中が違う型なら、右、次に左のいちばん近い同じ型の値と比べ、等しい値があればそれを返す
      ("LOOKUP(7,{\"p\",7,\"q\",2})", n(7.0)),
      ("LOOKUP(30,{\"p\",7,\"q\",2})", n(2.0)),
      ("MATCH(\"q\",{FALSE,7,TRUE,\"q\"})", n(4.0)),
      // -1 は前から見て、等しい値で返し、小さい値で止まる
      ("MATCH(1,{1,2,3},-1)", n(1.0)),
      ("MATCH(0,{1,2,3},-1)", n(3.0)),
      ("MATCH(1.5,{1,2,3},-1)", err(NA)),
    ],
    env,
  )
  // 配列数式の ROW は行の番号の並び
  assert_eq(
    @formula.evaluate(@formula.parse("ROW(A1:A3)"), env, array=true),
    Arr([[n(1.0)], [n(2.0)], [n(3.0)]]),
  )
  // OFFSET は参照を返す
  assert_eq(
    @formula.evaluate(@formula.parse("OFFSET(A1,1,1,2,2)"), env),
    Ref("Sheet1", @core.Range::parse("B2:C3").unwrap()),
  )
}

///|
test "実装した関数の一覧と分岐が揃っている" {
  // 一覧の関数を引数なしで呼び、#NAME? にならない（分岐が無ければ abort で止まる）ことを確かめる
  let env = env_of([])
  // 実装しない関数の例は、ネットワークや Windows が要る WEBSERVICE と FILTERXML にする
  // （よく使う関数を例にすると、実装したときにテストを書き換えることになる）
  let names = [
    "SUM", "WEBSERVICE", "FILTERXML", "TEXTJOIN", "OFFSET", "CELL", "NOSUCH",
  ]
  let expr = @formula.parse(names.map(n => n + "(1)").join("+"))
  assert_eq(expr.unimplemented_functions(), [
    "WEBSERVICE", "FILTERXML", "NOSUCH",
  ])
  assert_eq(
    @formula.parse("IF(A1,WEBSERVICE(B:B),WEBSERVICE(C:C))").unimplemented_functions(),
    ["WEBSERVICE"],
  )
  for name in @formula.implemented_function_names() {
    let v = ev(name + "()", env)
    // DUMMYFUNCTION は、Excel と同じく #NAME? を返すのが実装
    assert_true(name == "DUMMYFUNCTION" || v != err(Name), msg=name)
  }
}

///|
test "XOR、IFS、SWITCH" {
  let env = env_of([("A1", b(true)), ("A2", b(false)), ("A3", t("x"))])
  check_table(
    [
      // 根拠: XOR の文書。TRUE の数が奇数なら TRUE、論理値が無ければ #VALUE!、参照の中の文字列と空は無視する
      ("XOR(TRUE,FALSE)", b(true)),
      ("XOR(TRUE,TRUE)", b(false)),
      ("XOR(TRUE,TRUE,TRUE)", b(true)),
      ("XOR(A1:A4,TRUE)", b(false)),
      ("XOR(A3:A4)", err(Value)),
      ("XOR(1/0)", err(Div0)),
      ("XOR({TRUE,TRUE,FALSE})", b(false)),
      // 根拠: IFS の文書。TRUE の条件が無ければ #N/A、TRUE と FALSE 以外なら #VALUE!
      ("IFS(FALSE,1,TRUE,2)", n(2.0)),
      ("IFS(FALSE,1)", err(NA)),
      ("IFS(FALSE,1,\"x\",2)", err(Value)),
      ("IFS(TRUE)", err(Value)),
      // 選ばれない値は評価しない
      ("IFS(FALSE,1/0,TRUE,\"ok\")", t("ok")),
      // 根拠: SWITCH の文書。一致が無く既定値も無ければ #N/A。既定値は最後の対の無い引数
      ("SWITCH(2,1,\"a\",2,\"b\")", t("b")),
      ("SWITCH(3,1,\"a\",2,\"b\",\"z\")", t("z")),
      ("SWITCH(3,1,\"a\")", err(NA)),
      ("SWITCH(\"B\",\"a\",1,\"b\",2)", n(2.0)),
      ("SWITCH(\"1\",1,\"num\",\"s\")", t("s")),
      ("SWITCH(1/0,1,2)", err(Div0)),
      ("SWITCH(1,1)", err(Value)),
      ("SWITCH(1,1,\"a\",1/0,\"b\")", t("a")),
    ],
    env,
  )
}

///|
test "EDATE と DATEDIF" {
  // 45322 は 2024-01-31
  check_table(
    [
      // 行き先の月に同じ日が無ければ月末
      ("EDATE(45322,1)", n(45351.0)),
      // 根拠: EDATE の文書。months の小数は切り捨てる
      ("EDATE(45322,1.9)", n(45351.0)),
      ("EDATE(45322,-1)", n(45291.0)),
      ("EDATE(-1,1)", err(Num)),
      ("EDATE(\"x\",1)", err(Value)),
      // 根拠: DATEDIF の文書の unit の表
      ("DATEDIF(DATE(2020,1,15),DATE(2024,3,10),\"Y\")", n(4.0)),
      ("DATEDIF(DATE(2020,1,15),DATE(2024,3,10),\"M\")", n(49.0)),
      ("DATEDIF(DATE(2020,1,15),DATE(2024,3,10),\"D\")", n(1516.0)),
      ("DATEDIF(DATE(2020,1,15),DATE(2024,3,10),\"YM\")", n(1.0)),
      ("DATEDIF(DATE(2020,1,15),DATE(2024,3,10),\"MD\")", n(24.0)),
      ("DATEDIF(DATE(2020,1,15),DATE(2024,3,10),\"YD\")", n(55.0)),
      ("DATEDIF(DATE(2023,12,20),DATE(2024,1,5),\"YD\")", n(16.0)),
      ("DATEDIF(DATE(2020,1,15),DATE(2024,3,10),\"y\")", n(4.0)),
      ("DATEDIF(DATE(2024,1,15),DATE(2024,1,15),\"D\")", n(0.0)),
      // 根拠: DATEDIF の文書。start_date が end_date より後なら #NUM!
      ("DATEDIF(DATE(2024,3,10),DATE(2020,1,15),\"D\")", err(Num)),
      ("DATEDIF(DATE(2020,1,15),DATE(2024,3,10),\"X\")", err(Num)),
    ],
    env_of([]),
  )
}

///|
/// Google スプレッドシートの書き出しの包みは、DUMMYFUNCTION が #NAME? になり、IFERROR が書き出した値を返す。
test "DUMMYFUNCTION は引数を読まずに #NAME? を返す" {
  let env = env_of([("A1", n(7.0))])
  check_table(
    [
      ("__xludf.DUMMYFUNCTION(\"=GOOGLEFINANCE(\"\"X\"\")\")", err(Name)),
      ("DUMMYFUNCTION(1/0)", err(Name)),
      ("IFERROR(__xludf.DUMMYFUNCTION(\"=FOO()\"),A1)", n(7.0)),
    ],
    env,
  )
  assert_eq(
    @formula.parse("IFERROR(__xludf.DUMMYFUNCTION(\"x\"),1)").unimplemented_functions(),
    [],
  )
}

///|
test "真偽値を数にしない関数は、数の引数の真偽値を #VALUE! にし、ほかの関数と演算子は 1 と 0 にする" {
  let env = env_of([("A1", b(true)), ("A2", n(1.0))])
  check_table(
    [
      // 直接の値とセル
      ("EDATE(TRUE,1)", err(Value)),
      ("EDATE(A1,1)", err(Value)),
      ("DELTA(A1)", err(Value)),
      ("ISEVEN(A1)", err(Value)),
      ("FVSCHEDULE(TRUE,{1})", err(Value)),
      ("FVSCHEDULE(1,{1,1})", n(4.0)),
      // 引数の中の演算子と、引数の中で呼ぶほかの関数は 1 と 0 にする
      ("EDATE(A1+0,1)", n(32.0)),
      ("EDATE(0,ROUND(A1,0))", n(31.0)),
      ("DELTA(A2,A1*1)", n(1.0)),
      // 表に無い関数は 1 と 0 にし、その中で呼んだ表の関数の #VALUE! は伝わる
      ("ROUND(A1,0)", n(1.0)),
      ("ROUND(EDATE(A1,0),0)", err(Value)),
      // 空のセルは 0
      ("EDATE(B9,0)", n(0.0)),
    ],
    env,
  )
}

///|
/// 週末の引数がエラー値なら、そのエラーでなく NETWORKDAYS.INTL は #VALUE!、WORKDAY.INTL は #NUM!。
/// 根拠: Excel が保存した値（formulas のコーパス）。値は自分で組んだ。
test "NETWORKDAYS.INTL、WORKDAY.INTL: 週末のエラー" {
  let env = env_of([("A1", err(NA)), ("A2", err(Div0)), ("A3", err(Ref))])
  check_table(
    [
      ("NETWORKDAYS.INTL(45658,45688,A1)", err(Value)),
      ("NETWORKDAYS.INTL(45658,45688,A2)", err(Value)),
      ("NETWORKDAYS.INTL(45658,45688,A3,46000)", err(Value)),
      ("WORKDAY.INTL(45658,10,A1)", err(Num)),
      ("WORKDAY.INTL(45658,10,A2)", err(Num)),
      ("WORKDAY.INTL(45658,10,A3,46000)", err(Num)),
      // エラーでない週末はこれまでどおり
      ("NETWORKDAYS.INTL(45658,45664,11)", n(6.0)),
      ("WORKDAY.INTL(45658,1,\"0000011\")", n(45659.0)),
    ],
    env,
  )
}
