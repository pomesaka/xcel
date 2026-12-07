///|
/// 分布の関数（正規分布）。

///|
/// distrib.mbt の関数の仕様。
fn distrib_specs() -> Array[FnSpec] {
  [
    spec(
      "NORM.DIST",
      Documented(["x", "mean", "standard_dev", "cumulative"]),
      Native(impl_norm_dist),
      prefix=Xlfn,
    ),
    spec(
      "NORMDIST",
      Documented(["x", "mean", "standard_dev", "cumulative"]),
      Native(impl_norm_dist),
    ),
    spec(
      "NORM.S.DIST",
      Documented(["z", "cumulative"]),
      Native((args, ctx) => {
        check_argc(args, 2, 2)
        let z = num_arg(args, 0, ctx)
        num(if bool_arg(args, 1, ctx) { norm_cdf(z) } else { norm_pdf(z) })
      }),
      prefix=Xlfn,
    ),
    // 根拠: NORMSDIST の文書。累積分布だけを返す
    // （https://support.microsoft.com/en-us/office/normsdist-function-463369ea-0345-445d-802a-4ff0d6ce7cac）
    spec(
      "NORMSDIST",
      Documented(["z"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        num(norm_cdf(num_arg(args, 0, ctx)))
      }),
    ),
    spec(
      "NORM.INV",
      Documented(["probability", "mean", "standard_dev"]),
      Native(impl_norm_inv),
      prefix=Xlfn,
    ),
    spec(
      "NORMINV",
      Documented(["probability", "mean", "standard_dev"]),
      Native(impl_norm_inv),
    ),
    spec(
      "NORM.S.INV",
      Documented(["probability"]),
      Native(impl_norm_s_inv),
      prefix=Xlfn,
    ),
    spec("NORMSINV", Documented(["probability"]), Native(impl_norm_s_inv)),
  ]
}

///|
/// NORM.DIST、NORMDIST。
/// 根拠: NORM.DIST の文書「standard_dev が 0 以下なら #NUM!」
/// （https://support.microsoft.com/en-us/office/norm-dist-function-edb1cc14-a21c-4e53-839d-8082074c9f8d）
fn impl_norm_dist(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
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

///|
/// NORM.INV、NORMINV。
/// 根拠: NORM.INV の文書「probability が 0 以下か 1 以上、standard_dev が 0 以下なら #NUM!」
/// （https://support.microsoft.com/en-us/office/norm-inv-function-54b30935-fee7-493c-bedb-2278a9db7e13）
fn impl_norm_inv(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 3, 3)
  let p = num_arg(args, 0, ctx)
  let m = num_arg(args, 1, ctx)
  let sd = num_arg(args, 2, ctx)
  if sd <= 0.0 {
    raise Fail(Num)
  }
  num(m + sd * norm_inv(p))
}

///|
/// NORM.S.INV、NORMSINV。
fn impl_norm_s_inv(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 1)
  num(norm_inv(num_arg(args, 0, ctx)))
}

///|
/// 標準正規分布の確率密度。
fn norm_pdf(z : Double) -> Double {
  @math.exp(-z * z / 2.0) / (2.0 * @math.PI).sqrt()
}

///|
/// 標準正規分布の累積分布。Φ(z) = erfc(-z/√2) / 2。
fn norm_cdf(z : Double) -> Double {
  erfc(-z / 2.0.sqrt()) / 2.0
}

///|
/// 標準正規分布の累積分布の逆関数。p が 0 以下か 1 以上なら #NUM!。
/// norm_cdf(z) = p の z を二分法で求める。norm_cdf は裾でも桁を落とさないので、裾の p でも z が倍精度まで決まる。
fn norm_inv(p : Double) -> Double raise Fail {
  if p <= 0.0 || p >= 1.0 {
    raise Fail(Num)
  }
  // Φ(-40) は倍精度で 0 になるので、根は [-40, 40] にある
  let mut lo = -40.0
  let mut hi = 40.0
  for _ in 0..<200 {
    let mid = (lo + hi) / 2.0
    if mid == lo || mid == hi {
      break
    }
    if norm_cdf(mid) < p {
      lo = mid
    } else {
      hi = mid
    }
  }
  (lo + hi) / 2.0
}
