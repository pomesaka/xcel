///|
/// 分布の関数が使う特殊関数（ガンマ関数、正則化した不完全ガンマ関数と不完全ベータ関数）と、累積分布の逆関数を
/// 求める探索。式は Numerical Recipes（3rd ed.）の 6.1、6.2、6.4 節による。

///|
let lanczos : Array[Double] = [
  0.99999999999980993, 676.5203681218851, -1259.1392167224028, 771.32342877765313,
  -176.61502916214059, 12.507343278686905, -0.13857109526572012, 9.9843695780195716e-6,
  1.5056327351493116e-7,
]

///|
/// ガンマ関数の絶対値の対数。Lanczos の近似（g=7）。0.5 より小さい x は反射公式で求める。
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
let special_eps : Double = 1.0e-16

///|
let special_tiny : Double = 1.0e-300

///|
/// 正則化した下側の不完全ガンマ関数 P(a, x)（a > 0、x >= 0）。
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
/// P(a, x) の級数。
fn gamma_series(a : Double, x : Double) -> Double {
  let mut ap = a
  let mut del = 1.0 / a
  let mut sum = del
  for _ in 0..<10000 {
    ap += 1.0
    del *= x / ap
    sum += del
    if del.abs() < sum.abs() * special_eps {
      break
    }
  }
  sum * @math.exp(-x + a * @math.ln(x) - log_gamma(a))
}

///|
/// Q(a, x) の連分数（Lentz の方法）。
fn gamma_cf(a : Double, x : Double) -> Double {
  let mut b = x + 1.0 - a
  let mut c = 1.0 / special_tiny
  let mut d = 1.0 / b
  let mut h = d
  for i in 1..<10000 {
    let an = -i.to_double() * (i.to_double() - a)
    b += 2.0
    d = an * d + b
    if d.abs() < special_tiny {
      d = special_tiny
    }
    c = b + an / c
    if c.abs() < special_tiny {
      c = special_tiny
    }
    d = 1.0 / d
    let del = d * c
    h *= del
    if (del - 1.0).abs() < special_eps {
      break
    }
  }
  @math.exp(-x + a * @math.ln(x) - log_gamma(a)) * h
}

///|
/// 正則化した不完全ベータ関数 I_x(a, b)（a > 0、b > 0）。
fn beta_i(x : Double, a : Double, b : Double) -> Double {
  if x <= 0.0 {
    return 0.0
  }
  if x >= 1.0 {
    return 1.0
  }
  let bt = @math.exp(
    log_gamma(a + b) -
    log_gamma(a) -
    log_gamma(b) +
    a * @math.ln(x) +
    b * @math.ln(1.0 - x),
  )
  if x < (a + 1.0) / (a + b + 2.0) {
    bt * beta_cf(a, b, x) / a
  } else {
    1.0 - bt * beta_cf(b, a, 1.0 - x) / b
  }
}

///|
/// I_x(a, b) の連分数（Lentz の方法）。
fn beta_cf(a : Double, b : Double, x : Double) -> Double {
  let qab = a + b
  let qap = a + 1.0
  let qam = a - 1.0
  let clamp = (v : Double) => {
    if v.abs() < special_tiny {
      special_tiny
    } else {
      v
    }
  }
  let mut c = 1.0
  let mut d = 1.0 / clamp(1.0 - qab * x / qap)
  let mut h = d
  for i in 1..<10000 {
    let m = i.to_double()
    let m2 = 2.0 * m
    let aa = m * (b - m) * x / ((qam + m2) * (a + m2))
    d = 1.0 / clamp(1.0 + aa * d)
    c = clamp(1.0 + aa / c)
    h *= d * c
    let ab = -(a + m) * (qab + m) * x / ((a + m2) * (qap + m2))
    d = 1.0 / clamp(1.0 + ab * d)
    c = clamp(1.0 + ab / c)
    let del = d * c
    h *= del
    if (del - 1.0).abs() < special_eps {
      break
    }
  }
  h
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
