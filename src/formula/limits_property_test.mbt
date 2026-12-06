///|
/// 決まった種から乱数を出す（線形合同法。src/calc/property_test.mbt の Rng と同じ）。
struct Rng {
  mut state : UInt64
}

///|
fn Rng::next(self : Rng, n : Int32) -> Int32 {
  self.state = self.state * 6364136223846793005UL + 1442695040888963407UL
  ((self.state >> 33).to_int() & 0x7fffffff) % n
}

///|
/// 葉の式。
let leaves : Array[String] = [
  "1", "2.5", "A1", "B2:C3", "Sheet2!A1", "\"a\"", "{1,2;3,4}", "TRUE", "#N/A", "x",
  "N1", "A1#", "(A1,B2:C3)", "A1:.B3", "Sheet2!A1.:.A9", "A.:A",
]

///|
/// 引数を 1 つ受ける形。`_` に中の式が入る。名前の再帰（SUMTO、LOOP）と関数の値も混ぜる。
let wrappers : Array[String] = [
  "(_)", "-_", "_%", "ABS(_)", "IF(_,1,_)", "SUM(_,1)", "LET(x,_,x+1)", "LAMBDA(x,_)(1)",
  "MAP(_,LAMBDA(x,x*2))", "INDEX(_,1)", "OFFSET(A1,0,0,1,_)", "IFERROR(_,0)", "SEQUENCE(_)",
  "_xlfn.LET(_xlpm.x,_,_xlpm.x)", "SUMTO(_)", "LOOP(_)", "TEXTJOIN(\",\",TRUE,_)",
  "REDUCE(0,_,LAMBDA(a,b,a+b))", "(_,A1)", "LAMBDA(x,[y],_)(1)", "LAMBDA(x,[y],IF(ISOMITTED(y),_,y))(1,_)",
]

///|
let operators : Array[String] = ["+", "-", "*", "/", "^", "&", "=", "<", ":"]

///|
/// 読める形の乱数の式。depth は残りの入れ子の段数。
fn random_expr(rng : Rng, depth : Int32) -> String {
  if depth <= 0 || rng.next(4) == 0 {
    return leaves[rng.next(leaves.length())]
  }
  if rng.next(3) == 0 {
    return random_expr(rng, depth - 1) +
      operators[rng.next(operators.length())] +
      random_expr(rng, depth - 1)
  }
  wrappers[rng.next(wrappers.length())].replace_all(
    old="_",
    new=random_expr(rng, depth - 1),
  )
}

///|
/// 乱数の式。たいていは読める形の式で、ときどき 1 文字を消すか足して読めなくする。
/// 限りに届くよう、1 つの形を数百から数千段重ねた式と、長い演算子の並びも混ぜる。
fn random_formula(rng : Rng) -> String {
  let f = match rng.next(6) {
    0 => {
      let w = wrappers[rng.next(wrappers.length())]
      let k = 50 + rng.next(1500)
      let open = w.split("_").next().unwrap().to_owned()
      let close = w.split("_").collect().last().unwrap().to_owned()
      open.repeat(k) + leaves[rng.next(leaves.length())] + close.repeat(k)
    }
    1 => {
      let k = 100 + rng.next(3000)
      "1" + (operators[rng.next(operators.length() - 1)] + "A1").repeat(k)
    }
    _ => random_expr(rng, 1 + rng.next(8))
  }
  let cs = f.to_array()
  if cs.length() > 1 && rng.next(4) == 0 {
    let i = rng.next(cs.length())
    if rng.next(2) == 0 {
      cs.remove(i) |> ignore
    } else {
      cs.insert(i, "(),\"{".to_array()[rng.next(5)])
    }
  }
  (if rng.next(2) == 0 { "=" } else { "" }) + String::from_array(cs)
}

///|
/// 限りがあるので、どんな式でも、読めば値か ParseError、評価すれば値になる（panic もスタックの溢れもしない）。
/// 1 回ごとに読んで評価するだけなので、js でも同じ回数を回す。
test "乱数で組んだ式は、読めば式か ParseError、読めた式は評価すれば値になる" {
  let env = env_of([("A1", n(1.0))], names=[
    ("SUMTO", "LAMBDA(n,IF(n<=0,0,LET(m,n,m+SUMTO(n-1))))"),
    ("LOOP", "LAMBDA(n,LOOP(n))"),
    ("N1", "N1+1"),
  ])
  let mut parsed = 0
  for seed in 1..<=300 {
    let rng = { state: seed.to_uint64(), }
    let f = random_formula(rng)
    let e = @formula.parse(f) catch { @formula.ParseError(..) => continue }
    parsed += 1
    @formula.eval_value(e, env) |> ignore
    @formula.eval_value(e, env, shift=(3, 2)) |> ignore
    e.to_formula() |> ignore
  }
  // 読める式が少なすぎれば、評価を確かめていない
  assert_true(parsed >= 100, msg="parsed=\{parsed}")
}

///|
/// 印字した式は、読み直すと同じ式になる（範囲の和の括弧と、関数の引数の `,` が入れ替わらない）。
test "乱数で組んだ式は、印字して読み直すと同じ式になる" {
  for seed in 1..<=300 {
    let rng = { state: seed.to_uint64(), }
    let e = @formula.parse(random_formula(rng)) catch {
      @formula.ParseError(..) => continue
    }
    let f = e.to_formula()
    assert_eq(@formula.parse(f), e, msg=f)
  }
}
