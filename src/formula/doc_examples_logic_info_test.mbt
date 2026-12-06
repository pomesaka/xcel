///|
/// 論理の関数の、Microsoft の文書の Examples。URL は関数ごとにコメントに書く。
/// 次の関数は、Examples の結果かデータが画像だけか、結果の値が書かれていないので入れていない:
/// AND、BYCOL、BYROW、IF、IFNA、IFS、MAKEARRAY、MAP、NOT、OR、REDUCE、SCAN、TRUE。FALSE の文書には Examples が無い。
/// IFERROR の例 2 の 3 行は、配列の式を置いた C 列のセルを参照するだけで、その式が書かれていないので入れていない。
test "文書の例: 論理" {
  check_doc_examples([
    // IFERROR: https://support.microsoft.com/en-us/excel/functions/iferror-function
    doc(
      "IFERROR",
      "=IFERROR(A2/B2, \"Error in calculation\")",
      Exact(n(6)),
      cells=logic_quota(),
    ),
    doc(
      "IFERROR",
      "=IFERROR(A3/B3, \"Error in calculation\")",
      Exact(t("Error in calculation")),
      cells=logic_quota(),
    ),
    doc(
      "IFERROR",
      "=IFERROR(A4/B4, \"Error in calculation\")",
      Exact(n(0)),
      cells=logic_quota(),
    ),
    // LAMBDA: https://support.microsoft.com/en-us/excel/functions/lambda-function
    // 例は名前の管理で定義した名前を呼ぶ。名前の式は文書の Refers to から `=` を除いて写した
    doc(
      "LAMBDA",
      "=TOCELSIUS(A2)",
      Exact(n(40)),
      cells=lambda_temps(),
      names=to_celsius(),
    ),
    doc(
      "LAMBDA",
      "=TOCELSIUS(A3)",
      Exact(n(30)),
      cells=lambda_temps(),
      names=to_celsius(),
    ),
    doc(
      "LAMBDA",
      "=TOCELSIUS(A4)",
      Exact(n(20)),
      cells=lambda_temps(),
      names=to_celsius(),
    ),
    doc(
      "LAMBDA",
      "=TOCELSIUS(A5)",
      Exact(n(10)),
      cells=lambda_temps(),
      names=to_celsius(),
    ),
    doc(
      "LAMBDA",
      "=TOCELSIUS(A6)",
      Exact(n(0)),
      cells=lambda_temps(),
      names=to_celsius(),
    ),
    doc(
      "LAMBDA",
      "=HYPOTENUSE(A2,B2)",
      Exact(n(5)),
      cells=lambda_sides(),
      names=hypotenuse(),
    ),
    doc(
      "LAMBDA",
      "=HYPOTENUSE(A3,B3)",
      Exact(n(13)),
      cells=lambda_sides(),
      names=hypotenuse(),
    ),
    doc(
      "LAMBDA",
      "=HYPOTENUSE(A4,B4)",
      Exact(n(25)),
      cells=lambda_sides(),
      names=hypotenuse(),
    ),
    doc(
      "LAMBDA",
      "=HYPOTENUSE(A5,B5)",
      Exact(n(41)),
      cells=lambda_sides(),
      names=hypotenuse(),
    ),
    doc(
      "LAMBDA",
      "=COUNTWORDS(A2)",
      Exact(n(5)),
      cells=lambda_texts(),
      names=count_words(),
    ),
    doc(
      "LAMBDA",
      "=COUNTWORDS(A3)",
      Exact(n(6)),
      cells=lambda_texts(),
      names=count_words(),
    ),
    doc(
      "LAMBDA",
      "=COUNTWORDS(A4)",
      Exact(n(9)),
      cells=lambda_texts(),
      names=count_words(),
    ),
    doc(
      "LAMBDA",
      "=COUNTWORDS(A5)",
      Exact(n(4)),
      cells=lambda_texts(),
      names=count_words(),
    ),
    // 名前の式が TEXT で "mm/dd/yyyy" の文字にするので、結果は日付の値でなく文字
    doc(
      "LAMBDA",
      "=THANKSGIVINGDATE(A2)",
      Exact(t("11/26/2020")),
      cells=lambda_years(),
      names=thanksgiving(),
    ),
    doc(
      "LAMBDA",
      "=THANKSGIVINGDATE(A3)",
      Exact(t("11/25/2021")),
      cells=lambda_years(),
      names=thanksgiving(),
    ),
    doc(
      "LAMBDA",
      "=THANKSGIVINGDATE(A4)",
      Exact(t("11/24/2022")),
      cells=lambda_years(),
      names=thanksgiving(),
    ),
    doc(
      "LAMBDA",
      "=THANKSGIVINGDATE(A5)",
      Exact(t("11/23/2023")),
      cells=lambda_years(),
      names=thanksgiving(),
    ),
    doc(
      "LAMBDA",
      "=THANKSGIVINGDATE(A6)",
      Exact(t("11/28/2024")),
      cells=lambda_years(),
      names=thanksgiving(),
    ),
    // LET: https://support.microsoft.com/en-us/excel/functions/let-function
    // 例 2 は FILTER の結果がこぼれる配列で、値が画像だけなので入れていない
    doc("LET", "=LET(x, 5, SUM(x, 1))", Exact(n(6))),
    // SWITCH: https://support.microsoft.com/en-us/excel/functions/switch-function
    doc(
      "SWITCH",
      "=SWITCH(WEEKDAY(A2),1,\"Sunday\",2,\"Monday\",3,\"Tuesday\",\"No match\")",
      Exact(t("Monday")),
      cells=logic_switch(),
    ),
    doc(
      "SWITCH",
      "=SWITCH(A3,1,\"Sunday\",2,\"Monday\",3,\"Tuesday\")",
      Exact(err(NA)),
      cells=logic_switch(),
    ),
    doc(
      "SWITCH",
      "=SWITCH(A4,1,\"Sunday\",2,\"Monday\",3,\"Tuesday\",\"No match\")",
      Exact(t("No match")),
      cells=logic_switch(),
    ),
    doc(
      "SWITCH",
      "=SWITCH(A5,1,\"Sunday\",7,\"Saturday\",\"weekday\")",
      Exact(t("weekday")),
      cells=logic_switch(),
    ),
    doc(
      "SWITCH",
      "=SWITCH(A6,1,\"Sunday\",2,\"Monday\",3,\"Tuesday\",\"No match\")",
      Exact(t("Tuesday")),
      cells=logic_switch(),
    ),
    // XOR: https://support.microsoft.com/en-us/excel/functions/xor-function
    doc("XOR", "=XOR(3>0,2<9)", Exact(b(false))),
    doc("XOR", "=XOR(3>12,4>6)", Exact(b(false))),
  ])
}

///|
/// LAMBDA の例 1 のデータ（華氏）と名前 ToCelsius。
fn lambda_temps() -> Array[(String, @core.Value)] {
  [("A2", n(104)), ("A3", n(86)), ("A4", n(68)), ("A5", n(50)), ("A6", n(32))]
}

///|
fn to_celsius() -> Array[(String, String)] {
  [("ToCelsius", "LAMBDA(temp, (5/9) * (Temp-32))")]
}

///|
/// LAMBDA の例 2 のデータ（直角三角形の 2 辺）と名前 Hypotenuse。
fn lambda_sides() -> Array[(String, @core.Value)] {
  [
    ("A2", n(3)),
    ("B2", n(4)),
    ("A3", n(5)),
    ("B3", n(12)),
    ("A4", n(7)),
    ("B4", n(24)),
    ("A5", n(9)),
    ("B5", n(40)),
  ]
}

///|
fn hypotenuse() -> Array[(String, String)] {
  [("Hypotenuse", "LAMBDA(a, b, SQRT((a^2+b^2)))")]
}

///|
/// LAMBDA の例 3 のデータ（文）と名前 CountWords。
fn lambda_texts() -> Array[(String, @core.Value)] {
  [
    ("A2", t("Something wicked this way comes.")),
    ("A3", t("I came, I saw, I conquered.")),
    ("A4", t("A quick brown fox jumped over the lazy dog.")),
    ("A5", t("Use the Force, Luke!")),
  ]
}

///|
fn count_words() -> Array[(String, String)] {
  [
    (
      "CountWords", "LAMBDA(text, LEN(TRIM(text)) - LEN(SUBSTITUTE(TRIM(text), \" \", \"\")) + 1)",
    ),
  ]
}

///|
/// LAMBDA の例 4 のデータ（年）と名前 ThanksgivingDate。
fn lambda_years() -> Array[(String, @core.Value)] {
  [
    ("A2", n(2020)),
    ("A3", n(2021)),
    ("A4", n(2022)),
    ("A5", n(2023)),
    ("A6", n(2024)),
  ]
}

///|
fn thanksgiving() -> Array[(String, String)] {
  [
    (
      "ThanksgivingDate", "LAMBDA(year, TEXT(DATE(year, 11, CHOOSE(WEEKDAY(DATE(year, 11, 1)), 26, 25, 24, 23, 22, 28, 27)), \"mm/dd/yyyy\"))",
    ),
  ]
}

///|
/// IFERROR の例のデータ。A4 は空のセル。
fn logic_quota() -> Array[(String, @core.Value)] {
  [
    ("A1", t("Quota")),
    ("B1", t("Units Sold")),
    ("A2", n(210)),
    ("B2", n(35)),
    ("A3", n(55)),
    ("B3", n(0)),
    ("B4", n(23)),
  ]
}

///|
/// SWITCH の例のデータ（A 列）。
fn logic_switch() -> Array[(String, @core.Value)] {
  [("A2", n(2)), ("A3", n(99)), ("A4", n(99)), ("A5", n(2)), ("A6", n(3))]
}

///|
/// 情報の関数の、Microsoft の文書の Examples。URL は関数ごとにコメントに書く。
/// ISBLANK、ISERR、ISERROR、ISLOGICAL、ISNA、ISNONTEXT、ISNUMBER、ISREF、ISTEXT の個別のページは 404 なので、
/// これらをまとめた IS 関数のページ（is-functions）の例を写した。ISNONTEXT はそのページにも例が無い。
/// 次は入れていない:
/// CELL と ISOMITTED は結果が画像だけ。NA の文書には Examples が無い。
/// INFO の 2 行は、結果が開いているブックと計算の設定で変わる（値が書かれていない）。
/// SHEET の =SHEET(Table1) は表（テーブル）の名前が要り、=SHEET(Hi_Temps) はシートに限った名前が要る。どちらも表の行で持てない。
/// ISEVEN の 5 行目は、式の欄に A6 の日付（12/23/2011）があるだけで式が書かれていない。
test "文書の例: 情報" {
  check_doc_examples([
    // ERROR.TYPE: https://support.microsoft.com/en-us/excel/functions/error-type-function
    doc("ERROR.TYPE", "=ERROR.TYPE(A2)", Exact(n(1)), cells=info_errors()),
    doc(
      "ERROR.TYPE",
      "=IF(ERROR.TYPE(A3)<3,CHOOSE(ERROR.TYPE(A3),\"Ranges do not intersect\",\"The divisor is zero\"))",
      Exact(t("The divisor is zero")),
      cells=info_errors(),
    ),
    // IS 関数: https://support.microsoft.com/en-us/excel/functions/is-functions
    doc("ISLOGICAL", "=ISLOGICAL(TRUE)", Exact(b(true))),
    doc("ISLOGICAL", "=ISLOGICAL(\"TRUE\")", Exact(b(false))),
    doc("ISNUMBER", "=ISNUMBER(4)", Exact(b(true))),
    doc("ISREF", "=ISREF(G8)", Exact(b(true))),
    doc("ISREF", "=ISREF(XYZ1)", Exact(b(false))),
    doc("ISBLANK", "=ISBLANK(A2)", Exact(b(false)), cells=info_is()),
    doc("ISERROR", "=ISERROR(A4)", Exact(b(true)), cells=info_is()),
    doc("ISNA", "=ISNA(A4)", Exact(b(false)), cells=info_is()),
    doc("ISNA", "=ISNA(A6)", Exact(b(true)), cells=info_is()),
    doc("ISERR", "=ISERR(A6)", Exact(b(false)), cells=info_is()),
    doc("ISNUMBER", "=ISNUMBER(A5)", Exact(b(true)), cells=info_is()),
    doc("ISTEXT", "=ISTEXT(A3)", Exact(b(true)), cells=info_is()),
    // ISFORMULA: https://support.microsoft.com/en-us/excel/functions/isformula-function
    // 文書の表は調べるセルの中身（A2:A5）と結果だけで、ISFORMULA の式は書かれていない。行ごとに A2 から A5 を指す式と読んだ
    doc("ISFORMULA", "=ISFORMULA(A2)", Exact(b(true)), cells=info_formulas(), formulas=[
      ("A2", "=TODAY()"),
      ("A5", "=3/0"),
    ]),
    doc("ISFORMULA", "=ISFORMULA(A3)", Exact(b(false)), cells=info_formulas(), formulas=[
      ("A2", "=TODAY()"),
      ("A5", "=3/0"),
    ]),
    doc("ISFORMULA", "=ISFORMULA(A4)", Exact(b(false)), cells=info_formulas(), formulas=[
      ("A2", "=TODAY()"),
      ("A5", "=3/0"),
    ]),
    doc("ISFORMULA", "=ISFORMULA(A5)", Exact(b(true)), cells=info_formulas(), formulas=[
      ("A2", "=TODAY()"),
      ("A5", "=3/0"),
    ]),
    // ISEVEN: https://support.microsoft.com/en-us/excel/functions/iseven-function
    doc("ISEVEN", "=ISEVEN(-1)", Exact(b(false))),
    doc("ISEVEN", "=ISEVEN(2.5)", Exact(b(true))),
    doc("ISEVEN", "=ISEVEN(5)", Exact(b(false))),
    doc("ISEVEN", "=ISEVEN(0)", Exact(b(true))),
    // ISODD: https://support.microsoft.com/en-us/excel/functions/isodd-function
    doc("ISODD", "=ISODD(-1)", Exact(b(true))),
    doc("ISODD", "=ISODD(2.5)", Exact(b(false))),
    doc("ISODD", "=ISODD(5)", Exact(b(true))),
    // N: https://support.microsoft.com/en-us/excel/functions/n-function
    doc("N", "=N(A2)", Exact(n(7)), cells=info_n()),
    doc("N", "=N(A3)", Exact(n(0)), cells=info_n()),
    doc("N", "=N(A4)", Exact(n(1)), cells=info_n()),
    doc("N", "=N(A5)", Exact(n(40650)), cells=info_n()),
    doc("N", "=N(\"7\")", Exact(n(0))),
    // SHEET: https://support.microsoft.com/en-us/excel/functions/sheet-function
    // QSalesByRegion は 2 枚目のシートを指すブック全体の名前とだけ書かれ、範囲は書かれていないので Sheet2 の範囲を置いた。
    // Stuff は 3 枚目のシート
    doc(
      "SHEET",
      "=SHEET(QSalesByRegion)",
      Exact(n(2)),
      names=[("QSalesByRegion", "Sheet2!A1:B4")],
      sheets=["Sheet1", "Sheet2", "Stuff"],
    ),
    doc("SHEET", "=SHEET(\"Stuff\")", Exact(n(3)), sheets=[
      "Sheet1", "Sheet2", "Stuff",
    ]),
    // SHEETS: https://support.microsoft.com/en-us/excel/functions/sheets-function
    // ブックは 3 枚のシートで、My3DRef は Sheet2 と Sheet3 にまたがる 3D 参照の名前（指すセルは書かれていないので A1 を置いた）
    doc("SHEETS", "=SHEETS()", Exact(n(3)), sheets=[
      "Sheet1", "Sheet2", "Sheet3",
    ]),
    doc(
      "SHEETS",
      "=SHEETS(My3DRef)",
      Exact(n(2)),
      names=[("My3DRef", "Sheet2:Sheet3!A1")],
      sheets=["Sheet1", "Sheet2", "Sheet3"],
    ),
    // TYPE: https://support.microsoft.com/en-us/excel/functions/type-function
    doc("TYPE", "=TYPE(A2)", Exact(n(2)), cells=info_type()),
    doc("TYPE", "=TYPE(\"Mr. \"&A2)", Exact(n(2)), cells=info_type()),
    doc("TYPE", "=TYPE(2+A2)", Exact(n(16)), cells=info_type()),
    doc("TYPE", "=(2+A2)", Exact(err(Value)), cells=info_type()),
    doc("TYPE", "=TYPE({1,2;3,4})", Exact(n(64))),
  ])
}

///|
/// ERROR.TYPE の例のデータ。
fn info_errors() -> Array[(String, @core.Value)] {
  [("A1", t("Data")), ("A2", err(Null)), ("A3", err(Div0))]
}

///|
/// ISFORMULA の例のデータ。A2 は =TODAY() の値（doc の既定の今日）、A5 は =3/0 の値。式は formulas に書く。
fn info_formulas() -> Array[(String, @core.Value)] {
  [
    ("A2", n(46000)),
    ("A3", n(7)),
    ("A4", t("Hello, world!")),
    ("A5", err(Div0)),
  ]
}

///|
/// IS 関数の例 2 のデータ。
fn info_is() -> Array[(String, @core.Value)] {
  [
    ("A1", t("Data")),
    ("A2", t("Gold")),
    ("A3", t("Region1")),
    ("A4", err(Ref)),
    ("A5", n(330.92)),
    ("A6", err(NA)),
  ]
}

///|
/// N の例のデータ。A5 は 4/17/2011 の日付。
fn info_n() -> Array[(String, @core.Value)] {
  [
    ("A1", t("Data")),
    ("A2", n(7)),
    ("A3", t("Even")),
    ("A4", b(true)),
    ("A5", ymd(2011, 4, 17)),
  ]
}

///|
/// TYPE の例のデータ。
fn info_type() -> Array[(String, @core.Value)] {
  [("A1", t("Data")), ("A2", t("Smith"))]
}
