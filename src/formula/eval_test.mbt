///|
test "文字列と数値の変換" {
  check_table(
    [
      // 根拠: 演算子の文書の例 ="1"+"2" は 3、=1+"$4.00" は 5、=SQRT("8+1") は #VALUE!
      ("\"1\"+\"2\"", n(3.0)),
      ("1+\"$4.00\"", n(5.0)),
      ("\"1,000\"+0", n(1000.0)),
      ("\"50%\"+0", n(0.5)),
      ("\" 1 \"+0", n(1.0)),
      ("\"-1.5e2\"+0", n(-150.0)),
      ("\"abc\"+0", err(Value)),
      ("\"1,\"+0", n(1.0)),
      ("\",1\"+0", err(Value)),
      ("TRUE+1", n(2.0)),
      // 根拠: 演算子の文書の例 ="6/1/2001"-"5/1/2001" は 31
      ("\"6/1/2001\"-\"5/1/2001\"", n(31.0)),
      ("\"2026/1/5\"+0", n(46027.0)),
      ("\"12:00\"+0", n(0.5)),
      ("1&2", t("12")),
      ("1.5&\"\"", t("1.5")),
      ("1/3&\"\"", t("0.333333333333333")),
      ("-0.25&\"\"", t("-0.25")),
      ("123456789012&\"\"", t("123456789012")),
      ("0.001&\"\"", t("0.001")),
      ("(0.1+0.2)&\"\"", t("0.3")),
      // 根拠: 演算子の文書の例 ="A"&TRUE は ATRUE
      ("\"A\"&TRUE", t("ATRUE")),
      ("1E+20&\"\"", t("1E+20")),
    ],
    env_of([]),
  )
}

///|
test "空のセルの値" {
  let env = env_of([])
  check_table(
    [("A1+1", n(1.0)), ("A1&\"x\"", t("x")), ("A1", n(0.0)), ("-A1", n(0.0))],
    env,
  )
  // 評価の途中では参照のまま持つ
  assert_eq(
    @formula.evaluate(@formula.parse("A1"), env),
    Ref("Sheet1", @core.Range::parse("A1").unwrap()),
  )
}

///|
test "比べる" {
  check_table(
    [
      // 型の順は 数値 < 文字列 < 真偽値（MATCH の文書の昇順の例）
      ("1<\"a\"", b(true)),
      ("\"z\"<TRUE", b(true)),
      ("1<TRUE", b(true)),
      ("FALSE<TRUE", b(true)),
      ("\"1\"=1", b(false)),
      ("\"a\"=\"A\"", b(true)),
      ("\"a\"<\"B\"", b(true)),
      // 長さでなく辞書順で比べる
      ("\"b\"<\"aa\"", b(false)),
      ("\"abc\"<\"b\"", b(true)),
      ("\"ab\"<\"abc\"", b(true)),
      ("A1=0", b(true)),
      ("A1=\"\"", b(true)),
      ("A1=FALSE", b(true)),
      ("A1<1", b(true)),
      ("A1=A2", b(true)),
      // Excel は 15 桁で比べる
      ("0.1+0.2=0.3", b(true)),
      ("0.1+0.2-0.3", n(0.0)),
      ("2<>3", b(true)),
      ("3>=3", b(true)),
    ],
    env_of([]),
  )
}

///|
test "エラーの伝わり方" {
  check_table(
    [
      ("#DIV/0!+#N/A", err(Div0)),
      ("#N/A+#DIV/0!", err(NA)),
      ("1/0", err(Div0)),
      ("A1/A2", err(Div0)),
      ("0^0", err(Num)),
      ("FOO(1)", err(Name)),
      ("未定義の名前", err(Name)),
      ("NoSheet!A1", err(Ref)),
      ("SUM(NoSheet!A1:B2)", err(Ref)),
      ("#REF!", err(Ref)),
      ("\"a\"&#N/A", err(NA)),
      ("-\"x\"", err(Value)),
    ],
    env_of([]),
  )
}

///|
test "% と単項の演算子" {
  check_table(
    [
      ("50%", n(0.5)),
      ("-2^2", n(4.0)),
      ("2^3^2", n(64.0)),
      ("--\"1\"", n(1.0)),
      ("+\"x\"", t("x")),
      ("200%%", n(0.02)),
    ],
    env_of([]),
  )
}

///|
test "範囲を単一の値として使うと暗黙の交差になる" {
  let cells = [
    ("A1", n(10.0)),
    ("A2", n(20.0)),
    ("A3", n(30.0)),
    ("B1", n(1.0)),
    ("C1", n(3.0)),
  ]
  let cases = [
    ("B2", "A1:A3", n(20.0)),
    ("B5", "A1:A3", err(Value)),
    ("B2", "A1:C1", n(1.0)),
    ("B2", "A1:A3*2", n(40.0)),
    ("B3", "A:A", n(30.0)),
    ("D1", "A1:C3", err(Value)),
  ]
  for c in cases {
    let (at, f, want) = c
    assert_eq(ev(f, env_of(cells, at~)), want, msg=f + " @" + at)
  }
}

///|
test "配列の演算は要素ごと" {
  let env = env_of([("A1", n(1.0)), ("A2", n(2.0)), ("A3", n(3.0))])
  let cases : Array[(String, Bool, @formula.Val)] = [
    ("{1,2}+{10,20}", false, Arr([[n(11.0), n(22.0)]])),
    ("{1,2;3,4}*2", false, Arr([[n(2.0), n(4.0)], [n(6.0), n(8.0)]])),
    ("{1,2,3}+{1,2}", false, Arr([[n(2.0), n(4.0), err(NA)]])),
    ("{1;2}+{10,20}", false, Arr([[n(11.0), n(21.0)], [n(12.0), n(22.0)]])),
    ("A1:A3*2", true, Arr([[n(2.0)], [n(4.0)], [n(6.0)]])),
    ("A1:A3>1", true, Arr([[b(false)], [b(true)], [b(true)]])),
    ("-{1,\"a\"}", false, Arr([[n(-1.0), err(Value)]])),
    // シートの大きさ（100 行）の外へ出る明示の範囲も、形を保って空として読む
    ("A99:A101*2", true, Arr([[n(0.0)], [n(0.0)], [n(0.0)]])),
  ]
  for c in cases {
    let (f, array, want) = c
    assert_eq(@formula.evaluate(@formula.parse(f), env, array~), want, msg=f)
  }
  // 配列数式でない式のセルの値は左上
  assert_eq(ev("{5,6}", env), n(5.0))
}

///|
test "列全体の参照はシートの大きさの外を読まない" {
  let base = env_of([("A1", n(1.0)), ("A100", n(2.0))])
  let env = {
    ..base,
    get_cell: (s, c) => {
      if c.row >= 100 || c.col >= 30 {
        abort("シートの外を読んだ: \{c.to_a1()}")
      }
      (base.get_cell)(s, c)
    },
  }
  check_table(
    [
      ("SUM(A:A)", n(3.0)),
      ("COUNTA(1:1)", n(1.0)),
      ("ROWS(A:A)", n(1048576.0)),
      ("COLUMNS(1:1)", n(16384.0)),
    ],
    env,
  )
}

///|
test "定義された名前" {
  let env = env_of([("A1", n(1.0)), ("A2", n(2.0))], names=[
    ("範囲", "Sheet1!$A$1:$A$2"),
    ("税率", "0.1"),
    ("自分", "自分+1"),
  ])
  check_table(
    [
      ("SUM(範囲)", n(3.0)),
      ("税率*10", n(1.0)),
      ("ない", err(Name)),
      ("自分", err(Name)),
    ],
    env,
  )
}

///|
test "範囲の演算子は両側を囲む" {
  let env = env_of([("A1", n(1.0)), ("B2", n(2.0)), ("C3", n(4.0))])
  check_table(
    [
      ("SUM(A1:OFFSET(A1,2,2))", n(7.0)),
      ("SUM(B2:A1)", n(3.0)),
      // 右側の参照が左側より上で左にあっても、両方を囲む（A1:C3）
      ("SUM(C3:OFFSET(A1,0,0))", n(7.0)),
      ("SUM(A1:Sheet2!B2)", err(Value)),
    ],
    env,
  )
}

///|
/// 根拠: 演算子の文書の例 =SUM(B7:D7 C6:C8) は C7 の値。重ならなければ #NULL!（FIXME は eval.mbt の intersect）。
test "空白の交差は両側の重なりを参照として返す" {
  let env = env_of(
    [
      ("A1", n(1.0)),
      ("B1", n(2.0)),
      ("A2", n(10.0)),
      ("B2", n(20.0)),
      ("C2", n(40.0)),
      ("B3", n(200.0)),
      ("C7", n(5.0)),
      ("C3", n(400.0)),
      ("D4", n(1000.0)),
      ("Sheet2!A1", n(9.0)),
    ],
    names=[("範囲", "Sheet1!$A$1:$C$3")],
  )
  check_table(
    [
      ("SUM(B7:D7 C6:C8)", n(5.0)),
      ("SUM(A1:C3 B:B)", n(222.0)),
      ("SUM(A1:B2 B2:C3)", n(20.0)),
      ("A1:B2 C1:C2", err(Null)),
      ("SUM(B2:A1 A1)", n(1.0)),
      ("SUM(A1:C3 B:B 2:2)", n(20.0)),
      ("-A1:C3 B2", n(-20.0)),
      ("ROWS(A1:C3 B2:B3)", n(2.0)),
      ("ISREF(A1 A1)", b(true)),
      // 評価で決まる参照と名前も交差に使える
      ("SUM(OFFSET(A1,0,0,3,3) B:B)", n(222.0)),
      ("SUM(INDEX(A1:C3,0,2) 2:2)", n(20.0)),
      ("SUM(範囲 A2)", n(10.0)),
      // 和は範囲ごとの重なりを集める
      ("SUM((A1:B2,C3:D4) B:C)", n(422.0)),
      ("AREAS((A1:B2,C3:D4) B:C)", n(2.0)),
      ("AREAS((A1:B2,C3:D4) A:A)", n(1.0)),
      ("(A1,C3) B:B", err(Null)),
      // 参照でない項、エラー値、シートの違う参照
      ("(1) A1", err(Value)),
      ("1 A1", err(Value)),
      ("(1/0) A1", err(Div0)),
      ("A1 (1/0)", err(Div0)),
      ("#REF! B:B", err(Ref)),
      ("NoSheet!A1 A1", err(Ref)),
      ("Sheet2!A1:B2 A1", err(Value)),
      ("Sheet1:Sheet2!A1 A1", err(Value)),
      ("SUM(Sheet2!A1:C3 Sheet2!A:A)", n(9.0)),
    ],
    env,
  )
  // 重なりの範囲をセルの値として使うと、暗黙の交差になる
  check_table([("A1:C3 A:A", n(10.0))], env_of([("A2", n(10.0))], at="B2"))
}

///|
test "こぼれた範囲の参照 A1# は、持ち主の今の範囲を参照として返す" {
  let env = env_of(
    [
      ("A1", n(1.0)),
      ("A2", n(2.0)),
      ("A3", n(3.0)),
      ("C1", n(5.0)),
      ("Sheet2!B2", n(10.0)),
      ("Sheet2!C2", n(20.0)),
    ],
    spills=[("A1", "A1:A3"), ("C1", "C1"), ("Sheet2!B2", "B2:C2")],
  )
  let cases : Array[(String, @core.Value)] = [
    ("SUM(A1#)", n(6.0)),
    ("ROWS(A1#)", n(3.0)),
    ("INDEX(A1#,2)", n(2.0)),
    ("SUM(_xlfn.ANCHORARRAY(A1))", n(6.0)),
    ("SUM($A$1#)", n(6.0)),
    // 結果が 1 つの値のこぼれる式は、持ち主だけ
    ("ROWS(C1#)", n(1.0)),
    ("SUM(Sheet2!B2#)", n(30.0)),
    ("COLUMNS(Sheet2!$B$2#)", n(2.0)),
    // こぼれる式でないセル（spills に無いセル。塞がれた持ち主も None で来る）
    ("A2#", Error(Ref)),
    ("SUM(A2#)", Error(Ref)),
    ("ANCHORARRAY(A1:A2)", Error(Value)),
  ]
  for c in cases {
    assert_eq(ev(c.0, env), c.1, msg=c.0)
  }
}

///|
test "LET は名前に値を束縛して最後の式を評価し、定義された名前より優先する" {
  let env = env_of([("A1", n(1.0)), ("A2", n(2.0)), ("A3", n(3.0))], names=[
    ("x", "100"),
    ("uses_x", "x+1"),
  ])
  let cases : Array[(String, @core.Value)] = [
    // 根拠: LET の文書の例
    ("LET(x,5,SUM(x,1))", n(6.0)),
    ("LET(x,2,y,x*3,x+y)", n(8.0)),
    ("LET(X,2,x*10)", n(20.0)),
    ("_xlfn.LET(_xlpm.x,1,_xlpm.x+1)", n(2.0)),
    // 範囲は参照のまま束縛する
    ("LET(rng,A1:A3,ROWS(rng)*10+SUM(rng))", n(36.0)),
    // 内側の LET が外側の名前を隠す
    ("LET(a,1,LET(a,2,a)+a)", n(3.0)),
    // 値の式からは、その組の名前でなく定義された名前が見える
    ("LET(x,x+1,x)", n(101.0)),
    // LET の外と、定義された名前の中からは見えない
    ("LET(a,1,a)+x", n(101.0)),
    ("LET(x,1,uses_x)", n(101.0)),
    ("LET(a,1,b)", Error(Name)),
    // 決まりに合わない LET
    ("LET(a,1)", Error(Value)),
    ("LET(a,1,b,2)", Error(Value)),
    ("LET(A1,1,A1)", Error(Value)),
    ("LET(c,1,c)", Error(Value)),
    ("LET(1,1,2)", Error(Value)),
    // 値のエラーはそのまま束縛する
    ("LET(a,1/0,IFERROR(a,7))", n(7.0)),
  ]
  for c in cases {
    assert_eq(ev(c.0, env), c.1, msg=c.0)
  }
}

///|
test "LET の文書の例 2: FILTER の結果を名前に束縛する" {
  let rows : Array[(String, String, String, Double)] = [
    ("Amy", "East", "Apple", 1.33),
    ("Fred", "South", "Banana", 0.09),
    ("Amy", "West", "Mango", 1.85),
    ("Fred", "North", "", 0.82),
    ("Fred", "West", "Banana", 1.25),
    ("Amy", "East", "Apple", 0.72),
    ("Fred", "North", "Mango", 0.54),
  ]
  let cells : Array[(String, @core.Value)] = []
  for i, row in rows {
    let r = (i + 2).to_string()
    cells.push(("A" + r, t(row.0)))
    cells.push(("B" + r, t(row.1)))
    if row.2 != "" {
      cells.push(("C" + r, t(row.2)))
    }
    cells.push(("D" + r, n(row.3)))
  }
  let env = env_of(cells)
  let got = @formula.evaluate(
    @formula.parse(
      // 文書の式の最後は IF(ISBLANK(filteredRange),"-",filteredRange)。IS の関数が配列を要素ごとに見ないので
      // （is_fn の FIXME）、束縛した値をそのまま返す形で確かめる
      "LET(filterCriteria,\"Fred\", filteredRange, FILTER(A2:D8,A2:A8=filterCriteria), filteredRange)",
    ),
    env,
    array=true,
  )
  assert_eq(
    got,
    Arr([
      [t("Fred"), t("South"), t("Banana"), n(0.09)],
      [t("Fred"), t("North"), Empty, n(0.82)],
      [t("Fred"), t("West"), t("Banana"), n(1.25)],
      [t("Fred"), t("North"), t("Mango"), n(0.54)],
    ]),
  )
}

///|
/// 数の演算子は空の文字を 0 として計算する（Google スプレッドシートと同じ。Excel は #VALUE!）。
/// 空でない文字、関数の引数、比べる演算子は Excel の決まりのまま。
test "数の演算子は空の文字を 0 にする" {
  check_table(
    [
      ("\"\"+1", n(1.0)),
      ("1-\"\"", n(1.0)),
      ("\"\"*2", n(0.0)),
      ("2^\"\"", n(1.0)),
      ("1/\"\"", err(Div0)),
      ("-\"\"", n(0.0)),
      ("\"\"%", n(0.0)),
      // セルの式が返した空の文字（A1）も同じ
      ("A1+1", n(1.0)),
      ("A1*A2", n(0.0)),
      // 空でない文字は今どおり
      ("\"abc\"+1", err(Value)),
      ("\" \"+1", err(Value)),
      // & と比べる演算子は変えない
      ("\"\"&1", t("1")),
      ("\"\"=0", b(false)),
      ("A1=\"\"", b(true)),
      // 関数の引数は変えない
      ("SQRT(\"\")", err(Value)),
    ],
    env_of([("A1", Text("")), ("A2", n(3.0))]),
  )
}
