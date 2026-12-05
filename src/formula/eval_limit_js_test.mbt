///|
/// js の評価の深さの限りは 128 段で、読める式の深さ（256 段）より浅い。js で式を計算するのはテストだけ。
/// SUMTO の 1 回の呼び出しは評価の 4 段を使う。評価の作りを変えたら n を見直す。
test "js では、評価の深さが 128 段を超えれば #NUM!" {
  let env = env_of([], names=[
    ("SUMTO", "LAMBDA(n,IF(n<=0,0,LET(m,n,m+SUMTO(n-1))))"),
  ])
  assert_eq(ev("SUMTO(30)", env), n(465.0))
  assert_eq(ev("SUMTO(40)", env), Error(Num))
  assert_eq(ev("1" + "+1".repeat(255), env), Error(Num))
}
