///|
/// 文書と照らした引数の名前から導いた数（省けない名前の数から、"..." があれば 255、無ければ名前の数まで）の外の数を
/// 渡すと、本体が #VALUE! で断るか。引数は 1/0 にして、引数を読む前に断る（#VALUE!）か、読んでから失敗する（#DIV/0!）かを見分ける。
/// 本体が数を確かめないか、文書より広く受ける関数が出る。
/// FIXME: 下のテストの一覧は、正しい振る舞いでなく、直すかを決めていない食い違いの一覧。直したら一覧から消す文書より狭く受ける関数（PROB の 2 個）は、引数を 1/0 にすると
/// 引数のエラーを #VALUE! にする関数（IRR など）と見分けられないので、ここでは見ない。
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
  }
  out
}

///|
test "引数の数が、文書と照らした引数の名前と合わない関数" {
  inspect(
    arity_probe().join("\n"),
    content=(
      #|AVEDEV 0 個を断らない
      #|AVERAGE 0 個を断らない
      #|AVERAGEA 0 個を断らない
      #|BYCOL 1 個を断らない
      #|BYROW 1 個を断らない
      #|CONCAT 0 個を断らない
      #|CONCATENATE 0 個を断らない
      #|COUNT 0 個を断らない
      #|COUNTA 0 個を断らない
      #|DEVSQ 0 個を断らない
      #|FALSE 1 個を断らない
      #|FLOOR.MATH 2 個を断らない
      #|GCD 0 個を断らない
      #|GEOMEAN 0 個を断らない
      #|HARMEAN 0 個を断らない
      #|IF 1 個を断らない
      #|INDEX 4 個を断らない
      #|KURT 0 個を断らない
      #|LCM 0 個を断らない
      #|MAP 3 個を断らない
      #|MAX 0 個を断らない
      #|MAXA 0 個を断らない
      #|MEDIAN 0 個を断らない
      #|MIN 0 個を断らない
      #|MINA 0 個を断らない
      #|MODE 0 個を断らない
      #|MODE.MULT 0 個を断らない
      #|MODE.SNGL 0 個を断らない
      #|MULTINOMIAL 0 個を断らない
      #|NA 1 個を断らない
      #|PRODUCT 0 個を断らない
      #|SKEW 0 個を断らない
      #|SKEW.P 0 個を断らない
      #|STDEV 0 個を断らない
      #|STDEV.P 0 個を断らない
      #|STDEV.S 0 個を断らない
      #|STDEVA 0 個を断らない
      #|STDEVP 0 個を断らない
      #|STDEVPA 0 個を断らない
      #|SUM 0 個を断らない
      #|SUMSQ 0 個を断らない
      #|TRUE 1 個を断らない
      #|VAR 0 個を断らない
      #|VAR.P 0 個を断らない
      #|VAR.S 0 個を断らない
      #|VARA 0 個を断らない
      #|VARP 0 個を断らない
      #|VARPA 0 個を断らない
    ),
  )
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
