///|
/// 10 進の有効数字 15 桁（Excel が値として保つ桁）。x = 0.digits × 10^point。
/// digits の末尾の 0 は落とす。x が 0 なら digits は空。符号は見ない（x の絶対値を使う）。
///
/// 倍精度の 2 進の値を正確に 10 進へ直し、16 桁目で四捨五入する（0.5 は 0 から遠い方へ）。
/// 10 の累乗を倍精度で掛けて丸めると、掛け算の丸めで 15 桁目が 1 つずれる。
/// 根拠: IMCOT の文書の例 -0.999266927805902i。倍精度の値は -0.999266927805901539… で、
/// 正確に丸めると …902、1e15 を倍精度で掛けて丸めると …901 になった。
/// FIXME: 16 桁目がちょうど 5 で、2 進の値がそれより小さいとき（正確な丸めと、最短の 10 進を経た丸めで答えが分かれる値）の
/// Excel の振る舞いは確かめていない。
pub fn decimal_digits(x : Double) -> (Array[Int32], Int32) {
  let x = x.abs()
  if x == 0.0 || x.is_nan() || x.is_inf() {
    return ([], 0)
  }
  // 15 桁に収まる整数は、倍精度のままで正確に桁にできる（日付と件数が多い）
  let (q, e) = if x < 1.0e15 && x == x.floor() {
    let n = x.to_int64()
    (n, n.to_string().length() - 1)
  } else {
    exact_digits15(x)
  }
  let s = q.to_string()
  let ds : Array[Int32] = []
  for c in s {
    ds.push(c.to_int() - 48)
  }
  while ds.length() > 0 && ds[ds.length() - 1] == 0 {
    let _ = ds.pop()
  }
  (ds, e + 1)
}

///|
/// 正の有限の x を、15 桁の整数 q（10^14 ≦ q < 10^15）と指数 e にする。x ≒ q × 10^(e-14)。
fn exact_digits15(x : Double) -> (Int64, Int32) {
  let bits = x.reinterpret_as_uint64()
  let biased = ((bits >> 52) & 0x7FFUL).to_int()
  let frac = bits & 0xFFFFFFFFFFFFFUL
  // x = m × 2^e2
  let (m, e2) = if biased == 0 {
    (frac, -1074)
  } else {
    (frac | (1UL << 52), biased - 1075)
  }
  let big_m = @bigint.BigInt::from_uint64(m)
  let ten = @bigint.BigInt::from_int(10)
  let one = @bigint.BigInt::from_int(1)
  let pow10 = fn(k : Int32) { ten.pow(@bigint.BigInt::from_int(k)) }
  let lo = pow10(14)
  let hi = pow10(15)
  let mut e = @math.log10(x).floor().to_int()
  // log10 の誤差で e が 1 ずれたら直す（2 回で収まる）
  for _ in 0..<3 {
    let s = 14 - e
    let num = big_m
      .shl(if e2 > 0 { e2 } else { 0 })
      .mul(if s > 0 { pow10(s) } else { one })
    let den = one
      .shl(if e2 < 0 { -e2 } else { 0 })
      .mul(if s < 0 { pow10(-s) } else { one })
    let q = num.div(den)
    if q.compare(hi) >= 0 {
      e += 1
      continue
    }
    if q.compare(lo) < 0 {
      e -= 1
      continue
    }
    let r = num.sub(q.mul(den))
    let q = if r.shl(1).compare(den) >= 0 { q.add(one) } else { q }
    if q.compare(hi) == 0 {
      return (100000000000000L, e + 1)
    }
    return (q.to_int64(), e)
  }
  abort("exact_digits15: 桁が収まらない")
}

///|
/// 有効数字 15 桁に丸めた数。Excel は値を 15 桁の精度で比べる。
/// 桁は decimal_digits と同じ正確な丸めで作り、比べる値と文字にした値の 15 桁目を揃える。
/// 丸めた 10 進を倍精度へ戻すのは、文字から数を読む正確な丸め（parse_double）に任せる。
pub fn round15(x : Double) -> Double {
  if x == 0.0 || x.is_nan() || x.is_inf() {
    return x
  }
  // 15 桁に収まる整数はそのまま（日付と件数が多い）
  if x.abs() < 1.0e15 && x == x.floor() {
    return x
  }
  let (q, e) = exact_digits15(x.abs())
  let text = q.to_string() + "e" + (e - 14).to_string()
  let r = @string.parse_double(text) catch { _ => return x }
  if x < 0.0 {
    -r
  } else {
    r
  }
}
