///|
/// フランスの会計の減価償却（AMORLINC、AMORDEGRC）。
/// 根拠: 2 つの文書（https://support.microsoft.com/office/amorlinc-function-7d417b45-f7f5-4dba-a0a5-3451a81079a8 、
/// https://support.microsoft.com/en-us/office/amordegrc-function-a14d0ca1-64a4-42eb-9b3d-b0dededf9e51 、2026-12-06 に読んだ）。
/// 期間 0 は購入日から最初の期末まで、期間 k（1 以上）はその後の k 年目。basis は 0、1、3、4（[MS-OI29500] 18.17.7.7 と
/// 18.17.7.8「Office only uses day basis values of 0, 1, 3 or 4」）。文書に式は無く、例は期間 1 の 1 つずつ（AMORLINC 360、
/// AMORDEGRC 776）。次の決めは文書に無く、確かめていない（FIXME）:
/// - period、basis の小数は切り捨てる。period < 0、rate <= 0、cost < 0、salvage < 0、salvage > cost、
///   購入日が最初の期末より後なら #NUM!。basis 2 は #NUM!
/// - 期間 0 の償却は、1 年分を YEARFRAC(購入日, 最初の期末, basis) で按分する
/// - 償却の累計が cost - salvage に届いたら、その後の期間は 0

///|
/// 2 つの関数が共有する引数。
priv struct Asset {
  cost : Double
  first_fraction : Double
  salvage : Double
  period : Int32
  rate : Double
}

///|
fn asset_args(args : Array[Expr], ctx : Ctx) -> Asset raise Fail {
  check_argc(args, 6, 7)
  let cost = num_arg(args, 0, ctx)
  let purchased = date_serial_arg(args, 1, ctx)
  let first_end = date_serial_arg(args, 2, ctx)
  let salvage = num_arg(args, 3, ctx)
  let period = num_arg(args, 4, ctx)
  let rate = num_arg(args, 5, ctx)
  let basis = basis_arg(args, 6, ctx)
  if basis == 2 ||
    period < 0.0 ||
    rate <= 0.0 ||
    cost < 0.0 ||
    salvage < 0.0 ||
    salvage > cost ||
    purchased > first_end {
    raise Fail(Num)
  }
  {
    cost,
    first_fraction: year_frac(purchased, first_end, basis),
    salvage,
    period: int_trunc(period),
    rate,
  }
}

///|
/// AMORLINC。期間 0 は cost·rate を按分し、その後は毎期 cost·rate を、累計が cost - salvage に届くまで償却する。
/// 届く期間は残りだけを償却する。文書の例（期間 1 で 2400·0.15 = 360）と合う。
fn amorlinc(a : Asset) -> Double {
  let full = a.cost * a.rate
  let limit = a.cost - a.salvage
  let mut total = 0.0
  for k in 0..<=a.period {
    let want = if k == 0 { full * a.first_fraction } else { full }
    let d = if total + want > limit { limit - total } else { want }
    let d = if d < 0.0 { 0.0 } else { d }
    if k == a.period {
      return d
    }
    total += d
  }
  0.0
}

///|
/// AMORDEGRC。率に資産の寿命（1/rate）で決まる係数を掛け、残りの価額にその率を掛けて償却する（期間 0 は按分する）。
/// 最後の期間の前の期間は残りの 50%、最後の期間は残りの 100% を償却する。寿命が 0〜1、1〜2、2〜3、4〜5 年なら #NUM!。
/// 各期の償却は整数に丸める。根拠: 文書の例の 776 は、期間 0 の 2400·0.375·YEARFRAC = 329.5 を 330 に丸めると
/// (2400 - 330)·0.375 = 776.25 で、例の値は整数で書かれている。
/// FIXME: 係数の表の境目（寿命がちょうど 4 年、5 年、6 年）の扱い、最後の期間の番号（ここでは、寿命の終わりが入る期間
/// ceil(1/rate - 期間 0 の長さ)）、丸め方（ここでは 0 から遠い方へ）は、文書に無く、確かめていない
fn amordegrc(a : Asset) -> Double raise Fail {
  let life = 1.0 / a.rate
  let coefficient = if life >= 3.0 && life <= 4.0 {
    1.5
  } else if life >= 5.0 && life <= 6.0 {
    2.0
  } else if life > 6.0 {
    2.5
  } else {
    raise Fail(Num)
  }
  let r = a.rate * coefficient
  let last = (life - a.first_fraction).ceil().to_int()
  let limit = a.cost - a.salvage
  let mut value = a.cost
  let mut total = 0.0
  for k in 0..<=a.period {
    if total >= limit || k > last {
      return 0.0
    }
    let raw = if k == 0 {
      value * r * a.first_fraction
    } else if k == last {
      value
    } else if k == last - 1 {
      value * 0.5
    } else {
      value * r
    }
    let d = round_half_away(raw)
    if k == a.period {
      return d
    }
    value -= d
    total += d
  }
  0.0
}

///|
fn round_half_away(x : Double) -> Double {
  if x < 0.0 {
    -(-x + 0.5).floor()
  } else {
    (x + 0.5).floor()
  }
}

///|
/// amort.mbt の関数の仕様。
fn amort_specs() -> Array[FnSpec] {
  [
    spec(
      "AMORLINC",
      Documented([
        "cost", "date_purchased", "first_period", "salvage", "period", "rate", "[basis]",
      ]),
      Native((args, ctx) => num(amorlinc(asset_args(args, ctx)))),
      toolpak=true,
    ),
    spec(
      "AMORDEGRC",
      Documented([
        "cost", "date_purchased", "first_period", "salvage", "period", "rate", "[basis]",
      ]),
      Native((args, ctx) => num(amordegrc(asset_args(args, ctx)))),
      toolpak=true,
    ),
  ]
}
