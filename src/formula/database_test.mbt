///|
/// データベースの関数の例。表と式と値は、support.microsoft.com の DAVERAGE などの文書の例（2026-12-06 に 403 で
/// 読めなかった）を覚えから写し、手で計算して確かめた。
/// FIXME: 文書の例の値を文書で確かめ直す。
test "データベースの関数: 文書の例" {
  let env = env_of(
    [
      // 条件の表 A1:F3
      ..row_of(1, "A", [
        t("Tree"),
        t("Height"),
        t("Age"),
        t("Yield"),
        t("Profit"),
        t("Height"),
      ]),
      ("A2", t("=Apple")),
      ("B2", t(">10")),
      ("F2", t("<16")),
      ("A3", t("=Pear")),
      // データベース A5:E11
      ..row_of(5, "A", [
        t("Tree"),
        t("Height"),
        t("Age"),
        t("Yield"),
        t("Profit"),
      ]),
      ..row_of(6, "A", [t("Apple"), n(18.0), n(20.0), n(14.0), n(105.0)]),
      ..row_of(7, "A", [t("Pear"), n(12.0), n(12.0), n(10.0), n(96.0)]),
      ..row_of(8, "A", [t("Cherry"), n(13.0), n(14.0), n(9.0), n(105.0)]),
      ..row_of(9, "A", [t("Apple"), n(14.0), n(15.0), n(10.0), n(75.0)]),
      ..row_of(10, "A", [t("Pear"), n(9.0), n(8.0), n(8.0), n(77.0)]),
      ..row_of(11, "A", [t("Apple"), n(8.0), n(9.0), n(6.0), n(45.0)]),
    ],
  )
  check_table(
    [
      ("DCOUNT(A5:E11,\"Age\",A1:F2)", n(1.0)),
      ("DCOUNTA(A5:E11,\"Profit\",A1:F2)", n(1.0)),
      ("DMAX(A5:E11,\"Profit\",A1:A3)", n(105.0)),
      ("DMIN(A5:E11,\"Profit\",A1:B2)", n(75.0)),
      ("DSUM(A5:E11,\"Profit\",A1:A2)", n(225.0)),
      ("DSUM(A5:E11,\"Profit\",A1:F2)", n(75.0)),
      ("DPRODUCT(A5:E11,\"Yield\",A1:F2)", n(10.0)),
      ("DAVERAGE(A5:E11,\"Yield\",A1:B2)", n(12.0)),
      ("DAVERAGE(A5:E11,3,A5:E11)", n(13.0)),
      ("ROUND(DSTDEV(A5:E11,\"Yield\",A1:A3),2)", n(2.97)),
      ("ROUND(DSTDEVP(A5:E11,\"Yield\",A1:A3),2)", n(2.65)),
      ("ROUND(DVAR(A5:E11,\"Yield\",A1:A3),10)", n(8.8)),
      ("ROUND(DVARP(A5:E11,\"Yield\",A1:A3),10)", n(7.04)),
      ("DGET(A5:E11,\"Yield\",A1:A3)", err(Num)),
    ],
    env,
  )
}

///|
/// field の指し方、条件の読み方、DGET のエラー。
test "データベースの関数: field と条件" {
  let env = env_of(
    [
      ..row_of(1, "A", [t("Name"), t("Qty"), t("Note")]),
      ..row_of(2, "A", [t("apple"), n(3.0), t("x")]),
      ..row_of(3, "A", [t("Apricot"), n(5.0)]),
      ..row_of(4, "A", [t("banana"), t("n/a"), t("y")]),
      ..row_of(5, "A", [t("Pineapple"), n(7.0), t("z")]),
      // 条件: 演算子の無い文字は前方一致、"=" は一致、数の比較、空の行
      ..row_of(10, "H", [t("name")]),
      ("H11", t("ap")),
      ..row_of(10, "I", [t("Name")]),
      ("I11", t("=apple")),
      ..row_of(10, "J", [t("Qty")]),
      ("J11", t(">=5")),
      ("J12", n(3.0)),
      ..row_of(10, "K", [t("Qty")]),
      ..row_of(10, "L", [t("Nope")]),
      ("L11", t("x")),
      ..row_of(10, "M", [t("Name")]),
      ("M11", t("*apple")),
      ..row_of(10, "N", [t("Name")]),
      ("N11", t("=b*")),
      ..row_of(10, "O", [t("Name")]),
      ("O11", t("zz")),
    ],
  )
  check_table(
    [
      // 前方一致で apple と Apricot（大文字小文字を区別しない）
      ("DSUM(A1:C5,\"Qty\",H10:H11)", n(8.0)),
      ("DSUM(A1:C5,2,I10:I11)", n(3.0)),
      ("DSUM(A1:C5,\"QTY\",J10:J11)", n(12.0)),
      // 行と行は「または」
      ("DSUM(A1:C5,\"Qty\",J10:J12)", n(15.0)),
      // 空の条件の行は全部の行に当たる
      ("DCOUNTA(A1:C5,\"Name\",K10:K11)", n(4.0)),
      ("DCOUNT(A1:C5,\"Qty\",K10:K11)", n(3.0)),
      ("DCOUNTA(A1:C5,\"Note\",K10:K11)", n(3.0)),
      // field を省くと当たった行を数える
      ("DCOUNT(A1:C5,,H10:H11)", n(2.0)),
      ("DCOUNTA(A1:C5,,J10:J12)", n(3.0)),
      ("DSUM(A1:C5,,H10:H11)", err(Value)),
      // ワイルドカード
      ("DCOUNTA(A1:C5,1,M10:M11)", n(2.0)),
      ("DGET(A1:C5,\"Note\",N10:N11)", t("y")),
      // DGET: 1 行だけならその値、無ければ #VALUE!、2 行以上なら #NUM!
      ("DGET(A1:C5,\"Qty\",I10:I11)", n(3.0)),
      ("DGET(A1:C5,\"Qty\",J10:J11)", err(Num)),
      ("DGET(A1:C5,\"Qty\",O10:O11)", err(Value)),
      // field が無い列、範囲の外の番号
      ("DSUM(A1:C5,\"Price\",H10:H11)", err(Value)),
      ("DSUM(A1:C5,0,H10:H11)", err(Value)),
      ("DSUM(A1:C5,4,H10:H11)", err(Value)),
      // 見出しが database に無い条件（計算した条件）は扱えない
      ("DSUM(A1:C5,\"Qty\",L10:L11)", err(Value)),
      // 数の無い集計
      ("DAVERAGE(A1:C5,\"Note\",K10:K11)", err(Div0)),
      ("DMAX(A1:C5,\"Note\",K10:K11)", n(0.0)),
    ],
    env,
  )
}

///|
/// 行 row の、列 first（A〜Z の 1 文字）から右へ値を置いたセル。
fn row_of(
  row : Int32,
  first : String,
  values : Array[@core.Value],
) -> Array[(String, @core.Value)] {
  let c0 = first.get_char(0).unwrap().to_int()
  values.mapi((i, v) => ("\{Int::unsafe_to_char(c0 + i)}\{row}", v))
}
