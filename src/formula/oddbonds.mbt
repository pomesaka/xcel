///|
/// 最初か最後の利払いの期間が半端な債券の関数（ODDFPRICE、ODDFYIELD、ODDLPRICE、ODDLYIELD）。
/// 根拠: 4 つの文書（https://support.microsoft.com/en-us/office/oddfprice-function-d7d664a8-34df-4233-8d2b-922bcf6a69e1 、
/// https://support.microsoft.com/en-us/office/oddfyield-function-66bc8b7b-6501-4c93-9ce3-2fd16220fe37 、
/// https://support.microsoft.com/en-us/office/oddlprice-function-fb657749-d200-4902-afaf-ed5445027fc4 、
/// https://support.microsoft.com/en-gb/office/oddlyield-function-c873d088-cf40-435f-8d41-c8232fee9238 、2026-12-06 に読んだ）
/// 「日付と basis は整数に切り捨てる。正しくない日付は #VALUE!。rate < 0、yld < 0、pr <= 0、basis が 0 から 4 の外、
/// 日付の順（maturity > first_coupon > settlement > issue、maturity > settlement > last_interest）が成り立たなければ #NUM!」。
/// redemption <= 0 の #NUM! は [MS-OI29500] 18.17.7.241 から 18.17.7.244。frequency が 1、2、4 の外の #NUM! は DAX の文書。
/// 式の画像は読めないので、ODDFPRICE は DAX の文書（https://learn.microsoft.com/en-us/dax/oddfprice-function-dax）の式、
/// ODDLYIELD は DAX の文書（https://learn.microsoft.com/en-us/dax/oddlyield-function-dax）の式と変数の定義から書いた。

///|
/// 半端な期間の利息の割合 Σ (日数_i / NL_i)。期間は anchor を利払い日とする準利払い日で区切り、
/// 日数_i は start から end までのうち i 番目の準期間に入る日数、NL_i はその準期間の通常の長さ。
fn quasi_fraction(
  anchor : Int32,
  frequency : Int32,
  basis : Int32,
  start : Int32,
  end : Int32,
) -> Double raise Fail {
  let quasi : Bond = { settlement: start, maturity: anchor, frequency, basis, }
  quasi.accrued_periods(start, end)
}

///|
/// ODDFPRICE の価格。最初の期間が短いときと長いときの文書の 2 つの式は、最初の期間を準期間で区切ると同じ形になる。
///   価格 = redemption/v^(N+Nq+DSC/E) + c·Σ(DC_i/NL_i)/v^(Nq+DSC/E) + Σ_{k=1..N} c/v^(k+Nq+DSC/E) - c·Σ(A_i/NL_i)
/// v = 1 + yld/frequency、c = 100·rate/frequency。N は最初の利払い日の後から満期までの利払いの回数、Nq は受渡日と
/// 最初の利払い日の間の準期間の数、DSC は受渡日から次の準利払い日までの日数、E はその準期間の日数。
/// 短い期間（準期間が 1 つ）では Nq = 0、Σ DC_i/NL_i = DFC/E、Σ A_i/NL_i = A/E、N が 1 つ減り、文書の短い期間の式と同じになる。
/// FIXME: DAX の文書の長い期間の式は、利払いの項の指数を k - Nq + DSC/E と書く。利払いの時点（最初の利払い日の k 期後）と
/// 合わないので k + Nq + DSC/E にした。文書の例は短い期間だけで、長い期間の値は確かめていない
fn odd_first_price(
  settlement : Int32,
  maturity : Int32,
  issue : Int32,
  first_coupon : Int32,
  rate : Double,
  yld : Double,
  redemption : Double,
  frequency : Int32,
  basis : Int32,
) -> Double raise Fail {
  let f = frequency.to_double()
  let v = 1.0 + yld / f
  let c = 100.0 * rate / f
  // 最初の利払い日を利払い日とする準期間。j 番目は first_coupon の j 期前から j-1 期前まで
  let quasi : Bond = { settlement, maturity: first_coupon, frequency, basis, }
  let mut nq = 0
  while quasi.coupon_date(nq + 1) > settlement {
    nq += 1
  }
  let next = quasi.coupon_date(nq)
  let prev = quasi.coupon_date(nq + 1)
  let lead = nq.to_double() +
    quasi.days_to_next(prev, next) / quasi.period_days(prev, next)
  let dc = quasi_fraction(first_coupon, frequency, basis, issue, first_coupon)
  let a = quasi_fraction(first_coupon, frequency, basis, issue, settlement)
  let regular : Bond = { settlement: first_coupon, maturity, frequency, basis, }
  let (_, _, n) = regular.coupons()
  let mut total = redemption / @math.pow(v, n.to_double() + lead) +
    c * dc / @math.pow(v, lead)
  for k in 1..<=n {
    total += c / @math.pow(v, k.to_double() + lead)
  }
  total - c * a
}

///|
/// ODDLPRICE と ODDLYIELD が使う、最後の期間の 3 つの割合 (Σ DC_i/NL_i, Σ A_i/NL_i, Σ DSC_i/NL_i)。
/// 準期間は last_interest から前へ区切る。DC は last_interest から満期まで、A は last_interest から受渡日まで、
/// DSC は受渡日から満期までに入る日数（DSC は DAX の文書に定義が無く、DC と A から読み取った）。
fn odd_last_fractions(
  settlement : Int32,
  maturity : Int32,
  last_interest : Int32,
  frequency : Int32,
  basis : Int32,
) -> (Double, Double, Double) raise Fail {
  (
    quasi_fraction(last_interest, frequency, basis, last_interest, maturity),
    quasi_fraction(last_interest, frequency, basis, last_interest, settlement),
    quasi_fraction(last_interest, frequency, basis, settlement, maturity),
  )
}

///|
/// oddbonds.mbt の関数の仕様。
fn oddbonds_specs() -> Array[FnSpec] {
  [
    spec(
      "ODDFPRICE",
      Documented([
        "settlement", "maturity", "issue", "first_coupon", "rate", "yld", "redemption",
        "frequency", "[basis]",
      ]),
      (args, ctx) => impl_oddfprice(is_oddfprice=true, args, ctx),
      toolpak=true,
    ),
    spec(
      "ODDFYIELD",
      Documented([
        "settlement", "maturity", "issue", "first_coupon", "rate", "pr", "redemption",
        "frequency", "[basis]",
      ]),
      (args, ctx) => impl_oddfprice(is_oddfprice=false, args, ctx),
      toolpak=true,
    ),
    spec(
      "ODDLPRICE",
      Documented([
        "settlement", "maturity", "last_interest", "rate", "yld", "redemption", "frequency",
        "[basis]",
      ]),
      (args, ctx) => impl_oddlprice(is_oddlprice=true, args, ctx),
      toolpak=true,
    ),
    spec(
      "ODDLYIELD",
      Documented([
        "settlement", "maturity", "last_interest", "rate", "pr", "redemption", "frequency",
        "[basis]",
      ]),
      (args, ctx) => impl_oddlprice(is_oddlprice=false, args, ctx),
      toolpak=true,
    ),
  ]
}

///|
/// ODDFPRICE、ODDFYIELD。
fn impl_oddfprice(
  is_oddfprice~ : Bool,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let settlement = date_serial_arg(args, 0, ctx)
  let maturity = date_serial_arg(args, 1, ctx)
  let issue = date_serial_arg(args, 2, ctx)
  let first_coupon = date_serial_arg(args, 3, ctx)
  let rate = nonnegative(num_arg(args, 4, ctx))
  let fifth = num_arg(args, 5, ctx)
  let redemption = positive(num_arg(args, 6, ctx))
  let frequency = frequency_arg(args, 7, ctx)
  let basis = basis_arg(args, 8, ctx)
  if !(maturity > first_coupon &&
    first_coupon > settlement &&
    settlement > issue) {
    raise Fail(Num)
  }
  let price = fn(yld : Double) raise Fail {
    odd_first_price(
      settlement, maturity, issue, first_coupon, rate, yld, redemption, frequency,
      basis,
    )
  }
  if is_oddfprice {
    num(price(nonnegative(fifth)))
  } else {
    // 文書は Newton 法で 100 回まで反復すると書く。価格は利回りについて減るので、同じ根を二分法で求める
    num(solve_yield(frequency, positive(fifth), price))
  }
}

///|
/// ODDLPRICE、ODDLYIELD。
fn impl_oddlprice(
  is_oddlprice~ : Bool,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let settlement = date_serial_arg(args, 0, ctx)
  let maturity = date_serial_arg(args, 1, ctx)
  let last_interest = date_serial_arg(args, 2, ctx)
  let rate = nonnegative(num_arg(args, 3, ctx))
  let fourth = num_arg(args, 4, ctx)
  let redemption = positive(num_arg(args, 5, ctx))
  let frequency = frequency_arg(args, 6, ctx)
  let basis = basis_arg(args, 7, ctx)
  if !(maturity > settlement && settlement > last_interest) {
    raise Fail(Num)
  }
  let f = frequency.to_double()
  let c = 100.0 * rate / f
  let (dc, a, dsc) = odd_last_fractions(
    settlement, maturity, last_interest, frequency, basis,
  )
  if is_oddlprice {
    // ODDLYIELD の式を価格について解いた形: (redemption + DC·c) / (1 + DSC·yld/f) - A·c
    let yld = nonnegative(fourth)
    num((redemption + dc * c) / (1.0 + dsc * yld / f) - a * c)
  } else {
    // DAX の文書の式。式の par は引数の pr と読んだ
    let pr = positive(fourth)
    let paid = pr + a * c
    num((redemption + dc * c - paid) / paid * (f / dsc))
  }
}

///|
/// frequency の引数。整数に切り捨て、1、2、4 のほかは #NUM!（債券の関数の bond_args と同じ）。
fn frequency_arg(args : Array[Expr], i : Int32, ctx : Ctx) -> Int32 raise Fail {
  let f = int_trunc(num_arg(args, i, ctx))
  if !(f is (1 | 2 | 4)) {
    raise Fail(Num)
  }
  f
}
