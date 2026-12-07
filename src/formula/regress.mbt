///|
/// 最小二乗の回帰の関数（LINEST、LOGEST、TREND、GROWTH）。
/// 根拠: LINEST、LOGEST、TREND、GROWTH の文書（https://support.microsoft.com/en-us/excel/functions/linest-function
/// など、2026-12-06 に読んだ）。known_y's が 1 列なら known_x's の列が、1 行なら行が 1 つの変数。known_x's を省けば
/// {1,2,3,...}。const が偽なら b を 0（LOGEST と GROWTH は 1）にする。stats の 5 行は
/// {m_n..m_1,b; se_n..se_1,se_b; r2,se_y; F,df; ss_reg,ss_resid} で、空いた所は #N/A、const が偽なら se_b も #N/A。
/// 共線の列は除き、その係数と標準誤差を 0 にして、自由度を 1 つ増やす。
/// LOGEST と GROWTH は ln(y) の回帰で、y が 0 以下なら #NUM!。
/// 引数（known_y's、known_x's、new_x's、const、stats）のどこかにエラー値があれば、そのエラーでなく #VALUE!。
/// 根拠: Excel が保存した値（formulas のコーパス。範囲が #N/A や #DIV/0! を含むか、const が #N/A の LINEST、LOGEST、
/// TREND、GROWTH は #VALUE!）。
/// FIXME: 次は文書に無く、実機で確かめていない。形が合わなければ #REF!、数でない値は #VALUE!、自由度が 0 のときと
/// 全平方和が 0 のときの統計量は #NUM!。共線の列のどれを除くか（ここでは後ろの列を除く）。

///|
/// regress.mbt の関数の仕様。
fn regress_specs() -> Array[FnSpec] {
  [
    spec(
      "LINEST",
      Documented(["known_y's", "[known_x's]", "[const]", "[stats]"]),
      (args, ctx) => impl_linest(is_logest=false, args, ctx),
    ),
    spec(
      "LOGEST",
      Documented(["known_y's", "[known_x's]", "[const]", "[stats]"]),
      (args, ctx) => impl_linest(is_logest=true, args, ctx),
    ),
    spec(
      "TREND",
      Documented(["known_y's", "[known_x's]", "[new_x's]", "[const]"]),
      (args, ctx) => impl_trend(is_growth=false, args, ctx),
    ),
    spec(
      "GROWTH",
      Documented(["known_y's", "[known_x's]", "[new_x's]", "[const]"]),
      (args, ctx) => impl_trend(is_growth=true, args, ctx),
    ),
  ]
}

///|
/// LINEST、LOGEST。
fn impl_linest(
  is_logest~ : Bool,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let log = is_logest
  let data = regress_data(args, ctx, log)
  let cnst = opt_flag(args, 2, ctx)
  let stats = if absent(args, 3) { false } else { regress_flag(args, 3, ctx) }
  linest_result(fit(data.ys, data.xs, cnst), log, stats)
}

///|
/// TREND、GROWTH。
fn impl_trend(
  is_growth~ : Bool,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let log = is_growth
  let data = regress_data(args, ctx, log)
  let cnst = opt_flag(args, 3, ctx)
  let f = fit(data.ys, data.xs, cnst)
  let (obs, shape) = if absent(args, 2) {
    (data.xs, data.out_shape)
  } else {
    new_observations(numeric_grid(grid_arg(args, 2, ctx)), data)
  }
  let ys = obs.map(row => {
    let mut y = f.b
    for j, x in row {
      y += f.coef[j] * x
    }
    @core.Value::Number(if log { @math.exp(y) } else { y })
  })
  array_result(
    Array::makei(shape.0, i => Array::makei(shape.1, j => ys[i * shape.1 + j])),
  )
}

///|
/// 省けば真の論理値の引数（const）。
fn opt_flag(args : Array[Expr], i : Int32, ctx : Ctx) -> Bool raise Fail {
  if absent(args, i) {
    true
  } else {
    regress_flag(args, i, ctx)
  }
}

///|
/// 回帰の関数の論理値の引数（const、stats）。エラー値は #VALUE! にする（先頭の根拠）。
fn regress_flag(args : Array[Expr], i : Int32, ctx : Ctx) -> Bool raise Fail {
  bool_arg(args, i, ctx) catch {
    Fail(_) => raise Fail(Value)
    e => raise e
  }
}

///|
/// known_y's の形。Column と Row は複数の変数を取れる。Grid は 1 つの変数で、x と同じ形。
priv enum YShape {
  Column
  Row
  Grid
}

///|
/// 回帰に渡すデータ。xs は観測ごとの変数の値（n 行 k 列）。out_shape は known_x's の観測を予測したときの
/// 結果の形（行と列の数）。
priv struct RegressData {
  ys : Array[Double]
  xs : Array[Array[Double]]
  kind : YShape
  k : Int32
  out_shape : (Int32, Int32)
}

///|
/// 数の 2 次元の並びに直す。数でない値もエラー値も #VALUE!（先頭の根拠）。
fn numeric_grid(
  g : Array[Array[@core.Value]],
) -> Array[Array[Double]] raise Fail {
  g.map(row => {
    row.map(v => {
      match v {
        Number(x) => x
        _ => raise Fail(Value)
      }
    })
  })
}

///|
/// known_y's と known_x's を読み、観測の並びにする。log なら y を ln(y) にする。
fn regress_data(
  args : Array[Expr],
  ctx : Ctx,
  log : Bool,
) -> RegressData raise Fail {
  // 形を先に比べ、合わなければ値を見ずに #REF!。根拠: Excel が保存した値。pycel の tests/fixtures/stats.xlsx で、
  // 空のセルを含む y と行の数の違う x の LINEST(B2:B14, A2:A13^{1,2}) は #REF!（2026-12-06 に確かめた）。
  // FIXME: 形が合わず、エラー値も含むときにどちらを返すかは確かめていない。いまは #REF!
  let yraw = grid_arg(args, 0, ctx)
  let h = yraw.length()
  let w = yraw[0].length()
  let xraw = if absent(args, 1) {
    None
  } else {
    let g = grid_arg(args, 1, ctx)
    let xh = g.length()
    let xw = g[0].length()
    if !((w == 1 && xh == h) || (h == 1 && xw == w) || (xh == h && xw == w)) {
      raise Fail(Ref)
    }
    Some(g)
  }
  let yg = numeric_grid(yraw)
  let ys = []
  for row in yg {
    for y in row {
      if log && y <= 0.0 {
        raise Fail(Num)
      }
      ys.push(if log { @math.ln(y) } else { y })
    }
  }
  let xg = match xraw {
    None =>
      Array::makei(h, i => Array::makei(w, j => (i * w + j + 1).to_double()))
    Some(g) => numeric_grid(g)
  }
  let xh = xg.length()
  let xw = xg[0].length()
  if w == 1 && xh == h {
    { ys, xs: xg, kind: Column, k: xw, out_shape: (h, 1), }
  } else if h == 1 && xw == w {
    let xs = Array::makei(w, j => Array::makei(xh, i => xg[i][j]))
    { ys, xs, kind: Row, k: xh, out_shape: (1, w), }
  } else if xh == h && xw == w {
    let xs = []
    for row in xg {
      for x in row {
        xs.push([x])
      }
    }
    { ys, xs, kind: Grid, k: 1, out_shape: (h, w), }
  } else {
    raise Fail(Ref)
  }
}

///|
/// new_x's を観測の並びと結果の形にする。変数が 1 つなら new_x's のどの値も 1 つの観測で、結果は new_x's と
/// 同じ形。複数なら、known_y's が 1 列のときは new_x's の行が、1 行のときは列が観測。変数の数が合わなければ #REF!。
fn new_observations(
  g : Array[Array[Double]],
  data : RegressData,
) -> (Array[Array[Double]], (Int32, Int32)) raise Fail {
  let h = g.length()
  let w = g[0].length()
  if data.k == 1 {
    let obs = []
    for row in g {
      for x in row {
        obs.push([x])
      }
    }
    return (obs, (h, w))
  }
  match data.kind {
    Column if w == data.k => (g, (h, 1))
    Row if h == data.k =>
      (Array::makei(w, j => Array::makei(h, i => g[i][j])), (1, w))
    _ => raise Fail(Ref)
  }
}

///|
/// 回帰の結果。coef は変数ごとの係数（除いた列は 0）。se も同じ。統計量は、定まらなければ NaN か無限大。
priv struct Fit {
  coef : Array[Double]
  b : Double
  se : Array[Double]
  se_b : Double?
  r2 : Double
  sey : Double
  f : Double
  df : Double
  ssreg : Double
  ssresid : Double
}

///|
/// 最小二乗で ys を xs に当てはめる。cnst なら平均を引いてから解き、切片を平均から戻す。
/// 列は前から順にグラム・シュミットで直交化し、前の列の組み合わせで表せる列（残りの長さが元の 1e-12 以下）を除く。
fn fit(ys : Array[Double], xs : Array[Array[Double]], cnst : Bool) -> Fit {
  let n = ys.length()
  let k = xs[0].length()
  let my = if cnst { mean(ys) } else { 0.0 }
  let mx = Array::makei(k, j => {
    if cnst {
      mean(xs.map(row => row[j]))
    } else {
      0.0
    }
  })
  let yc = ys.map(y => y - my)
  // 直交化した列（観測の長さ）と、R の行（残した列の順）
  let q : Array[Array[Double]] = []
  let r : Array[Array[Double]] = []
  let kept : Array[Int32] = []
  for j in 0..<k {
    let col = Array::makei(n, i => xs[i][j] - mx[j])
    let orig = norm2(col)
    let rcol = []
    for qi in q {
      let d = dot(qi, col)
      rcol.push(d)
      for i in 0..<n {
        col[i] -= d * qi[i]
      }
    }
    let len = norm2(col)
    if len <= 1.0e-12 * orig || len == 0.0 {
      continue
    }
    rcol.push(len)
    q.push(col.map(v => v / len))
    // R の列 rcol を行の並びへ入れる
    for i, rv in rcol {
      if i == r.length() {
        r.push([])
      }
      while r[i].length() < kept.length() {
        r[i].push(0.0)
      }
      r[i].push(rv)
    }
    kept.push(j)
  }
  let p = kept.length()
  // R を正方にそろえる（上三角）
  for i in 0..<p {
    while r[i].length() < p {
      r[i].push(0.0)
    }
  }
  let c = q.map(qi => dot(qi, yc))
  let m = Array::make(p, 0.0)
  for i = p - 1; i >= 0; i = i - 1 {
    let mut s = c[i]
    for l in (i + 1)..<p {
      s -= r[i][l] * m[l]
    }
    m[i] = s / r[i][i]
  }
  // R の逆行列（上三角）と、係数の共分散のもと (R^-1)(R^-1)^T
  let rinv = Array::makei(p, _ => Array::make(p, 0.0))
  for i = p - 1; i >= 0; i = i - 1 {
    rinv[i][i] = 1.0 / r[i][i]
    for j in (i + 1)..<p {
      let mut s = 0.0
      for l in (i + 1)..<=j {
        s += r[i][l] * rinv[l][j]
      }
      rinv[i][j] = -s / r[i][i]
    }
  }
  let cov = Array::makei(p, a => {
    Array::makei(p, b => {
      let mut s = 0.0
      for l in 0..<p {
        s += rinv[a][l] * rinv[b][l]
      }
      s
    })
  })
  let coef = Array::make(k, 0.0)
  for i, j in kept {
    coef[j] = m[i]
  }
  let mut b = my
  for j in 0..<k {
    b -= coef[j] * mx[j]
  }
  let mut ssresid = 0.0
  for i in 0..<n {
    let mut yhat = 0.0
    for j in 0..<k {
      yhat += coef[j] * (xs[i][j] - mx[j])
    }
    let e = yc[i] - yhat
    ssresid += e * e
  }
  let sstotal = dot(yc, yc)
  let ssreg = sstotal - ssresid
  let df = (n - p - (if cnst { 1 } else { 0 })).to_double()
  let sey = (ssresid / df).sqrt()
  let se = Array::make(k, 0.0)
  for i, j in kept {
    se[j] = sey * cov[i][i].sqrt()
  }
  let se_b = if cnst {
    let mut s = 1.0 / n.to_double()
    for a in 0..<p {
      for bb in 0..<p {
        s += mx[kept[a]] * cov[a][bb] * mx[kept[bb]]
      }
    }
    Some(sey * s.sqrt())
  } else {
    None
  }
  {
    coef,
    b,
    se,
    se_b,
    r2: ssreg / sstotal,
    sey,
    f: ssreg / p.to_double() / (ssresid / df),
    df,
    ssreg,
    ssresid,
  }
}

///|
fn dot(a : Array[Double], b : Array[Double]) -> Double {
  let mut s = 0.0
  for i, x in a {
    s += x * b[i]
  }
  s
}

///|
fn norm2(a : Array[Double]) -> Double {
  dot(a, a).sqrt()
}

///|
/// 統計量の値。定まらない（NaN か無限大）なら #NUM!。
fn stat_value(x : Double) -> @core.Value {
  if x.is_nan() || x.is_inf() {
    Error(Num)
  } else {
    Number(x)
  }
}

///|
/// LINEST と LOGEST の結果の表。LOGEST は係数と b を exp で戻す（標準誤差と統計量は ln(y) の回帰のまま）。
fn linest_result(f : Fit, log : Bool, stats : Bool) -> Val raise Fail {
  let k = f.coef.length()
  let tr = (x : Double) => if log { @math.exp(x) } else { x }
  let first : Array[@core.Value] = Array::makei(k, i => {
    Number(tr(f.coef[k - 1 - i]))
  })
  first.push(Number(tr(f.b)))
  if !stats {
    return array_result([first])
  }
  let w = k + 1
  let pad = (vals : Array[@core.Value]) => {
    while vals.length() < w {
      vals.push(Error(NA))
    }
    vals
  }
  let se_row : Array[@core.Value] = Array::makei(k, i => {
    stat_value(f.se[k - 1 - i])
  })
  se_row.push(
    match f.se_b {
      Some(s) => stat_value(s)
      None => Error(NA)
    },
  )
  array_result([
    first,
    se_row,
    pad([stat_value(f.r2), stat_value(f.sey)]),
    pad([stat_value(f.f), Number(f.df)]),
    pad([stat_value(f.ssreg), stat_value(f.ssresid)]),
  ])
}
