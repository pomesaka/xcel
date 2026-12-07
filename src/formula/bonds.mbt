///|
/// 債券の関数（利払い日、価格、利回り、割引債、経過利息、デュレーション）。

///|
/// 債券の関数が共有する引数（受渡日、満期日、年の利払いの回数、日数の数え方）。
priv struct Bond {
  settlement : Int32
  maturity : Int32
  frequency : Int32
  basis : Int32
}

///|
/// 受渡日と満期日は整数に切り捨てる。受渡日が満期日の後か同じなら #NUM!。frequency は 1、2、4、basis は 0 から 4 の外なら #NUM!。
fn bond_args(
  args : Array[Expr],
  s : Int32,
  m : Int32,
  f : Int32,
  b : Int32,
  ctx : Ctx,
) -> Bond raise Fail {
  let settlement = date_serial_arg(args, s, ctx)
  let maturity = date_serial_arg(args, m, ctx)
  let frequency = int_trunc(num_arg(args, f, ctx))
  let basis = basis_arg(args, b, ctx)
  if settlement >= maturity || !(frequency is (1 | 2 | 4)) {
    raise Fail(Num)
  }
  { settlement, maturity, frequency, basis, }
}

///|
/// basis の引数。省くと 0。0 から 4 の外なら #NUM!。
fn basis_arg(args : Array[Expr], i : Int32, ctx : Ctx) -> Int32 raise Fail {
  let basis = if absent(args, i) { 0 } else { int_trunc(num_arg(args, i, ctx)) }
  if basis < 0 || basis > 4 {
    raise Fail(Num)
  }
  basis
}

///|
/// 満期日から k 回前の利払い日。満期日が月末なら、利払い日も月末にする。
fn Bond::coupon_date(self : Bond, k : Int32) -> Int32 raise Fail {
  let months = -k * (12 / self.frequency)
  let d = date_of(self.maturity)
  let r = if d.day == @core.days_in_month(d.year, d.month) {
    @core.end_of_month(self.maturity, months)
  } else {
    @core.add_months(self.maturity, months)
  }
  match r {
    Some(x) => x
    None => raise Fail(Num)
  }
}

///|
/// 受渡日の前の利払い日（受渡日と同じ日を含む）、次の利払い日、次の利払い日から満期までの利払いの回数。
fn Bond::coupons(self : Bond) -> (Int32, Int32, Int32) raise Fail {
  let mut k = 1
  while self.coupon_date(k) > self.settlement {
    k += 1
  }
  (self.coupon_date(k), self.coupon_date(k - 1), k)
}

///|
/// a から b までの日数を basis の数え方で数える。0 は米国の 30/360、4 はヨーロッパの 30/360、ほかは実日数。
fn basis_days(a : Int32, b : Int32, basis : Int32) -> Double raise Fail {
  match basis {
    0 => days360(date_of(a), date_of(b), false).to_double()
    4 => days360(date_of(a), date_of(b), true).to_double()
    _ => (b - a).to_double()
  }
}

///|
/// 利払いの期間の日数（COUPDAYS）。basis 1 は実日数、3 は 365/frequency、ほかは 360/frequency。
fn Bond::period_days(self : Bond, pcd : Int32, ncd : Int32) -> Double {
  match self.basis {
    1 => (ncd - pcd).to_double()
    3 => 365.0 / self.frequency.to_double()
    _ => 360.0 / self.frequency.to_double()
  }
}

///|
/// 受渡日から次の利払い日までの日数（COUPDAYSNC）。basis 0 は期間の日数から前の利払い日からの日数（COUPDAYBS）を引く。
/// 30/360 の月末の決まりで数えると、4 月 15 日から 4 月 30 日が 16 日になり、15 日と食い違う。
/// 根拠は Excel が保存した値（ODDFPRICE("2005-4-15","2009-7-30","2000-6-13","2007-7-30",0,6.5%,100,4) が 75.8269772998066 で、
/// 割り引きの指数が 15/90 のときの値）。
/// FIXME: basis 4 も 30/360 で数えた。期間の日数から引くかは確かめていない
fn Bond::days_to_next(
  self : Bond,
  pcd : Int32,
  ncd : Int32,
) -> Double raise Fail {
  match self.basis {
    0 => self.period_days(pcd, ncd) - basis_days(pcd, self.settlement, 0)
    _ => basis_days(self.settlement, ncd, self.basis)
  }
}

///|
/// 利払いのある債券の価格（額面 100 あたり）。rate は年の利率、yld は年の利回り、redemption は額面 100 あたりの償還価額。
/// PRICE = redemption/(1+yld/f)^(N-1+DSC/E) + Σ_{k=1..N} (100·rate/f)/(1+yld/f)^(k-1+DSC/E) - (100·rate/f)·A/E。
/// 根拠: PRICE の DAX の文書の式（https://learn.microsoft.com/en-us/dax/price-function-dax）。Excel の文書の式は画像で読めないが、
/// 同じ入力の例の値が合う（https://support.microsoft.com/en-us/excel/functions/price-function）。
fn Bond::price(
  self : Bond,
  rate : Double,
  yld : Double,
  redemption : Double,
) -> Double raise Fail {
  let (pcd, ncd, n) = self.coupons()
  let f = self.frequency.to_double()
  let e = self.period_days(pcd, ncd)
  let dsc = self.days_to_next(pcd, ncd)
  let a = basis_days(pcd, self.settlement, self.basis)
  let coupon = 100.0 * rate / f
  let base = 1.0 + yld / f
  let lead = dsc / e
  if n == 1 {
    // 利払いが残り 1 回なら単利で割り引く。DSR = E - A、PRICE = T1/T2 - T3、T1 = 100·rate/f + redemption、
    // T2 = yld/f·DSR/E + 1、T3 = 100·rate/f·A/E。
    // 根拠: PRICE の DAX の文書の式（https://learn.microsoft.com/en-us/dax/price-function-dax）。support の頁の式は画像で読めない
    return (redemption + coupon) / (1.0 + yld / f * (e - a) / e) -
      coupon * a / e
  }
  let mut total = redemption / @math.pow(base, n.to_double() - 1.0 + lead)
  for k in 1..<=n {
    total += coupon / @math.pow(base, k.to_double() - 1.0 + lead)
  }
  total - coupon * a / e
}

///|
/// Macaulay のデュレーション（年）。各キャッシュフローの時点（期）を現在価値で重み付けした平均を、年の利払いの回数で割る。
/// 根拠: [MS-OI29500] の DURATION の節「the weighted average term to maturity of the cash flows from a bond. The weight of
/// each cash flow is determined by dividing the present value of the cash flow by the price」
/// （https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/68f1329a-6d8f-49d6-ad14-1af208658265）。
/// 現在価値の割り引き方は PRICE の式と同じにした（文字の式はどの文書にも無い）。
fn Bond::duration(
  self : Bond,
  rate : Double,
  yld : Double,
) -> Double raise Fail {
  let (pcd, ncd, n) = self.coupons()
  let f = self.frequency.to_double()
  let lead = self.days_to_next(pcd, ncd) / self.period_days(pcd, ncd)
  let coupon = 100.0 * rate / f
  let base = 1.0 + yld / f
  let mut weighted = 0.0
  let mut value = 0.0
  for k in 1..<=n {
    let t = k.to_double() - 1.0 + lead
    let cash = if k == n { coupon + 100.0 } else { coupon }
    let pv = cash / @math.pow(base, t)
    weighted += t * pv
    value += pv
  }
  weighted / value / f
}

///|
/// 価格が pr になる利回り。価格は利回りについて減るので、二分法で解く。利回りは -frequency より大きい範囲で探す。
fn Bond::yield_for(
  self : Bond,
  rate : Double,
  pr : Double,
  redemption : Double,
) -> Double raise Fail {
  solve_yield(self.frequency, pr, y => self.price(rate, y, redemption))
}

///|
/// price(y) = pr になる y。price は y について減る関数で、y は -frequency より大きい範囲で探す。二分法で解く。
fn solve_yield(
  frequency : Int32,
  pr : Double,
  price : (Double) -> Double raise Fail,
) -> Double raise Fail {
  let f = frequency.to_double()
  let mut lo = -f + 1.0e-10
  let mut hi = 1.0
  let mut grow = 0
  while price(hi) > pr {
    lo = hi
    hi *= 2.0
    grow += 1
    if grow > 60 {
      raise Fail(Num)
    }
  }
  if price(lo) < pr {
    raise Fail(Num)
  }
  for _ in 0..<300 {
    let mid = (lo + hi) / 2.0
    if mid == lo || mid == hi {
      break
    }
    if price(mid) > pr {
      lo = mid
    } else {
      hi = mid
    }
  }
  (lo + hi) / 2.0
}

///|
/// 受渡日から満期日までなど、2 つの日付の間を年の割合にする（DSM/B など）。数え方は YEARFRAC と同じ。
/// FIXME: basis 1 の年の長さ B を、YEARFRAC と同じ決め方にした。割引債の関数の文書は B を「年の日数」としか書いていない
fn frac_years(a : Int32, b : Int32, basis : Int32) -> Double raise Fail {
  year_frac(a, b, basis)
}

///|
/// 日付の組（settlement < maturity）を読む。
fn dated_pair(args : Array[Expr], ctx : Ctx) -> (Int32, Int32) raise Fail {
  let s = date_serial_arg(args, 0, ctx)
  let m = date_serial_arg(args, 1, ctx)
  if s >= m {
    raise Fail(Num)
  }
  (s, m)
}

///|
fn nonnegative(x : Double) -> Double raise Fail {
  if x < 0.0 {
    raise Fail(Num)
  }
  x
}

///|
/// start から end までに経過した利払いの期間の数 Σ A_i/NL_i。期間は self.maturity を基準にした利払い日（準利払い日）で区切り、
/// A_i はその期間のうち start から end までに入る日数、NL_i はその期間の通常の長さ（COUPDAYS と同じ数え方）。
fn Bond::accrued_periods(
  self : Bond,
  start : Int32,
  end : Int32,
) -> Double raise Fail {
  // start を含む期間の始まりの番号 k（coupon_date(k) <= start < coupon_date(k-1)）を探す。k は負（基準日より後）もとる
  let mut k = 0
  while self.coupon_date(k) > start {
    k += 1
  }
  while self.coupon_date(k - 1) <= start {
    k -= 1
  }
  let mut total = 0.0
  while self.coupon_date(k) < end {
    let begin = self.coupon_date(k)
    let finish = self.coupon_date(k - 1)
    let from = if start > begin { start } else { begin }
    let to = if end < finish { end } else { finish }
    total += basis_days(from, to, self.basis) / self.period_days(begin, finish)
    k -= 1
  }
  total
}

///|
/// bonds.mbt の関数の仕様。
fn bonds_specs() -> Array[FnSpec] {
  [
    spec(
      "COUPDAYBS",
      Documented(["settlement", "maturity", "frequency", "[basis]"]),
      (args, ctx) => fn_coupon(DaysBefore, args, ctx),
      toolpak=true,
    ),
    spec(
      "COUPDAYS",
      Documented(["settlement", "maturity", "frequency", "[basis]"]),
      (args, ctx) => fn_coupon(Days, args, ctx),
      toolpak=true,
    ),
    spec(
      "COUPDAYSNC",
      Documented(["settlement", "maturity", "frequency", "[basis]"]),
      (args, ctx) => fn_coupon(DaysToNext, args, ctx),
      toolpak=true,
    ),
    spec(
      "COUPNCD",
      Documented(["settlement", "maturity", "frequency", "[basis]"]),
      (args, ctx) => fn_coupon(NextDate, args, ctx),
      toolpak=true,
    ),
    spec(
      "COUPNUM",
      Documented(["settlement", "maturity", "frequency", "[basis]"]),
      (args, ctx) => fn_coupon(Count, args, ctx),
      toolpak=true,
    ),
    spec(
      "COUPPCD",
      Documented(["settlement", "maturity", "frequency", "[basis]"]),
      (args, ctx) => fn_coupon(PreviousDate, args, ctx),
      toolpak=true,
    ),
    // 根拠: PRICE の文書「rate < 0 か yld < 0 か redemption <= 0 なら #NUM!」
    spec(
      "PRICE",
      Documented([
        "settlement", "maturity", "rate", "yld", "redemption", "frequency", "[basis]",
      ]),
      (args, ctx) => {
        let bond = bond_args(args, 0, 1, 5, 6, ctx)
        let rate = nonnegative(num_arg(args, 2, ctx))
        let yld = nonnegative(num_arg(args, 3, ctx))
        let redemption = positive(num_arg(args, 4, ctx))
        num(bond.price(rate, yld, redemption))
      },
      toolpak=true,
    ),
    // 根拠: YIELD の文書（https://support.microsoft.com/en-us/office/yield-function-f5f5ca43-c4bd-434f-8bd2-ed3c9727a4fe）
    // 「rate < 0 なら #NUM!。pr <= 0 か redemption <= 0 なら #NUM!」。利払いが 1 回より多ければ、文書のとおり反復で解く
    spec(
      "YIELD",
      Documented([
        "settlement", "maturity", "rate", "pr", "redemption", "frequency", "[basis]",
      ]),
      (args, ctx) => {
        let bond = bond_args(args, 0, 1, 5, 6, ctx)
        let rate = nonnegative(num_arg(args, 2, ctx))
        let pr = positive(num_arg(args, 3, ctx))
        let redemption = positive(num_arg(args, 4, ctx))
        let (pcd, ncd, n) = bond.coupons()
        if n == 1 {
          // 文書の式: (redemption/100 + rate/f - (pr/100 + A/E·rate/f)) / (pr/100 + A/E·rate/f) · f·E/DSR
          let f = bond.frequency.to_double()
          let e = bond.period_days(pcd, ncd)
          let a = basis_days(pcd, bond.settlement, bond.basis)
          let dsr = e - a
          let paid = pr / 100.0 + a / e * rate / f
          num((redemption / 100.0 + rate / f - paid) / paid * f * e / dsr)
        } else {
          num(bond.yield_for(rate, pr, redemption))
        }
      },
      toolpak=true,
    ),
    spec(
      "DURATION",
      Documented([
        "settlement", "maturity", "coupon", "yld", "frequency", "[basis]",
      ]),
      (args, ctx) => fn_duration_mduration(is_duration=true, args, ctx),
      toolpak=true,
    ),
    spec(
      "MDURATION",
      Documented([
        "settlement", "maturity", "coupon", "yld", "frequency", "[basis]",
      ]),
      (args, ctx) => fn_duration_mduration(is_duration=false, args, ctx),
      toolpak=true,
    ),
    // 割引債。DSM/B は受渡日から満期日までの年の割合。
    // 根拠: PRICEDISC、DISC、INTRATE、RECEIVED の DAX の文書の式（https://learn.microsoft.com/en-us/dax/disc-function-dax など）と、
    // Excel の文書の Remarks「値が 0 以下なら #NUM!」。YIELDDISC の式はどの文書にも無く、DISC の分母を価格にした形にした
    // （文書の例の値が合う）
    spec(
      "PRICEDISC",
      Documented(["settlement", "maturity", "discount", "redemption", "[basis]"]),
      (args, ctx) => {
        let (s, m) = dated_pair(args, ctx)
        let discount = positive(num_arg(args, 2, ctx))
        let redemption = positive(num_arg(args, 3, ctx))
        let basis = basis_arg(args, 4, ctx)
        num(redemption - discount * redemption * frac_years(s, m, basis))
      },
      toolpak=true,
    ),
    spec(
      "YIELDDISC",
      Documented(["settlement", "maturity", "pr", "redemption", "[basis]"]),
      (args, ctx) => fn_yielddisc_disc(is_disc=false, args, ctx),
      toolpak=true,
    ),
    spec(
      "DISC",
      Documented(["settlement", "maturity", "pr", "redemption", "[basis]"]),
      (args, ctx) => fn_yielddisc_disc(is_disc=true, args, ctx),
      toolpak=true,
    ),
    spec(
      "INTRATE",
      Documented([
        "settlement", "maturity", "investment", "redemption", "[basis]",
      ]),
      (args, ctx) => fn_intrate_received(is_intrate=true, args, ctx),
      toolpak=true,
    ),
    spec(
      "RECEIVED",
      Documented(["settlement", "maturity", "investment", "discount", "[basis]"]),
      (args, ctx) => fn_intrate_received(is_intrate=false, args, ctx),
      toolpak=true,
    ),
    spec(
      "PRICEMAT",
      Documented(["settlement", "maturity", "issue", "rate", "yld", "[basis]"]),
      (args, ctx) => fn_maturity_paid(Price, args, ctx),
      toolpak=true,
    ),
    spec(
      "YIELDMAT",
      Documented(["settlement", "maturity", "issue", "rate", "pr", "[basis]"]),
      (args, ctx) => fn_maturity_paid(Yield, args, ctx),
      toolpak=true,
    ),
    // 経過利息。根拠: ACCRINTM の文書「ACCRINTM = par × rate × A/D。rate <= 0 か par <= 0 なら #NUM!。issue >= settlement なら #NUM!」
    // （https://support.microsoft.com/en-us/office/accrintm-function-f62f01f9-5754-4cc4-805b-0e70199328a7）
    spec(
      "ACCRINTM",
      Documented(["issue", "settlement", "rate", "par", "[basis]"]),
      (args, ctx) => {
        let (issue, s) = dated_pair(args, ctx)
        let rate = positive(num_arg(args, 2, ctx))
        let par = positive(num_arg(args, 3, ctx))
        let basis = basis_arg(args, 4, ctx)
        num(par * rate * frac_years(issue, s, basis))
      },
      toolpak=true,
    ),
    spec(
      "TBILLPRICE",
      Documented(["settlement", "maturity", "discount"]),
      (args, ctx) => fn_tbill(Price, args, ctx),
      toolpak=true,
    ),
    spec(
      "TBILLYIELD",
      Documented(["settlement", "maturity", "pr"]),
      (args, ctx) => fn_tbill(Yield, args, ctx),
      toolpak=true,
    ),
    spec(
      "TBILLEQ",
      Documented(["settlement", "maturity", "discount"]),
      (args, ctx) => fn_tbill(BondEquivalentYield, args, ctx),
      toolpak=true,
    ),
    // 根拠: ACCRINT の文書（https://support.microsoft.com/en-us/excel/functions/accrint-function）「rate <= 0 か par <= 0 なら
    // #NUM!。issue >= settlement なら #NUM!。par を省くと 1000」と、DAX の文書の式
    // ACCRINT = par·rate/frequency·Σ A_i/NL_i（https://learn.microsoft.com/en-us/dax/accrint-function-dax）
    // FIXME: [MS-OI29500] は par の既定値を 0.001 と書き、文書と食い違う。文書の 1000 にした
    spec(
      "ACCRINT",
      Documented([
        "issue", "first_interest", "settlement", "rate", "par", "frequency", "[basis]",
        "[calc_method]",
      ]),
      (args, ctx) => {
        let issue = date_serial_arg(args, 0, ctx)
        let first = date_serial_arg(args, 1, ctx)
        let settlement = date_serial_arg(args, 2, ctx)
        let rate = positive(num_arg(args, 3, ctx))
        let par = if absent(args, 4) {
          1000.0
        } else {
          positive(num_arg(args, 4, ctx))
        }
        let frequency = int_trunc(num_arg(args, 5, ctx))
        let basis = basis_arg(args, 6, ctx)
        let from_issue = if absent(args, 7) {
          true
        } else {
          bool_arg(args, 7, ctx)
        }
        if issue >= settlement || !(frequency is (1 | 2 | 4)) {
          raise Fail(Num)
        }
        // 利払い日の並びは first_interest を基準に組む（満期日の代わりに first_interest を置いた Bond）
        let grid : Bond = { settlement, maturity: first, frequency, basis, }
        // 根拠: 文書「FALSE は、settlement が first_interest より後なら、first_interest から settlement までの経過利息を返す」
        let start = if !from_issue && settlement > first {
          first
        } else {
          issue
        }
        num(
          par *
          rate /
          frequency.to_double() *
          grid.accrued_periods(start, settlement),
        )
      },
      toolpak=true,
    ),
  ]
}

///|
/// 利払いの関数（COUPDAYBS、COUPDAYS、COUPDAYSNC、COUPNCD、COUPNUM、COUPPCD）が返すもの。
priv enum Coupon {
  DaysBefore
  Days
  DaysToNext
  NextDate
  Count
  PreviousDate
}

///|
/// COUPDAYBS、COUPDAYS、COUPDAYSNC、COUPNCD、COUPNUM、COUPPCD。
/// 根拠: COUPDAYBS などの文書「日付は整数に切り捨てる。正しくない日付は #VALUE!。frequency が 1、2、4 でないか、
/// basis が 0 から 4 の外か、settlement が maturity 以後なら #NUM!」
/// （https://support.microsoft.com/en-us/office/coupdaybs-function-eb9a8dfb-2fb2-4c61-8e5d-690b320cf872）
fn fn_coupon(field : Coupon, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let bond = bond_args(args, 0, 1, 2, 3, ctx)
  let (pcd, ncd, n) = bond.coupons()
  num(
    match field {
      DaysBefore => basis_days(pcd, bond.settlement, bond.basis)
      Days => bond.period_days(pcd, ncd)
      DaysToNext => bond.days_to_next(pcd, ncd)
      NextDate => ctx.env.date_system.from_1900(ncd.to_double())
      Count => n.to_double()
      PreviousDate => ctx.env.date_system.from_1900(pcd.to_double())
    },
  )
}

///|
/// DURATION、MDURATION。
/// 根拠: DURATION と MDURATION の文書「coupon < 0 か yld < 0 なら #NUM!」。MDURATION = DURATION / (1 + yld/frequency)
/// （https://support.microsoft.com/en-us/office/mduration-function-b3786a69-4f20-469a-94ad-33e5b90a763c）
fn fn_duration_mduration(
  is_duration~ : Bool,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let bond = bond_args(args, 0, 1, 4, 5, ctx)
  let rate = nonnegative(num_arg(args, 2, ctx))
  let yld = nonnegative(num_arg(args, 3, ctx))
  let d = bond.duration(rate, yld)
  num(
    if is_duration {
      d
    } else {
      d / (1.0 + yld / bond.frequency.to_double())
    },
  )
}

///|
/// YIELDDISC、DISC。
fn fn_yielddisc_disc(
  is_disc~ : Bool,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let (s, m) = dated_pair(args, ctx)
  let pr = positive(num_arg(args, 2, ctx))
  let redemption = positive(num_arg(args, 3, ctx))
  let basis = basis_arg(args, 4, ctx)
  let years = frac_years(s, m, basis)
  num(
    if is_disc {
      (redemption - pr) / redemption / years
    } else {
      (redemption - pr) / pr / years
    },
  )
}

///|
/// INTRATE、RECEIVED。
fn fn_intrate_received(
  is_intrate~ : Bool,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let (s, m) = dated_pair(args, ctx)
  let investment = positive(num_arg(args, 2, ctx))
  let fourth = positive(num_arg(args, 3, ctx))
  let basis = basis_arg(args, 4, ctx)
  let years = frac_years(s, m, basis)
  if is_intrate {
    num((fourth - investment) / investment / years)
  } else {
    let rest = 1.0 - fourth * years
    if rest <= 0.0 {
      raise Fail(Num)
    }
    num(investment / rest)
  }
}

///|
/// 満期に利息を払う証券の関数（PRICEMAT、YIELDMAT）が求めるもの。
priv enum MaturityPaid {
  Price
  Yield
}

///|
/// PRICEMAT、YIELDMAT。
/// 満期に利息を払う債券。issue から満期日までを DIM、issue から受渡日までを A、受渡日から満期日までを DSM とする。
/// 根拠: PRICEMAT と YIELDMAT の文書の式と「rate < 0 か yld < 0 なら #NUM!。settlement >= maturity なら #NUM!」
fn fn_maturity_paid(
  solve : MaturityPaid,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let (s, m) = dated_pair(args, ctx)
  let issue = date_serial_arg(args, 2, ctx)
  let rate = nonnegative(num_arg(args, 3, ctx))
  let fifth = num_arg(args, 4, ctx)
  let basis = basis_arg(args, 5, ctx)
  // 根拠: [MS-OI29500] の YIELDMAT の節「Office returns #NUM! if issue ≥ settlement」
  // FIXME: PRICEMAT の issue と settlement の前後の条件は文書に無く、確かめていない
  if solve is Yield && issue >= s {
    raise Fail(Num)
  }
  let dim = frac_years(issue, m, basis)
  let a = frac_years(issue, s, basis)
  let dsm = frac_years(s, m, basis)
  if solve is Price {
    let yld = nonnegative(fifth)
    num((100.0 + dim * rate * 100.0) / (1.0 + dsm * yld) - a * rate * 100.0)
  } else {
    let pr = positive(fifth)
    let paid = pr / 100.0 + a * rate
    num((1.0 + dim * rate - paid) / paid / dsm)
  }
}

///|
/// 米国財務省短期証券の関数（TBILLPRICE、TBILLYIELD、TBILLEQ）が返すもの。
priv enum TBill {
  Price
  Yield
  BondEquivalentYield
}

///|
/// TBILLPRICE、TBILLYIELD、TBILLEQ。
/// 米国財務省短期証券。日数は実日数、年は 360 日。満期が受渡日から 1 年を超えれば #NUM!。
/// 根拠: TBILLEQ の文書の式（https://support.microsoft.com/en-us/excel/functions/tbilleq-function）、TBILLPRICE と
/// TBILLYIELD の DAX の文書の式、[MS-OI29500] の TBILLPRICE の節「Office returns #NUM! if the settlement argument is
/// greater than or equal to the maturity argument」
fn fn_tbill(field : TBill, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let (s, m) = dated_pair(args, ctx)
  let third = positive(num_arg(args, 2, ctx))
  guard @core.add_months(s, 12) is Some(limit) else { raise Fail(Num) }
  if m > limit {
    raise Fail(Num)
  }
  let dsm = (m - s).to_double()
  match field {
    Price => {
      let price = 100.0 * (1.0 - third * dsm / 360.0)
      if price <= 0.0 {
        raise Fail(Num)
      }
      num(price)
    }
    Yield => num((100.0 - third) / third * 360.0 / dsm)
    BondEquivalentYield => num(tbill_eq(third, dsm))
  }
}

///|
/// 割引率 discount の財務省短期証券の、債券換算利回り。182 日以下は文書の式 365·rate/(360 - rate·DSM)、
/// それより長いと、半年ごとに複利を付ける 2 次方程式の解。
/// FIXME: 182 日を超える場合の式は文書の式でなく、債券換算利回りの定義（価格 P に、半年後の利息を付けて満期で 100 になる利回り）
/// から解いた。文書の例（DSM が 182 日以下）でしか確かめていない
fn tbill_eq(discount : Double, dsm : Double) -> Double raise Fail {
  if dsm <= 182.0 {
    return 365.0 * discount / (360.0 - discount * dsm)
  }
  let price = 1.0 - discount * dsm / 360.0
  if price <= 0.0 {
    raise Fail(Num)
  }
  // P·(1 + y/2)·(1 + y·(DSM/365 - 1/2)) = 1 を y について解く
  let t = dsm / 365.0 - 0.5
  let qa = t / 2.0
  let qb = 0.5 + t
  let qc = 1.0 - 1.0 / price
  (-qb + (qb * qb - 4.0 * qa * qc).sqrt()) / (2.0 * qa)
}
