///|
/// 文書と照らした引数の名前から導いた数（Params::arity）の外の数を渡して、#VALUE! で断らない関数の名前と数。
/// 引数は 1/0 にして、引数を読む前に断る（#VALUE!）か、読んでから失敗する（#DIV/0!）かを見分ける。
/// 範囲の端の数（下限と上限）では 1 を渡して呼び、本体が配列の外を読んで落ちないことを見る（値は見ない。
/// 引数のエラーを #VALUE! にする関数と見分けられないため）。数え方は Params::arity と同じで、数え方そのものは
/// spec_wbtest.mbt の表が見る。
fn arity_probe() -> Array[String] {
  let env = env_of([])
  let out = []
  let names = @formula.implemented_function_names()
  names.sort_by((a, b) => a.lexical_compare(b))
  for name in names {
    guard @formula.function_args(name) is Some(ps) else { continue }
    let min = ps.iter().filter(p => !p.has_prefix("[") && p != "...").count()
    let max = if ps.contains("...") { 255 } else { ps.length() }
    let refused = (k : Int32) => {
      let args = Array::make(k, "1/0").join(",")
      let got = @formula.evaluate(@formula.parse("\{name}(\{args})"), env) catch {
        _ => Scalar(Error(Name))
      }
      got is Scalar(Error(Value))
    }
    if min > 0 && !refused(min - 1) {
      out.push("\{name} \{min - 1} 個を断らない")
    }
    if max < 255 && !refused(max + 1) {
      out.push("\{name} \{max + 1} 個を断らない")
    }
    for k in [min, @cmp.minimum(max, min + 3)] {
      let args = Array::make(k, "1").join(",")
      ignore(@formula.evaluate(@formula.parse("\{name}(\{args})"), env)) catch {
        _ => ()
      }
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
