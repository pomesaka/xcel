///|
/// 統計の関数（分散と標準偏差、最頻値、百分位、順位、平均の仲間、2 つの並びの関数、分布の形、度数）。
/// 根拠は各関数の Microsoft の文書（関数ごとのコメントに URL を書く）。

///|
/// stats.mbt の関数を呼ぶ。名前が無ければ None。
fn dispatch_stats(
  name : String,
  args : Array[Expr],
  ctx : Ctx,
) -> Val? raise Fail {
  let v = match name {
    "VAR.S" | "VAR" => num(variance(numbers_of(args, ctx), sample=true))
    "VAR.P" | "VARP" => num(variance(numbers_of(args, ctx), sample=false))
    "STDEV.S" | "STDEV" =>
      num(variance(numbers_of(args, ctx), sample=true).sqrt())
    "STDEV.P" | "STDEVP" =>
      num(variance(numbers_of(args, ctx), sample=false).sqrt())
    "VARA" => num(variance(numbers_a(args, ctx), sample=true))
    "VARPA" => num(variance(numbers_a(args, ctx), sample=false))
    "STDEVA" => num(variance(numbers_a(args, ctx), sample=true).sqrt())
    "STDEVPA" => num(variance(numbers_a(args, ctx), sample=false).sqrt())
    "AVERAGEA" => {
      let xs = numbers_a(args, ctx)
      if xs.length() == 0 {
        raise Fail(Div0)
      }
      num(mean(xs))
    }
    "MAXA" | "MINA" => {
      let xs = numbers_a(args, ctx)
      let mut acc : Double? = None
      for x in xs {
        acc = match acc {
          None => Some(x)
          Some(a) =>
            Some(
              if name == "MINA" {
                @cmp.minimum(a, x)
              } else {
                @cmp.maximum(a, x)
              },
            )
        }
      }
      num(acc.unwrap_or(0.0))
    }
    "MODE.SNGL" | "MODE" => {
      let modes = modes_of(mode_numbers(args, ctx))
      guard modes.get(0) is Some(m) else { raise Fail(NA) }
      num(m)
    }
    "MODE.MULT" => {
      let modes = modes_of(mode_numbers(args, ctx))
      if modes.length() == 0 {
        raise Fail(NA)
      }
      Arr(modes.map(m => [Number(m)]))
    }
    "RANK" => fn_rank(args, ctx)
    "RANK.AVG" => fn_rank_avg(args, ctx)
    // k を先に読み、配列のエラー、k の範囲の順に断る（k_then_sorted の根拠）
    "PERCENTILE.INC" | "PERCENTILE" => {
      let (k, xs) = k_then_sorted(args, ctx)
      num(percentile_inc(xs, k))
    }
    "PERCENTILE.EXC" => {
      let (k, xs) = k_then_sorted(args, ctx)
      num(percentile_exc(xs, k))
    }
    "QUARTILE.INC" | "QUARTILE" => {
      let (q, xs) = k_then_sorted(args, ctx)
      let q = q.floor()
      if q < 0.0 || q > 4.0 {
        raise Fail(Num)
      }
      num(percentile_inc(xs, q / 4.0))
    }
    "QUARTILE.EXC" => {
      let (q, xs) = k_then_sorted(args, ctx)
      let q = q.floor()
      if q <= 0.0 || q >= 4.0 {
        raise Fail(Num)
      }
      num(percentile_exc(xs, q / 4.0))
    }
    "PERCENTRANK.INC" | "PERCENTRANK" => fn_percentrank(false, args, ctx)
    "PERCENTRANK.EXC" => fn_percentrank(true, args, ctx)
    "GEOMEAN" => {
      let xs = numbers_of(args, ctx)
      if xs.length() == 0 || xs.iter().any(x => x <= 0.0) {
        raise Fail(Num)
      }
      num(@math.exp(mean(xs.map(x => @math.ln(x)))))
    }
    "HARMEAN" => {
      let xs = numbers_of(args, ctx)
      if xs.length() == 0 || xs.iter().any(x => x <= 0.0) {
        raise Fail(Num)
      }
      num(xs.length().to_double() / sum_of(xs.map(x => 1.0 / x)))
    }
    "DEVSQ" => {
      let xs = numbers_of(args, ctx)
      if xs.length() == 0 {
        raise Fail(Num)
      }
      num(sum_sq_dev(xs))
    }
    "AVEDEV" => {
      let xs = numbers_of(args, ctx)
      if xs.length() == 0 {
        raise Fail(Num)
      }
      let m = mean(xs)
      num(mean(xs.map(x => (x - m).abs())))
    }
    "TRIMMEAN" => {
      check_argc(args, 2, 2)
      let xs = sorted_numbers(args, ctx)
      let p = num_arg(args, 1, ctx)
      if p < 0.0 || p >= 1.0 || xs.length() == 0 {
        raise Fail(Num)
      }
      // 根拠: TRIMMEAN の文書「外す数は 2 の倍数に切り捨て、上と下から同じ数を外す」
      let k = (xs.length().to_double() * p / 2.0).floor().to_int()
      num(mean(xs[k:xs.length() - k].to_owned()))
    }
    "STANDARDIZE" => {
      check_argc(args, 3, 3)
      let x = num_arg(args, 0, ctx)
      let m = num_arg(args, 1, ctx)
      let sd = num_arg(args, 2, ctx)
      if sd <= 0.0 {
        raise Fail(Num)
      }
      num((x - m) / sd)
    }
    "KURT" => {
      let xs = numbers_of(args, ctx)
      let n = xs.length().to_double()
      if xs.length() < 4 {
        raise Fail(Div0)
      }
      let s = variance(xs, sample=true).sqrt()
      if s == 0.0 {
        raise Fail(Div0)
      }
      let m = mean(xs)
      let s4 = sum_of(xs.map(x => @math.pow((x - m) / s, 4.0)))
      num(
        n * (n + 1.0) / ((n - 1.0) * (n - 2.0) * (n - 3.0)) * s4 -
        3.0 * (n - 1.0) * (n - 1.0) / ((n - 2.0) * (n - 3.0)),
      )
    }
    "SKEW" | "SKEW.P" => {
      let xs = numbers_of(args, ctx)
      let n = xs.length().to_double()
      let sample = name == "SKEW"
      if xs.length() < (if sample { 3 } else { 1 }) {
        raise Fail(Div0)
      }
      let s = variance(xs, sample~).sqrt()
      if s == 0.0 {
        raise Fail(Div0)
      }
      let m = mean(xs)
      let s3 = sum_of(xs.map(x => @math.pow((x - m) / s, 3.0)))
      num(if sample { n / ((n - 1.0) * (n - 2.0)) * s3 } else { s3 / n })
    }
    "CORREL" | "PEARSON" => {
      let (xs, ys) = pairs(args, ctx)
      num(correl(xs, ys))
    }
    "RSQ" => {
      let (ys, xs) = pairs(args, ctx)
      let r = correl(xs, ys)
      num(r * r)
    }
    "SLOPE" => {
      let (ys, xs) = pairs(args, ctx)
      num(slope(xs, ys))
    }
    "INTERCEPT" => {
      let (ys, xs) = pairs(args, ctx)
      num(mean(ys) - slope(xs, ys) * mean(xs))
    }
    "FORECAST.LINEAR" | "FORECAST" => {
      check_argc(args, 3, 3)
      let x = num_arg(args, 0, ctx)
      let (ys, xs) = pairs(args[1:].to_owned(), ctx)
      let b = slope(xs, ys)
      num(mean(ys) - b * mean(xs) + b * x)
    }
    "STEYX" => {
      let (ys, xs) = pairs(args, ctx)
      let n = xs.length()
      if n < 3 {
        raise Fail(Div0)
      }
      let sxx = sum_sq_dev(xs)
      let syy = sum_sq_dev(ys)
      let sxy = sum_cross_dev(xs, ys)
      if sxx == 0.0 {
        raise Fail(Div0)
      }
      num(((syy - sxy * sxy / sxx) / (n - 2).to_double()).sqrt())
    }
    "COVARIANCE.P" | "COVAR" | "COVARIANCE.S" => {
      let (xs, ys) = pairs(args, ctx)
      let n = xs.length()
      let sample = name == "COVARIANCE.S"
      if n == 0 || (sample && n < 2) {
        raise Fail(Div0)
      }
      num(sum_cross_dev(xs, ys) / (if sample { n - 1 } else { n }).to_double())
    }
    "FREQUENCY" => fn_frequency(args, ctx)
    _ => return None
  }
  Some(v)
}

///|
fn sum_of(xs : Array[Double]) -> Double {
  let mut s = 0.0
  for x in xs {
    s += x
  }
  s
}

///|
fn mean(xs : Array[Double]) -> Double {
  sum_of(xs) / xs.length().to_double()
}

///|
/// 平均からのずれの 2 乗の和。平均を先に求めてから足す（大きな数で桁が落ちないように）。
fn sum_sq_dev(xs : Array[Double]) -> Double {
  let m = mean(xs)
  sum_of(xs.map(x => (x - m) * (x - m)))
}

///|
fn sum_cross_dev(xs : Array[Double], ys : Array[Double]) -> Double {
  let mx = mean(xs)
  let my = mean(ys)
  let mut s = 0.0
  for i, x in xs {
    s += (x - mx) * (ys[i] - my)
  }
  s
}

///|
/// 分散。標本（n-1 で割る）は 2 つ、母集団は 1 つ以上の数が要り、足りなければ #DIV/0!。
/// 根拠: VAR.S と VAR.P の文書の式（https://support.microsoft.com/en-us/office/var-s-function-913633de-136b-449d-813e-65a00b2b990b 、
/// https://support.microsoft.com/en-us/office/var-p-function-73d1285c-108c-4843-ba5d-a51f90656f3a）。
fn variance(xs : Array[Double], sample~ : Bool) -> Double raise Fail {
  let n = xs.length()
  if n == 0 || (sample && n < 2) {
    raise Fail(Div0)
  }
  sum_sq_dev(xs) / (if sample { n - 1 } else { n }).to_double()
}

///|
/// 末尾が A の関数（AVERAGEA、STDEVA など）が数える数。参照と配列の中の TRUE は 1、FALSE と文字列は 0、
/// 空のセルは数えない。直接の引数は変換する（数に読めない文字は #VALUE!）。
/// 根拠: AVERAGEA の文書「参照の中の文字列と空の文字列は 0、TRUE は 1、FALSE は 0。空のセルは無視する」
/// （https://support.microsoft.com/en-us/office/averagea-function-f5f84098-d453-4f4c-bbba-3d2c66356091）。
/// FIXME: 同じ文書の例 AVERAGEA(A2:A5,A7)=5.6 は、直に指した空のセル A7 を 0 と数えた値になっていて、上の決まりと
/// 食い違う。実機で確かめていないので、空のセルは直に指しても数えない
fn numbers_a(args : Array[Expr], ctx : Ctx) -> Array[Double] raise Fail {
  let xs = []
  each_item(args, 0, ctx, (v, from_ref) => {
    match v {
      Number(n) => xs.push(n)
      Bool(b) => xs.push(if b { 1.0 } else { 0.0 })
      Error(e) => raise Fail(e)
      Empty => ()
      Text(_) if from_ref => xs.push(0.0)
      _ => xs.push(to_number(v, ctx))
    }
  })
  xs
}

///|
/// 最初の引数（並び）の数を小さい順に並べる。
fn sorted_numbers(args : Array[Expr], ctx : Ctx) -> Array[Double] raise Fail {
  let xs = numbers_of(args[0:1].to_owned(), ctx)
  xs.sort()
  xs
}

///|
/// (array, k) の 2 つの引数を取る関数（PERCENTILE、QUARTILE、LARGE、SMALL）の、k と並べた array の数。
/// k のエラーを array の中のエラーより先に返し、k の範囲の検査は呼ぶ側で array を読んだ後にする。
/// 根拠: Excel が保存した値。PERCENTILE(範囲,k) で範囲が #VALUE! を含み k が #N/A なら #N/A、
/// QUARTILE(範囲,k) で範囲が #REF! を含み k が範囲の外の数なら #REF!（formulas のコーパス）。
fn k_then_sorted(
  args : Array[Expr],
  ctx : Ctx,
) -> (Double, Array[Double]) raise Fail {
  check_argc(args, 2, 2)
  let k = num_arg(args, 1, ctx)
  (k, sorted_numbers(args, ctx))
}

///|
/// 最も多く出る数の並び（出た順）。2 回以上出る数が無ければ空。
/// 根拠: MODE.SNGL の文書「重なる数が無ければ #N/A」
/// （https://support.microsoft.com/en-us/office/mode-sngl-function-f1267c16-66c6-4386-959f-8fba5f8bb7f8）。
fn modes_of(xs : Array[Double]) -> Array[Double] {
  let counts : Map[Double, Int32] = Map([])
  let order : Array[Double] = []
  for x in xs {
    match counts.get(x) {
      Some(c) => counts[x] = c + 1
      None => {
        counts[x] = 1
        order.push(x)
      }
    }
  }
  let mut best = 1
  for x in order {
    best = @cmp.maximum(best, counts[x])
  }
  if best < 2 {
    return []
  }
  order.filter(x => counts[x] == best)
}

///|
/// k の百分位（0 以上 1 以下）。並びの間は線形に補う。
/// 根拠: PERCENTILE.INC の文書「k が 0 より小さいか 1 より大きければ #NUM!、並びが空なら #NUM!」
/// （https://support.microsoft.com/en-us/office/percentile-inc-function-680f9539-45eb-410b-9a5e-c1355e5fe2ed）。
fn percentile_inc(xs : Array[Double], k : Double) -> Double raise Fail {
  if xs.length() == 0 || k < 0.0 || k > 1.0 {
    raise Fail(Num)
  }
  interpolate(xs, k * (xs.length() - 1).to_double())
}

///|
/// k の百分位（0 と 1 を除く）。順位 k*(n+1) が 1 から n の間に無ければ #NUM!。
/// 根拠: PERCENTILE.EXC の文書（https://support.microsoft.com/en-us/office/percentile-exc-function-bbaa7204-e9e1-4010-85bf-c31dc5dce4ba）。
fn percentile_exc(xs : Array[Double], k : Double) -> Double raise Fail {
  let n = xs.length().to_double()
  let rank = k * (n + 1.0)
  if xs.length() == 0 || k <= 0.0 || k >= 1.0 || rank < 1.0 || rank > n {
    raise Fail(Num)
  }
  interpolate(xs, rank - 1.0)
}

///|
/// 並べた xs の、0 から数えた位置 pos の値（間は線形に補う）。
fn interpolate(xs : Array[Double], pos : Double) -> Double {
  let i = pos.floor().to_int()
  if i + 1 >= xs.length() {
    return xs[xs.length() - 1]
  }
  xs[i] + (pos - i.to_double()) * (xs[i + 1] - xs[i])
}

///|
/// PERCENTRANK.INC(array, x, [significance]) と PERCENTRANK.EXC。x の並びの中の順位の割合を、significance 桁に
/// 切り捨てる（省けば 3 桁）。x が並びの値の間なら、隣り合う 2 つの割合を線形に補う。
/// 根拠: PERCENTRANK.INC の文書「significance が 1 より小さければ #NUM!、x が並びに合わなければ補う」
/// （https://support.microsoft.com/en-us/office/percentrank-inc-function-149592c9-00c0-49ba-86c1-c1f45b80463a）。
/// x が最小より小さいか最大より大きいときの #N/A は、文書に書かれておらず確かめていない（FIXME）。
fn fn_percentrank(
  exclusive : Bool,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  check_argc(args, 2, 3)
  let xs = sorted_numbers(args, ctx)
  let x = num_arg(args, 1, ctx)
  let digits = if absent(args, 2) { 3 } else { int_arg(args, 2, ctx) }
  if digits < 1 || xs.length() == 0 {
    raise Fail(Num)
  }
  let n = xs.length()
  if x < xs[0] || x > xs[n - 1] {
    raise Fail(NA)
  }
  // 並びの位置 i（0 から）の割合
  let rank_of = (i : Int32) => {
    if exclusive {
      (i + 1).to_double() / (n + 1).to_double()
    } else if n == 1 {
      1.0
    } else {
      i.to_double() / (n - 1).to_double()
    }
  }
  let mut lo = 0
  while lo + 1 < n && xs[lo + 1] <= x {
    lo += 1
  }
  // 同じ数が並ぶときは最初の位置
  let mut first = lo
  while first > 0 && xs[first - 1] == x {
    first -= 1
  }
  let r = if xs[lo] == x {
    rank_of(first)
  } else {
    rank_of(lo) +
    (x - xs[lo]) / (xs[lo + 1] - xs[lo]) * (rank_of(lo + 1) - rank_of(lo))
  }
  let scale = @math.pow(10.0, digits.to_double())
  // 2 進の誤差で 0.4 が 0.39999… になって切り下がらないよう、15 桁に丸めてから切り捨てる
  num(@core.round15(r * scale).floor() / scale)
}

///|
/// RANK.AVG(number, ref, [order])。同じ数が並ぶときは、その順位の平均。
/// 根拠: RANK.AVG の文書（https://support.microsoft.com/en-us/office/rank-avg-function-bd406a6f-eb38-4d73-aa8e-6d1c3c72e83a）。
fn fn_rank_avg(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 3)
  let x = num_arg(args, 0, ctx)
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
  let same = xs.iter().filter(v => num_cmp(v, x) == 0).count()
  if same == 0 {
    raise Fail(NA)
  }
  let before = xs
    .iter()
    .filter(v => if asc { num_cmp(v, x) < 0 } else { num_cmp(v, x) > 0 })
    .count()
  num(before.to_double() + (same + 1).to_double() / 2.0)
}

///|
/// 2 つの並びの組（引数の 0 と 1）。並びの要素の数が違えば #N/A。どちらかが数でない組は外す。
/// 根拠: CORREL の文書「並びの数が違えば #N/A、文字列、論理値、空のセルは無視する」
/// （https://support.microsoft.com/en-us/office/correl-function-995dcef7-0c0a-4bed-a3fb-239d7b68ca92）。
fn pairs(
  args : Array[Expr],
  ctx : Ctx,
) -> (Array[Double], Array[Double]) raise Fail {
  check_argc(args, 2, 2)
  let a = grid_arg(args, 0, ctx).iter().flat_map(r => r.iter()).collect()
  let b = grid_arg(args, 1, ctx).iter().flat_map(r => r.iter()).collect()
  if a.length() != b.length() {
    raise Fail(NA)
  }
  let xs = []
  let ys = []
  for i, x in a {
    // 組のエラーは pair_error の決まり（#NULL! の組は除く）。根拠: Excel が保存した値（formulas のコーパス）。
    // COVAR、PEARSON、RSQ、SLOPE、INTERCEPT、STEYX で、組 (#NULL!, #REF!)、(#NUM!, 数) なら #NUM! だった
    if pair_error(x, b[i]) is Some(e) {
      raise Fail(e)
    }
    match (x, b[i]) {
      (Number(p), Number(q)) => {
        xs.push(p)
        ys.push(q)
      }
      _ => ()
    }
  }
  (xs, ys)
}

///|
fn correl(xs : Array[Double], ys : Array[Double]) -> Double raise Fail {
  if xs.length() == 0 {
    raise Fail(Div0)
  }
  let sxx = sum_sq_dev(xs)
  let syy = sum_sq_dev(ys)
  if sxx == 0.0 || syy == 0.0 {
    raise Fail(Div0)
  }
  sum_cross_dev(xs, ys) / (sxx * syy).sqrt()
}

///|
/// 回帰直線の傾き。x がすべて同じなら #DIV/0!。
fn slope(xs : Array[Double], ys : Array[Double]) -> Double raise Fail {
  if xs.length() == 0 {
    raise Fail(Div0)
  }
  let sxx = sum_sq_dev(xs)
  if sxx == 0.0 {
    raise Fail(Div0)
  }
  sum_cross_dev(xs, ys) / sxx
}

///|
/// FREQUENCY(data_array, bins_array)。bins の要素ごとに、その値以下で、それより小さい bins の最大の値より大きい
/// データの数を、bins と同じ順に縦に並べる。最後に、最大の bins より大きいデータの数を足す。
/// 根拠: FREQUENCY の文書（https://support.microsoft.com/en-us/office/frequency-function-44e3be2b-eca0-42cd-a3f7-fd9ea898fdb9）。
/// bins に数が無いときは、文書の「データの数を返す」と違い、0 の bins が 1 つあるものとして 2 行を返す。
/// Excel が保存した値（空のセルの bins で、0 以下の数と 0 より大きい数の 2 行）で確かめた。
/// FIXME: bins が文字だけのときも同じかは確かめていない
fn fn_frequency(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 2)
  let data = numbers_of(args[0:1].to_owned(), ctx)
  let bins = match numbers_of(args[1:2].to_owned(), ctx) {
    [] => [0.0]
    bins => bins
  }
  let sorted = bins.copy()
  sorted.sort()
  let out = bins.map(b => {
    // b より小さい bins の最大の値
    let below = sorted
      .iter()
      .filter(c => c < b)
      .fold(init=None, (_, c) => Some(c))
    let n = data
      .iter()
      .filter(x => {
        x <= b &&
        (match below {
          Some(c) => x > c
          None => true
        })
      })
      .count()
    [@core.Value::Number(n.to_double())]
  })
  let top = sorted.last()
  let over = data
    .iter()
    .filter(x => {
      match top {
        Some(t) => x > t
        None => true
      }
    })
    .count()
  out.push([Number(over.to_double())])
  Arr(out)
}

///|
/// MODE の仲間が数える数値。範囲と配列の中は数値だけを数え（エラーは伝える）、直接の値と 1 つのセルの参照は
/// 数値でなければ（数に読める文字、空のセル、論理値も）#VALUE! にする。引数は書いた順に見る。
/// 根拠: Apache POI の FormulaEvalTestData_Copy.xlsx を Excel で保存した値（MODE(B8,"1",2,3) と、空のセルを
/// 指す MODE(B9,2,D7) は #VALUE!、MODE("1",1,#DIV/0!,2,3) は #VALUE!）。MODE.SNGL と MODE.MULT も同じとした（未検証）。
/// MODE の文書は「数に読めない文字はエラー」「参照の中の空のセルは無視する」と書き、数に読める文字と 1 つのセルの
/// 参照の扱いが保存された値と食い違う。文書の文は集計の関数に共通の書き方なので、保存された値に合わせた。
fn mode_numbers(args : Array[Expr], ctx : Ctx) -> Array[Double] raise Fail {
  let xs = []
  let direct = (v : @core.Value) => {
    match v {
      Number(n) => xs.push(n)
      Error(e) => raise Fail(e)
      _ => raise Fail(Value)
    }
  }
  let in_range = (v : @core.Value) => {
    match v {
      Number(n) => xs.push(n)
      Error(e) => raise Fail(e)
      _ => ()
    }
  }
  let read = (s : String, r : @core.Range) => {
    let r = clip(ctx, s, r)
    for row = r.start.row; row <= r.end.row; row = row + 1 {
      for col = r.start.col; col <= r.end.col; col = col + 1 {
        in_range(cell_value(ctx, s, { row, col, }))
      }
    }
  }
  for a in args {
    if a is Missing {
      continue
    }
    match eval(a, ctx) {
      Ref(s, r) if r.start.row == r.end.row && r.start.col == r.end.col =>
        match cell_value(ctx, s, r.start) {
          // 1 つのセルの論理値は飛ばす。根拠は Excel が保存した値（formulas のコーパスで、TRUE のセルと -0.1 を渡した
          // MODE、MODE.SNGL、MODE.MULT が #N/A）
          Bool(_) => ()
          v => direct(v)
        }
      Ref(s, r) => read(s, r)
      Refs(s, rs) => rs.each(r => read(s, r))
      Arr(rows) => rows.each(row => row.each(in_range))
      // 直に書いた空の文字は飛ばす。根拠は Excel が保存した値（formulas のコーパスで、範囲と "" を渡した MODE が範囲の
      // 最頻値を返した）。数に読める文字（"1"）は上の POI の保存値のとおり #VALUE!
      Scalar(Text("")) => ()
      Scalar(x) => direct(x)
      Ref3d(_, _) | Lambda(_) as v => raise Fail(v.unvalued_error())
    }
  }
  xs
}
