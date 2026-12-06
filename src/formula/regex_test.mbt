///|
/// 正規表現の関数の Microsoft の文書の例（2026-12-06 に読んだ）。文書の結果は画像なので、
/// 結果は PCRE2 の意味から出した値（FIXME: 実機で確かめていない）。
test "正規表現の関数: 文書の例" {
  let env = env_of([
    ("A2", t("alfalfa")),
    ("B2", t("(378) 555-4195")),
    ("B3", t("+1(878) 555-8622")),
    ("C2", t("DylanWilliams")),
    ("D2", t("Sonia Rees (378) 555-4195\nAngel Brown (878) 555-8622")),
    ("E2", t("SoniaBrown")),
  ])
  check_table(
    [
      ("REGEXTEST(A2,\"a\")", b(true)),
      ("REGEXTEST(A2,\"[a-z]\")", b(true)),
      ("REGEXTEST(A2,\"[A-Z]\")", b(false)),
      ("REGEXTEST(A2,\"[aeiou]\")", b(true)),
      ("REGEXTEST(A2,\"[0-9]\")", b(false)),
      ("REGEXTEST(B2,\"^\\([0-9]{3}\\) [0-9]{3}-[0-9]{4}$\")", b(true)),
      ("REGEXTEST(B3,\"^\\([0-9]{3}\\) [0-9]{3}-[0-9]{4}$\")", b(false)),
      ("REGEXEXTRACT(C2,\"[A-Z][a-z]+\")", t("Dylan")),
      ("INDEX(REGEXEXTRACT(C2,\"[A-Z][a-z]+\",1),2,1)", t("Williams")),
      ("ROWS(REGEXEXTRACT(C2,\"[A-Z][a-z]+\",1))", n(2.0)),
      (
        "INDEX(REGEXEXTRACT(D2,\"[0-9()]+ [0-9-]+\",1),2,1)",
        t("(878) 555-8622"),
      ),
      (
        "REGEXREPLACE(D2,\"[0-9]+-\",\"***-\")",
        t("Sonia Rees (378) ***-4195\nAngel Brown (878) ***-8622"),
      ),
      (
        "REGEXREPLACE(E2,\"([A-Z][a-z]+)([A-Z][a-z]+)\",\"$2, $1\")",
        t("Brown, Sonia"),
      ),
    ],
    env,
  )
}

///|
/// PCRE2 の構文と、関数の引数の境目。
test "正規表現の関数: 構文と境目" {
  check_table(
    [
      // 大文字小文字
      ("REGEXTEST(\"ABC\",\"abc\")", b(false)),
      ("REGEXTEST(\"ABC\",\"abc\",1)", b(true)),
      ("REGEXTEST(\"ABC\",\"(?i)abc\")", b(true)),
      ("REGEXTEST(\"ABC\",\"[a-c]+\",1)", b(true)),
      ("REGEXTEST(\"a\",\"a\",2)", err(Value)),
      // 読めない式
      ("REGEXTEST(\"a\",\"(a\")", err(Value)),
      ("REGEXTEST(\"a\",\"a)\")", err(Value)),
      ("REGEXTEST(\"a\",\"*a\")", err(Value)),
      ("REGEXTEST(\"a\",\"[z-a]\")", err(Value)),
      ("REGEXTEST(\"a\",\"(a)\\2\")", err(Value)),
      // 組、選択、繰り返し
      ("REGEXEXTRACT(\"aaa\",\"a+?\")", t("a")),
      ("REGEXEXTRACT(\"aaa\",\"a{2}\")", t("aa")),
      ("REGEXEXTRACT(\"a{,2}\",\"a{,2}\")", t("a{,2}")),
      ("REGEXEXTRACT(\"cat dog\",\"dog|cat\")", t("cat")),
      ("REGEXEXTRACT(\"abab\",\"(ab)\\1\")", t("abab")),
      ("REGEXEXTRACT(\"xyzxyz\",\"(?<w>xyz)\\k<w>\")", t("xyzxyz")),
      ("REGEXEXTRACT(\"aaab\",\"a++b\")", t("aaab")),
      ("REGEXTEST(\"aaa\",\"a++a\")", b(false)),
      ("REGEXTEST(\"aaa\",\"(?>a+)a\")", b(false)),
      ("REGEXEXTRACT(\"price: 100\",\"\\d+\")", t("100")),
      ("REGEXEXTRACT(\"foo.bar\",\"\\w+$\")", t("bar")),
      ("REGEXEXTRACT(\"a1 b2\",\"[[:alpha:]]\\d\\b\")", t("a1")),
      // 先読みと後読み
      ("REGEXEXTRACT(\"$30 €40\",\"(?<=\\$)\\d+\")", t("30")),
      ("REGEXEXTRACT(\"100px 200em\",\"\\d+(?=em)\")", t("200")),
      ("REGEXEXTRACT(\"ab ac\",\"a(?!b)\\w\")", t("ac")),
      // . は改行に合わず、(?s) で合う。^ と $ は (?m) で行ごと
      ("REGEXTEST(\"a\nb\",\"a.b\")", b(false)),
      ("REGEXTEST(\"a\nb\",\"(?s)a.b\")", b(true)),
      ("REGEXTEST(\"a\nb\",\"^b\")", b(false)),
      ("REGEXTEST(\"a\nb\",\"(?m)^b\")", b(true)),
      ("REGEXTEST(\"日本語\",\"^.{3}$\")", b(true)),
      ("REGEXTEST(\"a.b\",\"a\\.b\")", b(true)),
      ("REGEXTEST(\"axb\",\"a\\.b\")", b(false)),
      ("REGEXTEST(\"A\",\"\\x41\")", b(true)),
      // 後戻りが増えすぎる式は、手数の上限で止めて #VALUE! にする（サーバーが止まらないための守り）
      ("REGEXTEST(REPT(\"a\",30)&\"!\",\"(a+)+b\")", err(Value)),
      ("REGEXTEST(REPT(\"a\",30000)&\"!\",\"(a|aa)*b\")", err(Value)),
      // 長い文字の繰り返しでも、スタックを溢れさせずに照合する
      ("REGEXTEST(REPT(\"ab\",15000),\"^(ab)*$\")", b(true)),
      ("REGEXTEST(REPT(\"a\",30000),\"^(a|b)*$\")", b(true)),
      // 命令が増えすぎる式は断る
      ("REGEXTEST(\"a\",\"(a{1000}){1000}\")", err(Value)),
      // REGEXEXTRACT の形
      ("REGEXEXTRACT(\"abc\",\"x\")", err(NA)),
      ("REGEXEXTRACT(\"abc\",\"x\",1)", err(NA)),
      ("REGEXEXTRACT(\"abc\",\"b\",3)", err(Value)),
      (
        "COLUMNS(REGEXEXTRACT(\"2024-12-06\",\"(\\d+)-(\\d+)-(\\d+)\",2))",
        n(3.0),
      ),
      (
        "INDEX(REGEXEXTRACT(\"2024-12-06\",\"(\\d+)-(\\d+)-(\\d+)\",2),1,3)",
        t("06"),
      ),
      ("INDEX(REGEXEXTRACT(\"ac\",\"(a)(b)?(c)\",2),1,2)", t("")),
      ("REGEXEXTRACT(\"abc\",\"b\",2)", err(NA)),
      ("ROWS(REGEXEXTRACT(\"abc\",\"x*\",1))", n(4.0)),
      // REGEXREPLACE の回と置き換えの文字
      ("REGEXREPLACE(\"a1b2c3\",\"\\d\",\"#\")", t("a#b#c#")),
      ("REGEXREPLACE(\"a1b2c3\",\"\\d\",\"#\",2)", t("a1b#c3")),
      ("REGEXREPLACE(\"a1b2c3\",\"\\d\",\"#\",-1)", t("a1b2c#")),
      ("REGEXREPLACE(\"a1b2c3\",\"\\d\",\"#\",4)", t("a1b2c3")),
      ("REGEXREPLACE(\"abc\",\"x\",\"#\")", t("abc")),
      ("REGEXREPLACE(\"abc\",\"b*\",\"-\")", t("-a--c-")),
      ("REGEXREPLACE(\"ab\",\"(?<x>a)\",\"${x}${1}$$\")", t("aa$b")),
      ("REGEXREPLACE(\"ab\",\"a\",\"[$0]\")", t("[a]b")),
      ("REGEXREPLACE(\"ab\",\"a\",\"$2\")", err(Value)),
      ("REGEXREPLACE(\"ab\",\"a\",\"$\")", err(Value)),
      ("REGEXREPLACE(\"AbA\",\"a\",\"x\",0,1)", t("xbx")),
    ],
    env_of([]),
  )
}
