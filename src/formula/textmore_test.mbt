///|
/// DOLLAR、VALUETOTEXT、ARRAYTOTEXT の Microsoft の文書の例（2026-12-06 に読んだ）。
/// DOLLAR の文書の例は画像なので、結果は文書の形 `$#,##0.00_);($#,##0.00)` から出した値（FIXME: 実機で確かめていない）。
test "通貨と値を文字にする関数: 文書の例" {
  let env = env_of(
    [
      ..column_of("A", 2, [
        b(true),
        n(1234.01234),
        t("Hello"),
        err(Value),
        t("Seattle"),
        n(1234.0),
      ]),
      // ARRAYTOTEXT の例（$1,123.00 は表示の形で、値は 1123）
      ..column_of("C", 2, [b(true), n(1234.01234), t("Hello")]),
      ..column_of("D", 2, [err(Value), t("Seattle"), n(1123.0)]),
    ],
  )
  check_table(
    [
      ("DOLLAR(1234.567)", t("$1,234.57")),
      ("DOLLAR(1234.567,-2)", t("$1,200")),
      ("DOLLAR(-1234.567,-2)", t("($1,200)")),
      ("DOLLAR(-0.123,4)", t("($0.1230)")),
      ("DOLLAR(99.888)", t("$99.89")),
      ("VALUETOTEXT(A2,0)", t("TRUE")),
      ("VALUETOTEXT(A3,0)", t("1234.01234")),
      ("VALUETOTEXT(A4,0)", t("Hello")),
      ("VALUETOTEXT(A5,0)", t("#VALUE!")),
      ("VALUETOTEXT(A7,0)", t("1234")),
      ("VALUETOTEXT(A2,1)", t("TRUE")),
      ("VALUETOTEXT(A3,1)", t("1234.01234")),
      ("VALUETOTEXT(A4,1)", t("\"Hello\"")),
      ("VALUETOTEXT(A5,1)", t("#VALUE!")),
      ("VALUETOTEXT(A6,1)", t("\"Seattle\"")),
      ("VALUETOTEXT(A7,1)", t("1234")),
      (
        "ARRAYTOTEXT(C2:D4,0)",
        t("TRUE, #VALUE!, 1234.01234, Seattle, Hello, 1123"),
      ),
      (
        "ARRAYTOTEXT(C2:D4,1)",
        t("{TRUE,#VALUE!;1234.01234,\"Seattle\";\"Hello\",1123}"),
      ),
    ],
    env,
  )
}

///|
/// 文書の Remarks に書かれたエラーの条件と、境目の値。
test "通貨と値を文字にする関数: エラーと境目" {
  check_table(
    [
      ("DOLLAR(1,128)", err(Value)),
      ("DOLLAR(-0.004)", t("$0.00")),
      ("DOLLAR(\"x\")", err(Value)),
      ("VALUETOTEXT(1,2)", err(Value)),
      ("VALUETOTEXT(\"a\"\"b\",1)", t("\"a\"\"b\"")),
      ("INDEX(VALUETOTEXT({1,\"x\"},1),1,2)", t("\"x\"")),
      ("ARRAYTOTEXT({1,2},2)", err(Value)),
      ("ARRAYTOTEXT(5)", t("5")),
    ],
    env_of([]),
  )
}

///|

///|
/// JIS と ENCODEURL。上の 3 行は文書の例（JIS の文書の例の仮名は絵で、代わりの文字で書かれた字を写した）
test "JIS と ENCODEURL" {
  let lone = String::from_array([Int32::unsafe_to_char(0xD800)])
  check_table(
    [
      ("JIS(\"EXCEL\")", t("ＥＸＣＥＬ")),
      ("JIS(\"ｴｸｾﾙ\")", t("エクセル")),
      (
        "ENCODEURL(\"http://contoso.sharepoint.com/Finance/Profit and Loss Statement.xlsx\")",
        t(
          "http%3A%2F%2Fcontoso.sharepoint.com%2FFinance%2FProfit%20and%20Loss%20Statement.xlsx",
        ),
      ),
      // ここから下は文書に無い。RFC 3986 に合わせた推測（encode_url の FIXME）
      ("ENCODEURL(\"a-_.~Z9\")", t("a-_.~Z9")),
      ("ENCODEURL(\"あ?x=1&y\")", t("%E3%81%82%3Fx%3D1%26y")),
      ("ENCODEURL(\"😀\")", t("%F0%9F%98%80")),
      ("ENCODEURL(12)", t("12")),
      // 対の無いサロゲートは U+FFFD のバイト（@url.percent_encode）
      ("ENCODEURL(\"a" + lone + "\")", t("a%EF%BF%BD")),
    ],
    env_of([]),
  )
}

///|
/// ASC と DBCS、バイトで数える関数（日本語の Excel の数え方。結果は文書の決まりから出した値。
/// FIXME: 文書に日本語の例が無く、実機で確かめていない）。
test "全角と半角、バイトで数える関数" {
  check_table(
    [
      ("ASC(\"ＥＸＣＥＬ\")", t("EXCEL")),
      ("ASC(\"エクセル\")", t("ｴｸｾﾙ")),
      (
        "ASC(\"ガパヴ　ひらがな\")",
        t("ｶﾞﾊﾟｳﾞ ひらがな"),
      ),
      ("ASC(\"EXCEL\")", t("EXCEL")),
      ("DBCS(\"EXCEL\")", t("ＥＸＣＥＬ")),
      ("DBCS(\"ｴｸｾﾙ\")", t("エクセル")),
      ("DBCS(\"ｶﾞﾊﾟｳﾞ ｱﾞ\")", t("ガパヴ　ア゛")),
      ("DBCS(ASC(\"ガギグ「ー」\"))", t("ガギグ「ー」")),
      ("LENB(\"abc\")", n(3.0)),
      ("LENB(\"日本語\")", n(6.0)),
      ("LENB(\"aｱあ\")", n(4.0)),
      ("LEFTB(\"日本語\",4)", t("日本")),
      ("LEFTB(\"日本語\",3)", t("日 ")),
      ("LEFTB(\"日本語\")", t(" ")),
      ("LEFTB(\"abc\",-1)", err(Value)),
      ("RIGHTB(\"日本語\",2)", t("語")),
      ("RIGHTB(\"a日本\",10)", t("a日本")),
      ("MIDB(\"a日本語\",2,4)", t("日本")),
      ("MIDB(\"a日本語\",3,2)", t("  ")),
      ("MIDB(\"abc\",10,2)", t("")),
      ("MIDB(\"abc\",0,2)", err(Value)),
      ("FINDB(\"本\",\"日本語\")", n(3.0)),
      ("FINDB(\"語\",\"日本語\",3)", n(5.0)),
      ("FINDB(\"x\",\"日本語\")", err(Value)),
      ("FINDB(\"日\",\"日本語\",7)", err(Value)),
      ("SEARCHB(\"B\",\"あab\")", n(4.0)),
      ("SEARCHB(\"?b\",\"日ab\")", n(3.0)),
      ("REPLACEB(\"日本語\",3,2,\"x\")", t("日x語")),
      ("REPLACEB(\"abcdef\",2,3,\"*\")", t("a*ef")),
      ("REPLACEB(\"abc\",0,1,\"x\")", err(Value)),
    ],
    env_of([]),
  )
}
