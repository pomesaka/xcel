///|
test "FIND と SEARCH" {
  check_table(
    [
      ("FIND(\"b\",\"abcb\")", n(2.0)),
      ("FIND(\"b\",\"abcb\",3)", n(4.0)),
      // 根拠: FIND の文書。大文字小文字を区別し、ワイルドカードを使わない
      ("FIND(\"B\",\"abc\")", err(Value)),
      ("FIND(\"?\",\"abc\")", err(Value)),
      // 根拠: FIND の文書。find_text が "" なら start_num の文字に当たる
      ("FIND(\"\",\"abc\",2)", n(2.0)),
      // 根拠: FIND の文書。start_num が 0 以下か長さより大きければ #VALUE!
      ("FIND(\"a\",\"abc\",0)", err(Value)),
      ("FIND(\"a\",\"abc\",4)", err(Value)),
      ("FIND(\"x\",\"abc\")", err(Value)),
      ("FIND(1,12341)", n(1.0)),
      ("FIND(1,12341,2)", n(5.0)),
      ("FIND(\"本\",\"日本\")", n(2.0)),
      ("FIND(\"*\",\"a*b\")", n(2.0)),
      // 根拠: SEARCH の文書。大文字小文字を区別せず、? と * を使え、~ で逃がす
      ("SEARCH(\"B\",\"abcb\")", n(2.0)),
      ("SEARCH(\"b\",\"abcb\",3)", n(4.0)),
      ("SEARCH(\"c?\",\"abcb\")", n(3.0)),
      ("SEARCH(\"c*\",\"abcb\")", n(3.0)),
      ("SEARCH(\"~*\",\"a*b\")", n(2.0)),
      ("SEARCH(\"~?\",\"a?b\")", n(2.0)),
      ("SEARCH(\"x\",\"abc\")", err(Value)),
      ("SEARCH(\"a\",\"abc\",0)", err(Value)),
    ],
    env_of([]),
  )
}

///|
test "SUBSTITUTE" {
  check_table(
    [
      // 根拠: SUBSTITUTE の文書。instance_num を省くと全部、書けばその回目だけ
      ("SUBSTITUTE(\"a-b-c\",\"-\",\"+\")", t("a+b+c")),
      ("SUBSTITUTE(\"a-b-c\",\"-\",\"+\",2)", t("a-b+c")),
      ("SUBSTITUTE(\"a-b-c\",\"-\",\"+\",3)", t("a-b-c")),
      ("SUBSTITUTE(\"aaa\",\"aa\",\"b\")", t("ba")),
      ("SUBSTITUTE(\"abc\",\"\",\"x\")", t("abc")),
      ("SUBSTITUTE(\"ABC\",\"b\",\"x\")", t("ABC")),
      ("SUBSTITUTE(\"abc\",\"b\",\"x\",0)", err(Value)),
      ("SUBSTITUTE(1231,1,9)", t("9239")),
      // 根拠: PROPER の文書の例
      ("PROPER(\"this is a TITLE\")", t("This Is A Title")),
      ("PROPER(\"76BudGet\")", t("76Budget")),
      ("PROPER(\"2-way street\")", t("2-Way Street")),
      ("PROPER(\"o'neil\")", t("O'Neil")),
      // 根拠: REPT の文書。0 回なら ""、32767 文字を超えると #VALUE!
      ("REPT(\"ab\",3)", t("ababab")),
      ("REPT(\"a\",0)", t("")),
      ("REPT(\"a\",2.9)", t("aa")),
      ("REPT(\"a\",-1)", err(Value)),
      ("REPT(\"a\",32768)", err(Value)),
      // 空の文字列は、回数が大きくても回さずに ""
      ("REPT(\"\",1E10)", t("")),
      // 根拠: EXACT の文書。大文字小文字を区別する
      ("EXACT(\"a\",\"A\")", b(false)),
      ("EXACT(\"a\",\"a\")", b(true)),
      ("EXACT(1,\"1\")", b(true)),
    ],
    env_of([]),
  )
}

///|
test "TEXT" {
  check_table(
    [
      ("TEXT(1234.5,\"#,##0.00\")", t("1,234.50")),
      ("TEXT(0.25,\"0%\")", t("25%")),
      ("TEXT(45292,\"yyyy-mm-dd\")", t("2024-01-01")),
      // 数値に読める文字列は数値にしてから形式を当て、読めない文字列はそのまま
      ("TEXT(\"1.5\",\"0.00\")", t("1.50")),
      ("TEXT(\"abc\",\"0\")", t("abc")),
      ("TEXT(A1,\"0.0\")", t("0.0")),
      ("TEXT(TRUE,\"0\")", t("TRUE")),
      // 以下は POI の TextFormatTests.xlsx と FormatChoiceTests.xlsx を Excel で保存した値
      ("TEXT(TRUE,\";;;\"\"hi\"\"\")", t("hi")),
      ("TEXT(FALSE,\";;;-@-\")", t("-FALSE-")),
      ("TEXT(A1,\"\")", t("")),
      ("TEXT(12,\"\")", t("")),
      ("TEXT(1/0,\"0\")", err(Div0)),
      // 以下は pycel の tests/fixtures/text.xlsx を Excel で保存した値
      ("TEXT(-1,\"\")", t("-")),
      ("TEXT(\"Plugh\",\"\")", t("Plugh")),
      ("TEXT(-1,\"[h]:m\")", err(Value)),
      ("TEXT(2958466,\"yy\")", err(Value)),
      ("TEXT(71003160,\"[hh]\")", t("1704075840")),
      ("TEXT(\"23:99\",\"#.#####\")", t("1.02708")),
    ],
    env_of([]),
  )
}
