///|
/// 配列を返す関数の結果を、行の並びで返す。単一の値は 1×1。
fn ev_rows(
  formula : String,
  env : @formula.Env,
) -> Array[Array[@core.Value]] raise {
  match @formula.evaluate(@formula.parse(formula), env) {
    Arr(rows) => rows
    Scalar(v) => [[v]]
    Ref(_, _) | Refs(_, _) | Ref3d(_, _) => fail("参照が返った")
    Lambda(_) => fail("関数の値が返った")
  }
}

///|
fn array_env() -> @formula.Env {
  env_of([
    // A: 名前、B: 点数、C: 組
    ("A1", t("b")),
    ("A2", t("a")),
    ("A3", t("B")),
    ("A4", t("c")),
    ("B1", n(3.0)),
    ("B2", n(1.0)),
    ("B3", n(3.0)),
    ("B4", n(2.0)),
    ("C1", n(1.0)),
    ("C2", n(2.0)),
    ("C3", n(1.0)),
    ("C4", n(2.0)),
    ("D1", n(1.0)),
    ("D3", e(NA)),
  ])
}

///|
fn e(x : @core.ErrorValue) -> @core.Value {
  Error(x)
}

///|
test "SEQUENCE、UNIQUE、FILTER、SORT、SORTBY の結果の並び" {
  let env = array_env()
  let cases : Array[(String, Array[Array[@core.Value]])] = [
    // 根拠: SEQUENCE の文書。行の順に start から step ずつ
    ("SEQUENCE(3)", [[n(1.0)], [n(2.0)], [n(3.0)]]),
    ("SEQUENCE(2,3)", [[n(1.0), n(2.0), n(3.0)], [n(4.0), n(5.0), n(6.0)]]),
    ("SEQUENCE(2,2,10,-5)", [[n(10.0), n(5.0)], [n(0.0), n(-5.0)]]),
    ("SEQUENCE(1)", [[n(1.0)]]),
    ("SEQUENCE(2.9)", [[n(1.0)], [n(2.0)]]),
    ("SEQUENCE(0)", [[e(Calc)]]),
    ("SEQUENCE(-1)", [[e(Value)]]),
    // 根拠: UNIQUE の文書。最初に出た順。exactly_once なら 1 度だけ出た行
    ("UNIQUE(B1:B4)", [[n(3.0)], [n(1.0)], [n(2.0)]]),
    ("UNIQUE(B1:B4,FALSE,TRUE)", [[n(1.0)], [n(2.0)]]),
    ("UNIQUE(B1:C4)", [[n(3.0), n(1.0)], [n(1.0), n(2.0)], [n(2.0), n(2.0)]]),
    // 文字列は大文字小文字を区別しない
    ("UNIQUE(A1:A4)", [[t("b")], [t("a")], [t("c")]]),
    ("UNIQUE({1,2,1},TRUE)", [[n(1.0), n(2.0)]]),
    ("UNIQUE({1,1})", [[n(1.0), n(1.0)]]),
    ("UNIQUE({1,1},TRUE,TRUE)", [[e(Calc)]]),
    // 根拠: FILTER の文書。include が TRUE の行だけ。空なら if_empty、無ければ #CALC!
    ("FILTER(A1:A4,B1:B4>=2)", [[t("b")], [t("B")], [t("c")]]),
    ("FILTER(A1:B4,C1:C4=2)", [[t("a"), n(1.0)], [t("c"), n(2.0)]]),
    ("FILTER(A1:A4,B1:B4>5)", [[e(Calc)]]),
    ("FILTER(A1:A4,B1:B4>5,\"なし\")", [[t("なし")]]),
    // 1 行の include は列を選ぶ
    ("FILTER({1,2,3},{TRUE,FALSE,TRUE})", [[n(1.0), n(3.0)]]),
    // 大きさが合わなければ #VALUE!。include のエラーは伝わる
    ("FILTER(A1:A4,B1:B3>1)", [[e(Value)]]),
    ("FILTER(A1:A3,D1:D3)", [[e(NA)]]),
    // 根拠: SORT の文書。既定は 1 列目の昇順
    ("SORT(B1:B4)", [[n(1.0)], [n(2.0)], [n(3.0)], [n(3.0)]]),
    ("SORT(B1:B4,1,-1)", [[n(3.0)], [n(3.0)], [n(2.0)], [n(1.0)]]),
    // データの並べ替えと同じ比べ方（@formula.sort_compare）を通す。ハイフンは無視し、それだけが違えば後。記号は英字より前
    // FIXME: SORT 関数が同じ比べ方かは、実機で確かめていない
    (
      "SORT({\"co-op\";\"cop\";\"coop\"})",
      [[t("coop")], [t("co-op")], [t("cop")]],
    ),
    ("SORT({\"a\";\"~\"})", [[t("~")], [t("a")]]),
    // 同じ鍵は元の順のまま
    (
      "SORT(A1:B4,2)",
      [[t("a"), n(1.0)], [t("c"), n(2.0)], [t("b"), n(3.0)], [t("B"), n(3.0)]],
    ),
    ("SORT({3,1,2},1,1,TRUE)", [[n(1.0), n(2.0), n(3.0)]]),
    ("SORT(B1:B4,2)", [[e(Value)]]),
    ("SORT(B1:B4,1,0)", [[e(Value)]]),
    // 根拠: SORTBY の文書。鍵を順に比べる
    ("SORTBY(A1:A4,C1:C4,1,B1:B4,-1)", [[t("b")], [t("B")], [t("c")], [t("a")]]),
    ("SORTBY(A1:A4,B1:B4)", [[t("a")], [t("c")], [t("b")], [t("B")]]),
    ("SORTBY(A1:A4,B1:B3)", [[e(Value)]]),
    ("SORTBY({\"x\",\"y\"},{2,1})", [[t("y"), t("x")]]),
    // 配列を返す関数を、ほかの関数の引数にする
    ("SUM(FILTER(B1:B4,C1:C4=1))", [[n(6.0)]]),
    ("ROWS(UNIQUE(B1:B4))", [[n(3.0)]]),
  ]
  for c in cases {
    let got = ev_rows(c.0, env)
    assert_eq(got, c.1, msg=c.0)
  }
}

///|
test "配列を返す関数は、普通の式のセルでは左上の値になる" {
  check_table(
    [("SEQUENCE(3,3,5)", n(5.0)), ("SORT(B1:B4)", n(1.0))],
    array_env(),
  )
}
