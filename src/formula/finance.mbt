///|
/// 財務の関数（ローンと年金、正味現在価値と内部収益率、減価償却、利率の換算）。
/// 支払いの時期 type は、0 か省略なら期末、0 以外なら期首。

///|
/// finance.mbt の関数の仕様。
fn finance_specs() -> Array[FnSpec] {
  [
    // 根拠: PMT の文書（https://support.microsoft.com/en-us/office/pmt-function-0214da64-9a63-4996-bc20-214433fa6441）
    spec(
      "PMT",
      Documented(["rate", "nper", "pv", "[fv]", "[type]"]),
      Native((args, ctx) => {
        check_argc(args, 3, 5)
        num(
          pmt(
            num_arg(args, 0, ctx),
            num_arg(args, 1, ctx),
            num_arg(args, 2, ctx),
            opt_num(args, 3, 0.0, ctx),
            pay_type(args, 4, ctx),
          ),
        )
      }),
    ),
    // 根拠: FV の文書（https://support.microsoft.com/en-us/office/fv-function-2eef9f44-a084-4c61-bdd8-4fe4bb1b71b3）
    spec(
      "FV",
      Documented(["rate", "nper", "pmt", "[pv]", "[type]"]),
      Native((args, ctx) => {
        check_argc(args, 3, 5)
        num(
          fv(
            num_arg(args, 0, ctx),
            num_arg(args, 1, ctx),
            num_arg(args, 2, ctx),
            opt_num(args, 3, 0.0, ctx),
            pay_type(args, 4, ctx),
          ),
        )
      }),
    ),
    // 根拠: PV の文書（https://support.microsoft.com/en-us/office/pv-function-23879d31-0e02-4321-be01-da16e8168cbd）
    spec(
      "PV",
      Documented(["rate", "nper", "pmt", "[fv]", "[type]"]),
      Native((args, ctx) => {
        check_argc(args, 3, 5)
        let r = num_arg(args, 0, ctx)
        let n = num_arg(args, 1, ctx)
        let p = num_arg(args, 2, ctx)
        let f = opt_num(args, 3, 0.0, ctx)
        let t = pay_type(args, 4, ctx)
        if r == 0.0 {
          num(-(f + p * n))
        } else {
          let g = @math.pow(1.0 + r, n)
          num(-(f + p * (1.0 + r * t) * (g - 1.0) / r) / g)
        }
      }),
    ),
    // 根拠: NPER の文書（https://support.microsoft.com/en-us/office/nper-function-240535b5-6653-4d2d-bfcf-b6a38151d815）
    spec(
      "NPER",
      Documented(["rate", "pmt", "pv", "[fv]", "[type]"]),
      Native((args, ctx) => {
        check_argc(args, 3, 5)
        let r = num_arg(args, 0, ctx)
        let p = num_arg(args, 1, ctx)
        let v = num_arg(args, 2, ctx)
        let f = opt_num(args, 3, 0.0, ctx)
        let t = pay_type(args, 4, ctx)
        if r == 0.0 {
          if p == 0.0 {
            raise Fail(Div0)
          }
          num(-(v + f) / p)
        } else {
          let a = p * (1.0 + r * t)
          let x = (a - f * r) / (a + v * r)
          if x <= 0.0 || 1.0 + r <= 0.0 {
            raise Fail(Num)
          }
          num(@math.ln(x) / @math.ln(1.0 + r))
        }
      }),
    ),
    spec(
      "RATE",
      Documented(["nper", "pmt", "pv", "[fv]", "[type]", "[guess]"]),
      Native((args, ctx) => fn_rate(args, ctx)),
    ),
    spec(
      "IPMT",
      Documented(["rate", "per", "nper", "pv", "[fv]", "[type]"]),
      by_name("IPMT", impl_ipmt),
    ),
    spec(
      "PPMT",
      Documented(["rate", "per", "nper", "pv", "[fv]", "[type]"]),
      by_name("PPMT", impl_ipmt),
    ),
    spec(
      "CUMIPMT",
      Documented(["rate", "nper", "pv", "start_period", "end_period", "type"]),
      by_name("CUMIPMT", impl_cumipmt),
      toolpak=true,
    ),
    spec(
      "CUMPRINC",
      Documented(["rate", "nper", "pv", "start_period", "end_period", "type"]),
      by_name("CUMPRINC", impl_cumipmt),
      toolpak=true,
    ),
    // 根拠: NPV の文書。値の i 番目（1 から）を (1+rate)^i で割って足す
    // （https://support.microsoft.com/en-us/office/npv-function-8672cb67-2576-4d07-b67b-ac28acf2a568）。
    // FIXME: 直接の引数の空と論理値の扱いは、集計の関数（SUM）と同じにしている。文書の「空のセル、論理値も数える」と
    // 違いうるが、実機で確かめていない
    spec(
      "NPV",
      Documented(["rate", "value1", "[value2]", "..."]),
      Native((args, ctx) => {
        if args.length() < 2 {
          raise Fail(Value)
        }
        let r = num_arg(args, 0, ctx)
        if r == -1.0 {
          raise Fail(Div0)
        }
        let xs = numbers_of(args[1:].to_owned(), ctx)
        num(npv(r, xs))
      }),
    ),
    spec(
      "IRR",
      Documented(["values", "[guess]"]),
      Native((args, ctx) => fn_irr(args, ctx)),
    ),
    spec(
      "XNPV",
      Documented(["rate", "values", "dates"]),
      Native((args, ctx) => {
        check_argc(args, 3, 3)
        let r = num_arg(args, 0, ctx)
        let (vs, ds) = dated_values(args[1:].to_owned(), ctx)
        if r <= -1.0 {
          raise Fail(Num)
        }
        num(xnpv(r, vs, ds))
      }),
      toolpak=true,
    ),
    spec(
      "XIRR",
      Documented(["values", "dates", "[guess]"]),
      Native((args, ctx) => fn_xirr(args, ctx)),
      toolpak=true,
    ),
    // 根拠: MIRR の文書「正の値と負の値が 1 つずつ無ければ #DIV/0!」
    // （https://support.microsoft.com/en-us/office/mirr-function-b020f038-7492-4fb4-93c1-35c345b53524）
    spec(
      "MIRR",
      Documented(["values", "finance_rate", "reinvest_rate"]),
      Native((args, ctx) => {
        check_argc(args, 3, 3)
        let xs = numbers_of(args[0:1].to_owned(), ctx)
        let fr = num_arg(args, 1, ctx)
        let rr = num_arg(args, 2, ctx)
        let n = xs.length().to_double()
        let pos = xs.map(x => if x > 0.0 { x } else { 0.0 })
        let neg = xs.map(x => if x < 0.0 { x } else { 0.0 })
        let npv_neg = npv(fr, neg)
        let npv_pos = npv(rr, pos)
        if npv_neg == 0.0 || npv_pos == 0.0 || n < 2.0 {
          raise Fail(Div0)
        }
        num(
          @math.pow(
            -npv_pos * @math.pow(1.0 + rr, n) / (npv_neg * (1.0 + fr)),
            1.0 / (n - 1.0),
          ) -
          1.0,
        )
      }),
    ),
    // 根拠: SLN の文書（https://support.microsoft.com/en-us/office/sln-function-cdb666e5-c1c6-40a7-806a-e695edc2f1c8）
    spec(
      "SLN",
      Documented(["cost", "salvage", "life"]),
      Native((args, ctx) => {
        check_argc(args, 3, 3)
        let life = num_arg(args, 2, ctx)
        if life == 0.0 {
          raise Fail(Div0)
        }
        num((num_arg(args, 0, ctx) - num_arg(args, 1, ctx)) / life)
      }),
    ),
    // 根拠: SYD の文書（https://support.microsoft.com/en-us/office/syd-function-069f8106-b60b-4ca2-98e0-2a0f206bdb27）
    spec(
      "SYD",
      Documented(["cost", "salvage", "life", "per"]),
      Native((args, ctx) => {
        check_argc(args, 4, 4)
        let cost = num_arg(args, 0, ctx)
        let salvage = num_arg(args, 1, ctx)
        let life = num_arg(args, 2, ctx)
        let per = num_arg(args, 3, ctx)
        if life <= 0.0 || per <= 0.0 || per > life {
          raise Fail(Num)
        }
        num((cost - salvage) * (life - per + 1.0) * 2.0 / (life * (life + 1.0)))
      }),
    ),
    spec(
      "DDB",
      Documented(["cost", "salvage", "life", "period", "[factor]"]),
      Native((args, ctx) => fn_ddb(args, ctx)),
    ),
    spec(
      "DB",
      Documented(["cost", "salvage", "life", "period", "[month]"]),
      Native((args, ctx) => fn_db(args, ctx)),
    ),
    // 根拠: EFFECT の文書「npery は切り捨て、nominal_rate が 0 以下か npery が 1 より小さければ #NUM!」
    // （https://support.microsoft.com/en-us/office/effect-function-910d4e4c-79e2-4009-95e6-507e04f11bc4）
    spec(
      "EFFECT",
      Documented(["nominal_rate", "npery"]),
      Native((args, ctx) => {
        check_argc(args, 2, 2)
        let r = num_arg(args, 0, ctx)
        let p = num_arg(args, 1, ctx).floor()
        if r <= 0.0 || p < 1.0 {
          raise Fail(Num)
        }
        num(@math.pow(1.0 + r / p, p) - 1.0)
      }),
      toolpak=true,
    ),
    spec(
      "NOMINAL",
      Documented(["effect_rate", "npery"]),
      Native((args, ctx) => {
        check_argc(args, 2, 2)
        let r = num_arg(args, 0, ctx)
        let p = num_arg(args, 1, ctx).floor()
        if r <= 0.0 || p < 1.0 {
          raise Fail(Num)
        }
        num(p * (@math.pow(1.0 + r, 1.0 / p) - 1.0))
      }),
      toolpak=true,
    ),
    // 根拠: PDURATION の文書「引数が 0 以下なら #NUM!」
    // （https://support.microsoft.com/en-us/office/pduration-function-44f33460-5be5-4c90-b857-22308892adaf）
    spec(
      "PDURATION",
      Documented(["rate", "pv", "fv"]),
      Native((args, ctx) => {
        check_argc(args, 3, 3)
        let r = num_arg(args, 0, ctx)
        let p = num_arg(args, 1, ctx)
        let f = num_arg(args, 2, ctx)
        if r <= 0.0 || p <= 0.0 || f <= 0.0 {
          raise Fail(Num)
        }
        num((@math.ln(f) - @math.ln(p)) / @math.ln(1.0 + r))
      }),
      prefix=Xlfn,
    ),
    spec(
      "RRI",
      Documented(["nper", "pv", "fv"]),
      Native((args, ctx) => {
        check_argc(args, 3, 3)
        let n = num_arg(args, 0, ctx)
        let p = num_arg(args, 1, ctx)
        let f = num_arg(args, 2, ctx)
        if n <= 0.0 || p == 0.0 {
          raise Fail(Num)
        }
        num(@math.pow(f / p, 1.0 / n) - 1.0)
      }),
      prefix=Xlfn,
    ),
    spec(
      "ISPMT",
      Documented(["rate", "per", "nper", "pv"]),
      Native((args, ctx) => {
        check_argc(args, 4, 4)
        let r = num_arg(args, 0, ctx)
        let per = num_arg(args, 1, ctx)
        let n = num_arg(args, 2, ctx)
        let v = num_arg(args, 3, ctx)
        if n == 0.0 {
          raise Fail(Div0)
        }
        num(v * r * (per / n - 1.0))
      }),
    ),
    spec(
      "FVSCHEDULE",
      Documented(["principal", "schedule"]),
      Native((args, ctx) => {
        check_argc(args, 2, 2)
        let mut p = num_arg(args, 0, ctx)
        for r in numbers_of(args[1:2].to_owned(), ctx) {
          p *= 1.0 + r
        }
        num(p)
      }),
      toolpak=true,
    ),
    spec(
      "VDB",
      Documented([
        "cost", "salvage", "life", "start_period", "end_period", "[factor]", "[no_switch]",
      ]),
      Native((args, ctx) => fn_vdb(args, ctx)),
    ),
    spec(
      "DOLLARDE",
      Documented(["fractional_dollar", "fraction"]),
      by_name("DOLLARDE", impl_dollarde),
      toolpak=true,
    ),
    spec(
      "DOLLARFR",
      Documented(["decimal_dollar", "fraction"]),
      by_name("DOLLARFR", impl_dollarde),
      toolpak=true,
    ),
  ]
}

///|
/// IPMT、PPMT。
/// 根拠: IPMT の文書「per は 1 から nper の間でなければ #NUM!」
/// （https://support.microsoft.com/en-us/office/ipmt-function-5cce0ad6-8402-4a41-8d29-61a0b054cb6f）
fn impl_ipmt(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 4, 6)
  let r = num_arg(args, 0, ctx)
  let per = num_arg(args, 1, ctx)
  let n = num_arg(args, 2, ctx)
  let v = num_arg(args, 3, ctx)
  let f = opt_num(args, 4, 0.0, ctx)
  let t = pay_type(args, 5, ctx)
  if per < 1.0 || per > n {
    raise Fail(Num)
  }
  let i = ipmt(r, per, n, v, f, t)
  num(if name == "IPMT" { i } else { pmt(r, n, v, f, t) - i })
}

///|
/// CUMIPMT、CUMPRINC。
/// 根拠: CUMIPMT の文書「rate、nper、pv が 0 以下、start_period か end_period が 1 より小さい、
/// start_period が end_period より大きい、type が 0 と 1 のほかなら #NUM!」
/// （https://support.microsoft.com/en-us/office/cumipmt-function-61067bb0-9016-427d-b95b-1a752af0e606）
fn impl_cumipmt(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 6, 6)
  let r = num_arg(args, 0, ctx)
  let n = num_arg(args, 1, ctx)
  let v = num_arg(args, 2, ctx)
  let first = num_arg(args, 3, ctx).floor()
  let last = num_arg(args, 4, ctx).floor()
  let t = num_arg(args, 5, ctx)
  if r <= 0.0 ||
    n <= 0.0 ||
    v <= 0.0 ||
    first < 1.0 ||
    last < 1.0 ||
    first > last ||
    last > n ||
    (t != 0.0 && t != 1.0) {
    raise Fail(Num)
  }
  let p = pmt(r, n, v, 0.0, t)
  let mut s = 0.0
  for k = first; k <= last; k = k + 1.0 {
    let i = ipmt(r, k, n, v, 0.0, t)
    s += if name == "CUMIPMT" { i } else { p - i }
  }
  num(s)
}

///|
/// DOLLARDE、DOLLARFR。
fn impl_dollarde(
  name : String,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  check_argc(args, 2, 2)
  num(
    dollar_fraction(
      name == "DOLLARDE",
      num_arg(args, 0, ctx),
      num_arg(args, 1, ctx),
    ),
  )
}

///|
/// 支払いの時期。省くか 0 なら期末（0）、ほかは期首（1）。
fn pay_type(args : Array[Expr], i : Int32, ctx : Ctx) -> Double raise Fail {
  if opt_num(args, i, 0.0, ctx) == 0.0 {
    0.0
  } else {
    1.0
  }
}

///|
fn pmt(
  r : Double,
  n : Double,
  v : Double,
  f : Double,
  t : Double,
) -> Double raise Fail {
  if n == 0.0 {
    raise Fail(Num)
  }
  if r == 0.0 {
    return -(v + f) / n
  }
  let g = @math.pow(1.0 + r, n)
  -(r * (v * g + f)) / ((1.0 + r * t) * (g - 1.0))
}

///|
fn fv(r : Double, n : Double, p : Double, v : Double, t : Double) -> Double {
  if r == 0.0 {
    return -(v + p * n)
  }
  let g = @math.pow(1.0 + r, n)
  -(v * g + p * (1.0 + r * t) * (g - 1.0) / r)
}

///|
/// per 期目の利息。期首払いの 1 期目は 0。
fn ipmt(
  r : Double,
  per : Double,
  n : Double,
  v : Double,
  f : Double,
  t : Double,
) -> Double raise Fail {
  if t == 1.0 && per == 1.0 {
    return 0.0
  }
  let p = pmt(r, n, v, f, t)
  let i = fv(r, per - 1.0, p, v, t) * r
  if t == 1.0 {
    i / (1.0 + r)
  } else {
    i
  }
}

///|
/// RATE(nper, pmt, pv, [fv], [type], [guess])。ニュートン法で解く。
/// 根拠: RATE の文書「guess を省くと 10%。20 回で 0.0000001 に収まらなければ #NUM!」
/// （https://support.microsoft.com/en-us/office/rate-function-9f665657-4a7e-4bb7-a030-83fc59e748ce）。
fn fn_rate(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 3, 6)
  let n = num_arg(args, 0, ctx)
  let p = num_arg(args, 1, ctx)
  let v = num_arg(args, 2, ctx)
  let f = opt_num(args, 3, 0.0, ctx)
  let t = pay_type(args, 4, ctx)
  let mut r = opt_num(args, 5, 0.1, ctx)
  if n <= 0.0 {
    raise Fail(Num)
  }
  // f(r) = v(1+r)^n + p(1+rt)((1+r)^n-1)/r + f
  let value = (r : Double) => {
    if r == 0.0 {
      v + p * n + f
    } else {
      let g = @math.pow(1.0 + r, n)
      v * g + p * (1.0 + r * t) * (g - 1.0) / r + f
    }
  }
  for _ in 0..<20 {
    // 傾きは中心差分で求める（r = 0 の近くで式が割り切れないため）
    let h = @cmp.maximum(r.abs() * 1.0e-6, 1.0e-10)
    let d = (value(r + h) - value(r - h)) / (2.0 * h)
    if d == 0.0 || d.is_nan() {
      raise Fail(Num)
    }
    let next = r - value(r) / d
    if (next - r).abs() < 1.0e-7 {
      // 収まったら、もう 1 度だけ詰めて桁を揃える
      let d2 = (value(next + h) - value(next - h)) / (2.0 * h)
      return num(if d2 == 0.0 { next } else { next - value(next) / d2 })
    }
    r = next
  }
  raise Fail(Num)
}

///|
fn npv(r : Double, xs : Array[Double]) -> Double {
  let mut s = 0.0
  let mut d = 1.0
  for x in xs {
    d *= 1.0 + r
    s += x / d
  }
  s
}

///|
/// IRR(values, [guess])。正の値と負の値が要る。
/// 根拠: IRR の文書「正の値と負の値を 1 つずつ含む。guess を省くと 10%。20 回で 0.00001% に収まらなければ #NUM!」
/// （https://support.microsoft.com/en-us/office/irr-function-64925eaa-9988-495b-b290-3ad0c163c1bc）。
/// guess を values より先に読み、values の中のエラー値は、そのエラーでなく #VALUE! にする。根拠: Excel が保存した値
/// （formulas のコーパス）。values が #N/A、#DIV/0! などを含む IRR はどれも #VALUE!、guess が数に読めない文字なら、
/// 正の値の無い values でも #VALUE! だった。
fn fn_irr(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 2)
  let mut r = opt_num(args, 1, 0.1, ctx)
  let xs = numbers_of(args[0:1].to_owned(), ctx) catch {
    Fail(_) => raise Fail(Value)
    e => raise e
  }
  if !xs.iter().any(x => x > 0.0) || !xs.iter().any(x => x < 0.0) {
    raise Fail(Num)
  }
  for _ in 0..<20 {
    if r <= -1.0 {
      raise Fail(Num)
    }
    // NPV（0 期目から）と、r での傾き
    let mut f = 0.0
    let mut d = 0.0
    for i, x in xs {
      let k = i.to_double()
      f += x / @math.pow(1.0 + r, k)
      d += -k * x / @math.pow(1.0 + r, k + 1.0)
    }
    if d == 0.0 {
      raise Fail(Num)
    }
    let next = r - f / d
    if (next - r).abs() < 1.0e-7 {
      return num(next)
    }
    r = next
  }
  raise Fail(Num)
}

///|
/// 値と日付の組（引数の 0 と 1）。数が違えば #NUM!、日付が最初の日付より前なら #NUM!。
/// 根拠: XNPV の文書（https://support.microsoft.com/en-us/office/xnpv-function-1b42bbf6-370f-4532-a0eb-d67c16b664b7）。
fn dated_values(
  args : Array[Expr],
  ctx : Ctx,
) -> (Array[Double], Array[Double]) raise Fail {
  let vs = grid_arg(args, 0, ctx).iter().flat_map(r => r.iter()).collect()
  let ds = grid_arg(args, 1, ctx).iter().flat_map(r => r.iter()).collect()
  if vs.length() != ds.length() || vs.length() == 0 {
    raise Fail(Num)
  }
  let xs = vs.map(v => to_number(need(v), ctx))
  let days = ds.map(d => to_number(need(d), ctx).floor())
  if days.iter().any(d => d < days[0]) {
    raise Fail(Num)
  }
  (xs, days)
}

///|
fn xnpv(r : Double, vs : Array[Double], ds : Array[Double]) -> Double {
  let mut s = 0.0
  for i, v in vs {
    s += v / @math.pow(1.0 + r, (ds[i] - ds[0]) / 365.0)
  }
  s
}

///|
/// XIRR(values, dates, [guess])。
/// 根拠: XIRR の文書「guess を省くと 10%。100 回で 0.000001% に収まらなければ #NUM!」
/// （https://support.microsoft.com/en-us/office/xirr-function-de1242ec-6477-445b-b11b-a303ad9adc9d）。
/// Excelと違う所: 文書の例の 0.373362535 に対し、xcel は根を詰めて 0.3733625335 を返す（9 桁目が違う）。
fn fn_xirr(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 3)
  let (vs, ds) = dated_values(args, ctx)
  if !vs.iter().any(x => x > 0.0) || !vs.iter().any(x => x < 0.0) {
    raise Fail(Num)
  }
  let mut r = opt_num(args, 2, 0.1, ctx)
  for _ in 0..<100 {
    if r <= -1.0 {
      raise Fail(Num)
    }
    let mut f = 0.0
    let mut d = 0.0
    for i, v in vs {
      let k = (ds[i] - ds[0]) / 365.0
      f += v / @math.pow(1.0 + r, k)
      d += -k * v / @math.pow(1.0 + r, k + 1.0)
    }
    if d == 0.0 {
      raise Fail(Num)
    }
    let next = r - f / d
    if (next - r).abs() < 1.0e-8 {
      return num(next)
    }
    r = next
  }
  raise Fail(Num)
}

///|
/// DDB(cost, salvage, life, period, [factor])。倍率法。帳簿価額が salvage を下回らないように、その期の額を減らす。
/// 根拠: DDB の文書「factor を省くと 2。引数はどれも正の数」
/// （https://support.microsoft.com/en-us/office/ddb-function-519a7a37-8772-4c96-85c0-ed2c209717a5）。
fn fn_ddb(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 4, 5)
  let cost = num_arg(args, 0, ctx)
  let salvage = num_arg(args, 1, ctx)
  let life = num_arg(args, 2, ctx)
  let period = num_arg(args, 3, ctx)
  let factor = opt_num(args, 4, 2.0, ctx)
  if cost < 0.0 ||
    salvage < 0.0 ||
    life <= 0.0 ||
    period <= 0.0 ||
    factor <= 0.0 ||
    period > life {
    raise Fail(Num)
  }
  let mut prior = 0.0
  let mut d = 0.0
  let mut k = 1.0
  while k <= period.ceil() {
    d = @cmp.maximum(
      0.0,
      @cmp.minimum((cost - prior) * (factor / life), cost - salvage - prior),
    )
    prior += d
    k += 1.0
  }
  num(d)
}

///|
/// DB(cost, salvage, life, period, [month])。定率法。率は 1-(salvage/cost)^(1/life) を小数 3 桁に丸める。
/// 1 期目は month か月分、life+1 期目は残りの 12-month か月分。
/// 根拠: DB の文書（https://support.microsoft.com/en-us/office/db-function-354e7d28-5f93-4ff1-8a52-eb4ee549d9d7）。
fn fn_db(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 4, 5)
  let cost = num_arg(args, 0, ctx)
  let salvage = num_arg(args, 1, ctx)
  let life = num_arg(args, 2, ctx)
  let period = num_arg(args, 3, ctx).floor()
  let month = opt_num(args, 4, 12.0, ctx).floor()
  if cost < 0.0 ||
    salvage < 0.0 ||
    life <= 0.0 ||
    period < 1.0 ||
    month < 1.0 ||
    month > 12.0 ||
    period > life + (if month == 12.0 { 0.0 } else { 1.0 }) {
    raise Fail(Num)
  }
  if cost == 0.0 {
    return num(0.0)
  }
  let rate = round_digits(
    "ROUND",
    1.0 - @math.pow(salvage / cost, 1.0 / life),
    3,
  )
  let mut prior = 0.0
  let mut d = 0.0
  let mut k = 1.0
  while k <= period {
    d = if k == 1.0 {
      cost * rate * month / 12.0
    } else if k == life + 1.0 {
      (cost - prior) * rate * (12.0 - month) / 12.0
    } else {
      (cost - prior) * rate
    }
    prior += d
    k += 1.0
  }
  num(d)
}

///|
/// DOLLARDE(fractional_dollar, fraction) と DOLLARFR(decimal_dollar, fraction)。分数の表記（1.02 は 1 と 2/16）と
/// 小数の間を変える。小数部の桁は fraction の 10 進の桁数。fraction は切り捨て、負なら #NUM!、0 なら #DIV/0!。
/// 根拠: DOLLARDE と DOLLARFR の文書（https://support.microsoft.com/en-us/office/dollarde-function-db85aab0-1677-428a-9dfd-a38476693427、
/// https://support.microsoft.com/en-us/office/dollarfr-function-0835d163-3023-4a33-9824-3042c5d4f495。どちらも 2026-12-06 に
/// 403 で読めず、覚えに頼った）。
/// FIXME: エラーの条件と、fraction が 10 の累乗のときの桁数は、実機で確かめていない。
fn dollar_fraction(
  to_decimal : Bool,
  x : Double,
  fraction : Double,
) -> Double raise Fail {
  let f = trunc_num(fraction)
  if f < 0.0 {
    raise Fail(Num)
  }
  if f < 1.0 {
    raise Fail(Div0)
  }
  let scale = @math.pow(10.0, @math.log10(f).ceil())
  let sign = if x < 0.0 { -1.0 } else { 1.0 }
  let a = x.abs()
  let whole = a.floor()
  let part = a - whole
  sign *
  (whole + (if to_decimal { part * scale / f } else { part * f / scale }))
}

///|
/// VDB(cost, salvage, life, start_period, end_period, [factor], [no_switch])。倍率法で、no_switch が偽なら定額法の方が
/// 大きくなった期から定額法に切り替える。
/// 根拠: VDB の文書（https://support.microsoft.com/en-us/office/vdb-function-dde4e207-f3fa-488d-91d2-66d55e861d73、
/// 2026-12-06 に 403 で読めず、覚えに頼った）。
/// 手順は文書の振る舞いから書いた。1 期ごとの額を、倍率法（残りの簿価 × factor / life、残存価額を下回らない）と、
/// 残りの簿価を残りの期で割る定額法の大きい方（no_switch なら倍率法だけ）で決め、start_period から end_period までに
/// 重なる割合を掛けて足す（期の途中は、その期の額を割合で分ける）。
/// FIXME: 期の途中の分け方を文書の例（0 から 0.875）でだけ確かめた。エラーの条件（start が負、end が start より小さいか
/// life より大きい、cost が負、salvage が cost より大きい、factor が 0 以下なら #NUM!）は、実機で確かめていない
fn fn_vdb(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 5, 7)
  let cost = num_arg(args, 0, ctx)
  let salvage = num_arg(args, 1, ctx)
  let life = num_arg(args, 2, ctx)
  let start = num_arg(args, 3, ctx)
  let end = num_arg(args, 4, ctx)
  let factor = opt_num(args, 5, 2.0, ctx)
  let no_switch = if absent(args, 6) { false } else { bool_arg(args, 6, ctx) }
  if start < 0.0 ||
    end < start ||
    end > life ||
    cost < 0.0 ||
    salvage > cost ||
    factor <= 0.0 ||
    life <= 0.0 {
    raise Fail(Num)
  }
  let rate = @cmp.minimum(factor / life, 1.0)
  let mut book = cost
  // 定額法に切り替えた後の 1 期の額
  let mut straight : Double? = None
  let mut sum = 0.0
  let mut p = 1.0
  while p - 1.0 < end {
    let left = @cmp.maximum(book - salvage, 0.0)
    let amount = match straight {
      Some(a) => @cmp.minimum(a, left)
      None => {
        let declining = @cmp.minimum(book * rate, left)
        let even = left / @cmp.maximum(life - (p - 1.0), 1.0)
        if !no_switch && even > declining {
          straight = Some(even)
          even
        } else {
          declining
        }
      }
    }
    let overlap = @cmp.minimum(p, end) - @cmp.maximum(p - 1.0, start)
    if overlap > 0.0 {
      sum += amount * overlap
    }
    book -= amount
    p += 1.0
  }
  num(sum)
}
