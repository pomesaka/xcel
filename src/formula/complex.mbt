///|
/// 複素数の関数（COMPLEX と IM で始まる関数）。複素数は `x+yi` か `x+yj` の文字列で受け渡す。
/// 根拠: 各関数の文書（https://support.microsoft.com/en-us/excel/functions/complex-function など、2026-12-06 に読んだ）。
/// 文書の決まり: 接尾辞は小文字の i と j だけで、大文字は #VALUE!。2 つ以上の複素数を受ける関数は接尾辞がそろっている要がある。
/// `x+yi` の形でない文字列は #NUM!、論理値は #VALUE!（IMCOSH などの文書）。
/// FIXME: 次は文書に無く、実機で確かめていない。接尾辞のそろわない引数を #VALUE! にする。空の値を 0 とする。
/// IMSUM と IMPRODUCT の範囲の中の空のセルを飛ばす。IMDIV の分母が 0、IMLN と IMLOG10 と IMLOG2 の 0、IMPOWER の 0 の
/// 0 以下の乗を #NUM! にし、IMARGUMENT の 0 を #DIV/0! にする。結果の実部と虚部は、ほかの数を文字にするのと同じ 15 桁で書く

///|
priv struct Cx {
  re : Double
  im : Double
}

///|
/// 複素数の引数。接尾辞は文字列に書いてあれば Some。
priv struct CxArg {
  z : Cx
  suffix : Char?
}

///|
/// complex.mbt の関数の仕様。
fn complex_specs() -> Array[FnSpec] {
  [
    spec(
      "COMPLEX",
      Documented(["real_num", "i_num", "[suffix]"]),
      (args, ctx) => {
        let re = num_arg(args, 0, ctx)
        let im = num_arg(args, 1, ctx)
        let suffix = if absent(args, 2) {
          'i'
        } else {
          match text_arg(args, 2, ctx) {
            "i" => 'i'
            "j" => 'j'
            // 文書の例は無いが、空の文字は省いたのと同じにする（FIXME: 実機で確かめていない）
            "" => 'i'
            _ => raise Fail(Value)
          }
        }
        cx_val({ re, im, }, suffix)
      },
      toolpak=true,
    ),
    spec(
      "IMREAL",
      Documented(["inumber"]),
      (args, ctx) => fn_complex_part(Real, args, ctx),
      toolpak=true,
    ),
    spec(
      "IMAGINARY",
      Documented(["inumber"]),
      (args, ctx) => fn_complex_part(Imaginary, args, ctx),
      toolpak=true,
    ),
    spec(
      "IMABS",
      Documented(["inumber"]),
      (args, ctx) => fn_complex_part(Abs, args, ctx),
      toolpak=true,
    ),
    spec(
      "IMARGUMENT",
      Documented(["inumber"]),
      (args, ctx) => fn_complex_part(Argument, args, ctx),
      toolpak=true,
    ),
    spec(
      "IMCONJUGATE",
      Documented(["inumber"]),
      (args, ctx) => complex_unary(Conjugate, args, ctx),
      toolpak=true,
    ),
    spec(
      "IMEXP",
      Documented(["inumber"]),
      (args, ctx) => complex_unary(Exp, args, ctx),
      toolpak=true,
    ),
    spec(
      "IMLN",
      Documented(["inumber"]),
      (args, ctx) => complex_unary(Ln, args, ctx),
      toolpak=true,
    ),
    spec(
      "IMLOG10",
      Documented(["inumber"]),
      (args, ctx) => complex_unary(Log10, args, ctx),
      toolpak=true,
    ),
    spec(
      "IMLOG2",
      Documented(["inumber"]),
      (args, ctx) => complex_unary(Log2, args, ctx),
      toolpak=true,
    ),
    spec(
      "IMSQRT",
      Documented(["inumber"]),
      (args, ctx) => complex_unary(Sqrt, args, ctx),
      toolpak=true,
    ),
    spec(
      "IMSIN",
      Documented(["inumber"]),
      (args, ctx) => complex_unary(Sin, args, ctx),
      toolpak=true,
    ),
    spec(
      "IMCOS",
      Documented(["inumber"]),
      (args, ctx) => complex_unary(Cos, args, ctx),
      toolpak=true,
    ),
    spec(
      "IMTAN",
      Documented(["inumber"]),
      (args, ctx) => complex_unary(Tan, args, ctx),
      prefix=Xlfn,
      toolpak=true,
    ),
    spec(
      "IMCOT",
      Documented(["inumber"]),
      (args, ctx) => complex_unary(Cot, args, ctx),
      prefix=Xlfn,
      toolpak=true,
    ),
    spec(
      "IMSEC",
      Documented(["inumber"]),
      (args, ctx) => complex_unary(Sec, args, ctx),
      prefix=Xlfn,
      toolpak=true,
    ),
    spec(
      "IMCSC",
      Documented(["inumber"]),
      (args, ctx) => complex_unary(Csc, args, ctx),
      prefix=Xlfn,
      toolpak=true,
    ),
    spec(
      "IMSINH",
      Documented(["inumber"]),
      (args, ctx) => complex_unary(Sinh, args, ctx),
      prefix=Xlfn,
      toolpak=true,
    ),
    spec(
      "IMCOSH",
      Documented(["inumber"]),
      (args, ctx) => complex_unary(Cosh, args, ctx),
      prefix=Xlfn,
      toolpak=true,
    ),
    spec(
      "IMSECH",
      Documented(["inumber"]),
      (args, ctx) => complex_unary(Sech, args, ctx),
      prefix=Xlfn,
      toolpak=true,
    ),
    spec(
      "IMCSCH",
      Documented(["inumber"]),
      (args, ctx) => complex_unary(Csch, args, ctx),
      prefix=Xlfn,
      toolpak=true,
    ),
    spec(
      "IMPOWER",
      Documented(["inumber", "number"]),
      (args, ctx) => {
        let a = cx_arg(args, 0, ctx)
        let n = num_arg(args, 1, ctx)
        cx_val(cx_pow(a.z, n), a.suffix.unwrap_or('i'))
      },
      toolpak=true,
    ),
    spec(
      "IMDIV",
      Documented(["inumber1", "inumber2"]),
      (args, ctx) => fn_imdiv_imsub(is_imsub=false, args, ctx),
      toolpak=true,
    ),
    spec(
      "IMSUB",
      Documented(["inumber1", "inumber2"]),
      (args, ctx) => fn_imdiv_imsub(is_imsub=true, args, ctx),
      toolpak=true,
    ),
    spec(
      "IMSUM",
      Documented(["inumber1", "[inumber2]", "..."]),
      (args, ctx) => fn_imsum_improduct(is_imsum=true, args, ctx),
      toolpak=true,
    ),
    spec(
      "IMPRODUCT",
      Documented(["inumber1", "[inumber2]", "..."]),
      (args, ctx) => fn_imsum_improduct(is_imsum=false, args, ctx),
      toolpak=true,
    ),
  ]
}

///|
/// 複素数の部分の関数（IMREAL、IMAGINARY、IMABS、IMARGUMENT）が返すもの。
priv enum ComplexPart {
  Real
  Imaginary
  Abs
  Argument
}

///|
/// IMREAL、IMAGINARY、IMABS、IMARGUMENT。
fn fn_complex_part(
  part : ComplexPart,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let z = cx_arg(args, 0, ctx).z
  num(
    match part {
      Real => z.re
      Imaginary => z.im
      Abs => cx_abs(z)
      Argument => {
        if z.re == 0.0 && z.im == 0.0 {
          raise Fail(Div0)
        }
        @math.atan2(z.im, z.re)
      }
    },
  )
}

///|
/// 複素数を 1 つ受けて複素数を返す関数。i か j の綴りは引数のとおりにする。
fn complex_unary(op : CxFn, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let a = cx_arg(args, 0, ctx)
  cx_val(cx_unary(op, a.z), a.suffix.unwrap_or('i'))
}

///|
/// IMDIV、IMSUB。
fn fn_imdiv_imsub(
  is_imsub~ : Bool,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let a = cx_arg(args, 0, ctx)
  let b = cx_arg(args, 1, ctx)
  // i と j が混ざれば #NUM!（IMSUM と IMPRODUCT は #VALUE!）。根拠は Excel が保存した値
  // （IMDIV("3.1+2j","-3+2i") と IMSUB の同じ組が #NUM!、IMPRODUCT と IMSUM の同じ組が #VALUE!）
  let suffix = same_suffix([a.suffix, b.suffix], mismatch=Num)
  cx_val(
    if is_imsub {
      { re: a.z.re - b.z.re, im: a.z.im - b.z.im, }
    } else {
      cx_div(a.z, b.z)
    },
    suffix,
  )
}

///|
/// IMSUM、IMPRODUCT。
fn fn_imsum_improduct(
  is_imsum~ : Bool,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let suffixes = []
  let mut acc : Cx = if is_imsum {
    { re: 0.0, im: 0.0, }
  } else {
    { re: 1.0, im: 0.0, }
  }
  each_item(args, 0, ctx, (v, in_range) => {
    if in_range && v is Empty {
      return
    }
    let a = cx_value(v)
    suffixes.push(a.suffix)
    acc = if is_imsum {
      { re: acc.re + a.z.re, im: acc.im + a.z.im, }
    } else {
      cx_mul(acc, a.z)
    }
  })
  cx_val(acc, same_suffix(suffixes))
}

///|
/// i 番目の引数を複素数として読む。
fn cx_arg(args : Array[Expr], i : Int32, ctx : Ctx) -> CxArg raise Fail {
  cx_value(value_arg(args, i, ctx))
}

///|
/// 値を複素数として読む。数はそのまま実部、文字は `x+yi` の形で読む。
fn cx_value(v : @core.Value) -> CxArg raise Fail {
  match v {
    Number(x) => { z: { re: x, im: 0.0, }, suffix: None, }
    Empty => { z: { re: 0.0, im: 0.0, }, suffix: None, }
    Text(s) => parse_complex(s)
    Bool(_) => raise Fail(Value)
    Error(e) => raise Fail(e)
  }
}

///|
/// `x+yi` の形の文字を読む。読めなければ #NUM!、接尾辞が大文字なら #VALUE!。
fn parse_complex(s : String) -> CxArg raise Fail {
  let cs = s.to_array()
  if cs.is_empty() {
    return { z: { re: 0.0, im: 0.0, }, suffix: None, }
  }
  let last = cs[cs.length() - 1]
  if last == 'I' || last == 'J' {
    raise Fail(Value)
  }
  if last != 'i' && last != 'j' {
    return { z: { re: real_part(cs, 0, cs.length()), im: 0.0, }, suffix: None, }
  }
  let body = cs.length() - 1
  // 実部と虚部の境は、先頭でなく、指数の e の直後でもない、最後の + か -
  let mut split = -1
  for k = body - 1; k > 0; k = k - 1 {
    if (cs[k] == '+' || cs[k] == '-') && cs[k - 1] != 'e' && cs[k - 1] != 'E' {
      split = k
      break
    }
  }
  let re = if split < 0 { 0.0 } else { real_part(cs, 0, split) }
  let from = if split < 0 { 0 } else { split }
  let coef = String::from_array(cs[from:body])
  let im = match coef {
    "" | "+" => 1.0
    "-" => -1.0
    _ => real_part(cs, from, body)
  }
  { z: { re, im, }, suffix: Some(last), }
}

///|
/// cs[from:to] を 10 進の数として読む。符号、小数点、指数だけを受け、ほかは #NUM!。
fn real_part(cs : Array[Char], from : Int32, to : Int32) -> Double raise Fail {
  if from >= to {
    raise Fail(Num)
  }
  let mut digits = false
  for k = from; k < to; k = k + 1 {
    let c = cs[k]
    if c >= '0' && c <= '9' {
      digits = true
    } else if !(c == '.' || c == '+' || c == '-' || c == 'e' || c == 'E') {
      raise Fail(Num)
    }
  }
  if !digits {
    raise Fail(Num)
  }
  @string.parse_double(String::from_array(cs[from:to])) catch {
    _ => raise Fail(Num)
  }
}

///|
/// 引数の接尾辞。書いたものがそろっていればそれ、無ければ i、そろわなければ mismatch（既定は #VALUE!）。
fn same_suffix(
  suffixes : Array[Char?],
  mismatch~ : @core.ErrorValue = Value,
) -> Char raise Fail {
  let mut out : Char? = None
  for s in suffixes {
    match (out, s) {
      (_, None) => ()
      (None, Some(c)) => out = Some(c)
      (Some(a), Some(b)) if a != b => raise Fail(mismatch)
      _ => ()
    }
  }
  out.unwrap_or('i')
}

///|
/// 複素数を `x+yi` の形の文字の値にする。虚部が 1 と -1 なら係数を書かず、0 なら実部だけ、実部が 0 なら虚部だけを書く
/// （文書の例 COMPLEX(0,1) は i、COMPLEX(1,0) は 1、IMSUB の結果 8+i）。有限でなければ #NUM!。
fn cx_val(z : Cx, suffix : Char) -> Val raise Fail {
  if z.re.is_nan() || z.im.is_nan() || z.re.is_inf() || z.im.is_inf() {
    raise Fail(Num)
  }
  // 指数が -6 以下なら指数表記にする。根拠は Excel が保存した値（IMEXP の "2.24044486393732E-06-2.99158552811404E-07j"
  // と、IMSIN の "0.0000692442674613868-1.00005873951153j"）
  let re = number_to_text(z.re, min_fixed_exp=-5)
  let im = number_to_text(z.im, min_fixed_exp=-5)
  let text = if im == "0" {
    re
  } else {
    let coef = match im {
      "1" => ""
      "-1" => "-"
      _ => im
    }
    let imag = coef + suffix.to_string()
    if re == "0" {
      imag
    } else if im.has_prefix("-") {
      re + imag
    } else {
      re + "+" + imag
    }
  }
  Scalar(Text(text))
}

///|
fn cx_abs(z : Cx) -> Double {
  @math.hypot(z.re, z.im)
}

///|
fn cx_mul(a : Cx, b : Cx) -> Cx {
  { re: a.re * b.re - a.im * b.im, im: a.re * b.im + a.im * b.re, }
}

///|
fn cx_div(a : Cx, b : Cx) -> Cx raise Fail {
  let d = b.re * b.re + b.im * b.im
  if d == 0.0 {
    raise Fail(Num)
  }
  { re: (a.re * b.re + a.im * b.im) / d, im: (a.im * b.re - a.re * b.im) / d, }
}

///|
fn cx_ln(z : Cx) -> Cx raise Fail {
  if z.re == 0.0 && z.im == 0.0 {
    raise Fail(Num)
  }
  { re: @math.ln(cx_abs(z)), im: @math.atan2(z.im, z.re), }
}

///|
/// 乗は極形式で計算する（文書の例 IMPOWER("2+3i",3) は -46+9.00000000000001i で、極形式の誤差が出る）。
fn cx_pow(z : Cx, n : Double) -> Cx raise Fail {
  if z.re == 0.0 && z.im == 0.0 {
    if n <= 0.0 {
      raise Fail(Num)
    }
    return { re: 0.0, im: 0.0, }
  }
  let r = @math.pow(cx_abs(z), n)
  let t = @math.atan2(z.im, z.re) * n
  { re: r * @math.cos(t), im: r * @math.sin(t), }
}

///|
/// 複素数を 1 つ受ける関数（IMCONJUGATE から IMCSCH）。
priv enum CxFn {
  Conjugate
  Exp
  Ln
  Log10
  Log2
  Sqrt
  Sin
  Cos
  Tan
  Cot
  Sec
  Csc
  Sinh
  Cosh
  Sech
  Csch
}

///|
fn cx_unary(op : CxFn, z : Cx) -> Cx raise Fail {
  let one : Cx = { re: 1.0, im: 0.0, }
  let (x, y) = (z.re, z.im)
  let sin : Cx = {
    re: @math.sin(x) * @math.cosh(y),
    im: @math.cos(x) * @math.sinh(y),
  }
  let cos : Cx = {
    re: @math.cos(x) * @math.cosh(y),
    im: -@math.sin(x) * @math.sinh(y),
  }
  let sinh : Cx = {
    re: @math.sinh(x) * @math.cos(y),
    im: @math.cosh(x) * @math.sin(y),
  }
  let cosh : Cx = {
    re: @math.cosh(x) * @math.cos(y),
    im: @math.sinh(x) * @math.sin(y),
  }
  match op {
    Conjugate => { re: x, im: -y, }
    Exp => { re: @math.exp(x) * @math.cos(y), im: @math.exp(x) * @math.sin(y), }
    Ln => cx_ln(z)
    Log10 => {
      let l = cx_ln(z)
      { re: l.re / @math.ln(10.0), im: l.im / @math.ln(10.0), }
    }
    Log2 => {
      let l = cx_ln(z)
      { re: l.re / @math.ln(2.0), im: l.im / @math.ln(2.0), }
    }
    Sqrt => cx_pow(z, 0.5)
    Sin => sin
    Cos => cos
    Tan => {
      // tan(x+iy) = (sin 2x + i sinh 2y) / (cos 2x + cosh 2y)。sin/cos で割ると文書の例と実部の桁が違った
      let d = @math.cos(2.0 * x) + @math.cosh(2.0 * y)
      if d == 0.0 {
        raise Fail(Num)
      }
      { re: @math.sin(2.0 * x) / d, im: @math.sinh(2.0 * y) / d, }
    }
    Cot => {
      // cot(x+iy) = (sin 2x - i sinh 2y) / (cosh 2y - cos 2x)。cos/sin で割ると文書の例と最後の桁が違った
      let d = @math.cosh(2.0 * y) - @math.cos(2.0 * x)
      if d == 0.0 {
        raise Fail(Num)
      }
      { re: @math.sin(2.0 * x) / d, im: -@math.sinh(2.0 * y) / d, }
    }
    Sec => {
      // sec(x+iy) = (2 cos x cosh y + i 2 sin x sinh y) / (cos 2x + cosh 2y)。1/cos で割ると文書の例と実部の桁が違った
      let d = @math.cos(2.0 * x) + @math.cosh(2.0 * y)
      if d == 0.0 {
        raise Fail(Num)
      }
      {
        re: 2.0 * @math.cos(x) * @math.cosh(y) / d,
        im: 2.0 * @math.sin(x) * @math.sinh(y) / d,
      }
    }
    Csc => cx_div(one, sin)
    Sinh => sinh
    Cosh => cosh
    Sech => cx_div(one, cosh)
    Csch => cx_div(one, sinh)
  }
}
