///|
/// エンジニアリングの関数（2 進、8 進、10 進、16 進の変換、DELTA、GESTEP、誤差関数、単位の変換、ビットの演算）。

///|
/// engineering.mbt の関数の仕様。
fn engineering_specs() -> Array[FnSpec] {
  [
    spec(
      "BIN2DEC",
      Documented(["number"]),
      by_name("BIN2DEC", impl_bin2dec),
      toolpak=true,
    ),
    spec(
      "OCT2DEC",
      Documented(["number"]),
      by_name("OCT2DEC", impl_bin2dec),
      toolpak=true,
    ),
    spec(
      "HEX2DEC",
      Documented(["number"]),
      by_name("HEX2DEC", impl_bin2dec),
      toolpak=true,
    ),
    spec(
      "BIN2OCT",
      Documented(["number", "[places]"]),
      by_name("BIN2OCT", impl_bin2oct),
      toolpak=true,
    ),
    spec(
      "BIN2HEX",
      Documented(["number", "[places]"]),
      by_name("BIN2HEX", impl_bin2oct),
      toolpak=true,
    ),
    spec(
      "OCT2BIN",
      Documented(["number", "[places]"]),
      by_name("OCT2BIN", impl_bin2oct),
      toolpak=true,
    ),
    spec(
      "OCT2HEX",
      Documented(["number", "[places]"]),
      by_name("OCT2HEX", impl_bin2oct),
      toolpak=true,
    ),
    spec(
      "HEX2BIN",
      Documented(["number", "[places]"]),
      by_name("HEX2BIN", impl_bin2oct),
      toolpak=true,
    ),
    spec(
      "HEX2OCT",
      Documented(["number", "[places]"]),
      by_name("HEX2OCT", impl_bin2oct),
      toolpak=true,
    ),
    spec(
      "DEC2BIN",
      Documented(["number", "[places]"]),
      by_name("DEC2BIN", impl_bin2oct),
      toolpak=true,
    ),
    spec(
      "DEC2OCT",
      Documented(["number", "[places]"]),
      by_name("DEC2OCT", impl_bin2oct),
      toolpak=true,
    ),
    spec(
      "DEC2HEX",
      Documented(["number", "[places]"]),
      by_name("DEC2HEX", impl_bin2oct),
      toolpak=true,
    ),
    spec(
      "BITAND",
      Documented(["number1", "number2"]),
      by_name("BITAND", impl_bitand),
      prefix=Xlfn,
    ),
    spec(
      "BITOR",
      Documented(["number1", "number2"]),
      by_name("BITOR", impl_bitand),
      prefix=Xlfn,
    ),
    spec(
      "BITXOR",
      Documented(["number1", "number2"]),
      by_name("BITXOR", impl_bitand),
      prefix=Xlfn,
    ),
    spec(
      "BITLSHIFT",
      Documented(["number", "shift_amount"]),
      by_name("BITLSHIFT", impl_bitlshift),
      prefix=Xlfn,
    ),
    spec(
      "BITRSHIFT",
      Documented(["number", "shift_amount"]),
      by_name("BITRSHIFT", impl_bitlshift),
      prefix=Xlfn,
    ),
    // 根拠: DELTA の文書「number2 を省くと 0。等しければ 1、違えば 0。数でなければ #VALUE!」
    // （https://support.microsoft.com/en-us/office/delta-function-2f763672-c959-4e07-ac33-fe03220ba432）
    spec(
      "DELTA",
      Documented(["number1", "[number2]"]),
      Native((args, ctx) => {
        check_argc(args, 1, 2)
        let a = num_arg(args, 0, ctx)
        let b = opt_num(args, 1, 0.0, ctx)
        num(if a == b { 1.0 } else { 0.0 })
      }),
      toolpak=true,
    ),
    // 根拠: GESTEP の文書「step を省くと 0。number が step 以上なら 1、ほかは 0。数でなければ #VALUE!」
    // （https://support.microsoft.com/en-us/office/gestep-function-f37e7d2a-41da-4129-be95-640883fca9df）
    spec(
      "GESTEP",
      Documented(["number", "[step]"]),
      Native((args, ctx) => {
        check_argc(args, 1, 2)
        let a = num_arg(args, 0, ctx)
        let b = opt_num(args, 1, 0.0, ctx)
        num(if a >= b { 1.0 } else { 0.0 })
      }),
      toolpak=true,
    ),
    // 根拠: ERF の文書「upper_limit を省くと 0 から lower_limit まで。数でなければ #VALUE!」
    // （https://support.microsoft.com/en-us/office/erf-function-c53c7e7b-5482-4b6c-883e-56df3c9af349）。
    // FIXME: 古い VBA の文書は負の引数を #NUM! と書くが、今の文書には無いので負も計算する
    spec(
      "ERF",
      Documented(["lower_limit", "[upper_limit]"]),
      Native((args, ctx) => {
        check_argc(args, 1, 2)
        let lo = num_arg(args, 0, ctx)
        num(
          if absent(args, 1) {
            erf(lo)
          } else {
            erf(num_arg(args, 1, ctx)) - erf(lo)
          },
        )
      }),
      toolpak=true,
    ),
    // 根拠: ERF.PRECISE、ERFC、ERFC.PRECISE の文書（0 から x までの誤差関数と、x から無限までの相補誤差関数）
    // （https://support.microsoft.com/en-us/office/erfc-function-736e0318-70ba-4e8b-8d08-461fe68b71b3）
    spec(
      "ERF.PRECISE",
      Documented(["x"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        num(erf(num_arg(args, 0, ctx)))
      }),
      prefix=Xlfn,
      toolpak=true,
    ),
    spec("ERFC", Documented(["x"]), Native(impl_erfc), toolpak=true),
    spec(
      "ERFC.PRECISE",
      Documented(["x"]),
      Native(impl_erfc),
      prefix=Xlfn,
      toolpak=true,
    ),
    spec(
      "CONVERT",
      Documented(["number", "from_unit", "to_unit"]),
      Native((args, ctx) => fn_convert(args, ctx)),
      toolpak=true,
    ),
  ]
}

///|
/// BIN2DEC、OCT2DEC、HEX2DEC。
fn impl_bin2dec(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 1)
  num(radix_arg(args, 0, ctx, radix_of(name[0:3])).to_double())
}

///|
/// BIN2OCT、BIN2HEX、OCT2BIN、OCT2HEX、HEX2BIN、HEX2OCT、DEC2BIN、DEC2OCT、DEC2HEX。
fn impl_bin2oct(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 2)
  let from = name[0:3]
  let x = if from == "DEC" {
    let d = num_arg(args, 0, ctx)
    // 小数は切り捨てる（FIXME: 文書に無く、実機で確かめていない）
    if d < 0.0 {
      d.ceil()
    } else {
      d.floor()
    }
  } else {
    radix_arg(args, 0, ctx, radix_of(from)).to_double()
  }
  Scalar(Text(radix_text(x, radix_of(name[4:7]), args, ctx)))
}

///|
/// BITAND、BITOR、BITXOR。
/// 根拠: BITAND、BITOR、BITXOR の文書「引数は 0 以上。負か整数でないか (2^48)-1 より大きければ #NUM!、数でなければ #VALUE!」
/// （https://support.microsoft.com/en-us/excel/functions/bitand-function 、2026-12-06 に読んだ）。
/// FIXME: 整数でない引数の #NUM! は BITAND の文書にだけあり、BITOR と BITXOR は「制約の外は #NUM!」とだけ書く。同じにした
fn impl_bitand(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 2)
  let a = bit_operand(num_arg(args, 0, ctx))
  let b = bit_operand(num_arg(args, 1, ctx))
  let r = match name {
    "BITAND" => a & b
    "BITOR" => a | b
    _ => a ^ b
  }
  num(r.to_double())
}

///|
/// BITLSHIFT、BITRSHIFT。
/// 根拠: BITLSHIFT と BITRSHIFT の文書「number は 0 以上 (2^48)-1 以下の整数、shift_amount は整数で、絶対値が 53 を
/// 超えれば #NUM!。負の shift_amount は逆の向きにずらす」
/// （https://support.microsoft.com/en-us/office/bitlshift-function-c55bb27e-cacd-4c7c-b258-d80861a03c9c 、2026-12-06 に読んだ）。
/// FIXME: 結果の上限は文書に無い。左へずらした結果は (2^48)-1 を超えても返す（BITLSHIFT(1,53) は 2^53）
fn impl_bitlshift(
  name : String,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  check_argc(args, 2, 2)
  let x = bit_operand(num_arg(args, 0, ctx))
  // shift_amount の小数は 0 の側へ切り捨てる。根拠は Excel が保存した値（BITLSHIFT(25,2.3) が 100、
  // BITLSHIFT(0,"3.3") が 0）。文書の「整数」とは食い違うので、保存値に合わせた
  let s = num_arg(args, 1, ctx)
  let s = if s < 0.0 { s.ceil() } else { s.floor() }
  if s.abs() > 53.0 {
    raise Fail(Num)
  }
  let s = s.to_int()
  let left = if name == "BITLSHIFT" { s } else { -s }
  num(
    if left >= 0 {
      x.to_double() * @math.pow(2.0, left.to_double())
    } else {
      (x >> -left).to_double()
    },
  )
}

///|
/// ERFC、ERFC.PRECISE。
fn impl_erfc(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 1)
  num(erfc(num_arg(args, 0, ctx)))
}

///|
fn radix_of(prefix : StringView) -> Int32 {
  match prefix {
    "BIN" => 2
    "OCT" => 8
    "HEX" => 16
    _ => 10
  }
}

///|
/// 進数ごとの、10 文字で表せるビットの数（2 進は 10、8 進は 30、16 進は 40）。
fn radix_bits(radix : Int32) -> Int32 {
  match radix {
    2 => 10
    8 => 30
    _ => 40
  }
}

///|
/// 2 進、8 進、16 進の文字の引数を数にする。10 文字までで、10 文字のとき先頭のビットが立っていれば 2 の補数の負の数。
/// 根拠: BIN2DEC、OCT2DEC、HEX2DEC の文書「10 文字まで。最上位のビットが符号で、負は 2 の補数。正しくない数か、
/// 10 文字を超えれば #NUM!」（https://support.microsoft.com/en-us/office/hex2dec-function-8c8c3155-9f37-45a5-a3ee-ee5379ef106e）。
/// FIXME: 数で渡した引数は、その数の文字（1100100 は "1100100"）として読む。負や小数の数、論理値は #NUM!、"" と空のセルは 0 にした。
/// どれも実機で確かめていない
fn radix_arg(
  args : Array[Expr],
  i : Int32,
  ctx : Ctx,
  radix : Int32,
) -> Int64 raise Fail {
  let s = match value_arg(args, i, ctx) {
    Text(s) => s
    Number(x) if x >= 0.0 && x == x.floor() => number_to_text(x)
    Empty => ""
    // 論理値は #VALUE!。根拠は Excel が保存した値（TRUE のセルを渡した BIN2DEC、HEX2BIN、OCT2HEX などが #VALUE!）
    Bool(_) => raise Fail(Value)
    _ => raise Fail(Num)
  }
  if s.length() > 10 {
    raise Fail(Num)
  }
  let mut v = 0L
  for c in s {
    let d = digit_value(c)
    if d < 0 || d >= radix {
      raise Fail(Num)
    }
    v = v * radix.to_int64() + d.to_int64()
  }
  let bits = radix_bits(radix)
  let full = 1L << bits
  if s.length() == 10 && v >= full >> 1 {
    v - full
  } else {
    v
  }
}

///|
/// x を radix 進の文字にする。負なら 10 文字の 2 の補数にし、places を無視する。places を書けば前を 0 で埋める。
/// 根拠: DEC2BIN などの文書「DEC2BIN は -512 から 511、DEC2OCT は -536,870,912 から 536,870,911、DEC2HEX は
/// -549,755,813,888 から 549,755,813,887 の外なら #NUM!。places より多くの文字が要れば #NUM!。places は切り捨て、
/// 数でなければ #VALUE!、負なら #NUM!」（https://support.microsoft.com/en-us/office/dec2bin-function-0f63dd0e-5d1a-42d8-b511-5bf5c6d43838）。
/// HEX2BIN の「負は FFFFFFFE00 以上、正は 1FF 以下」なども、行き先の進数の範囲の外として同じに断る。
/// FIXME: places が 10 を超えるときの #NUM! は、文書に無く、実機で確かめていない
fn radix_text(
  x : Double,
  radix : Int32,
  args : Array[Expr],
  ctx : Ctx,
) -> String raise Fail {
  let bits = radix_bits(radix)
  let half = @math.pow(2.0, (bits - 1).to_double())
  if x < -half || x >= half {
    raise Fail(Num)
  }
  let v = x.to_int64()
  if v < 0L {
    return to_radix((1L << bits) + v, radix)
  }
  let digits = to_radix(v, radix)
  if absent(args, 1) {
    return digits
  }
  let places = num_arg(args, 1, ctx).floor()
  if places < 0.0 || places > 10.0 || digits.length().to_double() > places {
    raise Fail(Num)
  }
  "0".repeat(places.to_int() - digits.length()) + digits
}

///|
/// 誤差関数。|x| < 2 は級数 erf(x) = 2/√π e^(-x²) Σ 2^n x^(2n+1) / (1·3·5···(2n+1))（DLMF 7.6.2。項がどれも同じ符号で、
/// 桁が落ちない）、ほかは erfc から求める。
fn erf(x : Double) -> Double {
  if x.abs() < 2.0 {
    let x2 = x * x
    let mut term = x
    let mut sum = x
    let mut k = 0
    while term.abs() > 1.0e-17 * sum.abs() && k < 200 {
      k += 1
      term = term * 2.0 * x2 / (2 * k + 1).to_double()
      sum += term
    }
    2.0 / @math.PI.sqrt() * @math.exp(-x2) * sum
  } else if x > 0.0 {
    1.0 - erfc(x)
  } else {
    erfc(-x) - 1.0
  }
}

///|
/// 相補誤差関数。x >= 2 は連分数 erfc(x) = x e^(-x²)/√π · 1/(x² + (1/2)/(1 + 1/(x² + (3/2)/(1 + 2/(x² + ...)))))
/// （DLMF 7.9.2）で、小さな値も桁を落とさずに求める。x <= -2 は erfc(x) = 2 - erfc(-x)、ほかは 1 - erf(x)。
fn erfc(x : Double) -> Double {
  if x >= 2.0 {
    let x2 = x * x
    // 連分数の n 番目の項: n が 1 なら 1/x²、偶数なら ((n-1)/2)/1、3 以上の奇数なら ((n-1)/2)/x²
    let frac = continued_fraction(
      n => if n == 1 { 1.0 } else { (n - 1).to_double() / 2.0 },
      n => if n % 2 == 1 { x2 } else { 1.0 },
    )
    x * @math.exp(-x2) / @math.PI.sqrt() * frac
  } else if x <= -2.0 {
    2.0 - erfc(-x)
  } else {
    1.0 - erf(x)
  }
}

///|
/// ビットの演算の引数。0 以上 (2^48)-1 以下の整数でなければ #NUM!。
fn bit_operand(x : Double) -> Int64 raise Fail {
  if x < 0.0 || x != x.floor() || x > 281474976710655.0 {
    raise Fail(Num)
  }
  x.to_int64()
}
