///|
/// 数学と三角の関数（切り捨てと符号、指数と対数、三角と双曲線、倍数への丸め、組み合わせ、最大公約数）。

///|
/// mathfn.mbt の関数を呼ぶ。名前が無ければ None。
fn dispatch_math(
  name : String,
  args : Array[Expr],
  ctx : Ctx,
) -> Val? raise Fail {
  let v = match name {
    "TRUNC" => {
      check_argc(args, 1, 2)
      let x = num_arg(args, 0, ctx)
      let d = if absent(args, 1) { 0 } else { int_trunc(num_arg(args, 1, ctx)) }
      num(round_digits("ROUNDDOWN", x, d))
    }
    "SIGN" => {
      check_argc(args, 1, 1)
      let x = num_arg(args, 0, ctx)
      num(if x > 0.0 { 1.0 } else if x < 0.0 { -1.0 } else { 0.0 })
    }
    "PI" => {
      check_argc(args, 0, 0)
      num(@math.PI)
    }
    "EXP" => {
      check_argc(args, 1, 1)
      num(@math.exp(num_arg(args, 0, ctx)))
    }
    // 根拠: LN の文書（正の実数の自然対数）、LOG の文書（base を省くと 10）
    // （https://support.microsoft.com/en-us/office/log-function-4e82f196-1ca9-4747-8fb0-6c4a3abb3280）
    "LN" | "LOG10" => {
      check_argc(args, 1, 1)
      let x = positive(num_arg(args, 0, ctx))
      num(if name == "LN" { @math.ln(x) } else { @math.log10(x) })
    }
    "LOG" => {
      check_argc(args, 1, 2)
      let x = positive(num_arg(args, 0, ctx))
      let base = positive(opt_num(args, 1, 10.0, ctx))
      if base == 1.0 {
        raise Fail(Div0)
      }
      num(@math.ln(x) / @math.ln(base))
    }
    "SIN" => unary(args, ctx, @math.sin)
    "COS" => unary(args, ctx, @math.cos)
    "TAN" => unary(args, ctx, @math.tan)
    "ATAN" => unary(args, ctx, @math.atan)
    "SINH" => unary(args, ctx, @math.sinh)
    "COSH" => unary(args, ctx, @math.cosh)
    "TANH" => unary(args, ctx, @math.tanh)
    "ASINH" => unary(args, ctx, @math.asinh)
    "ASIN" | "ACOS" => {
      check_argc(args, 1, 1)
      let x = num_arg(args, 0, ctx)
      if x < -1.0 || x > 1.0 {
        raise Fail(Num)
      }
      num(if name == "ASIN" { @math.asin(x) } else { @math.acos(x) })
    }
    "ACOSH" => {
      check_argc(args, 1, 1)
      let x = num_arg(args, 0, ctx)
      if x < 1.0 {
        raise Fail(Num)
      }
      num(@math.acosh(x))
    }
    "ATANH" => {
      check_argc(args, 1, 1)
      let x = num_arg(args, 0, ctx)
      if x <= -1.0 || x >= 1.0 {
        raise Fail(Num)
      }
      num(@math.atanh(x))
    }
    // 根拠: ATAN2 の文書「ATAN2(x_num, y_num)。両方 0 なら #DIV/0!」
    // （https://support.microsoft.com/en-us/office/atan2-function-c04592ab-b9e3-4908-b428-c96b3a565033）
    "ATAN2" => {
      check_argc(args, 2, 2)
      let x = num_arg(args, 0, ctx)
      let y = num_arg(args, 1, ctx)
      if x == 0.0 && y == 0.0 {
        raise Fail(Div0)
      }
      num(@math.atan2(y, x))
    }
    "COT" | "CSC" | "SEC" | "COTH" | "CSCH" | "SECH" => {
      check_argc(args, 1, 1)
      let x = num_arg(args, 0, ctx)
      let d = match name {
        "COT" => @math.tan(x)
        "CSC" => @math.sin(x)
        "SEC" => @math.cos(x)
        "COTH" => @math.tanh(x)
        "CSCH" => @math.sinh(x)
        _ => @math.cosh(x)
      }
      if d == 0.0 {
        raise Fail(Div0)
      }
      num(1.0 / d)
    }
    "ACOT" => {
      check_argc(args, 1, 1)
      num(@math.PI / 2.0 - @math.atan(num_arg(args, 0, ctx)))
    }
    "ACOTH" => {
      check_argc(args, 1, 1)
      let x = num_arg(args, 0, ctx)
      if x.abs() <= 1.0 {
        raise Fail(Num)
      }
      num(0.5 * @math.ln((x + 1.0) / (x - 1.0)))
    }
    "DEGREES" => {
      check_argc(args, 1, 1)
      num(num_arg(args, 0, ctx) * 180.0 / @math.PI)
    }
    "RADIANS" => {
      check_argc(args, 1, 1)
      num(num_arg(args, 0, ctx) * @math.PI / 180.0)
    }
    // 根拠: EVEN の文書「0 から遠い方の偶数に切り上げる」
    // （https://support.microsoft.com/en-us/office/even-function-197b5f06-c795-4c1e-8696-3c3b8a646cf9）
    "EVEN" | "ODD" => {
      check_argc(args, 1, 1)
      let x = num_arg(args, 0, ctx)
      let a = @core.round15(x.abs()).ceil()
      let r = if name == "EVEN" {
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
    // 根拠: FACT の文書「整数でなければ切り捨て、負なら #NUM!」
    // （https://support.microsoft.com/en-us/office/fact-function-ca8588c2-15f2-41c0-8e8c-c11bd471a4f3）
    "FACT" | "FACTDOUBLE" => {
      check_argc(args, 1, 1)
      let x = num_arg(args, 0, ctx).floor()
      if x < 0.0 {
        raise Fail(Num)
      }
      let step = if name == "FACT" { 1.0 } else { 2.0 }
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
    // 根拠: COMBIN の文書「引数は切り捨て。number が 0 より小さいか、number_chosen が 0 より小さいか
    // number より大きければ #NUM!」（https://support.microsoft.com/en-us/office/combin-function-12a3f276-0a21-423a-8de6-06990aaf638a）
    "COMBIN" | "PERMUT" => {
      check_argc(args, 2, 2)
      let n = num_arg(args, 0, ctx).floor()
      let k = num_arg(args, 1, ctx).floor()
      // 根拠: PERMUT の文書「number が 0 以下か number_chosen が負、number が number_chosen より小さければ #NUM!」
      if n < 0.0 || k < 0.0 || n < k || (name == "PERMUT" && n == 0.0) {
        raise Fail(Num)
      }
      num(if name == "COMBIN" { combin(n, k) } else { permut(n, k) })
    }
    "COMBINA" => {
      check_argc(args, 2, 2)
      let n = num_arg(args, 0, ctx).floor()
      let k = num_arg(args, 1, ctx).floor()
      if n < 0.0 || k < 0.0 || (n == 0.0 && k > 0.0) {
        raise Fail(Num)
      }
      num(if k == 0.0 { 1.0 } else { combin(n + k - 1.0, k) })
    }
    "PERMUTATIONA" => {
      check_argc(args, 2, 2)
      let n = num_arg(args, 0, ctx).floor()
      let k = num_arg(args, 1, ctx).floor()
      if n < 0.0 || k < 0.0 {
        raise Fail(Num)
      }
      num(@math.pow(n, k))
    }
    // 根拠: GCD の文書「値は切り捨て、負の値があれば #NUM!」
    // （https://support.microsoft.com/en-us/office/gcd-function-d5107a51-69e3-461f-8e4c-ddfc21b5073a）
    "GCD" | "LCM" => {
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
      if xs.length() == 0 ||
        xs.iter().any(x => x < 0.0 || x >= 9007199254740992.0) {
        raise Fail(Num)
      }
      let mut acc = if name == "GCD" { 0.0 } else { 1.0 }
      for x in xs {
        acc = if name == "GCD" {
          gcd(acc, x)
        } else if acc == 0.0 || x == 0.0 {
          0.0
        } else {
          acc / gcd(acc, x) * x
        }
      }
      num(acc)
    }
    // 根拠: QUOTIENT の文書「割り算の整数部（余りは捨てる）」
    // （https://support.microsoft.com/en-us/office/quotient-function-9f7bf099-2a18-4282-8fa4-65290cc99dee）
    "QUOTIENT" => {
      check_argc(args, 2, 2)
      let n = num_arg(args, 0, ctx)
      let d = num_arg(args, 1, ctx)
      if d == 0.0 {
        raise Fail(Div0)
      }
      let q = @core.round15(n / d)
      num(if q < 0.0 { q.ceil() } else { q.floor() })
    }
    "SUMSQ" => {
      let mut s = 0.0
      each_number(args, ctx, x => s += x * x)
      num(s)
    }
    // 数の組が 1 つも無ければ #DIV/0!。根拠: Excel が保存した値（POI と formulas のコーパス。空のセル、文字、論理値の
    // 組だけの並びは 3 つの関数とも #DIV/0! だった）
    "SUMX2MY2" | "SUMX2PY2" | "SUMXMY2" => {
      let (xs, ys) = pairs(args, ctx)
      if xs.length() == 0 {
        raise Fail(Div0)
      }
      let mut s = 0.0
      for i, x in xs {
        let y = ys[i]
        s += match name {
          "SUMX2MY2" => x * x - y * y
          "SUMX2PY2" => x * x + y * y
          _ => (x - y) * (x - y)
        }
      }
      num(s)
    }
    // 根拠: CEILING の文書「number が正で significance が負なら #NUM!。負の number を負の significance で丸めると
    // 0 から遠い方へ、正の significance で丸めると 0 の方へ」
    // （https://support.microsoft.com/en-us/office/ceiling-function-0a5cd7c8-0720-4f0a-bd2c-c943e510899f）
    // 根拠: FLOOR の文書（https://support.microsoft.com/en-us/office/floor-function-14bb497c-24f2-4e04-b327-b0b4de5a8886）
    "CEILING" | "FLOOR" => {
      check_argc(args, 2, 2)
      let x = num_arg(args, 0, ctx)
      let sig = num_arg(args, 1, ctx)
      if x > 0.0 && sig < 0.0 {
        raise Fail(Num)
      }
      if sig == 0.0 {
        if name == "FLOOR" && x != 0.0 {
          raise Fail(Div0)
        }
        return Some(num(0.0))
      }
      let q = @core.round15(x / sig)
      num(
        @core.round15(
          (if name == "CEILING" { q.ceil() } else { q.floor() }) * sig,
        ),
      )
    }
    // 根拠: CEILING.PRECISE の文書「significance の符号に関わらず大きい方へ丸める。0 なら 0」
    // （https://support.microsoft.com/en-us/office/ceiling-precise-function-f366a774-527a-4c92-ba49-af0a196e66cb）
    "CEILING.PRECISE" | "ISO.CEILING" | "FLOOR.PRECISE" => {
      check_argc(args, 1, 2)
      let x = num_arg(args, 0, ctx)
      let sig = opt_num(args, 1, 1.0, ctx).abs()
      if sig == 0.0 {
        return Some(num(0.0))
      }
      let q = @core.round15(x / sig)
      num(
        @core.round15(
          (if name == "FLOOR.PRECISE" { q.floor() } else { q.ceil() }) * sig,
        ),
      )
    }
    _ => return None
  }
  Some(v)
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
  check_argc(args, 1, 1)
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
