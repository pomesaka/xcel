///|
/// 正規分布のほかの分布の関数（t、カイ二乗、二項、ポアソン、指数、ガンマ、ベータ、F、対数正規、ワイブル、超幾何、
/// 負の二項）と、互換の名前（TDIST など）。互換の名前は、同じ実装を引数の形だけ変えて呼ぶ。
/// 根拠: 各関数の VBA の WorksheetFunction の文書（https://learn.microsoft.com/en-us/office/vba/api/excel.worksheetfunction.t_dist
/// のように、名前の . を _ にした頁）と、support.microsoft.com の各関数の文書（例えば
/// https://support.microsoft.com/en-us/excel/functions/t-dist-function）。どちらも 2026-12-06 に読んだ。
/// support.microsoft.com のうち、ベータ、F、対数正規、ワイブル、超幾何、負の二項、GAMMALN と互換の名前の頁は
/// 403 で読めず、Remarks は VBA の頁で確かめた。
/// 整数の引数（自由度、試行の回数など）は、文書に書かれていなくても切り捨てる。
/// FIXME: 逆関数は二分法で解き、文書の「64 回で収まらなければ #N/A」は起きない。T.DIST と T.DIST.RT の自由度の
/// 切り捨ては文書に無く、実機で確かめていない。

///|
/// probability.mbt の関数の仕様。
fn probability_specs() -> Array[FnSpec] {
  [
    // t 分布
    spec(
      "T.DIST",
      Documented(["x", "deg_freedom", "cumulative"]),
      Native((args, ctx) => {
        let a = (i : Int32) => num_arg(args, i, ctx)
        let flag = (i : Int32) => bool_arg(args, i, ctx)
        num(
          {
            check_argc(args, 3, 3)
            let x = a(0)
            let df = t_df(a(1))
            if flag(2) {
              t_cdf(x, df)
            } else {
              t_pdf(x, df)
            }
          },
        )
      }),
      prefix=Xlfn,
    ),
    spec(
      "T.DIST.2T",
      Documented(["x", "deg_freedom"]),
      Native((args, ctx) => {
        let a = (i : Int32) => num_arg(args, i, ctx)
        num(
          {
            check_argc(args, 2, 2)
            let x = a(0)
            let df = t_df(a(1))
            if x < 0.0 {
              raise Fail(Num)
            }
            2.0 * t_cdf(-x, df)
          },
        )
      }),
      prefix=Xlfn,
    ),
    spec(
      "T.DIST.RT",
      Documented(["x", "deg_freedom"]),
      Native((args, ctx) => {
        let a = (i : Int32) => num_arg(args, i, ctx)
        num(
          {
            check_argc(args, 2, 2)
            let x = a(0)
            t_cdf(-x, t_df(a(1)))
          },
        )
      }),
      prefix=Xlfn,
    ),
    spec(
      "TDIST",
      Documented(["x", "deg_freedom", "tails"]),
      Native((args, ctx) => {
        let a = (i : Int32) => num_arg(args, i, ctx)
        num(
          {
            check_argc(args, 3, 3)
            let x = a(0)
            let df = t_df(a(1))
            let tails = trunc_num(a(2))
            if x < 0.0 || (tails != 1.0 && tails != 2.0) {
              raise Fail(Num)
            }
            tails * t_cdf(-x, df)
          },
        )
      }),
    ),
    spec(
      "T.INV",
      Documented(["probability", "deg_freedom"]),
      Native((args, ctx) => {
        let a = (i : Int32) => num_arg(args, i, ctx)
        num(
          {
            check_argc(args, 2, 2)
            let p = a(0)
            let df = t_df(a(1))
            if p <= 0.0 || p > 1.0 {
              raise Fail(Num)
            }
            t_inv(p, df)
          },
        )
      }),
      prefix=Xlfn,
    ),
    spec(
      "T.INV.2T",
      Documented(["probability", "deg_freedom"]),
      Native(impl_t_inv_2t),
      prefix=Xlfn,
    ),
    spec(
      "TINV",
      Documented(["probability", "deg_freedom"]),
      Native(impl_t_inv_2t),
    ),
    // カイ二乗分布
    spec(
      "CHISQ.DIST",
      Documented(["x", "deg_freedom", "cumulative"]),
      Native((args, ctx) => {
        let a = (i : Int32) => num_arg(args, i, ctx)
        let flag = (i : Int32) => bool_arg(args, i, ctx)
        num(
          {
            check_argc(args, 3, 3)
            let x = nonneg(a(0))
            let k = chisq_df(a(1))
            if flag(2) {
              gamma_p(k / 2.0, x / 2.0)
            } else {
              gamma_pdf(x, k / 2.0, 2.0)
            }
          },
        )
      }),
      prefix=Xlfn,
    ),
    spec(
      "CHISQ.DIST.RT",
      Documented(["x", "deg_freedom"]),
      Native(impl_chisq_dist_rt),
      prefix=Xlfn,
    ),
    spec(
      "CHIDIST",
      Documented(["x", "deg_freedom"]),
      Native(impl_chisq_dist_rt),
    ),
    spec(
      "CHISQ.INV",
      Documented(["probability", "deg_freedom"]),
      Native((args, ctx) => {
        let a = (i : Int32) => num_arg(args, i, ctx)
        num(
          {
            check_argc(args, 2, 2)
            let p = prob(a(0))
            let k = chisq_df(a(1))
            gamma_inv(p, k / 2.0, 2.0)
          },
        )
      }),
      prefix=Xlfn,
    ),
    spec(
      "CHISQ.INV.RT",
      Documented(["probability", "deg_freedom"]),
      Native(impl_chisq_inv_rt),
      prefix=Xlfn,
    ),
    spec(
      "CHIINV",
      Documented(["probability", "deg_freedom"]),
      Native(impl_chisq_inv_rt),
    ),
    spec(
      "BINOM.DIST",
      Documented(["number_s", "trials", "probability_s", "cumulative"]),
      Native(impl_binom_dist),
      prefix=Xlfn,
    ),
    spec(
      "BINOMDIST",
      Documented(["number_s", "trials", "probability_s", "cumulative"]),
      Native(impl_binom_dist),
    ),
    spec(
      "BINOM.DIST.RANGE",
      Documented(["trials", "probability_s", "number_s", "[number_s2]"]),
      Native((args, ctx) => {
        let a = (i : Int32) => num_arg(args, i, ctx)
        num(
          {
            check_argc(args, 3, 4)
            let n = trunc_num(a(0))
            let p = prob(a(1))
            let s = trunc_num(a(2))
            let s2 = if absent(args, 3) { s } else { trunc_num(a(3)) }
            if n < 0.0 || s < 0.0 || s > n || s2 < s || s2 > n {
              raise Fail(Num)
            }
            let mut sum = 0.0
            let mut k = s
            while k <= s2 {
              sum += binom_pmf(k, n, p)
              k += 1.0
            }
            sum
          },
        )
      }),
      prefix=Xlfn,
    ),
    spec(
      "BINOM.INV",
      Documented(["trials", "probability_s", "alpha"]),
      by_name("BINOM.INV", impl_binom_inv),
      prefix=Xlfn,
    ),
    spec(
      "CRITBINOM",
      Documented(["trials", "probability_s", "alpha"]),
      by_name("CRITBINOM", impl_binom_inv),
    ),
    spec(
      "POISSON.DIST",
      Documented(["x", "mean", "cumulative"]),
      Native(impl_poisson_dist),
      prefix=Xlfn,
    ),
    spec(
      "POISSON",
      Documented(["x", "mean", "cumulative"]),
      Native(impl_poisson_dist),
    ),
    spec(
      "EXPON.DIST",
      Documented(["x", "lambda", "cumulative"]),
      Native(impl_expon_dist),
      prefix=Xlfn,
    ),
    spec(
      "EXPONDIST",
      Documented(["x", "lambda", "cumulative"]),
      Native(impl_expon_dist),
    ),
    // ガンマ分布とガンマ関数
    spec(
      "GAMMA",
      Documented(["number"]),
      Native((args, ctx) => {
        let a = (i : Int32) => num_arg(args, i, ctx)
        num(
          {
            check_argc(args, 1, 1)
            gamma_fn(a(0))
          },
        )
      }),
      prefix=Xlfn,
    ),
    spec("GAMMALN", Documented(["x"]), Native(impl_gammaln)),
    spec(
      "GAMMALN.PRECISE",
      Documented(["x"]),
      Native(impl_gammaln),
      prefix=Xlfn,
    ),
    spec(
      "GAMMA.DIST",
      Documented(["x", "alpha", "beta", "cumulative"]),
      Native(impl_gamma_dist),
      prefix=Xlfn,
    ),
    spec(
      "GAMMADIST",
      Documented(["x", "alpha", "beta", "cumulative"]),
      Native(impl_gamma_dist),
    ),
    spec(
      "GAMMA.INV",
      Documented(["probability", "alpha", "beta"]),
      Native(impl_gamma_inv),
      prefix=Xlfn,
    ),
    spec(
      "GAMMAINV",
      Documented(["probability", "alpha", "beta"]),
      Native(impl_gamma_inv),
    ),
    spec(
      "BETA.DIST",
      Documented(["x", "alpha", "beta", "cumulative", "[A]", "[B]"]),
      by_name("BETA.DIST", impl_beta_dist),
      prefix=Xlfn,
    ),
    spec(
      "BETADIST",
      Documented(["x", "alpha", "beta", "[A]", "[B]"]),
      by_name("BETADIST", impl_beta_dist),
    ),
    spec(
      "BETA.INV",
      Documented(["probability", "alpha", "beta", "[A]", "[B]"]),
      Native(impl_beta_inv),
      prefix=Xlfn,
    ),
    spec(
      "BETAINV",
      Documented(["probability", "alpha", "beta", "[A]", "[B]"]),
      Native(impl_beta_inv),
    ),
    // F 分布
    spec(
      "F.DIST",
      Documented(["x", "deg_freedom1", "deg_freedom2", "cumulative"]),
      Native((args, ctx) => {
        let a = (i : Int32) => num_arg(args, i, ctx)
        let flag = (i : Int32) => bool_arg(args, i, ctx)
        num(
          {
            check_argc(args, 4, 4)
            let x = nonneg(a(0))
            let d1 = f_df(a(1), false)
            let d2 = f_df(a(2), false)
            if flag(3) {
              f_cdf(x, d1, d2)
            } else if x == 0.0 {
              if d1 < 2.0 {
                raise Fail(Num)
              } else if d1 == 2.0 {
                1.0
              } else {
                0.0
              }
            } else {
              @math.exp(
                0.5 * d1 * @math.ln(d1 * x) +
                0.5 * d2 * @math.ln(d2) -
                0.5 * (d1 + d2) * @math.ln(d1 * x + d2) -
                log_beta(d1 / 2.0, d2 / 2.0),
              ) /
              x
            }
          },
        )
      }),
      prefix=Xlfn,
    ),
    spec(
      "F.DIST.RT",
      Documented(["x", "deg_freedom1", "deg_freedom2"]),
      Native(impl_f_dist_rt),
      prefix=Xlfn,
    ),
    spec(
      "FDIST",
      Documented(["x", "deg_freedom1", "deg_freedom2"]),
      Native(impl_f_dist_rt),
    ),
    spec(
      "F.INV",
      Documented(["probability", "deg_freedom1", "deg_freedom2"]),
      Native((args, ctx) => {
        let a = (i : Int32) => num_arg(args, i, ctx)
        num(
          {
            check_argc(args, 3, 3)
            let p = prob(a(0))
            let d1 = f_df(a(1), false)
            let d2 = f_df(a(2), false)
            if p == 1.0 {
              raise Fail(Num)
            }
            solve_increasing(x => f_cdf(x, d1, d2), p, lo=0.0, hi=1.0)
          },
        )
      }),
      prefix=Xlfn,
    ),
    spec(
      "F.INV.RT",
      Documented(["probability", "deg_freedom1", "deg_freedom2"]),
      Native(impl_f_inv_rt),
      prefix=Xlfn,
    ),
    spec(
      "FINV",
      Documented(["probability", "deg_freedom1", "deg_freedom2"]),
      Native(impl_f_inv_rt),
    ),
    spec(
      "LOGNORM.DIST",
      Documented(["x", "mean", "standard_dev", "cumulative"]),
      by_name("LOGNORM.DIST", impl_lognorm_dist),
      prefix=Xlfn,
    ),
    spec(
      "LOGNORMDIST",
      Documented(["x", "mean", "standard_dev"]),
      by_name("LOGNORMDIST", impl_lognorm_dist),
    ),
    spec(
      "LOGNORM.INV",
      Documented(["probability", "mean", "standard_dev"]),
      Native(impl_lognorm_inv),
      prefix=Xlfn,
    ),
    spec(
      "LOGINV",
      Documented(["probability", "mean", "standard_dev"]),
      Native(impl_lognorm_inv),
    ),
    spec(
      "WEIBULL.DIST",
      Documented(["x", "alpha", "beta", "cumulative"]),
      Native(impl_weibull_dist),
      prefix=Xlfn,
    ),
    spec(
      "WEIBULL",
      Documented(["x", "alpha", "beta", "cumulative"]),
      Native(impl_weibull_dist),
    ),
    spec(
      "HYPGEOM.DIST",
      Documented([
        "sample_s", "number_sample", "population_s", "number_pop", "cumulative",
      ]),
      by_name("HYPGEOM.DIST", impl_hypgeom_dist),
      prefix=Xlfn,
    ),
    spec(
      "HYPGEOMDIST",
      Documented(["sample_s", "number_sample", "population_s", "number_pop"]),
      by_name("HYPGEOMDIST", impl_hypgeom_dist),
    ),
    spec(
      "NEGBINOM.DIST",
      Documented(["number_f", "number_s", "probability_s", "cumulative"]),
      by_name("NEGBINOM.DIST", impl_negbinom_dist),
      prefix=Xlfn,
    ),
    spec(
      "NEGBINOMDIST",
      Documented(["number_f", "number_s", "probability_s"]),
      by_name("NEGBINOMDIST", impl_negbinom_dist),
    ),
  ]
}

///|
/// T.INV.2T、TINV。
fn impl_t_inv_2t(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let a = (i : Int32) => num_arg(args, i, ctx)
  num(
    {
      check_argc(args, 2, 2)
      let p = a(0)
      let df = t_df(a(1))
      if p <= 0.0 || p > 1.0 {
        raise Fail(Num)
      }
      -t_inv(p / 2.0, df)
    },
  )
}

///|
/// CHISQ.DIST.RT、CHIDIST。
fn impl_chisq_dist_rt(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let a = (i : Int32) => num_arg(args, i, ctx)
  num(
    {
      check_argc(args, 2, 2)
      let x = nonneg(a(0))
      gamma_q(chisq_df(a(1)) / 2.0, x / 2.0)
    },
  )
}

///|
/// CHISQ.INV.RT、CHIINV。
fn impl_chisq_inv_rt(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let a = (i : Int32) => num_arg(args, i, ctx)
  num(
    {
      check_argc(args, 2, 2)
      let p = prob(a(0))
      let k = chisq_df(a(1))
      if p == 1.0 {
        0.0
      } else if p == 0.0 {
        // 右側の確率が 0 になる値は無限大
        raise Fail(Num)
      } else {
        solve_increasing(
          x => -gamma_q(k / 2.0, x / 2.0),
          -p,
          lo=0.0,
          hi=k + 1.0,
        )
      }
    },
  )
}

///|
/// BINOM.DIST、BINOMDIST。
/// 二項分布
fn impl_binom_dist(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let a = (i : Int32) => num_arg(args, i, ctx)
  let flag = (i : Int32) => bool_arg(args, i, ctx)
  num(
    {
      check_argc(args, 4, 4)
      let s = trunc_num(a(0))
      let n = trunc_num(a(1))
      let p = prob(a(2))
      if s < 0.0 || s > n {
        raise Fail(Num)
      }
      if flag(3) {
        binom_cdf(s, n, p)
      } else {
        binom_pmf(s, n, p)
      }
    },
  )
}

///|
/// BINOM.INV、CRITBINOM。
fn impl_binom_inv(
  name : String,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let a = (i : Int32) => num_arg(args, i, ctx)
  num(
    {
      check_argc(args, 3, 3)
      let n = trunc_num(a(0))
      let p = a(1)
      let alpha = a(2)
      // BINOM.INV は 0 と 1 を断り、CRITBINOM は 0 と 1 を受ける
      let open = name == "BINOM.INV"
      if n < 0.0 ||
        p < 0.0 ||
        p > 1.0 ||
        alpha < 0.0 ||
        alpha > 1.0 ||
        (open && (p == 0.0 || p == 1.0 || alpha == 0.0 || alpha == 1.0)) {
        raise Fail(Num)
      }
      binom_inv(n, p, alpha)
    },
  )
}

///|
/// POISSON.DIST、POISSON。
/// ポアソン分布
fn impl_poisson_dist(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let a = (i : Int32) => num_arg(args, i, ctx)
  let flag = (i : Int32) => bool_arg(args, i, ctx)
  num(
    {
      check_argc(args, 3, 3)
      let x = nonneg(trunc_num(a(0)))
      let m = nonneg(a(1))
      if flag(2) {
        if m == 0.0 {
          1.0
        } else {
          gamma_q(x + 1.0, m)
        }
      } else if m == 0.0 {
        if x == 0.0 {
          1.0
        } else {
          0.0
        }
      } else {
        @math.exp(-m + x * @math.ln(m) - log_gamma(x + 1.0))
      }
    },
  )
}

///|
/// EXPON.DIST、EXPONDIST。
/// 指数分布
fn impl_expon_dist(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let a = (i : Int32) => num_arg(args, i, ctx)
  let flag = (i : Int32) => bool_arg(args, i, ctx)
  num(
    {
      check_argc(args, 3, 3)
      let x = nonneg(a(0))
      let l = positive_param(a(1))
      if flag(2) {
        -@math.expm1(-l * x)
      } else {
        l * @math.exp(-l * x)
      }
    },
  )
}

///|
/// GAMMALN、GAMMALN.PRECISE。
fn impl_gammaln(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let a = (i : Int32) => num_arg(args, i, ctx)
  num(
    {
      check_argc(args, 1, 1)
      let x = a(0)
      if x <= 0.0 {
        raise Fail(Num)
      }
      log_gamma(x)
    },
  )
}

///|
/// GAMMA.DIST、GAMMADIST。
fn impl_gamma_dist(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let a = (i : Int32) => num_arg(args, i, ctx)
  let flag = (i : Int32) => bool_arg(args, i, ctx)
  num(
    {
      check_argc(args, 4, 4)
      let x = nonneg(a(0))
      let al = positive_param(a(1))
      let be = positive_param(a(2))
      if flag(3) {
        gamma_p(al, x / be)
      } else {
        gamma_pdf(x, al, be)
      }
    },
  )
}

///|
/// GAMMA.INV、GAMMAINV。
fn impl_gamma_inv(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let a = (i : Int32) => num_arg(args, i, ctx)
  num(
    {
      check_argc(args, 3, 3)
      let p = prob(a(0))
      let al = positive_param(a(1))
      let be = positive_param(a(2))
      gamma_inv(p, al, be)
    },
  )
}

///|
/// BETA.DIST、BETADIST。
/// ベータ分布
fn impl_beta_dist(
  name : String,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let a = (i : Int32) => num_arg(args, i, ctx)
  let flag = (i : Int32) => bool_arg(args, i, ctx)
  num(
    {
      let legacy = name == "BETADIST"
      if legacy {
        check_argc(args, 3, 5)
      } else {
        check_argc(args, 4, 6)
      }
      let x = a(0)
      let al = positive_param(a(1))
      let be = positive_param(a(2))
      let cum = legacy || flag(3)
      let from = if legacy { 3 } else { 4 }
      let lo = opt_num(args, from, 0.0, ctx)
      let hi = opt_num(args, from + 1, 1.0, ctx)
      if x < lo || x > hi || lo == hi {
        raise Fail(Num)
      }
      let z = (x - lo) / (hi - lo)
      if cum {
        beta_i(z, al, be)
      } else {
        @math.exp(
          (al - 1.0) * @math.ln(z) +
          (be - 1.0) * @math.ln(1.0 - z) -
          log_beta(al, be),
        ) /
        (hi - lo)
      }
    },
  )
}

///|
/// BETA.INV、BETAINV。
fn impl_beta_inv(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let a = (i : Int32) => num_arg(args, i, ctx)
  num(
    {
      check_argc(args, 3, 5)
      let p = a(0)
      let al = positive_param(a(1))
      let be = positive_param(a(2))
      let lo = opt_num(args, 3, 0.0, ctx)
      let hi = opt_num(args, 4, 1.0, ctx)
      if p <= 0.0 || p > 1.0 || lo >= hi {
        raise Fail(Num)
      }
      let z = if p == 1.0 {
        1.0
      } else {
        solve_increasing(z => beta_i(z, al, be), p, lo=0.0, hi=1.0)
      }
      lo + z * (hi - lo)
    },
  )
}

///|
/// F.DIST.RT、FDIST。
fn impl_f_dist_rt(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let a = (i : Int32) => num_arg(args, i, ctx)
  num(
    {
      check_argc(args, 3, 3)
      let x = nonneg(a(0))
      f_rt(x, f_df(a(1), true), f_df(a(2), true))
    },
  )
}

///|
/// F.INV.RT、FINV。
fn impl_f_inv_rt(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let a = (i : Int32) => num_arg(args, i, ctx)
  num(
    {
      check_argc(args, 3, 3)
      let p = prob(a(0))
      let d1 = f_df(a(1), true)
      let d2 = f_df(a(2), true)
      if p == 1.0 {
        0.0
      } else if p == 0.0 {
        // 右側の確率が 0 になる値は無限大
        raise Fail(Num)
      } else {
        solve_increasing(x => -f_rt(x, d1, d2), -p, lo=0.0, hi=1.0)
      }
    },
  )
}

///|
/// LOGNORM.DIST、LOGNORMDIST。
/// 対数正規分布
fn impl_lognorm_dist(
  name : String,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let a = (i : Int32) => num_arg(args, i, ctx)
  let flag = (i : Int32) => bool_arg(args, i, ctx)
  num(
    {
      let legacy = name == "LOGNORMDIST"
      check_argc(args, if legacy { 3 } else { 4 }, if legacy { 3 } else { 4 })
      let x = a(0)
      let m = a(1)
      let sd = a(2)
      if x <= 0.0 || sd <= 0.0 {
        raise Fail(Num)
      }
      let z = (@math.ln(x) - m) / sd
      if legacy || flag(3) {
        norm_cdf(z)
      } else {
        norm_pdf(z) / (x * sd)
      }
    },
  )
}

///|
/// LOGNORM.INV、LOGINV。
fn impl_lognorm_inv(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let a = (i : Int32) => num_arg(args, i, ctx)
  num(
    {
      check_argc(args, 3, 3)
      let p = a(0)
      let m = a(1)
      let sd = a(2)
      if sd <= 0.0 {
        raise Fail(Num)
      }
      @math.exp(m + sd * norm_inv(p))
    },
  )
}

///|
/// WEIBULL.DIST、WEIBULL。
/// ワイブル分布
fn impl_weibull_dist(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let a = (i : Int32) => num_arg(args, i, ctx)
  let flag = (i : Int32) => bool_arg(args, i, ctx)
  num(
    {
      check_argc(args, 4, 4)
      let x = nonneg(a(0))
      let al = positive_param(a(1))
      let be = positive_param(a(2))
      let r = @math.pow(x / be, al)
      if flag(3) {
        -@math.expm1(-r)
      } else {
        al / be * @math.pow(x / be, al - 1.0) * @math.exp(-r)
      }
    },
  )
}

///|
/// HYPGEOM.DIST、HYPGEOMDIST。
/// 超幾何分布
fn impl_hypgeom_dist(
  name : String,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let a = (i : Int32) => num_arg(args, i, ctx)
  let flag = (i : Int32) => bool_arg(args, i, ctx)
  num(
    {
      let legacy = name == "HYPGEOMDIST"
      check_argc(args, if legacy { 4 } else { 5 }, if legacy { 4 } else { 5 })
      let s = trunc_num(a(0))
      let n = trunc_num(a(1))
      let m = trunc_num(a(2))
      let total = trunc_num(a(3))
      let low = @cmp.maximum(0.0, n - total + m)
      // 0 の引数を受け付け、s が下限より小さければ確率 0 を返す。根拠は Excel が保存した値（HYPGEOMDIST(0,0,0,0) と
      // HYPGEOMDIST(0,0,4,4) が 1、HYPGEOMDIST(0,2,3,3) が 0）。文書の「number_sample <= 0 は #NUM!」「sample_s が
      // 下限より小さければ #NUM!」と食い違うので、保存値に合わせた
      if total < 0.0 ||
        n < 0.0 ||
        n > total ||
        m < 0.0 ||
        m > total ||
        s < 0.0 ||
        s > @cmp.minimum(n, m) {
        raise Fail(Num)
      }
      if s < low {
        return Scalar(Number(0.0))
      }
      if !legacy && flag(4) {
        let mut sum = 0.0
        let mut k = low
        while k <= s {
          sum += hypgeom_pmf(k, n, m, total)
          k += 1.0
        }
        @cmp.minimum(sum, 1.0)
      } else {
        // 対数ガンマの誤差で 1 を少し超えることがある（HYPGEOMDIST(0,0,0,0) は 1.0000000000000009）
        @cmp.minimum(hypgeom_pmf(s, n, m, total), 1.0)
      }
    },
  )
}

///|
/// NEGBINOM.DIST、NEGBINOMDIST。
/// 負の二項分布
fn impl_negbinom_dist(
  name : String,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let a = (i : Int32) => num_arg(args, i, ctx)
  let flag = (i : Int32) => bool_arg(args, i, ctx)
  num(
    {
      let legacy = name == "NEGBINOMDIST"
      check_argc(args, if legacy { 3 } else { 4 }, if legacy { 3 } else { 4 })
      let f = trunc_num(a(0))
      let s = trunc_num(a(1))
      let p = prob(a(2))
      if f < 0.0 || s < 1.0 {
        raise Fail(Num)
      }
      if !legacy && flag(3) {
        beta_i(p, s, f + 1.0)
      } else {
        @math.exp(log_combin(f + s - 1.0, f)) *
        @math.pow(p, s) *
        @math.pow(1.0 - p, f)
      }
    },
  )
}

///|
/// 0 以上でなければ #NUM!。
fn nonneg(x : Double) -> Double raise Fail {
  if x < 0.0 {
    raise Fail(Num)
  }
  x
}

///|
/// 0 より大きくなければ #NUM!。
fn positive_param(x : Double) -> Double raise Fail {
  if x <= 0.0 {
    raise Fail(Num)
  }
  x
}

///|
/// 0 以上 1 以下の確率。外なら #NUM!。
fn prob(p : Double) -> Double raise Fail {
  if p < 0.0 || p > 1.0 {
    raise Fail(Num)
  }
  p
}

///|
/// t 分布の自由度。切り捨てて、1 より小さければ #NUM!。
fn t_df(x : Double) -> Double raise Fail {
  let d = trunc_num(x)
  if d < 1.0 {
    raise Fail(Num)
  }
  d
}

///|
/// カイ二乗分布の自由度。切り捨てて、1 より小さいか 10^10 より大きければ #NUM!。
fn chisq_df(x : Double) -> Double raise Fail {
  let d = trunc_num(x)
  if d < 1.0 || d > 1.0e10 {
    raise Fail(Num)
  }
  d
}

///|
/// F 分布の自由度。切り捨てて、1 より小さければ #NUM!。右側の関数（F.DIST.RT など）は 10^10 以上も #NUM!。
fn f_df(x : Double, right : Bool) -> Double raise Fail {
  let d = trunc_num(x)
  if d < 1.0 || (right && d >= 1.0e10) {
    raise Fail(Num)
  }
  d
}

///|
/// ベータ関数の対数。
fn log_beta(a : Double, b : Double) -> Double {
  log_gamma(a) + log_gamma(b) - log_gamma(a + b)
}

///|
/// 組み合わせの数 C(n, k) の対数。
fn log_combin(n : Double, k : Double) -> Double {
  log_gamma(n + 1.0) - log_gamma(k + 1.0) - log_gamma(n - k + 1.0)
}

///|
/// t 分布の累積分布。
fn t_cdf(t : Double, df : Double) -> Double {
  let tail = 0.5 * beta_i(df / (df + t * t), df / 2.0, 0.5)
  if t > 0.0 {
    1.0 - tail
  } else {
    tail
  }
}

///|
fn t_pdf(t : Double, df : Double) -> Double {
  @math.exp(
    log_gamma((df + 1.0) / 2.0) -
    log_gamma(df / 2.0) -
    0.5 * @math.ln(df * @math.PI) -
    (df + 1.0) / 2.0 * @math.ln(1.0 + t * t / df),
  )
}

///|
/// t 分布の累積分布の逆関数（0 < p <= 1）。p が 1 なら無限大で #NUM!。
/// FIXME: 文書は p > 1 だけを #NUM! と書き、p = 1 の値を書かない。実機で確かめていない。
fn t_inv(p : Double, df : Double) -> Double raise Fail {
  if p == 1.0 {
    raise Fail(Num)
  }
  if p == 0.5 {
    return 0.0
  }
  solve_increasing(t => t_cdf(t, df), p, lo=-1.0, hi=1.0, from_minus=true)
}

///|
/// 形 shape、尺度 scale のガンマ分布の確率密度。
fn gamma_pdf(x : Double, shape : Double, scale : Double) -> Double raise Fail {
  if x == 0.0 {
    return if shape < 1.0 {
      raise Fail(Num)
    } else if shape == 1.0 {
      1.0 / scale
    } else {
      0.0
    }
  }
  @math.exp(
    (shape - 1.0) * @math.ln(x) -
    x / scale -
    log_gamma(shape) -
    shape * @math.ln(scale),
  )
}

///|
/// ガンマ分布の累積分布の逆関数（0 <= p <= 1）。p が 1 なら無限大で #NUM!。
fn gamma_inv(p : Double, shape : Double, scale : Double) -> Double raise Fail {
  if p == 0.0 {
    return 0.0
  }
  if p == 1.0 {
    raise Fail(Num)
  }
  scale * solve_increasing(x => gamma_p(shape, x), p, lo=0.0, hi=shape + 1.0)
}

///|
/// 二項分布の確率。
fn binom_pmf(k : Double, n : Double, p : Double) -> Double {
  if p == 0.0 {
    return if k == 0.0 { 1.0 } else { 0.0 }
  }
  if p == 1.0 {
    return if k == n { 1.0 } else { 0.0 }
  }
  @math.exp(log_combin(n, k) + k * @math.ln(p) + (n - k) * @math.ln(1.0 - p))
}

///|
/// 二項分布の累積分布 P(X <= k) = I_{1-p}(n-k, k+1)。
fn binom_cdf(k : Double, n : Double, p : Double) -> Double {
  if k >= n {
    1.0
  } else {
    beta_i(1.0 - p, n - k, k + 1.0)
  }
}

///|
/// 累積分布が alpha 以上になる最小の k。累積分布は k について増えるので二分法で探す。
fn binom_inv(n : Double, p : Double, alpha : Double) -> Double {
  let mut lo = -1.0
  let mut hi = n
  while hi - lo > 1.0 {
    let mid = ((lo + hi) / 2.0).floor()
    if binom_cdf(mid, n, p) >= alpha {
      hi = mid
    } else {
      lo = mid
    }
  }
  hi
}

///|
/// F 分布の累積分布。
fn f_cdf(x : Double, d1 : Double, d2 : Double) -> Double {
  beta_i(d1 * x / (d1 * x + d2), d1 / 2.0, d2 / 2.0)
}

///|
/// F 分布の右側の確率 P(F > x)。
fn f_rt(x : Double, d1 : Double, d2 : Double) -> Double {
  beta_i(d2 / (d2 + d1 * x), d2 / 2.0, d1 / 2.0)
}

///|
/// 超幾何分布の確率。
fn hypgeom_pmf(s : Double, n : Double, m : Double, total : Double) -> Double {
  @math.exp(
    log_combin(m, s) + log_combin(total - m, n - s) - log_combin(total, n),
  )
}
