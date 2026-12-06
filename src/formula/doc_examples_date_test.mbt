///|
/// 日付と時刻の関数の、Microsoft の文書の Examples。URL は関数ごとにコメントに書く。
/// 文書の表は日付を「15-Apr-11」のように表示の形で見せる。表のセルにはその日のシリアル値を置き、
/// 日付を返す例の結果も同じ日のシリアル値で書いた。
/// NOW の 4 行は、結果が「(based on the current date/time)」で値が書かれていないので入れていない。
test "文書の例: 日付と時刻" {
  // TODAY の文書の例は、今日を 2011 年 12 月 1 日として結果を書いている
  let dec1_2011 = @core.date_to_serial(2011, 12, 1).unwrap()
  check_doc_examples([
    // DATE: https://support.microsoft.com/en-us/excel/functions/date-function
    // Examples の節は画像だけなので、Technical details の文の例
    doc("DATE", "=DATE(108,1,2)", Exact(ymd(2008, 1, 2))),
    doc("DATE", "=DATE(2008,14,2)", Exact(ymd(2009, 2, 2))),
    doc("DATE", "=DATE(2008,-3,2)", Exact(ymd(2007, 9, 2))),
    doc("DATE", "=DATE(2008,1,35)", Exact(ymd(2008, 2, 4))),
    doc("DATE", "=DATE(2008,1,-15)", Exact(ymd(2007, 12, 16))),
    // DATEDIF: https://support.microsoft.com/en-us/excel/functions/datedif-function
    // 文書の表は Start_date と End_date の列を名前で指すので、A1 と B1 に置いた
    doc("DATEDIF", "=DATEDIF(A1,B1,\"Y\")", Exact(n(2)), cells=[
      ("A1", ymd(2001, 1, 1)),
      ("B1", ymd(2003, 1, 1)),
    ]),
    doc("DATEDIF", "=DATEDIF(A1,B1,\"D\")", Exact(n(440)), cells=[
      ("A1", ymd(2001, 6, 1)),
      ("B1", ymd(2002, 8, 15)),
    ]),
    doc("DATEDIF", "=DATEDIF(A1,B1,\"YD\")", Exact(n(75)), cells=[
      ("A1", ymd(2001, 6, 1)),
      ("B1", ymd(2002, 8, 15)),
    ]),
    // DATEVALUE: https://support.microsoft.com/en-us/excel/functions/datevalue-function
    doc("DATEVALUE", "=DATEVALUE(\"8/22/2011\")", Exact(n(40777))),
    doc("DATEVALUE", "=DATEVALUE(\"22-MAY-2011\")", Exact(n(40685))),
    doc("DATEVALUE", "=DATEVALUE(\"2011/02/23\")", Exact(n(40597))),
    // 文書の説明は「時計が 2011 年を返すとき」だが、結果の 39634 は 2008 年 7 月 5 日。結果に合わせ、今日を 2008 年に置く
    doc(
      "DATEVALUE",
      "=DATEVALUE(\"5-JUL\")",
      Exact(n(39634)),
      today=@core.date_to_serial(2008, 1, 1).unwrap(),
    ),
    doc(
      "DATEVALUE",
      "=DATEVALUE(A2 & \"/\" & A3 & \"/\" & A4)",
      Exact(n(40850)),
      cells=[("A2", n(11)), ("A3", n(3)), ("A4", n(2011))],
    ),
    // DAY: https://support.microsoft.com/en-us/excel/functions/day-function
    doc("DAY", "=DAY(A2)", Exact(n(15)), cells=[("A2", ymd(2011, 4, 15))]),
    // DAYS: https://support.microsoft.com/en-us/excel/functions/days-function
    doc("DAYS", "=DAYS(\"15-MAR-2021\",\"1-FEB-2021\")", Exact(n(42))),
    doc("DAYS", "=DAYS(A2,A3)", Exact(n(364)), cells=[
      ("A2", ymd(2021, 12, 31)),
      ("A3", ymd(2021, 1, 1)),
    ]),
    // DAYS360: https://support.microsoft.com/en-us/excel/functions/days360-function
    doc("DAYS360", "=DAYS360(A3,A4)", Exact(n(1)), cells=[
      ("A3", ymd(2011, 1, 30)),
      ("A4", ymd(2011, 2, 1)),
    ]),
    doc("DAYS360", "=DAYS360(A2,A5)", Exact(n(360)), cells=[
      ("A2", ymd(2011, 1, 1)),
      ("A5", ymd(2011, 12, 31)),
    ]),
    doc("DAYS360", "=DAYS360(A2,A4)", Exact(n(30)), cells=[
      ("A2", ymd(2011, 1, 1)),
      ("A4", ymd(2011, 2, 1)),
    ]),
    // EDATE: https://support.microsoft.com/en-us/excel/functions/edate-function
    doc("EDATE", "=EDATE(A2,1)", Exact(ymd(2011, 2, 15)), cells=[
      ("A2", ymd(2011, 1, 15)),
    ]),
    doc("EDATE", "=EDATE(A2,-1)", Exact(ymd(2010, 12, 15)), cells=[
      ("A2", ymd(2011, 1, 15)),
    ]),
    doc("EDATE", "=EDATE(A2,2)", Exact(ymd(2011, 3, 15)), cells=[
      ("A2", ymd(2011, 1, 15)),
    ]),
    // EOMONTH: https://support.microsoft.com/en-us/excel/functions/eomonth-function
    doc("EOMONTH", "=EOMONTH(A2,1)", Exact(ymd(2011, 2, 28)), cells=[
      ("A2", ymd(2011, 1, 1)),
    ]),
    doc("EOMONTH", "=EOMONTH(A2,-3)", Exact(ymd(2010, 10, 31)), cells=[
      ("A2", ymd(2011, 1, 1)),
    ]),
    // HOUR: https://support.microsoft.com/en-us/excel/functions/hour-function
    doc("HOUR", "=HOUR(A2)", Exact(n(18)), cells=[("A2", n(0.75))]),
    doc("HOUR", "=HOUR(A3)", Exact(n(7)), cells=[
      ("A3", ymd_hms(2011, 7, 18, 7, 45, 0)),
    ]),
    doc("HOUR", "=HOUR(A4)", Exact(n(0)), cells=[("A4", ymd(2012, 4, 21))]),
    // ISOWEEKNUM: https://support.microsoft.com/en-us/excel/functions/isoweeknum-function
    doc("ISOWEEKNUM", "=ISOWEEKNUM(A2)", Exact(n(10)), cells=[
      ("A2", ymd(2012, 3, 9)),
    ]),
    // MINUTE: https://support.microsoft.com/en-us/excel/functions/minute-function
    doc("MINUTE", "=MINUTE(A2)", Exact(n(45)), cells=[("A2", hms(12, 45, 0))]),
    // MONTH: https://support.microsoft.com/en-us/excel/functions/month-function
    doc("MONTH", "=MONTH(A2)", Exact(n(4)), cells=[("A2", ymd(2011, 4, 15))]),
    // NETWORKDAYS: https://support.microsoft.com/en-us/excel/functions/networkdays-function
    doc("NETWORKDAYS", "=NETWORKDAYS(A2,A3)", Exact(n(110)), cells=project()),
    doc("NETWORKDAYS", "=NETWORKDAYS(A2,A3,A4)", Exact(n(109)), cells=project()),
    doc(
      "NETWORKDAYS",
      "=NETWORKDAYS(A2,A3,A4:A6)",
      Exact(n(107)),
      cells=project(),
    ),
    // NETWORKDAYS.INTL: https://support.microsoft.com/en-us/excel/functions/networkdays-intl-function
    doc(
      "NETWORKDAYS.INTL",
      "=NETWORKDAYS.INTL(DATE(2006,1,1),DATE(2006,1,31))",
      Exact(n(22)),
    ),
    doc(
      "NETWORKDAYS.INTL",
      "=NETWORKDAYS.INTL(DATE(2006,2,28),DATE(2006,1,31))",
      Exact(n(-21)),
    ),
    doc(
      "NETWORKDAYS.INTL",
      "=NETWORKDAYS.INTL(DATE(2006,1,1),DATE(2006,2,1),7,{\"2006/1/2\",\"2006/1/16\"})",
      Exact(n(22)),
    ),
    // 文書の説明は「22」だが、結果の列は 20。結果に合わせた
    doc(
      "NETWORKDAYS.INTL",
      "=NETWORKDAYS.INTL(DATE(2006,1,1),DATE(2006,2,1),\"0010001\",{\"2006/1/2\",\"2006/1/16\"})",
      Exact(n(20)),
    ),
    // SECOND: https://support.microsoft.com/en-us/excel/functions/second-function
    doc("SECOND", "=SECOND(A3)", Exact(n(18)), cells=[("A3", hms(16, 48, 18))]),
    doc("SECOND", "=SECOND(A4)", Exact(n(0)), cells=[("A4", hms(16, 48, 0))]),
    // TIME: https://support.microsoft.com/en-us/excel/functions/time-function
    doc("TIME", "=TIME(A2,B2,C2)", Exact(n(0.5)), cells=[
      ("A2", n(12)),
      ("B2", n(0)),
      ("C2", n(0)),
    ]),
    doc("TIME", "=TIME(A3,B3,C3)", Rounded(0.7001157, 7), cells=[
      ("A3", n(16)),
      ("B3", n(48)),
      ("C3", n(10)),
    ]),
    // TIMEVALUE: https://support.microsoft.com/en-us/excel/functions/timevalue-function
    doc("TIMEVALUE", "=TIMEVALUE(\"2:24 AM\")", Rounded(0.10, 2)),
    doc("TIMEVALUE", "=TIMEVALUE(\"22-Aug-2011 6:35 AM\")", Rounded(0.2743, 4)),
    // TODAY: https://support.microsoft.com/en-us/excel/functions/today-function
    doc("TODAY", "=TODAY()", Exact(ymd(2011, 12, 1)), today=dec1_2011),
    doc("TODAY", "=TODAY()+5", Exact(ymd(2011, 12, 6)), today=dec1_2011),
    // 文書は結果を日付の形（1/31/1918）で見せ、セルを General にすれば日数になると書く
    doc(
      "TODAY",
      "=DATEVALUE(\"1/1/2030\")-TODAY()",
      Exact(ymd(1918, 1, 31)),
      today=dec1_2011,
    ),
    doc("TODAY", "=DAY(TODAY())", Exact(n(1)), today=dec1_2011),
    doc("TODAY", "=MONTH(TODAY())", Exact(n(12)), today=dec1_2011),
    // WEEKDAY: https://support.microsoft.com/en-us/excel/functions/weekday-function
    doc("WEEKDAY", "=WEEKDAY(A2)", Exact(n(5)), cells=[("A2", ymd(2008, 2, 14))]),
    doc("WEEKDAY", "=WEEKDAY(A2, 2)", Exact(n(4)), cells=[
      ("A2", ymd(2008, 2, 14)),
    ]),
    doc("WEEKDAY", "=WEEKDAY(A2, 3)", Exact(n(3)), cells=[
      ("A2", ymd(2008, 2, 14)),
    ]),
    // WEEKNUM: https://support.microsoft.com/en-us/excel/functions/weeknum-function
    doc("WEEKNUM", "=WEEKNUM(A2)", Exact(n(10)), cells=[("A2", ymd(2012, 3, 9))]),
    doc("WEEKNUM", "=WEEKNUM(A2,2)", Exact(n(11)), cells=[
      ("A2", ymd(2012, 3, 9)),
    ]),
    // WORKDAY: https://support.microsoft.com/en-us/excel/functions/workday-function
    doc("WORKDAY", "=WORKDAY(A2,A3)", Exact(ymd(2009, 4, 30)), cells=workday()),
    doc(
      "WORKDAY",
      "=WORKDAY(A2,A3,A4:A6)",
      Exact(ymd(2009, 5, 5)),
      cells=workday(),
    ),
    // WORKDAY.INTL: https://support.microsoft.com/en-us/excel/functions/workday-intl-function
    doc("WORKDAY.INTL", "=WORKDAY.INTL(DATE(2012,1,1),30,0)", Exact(err(Num))),
    doc("WORKDAY.INTL", "=WORKDAY.INTL(DATE(2012,1,1),90,11)", Exact(n(41013))),
    doc(
      "WORKDAY.INTL",
      "=TEXT(WORKDAY.INTL(DATE(2012,1,1),30,17),\"m/dd/yyyy\")",
      Exact(t("2/05/2012")),
    ),
    // YEAR: https://support.microsoft.com/en-us/excel/functions/year-function
    // 文書の説明の括弧の年（2008、2010）は結果の列と食い違う。結果の列に合わせた
    doc("YEAR", "=YEAR(A3)", Exact(n(2023)), cells=[("A3", ymd(2023, 7, 5))]),
    doc("YEAR", "=YEAR(A4)", Exact(n(2025)), cells=[("A4", ymd(2025, 7, 5))]),
    // YEARFRAC: https://support.microsoft.com/en-us/excel/functions/yearfrac-function
    doc(
      "YEARFRAC",
      "=YEARFRAC(A2,A3)",
      Rounded(0.58055556, 8),
      cells=yearfrac(),
    ),
    doc(
      "YEARFRAC",
      "=YEARFRAC(A2,A3,1)",
      Rounded(0.57650273, 8),
      cells=yearfrac(),
    ),
    doc(
      "YEARFRAC",
      "=YEARFRAC(A2,A3,3)",
      Rounded(0.57808219, 8),
      cells=yearfrac(),
    ),
  ])
}

///|
/// NETWORKDAYS の文書の例の表。
fn project() -> Array[(String, @core.Value)] {
  [
    ("A2", ymd(2012, 10, 1)),
    ("A3", ymd(2013, 3, 1)),
    ("A4", ymd(2012, 11, 22)),
    ("A5", ymd(2012, 12, 4)),
    ("A6", ymd(2013, 1, 21)),
  ]
}

///|
/// WORKDAY の文書の例の表。
fn workday() -> Array[(String, @core.Value)] {
  [
    ("A2", ymd(2008, 10, 1)),
    ("A3", n(151)),
    ("A4", ymd(2008, 11, 26)),
    ("A5", ymd(2008, 12, 4)),
    ("A6", ymd(2009, 1, 21)),
  ]
}

///|
/// YEARFRAC の文書の例の表。
fn yearfrac() -> Array[(String, @core.Value)] {
  [("A2", ymd(2012, 1, 1)), ("A3", ymd(2012, 7, 30))]
}
