///|
/// 関数の受ける数（function_arity）の外の数を渡して、#VALUE! で断らない関数の名前と数。
/// 外の数の引数は 1/0 にして、引数を読む前に断る（#VALUE!）か、読んでから失敗する（#DIV/0!）かを見分ける。
/// 下限と上限の数では 1 を渡して呼び、本体が配列の外を読んで落ちないことを見る（値は見ない。引数のエラーを
/// #VALUE! にする関数と見分けられないため）。上限が max_arguments（繰り返す引数）なら、上限の代わりに下限 + 3 で呼ぶ。
fn arity_probe() -> Array[String] {
  let env = env_of([])
  let out = []
  let names = @formula.implemented_function_names()
  names.sort_by((a, b) => a.lexical_compare(b))
  for name in names {
    guard @formula.function_arity(name) is Some((min, max)) else {
      out.push("\{name} 数が無い")
      continue
    }
    let call = (k : Int32, arg : String) => {
      let args = Array::make(k, arg).join(",")
      @formula.evaluate(@formula.parse("\{name}(\{args})"), env) catch {
        _ => Scalar(Error(Name))
      }
    }
    if min > 0 && !(call(min - 1, "1/0") is Scalar(Error(Value))) {
      out.push("\{name} \{min - 1} 個を断らない")
    }
    if max < @formula.max_arguments &&
      !(call(max + 1, "1/0") is Scalar(Error(Value))) {
      out.push("\{name} \{max + 1} 個を断らない")
    }
    for k in [min, if max < @formula.max_arguments { max } else { min + 3 }] {
      ignore(call(k, "1"))
    }
  }
  out
}

///|
test "文書の名前から決まる数の外の数の引数は #VALUE! で断る" {
  assert_eq(arity_probe(), [])
}

///|
/// REDUCE と SCAN のように、省ける名前が省けない名前より前に来る関数もある（Microsoft の Syntax のとおり）。
test "文書と照らした引数の名前の形: ... は 2 番目より後ろの最後だけ" {
  let bad = []
  for name in @formula.implemented_function_names() {
    guard @formula.function_args(name) is Some(ps) else { continue }
    for i, p in ps {
      if p == "..." && (i != ps.length() - 1 || i == 0) {
        bad.push(name)
      }
    }
  }
  assert_eq(bad, [])
}
