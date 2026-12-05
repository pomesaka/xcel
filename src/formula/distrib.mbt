///|
/// 分布の関数（正規分布）。

///|
/// distrib.mbt の関数を呼ぶ。名前が無ければ None。
fn dispatch_distrib(
  name : String,
  args : Array[Expr],
  ctx : Ctx,
) -> Val? raise Fail {
  let v = match name {
    // 根拠: NORM.DIST の文書「standard_dev が 0 以下なら #NUM!」
    // （https://support.microsoft.com/en-us/office/norm-dist-function-edb1cc14-a21c-4e53-839d-8082074c9f8d）
    "NORM.DIST" | "NORMDIST" => {
      check_argc(args, 4, 4)
      let x = num_arg(args, 0, ctx)
      let m = num_arg(args, 1, ctx)
      let sd = num_arg(args, 2, ctx)
      if sd <= 0.0 {
        raise Fail(Num)
      }
      let z = (x - m) / sd
      num(if bool_arg(args, 3, ctx) { norm_cdf(z) } else { norm_pdf(z) / sd })
    }
    "NORM.S.DIST" => {
      check_argc(args, 2, 2)
      let z = num_arg(args, 0, ctx)
      num(if bool_arg(args, 1, ctx) { norm_cdf(z) } else { norm_pdf(z) })
    }
    // 根拠: NORMSDIST の文書。累積分布だけを返す
    // （https://support.microsoft.com/en-us/office/normsdist-function-463369ea-0345-445d-802a-4ff0d6ce7cac）
    "NORMSDIST" => {
      check_argc(args, 1, 1)
      num(norm_cdf(num_arg(args, 0, ctx)))
    }
    // 根拠: NORM.INV の文書「probability が 0 以下か 1 以上、standard_dev が 0 以下なら #NUM!」
    // （https://support.microsoft.com/en-us/office/norm-inv-function-54b30935-fee7-493c-bedb-2278a9db7e13）
    "NORM.INV" | "NORMINV" => {
      check_argc(args, 3, 3)
      let p = num_arg(args, 0, ctx)
      let m = num_arg(args, 1, ctx)
      let sd = num_arg(args, 2, ctx)
      if sd <= 0.0 {
        raise Fail(Num)
      }
      num(m + sd * norm_inv(p))
    }
    "NORM.S.INV" | "NORMSINV" => {
      check_argc(args, 1, 1)
      num(norm_inv(num_arg(args, 0, ctx)))
    }
    _ => return None
  }
  Some(v)
}

///|
/// 標準正規分布の確率密度。
fn norm_pdf(z : Double) -> Double {
  @math.exp(-z * z / 2.0) / (2.0 * @math.PI).sqrt()
}

///|
/// 標準正規分布の累積分布。Hart の倍精度の近似（Graeme West, "Better approximations to cumulative normal
/// functions", 2005 の Figure 2）。
fn norm_cdf(z : Double) -> Double {
  let a = z.abs()
  let c = if a > 37.0 {
    0.0
  } else {
    let e = @math.exp(-a * a / 2.0)
    if a < 7.07106781186547 {
      let mut p = 3.52624965998911e-02 * a + 0.700383064443688
      p = p * a + 6.37396220353165
      p = p * a + 33.912866078383
      p = p * a + 112.079291497871
      p = p * a + 221.213596169931
      p = p * a + 220.206867912376
      let mut q = 8.83883476483184e-02 * a + 1.75566716318264
      q = q * a + 16.064177579207
      q = q * a + 86.7807322029461
      q = q * a + 296.564248779674
      q = q * a + 637.333633378831
      q = q * a + 793.826512519948
      q = q * a + 440.413735824752
      e * p / q
    } else {
      let mut b = a + 0.65
      b = a + 4.0 / b
      b = a + 3.0 / b
      b = a + 2.0 / b
      b = a + 1.0 / b
      e / b / 2.506628274631
    }
  }
  if z > 0.0 {
    1.0 - c
  } else {
    c
  }
}

///|
/// 標準正規分布の累積分布の逆関数。p が 0 以下か 1 以上なら #NUM!。
/// Peter Acklam の近似（相対誤差 1.15e-9）に、norm_cdf を使った Halley の補正を 1 回かける。
fn norm_inv(p : Double) -> Double raise Fail {
  if p <= 0.0 || p >= 1.0 {
    raise Fail(Num)
  }
  let a = [
    -3.969683028665376e+01, 2.209460984245205e+02, -2.759285104469687e+02, 1.383577518672690e+02,
    -3.066479806614716e+01, 2.506628277459239e+00,
  ]
  let b = [
    -5.447609879822406e+01, 1.615858368580409e+02, -1.556989798598866e+02, 6.680131188771972e+01,
    -1.328068155288572e+01,
  ]
  let c = [
    -7.784894002430293e-03, -3.223964580411365e-01, -2.400758277161838e+00, -2.549732539343734e+00,
    4.374664141464968e+00, 2.938163982698783e+00,
  ]
  let d = [
    7.784695709041462e-03, 3.224671290700398e-01, 2.445134137142996e+00, 3.754408661907416e+00,
  ]
  let low = 0.02425
  let tail = (q : Double) => {
    (((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5]) /
    ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1.0)
  }
  let x = if p < low {
    tail((-2.0 * @math.ln(p)).sqrt())
  } else if p > 1.0 - low {
    -tail((-2.0 * @math.ln(1.0 - p)).sqrt())
  } else {
    let q = p - 0.5
    let r = q * q
    (((((a[0] * r + a[1]) * r + a[2]) * r + a[3]) * r + a[4]) * r + a[5]) *
    q /
    (((((b[0] * r + b[1]) * r + b[2]) * r + b[3]) * r + b[4]) * r + 1.0)
  }
  let e = norm_cdf(x) - p
  let u = e * (2.0 * @math.PI).sqrt() * @math.exp(x * x / 2.0)
  finite(x - u / (1.0 + x * u / 2.0))
}
