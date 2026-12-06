///|
/// 論理の関数の、Microsoft の文書の Examples。URL は関数ごとにコメントに書く。
/// 次の関数は、Examples の結果かデータが画像だけか、結果の値が書かれていないので入れていない:
/// AND、BYCOL、BYROW、IF、IFNA、IFS、MAKEARRAY、MAP、NOT、OR、REDUCE、SCAN、TRUE。FALSE の文書には Examples が無い。
/// LAMBDA の 18 行は、どれも名前の管理で定義した名前（ToCelsius など）を呼ぶので入れていない。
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
/// ISFORMULA の 4 行は、式を置いたセルが要る。
/// SHEET の 4 行と SHEETS の 2 行は、定義した名前か、Sheet1 と Sheet2 のほかのシートが要る。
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
