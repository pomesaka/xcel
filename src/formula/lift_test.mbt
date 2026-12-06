///|
/// 持ち上げ（配列の評価で、1 つの値として読む引数に 2 つ以上の値が来たら、関数を要素ごとに呼ぶ）。
/// 根拠: 動的配列の文書の「Lifting」
/// （https://support.microsoft.com/en-us/office/dynamic-array-formulas-and-spilled-array-behavior-205c6b06-03ba-4151-89a1-87a7eb36e531）。
fn lift_env(at~ : String = "Z100") -> @formula.Env {
  env_of(
    [
      ("A1", t("ab")),
      ("A3", t("xyz")),
      ("A4", n(1.0)),
      ("A5", n(2.0)),
      ("A6", n(3.0)),
      ("B4", n(10.0)),
      ("B5", n(20.0)),
      ("B6", n(30.0)),
      ("D1", t("k2")),
      ("D2", t("k9")),
      ("F1", t("k1")),
      ("F2", t("k2")),
      ("G1", n(100.0)),
      ("G2", n(200.0)),
    ],
    at~,
  )
}

///|
test "配列の評価では、1 つの値として読む引数を要素ごとに呼ぶ" {
  let col = (xs : Array[@core.Value]) => @formula.Val::Arr(xs.map(x => [x]))
  let row = (xs : Array[@core.Value]) => @formula.Val::Arr([xs])
  // (式, 期待)
  let cases : Array[(String, @formula.Val)] = [
    // 縦の範囲。空のセルは長さ 0
    ("LEN(A1:A3)", col([n(2.0), n(0.0), n(3.0)])),
    ("ABS({-1,2})", row([n(1.0), n(2.0)])),
    // 入れ子でも持ち上がる
    ("LEN(UPPER(A1:A3))", col([n(2.0), n(0.0), n(3.0)])),
    ("ISBLANK(A1:A3)", col([b(false), b(true), b(false)])),
    // IFERROR と IFNA は、エラーの要素だけを置き換える
    ("IFERROR({1,#DIV/0!,3},\"e\")", row([n(1.0), t("e"), n(3.0)])),
    ("IFNA({#N/A,#DIV/0!},0)", row([n(0.0), err(Div0)])),
    // 1 つのセルの範囲と 1 つの要素の配列は持ち上げない
    ("LEN(A1:A1)", Scalar(n(2.0))),
    ("LEN({\"ab\"})", Scalar(n(2.0))),
    // 範囲を受ける引数は持ち上げない
    ("SUM(A4:A6)", Scalar(n(6.0))),
    ("VLOOKUP(D1:D2,F1:G2,2,FALSE)", col([n(200.0), err(NA)])),
    ("COUNTIF(A4:A6,{1,3})", row([n(1.0), n(1.0)])),
    // 2 つめの引数で合図が来ても、1 つめに加えてやり直す
    ("LEFT({\"ab\";\"cd\"},{1,2})", Arr([[t("a"), t("ab")], [t("c"), t("cd")]])),
    ("LEFT(\"abc\",{1,2})", row([t("a"), t("ab")])),
    // 1 行か 1 列は広げ、合わない所は #N/A（演算子と同じ）
    ("ROUND({1.5;2.5},{0,1})", Arr([[n(2.0), n(1.5)], [n(3.0), n(2.5)]])),
    ("ROUND({1.5,2.5,3.5},{0,1})", row([n(2.0), n(2.5), err(NA)])),
    // 要素のエラー値は、関数がエラーの引数に返す値になる
    ("LEN({\"ab\",#DIV/0!})", row([n(2.0), err(Div0)])),
    ("ISERROR({1,#N/A})", row([b(false), b(true)])),
    ("ROUND({1.2,2.3},1/0)", row([err(Div0), err(Div0)])),
    // 要素ごとの結果が範囲か配列なら、その要素の位置の値を選ぶ
    (
      "CHOOSE({1,2},A4:A6,B4:B6)",
      Arr([[n(1.0), n(10.0)], [n(2.0), n(20.0)], [n(3.0), n(30.0)]]),
    ),
    ("IFS(A4:A6>1,B4:B6,TRUE,\"n\")", col([t("n"), n(20.0), n(30.0)])),
    ("SWITCH(A4:A6,2,B4:B6,\"n\")", col([t("n"), n(20.0), t("n")])),
    // 旧アドインの関数は持ち上げず、暗黙の交差にする（式のセル Z100 は A4:A6 と交わらないので #VALUE!）
    ("ERF(A4:A6)", Scalar(err(Value))),
    ("MROUND({5,7},2)", Scalar(n(6.0))),
    ("IMCOSH({\"0\",\"1\"})", Scalar(t("1"))),
    // 範囲の和は今までどおりエラー
    ("LEN((A1,A3))", Scalar(err(Value))),
    // IF は条件の要素ごとに枝の同じ位置を選ぶ
    ("IF(A4:A6>1,B4:B6,\"n\")", col([t("n"), n(20.0), n(30.0)])),
    ("SUM(IF(A4:A6>1,B4:B6))", Scalar(n(50.0))),
    ("IF({TRUE,FALSE,TRUE},{1,2})", row([n(1.0), b(false), err(NA)])),
    ("IF({1,#N/A},1,2)", row([n(1.0), err(NA)])),
    ("IF({TRUE,FALSE},,1)", row([n(0.0), n(1.0)])),
    ("IF({\"x\",TRUE},1,2)", row([err(Value), n(1.0)])),
    // 配列を受ける引数は持ち上げない（SORT の sort_index と sort_order は複数の鍵）
    (
      "SORT({3,1;1,2;1,0},{1,2})",
      Arr([[n(1.0), n(0.0)], [n(1.0), n(2.0)], [n(3.0), n(1.0)]]),
    ),
    (
      "SORT({3,1;1,2;1,0},{1,2},{1,-1})",
      Arr([[n(1.0), n(2.0)], [n(1.0), n(0.0)], [n(3.0), n(1.0)]]),
    ),
  ]
  for c in cases {
    assert_eq(
      @formula.evaluate(@formula.parse(c.0), lift_env(), array=true),
      c.1,
      msg=c.0,
    )
  }
}

///|
test "配列の評価でなければ、関数の引数の範囲は暗黙の交差にする" {
  // (式のセル, 式, 期待)
  let cases = [
    ("B1", "LEN(A1:A3)", n(2.0)),
    ("B3", "LEN(A1:A3)", n(3.0)),
    ("B5", "LEN(A1:A3)", err(Value)),
    ("B1", "LEN({\"ab\",\"c\"})", n(2.0)),
    ("B5", "IF(A4:A6>1,1,2)", n(1.0)),
  ]
  for c in cases {
    assert_eq(ev(c.1, lift_env(at=c.0)), c.2, msg=c.1 + " @" + c.0)
  }
}

///|
test "持ち上げでは、引数を要素の数だけ評価し直さない" {
  let r = (s : String) => @core.Range::parse(s).unwrap()
  // (式, 値, 知らせる範囲)
  let cases : Array[(String, @formula.Val, Array[(String, @core.Range)])] = [
    (
      "LEN(OFFSET(A1,0,0,3,1))",
      Arr([[n(2.0)], [n(0.0)], [n(3.0)]]),
      [("Sheet1", r("A1:A3"))],
    ),
    (
      "LEN(A1:INDEX(A:A,3))",
      Arr([[n(2.0)], [n(0.0)], [n(3.0)]]),
      [("Sheet1", r("A1:A3"))],
    ),
    // 持ち上げない引数は、要素の数（3）でなく、合図の前に関数が読んだ 1 度と、合図の後の 1 度だけ
    (
      "LEFT(OFFSET(A3,0,0),{1,2,3})",
      Arr([[t("x"), t("xy"), t("xyz")]]),
      [("Sheet1", r("A3")), ("Sheet1", r("A3"))],
    ),
  ]
  for c in cases {
    let got : Array[(String, @core.Range)] = []
    let env = { ..lift_env(), dynamic_ref: (s, x) => got.push((s, x)), }
    assert_eq(
      @formula.evaluate(@formula.parse(c.0), env, array=true),
      c.1,
      msg=c.0,
    )
    assert_eq(got, c.2, msg=c.0)
  }
}
