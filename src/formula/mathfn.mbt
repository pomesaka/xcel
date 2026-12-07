///|
/// 数学と三角の関数（切り捨てと符号、指数と対数、三角と双曲線、倍数への丸め、組み合わせ、最大公約数）。

///|
/// mathfn.mbt の関数の仕様。
fn math_specs() -> Array[FnSpec] {
  [
    spec("TRUNC", Documented(["number", "[num_digits]"]), (args, ctx) => {
      let x = num_arg(args, 0, ctx)
      let d = if absent(args, 1) { 0 } else { int_trunc(num_arg(args, 1, ctx)) }
      num(round_digits(TowardZero, x, d))
    }),
    spec("SIGN", Documented(["number"]), (args, ctx) => {
      let x = num_arg(args, 0, ctx)
      num(if x > 0.0 { 1.0 } else if x < 0.0 { -1.0 } else { 0.0 })
    }),
    spec("PI", Documented([]), (_, _) => num(@math.PI)),
    spec("EXP", Documented(["number"]), (args, ctx) => {
      num(@math.exp(num_arg(args, 0, ctx)))
    }),
    spec("LN", Documented(["number"]), (args, ctx) => {
      fn_ln_log10(is_ln=true, args, ctx)
    }),
    spec("LOG10", Documented(["number"]), (args, ctx) => {
      fn_ln_log10(is_ln=false, args, ctx)
    }),
    spec("LOG", Documented(["number", "[base]"]), (args, ctx) => {
      let x = positive(num_arg(args, 0, ctx))
      let base = positive(opt_num(args, 1, 10.0, ctx))
      if base == 1.0 {
        raise Fail(Div0)
      }
      num(@math.ln(x) / @math.ln(base))
    }),
    spec("SIN", Documented(["number"]), (args, ctx) => {
      unary(args, ctx, @math.sin)
    }),
    spec("COS", Documented(["number"]), (args, ctx) => {
      unary(args, ctx, @math.cos)
    }),
    spec("TAN", Documented(["number"]), (args, ctx) => {
      unary(args, ctx, @math.tan)
    }),
    spec("ATAN", Documented(["number"]), (args, ctx) => {
      unary(args, ctx, @math.atan)
    }),
    spec("SINH", Documented(["number"]), (args, ctx) => {
      unary(args, ctx, @math.sinh)
    }),
    spec("COSH", Documented(["number"]), (args, ctx) => {
      unary(args, ctx, @math.cosh)
    }),
    spec("TANH", Documented(["number"]), (args, ctx) => {
      unary(args, ctx, @math.tanh)
    }),
    spec("ASINH", Documented(["number"]), (args, ctx) => {
      unary(args, ctx, @math.asinh)
    }),
    spec("ASIN", Documented(["number"]), (args, ctx) => {
      fn_asin_acos(is_asin=true, args, ctx)
    }),
    spec("ACOS", Documented(["number"]), (args, ctx) => {
      fn_asin_acos(is_asin=false, args, ctx)
    }),
    spec("ACOSH", Documented(["number"]), (args, ctx) => {
      let x = num_arg(args, 0, ctx)
      if x < 1.0 {
        raise Fail(Num)
      }
      num(@math.acosh(x))
    }),
    spec("ATANH", Documented(["number"]), (args, ctx) => {
      let x = num_arg(args, 0, ctx)
      if x <= -1.0 || x >= 1.0 {
        raise Fail(Num)
      }
      num(@math.atanh(x))
    }),
    // 根拠: ATAN2 の文書「ATAN2(x_num, y_num)。両方 0 なら #DIV/0!」
    // （https://support.microsoft.com/en-us/office/atan2-function-c04592ab-b9e3-4908-b428-c96b3a565033）
    spec("ATAN2", Documented(["x_num", "y_num"]), (args, ctx) => {
      let x = num_arg(args, 0, ctx)
      let y = num_arg(args, 1, ctx)
      if x == 0.0 && y == 0.0 {
        raise Fail(Div0)
      }
      num(@math.atan2(y, x))
    }),
    spec(
      "COT",
      Documented(["number"]),
      (args, ctx) => fn_reciprocal_trig(Tan, args, ctx),
      prefix=Xlfn,
    ),
    spec(
      "CSC",
      Documented(["number"]),
      (args, ctx) => fn_reciprocal_trig(Sin, args, ctx),
      prefix=Xlfn,
    ),
    spec(
      "SEC",
      Documented(["number"]),
      (args, ctx) => fn_reciprocal_trig(Cos, args, ctx),
      prefix=Xlfn,
    ),
    spec(
      "COTH",
      Documented(["number"]),
      (args, ctx) => fn_reciprocal_trig(Tanh, args, ctx),
      prefix=Xlfn,
    ),
    spec(
      "CSCH",
      Documented(["number"]),
      (args, ctx) => fn_reciprocal_trig(Sinh, args, ctx),
      prefix=Xlfn,
    ),
    spec(
      "SECH",
      Documented(["number"]),
      (args, ctx) => fn_reciprocal_trig(Cosh, args, ctx),
      prefix=Xlfn,
    ),
    spec(
      "ACOT",
      Documented(["number"]),
      (args, ctx) => num(@math.PI / 2.0 - @math.atan(num_arg(args, 0, ctx))),
      prefix=Xlfn,
    ),
    spec(
      "ACOTH",
      Documented(["number"]),
      (args, ctx) => {
        let x = num_arg(args, 0, ctx)
        if x.abs() <= 1.0 {
          raise Fail(Num)
        }
        num(0.5 * @math.ln((x + 1.0) / (x - 1.0)))
      },
      prefix=Xlfn,
    ),
    spec("DEGREES", Documented(["angle"]), (args, ctx) => {
      num(num_arg(args, 0, ctx) * 180.0 / @math.PI)
    }),
    spec("RADIANS", Documented(["angle"]), (args, ctx) => {
      num(num_arg(args, 0, ctx) * @math.PI / 180.0)
    }),
    spec("EVEN", Documented(["number"]), (args, ctx) => {
      fn_even_odd(is_even=true, args, ctx)
    }),
    spec("ODD", Documented(["number"]), (args, ctx) => {
      fn_even_odd(is_even=false, args, ctx)
    }),
    spec("FACT", Documented(["number"]), (args, ctx) => {
      fn_factorial(is_fact=true, args, ctx)
    }),
    spec(
      "FACTDOUBLE",
      Documented(["number"]),
      (args, ctx) => fn_factorial(is_fact=false, args, ctx),
      toolpak=true,
    ),
    spec("COMBIN", Documented(["number", "number_chosen"]), (args, ctx) => {
      fn_combin_permut(Combination, args, ctx)
    }),
    spec("PERMUT", Documented(["number", "number_chosen"]), (args, ctx) => {
      fn_combin_permut(Permutation, args, ctx)
    }),
    spec(
      "COMBINA",
      Documented(["number", "number_chosen"]),
      (args, ctx) => {
        let n = num_arg(args, 0, ctx).floor()
        let k = num_arg(args, 1, ctx).floor()
        if n < 0.0 || k < 0.0 || (n == 0.0 && k > 0.0) {
          raise Fail(Num)
        }
        num(if k == 0.0 { 1.0 } else { combin(n + k - 1.0, k) })
      },
      prefix=Xlfn,
    ),
    spec(
      "PERMUTATIONA",
      Documented(["number", "number-chosen"]),
      (args, ctx) => {
        let n = num_arg(args, 0, ctx).floor()
        let k = num_arg(args, 1, ctx).floor()
        if n < 0.0 || k < 0.0 {
          raise Fail(Num)
        }
        num(@math.pow(n, k))
      },
      prefix=Xlfn,
    ),
    spec(
      "GCD",
      Documented(["number1", "[number2]", "..."]),
      (args, ctx) => fn_gcd_lcm(is_gcd=true, args, ctx),
      toolpak=true,
    ),
    spec(
      "LCM",
      Documented(["number1", "[number2]", "..."]),
      (args, ctx) => fn_gcd_lcm(is_gcd=false, args, ctx),
      toolpak=true,
    ),
    // 根拠: QUOTIENT の文書「割り算の整数部（余りは捨てる）」
    // （https://support.microsoft.com/en-us/office/quotient-function-9f7bf099-2a18-4282-8fa4-65290cc99dee）
    spec(
      "QUOTIENT",
      Documented(["numerator", "denominator"]),
      (args, ctx) => {
        let n = num_arg(args, 0, ctx)
        let d = num_arg(args, 1, ctx)
        if d == 0.0 {
          raise Fail(Div0)
        }
        let q = @core.round15(n / d)
        num(if q < 0.0 { q.ceil() } else { q.floor() })
      },
      toolpak=true,
    ),
    spec("SUMSQ", Documented(["number1", "[number2]", "..."]), (args, ctx) => {
      let mut s = 0.0
      each_number(args, ctx, x => s += x * x)
      num(s)
    }),
    spec("SUMX2MY2", Documented(["array_x", "array_y"]), (args, ctx) => {
      fn_pair_sum(SquareDiff, args, ctx)
    }),
    spec("SUMX2PY2", Documented(["array_x", "array_y"]), (args, ctx) => {
      fn_pair_sum(SquareSum, args, ctx)
    }),
    spec("SUMXMY2", Documented(["array_x", "array_y"]), (args, ctx) => {
      fn_pair_sum(DiffSquare, args, ctx)
    }),
    spec("CEILING", Documented(["number", "significance"]), (args, ctx) => {
      fn_ceiling_floor(Up, args, ctx)
    }),
    spec("FLOOR", Documented(["number", "significance"]), (args, ctx) => {
      fn_ceiling_floor(Down, args, ctx)
    }),
    spec(
      "CEILING.PRECISE",
      Documented(["number", "[significance]"]),
      (args, ctx) => fn_ceiling_floor_precise(is_floor_precise=false, args, ctx),
      prefix=Xlfn,
    ),
    spec("ISO.CEILING", Documented(["number", "[significance]"]), (args, ctx) => {
      fn_ceiling_floor_precise(is_floor_precise=false, args, ctx)
    }),
    spec(
      "FLOOR.PRECISE",
      Documented(["number", "[significance]"]),
      (args, ctx) => fn_ceiling_floor_precise(is_floor_precise=true, args, ctx),
      prefix=Xlfn,
    ),
  ]
}

///|
/// LN、LOG10。
/// 根拠: LN の文書（正の実数の自然対数）、LOG の文書（base を省くと 10）
/// （https://support.microsoft.com/en-us/office/log-function-4e82f196-1ca9-4747-8fb0-6c4a3abb3280）
fn fn_ln_log10(is_ln~ : Bool, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let x = positive(num_arg(args, 0, ctx))
  num(if is_ln { @math.ln(x) } else { @math.log10(x) })
}

///|
/// ASIN、ACOS。
fn fn_asin_acos(
  is_asin~ : Bool,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let x = num_arg(args, 0, ctx)
  if x < -1.0 || x > 1.0 {
    raise Fail(Num)
  }
  num(if is_asin { @math.asin(x) } else { @math.acos(x) })
}

///|
/// 逆数を取る三角関数と双曲線関数（COT、CSC、SEC、COTH、CSCH、SECH）が割る元の関数。
priv enum Reciprocal {
  Tan
  Sin
  Cos
  Tanh
  Sinh
  Cosh
}

///|
/// COT、CSC、SEC、COTH、CSCH、SECH。
fn fn_reciprocal_trig(
  fn_of : Reciprocal,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let x = num_arg(args, 0, ctx)
  let d = match fn_of {
    Tan => @math.tan(x)
    Sin => @math.sin(x)
    Cos => @math.cos(x)
    Tanh => @math.tanh(x)
    Sinh => @math.sinh(x)
    Cosh => @math.cosh(x)
  }
  if d == 0.0 {
    raise Fail(Div0)
  }
  num(1.0 / d)
}

///|
/// EVEN、ODD。
/// 根拠: EVEN の文書「0 から遠い方の偶数に切り上げる」
/// （https://support.microsoft.com/en-us/office/even-function-197b5f06-c795-4c1e-8696-3c3b8a646cf9）
fn fn_even_odd(
  is_even~ : Bool,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let x = num_arg(args, 0, ctx)
  let a = @core.round15(x.abs()).ceil()
  let r = if is_even {
    if a % 2.0 == 0.0 {
      a
    } else {
      a + 1.0
    }
  } else if a % 2.0 == 1.0 {
    a
  } else {
    a + 1.0
  }
  num(if x < 0.0 { -r } else { r })
}

///|
/// FACT、FACTDOUBLE。
/// 根拠: FACT の文書「整数でなければ切り捨て、負なら #NUM!」
/// （https://support.microsoft.com/en-us/office/fact-function-ca8588c2-15f2-41c0-8e8c-c11bd471a4f3）
fn fn_factorial(
  is_fact~ : Bool,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let x = num_arg(args, 0, ctx).floor()
  if x < 0.0 {
    raise Fail(Num)
  }
  let step = if is_fact { 1.0 } else { 2.0 }
  let mut p = 1.0
  let mut k = x
  while k > 1.0 {
    p *= k
    k -= step
    if p.is_inf() {
      raise Fail(Num)
    }
  }
  num(p)
}

///|
/// 組み合わせ（COMBIN）か順列（PERMUT）か。
priv enum Selection {
  Combination
  Permutation
}

///|
/// COMBIN、PERMUT。
/// 根拠: COMBIN の文書「引数は切り捨て。number が 0 より小さいか、number_chosen が 0 より小さいか
/// number より大きければ #NUM!」（https://support.microsoft.com/en-us/office/combin-function-12a3f276-0a21-423a-8de6-06990aaf638a）
fn fn_combin_permut(
  kind : Selection,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let n = num_arg(args, 0, ctx).floor()
  let k = num_arg(args, 1, ctx).floor()
  // 根拠: PERMUT の文書「number が 0 以下か number_chosen が負、number が number_chosen より小さければ #NUM!」
  if n < 0.0 || k < 0.0 || n < k || (kind is Permutation && n == 0.0) {
    raise Fail(Num)
  }
  num(if kind is Combination { combin(n, k) } else { permut(n, k) })
}

///|
/// GCD、LCM。
/// 根拠: GCD の文書「値は切り捨て、負の値があれば #NUM!」
/// （https://support.microsoft.com/en-us/office/gcd-function-d5107a51-69e3-461f-8e4c-ddfc21b5073a）
fn fn_gcd_lcm(is_gcd~ : Bool, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  // 1 つのセルの参照が数でなければ（空、文字、論理値）#VALUE!。根拠は Excel が保存した値（空のセル、"ciao" のセル、
  // TRUE のセルを渡した GCD と LCM が #VALUE!）。FIXME: 範囲の中の数でない値は、これまでどおり飛ばす（未検証）
  for a in args {
    if eval(a, ctx) is Ref(sheet, r) && r.start == r.end {
      match cell_value(ctx, sheet, r.start) {
        Number(_) => ()
        Error(e) => raise Fail(e)
        _ => raise Fail(Value)
      }
    }
  }
  let xs = numbers_of(args, ctx).map(x => x.floor())
  if xs.length() == 0 || xs.iter().any(x => x < 0.0 || x >= 9007199254740992.0) {
    raise Fail(Num)
  }
  let mut acc = if is_gcd { 0.0 } else { 1.0 }
  for x in xs {
    acc = if is_gcd {
      gcd(acc, x)
    } else if acc == 0.0 || x == 0.0 {
      0.0
    } else {
      acc / gcd(acc, x) * x
    }
  }
  num(acc)
}

///|
/// 2 つの配列の組の和（SUMX2MY2、SUMX2PY2、SUMXMY2）の、1 組ごとの項。
priv enum PairSum {
  SquareDiff
  SquareSum
  DiffSquare
}

///|
/// SUMX2MY2、SUMX2PY2、SUMXMY2。
/// 数の組が 1 つも無ければ #DIV/0!。根拠: Excel が保存した値（POI と formulas のコーパス。空のセル、文字、論理値の
/// 組だけの並びは 3 つの関数とも #DIV/0! だった）
fn fn_pair_sum(term : PairSum, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let (xs, ys) = pairs(args, ctx)
  if xs.length() == 0 {
    raise Fail(Div0)
  }
  let mut s = 0.0
  for i, x in xs {
    let y = ys[i]
    s += match term {
      SquareDiff => x * x - y * y
      SquareSum => x * x + y * y
      DiffSquare => (x - y) * (x - y)
    }
  }
  num(s)
}

///|
/// CEILING と FLOOR の丸める向き。
priv enum Toward {
  Up
  Down
}

///|
/// CEILING、FLOOR。
/// 根拠: CEILING の文書「number が正で significance が負なら #NUM!。負の number を負の significance で丸めると
/// 0 から遠い方へ、正の significance で丸めると 0 の方へ」
/// （https://support.microsoft.com/en-us/office/ceiling-function-0a5cd7c8-0720-4f0a-bd2c-c943e510899f）
/// 根拠: FLOOR の文書（https://support.microsoft.com/en-us/office/floor-function-14bb497c-24f2-4e04-b327-b0b4de5a8886）
fn fn_ceiling_floor(
  toward : Toward,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let x = num_arg(args, 0, ctx)
  let sig = num_arg(args, 1, ctx)
  if x > 0.0 && sig < 0.0 {
    raise Fail(Num)
  }
  if sig == 0.0 {
    if toward is Down && x != 0.0 {
      raise Fail(Div0)
    }
    return num(0.0)
  }
  let q = @core.round15(x / sig)
  num(@core.round15((if toward is Up { q.ceil() } else { q.floor() }) * sig))
}

///|
/// CEILING.PRECISE、ISO.CEILING、FLOOR.PRECISE。
/// 根拠: CEILING.PRECISE の文書「significance の符号に関わらず大きい方へ丸める。0 なら 0」
/// （https://support.microsoft.com/en-us/office/ceiling-precise-function-f366a774-527a-4c92-ba49-af0a196e66cb）
fn fn_ceiling_floor_precise(
  is_floor_precise~ : Bool,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let x = num_arg(args, 0, ctx)
  let sig = opt_num(args, 1, 1.0, ctx).abs()
  if sig == 0.0 {
    return num(0.0)
  }
  let q = @core.round15(x / sig)
  num(
    @core.round15((if is_floor_precise { q.floor() } else { q.ceil() }) * sig),
  )
}

///|
fn positive(x : Double) -> Double raise Fail {
  if x <= 0.0 {
    raise Fail(Num)
  }
  x
}

///|
fn unary(
  args : Array[Expr],
  ctx : Ctx,
  f : (Double) -> Double,
) -> Val raise Fail {
  num(f(num_arg(args, 0, ctx)))
}

///|
fn combin(n : Double, k : Double) -> Double raise Fail {
  let k = @cmp.minimum(k, n - k)
  let mut r = 1.0
  let mut i = 1.0
  while i <= k {
    r = r * (n - k + i) / i
    i += 1.0
  }
  finite(r.round())
}

///|
fn permut(n : Double, k : Double) -> Double raise Fail {
  let mut r = 1.0
  let mut i = 0.0
  while i < k {
    r *= n - i
    i += 1.0
  }
  finite(r)
}

///|
fn gcd(a : Double, b : Double) -> Double {
  let mut x = a
  let mut y = b
  while y != 0.0 {
    let t = x % y
    x = y
    y = t
  }
  x
}
