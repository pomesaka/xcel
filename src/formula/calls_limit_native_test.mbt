///|
test "native では、本体に IF と LET のある再帰を限りの近くまで呼べ、超えれば #NUM!" {
  let env = env_of([], names=[
    ("SUMTO", "LAMBDA(n,IF(n<=0,0,LET(m,n,m+SUMTO(n-1))))"),
  ])
  assert_eq(ev("SUMTO(250)", env), n(31375.0))
  assert_eq(ev("SUMTO(300)", env), Error(Num))
}
