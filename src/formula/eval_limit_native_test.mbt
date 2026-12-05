///|
/// SUMTO の 1 回の呼び出しは評価の 4 段を使う（Apply、IF、LET、`+`）。評価の作りを変えたら n を見直す。
test "native では、本体に IF と LET のある再帰を評価の深さの限りの近くまで呼べ、超えれば #NUM!" {
  let env = env_of([], names=[
    ("SUMTO", "LAMBDA(n,IF(n<=0,0,LET(m,n,m+SUMTO(n-1))))"),
  ])
  assert_eq(ev("SUMTO(200)", env), n(20100.0))
  assert_eq(ev("SUMTO(300)", env), Error(Num))
}

///|
test "native では、読める限りちょうどの式を評価できる" {
  let env = env_of([])
  assert_eq(ev("1" + "+1".repeat(255), env), n(256.0))
  assert_eq(ev("ABS(".repeat(64) + "-1" + ")".repeat(64), env), n(1.0))
}
