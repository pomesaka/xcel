///|
test "TEXTSPLIT は列と行の区切りで切り、短い行を pad_with で埋める" {
  // 根拠: TEXTSPLIT の文書の例。結果の値は文書に無く（画像）、データと説明から出した
  let s = "Do. Or do not. There is no try. -Anonymous"
  let env = env_of([("A2", t(s))])
  let na = e(NA)
  let row = (ss : Array[String]) => ss.map(x => t(x))
  let cases : Array[(String, Array[Array[@core.Value]])] = [
    (
      "TEXTSPLIT(\"Dakota Lennon Sanchez\",\" \")",
      [row(["Dakota", "Lennon", "Sanchez"])],
    ),
    (
      "TEXTSPLIT(\"To be or not to be\",\" \")",
      [row(["To", "be", "or", "not", "to", "be"])],
    ),
    // 数に見える切れ端も文字のまま
    (
      "TEXTSPLIT(\"1,2,3;4,5,6\",\",\",\";\")",
      [row(["1", "2", "3"]), row(["4", "5", "6"])],
    ),
    (
      "TEXTSPLIT(A2,\".\")",
      [row(["Do", " Or do not", " There is no try", " -Anonymous"])],
    ),
    (
      "TEXTSPLIT(A2,{\".\",\"-\"})",
      [row(["Do", " Or do not", " There is no try", " ", "Anonymous"])],
    ),
    (
      "TEXTSPLIT(A2,,\".\")",
      [
        row(["Do"]),
        row([" Or do not"]),
        row([" There is no try"]),
        row([" -Anonymous"]),
      ],
    ),
    (
      "TEXTSPLIT(A2,,{\".\",\"-\"},TRUE)",
      [
        row(["Do"]),
        row([" Or do not"]),
        row([" There is no try"]),
        row([" "]),
        row(["Anonymous"]),
      ],
    ),
    (
      "TEXTSPLIT(A2,\" \",\".\",TRUE)",
      [
        [t("Do"), na, na, na],
        [t("Or"), t("do"), t("not"), na],
        row(["There", "is", "no", "try"]),
        [t("-Anonymous"), na, na, na],
      ],
    ),
    (
      "TEXTSPLIT(A2,\" \",\".\",TRUE,,\"\")",
      [
        row(["Do", "", "", ""]),
        row(["Or", "do", "not", ""]),
        row(["There", "is", "no", "try"]),
        row(["-Anonymous", "", "", ""]),
      ],
    ),
    ("TEXTSPLIT(\"a,,b\",\",\")", [row(["a", "", "b"])]),
    ("TEXTSPLIT(\"a,,b\",\",\",,TRUE)", [row(["a", "b"])]),
    ("TEXTSPLIT(\"aXbxc\",\"x\")", [row(["aXb", "c"])]),
    ("TEXTSPLIT(\"aXbxc\",\"x\",,,1)", [row(["a", "b", "c"])]),
    // 同じ位置に当たる区切りは長いほう
    ("TEXTSPLIT(\"a--b-c\",{\"-\",\"--\"})", [row(["a", "b", "c"])]),
    ("TEXTSPLIT(\"abc\",\",\")", [row(["abc"])]),
    ("TEXTSPLIT(\"abc\",\"\")", [[e(Value)]]),
    ("TEXTSPLIT(\",,\",\",\",,TRUE)", [[e(Calc)]]),
  ]
  for c in cases {
    assert_eq(ev_rows(c.0, env), c.1, msg=c.0)
  }
}

///|
test "TEXTBEFORE と TEXTAFTER は instance_num 回目の区切りの前と後を返す" {
  let env = env_of([
    ("A2", t("Little Red Riding Hood's red hood")),
    ("A3", t("Little red Riding Hood's red hood")),
  ])
  let hood = "\"Red riding hood's, red hood\""
  // 根拠: TEXTBEFORE と TEXTAFTER の文書の例と注記
  let cases : Array[(String, @core.Value)] = [
    ("TEXTBEFORE(A2,\"Red\")", t("Little ")),
    ("TEXTBEFORE(A3,\"Red\")", e(NA)),
    ("TEXTBEFORE(A3,\"red\",2)", t("Little red Riding Hood's ")),
    ("TEXTBEFORE(A3,\"red\",-2)", t("Little ")),
    ("TEXTBEFORE(A3,\"Red\",,FALSE)", e(NA)),
    ("TEXTBEFORE(A3,\"red\",3)", e(NA)),
    ("TEXTBEFORE(\"Marcus Aurelius\",\" \",,,1)", t("Marcus")),
    ("TEXTBEFORE(\"Socrates\",\" \",,,0)", e(NA)),
    ("TEXTBEFORE(\"Socrates\",\" \",,,1)", t("Socrates")),
    ("TEXTBEFORE(\"Immanuel Kant\",\" \",,,1)", t("Immanuel")),
    ("TEXTBEFORE(\{hood},\"hood\")", t("Red riding ")),
    ("TEXTBEFORE(\{hood},\"\")", t("")),
    ("TEXTBEFORE(\{hood},\"\",-1)", t("Red riding hood's, red hood")),
    ("TEXTAFTER(A2,\"Red\")", t(" Riding Hood's red hood")),
    ("TEXTAFTER(A2,\"basket\")", e(NA)),
    ("TEXTAFTER(A3,\"red\",2)", t(" hood")),
    ("TEXTAFTER(A3,\"red\",-2)", t(" Riding Hood's red hood")),
    ("TEXTAFTER(A3,\"Red\",,FALSE)", e(NA)),
    ("TEXTAFTER(A2,\"red\",3)", e(NA)),
    ("TEXTAFTER(A3,\"RED\",1,1)", t(" Riding Hood's red hood")),
    ("TEXTAFTER(\"Marcus Aurelius\",\" \",,,1)", t("Aurelius")),
    ("TEXTAFTER(\"Socrates\",\" \",,,0)", e(NA)),
    ("TEXTAFTER(\"Socrates\",\" \",,,1)", t("")),
    ("IF(TEXTAFTER(\"Socrates\",\" \",,,1)=\"\",\"Socrates\")", t("Socrates")),
    ("TEXTAFTER(\"Immanuel Kant\",\" \",,,1)", t("Kant")),
    ("TEXTAFTER(\{hood},\"hood\")", t("'s, red hood")),
    ("TEXTAFTER(\{hood},\"\")", t("Red riding hood's, red hood")),
    ("TEXTAFTER(\{hood},\"\",-1)", t("")),
    // 末尾から数えるときの match_end は、文字の始まりを区切りとみなす
    ("TEXTAFTER(\"Socrates\",\" \",-1,,1)", t("Socrates")),
    // instance_num の 0 と、文字の長さを超える数は #VALUE!。長さ以下で区切りの数を超えれば #N/A
    ("TEXTBEFORE(\"abc\",\"b\",0)", e(Value)),
    ("TEXTBEFORE(\"abc\",\"b\",4)", e(Value)),
    ("TEXTBEFORE(\"abc\",\"b\",3)", e(NA)),
    ("TEXTAFTER(\"abc\",\"b\",-4)", e(Value)),
    ("TEXTBEFORE(\"abc\",\"x\",,,,\"なし\")", t("なし")),
    ("TEXTBEFORE(\"a-b_c\",{\"_\",\"-\"},2)", t("a-b")),
    ("TEXTBEFORE(\"\",\"x\")", t("")),
    ("TEXTBEFORE(\"abc\",\"b\",,2)", e(Value)),
  ]
  for c in cases {
    assert_eq(ev(c.0, env), c.1, msg=c.0)
  }
}
