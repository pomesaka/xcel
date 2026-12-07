///|
fn fmt(f : String, v : @core.Value) -> String {
  match @core.NumFmt::parse(f) {
    Ok(nf) => nf.format(v).text
    Err(Unsupported(m)) => "Unsupported: " + m
    Err(Invalid(m)) => "Invalid: " + m
  }
}

///|
test "数の書式" {
  let cases : Array[(String, Double, String)] = [
    ("General", 0.0, "0"),
    ("General", 1234.5, "1234.5"),
    ("General", 0.1 + 0.2, "0.3"),
    ("General", -5.0, "-5"),
    ("General", 123456789012.0, "1.23457E+11"),
    ("G/標準", 1234.5, "1234.5"),
    ("[$-411]G/標準", 1234.5, "1234.5"),
    ("General", 1.0e-10, "1E-10"),
    ("General", 2.0 / 3.0, "0.666666667"),
    ("General", -1.234567891, "-1.234567891"),
    ("General", -1.0000000000000001e-9, "-0.000000001"),
    ("", 42.0, "42"),
    ("0", 1.5, "2"),
    ("0", -1.5, "-2"),
    ("0", 0.4, "0"),
    ("0.00", 1.005, "1.01"), // 有効数字 15 桁で見ると 1.00500…なので繰り上がる
    ("0.00", 3.14159, "3.14"),
    ("0.00", -0.001, "-0.00"),
    ("#,##0", 1234567.0, "1,234,567"),
    ("#,##0", 0.0, "0"),
    ("#,##0", -1234.0, "-1,234"),
    ("#,##0", 999.5, "1,000"),
    ("#,##0.00", 1234.567, "1,234.57"),
    ("#,##0,", 1234567.0, "1,235"),
    ("0.00%", 0.1234, "12.34%"),
    ("0%", 0.07, "7%"),
    ("0.00E+00", 12345.0, "1.23E+04"),
    ("0.00E+00", 0.000123, "1.23E-04"),
    ("0.00E+00", 0.0, "0.00E+00"),
    ("0.00E+00", 9.999, "1.00E+01"),
    ("##0.0E+0", 12345.0, "12.3E+3"),
    ("##0.0E+0", 1234567.0, "1.2E+6"),
    // 以下は POI の NumberFormatApproxTests.xlsx と NumberFormatTests.xlsx を Excel で保存した値
    ("#,##0.00e+00", 3.14159, "3.14e+00"),
    ("|#.#|e+|#|", 123456.789, "|1.2|e|+5|"),
    ("|#.#|e-|#|", 123456.789, "|1.2|e|5|"),
    ("|#.#|e+|????|", 1.2345678e142, "|1.2|e|+ 142|"),
    ("|#.#|e+|000,00|", 1.2345678e-142, "|1.2|e|-00142|"),
    ("|#%e-#|", 123456.789, "|1%e5|"),
    ("|#,e-#|", 123456.789, "|1e5|"),
    ("|0000.0000|e-|0|", 123456.789, "|0012.3457|e|4|"),
    ("|#,######.####|e-|#|", 0.0, "|0,000,000.|e|0|"),
    ("|?.?|e-|?|", 0.0, "|0. |e|0|"),
    ("?,?????????", 1234567.0, "    1,234,567"),
    ("#.##", 0.5, ".5"),
    ("#.##", 2.0, "2."),
    ("0.0#", 1.5, "1.5"),
    ("0.0#", 1.25, "1.25"),
    ("???.??", 1.5, "  1.5 "),
    (".00", 1.5, "1.50"),
    ("000-0000", 1234567.0, "123-4567"),
    ("00000", 42.0, "00042"),
    ("0;(0)", -5.0, "(5)"),
    ("0;(0)", 5.0, "5"),
    ("0;-0;\"zero\"", 0.0, "zero"),
    ("\"$\"#,##0.00", 1234.5, "$1,234.50"),
    ("\"$\"#,##0.00", -1.0, "-$1.00"),
    ("[$€-407]#,##0", 5.0, "€5"),
    ("[$-411]0", 5.0, "5"),
    ("0\" kg\"", 3.0, "3 kg"),
    ("0\\ \\k\\g", 3.0, "3 kg"),
    ("[>=100]0\"+\";0", 150.0, "150+"),
    ("[>=100]0\"+\";0", 5.0, "5"),
    ("@", 5.0, "5"),
    ("General\" pcs\"", 3.0, "3 pcs"),
  ]
  for case in cases {
    let (f, x, want) = case
    assert_eq((f, x, fmt(f, Number(x))), (f, x, want))
  }
}

///|
test "組み込みの番号" {
  let cases : Array[(Int32, @core.Value, String)] = [
    (0, Number(1.5), "1.5"),
    (3, Number(1234.0), "1,234"),
    (10, Number(0.5), "50.00%"),
    (14, Number(45292.0), "1/1/2024"),
    (22, Number(45292.5), "1/1/2024 12:00"),
    (37, Number(-1234.0), "(1,234)"),
    (41, Number(1234.0), " 1,234 "),
    (41, Number(0.0), " - "),
    (41, Number(-1234.0), " (1,234)"),
    (41, Text("ab"), " ab "),
    (46, Number(1.5), "36:00:00"),
    (49, Text("ab"), "ab"),
  ]
  for case in cases {
    let (id, v, want) = case
    let f = @core.builtin_numfmt(id).unwrap()
    assert_eq((id, fmt(f, v)), (id, want))
  }
  for id in [27, 36, 50, -1] {
    assert_eq(@core.builtin_numfmt(id), None)
  }
}

///|
test "地域で変わる組み込みの番号" {
  let ja = @core.Locale::ja_jp()
  let en = @core.Locale::en_us()
  // (地域, 番号, 値, 表示の文字)。和暦の番号は「日本語の組み込みの和暦の番号」で見る
  let cases : Array[(String, @core.Locale, Int32, Double, String)] = [
    ("en", en, 14, 46027.0, "1/5/2026"),
    ("en", en, 22, 46027.75, "1/5/2026 18:00"),
    ("ja", ja, 14, 46027.0, "2026/1/5"),
    ("ja", ja, 22, 46027.75, "2026/1/5 18:00"),
    ("ja", ja, 15, 46027.0, "5-Jan-26"),
    ("ja", ja, 30, 46027.0, "1/5/26"),
    ("ja", ja, 31, 46027.0, "2026年1月5日"),
    ("ja", ja, 32, 0.75, "18時00分"),
    ("ja", ja, 33, 0.75, "18時00分00秒"),
    ("ja", ja, 34, 46027.0, "2026年1月"),
    ("ja", ja, 35, 46027.0, "1月5日"),
    ("ja", ja, 52, 46027.0, "2026年1月"),
    ("ja", ja, 56, 46027.0, "1月5日"),
  ]
  for case in cases {
    let (name, locale, id, x, want) = case
    let f = @core.builtin_numfmt(id, locale~).unwrap()
    let got = @core.NumFmt::parse(f).unwrap().format(Number(x), locale~).text
    assert_eq((name, id, got), (name, id, want))
  }
  // 表の無い番号は、どちらの地域でも無い
  for id in [23, 59, 81, 164] {
    assert_eq(@core.builtin_numfmt(id, locale=ja), None, msg="\{id}")
  }
  // 名前は日本語の地域でも英語のまま
  let f = @core.NumFmt::parse("ddd mmm AM/PM").unwrap()
  assert_eq(f.format(Number(46027.75), locale=ja).text, "Mon Jan PM")
}

///|
test "Locale::from_lang" {
  let cases : Array[(String, String)] = [
    ("ja_JP.UTF-8", "yyyy/m/d"),
    ("ja", "yyyy/m/d"),
    ("ja_JP", "yyyy/m/d"),
    ("JA_JP", "yyyy/m/d"),
    ("ja.UTF-8", "yyyy/m/d"),
    ("ja@x", "yyyy/m/d"),
    ("", "m/d/yyyy"),
    ("C", "m/d/yyyy"),
    ("POSIX", "m/d/yyyy"),
    ("en_US.UTF-8", "m/d/yyyy"),
    ("jav_ID", "m/d/yyyy"),
    ("de_DE", "m/d/yyyy"),
  ]
  for c in cases {
    let got = @core.builtin_numfmt(14, locale=@core.Locale::from_lang(c.0))
    assert_eq((c.0, got), (c.0, Some(c.1)))
  }
}

///|
test "日付と時刻の書式" {
  // 45292 は 2024-01-01（月曜）
  let cases : Array[(String, Double, String)] = [
    ("m/d", 45292.0, "1/1"),
    ("yyyy/mm/dd", 45292.0, "2024/01/01"),
    ("yy/m/d", 45351.0, "24/2/29"),
    ("ddd", 45292.0, "Mon"),
    ("dddd", 45292.0, "Monday"),
    ("m\"/\"d\"(\"ddd\")\"", 45292.0, "1/1(Mon)"),
    ("mmm-yy", 45292.0, "Jan-24"),
    ("mmmm", 45292.0, "January"),
    ("mmmmm", 45292.0, "J"),
    // 6 つ以上の m は月の名前（Excel が保存した値）
    ("mmmmmm", 45292.0, "January"),
    // a、aa、b は書式として受け付け、文字として出す（Excel が書式を受け付けることは保存値で確かめた。表示は未検証）
    ("a", 45292.0, "a"),
    ("aa", 45292.0, "aa"),
    ("b", 45292.0, "b"),
    ("d-mmm", 60.0, "29-Feb"),
    ("yyyy-mm-dd", 0.0, "1900-01-00"),
    ("yyyy-mm-dd hh:mm:ss", 45292.75, "2024-01-01 18:00:00"),
    ("h:mm", 0.999999, "0:00"), // 秒で丸めて翌日の 0 時
    ("h:mm AM/PM", 0.75, "6:00 PM"),
    ("h:mm AM/PM", 0.0, "12:00 AM"),
    ("h:mm a/p", 0.75, "6:00 p"),
    ("H:MM", 0.5 + 5.0 / 1440.0, "12:05"),
    ("mm:ss", 125.0 / 86400.0, "02:05"),
    ("mm:ss.0", 1.26 / 86400.0, "00:01.3"),
    ("[h]:mm:ss", 1.5, "36:00:00"),
    // 以下は POI の ElapsedFormatTests.xlsx を Excel で保存した値（負の値は下の 1904 年基準のテスト）
    (
      "[s]\" [yes, \"ss\"] seconds\"", 0.085462962962962963, "7384 [yes, 7384] seconds",
    ),
    ("s:m\" @ hour \"[hh]", 3.14159, "53:23 @ hour 75"),
    ("[mm]:ss", 1.0 / 24.0, "60:00"),
    ("yyyy", -1.0, "########"),
    ("yyyy", 2958466.0, "########"),
    // 1900 年基準では、経過時間も負の値は表示できない（pycel の tests/fixtures/text.xlsx の TEXT が #VALUE!）
    ("[h]:m", -1.0, "########"),
    ("[s].000", -1.0, "########"),
    // 経過時間の 1 つの単位だけの節は、負の値も出す
    ("[h]", -1.0, "-24"),
    ("[m]", -1.0, "-1440"),
    // 経過時間だけの節は、日付の範囲を超えても出す
    ("[hh]", 71003160.0, "1704075840"),
    ("h", 2958466.0, "########"),
  ]
  for case in cases {
    let (f, x, want) = case
    assert_eq((f, x, fmt(f, Number(x))), (f, x, want))
  }
}

///|
test "1904 年基準のブックでは、経過時間の負の値を符号と絶対値で出す" {
  // POI の ElapsedFormatTests.xlsx（date1904）を Excel で保存した値
  let cases : Array[(String, Double, String)] = [
    ("[h]:m:s.000", -0.085462962962962963, "-2:3:4.000"),
    (
      "\"It was \"[h]\" [yes, \"h\"] hours and \"mm:ss", -3.14159, "-It was 75 [yes, 75] hours and 23:53",
    ),
  ]
  for c in cases {
    let got = @core.NumFmt::parse(c.0)
      .unwrap()
      .format(Number(c.1), date_system=Date1904).text
    assert_eq(got, c.2, msg=c.0)
  }
}

///|
test "色" {
  let nf = @core.NumFmt::parse("[Blue]0;[Red]-0").unwrap()
  assert_eq(nf.format(Number(3.0)), { text: "3", color: Some(Indexed(12)), })
  assert_eq(nf.format(Number(-3.0)), { text: "-3", color: Some(Indexed(10)), })
  let nf = @core.NumFmt::parse("[Color3]0").unwrap()
  assert_eq(nf.format(Number(1.0)).color, Some(Indexed(10)))
}

///|
test "数でない値" {
  let cases : Array[(String, @core.Value, String)] = [
    ("0.00", Text("abc"), "abc"),
    ("\"x\"@", Text("abc"), "xabc"),
    ("0;-0;0;\"<\"@\">\"", Text("abc"), "<abc>"),
    ("0.00", Bool(true), "TRUE"),
    ("0.00", Error(NA), "#N/A"),
    ("0.00", Empty, ""),
  ]
  for case in cases {
    let (f, v, want) = case
    assert_eq(fmt(f, v), want)
  }
}

///|
test "読めない書式" {
  let cases : Array[(String, @core.NumFmtError)] = [
    (
      "# ??????/??????",
      Unsupported("分母の桁が 5 より多い分数の書式"),
    ),
    (
      "# ?/123456",
      Unsupported("分母が 99999 より大きい分数の書式"),
    ),
    ("0.0 ?/?", Unsupported("小数点か指数のある分数の書式")),
    ("0E+0 ?/?", Unsupported("小数点か指数のある分数の書式")),
    ("# ?/? ?/?", Unsupported("分母の後ろに桁のある分数の書式")),
    ("?/4?", Unsupported("分母の後ろに桁のある分数の書式")),
    ("[DBNum1]0", Unsupported("[DBNum1]")),
    ("\"abc", Invalid("閉じていない引用符")),
    ("[Red0", Invalid("閉じていない [")),
    ("0;0;0;@;0", Invalid("節が 4 つより多い")),
    ("[>x]0", Invalid("読めない条件 [>x]")),
    (
      "[$-F800]dddd, mmmm dd, yyyy",
      Unsupported("システムの日付と時刻の書式"),
    ),
    (
      "[$-x-sysdate]dddd",
      Unsupported("システムの日付と時刻の書式"),
    ),
    ("[$-411]dddd", Unsupported("ロケール 411 の月と曜日の名前")),
    // 以下は pycel の tests/fixtures/text.xlsx で TEXT が #VALUE! になる書式
    (";-  ##.0;\"ZERO\"@;\"X\"", Invalid("最後でない節の @")),
    ("#,#\"ZZ\"#.0\"YY\"00@", Invalid("桁と @ を混ぜた節")),
    ("#,#\"ZZ\"#.0Y00", Invalid("日付と # か ? の桁を混ぜた節")),
  ]
  for case in cases {
    let (f, want) = case
    assert_eq(@core.NumFmt::parse(f).map(fn(_) { () }), Err(want))
  }
}

///|
test "日付と時刻の書式の種類" {
  let cases : Array[(String, @core.TemporalKind?)] = [
    ("yyyy/mm/dd", Some(DateValue)),
    ("ddd", Some(DateValue)),
    ("yyyy/mm/dd h:mm", Some(DateValue)),
    ("h:mm AM/PM", Some(TimeOfDay)),
    ("mm:ss", Some(TimeOfDay)),
    ("[h]:mm", Some(Duration)),
    ("0.00", None),
    ("General", None),
    ("@", None),
  ]
  for case in cases {
    let (f, want) = case
    assert_eq((f, @core.NumFmt::parse(f).unwrap().temporal()), (f, want))
  }
}

///|
test "レビューで直した振る舞い" {
  let nan = 0.0 / 0.0
  let inf = 1.0 / 0.0
  let cases : Array[(String, Double, String)] = [
    ("0.00", nan, "#NUM!"),
    ("0.00", inf, "#NUM!"),
    ("General", -inf, "#NUM!"),
    ("0.000E+00", 1.0e-300, "1.000E-300"),
    ("General", 1.0e-300, "1E-300"),
    ("h:mmm", 0.5 + 5.0 / 1440.0, "12:Jan"), // 3 文字以上の m は月
    ("General", -0.123456789012, "-0.123456789"), // 符号は 11 文字に数えない
    ("General", 0.123456789012, "0.123456789"),
    ("0!;0", -5.0, "-0;5"), // `!` の後の `;` は文字。節は 1 つで、0 の位置が 2 つ
    ("[$-411]yyyy/m/d", 45292.0, "2024/1/1"), // 名前を出さない日付の書式は読める
    ("[$-409]dddd", 45292.0, "Monday"),
    ("0,,", 1234567890.0, "1235"),
    ("#,##0.0,,", 1234567890.0, "1,234.6"),
    ("??,??0", 1234.0, " 1,234"),
  ]
  for case in cases {
    let (f, x, want) = case
    assert_eq((f, fmt(f, Number(x))), (f, want))
  }
}

///|
test "条件と節の選び方" {
  let cases : Array[(String, Double, String)] = [
    // どの条件の節にも当たらなければ General（POI の FormatChoiceTests.xlsx を Excel で保存した値）。
    ("[<10]#\" Wow\"", 10.0, "10"),
    ("[=-10]#\" Wow\"", -11.0, "-11"),
    ("[< 10]#\" Wow\"", 1.0, "1 Wow"),
    ("[>10]\"big\";[<-10]\"small\";[=0]\"zero\"", 5.0, "5"),
    ("[>10]\"big\";[<-10]\"small\";[=0]\"zero\"", 0.0, "zero"),
    ("[>10]\"big\";[<-10]\"small\";[=0]\"zero\"", 11.0, "big"),
    // 条件の数が NaN（parse_double は nan を読む）なら、<> だけが当たる。Excel の振る舞いは未検証で、今の結果を固定する
    ("[<nan]\"hit\"", 5.0, "5"),
    ("[<=nan]\"hit\"", 5.0, "5"),
    ("[>nan]\"hit\"", 5.0, "5"),
    ("[>=nan]\"hit\"", 5.0, "5"),
    ("[=nan]\"hit\"", 5.0, "5"),
    ("[<>nan]\"hit\"", 5.0, "hit"),
    // 4 つめの節は文字のためだけに使い、数には使わない。
    ("0;-0;\"z\";[Red]@", 0.0, "z"),
    // 2 つか 3 つの節の最後の `@` の節は文字の節で、数には使わない（pycel の tests/fixtures/text.xlsx）
    ("w;x;z@", 0.0, "w"),
    ("w;x@", -1.0, "-w"),
    // 1 つだけの `@` の節は数にも使う
    ("\"<\"@", 5.0, "<5"),
    // 小数部の 2 つめからの `.` は文字、`,` は消えるか文字（pycel の tests/fixtures/text.xlsx）
    ("#.###.#.#.#", 890123.456789, "890123.456.7.8.9"),
    ("#,###.##.#", 890123.456789, "890,123.45.7"),
    ("0,x#.00.0", 890123.456789, "89012x3.45.7"),
    ("#x,0,#.00.0", 890123.456789, "890,1x,23.45.7"),
    ("#.###,x,##", 890123.456789, "890123.456x,79"),
    (",#.00.0", 890123.456789, ",890123.45.7"),
    // 後ろに桁の無い `,` は 1,000 で割る
    ("#,##0,", 1234567.0, "1,235"),
    ("#, ?/?", 4500.0, "4 1/2"),
  ]
  for case in cases {
    let (f, x, want) = case
    assert_eq((f, fmt(f, Number(x))), (f, want))
  }
  let nf = @core.NumFmt::parse("0;-0;0;[Red]\"<\"@").unwrap()
  assert_eq(nf.format(Text("a")), { text: "<a", color: Some(Indexed(10)), })
}

///|
/// 要約のうち、真になる項目の名前を並べる。表で比べやすくするため。
fn summary_flags(s : @core.NumFmtSummary) -> Array[String] {
  let out = []
  let flags = [
    ("thousands", s.thousands),
    ("percent", s.percent),
    ("scientific", s.scientific),
    ("currency", s.currency),
    ("year", s.year),
    ("month_number", s.month_number),
    ("month_name", s.month_name),
    ("day", s.day),
    ("weekday", s.weekday),
    ("hour", s.hour),
    ("minute", s.minute),
    ("second", s.second),
    ("ampm", s.ampm),
    ("negative_red", s.negative_red),
    ("negative_parens", s.negative_parens),
  ]
  for f in flags {
    if f.1 {
      out.push(f.0)
    }
  }
  out
}

///|
test "表示の形式の要約" {
  let cases : Array[(String, @core.NumFmtKind, Int32, Array[String])] = [
    ("General", GeneralKind, 0, []),
    ("0", NumberKind, 0, []),
    ("0.00", NumberKind, 2, []),
    ("#,##0", NumberKind, 0, ["thousands"]),
    ("0.0%", NumberKind, 1, ["percent"]),
    ("0.00E+00", NumberKind, 2, ["scientific"]),
    (
      "\"$\"#,##0.00_);[Red]\\(\"$\"#,##0.00\\)",
      NumberKind,
      2,
      ["thousands", "currency", "negative_red", "negative_parens"],
    ),
    ("[$¥-411]#,##0", NumberKind, 0, ["thousands", "currency"]),
    ("#,##0;(#,##0)", NumberKind, 0, ["thousands", "negative_parens"]),
    ("m/d/yyyy", DateKind, 0, ["year", "month_number", "day"]),
    ("d-mmm", DateKind, 0, ["month_name", "day"]),
    ("ddd", DateKind, 0, ["weekday"]),
    ("h:mm:ss AM/PM", DateKind, 0, ["hour", "minute", "second", "ampm"]),
    ("[h]:mm", DateKind, 0, ["hour", "minute"]),
    ("@", TextKind, 0, []),
    ("# ?/?", FractionKind, 0, []),
  ]
  for case in cases {
    let (f, kind, decimals, flags) = case
    let s = @core.NumFmt::parse(f).unwrap().summary()
    assert_eq(
      (f, s.kind, s.decimals, summary_flags(s)),
      (f, kind, decimals, flags),
    )
  }
}

///|
test "分数の書式" {
  let cases : Array[(String, Double, String)] = [
    // 根拠: TEXT の文書の例。0.34 は、TRIM の前は頭に空白が付く
    ("# ?/?", 4.34, "4 1/3"),
    ("# ?/?", 0.34, " 1/3"),
    // 根拠: 数の書式の文書の例（分子をそろえる）
    ("# ???/???", 5.25, "5   1/4  "),
    ("# ???/???", 5.3, "5   3/10 "),
    // 以下は文書に無く、Excel で確かめていない（format_fraction の FIXME）
    ("# ??/??", 0.5, "  1/2 "),
    ("# ??/??", 3.14159, "3 14/99"),
    ("# ??/??", 3.5, "3  1/2 "),
    ("?????/?????", 0.5, "    1/2    "),
    ("# ?/?", 4.0, "4    "),
    ("# ?/?", 0.0, "0    "),
    ("# ?/?", 4.97, "5    "),
    ("# ?/?", -4.34, "-4 1/3"),
    ("0 ?/?", 0.34, "0 1/3"),
    ("# ?/4", 1.3, "1 1/4"),
    ("# ??/16", 2.5, "2  8/16"),
    ("# ??/16", 1.3, "1  5/16"),
    ("?/4", 0.125, "1/4"),
    ("?/4", 0.1, "0/4"),
    ("?/4", 1.25, "5/4"),
    ("?/?", 0.0, "0/1"),
    ("#,### ?/?", 1234.5, "1,234 1/2"),
    ("#, ?/?", 4500.0, "4 1/2"),
    ("# ?/?%", 0.045, "4 1/2%"),
    // 2 つめの節は符号を書式が持つので、絶対値を出す
    ("?/?;(?/?)", -0.5, "(1/2)"),
    // 日付の / は分数にしない
    ("m/d", 45292.0, "1/1"),
    // 以下は POI の NumberFormatTests.xlsx を Excel で保存した値
    ("|#\\:#/#|", 0.75, "|3/4|"),
    ("|#\\:#/#|", 1.0, "|1|"),
    ("|#-#-#\\:#/#|", 0.75, "|--3/4|"),
    ("|#\\:#=/=#|", 23.75, "|23:3=/=4|"),
    ("|#\\:? ?0#/000", 23.75, "|2:3  03/004"),
    ("|?\\:?0=/=#|", 0.75, "|   3=/=4|"),
    ("|#\\:?=/=#|", 0.75, "| 3=/=4|"),
    ("|#\\:?=/=#|", 0.0, "|0      |"),
    ("|#\\:0=/=#|", 0.0, "|0=/=1|"),
    ("|?\\:0=/=#|", 0.0, "|0:0=/=1|"),
    ("|0\\:#=/=#|", 0.0, "|0|"),
    ("|#_#/#|", 3.75, "|15 /4|"),
    ("|#_#/#|", 0.0, "|0 /1|"),
  ]
  for case in cases {
    let (f, x, want) = case
    assert_eq((f, x, fmt(f, Number(x))), (f, x, want))
  }
}

///|
/// step_decimals の答えが Some なら、NumFmt::parse で読めることも確かめる。
fn check_step(
  code : String,
  up : Bool,
  shown : String,
  want : String?,
) -> Unit raise {
  let got = @core.step_decimals(code, up, shown~)
  assert_eq(
    got,
    want,
    msg="\{code} \{if up { "増やす" } else { "減らす" }} \{shown}",
  )
  if got is Some(g) {
    assert_true(@core.NumFmt::parse(g) is Ok(_), msg=g)
  }
}

///|
test "step_decimals: 増やす" {
  let d29 = "0." + "0".repeat(29)
  let d30 = "0." + "0".repeat(30)
  let cases : Array[(String, String?)] = [
    ("0", Some("0.0")),
    ("0.00", Some("0.000")),
    ("#,##0", Some("#,##0.0")),
    // 桁の後ろの尺度の , より前に足す
    ("#,##0,", Some("#,##0.0,")),
    ("000-0000", Some("000-0000.0")),
    ("0%", Some("0.0%")),
    ("\"¥\"#,##0", Some("\"¥\"#,##0.0")),
    ("0\" kg\"", Some("0.0\" kg\"")),
    ("0\\ \\k\\g", Some("0.0\\ \\k\\g")),
    ("_(* #,##0_)", Some("_(* #,##0.0_)")),
    // 引用符、\、角括弧の中の 0 と . は桁と見ない
    ("0\"0.0\"", Some("0.0\"0.0\"")),
    ("0\\.0", Some("0\\.0.0")),
    ("[>100.5]0", Some("[>100.5]0.0")),
    ("[$¥-411]#,##0", Some("[$¥-411]#,##0.0")),
    ("[Red]0.00", Some("[Red]0.000")),
    // 小数の # も小数の桁に数える
    ("0.0#", Some("0.0#0")),
    // 指数は仮数の小数を変える
    ("0.00E+00", Some("0.000E+00")),
    ("0E+00", Some("0.0E+00")),
    ("##0.0E+0", Some("##0.00E+0")),
    // 節ごと
    ("#,##0_);[Red](#,##0)", Some("#,##0.0_);[Red](#,##0.0)")),
    ("0.00;-0.00;0.00;@", Some("0.000;-0.000;0.000;@")),
    // 会計の 0 の節（"-"）は桁が無いので変えない
    (
      "_(* #,##0_);_(* \\(#,##0\\);_(* \"-\"_);_(@_)",
      Some("_(* #,##0.0_);_(* \\(#,##0.0\\);_(* \"-\"_);_(@_)"),
    ),
    ("0;@", Some("0.0;@")),
    // 変えられる節が無い
    ("yyyy/mm/dd", None),
    ("h:mm", None),
    ("mm:ss.0", None),
    ("[h]:mm:ss", None),
    ("# ?/?", None),
    ("@", None),
    ("\"N/A\"", None),
    // 30 桁まで。30 桁の節は増やさず、ほかの節だけ増やす
    (d29, Some(d30)),
    (d30, None),
    (d30 + ";0", Some(d30 + ";0.0")),
    // 読めない書式
    ("0\"", None),
  ]
  for c in cases {
    check_step(c.0, true, "", c.1)
  }
}

///|
test "step_decimals: 減らす" {
  let cases : Array[(String, String?)] = [
    ("0.00", Some("0.0")),
    ("0.0", Some("0")),
    ("#,##0.0", Some("#,##0")),
    ("0.0%", Some("0%")),
    ("#.##", Some("#.#")),
    ("0.0E+00", Some("0E+00")),
    ("0E+00", None),
    ("0.0;0", Some("0;0")),
    ("0;0.0", Some("0;0")),
    ("0", None),
    ("#,##0_);[Red](#,##0)", None),
    ("0;@", None),
    ("yyyy/mm/dd", None),
    ("0." + "0".repeat(30), Some("0." + "0".repeat(29))),
  ]
  for c in cases {
    check_step(c.0, false, "", c.1)
  }
}

///|
test "step_decimals: General は見えている文字の小数の桁から作る" {
  // (書式, 増やすか, 見えている文字, 期待)
  let cases : Array[(String, Bool, String, String?)] = [
    ("General", true, "1234.5", Some("0.00")),
    ("General", true, "12", Some("0.0")),
    ("", true, "", Some("0.0")),
    ("General", true, "-0.25", Some("0.000")),
    ("General", true, "1.2E+10", Some("0.00E+00")),
    // 数でない文字は小数 0 桁（E を含んでも指数にしない）
    ("General", true, "TRUE", Some("0.0")),
    ("General", true, "Hello", Some("0.0")),
    ("General", true, "v1.25", Some("0.0")),
    ("General", false, "Yes", None),
    ("General", false, "1234.5", Some("0")),
    ("General", false, "1.25", Some("0.0")),
    ("General", false, "12", None),
    ("General", false, "", None),
  ]
  for c in cases {
    check_step(c.0, c.1, c.2, c.3)
  }
}

///|
test "step_decimals: 当てた形式の表示の小数が 1 桁ずつ変わる" {
  let cases : Array[(String, Double, String)] = [
    ("0%", 0.1234, "12.3%"),
    ("\"¥\"#,##0", 1234.56, "¥1,234.6"),
    ("0.00E+00", 12345.0, "1.235E+04"),
  ]
  for c in cases {
    let next = @core.step_decimals(c.0, true, shown="").unwrap()
    assert_eq(fmt(next, Number(c.1)), c.2, msg=c.0)
  }
}

///|
test "step_decimals: 増やして減らすと元に戻る" {
  let heads = ["", "\"¥\"", "[Red]", "_("]
  let ints = ["0", "#,##0", "#,##0,", "#"]
  let tails = ["", "%", "E+00", "_)", "\" kg\""]
  for h in heads {
    for i in ints {
      for d in [0, 1, 2, 29] {
        for t in tails {
          let sec = h + i + (if d > 0 { "." + "0".repeat(d) } else { "" }) + t
          for code in [sec, sec + ";" + sec, sec + ";" + sec + ";" + sec + ";@"] {
            guard @core.step_decimals(code, true, shown="") is Some(up) else {
              fail("増やせない: \{code}")
            }
            assert_true(@core.NumFmt::parse(up) is Ok(_), msg=up)
            assert_eq(
              @core.step_decimals(up, false, shown=""),
              Some(code),
              msg=code,
            )
          }
        }
      }
    }
  }
}

///|
test "和暦と日本語の曜日" {
  let ja = @core.Locale::ja_jp()
  let en = @core.Locale::en_us()
  // (書式, 地域, シリアル値, 表示)。境の前日と当日を並べる
  let cases : Array[(String, @core.Locale, Double, String)] = [
    ("ggge", ja, 4594.0, "明治45"),
    ("ggge", ja, 4595.0, "大正1"),
    ("ggge", ja, 9855.0, "大正15"),
    ("ggge", ja, 9856.0, "昭和1"),
    ("ggge", ja, 32515.0, "昭和64"),
    ("ggge", ja, 32516.0, "平成1"),
    ("ggge", ja, 43585.0, "平成31"),
    ("ggge", ja, 43586.0, "令和1"),
    ("ggge", ja, 61.0, "明治33"),
    ("g", ja, 43586.0, "R"),
    ("gg", ja, 32516.0, "平"),
    ("gggg", ja, 9856.0, "昭和"),
    ("gee", ja, 43586.0, "R01"),
    ("eee", ja, 46027.0, "08"),
    // 元年は、gannen の指定でだけ「元」
    ("[$-ja-JP-x-gannen]ggge\"年\"", en, 43586.0, "令和元年"),
    ("[$-ja-JP-x-gannen,80]ggge\"年\"", en, 43831.0, "令和2年"),
    // e と ee は、日本語でない地域かロケールの指定では西暦の 4 桁（MS-OI29500 の注記 f）。g は地域に依らず元号（未検証）
    ("e", en, 46027.0, "2026"),
    ("ee", en, 46027.0, "2026"),
    ("ggg", en, 46027.0, "令和"),
    ("[$-411]ge.m.d", en, 46027.0, "R8.1.5"),
    ("[$-0411]ggge", en, 46027.0, "令和8"),
    ("[$-ja-JP]ggge", en, 46027.0, "令和8"),
    ("[$-409]e", ja, 46027.0, "2026"),
    ("aaa", en, 46027.0, "月"),
    ("aaaa", ja, 46026.0, "日曜日"),
    ("m/d(aaa)", ja, 43586.0, "5/1(水)"),
  ]
  for c in cases {
    let (code, locale, x, want) = c
    let got = @core.NumFmt::parse(code).unwrap().format(Number(x), locale~).text
    assert_eq((code, x, got), (code, x, want))
  }
}

///|
test "日本語の組み込みの和暦の番号" {
  let ja = @core.Locale::ja_jp()
  let cases : Array[(Int32, String)] = [
    (27, "R8.1.5"),
    (28, "令和8年1月5日"),
    (36, "R8.1.5"),
    (58, "令和8年1月5日"),
  ]
  for c in cases {
    let f = @core.builtin_numfmt(c.0, locale=ja).unwrap()
    let got = @core.NumFmt::parse(f).unwrap().format(Number(46027.0), locale=ja).text
    assert_eq((c.0, got), c)
  }
}
