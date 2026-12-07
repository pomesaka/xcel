///|
/// 推定と検定の関数（信頼区間、F 検定、t 検定、z 検定、カイ二乗検定）と、Fisher の変換、GAUSS、PHI、PROB。

///|
/// hypothesis.mbt の関数の仕様。
fn hypothesis_specs() -> Array[FnSpec] {
  [
    // 根拠: FISHER の文書「x <= -1 か x >= 1 なら #NUM!。FISHER = 1/2 · ln((1+x)/(1-x))」
    spec(
      "FISHER",
      Documented(["x"]),
      Native((args, ctx) => {
        let a = (i : Int32) => num_arg(args, i, ctx)
        num(
          {
            check_argc(args, 1, 1)
            let x = a(0)
            if x <= -1.0 || x >= 1.0 {
              raise Fail(Num)
            }
            0.5 * @math.ln((1.0 + x) / (1.0 - x))
          },
        )
      }),
    ),
    // 根拠: FISHERINV の文書「y = FISHER(x) なら FISHERINV(y) = x。FISHERINV = (e^(2y) - 1)/(e^(2y) + 1)」
    spec(
      "FISHERINV",
      Documented(["y"]),
      Native((args, ctx) => {
        let a = (i : Int32) => num_arg(args, i, ctx)
        num(
          {
            check_argc(args, 1, 1)
            let y = a(0)
            let e2 = @math.exp(2.0 * y)
            if e2.is_inf() {
              1.0
            } else {
              (e2 - 1.0) / (e2 + 1.0)
            }
          },
        )
      }),
    ),
    // 根拠: GAUSS の文書「標準正規分布の平均から z 標準偏差までの確率。NORM.S.DIST(z,TRUE) - 0.5」
    spec(
      "GAUSS",
      Documented(["z"]),
      Native((args, ctx) => {
        let a = (i : Int32) => num_arg(args, i, ctx)
        num(
          {
            check_argc(args, 1, 1)
            norm_cdf(a(0)) - 0.5
          },
        )
      }),
      prefix=Xlfn,
    ),
    // 根拠: PHI の文書「標準正規分布の密度の値」
    spec(
      "PHI",
      Documented(["x"]),
      Native((args, ctx) => {
        let a = (i : Int32) => num_arg(args, i, ctx)
        num(
          {
            check_argc(args, 1, 1)
            norm_pdf(a(0))
          },
        )
      }),
      prefix=Xlfn,
    ),
    spec(
      "CONFIDENCE.NORM",
      Documented(["alpha", "standard_dev", "size"]),
      by_name("CONFIDENCE.NORM", impl_confidence_norm),
      prefix=Xlfn,
    ),
    spec(
      "CONFIDENCE",
      Documented(["alpha", "standard_dev", "size"]),
      by_name("CONFIDENCE", impl_confidence_norm),
    ),
    spec(
      "CONFIDENCE.T",
      Documented(["alpha", "standard_dev", "size"]),
      by_name("CONFIDENCE.T", impl_confidence_norm),
      prefix=Xlfn,
    ),
    spec(
      "F.TEST",
      Documented(["array1", "array2"]),
      Native(impl_f_test),
      prefix=Xlfn,
    ),
    spec("FTEST", Documented(["array1", "array2"]), Native(impl_f_test)),
    spec(
      "T.TEST",
      Documented(["array1", "array2", "tails", "type"]),
      Native(impl_t_test),
      prefix=Xlfn,
    ),
    spec(
      "TTEST",
      Documented(["array1", "array2", "tails", "type"]),
      Native(impl_t_test),
    ),
    spec(
      "Z.TEST",
      Documented(["array", "x", "[sigma]"]),
      Native(impl_z_test),
      prefix=Xlfn,
    ),
    spec("ZTEST", Documented(["array", "x", "[sigma]"]), Native(impl_z_test)),
    spec(
      "CHISQ.TEST",
      Documented(["actual_range", "expected_range"]),
      Native(impl_chisq_test),
      prefix=Xlfn,
    ),
    spec(
      "CHITEST",
      Documented(["actual_range", "expected_range"]),
      Native(impl_chisq_test),
    ),
    // 根拠: PROB の文書「upper_limit を省けば lower_limit に等しい確率。数が違えば #N/A」と、[MS-OI29500] の PROB の節
    // 「確率の和が 1 でなければ #NUM!。確率の値が 0 以下や 1 より大きくてもよい」（文書は 0 以下と 1 超を #NUM! と書くが、
    // Office の振る舞いを書いた [MS-OI29500] に合わせた）
    // FIXME: 和が 1 かの比べ方（丸めの許し）は文書に無い。1e-12 まで許した
    // FIXME: 文書（https://support.microsoft.com/en-us/excel/functions/prob-function、2026-12-07 に読んだ）は
    // lower_limit を Optional とするが、本体は 3 個から受ける。2 個の式を Excel がどう計算するかは確かめていない
    spec(
      "PROB",
      Documented(["x_range", "prob_range", "[lower_limit]", "[upper_limit]"]),
      Native((args, ctx) => {
        let a = (i : Int32) => num_arg(args, i, ctx)
        num(
          {
            check_argc(args, 3, 4)
            let xs = flat_values(args, 0, ctx)
            let ps = flat_values(args, 1, ctx)
            if xs.length() != ps.length() {
              raise Fail(NA)
            }
            let lower = a(2)
            let upper = if absent(args, 3) { lower } else { a(3) }
            let mut total = 0.0
            let mut hit = 0.0
            for i, x in xs {
              if ps[i] is Number(p) {
                total += p
                if x is Number(v) && v >= lower && v <= upper {
                  hit += p
                }
              }
            }
            if (total - 1.0).abs() > 1.0e-12 {
              raise Fail(Num)
            }
            hit
          },
        )
      }),
    ),
  ]
}

///|
/// CONFIDENCE.NORM、CONFIDENCE、CONFIDENCE.T。
/// 根拠: CONFIDENCE.NORM と CONFIDENCE.T の文書「alpha <= 0 か >= 1、standard_dev <= 0、size < 1 なら #NUM!。
/// size は切り捨てる」。区間の半分の幅は、臨界値 × standard_dev / √size
fn impl_confidence_norm(
  name : String,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let a = (i : Int32) => num_arg(args, i, ctx)
  num(
    {
      check_argc(args, 3, 3)
      let alpha = a(0)
      let sd = a(1)
      let size = trunc_num(a(2))
      if alpha <= 0.0 || alpha >= 1.0 || sd <= 0.0 || size < 1.0 {
        raise Fail(Num)
      }
      let crit = if name == "CONFIDENCE.T" {
        // 根拠: CONFIDENCE.T の文書「size が 1 なら #DIV/0!」
        if size == 1.0 {
          raise Fail(Div0)
        }
        t_inv(1.0 - alpha / 2.0, size - 1.0)
      } else {
        norm_inv(1.0 - alpha / 2.0)
      }
      crit * sd / size.sqrt()
    },
  )
}

///|
/// F.TEST、FTEST。
/// 根拠: F.TEST の文書「文字、論理値、空のセルは無視する。どちらかの数が 2 つより少ないか、分散が 0 なら #DIV/0!。
/// 分散に差が無いことの両側の確率を返す」（https://support.microsoft.com/en-US/excel/functions/f-test-function）。
/// 両側の確率は、分散の比 F = s1²/s2² の F 分布での片側の確率の小さい方を 2 倍した値（文書に式は無い）
fn impl_f_test(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  num(
    {
      check_argc(args, 2, 2)
      let xs = numbers_skipping_null(args, 0, ctx)
      let ys = numbers_skipping_null(args, 1, ctx)
      let vx = variance(xs, sample=true)
      let vy = variance(ys, sample=true)
      if vx == 0.0 || vy == 0.0 {
        raise Fail(Div0)
      }
      let d1 = (xs.length() - 1).to_double()
      let d2 = (ys.length() - 1).to_double()
      let lower = f_cdf(vx / vy, d1, d2)
      2.0 * @cmp.minimum(lower, 1.0 - lower)
    },
  )
}

///|
/// T.TEST、TTEST。
/// 根拠: T.TEST の文書「tails と type は切り捨てる。tails が 1、2 でなければ #NUM!。対の検定で数が違えば #N/A。
/// 非負の t 統計量の、片側は大きい値が出る確率、両側はその 2 倍」と、[MS-OI29500] の TTEST の節「type が 1、2、3 でなければ #NUM!」
/// （https://support.microsoft.com/en-US/excel/functions/t-test-function）。
/// t 統計量と自由度は、文書に式が無いので、対の検定（差の平均 / 差の標準誤差、自由度 n-1）、等分散の 2 標本（合併した分散、
/// 自由度 n1+n2-2）、不等分散の 2 標本（Welch の t、自由度は Welch–Satterthwaite の式）の定義から書いた。
/// 対の検定は、組を前から見て、array1 の要素がエラーならそれを、でなければ array2 の要素のエラーを返す。ただし組の
/// エラーが #NULL! ならエラーとみなさず、数でない組として除く（pair_error）。
/// FIXME: type 3 の自由度を丸めるか、要素が足りないときのエラー、type 2 と 3 の要素のエラーの先後は確かめていない
fn impl_t_test(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let a = (i : Int32) => num_arg(args, i, ctx)
  num(
    {
      check_argc(args, 4, 4)
      let tails = int_trunc(a(2))
      let kind = int_trunc(a(3))
      if !(tails is (1 | 2)) || !(kind is (1 | 2 | 3)) {
        raise Fail(Num)
      }
      let (t, df) = if kind == 1 {
        let xs = flat_values(args, 0, ctx)
        let ys = flat_values(args, 1, ctx)
        if xs.length() != ys.length() {
          raise Fail(NA)
        }
        let diffs = []
        for i, x in xs {
          if pair_error(x, ys[i]) is Some(e) {
            raise Fail(e)
          }
          if (x, ys[i]) is (Number(p), Number(q)) {
            diffs.push(p - q)
          }
        }
        let n = diffs.length().to_double()
        let sd = variance(diffs, sample=true).sqrt()
        if sd == 0.0 {
          raise Fail(Div0)
        }
        (mean(diffs) / (sd / n.sqrt()), n - 1.0)
      } else {
        let xs = numbers_of([args[0]], ctx)
        let ys = numbers_of([args[1]], ctx)
        let n1 = xs.length().to_double()
        let n2 = ys.length().to_double()
        let v1 = variance(xs, sample=true)
        let v2 = variance(ys, sample=true)
        let gap = mean(xs) - mean(ys)
        if kind == 2 {
          let pooled = ((n1 - 1.0) * v1 + (n2 - 1.0) * v2) / (n1 + n2 - 2.0)
          let se = (pooled * (1.0 / n1 + 1.0 / n2)).sqrt()
          if se == 0.0 {
            raise Fail(Div0)
          }
          (gap / se, n1 + n2 - 2.0)
        } else {
          let q1 = v1 / n1
          let q2 = v2 / n2
          if q1 + q2 == 0.0 {
            raise Fail(Div0)
          }
          let df = (q1 + q2) *
            (q1 + q2) /
            (q1 * q1 / (n1 - 1.0) + q2 * q2 / (n2 - 1.0))
          (gap / (q1 + q2).sqrt(), df)
        }
      }
      let one = 1.0 - t_cdf(t.abs(), df)
      one * tails.to_double()
    },
  )
}

///|
/// Z.TEST、ZTEST。
/// 根拠: Z.TEST の文書の式「1 - NORM.S.DIST((AVERAGE(array) - x) / (sigma/√n), TRUE)。sigma を省けば STDEV.S(array)。
/// array が空なら #N/A」と、[MS-OI29500] の ZTEST の節「sigma <= 0 なら #NUM!」
/// （https://support.microsoft.com/en-US/excel/functions/z-test-function）
/// x、sigma、array の順に読み、先に出たエラーを返す。根拠: Excel が保存した値（formulas のコーパス）。
/// array が #VALUE! を含み x が #N/A なら #N/A、array が #DIV/0! を含み sigma が #NAME? なら #NAME? だった。
/// FIXME: sigma <= 0 の #NUM! と array のエラーの先後は確かめていない。いまは #NUM! が先
fn impl_z_test(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let a = (i : Int32) => num_arg(args, i, ctx)
  num(
    {
      check_argc(args, 2, 3)
      let x = a(1)
      let given = if absent(args, 2) {
        None
      } else {
        let s = a(2)
        if s <= 0.0 {
          raise Fail(Num)
        }
        Some(s)
      }
      let xs = numbers_of([args[0]], ctx)
      if xs.length() == 0 {
        raise Fail(NA)
      }
      let sigma = match given {
        Some(s) => s
        None => variance(xs, sample=true).sqrt()
      }
      if sigma == 0.0 {
        raise Fail(Div0)
      }
      1.0 - norm_cdf((mean(xs) - x) / (sigma / xs.length().to_double().sqrt()))
    },
  )
}

///|
/// CHISQ.TEST、CHITEST。
/// 根拠: CHISQ.TEST の文書「χ² = ΣΣ (A - E)²/E。数が違えば #N/A。自由度は r > 1 かつ c > 1 なら (r-1)(c-1)、
/// 1 行なら c-1、1 列なら r-1。r = c = 1 は #N/A」（https://support.microsoft.com/en-US/excel/functions/chisq-test-function）。
/// 数でない要素の組は除く。actual の要素のエラー、expected の要素のエラーの順に返し、#NULL! はエラーとみなさない。
/// 数の組が 1 つも無ければ #DIV/0!。根拠: Excel が保存した値（formulas のコーパス）。actual が #VALUE! を、expected が
/// #N/A を含めば #VALUE!、actual が #NULL!、#NUM! を含めば #NUM!、数の組の無い並びは #DIV/0! だった。
/// FIXME: E が 0 の組の #DIV/0! は、文書に無く、確かめていない
fn impl_chisq_test(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  num(
    {
      check_argc(args, 2, 2)
      let actual = grid_arg(args, 0, ctx)
      let expected = grid_arg(args, 1, ctx)
      let r = actual.length()
      let c = if r == 0 { 0 } else { actual[0].length() }
      let av = actual.iter().flat_map(row => row.iter()).collect()
      let ev = expected.iter().flat_map(row => row.iter()).collect()
      if av.length() != ev.length() || (r == 1 && c == 1) {
        raise Fail(NA)
      }
      for v in [..av, ..ev] {
        if v is Error(e) && e != Null {
          raise Fail(e)
        }
      }
      let mut chi = 0.0
      let mut seen = false
      for i, x in av {
        if (x, ev[i]) is (Number(p), Number(q)) {
          if q == 0.0 {
            raise Fail(Div0)
          }
          seen = true
          chi += (p - q) * (p - q) / q
        }
      }
      if !seen {
        raise Fail(Div0)
      }
      let df = if r > 1 && c > 1 {
        ((r - 1) * (c - 1)).to_double()
      } else if r == 1 {
        (c - 1).to_double()
      } else {
        (r - 1).to_double()
      }
      gamma_q(df / 2.0, chi / 2.0)
    },
  )
}

///|
/// 引数の範囲か配列の値を、行の順に並べる。
/// 対にして読む 2 つの並びの、i 番目の組のエラー。array1 の要素がエラーならそれ、でなければ array2 の要素のエラー。
/// その組のエラーが #NULL! なら None（数でない組として除く）。
/// 根拠: Excel が保存した T.TEST の対の検定の値（formulas のコーパス）。組 (TRUE, #N/A)、(#VALUE!, #DIV/0!) なら #N/A、
/// (#VALUE!, #DIV/0!)、(#N/A, #NAME?) なら #VALUE!、(#NULL!, #REF!)、(#NUM!, 数) なら #NUM! だった。
fn pair_error(x : @core.Value, y : @core.Value) -> @core.ErrorValue? {
  let e = match (x, y) {
    (Error(e), _) | (_, Error(e)) => e
    _ => return None
  }
  if e == Null {
    None
  } else {
    Some(e)
  }
}

///|
/// 範囲か配列の引数の数。数でない値は除き、エラー値はそのエラー。ただし #NULL! はエラーとみなさず除く。
/// 根拠: Excel が保存した F.TEST の値（formulas のコーパス）。array1 が #NULL!、#NUM! の並びなら #NUM! だった。
fn numbers_skipping_null(
  args : Array[Expr],
  i : Int32,
  ctx : Ctx,
) -> Array[Double] raise Fail {
  let xs = []
  for v in flat_values(args, i, ctx) {
    match v {
      Number(x) => xs.push(x)
      Error(Null) => ()
      Error(e) => raise Fail(e)
      _ => ()
    }
  }
  xs
}

///|
fn flat_values(
  args : Array[Expr],
  i : Int32,
  ctx : Ctx,
) -> Array[@core.Value] raise Fail {
  grid_arg(args, i, ctx).iter().flat_map(row => row.iter()).collect()
}
