///|
/// 文字の関数の、Microsoft の文書の Examples。URL は関数ごとにコメントに書く。
/// TEXTAFTER と TEXTBEFORE の結果は、文書の表が端の空白を見せないので、区切りの前後に残る空白を足して書いた。
test "文書の例: 文字" {
  let currency = [
    ("A1", t("Currency")),
    ("A2", t("US Dollar")),
    ("A3", t("Australian Dollar")),
    ("A4", t("Chinese Yuan")),
    ("A5", t("Hong Kong Dollar")),
    ("A6", t("Israeli Shekel")),
    ("A7", t("South Korean Won")),
    ("A8", t("Russian Ruble")),
  ]
  let ab_bc = [
    ("B1", t("A's")),
    ("C1", t("B's")),
    ("B2", t("a1")),
    ("C2", t("b1")),
    ("B3", t("a2")),
    ("C3", t("b2")),
    ("B4", t("a4")),
    ("C4", t("b4")),
    ("B5", t("a5")),
    ("C5", t("b5")),
    ("B6", t("a6")),
    ("C6", t("b6")),
    ("B7", t("a7")),
    ("C7", t("b7")),
  ]
  let ab_ab = [
    ("A1", t("A's")),
    ("B1", t("B's")),
    ("A2", t("a1")),
    ("B2", t("b1")),
    ("A3", t("a2")),
    ("B3", t("b2")),
    ("A4", t("a4")),
    ("B4", t("b4")),
    ("A5", t("a5")),
    ("B5", t("b5")),
    ("A6", t("a6")),
    ("B6", t("b6")),
    ("A7", t("a7")),
    ("B7", t("b7")),
  ]
  let cities = [
    ("A1", t("City")),
    ("B1", t("State")),
    ("C1", t("Postcode")),
    ("D1", t("Country")),
    ("A2", t("Tulsa")),
    ("B2", t("OK")),
    ("C2", n(74133)),
    ("D2", t("US")),
    ("A3", t("Seattle")),
    ("B3", t("WA")),
    ("C3", n(98109)),
    ("D3", t("US")),
    ("A4", t("Iselin")),
    ("B4", t("NJ")),
    ("C4", t("08830")),
    ("D4", t("US")),
    ("A5", t("Fort Lauderdale")),
    ("B5", t("FL")),
    ("C5", n(33309)),
    ("D5", t("US")),
    ("A6", t("Tempe")),
    ("B6", t("AZ")),
    ("C6", n(85285)),
    ("D6", t("US")),
    ("A7", t("end")),
    ("A8", t(",")),
    ("B8", t(",")),
    ("C8", t(",")),
    ("D8", t(";")),
  ]
  let names = [
    ("A1", t("Data")),
    ("A2", t("Marcus Aurelius")),
    ("A3", t("Socrates")),
    ("A4", t("Immanuel Kant")),
  ]
  let hood = [
    ("A1", t("Data")),
    ("A2", t("Little Red Riding Hood's red hood")),
    ("A3", t("Little red Riding Hood's red hood")),
  ]
  // TEXTBEFORE の文書の表は、1 行目と 2 行目が入れ替わって見える。見えるとおりに置く
  let hood_before = [
    ("A1", t("Little Red Riding Hood's red hood")),
    ("A2", t("Data")),
    ("A3", t("Little red Riding Hood's red hood")),
  ]
  let fish = [
    ("A1", t("Data")),
    ("A2", t("brook trout")),
    ("B2", t("Andreas")),
    ("C2", t("Hauser")),
    ("A3", t("species")),
    ("B3", t("Fourth")),
    ("C3", t("Pine")),
    ("A4", n(32)),
  ]
  let statements = [
    ("A1", t("Data")),
    ("A2", t("Statements")),
    ("A3", t("Profit Margin")),
    ("A4", t("margin")),
    ("A5", t("The \"boss\" is here.")),
  ]
  let v2t = [
    ("A1", t("Data")),
    ("A2", b(true)),
    ("A3", n(1234.01234)),
    ("A4", t("Hello")),
    ("A5", err(Value)),
    ("A6", t("Seattle")),
    ("A7", n(1234)),
  ]
  check_doc_examples([
    // ASC: https://support.microsoft.com/en-us/excel/functions/asc-function
    doc("ASC", "=ASC(\"EXCEL\")", Exact(t("EXCEL"))),
    // CHAR: https://support.microsoft.com/en-us/excel/functions/char-function
    doc("CHAR", "=CHAR(65)", Exact(t("A"))),
    doc("CHAR", "=CHAR(33)", Exact(t("!"))),
    // CLEAN: https://support.microsoft.com/en-us/excel/functions/clean-function
    // A2 は =CHAR(9)&"Monthly report"&CHAR(10)
    doc("CLEAN", "=CLEAN(A2)", Exact(t("Monthly report")), cells=[
      ("A1", t("Data")),
      ("A2", t("\tMonthly report\n")),
    ]),
    // CODE: https://support.microsoft.com/en-us/excel/functions/code-function
    doc("CODE", "=CODE(\"A\")", Exact(n(65))),
    doc("CODE", "=CODE(\"!\")", Exact(n(33))),
    // CONCAT: https://support.microsoft.com/en-us/excel/functions/concat-function
    doc(
      "CONCAT",
      "=CONCAT(B:B, C:C)",
      Exact(t("A'sa1a2a4a5a6a7B'sb1b2b4b5b6b7")),
      cells=ab_bc,
    ),
    doc(
      "CONCAT",
      "=CONCAT(B2:C8)",
      Exact(t("a1b1a2b2a4b4a5b5a6b6a7b7")),
      cells=ab_bc,
    ),
    doc(
      "CONCAT",
      "=CONCAT(\"Stream population for \", A2,\" \", A3, \" is \", A4, \"/mile.\")",
      Exact(t("Stream population for brook trout species is 32/mile.")),
      cells=fish,
    ),
    doc(
      "CONCAT",
      "=CONCAT(B2,\" \", C2)",
      Exact(t("Andreas Hauser")),
      cells=fish,
    ),
    doc(
      "CONCAT",
      "=CONCAT(C2, \", \", B2)",
      Exact(t("Hauser, Andreas")),
      cells=fish,
    ),
    doc(
      "CONCAT",
      "=CONCAT(B3,\" & \", C3)",
      Exact(t("Fourth & Pine")),
      cells=fish,
    ),
    doc("CONCAT", "=B3 & \" & \" & C3", Exact(t("Fourth & Pine")), cells=fish),
    // CONCATENATE: https://support.microsoft.com/en-us/excel/functions/concatenate-function
    doc(
      "CONCATENATE",
      "=CONCATENATE(\"Stream population for \", A2, \" \", A3, \" is \", A4, \"/mile.\")",
      Exact(t("Stream population for brook trout species is 32/mile.")),
      cells=fish,
    ),
    doc(
      "CONCATENATE",
      "=CONCATENATE(B2, \" \", C2)",
      Exact(t("Andreas Hauser")),
      cells=fish,
    ),
    doc(
      "CONCATENATE",
      "=CONCATENATE(B3, \" & \", C3)",
      Exact(t("Fourth & Pine")),
      cells=fish,
    ),
    doc(
      "CONCATENATE",
      "=B3 & \" & \" & C3",
      Exact(t("Fourth & Pine")),
      cells=fish,
    ),
    // EXACT: https://support.microsoft.com/en-us/excel/functions/exact-function
    doc("EXACT", "=EXACT(A2,B2)", Exact(b(true)), cells=[
      ("A2", t("word")),
      ("B2", t("word")),
    ]),
    doc("EXACT", "=EXACT(A3,B3)", Exact(b(false)), cells=[
      ("A3", t("Word")),
      ("B3", t("word")),
    ]),
    doc("EXACT", "=EXACT(A4,B4)", Exact(b(false)), cells=[
      ("A4", t("w ord")),
      ("B4", t("word")),
    ]),
    // FIXED: https://support.microsoft.com/en-us/excel/functions/fixed-function
    doc("FIXED", "=FIXED(A2, 1)", Exact(t("1,234.6")), cells=[
      ("A2", n(1234.567)),
    ]),
    doc("FIXED", "=FIXED(A2, -1)", Exact(t("1,230")), cells=[
      ("A2", n(1234.567)),
    ]),
    doc("FIXED", "=FIXED(A3, -1, TRUE)", Exact(t("-1230")), cells=[
      ("A3", n(-1234.567)),
    ]),
    doc("FIXED", "=FIXED(A4)", Exact(t("44.33")), cells=[("A4", n(44.332))]),
    // LEFT: https://support.microsoft.com/en-us/excel/functions/left-function
    doc("LEFT", "=LEFT(A2,4)", Exact(t("Sale")), cells=[("A2", t("Sale Price"))]),
    doc("LEFT", "=LEFT(A3)", Exact(t("S")), cells=[("A3", t("Sweden"))]),
    // LEN: https://support.microsoft.com/en-us/excel/functions/len-function
    // 文書の表は横に組まれ、B1 が Phoenix, AZ、B2 が空
    doc("LEN", "=LEN(B1)", Exact(n(11)), cells=[
      ("A1", t("Data")),
      ("B1", t("Phoenix, AZ")),
    ]),
    doc("LEN", "=LEN(B2)", Exact(n(0)), cells=[
      ("A1", t("Data")),
      ("B1", t("Phoenix, AZ")),
    ]),
    // LOWER: https://support.microsoft.com/en-us/excel/functions/lower-function
    doc("LOWER", "=LOWER(A2)", Exact(t("e. e. cummings")), cells=[
      ("A2", t("E. E. Cummings")),
    ]),
    doc("LOWER", "=LOWER(A3)", Exact(t("apt. 2b")), cells=[("A3", t("Apt. 2B"))]),
    // MID: https://support.microsoft.com/en-us/excel/functions/mid-function
    doc("MID", "=MID(A2,1,5)", Exact(t("Fluid")), cells=[
      ("A2", t("Fluid Flow")),
    ]),
    doc("MID", "=MID(A2,7,20)", Exact(t("Flow")), cells=[
      ("A2", t("Fluid Flow")),
    ]),
    doc("MID", "=MID(A2,20,5)", Exact(t("")), cells=[("A2", t("Fluid Flow"))]),
    // NUMBERVALUE: https://support.microsoft.com/en-us/excel/functions/numbervalue-function
    doc(
      "NUMBERVALUE",
      "=NUMBERVALUE(\"2.500,27\",\",\",\".\")",
      Rounded(2500.27, 2),
    ),
    // PROPER: https://support.microsoft.com/en-us/excel/functions/proper-function
    doc("PROPER", "=PROPER(A2)", Exact(t("This Is A Title")), cells=[
      ("A2", t("this is a TITLE")),
    ]),
    doc("PROPER", "=PROPER(A3)", Exact(t("2-Way Street")), cells=[
      ("A3", t("2-way street")),
    ]),
    doc("PROPER", "=PROPER(A4)", Exact(t("76Budget")), cells=[
      ("A4", t("76BudGet")),
    ]),
    // REPLACE: https://support.microsoft.com/en-us/excel/functions/replace-function
    doc("REPLACE", "=REPLACE(A2,6,5,\"*\")", Exact(t("abcde*k")), cells=[
      ("A2", t("abcdefghijk")),
    ]),
    doc("REPLACE", "=REPLACE(A3,3,2,\"10\")", Exact(t("2010")), cells=[
      ("A3", n(2009)),
    ]),
    doc("REPLACE", "=REPLACE(A4,1,3,\"@\")", Exact(t("@456")), cells=[
      ("A4", n(123456)),
    ]),
    // REPT: https://support.microsoft.com/en-us/excel/functions/rept-function
    doc("REPT", "=REPT(\"*-\", 3)", Exact(t("*-*-*-"))),
    doc("REPT", "=REPT(\"-\",10)", Exact(t("----------"))),
    // RIGHT: https://support.microsoft.com/en-us/excel/functions/right-function
    doc("RIGHT", "=RIGHT(A2,5)", Exact(t("Price")), cells=[
      ("A2", t("Sale Price")),
    ]),
    doc("RIGHT", "=RIGHT(A3)", Exact(t("r")), cells=[("A3", t("Stock Number"))]),
    // SEARCH: https://support.microsoft.com/en-us/excel/functions/search-function
    doc("SEARCH", "=SEARCH(\"e\",A2,6)", Exact(n(7)), cells=statements),
    doc("SEARCH", "=SEARCH(A4,A3)", Exact(n(8)), cells=statements),
    doc(
      "SEARCH",
      "=REPLACE(A3,SEARCH(A4,A3),6,\"Amount\")",
      Exact(t("Profit Amount")),
      cells=statements,
    ),
    doc(
      "SEARCH",
      "=MID(A3,SEARCH(\" \",A3)+1,4)",
      Exact(t("Marg")),
      cells=statements,
    ),
    doc("SEARCH", "=SEARCH(\"\"\"\",A5)", Exact(n(5)), cells=statements),
    doc(
      "SEARCH",
      "=MID(A5,SEARCH(\"\"\"\",A5)+1,SEARCH(\"\"\"\",A5,SEARCH(\"\"\"\",A5)+1)-SEARCH(\"\"\"\",A5)-1)",
      Exact(t("boss")),
      cells=statements,
    ),
    // SUBSTITUTE: https://support.microsoft.com/en-us/excel/functions/substitute-function
    doc(
      "SUBSTITUTE",
      "=SUBSTITUTE(A2, \"Sales\", \"Cost\")",
      Exact(t("Cost Data")),
      cells=[("A2", t("Sales Data")), ("B2", t("<"))],
    ),
    doc(
      "SUBSTITUTE",
      "=SUBSTITUTE(A3, \"1\", \"2\", 1)",
      Exact(t("Quarter 2, 2008")),
      cells=[("A3", t("Quarter 1, 2008")), ("B3", t("<"))],
    ),
    doc(
      "SUBSTITUTE",
      "=SUBSTITUTE(A4, \"1\", \"2\", 3)",
      Exact(t("Quarter 1, 2012")),
      cells=[("A4", t("Quarter 1, 2011")), ("B4", t("<"))],
    ),
    // T: https://support.microsoft.com/en-us/excel/functions/t-function
    doc("T", "=T(A2)", Exact(t("Rainfall")), cells=[("A2", t("Rainfall"))]),
    doc("T", "=T(A3)", Exact(t("")), cells=[("A3", n(19))]),
    doc("T", "=T(A4)", Exact(t("")), cells=[("A4", b(true))]),
    // TEXT: https://support.microsoft.com/en-us/excel/functions/text-function
    // 文書の「like …」で見せた値
    doc("TEXT", "=TEXT(0.285,\"0.0%\")", Exact(t("28.5%"))),
    // FIXME: 文書の分数の 2 つ（TEXT(4.34,"# ?/?") が "4 1/3"、TRIM(TEXT(0.34,"# ?/?")) が "1/3"）は、
    // core の表示の形式が分数の書式を読まない（NumFmt::parse が Unsupported）ので #VALUE! になる。表に入れていない
    doc("TEXT", "=TEXT(12200000,\"0.00E+00\")", Exact(t("1.22E+07"))),
    doc(
      "TEXT",
      "=TEXT(1234567898,\"[<=9999999]###-####;(###) ###-####\")",
      Exact(t("(123) 456-7898")),
    ),
    doc("TEXT", "=TEXT(1234,\"0000000\")", Exact(t("0001234"))),
    // TEXTAFTER: https://support.microsoft.com/en-us/excel/functions/textafter-function
    doc(
      "TEXTAFTER",
      "=TEXTAFTER(A2,\"Red\")",
      Exact(t(" Riding Hood's red hood")),
      cells=hood,
    ),
    doc("TEXTAFTER", "=TEXTAFTER(A2,\"basket\")", Exact(err(NA)), cells=hood),
    doc("TEXTAFTER", "=TEXTAFTER(A3,\"red\",2)", Exact(t(" hood")), cells=hood),
    doc(
      "TEXTAFTER",
      "=TEXTAFTER(A3,\"red\",-2)",
      Exact(t(" Riding Hood's red hood")),
      cells=hood,
    ),
    doc(
      "TEXTAFTER",
      "=TEXTAFTER(A3,\"Red\",,FALSE)",
      Exact(err(NA)),
      cells=hood,
    ),
    doc("TEXTAFTER", "=TEXTAFTER(A2,\"red\",3)", Exact(err(NA)), cells=hood),
    doc(
      "TEXTAFTER",
      "=TEXTAFTER(A2,\" \",,,1)",
      Exact(t("Aurelius")),
      cells=names,
    ),
    doc("TEXTAFTER", "=TEXTAFTER(A3,\" \",,,0)", Exact(err(NA)), cells=names),
    doc("TEXTAFTER", "=TEXTAFTER(A3,\" \",,,1)", Exact(t("")), cells=names),
    doc(
      "TEXTAFTER",
      "=IF(TEXTAFTER(A3,\" \",,,1)=\"\",A3)",
      Exact(t("Socrates")),
      cells=names,
    ),
    doc("TEXTAFTER", "=TEXTAFTER(A4,\" \",,,1)", Exact(t("Kant")), cells=names),
    // TEXTAFTER の Remarks の例
    doc(
      "TEXTAFTER",
      "=TEXTAFTER(\"Red riding hood's, red hood\", \"hood\")",
      Exact(t("'s, red hood")),
    ),
    doc(
      "TEXTAFTER",
      "=TEXTAFTER(\"Red riding hood's, red hood\", \"\")",
      Exact(t("Red riding hood's, red hood")),
    ),
    doc(
      "TEXTAFTER",
      "=TEXTAFTER(\"Red riding hood's, red hood\", \"\", -1)",
      Exact(t("")),
    ),
    // TEXTBEFORE: https://support.microsoft.com/en-us/excel/functions/textbefore-function
    doc(
      "TEXTBEFORE",
      "=TEXTBEFORE(A3,\"Red\")",
      Exact(err(NA)),
      cells=hood_before,
    ),
    doc(
      "TEXTBEFORE",
      "=TEXTBEFORE(A3,\"red\",2)",
      Exact(t("Little red Riding Hood's ")),
      cells=hood_before,
    ),
    doc(
      "TEXTBEFORE",
      "=TEXTBEFORE(A3,\"red\",-2)",
      Exact(t("Little ")),
      cells=hood_before,
    ),
    doc(
      "TEXTBEFORE",
      "=TEXTBEFORE(A3,\"Red\",,FALSE)",
      Exact(err(NA)),
      cells=hood_before,
    ),
    doc(
      "TEXTBEFORE",
      "=TEXTBEFORE(A3,\"red\",3)",
      Exact(err(NA)),
      cells=hood_before,
    ),
    doc(
      "TEXTBEFORE",
      "=TEXTBEFORE(A2,\" \",,,1)",
      Exact(t("Marcus")),
      cells=names,
    ),
    doc("TEXTBEFORE", "=TEXTBEFORE(A3,\" \",,,0)", Exact(err(NA)), cells=names),
    doc(
      "TEXTBEFORE",
      "=TEXTBEFORE(A3,\" \",,,1)",
      Exact(t("Socrates")),
      cells=names,
    ),
    doc(
      "TEXTBEFORE",
      "=TEXTBEFORE(A4,\" \",,,1)",
      Exact(t("Immanuel")),
      cells=names,
    ),
    // TEXTBEFORE の Remarks の例
    doc(
      "TEXTBEFORE",
      "=TEXTBEFORE(\"Red riding hood's, red hood\", \"hood\")",
      Exact(t("Red riding ")),
    ),
    doc(
      "TEXTBEFORE",
      "=TEXTBEFORE(\"Red riding hood's, red hood\", \"\")",
      Exact(t("")),
    ),
    doc(
      "TEXTBEFORE",
      "=TEXTBEFORE(\"Red riding hood's, red hood\", \"\", -1)",
      Exact(t("Red riding hood's, red hood")),
    ),
    // TEXTJOIN: https://support.microsoft.com/en-us/excel/functions/textjoin-function
    doc(
      "TEXTJOIN",
      "=TEXTJOIN(\", \", TRUE, A2:A8)",
      Exact(
        t(
          "US Dollar, Australian Dollar, Chinese Yuan, Hong Kong Dollar, Israeli Shekel, South Korean Won, Russian Ruble",
        ),
      ),
      cells=currency,
    ),
    doc(
      "TEXTJOIN",
      "=TEXTJOIN(\", \", TRUE, A2:B8)",
      Exact(t("a1, b1, a2, b2, a4, b4, a5, b5, a6, b6, a7, b7")),
      cells=ab_ab,
    ),
    doc(
      "TEXTJOIN",
      "=TEXTJOIN(A8:D8, TRUE, A2:D7)",
      Exact(
        t(
          "Tulsa,OK,74133,US;Seattle,WA,98109,US;Iselin,NJ,08830,US;Fort Lauderdale,FL,33309,US;Tempe,AZ,85285,US;end",
        ),
      ),
      cells=cities,
    ),
    // TRIM: https://support.microsoft.com/en-us/excel/functions/trim-function
    doc(
      "TRIM",
      "=TRIM(\" First Quarter Earnings \")",
      Exact(t("First Quarter Earnings")),
    ),
    // UNICHAR: https://support.microsoft.com/en-us/excel/functions/unichar-function
    doc("UNICHAR", "=UNICHAR(66)", Exact(t("B"))),
    doc("UNICHAR", "=UNICHAR(32)", Exact(t(" "))),
    doc("UNICHAR", "=UNICHAR(0)", Exact(err(Value))),
    // UNICODE: https://support.microsoft.com/en-us/excel/functions/unicode-function
    doc("UNICODE", "=UNICODE(\" \")", Exact(n(32))),
    doc("UNICODE", "=UNICODE(\"B\")", Exact(n(66))),
    // UPPER: https://support.microsoft.com/en-us/excel/functions/upper-function
    doc("UPPER", "=UPPER(A2)", Exact(t("TOTAL")), cells=[("A2", t("total"))]),
    doc("UPPER", "=UPPER(A3)", Exact(t("YIELD")), cells=[("A3", t("Yield"))]),
    // VALUE: https://support.microsoft.com/en-us/excel/functions/value-function
    doc("VALUE", "=VALUE(\"16:48:00\")-VALUE(\"12:00:00\")", Rounded(0.2, 1)),
    // VALUETOTEXT: https://support.microsoft.com/en-us/excel/functions/valuetotext-function
    doc("VALUETOTEXT", "=VALUETOTEXT(A2, 0)", Exact(t("TRUE")), cells=v2t),
    doc("VALUETOTEXT", "=VALUETOTEXT(A2, 1)", Exact(t("TRUE")), cells=v2t),
    doc("VALUETOTEXT", "=VALUETOTEXT(A3, 0)", Exact(t("1234.01234")), cells=v2t),
    doc("VALUETOTEXT", "=VALUETOTEXT(A3, 1)", Exact(t("1234.01234")), cells=v2t),
    doc("VALUETOTEXT", "=VALUETOTEXT(A4, 0)", Exact(t("Hello")), cells=v2t),
    doc("VALUETOTEXT", "=VALUETOTEXT(A4, 1)", Exact(t("\"Hello\"")), cells=v2t),
    doc("VALUETOTEXT", "=VALUETOTEXT(A6, 0)", Exact(t("Seattle")), cells=v2t),
    doc(
      "VALUETOTEXT",
      "=VALUETOTEXT(A6, 1)",
      Exact(t("\"Seattle\"")),
      cells=v2t,
    ),
    doc("VALUETOTEXT", "=VALUETOTEXT(A7, 0)", Exact(t("1234")), cells=v2t),
    doc("VALUETOTEXT", "=VALUETOTEXT(A7, 1)", Exact(t("1234")), cells=v2t),
  ])
}
