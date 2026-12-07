///|
/// Bessel 関数の種類（BESSELI、BESSELJ、BESSELK、BESSELY）。
priv enum Bessel {
  I
  J
  K
  Y
}

///|
/// 整数次の Bessel 関数（BESSELI、BESSELJ、BESSELK、BESSELY）。
/// 根拠: 4 つの文書「n が整数でなければ切り捨てる。x か n が数でなければ #VALUE!、n < 0 なら #NUM!」
/// （https://support.microsoft.com/en-us/office/besseli-function-8d33855c-9a8d-444b-98e0-852267b1c0df 、
/// https://support.microsoft.com/en-us/office/besselj-function-839cb181-48de-408b-9d80-bd02982d94f7 、
/// https://support.microsoft.com/en-us/office/besselk-function-606d11bc-06d3-4d53-9ecb-2803e2b90b70 、
/// https://support.microsoft.com/en-us/office/bessely-function-f3a356b3-da89-42c3-8974-2da54d6353a2 、2026-12-06 に読んだ）。
/// 計算の式は DLMF の 10 章から書いた（節の番号は各関数に書く）。
/// FIXME: 文書の例のうち BESSELJ(1.9,2) は 0.329925829、BESSELK(1.5,1) は 0.277387804 で、正しい値（0.3299257277…、
/// 0.2773878005…）と 7 桁目と 9 桁目で違う。Excel の近似の誤差と考えられるが、その近似は文書に無いので、正しい値を返す。
/// BESSELI(1.5,1) と BESSELY(2.5,1) の例は正しい値を 9 桁に丸めた値と合う。
/// FIXME: K と Y の x <= 0 を #NUM! にした（値が実数でないか無限大）。文書に無く、確かめていない。
fn bessel(kind : Bessel, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let x = num_arg(args, 0, ctx)
  let n = num_arg(args, 1, ctx)
  if n < 0.0 || n >= 2147483647.0 {
    raise Fail(Num)
  }
  let n = n.to_int()
  let v = match kind {
    I => bessel_i(n, x)
    J => bessel_j(n, x)
    K => bessel_k(n, x)
    Y => bessel_y(n, x)
  }
  if v.is_nan() || v.is_inf() {
    raise Fail(Num)
  }
  num(v)
}

///|
/// bessel.mbt の関数の仕様。
fn bessel_specs() -> Array[FnSpec] {
  [
    spec(
      "BESSELI",
      Documented(["X", "N"]),
      (args, ctx) => bessel(I, args, ctx),
      toolpak=true,
    ),
    spec(
      "BESSELJ",
      Documented(["X", "N"]),
      (args, ctx) => bessel(J, args, ctx),
      toolpak=true,
    ),
    spec(
      "BESSELK",
      Documented(["X", "N"]),
      (args, ctx) => bessel(K, args, ctx),
      toolpak=true,
    ),
    spec(
      "BESSELY",
      Documented(["x", "n"]),
      (args, ctx) => bessel(Y, args, ctx),
      toolpak=true,
    ),
  ]
}

///|
/// Euler の定数 γ。
let euler_gamma : Double = 0.57721566490153286

///|
/// これより大きい x では、J0、J1、Y0、Y1 を Hankel の漸近展開で求める。
/// 展開の項は k ≒ 2x で最も小さくなり、その大きさは e^(-2x) ほど（x = 25 で 10^-22）。
let hankel_from : Double = 25.0

///|
/// 後ろ向きの漸化式（Miller の方法）を始める番号。J_k と I_k は k が max(n, x) を超えると速く小さくなる。
fn miller_start(n : Int32, x : Double) -> Int32 {
  let top = if x.ceil() > n.to_double() { x.ceil().to_int() } else { n }
  let m = top + 20 + (10.0 * top.to_double().sqrt()).ceil().to_int()
  m + m % 2
}

///|
/// x > 0 の J_0(x) から J_m(x) まで。後ろ向きの漸化式 J_{k-1} = (2k/x) J_k - J_{k+1}（DLMF 10.6.1）を、
/// J_m を小さな値から始めて回し、1 = J_0 + 2 Σ J_{2k}（DLMF 10.12.4 で θ = 0）で割って揃える。
fn bessel_j_all(m : Int32, x : Double) -> Array[Double] {
  let t = Array::make(m + 2, 0.0)
  t[m] = 1.0e-300
  for k = m; k >= 1; k = k - 1 {
    t[k - 1] = 2.0 * k.to_double() / x * t[k] - t[k + 1]
    if t[k - 1].abs() > 1.0e250 {
      for i in (k - 1)..<=m {
        t[i] = t[i] * 1.0e-250
      }
    }
  }
  let mut s = t[0]
  for k = 2; k <= m; k = k + 2 {
    s += 2.0 * t[k]
  }
  t.map(v => v / s)
}

///|
/// x > 0 の J_0、J_1、Y_0、Y_1 を Hankel の漸近展開で求める（DLMF 10.17.3、10.17.4、係数は 10.17.1）。
fn hankel(x : Double) -> (Double, Double, Double, Double) {
  let pq = fn(nu : Double) -> (Double, Double) {
    let mu = 4.0 * nu * nu
    let mut p = 1.0
    let mut q = 0.0
    // a_k(ν)/x^k を順に作る
    let mut a = 1.0
    let mut prev = 1.0e300
    for k = 1; k < 200; k = k + 1 {
      let odd = (2 * k - 1).to_double()
      a = a * (mu - odd * odd) / (k.to_double() * 8.0 * x)
      if a.abs() >= prev || a.abs() < 1.0e-18 {
        break
      }
      prev = a.abs()
      // P = Σ (-1)^k a_{2k}、Q = Σ (-1)^k a_{2k+1}
      match k % 4 {
        0 => p += a
        1 => q += a
        2 => p -= a
        _ => q -= a
      }
    }
    (p, q)
  }
  let r = (2.0 / (@math.PI * x)).sqrt()
  let c = @math.cos(x)
  let s = @math.sin(x)
  // ω = x - νπ/2 - π/4。cos と sin を加法定理で開き、x の大きいときに角を足す丸めを避ける
  let h = 0.70710678118654752
  let cos0 = (c + s) * h
  let sin0 = (s - c) * h
  let cos1 = sin0
  let sin1 = -cos0
  let (p0, q0) = pq(0.0)
  let (p1, q1) = pq(1.0)
  (
    r * (p0 * cos0 - q0 * sin0),
    r * (p1 * cos1 - q1 * sin1),
    r * (p0 * sin0 + q0 * cos0),
    r * (p1 * sin1 + q1 * cos1),
  )
}

///|
/// J_n(x)。J_n(-x) = (-1)^n J_n(x)（DLMF 10.4.1）。
fn bessel_j(n : Int32, x : Double) -> Double {
  if x == 0.0 {
    return if n == 0 { 1.0 } else { 0.0 }
  }
  let ax = x.abs()
  let v = if ax >= hankel_from && n.to_double() < ax {
    // 前向きの漸化式は k < x の間は安定
    let (j0, j1, _, _) = hankel(ax)
    forward(n, ax, j0, j1, -1.0)
  } else {
    bessel_j_miller(n, ax)
  }
  if x < 0.0 && n % 2 == 1 {
    -v
  } else {
    v
  }
}

///|
/// J_n(x)、x > 0 を、bessel_j_all と同じ後ろ向きの漸化式で求める。配列を持たず、n が大きくても使う記憶は増えない。
/// FIXME: 回す回数は max(n, x) ほどで、n か x が 10^9 ほどだと数秒かかる。Excel が大きな n と x をどう扱うかは確かめていない
fn bessel_j_miller(n : Int32, x : Double) -> Double {
  let m = miller_start(n, x)
  let mut hi = 0.0
  let mut cur = 1.0e-300
  let mut s = 0.0
  let mut at_n = if m == n { cur } else { 0.0 }
  for k = m; k >= 1; k = k - 1 {
    let lo = 2.0 * k.to_double() / x * cur - hi
    hi = cur
    cur = lo
    if k % 2 == 0 {
      s += 2.0 * hi
    }
    if k - 1 == n {
      at_n = cur
    }
    if cur.abs() > 1.0e250 {
      cur = cur * 1.0e-250
      hi = hi * 1.0e-250
      s = s * 1.0e-250
      at_n = at_n * 1.0e-250
    }
  }
  at_n / (s + cur)
}

///|
/// 漸化式 f_{k+1} = (2k/x) f_k + sign · f_{k-1} を前へ回して f_n を返す。sign は J と Y で -1（DLMF 10.6.1）、K で +1（10.29.1 を K に書いた形）。
fn forward(
  n : Int32,
  x : Double,
  f0 : Double,
  f1 : Double,
  sign : Double,
) -> Double {
  if n == 0 {
    return f0
  }
  let mut a = f0
  let mut b = f1
  for k = 1; k < n; k = k + 1 {
    let c = 2.0 * k.to_double() / x * b + sign * a
    a = b
    b = c
    if b.is_inf() {
      break
    }
  }
  b
}

///|
/// Y_n(x)、x > 0。Y_0 と Y_1 を求めて前向きの漸化式で回す（Y は前向きで安定）。
/// x が小さいときは Neumann の展開 Y_0 = (2/π)(ln(x/2)+γ) J_0 - (4/π) Σ (-1)^k J_{2k}/k と、
/// それを微分した（Y_0' = -Y_1、J_0' = -J_1、2 J_k' = J_{k-1} - J_{k+1}。DLMF 10.6.2、10.6.3）Y_1 = -Y_0' = -(2/π) J_0/x + (2/π)(ln(x/2)+γ) J_1 + (2/π) Σ (-1)^k (J_{2k-1} - J_{2k+1})/k を使う。
fn bessel_y(n : Int32, x : Double) -> Double raise Fail {
  if x <= 0.0 {
    raise Fail(Num)
  }
  let (y0, y1) = if x >= hankel_from {
    let (_, _, y0, y1) = hankel(x)
    (y0, y1)
  } else {
    let m = miller_start(0, x)
    let j = bessel_j_all(m, x)
    let l = @math.ln(x / 2.0) + euler_gamma
    let mut s0 = 0.0
    let mut s1 = 0.0
    for k = 1; 2 * k + 1 <= m; k = k + 1 {
      let sign = if k % 2 == 0 { 1.0 } else { -1.0 }
      s0 += sign * j[2 * k] / k.to_double()
      s1 += sign * (j[2 * k - 1] - j[2 * k + 1]) / k.to_double()
    }
    let c = 2.0 / @math.PI
    (c * l * j[0] - 2.0 * c * s0, -c * j[0] / x + c * l * j[1] + c * s1)
  }
  forward(n, x, y0, y1, -1.0)
}

///|
/// I_n(x)。後ろ向きの漸化式 I_{k-1} = (2k/x) I_k + I_{k+1}（DLMF 10.29.1）を回し、
/// e^x = I_0 + 2 Σ I_k（DLMF 10.35.5 で θ = 0）で割って揃える。I_n(-x) = (-1)^n I_n(x)（DLMF 10.27.1 と 10.25.2）。
fn bessel_i(n : Int32, x : Double) -> Double {
  if x == 0.0 {
    return if n == 0 { 1.0 } else { 0.0 }
  }
  let ax = x.abs()
  let m = miller_start(n, ax)
  let mut hi = 0.0
  let mut cur = 1.0e-300
  let mut s = 0.0
  let mut at_n = 0.0
  for k = m; k >= 1; k = k - 1 {
    let lo = 2.0 * k.to_double() / ax * cur + hi
    hi = cur
    cur = lo
    s += 2.0 * hi
    if k - 1 == n {
      at_n = cur
    }
    if cur > 1.0e250 {
      cur = cur * 1.0e-250
      hi = hi * 1.0e-250
      s = s * 1.0e-250
      at_n = at_n * 1.0e-250
    }
  }
  // ループを出たとき cur は I_0 の比の値
  let at_n = if n == 0 { cur } else { at_n }
  let v = at_n / (s + cur) * @math.exp(ax)
  if x < 0.0 && n % 2 == 1 {
    -v
  } else {
    v
  }
}

///|
/// K_n(x)、x > 0。K_0 と K_1 を積分 K_ν(x) = ∫_0^∞ e^(-x cosh t) cosh(νt) dt（DLMF 10.32.9）の台形則で求め、
/// 前向きの漸化式 K_{k+1} = K_{k-1} + (2k/x) K_k（DLMF 10.29.1）で回す（K は前向きで安定）。
/// 被積分関数は実軸の近くの帯で解析的なので、台形則の誤差は刻みに対して指数的に小さくなる。
/// e^(-x) をくくり出し、cosh t - 1 = 2 sinh²(t/2) で計算して、大きな x でも相対の桁を保つ。
fn bessel_k(n : Int32, x : Double) -> Double raise Fail {
  if x <= 0.0 {
    raise Fail(Num)
  }
  // 被積分関数の幅は 1/√x ほどなので、刻みもそれに合わせて細かくする
  let h = if x > 25.0 { 0.5 / x.sqrt() } else { 0.1 }
  let mut k0 = 0.0
  let mut k1 = 0.0
  let mut i = 0
  while true {
    let t = i.to_double() * h
    let sh = @math.sinh(t / 2.0)
    let e = @math.exp(-2.0 * x * sh * sh)
    let w = if i == 0 { 0.5 } else { 1.0 }
    k0 += w * e
    k1 += w * e * @math.cosh(t)
    if e * @math.cosh(t) < 1.0e-18 * k1 {
      break
    }
    i += 1
  }
  let scale = h * @math.exp(-x)
  forward(n, x, k0 * scale, k1 * scale, 1.0)
}
