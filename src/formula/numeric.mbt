///|
/// 数と統計の関数（MEDIAN、LARGE、SMALL、RANK.EQ、PRODUCT、SQRT、POWER、CEILING.MATH、FLOOR.MATH、
/// MROUND、ISEVEN、ISODD）。

///|
/// 集計の関数と同じ決まりで数を集める（参照と配列の中は数値だけ、直接の引数は変換する）。
fn numbers_of(args : Array[Expr], ctx : Ctx) -> Array[Double] raise Fail {
  let xs = []
  each_number(args, ctx, x => xs.push(x))
  xs
}

///|
/// 根拠: MEDIAN の文書「数が偶数個なら、中央の 2 つの平均」
/// （https://support.microsoft.com/en-us/office/median-function-d0916313-4753-414c-8537-ce85bdd967d2）。
/// FIXME: 数が無いときの #NUM! は、文書に無く、実機で確かめていない。
fn fn_median(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let xs = numbers_of(args, ctx)
  if xs.length() == 0 {
    raise Fail(Num)
  }
  xs.sort()
  let n = xs.length()
  num(if n % 2 == 1 { xs[n / 2] } else { (xs[n / 2 - 1] + xs[n / 2]) / 2.0 })
}

///|
/// LARGE(array, k) と SMALL。k 番目に大きい（小さい）数。
/// 根拠: LARGE の文書「配列が空か、k が 0 以下か個数より大きければ #NUM!」
/// （https://support.microsoft.com/en-us/office/large-function-3af0af19-1190-42bb-bb8b-01672ec00a64）。
/// FIXME: k の小数は切り上げている。文書に無く、実機で確かめていない。
fn fn_large_small(
  is_large : Bool,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  check_argc(args, 2, 2)
  let xs = numbers_of(args[0:1].to_owned(), ctx)
  let k = num_arg(args, 1, ctx).ceil()
  if k < 1.0 || k > xs.length().to_double() {
    raise Fail(Num)
  }
  xs.sort()
  let k = k.to_int()
  num(if is_large { xs[xs.length() - k] } else { xs[k - 1] })
}

///|
/// RANK.EQ(number, ref, [order])。order が 0 か省略なら大きい順、ほかは小さい順の順位。同じ数は同じ順位。
/// 根拠: RANK.EQ の文書（https://support.microsoft.com/en-us/office/rank-eq-function-284858ce-8ef6-450e-b662-26245be04a40）。
/// FIXME: number が ref に無いときの #N/A と、ref の中のエラー値を飛ばすことは、文書に無く、実機で確かめていない。
fn fn_rank(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 3)
  let x = num_arg(args, 0, ctx)
  // 根拠: RANK.EQ の文書「ref の中の数でない値は無視する」
  let (s, r) = ref_arg(args, 1, ctx)
  let r = clip(ctx, s, r)
  let xs = []
  for i = r.start.row; i <= r.end.row; i = i + 1 {
    for j = r.start.col; j <= r.end.col; j = j + 1 {
      if cell_value(ctx, s, { row: i, col: j, }) is Number(v) {
        xs.push(v)
      }
    }
  }
  let asc = opt_num(args, 2, 0.0, ctx) != 0.0
  if !xs.iter().any(v => num_cmp(v, x) == 0) {
    raise Fail(NA)
  }
  let before = xs
    .iter()
    .filter(v => if asc { num_cmp(v, x) < 0 } else { num_cmp(v, x) > 0 })
    .count()
  num((before + 1).to_double())
}

///|
/// 根拠: PRODUCT の文書。数が無ければ 0 にしている（FIXME: 文書に無く、実機で確かめていない）
/// （https://support.microsoft.com/en-us/office/product-function-8e6b5b24-90ee-4650-aeec-80982a0512ce）。
fn fn_product(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let xs = numbers_of(args, ctx)
  if xs.length() == 0 {
    return num(0.0)
  }
  let mut p = 1.0
  for x in xs {
    p *= x
  }
  num(p)
}

///|
/// CEILING.MATH(number, [significance], [mode]) と FLOOR.MATH。significance は符号を見ずに大きさだけを使い、
/// 省くと 1。CEILING.MATH は大きい方へ、FLOOR.MATH は小さい方へ丸める。負の数で mode が 0 でなければ、
/// 向きを逆にする（CEILING.MATH は 0 から遠い方、FLOOR.MATH は 0 の方）。significance が 0 なら 0。
/// 根拠: CEILING.MATH の文書（https://support.microsoft.com/en-us/office/ceiling-math-function-80f95d2f-b499-4eee-9f16-f795a8e306c8）、
/// FLOOR.MATH の文書（https://support.microsoft.com/en-us/office/floor-math-function-c302b599-fbdb-4177-ba19-2c2b1249a2f5）。
fn fn_ceiling_floor(
  is_ceiling : Bool,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  check_argc(args, 1, 3)
  let x = num_arg(args, 0, ctx)
  let sig = opt_num(args, 1, 1.0, ctx).abs()
  let mode = opt_num(args, 2, 0.0, ctx)
  if sig == 0.0 {
    return num(0.0)
  }
  let q = @core.round15(x / sig)
  let up = if x < 0.0 && mode != 0.0 { !is_ceiling } else { is_ceiling }
  // 倍数を掛けた 2 進の誤差（0.1 の倍数など）を、15 桁に揃えて落とす
  num(@core.round15((if up { q.ceil() } else { q.floor() }) * sig))
}

///|
/// MROUND(number, multiple)。multiple の倍数のうち最も近いもの。ちょうど半分なら 0 から遠い方。
/// 根拠: MROUND の文書「number と multiple の符号が違えば #NUM!。余りが multiple の半分以上なら 0 から遠い方へ丸める」
/// （https://support.microsoft.com/en-us/office/mround-function-c299c3b0-15a5-426d-aa4b-d2d5b3baf427）。
/// FIXME: multiple が 0 のとき 0 を返すことは、文書に無く、実機で確かめていない。
fn fn_mround(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 2)
  let x = num_arg(args, 0, ctx)
  let m = num_arg(args, 1, ctx)
  if m == 0.0 {
    return num(0.0)
  }
  if (x < 0.0 && m > 0.0) || (x > 0.0 && m < 0.0) {
    raise Fail(Num)
  }
  let q = @core.round15(x / m)
  num(
    @core.round15(
      (q.abs() + 0.5).floor() * m.abs() * (if x < 0.0 { -1.0 } else { 1.0 }),
    ),
  )
}

///|
/// ISEVEN と ISODD。小数部は切り捨てる。数でない引数（数に読めない文字列）は #VALUE!。
/// 根拠: ISEVEN の文書（https://support.microsoft.com/en-us/office/iseven-function-aa15929a-d77b-4fbb-92f4-2f479af55356）。
/// FIXME: 論理値を #VALUE! にしている。文書に無く、実機で確かめていない。
fn fn_is_even_odd(
  is_even : Bool,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  check_argc(args, 1, 1)
  let v = value_arg(args, 0, ctx)
  if v is Bool(_) {
    raise Fail(Value)
  }
  let t = to_number(v, ctx)
  let t = if t < 0.0 { (-t).floor() } else { t.floor() }
  let even = t % 2.0 == 0.0
  Scalar(Bool(even == is_even))
}
