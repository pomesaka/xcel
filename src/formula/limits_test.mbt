///|
/// 式を読めれば None、断られれば理由の文言。
fn refusal(formula : String) -> String? {
  try {
    @formula.parse(formula) |> ignore
    None
  } catch {
    @formula.ParseError(message~, ..) => Some(message)
  }
}

///|
/// 文字列の定数だけの式で、長さを len 文字にする。
fn text_of_length(len : Int32) -> String {
  "\"" + "a".repeat(len - 2) + "\""
}

///|
test "Excel の限り（Excel specifications and limits）の数" {
  assert_eq(@formula.max_formula_length, 8192)
  assert_eq(@formula.max_function_nesting, 64)
  assert_eq(@formula.max_arguments, 255)
  assert_eq(@formula.max_expr_depth, 256)
}

///|
test "限りちょうどの式は読め、1 つ超えれば理由を付けて断る" {
  let long = "式が長すぎる（8192 文字まで）"
  let nest = "関数の入れ子が深すぎる（64 段まで）"
  let many = "関数の引数が多すぎる（255 個まで）"
  let deep = "式が深すぎる（入れ子と演算子の並びで 256 段まで）"
  let abs = (k : Int32, inner : String) => {
    "ABS(".repeat(k) + inner + ")".repeat(k)
  }
  let sum = (k : Int32) => "SUM(1" + ",1".repeat(k - 1) + ")"
  // 接頭辞を除いて len 文字になる、接頭辞の付いた式
  let prefixed = (len : Int32) => {
    "_xlfn.LET(_XLPM.x," + text_of_length(len - 9) + ",_xlpm.x)"
  }
  let cases : Array[(String, String, String?)] = [
    ("長さ", text_of_length(8192), None),
    ("長さ", text_of_length(8193), Some(long)),
    ("先頭の = は数えない", "=" + text_of_length(8192), None),
    ("接頭辞は数えない", prefixed(8192), None),
    ("接頭辞は数えない", prefixed(8193), Some(long)),
    ("関数の入れ子", abs(64, "1"), None),
    ("関数の入れ子", abs(65, "1"), Some(nest)),
    // 関数の値をその場で呼ぶ `(…)` の中も 1 段深い
    ("その場で呼ぶ", abs(63, "LAMBDA(x,x)(5)"), None),
    ("その場で呼ぶ", abs(63, "LAMBDA(x,x)(ABS(5))"), Some(nest)),
    ("引数", sum(255), None),
    ("引数", sum(256), Some(many)),
    (
      "省いた引数も数える",
      "CHOOSE(1" + ",".repeat(255) + ")",
      Some(many),
    ),
    ("括弧", "(".repeat(255) + "1" + ")".repeat(255), None),
    ("括弧", "(".repeat(256) + "1" + ")".repeat(256), Some(deep)),
    ("単項の -", "-".repeat(255) + "1", None),
    ("単項の -", "-".repeat(256) + "1", Some(deep)),
    // 左から結合する並びは木を左へ深くする（`1+1` は 2 段）
    ("演算子の並び", "1" + "+1".repeat(255), None),
    ("演算子の並び", "1" + "+1".repeat(256), Some(deep)),
    ("関数の引数", abs(60, "(".repeat(195) + "1" + ")".repeat(195)), None),
    (
      "関数の引数",
      abs(60, "(".repeat(196) + "1" + ")".repeat(196)),
      Some(deep),
    ),
  ]
  for c in cases {
    assert_eq(refusal(c.1), c.2, msg=c.0)
  }
}

///|
/// 限りが無ければスタックが溢れてテストのプロセスごと落ちる深さ。どれも長さの限りより短い。
test "スタックを使い切るほど深い式も、落ちずに断る" {
  let cases = [
    "(".repeat(4000) + "1" + ")".repeat(4000),
    "-".repeat(8000) + "1",
    "ABS(".repeat(1600) + "1" + ")".repeat(1600),
    "LAMBDA(x,".repeat(800) + "1" + ")".repeat(800),
    "{1}+".repeat(2000) + "1",
  ]
  for f in cases {
    assert_true(refusal(f) is Some(_), msg=f.length().to_string())
  }
}
