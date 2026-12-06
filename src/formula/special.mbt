///|
/// 分布の関数が使う特殊関数（ガンマ関数、正則化した不完全ガンマ関数と不完全ベータ関数）と、累積分布の逆関数を
/// 求める探索。
/// 式の出典: 不完全ガンマ関数の級数は DLMF 8.7.1（https://dlmf.nist.gov/8.7.E1）、上側の連分数は DLMF 8.9.2
/// （https://dlmf.nist.gov/8.9.E2）、不完全ベータ関数の連分数は DLMF 8.17.22（https://dlmf.nist.gov/8.17.E22）。
/// 連分数は、修正した Lentz の方法（Thompson と Barnett, J. Comput. Phys. 64 (1986)）で評価する。

///|
let lanczos : Array[Double] = [
  0.99999999999980993, 676.5203681218851, -1259.1392167224028, 771.32342877765313,
  -176.61502916214059, 12.507343278686905, -0.13857109526572012, 9.9843695780195716e-6,
  1.5056327351493116e-7,
]

///|
/// ガンマ関数の絶対値の対数。Lanczos の近似（g=7、係数 9 個。係数は Paul Godfrey が求めた値）。0.5 より小さい x は反射公式で求める。
fn log_gamma(x : Double) -> Double {
  if x < 0.5 {
    return @math.ln(@math.PI / @math.sin(@math.PI * x).abs()) -
      log_gamma(1.0 - x)
  }
  let x = x - 1.0
  let mut a = lanczos[0]
  let t = x + 7.5
  for i in 1..<lanczos.length() {
    a += lanczos[i] / (x + i.to_double())
  }
  0.5 * @math.ln(2.0 * @math.PI) + (x + 0.5) * @math.ln(t) - t + @math.ln(a)
}

///|
/// ガンマ関数。0 と負の整数では #NUM!。
fn gamma_fn(x : Double) -> Double raise Fail {
  if x <= 0.0 && x == x.floor() {
    raise Fail(Num)
  }
  if x < 0.5 {
    return finite(@math.PI / (@math.sin(@math.PI * x) * gamma_fn(1.0 - x)))
  }
  // 小さな整数は階乗をそのまま返す（Lanczos の丸めを避ける）
  if x == x.floor() && x <= 171.0 {
    let mut f = 1.0
    for i = 2; i < x.to_int(); i = i + 1 {
      f *= i.to_double()
    }
    return f
  }
  finite(@math.exp(log_gamma(x)))
}

///|
/// 連分数の評価を止める、項の比の 1 からのずれ。
let special_eps : Double = 1.0e-16

///|
/// 修正した Lentz の方法で、0 で割らないよう置く小さな数。
let special_tiny : Double = 1.0e-300

///|
/// 連分数 a(1)/(b(1) + a(2)/(b(2) + a(3)/(b(3) + ...))) を、修正した Lentz の方法で評価する。
fn continued_fraction(a : (Int32) -> Double, b : (Int32) -> Double) -> Double {
  let nonzero = (v : Double) => {
    if v.abs() < special_tiny {
      special_tiny
    } else {
      v
    }
  }
  // f(0) = 0 は tiny に置き換えて始める
  let mut f = special_tiny
  let mut c = f
  let mut d = 0.0
  for n in 1..<20000 {
    d = 1.0 / nonzero(b(n) + a(n) * d)
    c = nonzero(b(n) + a(n) / c)
    let ratio = c * d
    f *= ratio
    if (ratio - 1.0).abs() < special_eps {
      break
    }
  }
  f
}

///|
/// 正則化した下側の不完全ガンマ関数 P(a, x)（a > 0、x >= 0）。x が小さければ級数、大きければ上側の連分数から求める。
fn gamma_p(a : Double, x : Double) -> Double {
  if x <= 0.0 {
    0.0
  } else if x < a + 1.0 {
    gamma_series(a, x)
  } else {
    1.0 - gamma_cf(a, x)
  }
}

///|
/// 正則化した上側の不完全ガンマ関数 Q(a, x) = 1 - P(a, x)。
fn gamma_q(a : Double, x : Double) -> Double {
  if x <= 0.0 {
    1.0
  } else if x < a + 1.0 {
    1.0 - gamma_series(a, x)
  } else {
    gamma_cf(a, x)
  }
}

///|
/// P(a, x) = x^a e^(-x) / Γ(a+1) · Σ_{k>=0} x^k / ((a+1)(a+2)...(a+k))（DLMF 8.7.1 を正則化した形）。
fn gamma_series(a : Double, x : Double) -> Double {
  let mut term = 1.0
  let mut total = 1.0
  let mut k = 1.0
  while k < 10000.0 {
    term = term * x / (a + k)
    total += term
    if term < total * special_eps {
      break
    }
    k += 1.0
  }
  total * @math.exp(a * @math.ln(x) - x - log_gamma(a + 1.0))
}

///|
/// Q(a, x) = x^a e^(-x) / Γ(a) · 1/(x + (1-a)/(1 + 1/(x + (2-a)/(1 + 2/(x + ...)))))（DLMF 8.9.2）。
/// 連分数の n 番目の項は、n が 1 なら 1/x、偶数なら (n/2 - a)/1、3 以上の奇数なら ((n-1)/2)/x。
fn gamma_cf(a : Double, x : Double) -> Double {
  let frac = continued_fraction(
    n => {
      if n == 1 {
        1.0
      } else if n % 2 == 0 {
        (n / 2).to_double() - a
      } else {
        ((n - 1) / 2).to_double()
      }
    },
    n => if n % 2 == 1 { x } else { 1.0 },
  )
  @math.exp(a * @math.ln(x) - x - log_gamma(a)) * frac
}

///|
/// 正則化した不完全ベータ関数 I_x(a, b)（a > 0、b > 0）。連分数が速く収まる側（x < (a+1)/(a+b+2)）で求め、
/// 反対側は I_x(a, b) = 1 - I_(1-x)(b, a) で求める。
fn beta_i(x : Double, a : Double, b : Double) -> Double {
  if x <= 0.0 {
    return 0.0
  }
  if x >= 1.0 {
    return 1.0
  }
  if x < (a + 1.0) / (a + b + 2.0) {
    beta_cf(x, a, b)
  } else {
    1.0 - beta_cf(1.0 - x, b, a)
  }
}

///|
/// I_x(a, b) = x^a (1-x)^b / (a B(a, b)) · 1/(1 + d1/(1 + d2/(1 + ...)))（DLMF 8.17.22）。
/// d(2m) = m(b-m)x / ((a+2m-1)(a+2m))、d(2m+1) = -(a+m)(a+b+m)x / ((a+2m)(a+2m+1))。
fn beta_cf(x : Double, a : Double, b : Double) -> Double {
  let d = (n : Int32) => {
    let m = (n / 2).to_double()
    if n % 2 == 0 {
      m * (b - m) * x / ((a + 2.0 * m - 1.0) * (a + 2.0 * m))
    } else {
      -(a + m) * (a + b + m) * x / ((a + 2.0 * m) * (a + 2.0 * m + 1.0))
    }
  }
  // 1/(1 + d1/(1 + d2/(1 + ...))) は、a(1) = 1、a(n) = d(n-1)、b(n) = 1 の連分数
  let frac = continued_fraction(n => if n == 1 { 1.0 } else { d(n - 1) }, _ => {
    1.0
  })
  let front = @math.exp(
    a * @math.ln(x) +
    b * @math.ln(1.0 - x) +
    log_gamma(a + b) -
    log_gamma(a) -
    log_gamma(b),
  )
  front * frac / a
}

///|
/// 単調に増える f について、f(x) = target の x を二分法で探す。x は lo 以上で、hi は f(hi) >= target になるまで
/// 倍にして広げる（f(lo) が target 以上なら lo を返す）。from_minus なら lo も f(lo) <= target になるまで負の側へ広げる。広げきれなければ #NUM!。
fn solve_increasing(
  f : (Double) -> Double,
  target : Double,
  lo~ : Double,
  hi~ : Double,
  from_minus~ : Bool = false,
) -> Double raise Fail {
  if !from_minus && f(lo) >= target {
    return lo
  }
  let mut lo = lo
  let mut hi = hi
  let mut n = 0
  while f(hi) < target {
    lo = hi
    hi *= 2.0
    n += 1
    if n > 2000 || hi.is_inf() {
      raise Fail(Num)
    }
  }
  if from_minus {
    n = 0
    while f(lo) > target {
      hi = lo
      lo *= 2.0
      n += 1
      if n > 2000 || lo.is_inf() {
        raise Fail(Num)
      }
    }
  }
  for _ in 0..<300 {
    let mid = (lo + hi) / 2.0
    if mid == lo || mid == hi {
      break
    }
    if f(mid) < target {
      lo = mid
    } else {
      hi = mid
    }
  }
  finite((lo + hi) / 2.0)
}

///|
/// 0 の方へ切り捨てる。
fn trunc_num(x : Double) -> Double {
  if x < 0.0 {
    x.ceil()
  } else {
    x.floor()
  }
}
