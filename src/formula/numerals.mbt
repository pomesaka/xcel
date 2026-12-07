///|
/// 数の書き方を変える関数（ローマ数字、n 進の文字）と、数学の残り（多項係数、冪級数、π を掛けた平方根）。

///|
/// numerals.mbt の関数の仕様。
fn numerals_specs() -> Array[FnSpec] {
  [
    spec(
      "ROMAN",
      Documented(["number", "[form]"]),
      Native((args, ctx) => fn_roman(args, ctx)),
    ),
    spec(
      "ARABIC",
      Documented(["text"]),
      Native((args, ctx) => fn_arabic(args, ctx)),
      prefix=Xlfn,
    ),
    spec(
      "BASE",
      Documented(["Number", "Radix", "[Min_length]"]),
      Native((args, ctx) => fn_base(args, ctx)),
      prefix=Xlfn,
    ),
    spec(
      "DECIMAL",
      Documented(["text", "radix"]),
      Native((args, ctx) => fn_decimal(args, ctx)),
      prefix=Xlfn,
    ),
    spec(
      "MULTINOMIAL",
      Documented(["number1", "[number2]", "..."]),
      Native((args, ctx) => fn_multinomial(args, ctx)),
      toolpak=true,
    ),
    spec(
      "SERIESSUM",
      Documented(["x", "n", "m", "coefficients"]),
      Native((args, ctx) => fn_seriessum(args, ctx)),
      toolpak=true,
    ),
    // 根拠: SQRTPI の文書「number * pi の平方根。number が負なら #NUM!」
    // （https://support.microsoft.com/en-us/office/sqrtpi-function-1fb4e63f-9b51-46d6-ad68-b3e7a8b519b4）
    spec(
      "SQRTPI",
      Documented(["number"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        let x = num_arg(args, 0, ctx)
        if x < 0.0 {
          raise Fail(Num)
        }
        num((x * @math.PI).sqrt())
      }),
      toolpak=true,
    ),
  ]
}

///|
let roman_chars : Array[Char] = ['M', 'D', 'C', 'L', 'X', 'V', 'I']

///|
let roman_values : Array[Int32] = [1000, 500, 100, 50, 10, 5, 1]

///|
/// ROMAN の form ごとに、新しく使ってよい引き算の組（小さい文字を前に置く 2 文字）。form k は 0 から k までの組を使う。
/// 文書は form ごとの規則を書いていないので、文書の 499 の例（CDXCIX、LDVLIV、XDIX、VDIV、ID）から組を決めた。
let roman_pairs : Array[Array[String]] = [
  ["CM", "CD", "XC", "XL", "IX", "IV"],
  ["LM", "LD", "VC", "VL"],
  ["XM", "XD", "IC", "IL"],
  ["VM", "VD"],
  ["IM", "ID"],
]

///|
fn roman_value(c : Char) -> Int32 {
  match roman_chars.search(c) {
    Some(k) => roman_values[k]
    None => 0
  }
}

///|
/// ROMAN(number, [form])。form は 0（古典）から 4（簡略）。TRUE は 0、FALSE は 4。
/// 根拠: ROMAN の文書「number が負か 3999 より大きければ #VALUE!」と、499 の form ごとの例
/// （https://support.microsoft.com/en-us/office/roman-function-d6b0b99e-de46-4704-a518-b45a0f8b56f5）。
/// 1 文字と、form で使える引き算の組（roman_pairs）を値の大きい順に並べ、残りの値を超えない最大のものから取っていく。
/// FIXME: 499 のほかの数で Excel と同じになるかは確かめていない。form が 0 から 4 のほかなら #VALUE!、
/// number の小数は切り捨てることも、実機で確かめていない
fn fn_roman(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 2)
  let x = num_arg(args, 0, ctx).floor()
  let mode = if absent(args, 1) {
    0
  } else {
    match value_arg(args, 1, ctx) {
      Bool(b) => if b { 0 } else { 4 }
      v => {
        let f = to_number(v, ctx).floor()
        if f < 0.0 || f > 4.0 {
          raise Fail(Value)
        }
        f.to_int()
      }
    }
  }
  if x < 0.0 || x > 3999.0 {
    raise Fail(Value)
  }
  let tokens : Array[(String, Int32)] = roman_chars.map(c => {
    (c.to_string(), roman_value(c))
  })
  for k in 0..<=mode {
    for pair in roman_pairs[k] {
      tokens.push(
        (
          pair,
          roman_value(pair[1].unsafe_to_char()) -
          roman_value(pair[0].unsafe_to_char()),
        ),
      )
    }
  }
  tokens.sort_by((a, b) => b.1.compare(a.1))
  let mut rest = x.to_int()
  let buf = StringBuilder()
  for t in tokens {
    while rest >= t.1 {
      buf.write_string(t.0)
      rest -= t.1
    }
  }
  Scalar(Text(buf.to_string()))
}

///|
/// ARABIC(text)。ローマ数字を数にする。大文字小文字を区別せず、前後の空白を無視し、先頭の - で負にする。"" は 0。
/// 右から読み、それより右の文字の最も大きい値より小さい文字は引く（簡略の形の "MXMVII" も 1997 になる）。
/// すぐ右の文字とだけ比べるのでないことは、Excel が保存した値で確かめた（コーパスのブックの 2 件）。
/// 根拠: ARABIC の文書「正しくない値（数、日付、ローマ数字でない文字）は #VALUE!。255 文字まで」
/// （https://support.microsoft.com/en-us/office/arabic-function-9a8da418-c17b-4ef9-a657-9370a30a674f）
fn fn_arabic(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 1)
  let s = match value_arg(args, 0, ctx) {
    Text(s) => s.trim(chars=" ").to_owned().to_upper()
    Empty => ""
    _ => raise Fail(Value)
  }
  if s.length() > 255 {
    raise Fail(Value)
  }
  let (neg, body) = if s.has_prefix("-") {
    (true, s[1:].to_owned())
  } else {
    (false, s)
  }
  let vals = []
  for c in body {
    match roman_chars.search(c) {
      Some(k) => vals.push(roman_values[k])
      None => raise Fail(Value)
    }
  }
  let mut total = 0
  let mut most = 0
  for v in vals.rev_iter() {
    if v < most {
      total -= v
    } else {
      total += v
      most = v
    }
  }
  num((if neg { -total } else { total }).to_double())
}

///|
/// BASE(number, radix, [min_length])。number を radix 進の文字にし、min_length に足りなければ前を 0 で埋める。
/// 根拠: BASE の文書「number は 0 以上 2^53 未満、radix は 2 から 36、min_length は 0 から 255 の整数。外れれば #NUM!、
/// 数でなければ #VALUE!。整数でなければ切り捨てる」（https://support.microsoft.com/en-us/office/base-function-2ef61411-aee9-4f29-a811-1c42456c6342）
fn fn_base(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 3)
  let x = num_arg(args, 0, ctx).floor()
  let radix = num_arg(args, 1, ctx).floor()
  let min_len = opt_num(args, 2, 0.0, ctx).floor()
  if x < 0.0 ||
    x >= 9007199254740992.0 ||
    radix < 2.0 ||
    radix > 36.0 ||
    min_len < 0.0 ||
    min_len > 255.0 {
    raise Fail(Num)
  }
  let digits = to_radix(x.to_int64(), radix.to_int())
  let pad = min_len.to_int() - digits.length()
  Scalar(Text(if pad > 0 { "0".repeat(pad) + digits } else { digits }))
}

///|
/// 0 以上の整数を radix 進の大文字の文字にする。
fn to_radix(x : Int64, radix : Int32) -> String {
  if x == 0L {
    return "0"
  }
  let r = radix.to_int64()
  let out = []
  let mut v = x
  while v > 0L {
    let d = (v % r).to_int()
    out.push(
      (if d < 10 { '0'.to_int() + d } else { 'A'.to_int() + d - 10 }).unsafe_to_char(),
    )
    v = v / r
  }
  out.rev_in_place()
  String::from_array(out)
}

///|
/// DECIMAL(text, radix)。radix 進の文字を数にする。大文字小文字を区別しない。
/// 根拠: DECIMAL の文書「text は 255 文字まで、radix は 2 から 36。外れれば #NUM! か #VALUE!」
/// （https://support.microsoft.com/en-us/office/decimal-function-ee554665-6176-46ef-82de-0a283658da2e）。
/// FIXME: 文書がどちらのエラーかを分けていないので、radix と長さの外れと radix に無い文字を #NUM! にした。
/// "" を 0 にすること、前後の空白を許さないことも、実機で確かめていない
fn fn_decimal(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 2)
  let s = text_arg(args, 0, ctx)
  let radix = num_arg(args, 1, ctx).floor()
  if radix < 2.0 || radix > 36.0 || s.length() > 255 {
    raise Fail(Num)
  }
  let mut v = 0.0
  for c in s {
    let d = digit_value(c)
    if d < 0 || d.to_double() >= radix {
      raise Fail(Num)
    }
    v = v * radix + d.to_double()
  }
  num(v)
}

///|
/// 0 から 9、A から Z（小文字も）の値。ほかの文字は -1。
fn digit_value(c : Char) -> Int32 {
  match c {
    '0'..<='9' => c.to_int() - '0'.to_int()
    'A'..<='Z' => c.to_int() - 'A'.to_int() + 10
    'a'..<='z' => c.to_int() - 'a'.to_int() + 10
    _ => -1
  }
}

///|
/// MULTINOMIAL(number1, ...)。和の階乗を、それぞれの階乗の積で割る。
/// 根拠: MULTINOMIAL の文書「数でない引数は #VALUE!、負の引数は #NUM!」
/// （https://support.microsoft.com/en-us/office/multinomial-function-6fa6373c-6533-41a2-a45e-a56db1db1bf6）。
/// FIXME: 小数は切り捨てた。範囲の中の文字と空のセルは、ほかの集計と同じく無視した。どちらも実機で確かめていない
fn fn_multinomial(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let xs = numbers_of(args, ctx).map(x => x.floor())
  if xs.iter().any(x => x < 0.0) {
    raise Fail(Num)
  }
  // 和を 1 つずつ増やしながら、二項係数を掛けていく
  let mut total = 0.0
  let mut r = 1.0
  for x in xs {
    total += x
    r *= combin(total, x)
  }
  num(r)
}

///|
/// SERIESSUM(x, n, m, coefficients)。a1*x^n + a2*x^(n+m) + a3*x^(n+2m) + ...。
/// 根拠: SERIESSUM の文書「数でない引数は #VALUE!」と例
/// （https://support.microsoft.com/en-us/office/seriessum-function-a3ab25b5-1093-4f5b-b084-96c49087f637）。
/// FIXME: coefficients の中の数でない値（空のセルも）を #VALUE! にした。実機で確かめていない
fn fn_seriessum(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 4, 4)
  let x = num_arg(args, 0, ctx)
  let n = num_arg(args, 1, ctx)
  let m = num_arg(args, 2, ctx)
  let mut s = 0.0
  let mut k = 0
  for row in grid_arg(args, 3, ctx) {
    for v in row {
      let a = match v {
        Number(a) => a
        Error(e) => raise Fail(e)
        _ => raise Fail(Value)
      }
      s += a * power(x, n + k.to_double() * m)
      k += 1
    }
  }
  num(s)
}
