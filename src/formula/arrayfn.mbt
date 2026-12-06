///|
/// 配列を返す関数（SEQUENCE、UNIQUE、FILTER、SORT、SORTBY）。結果は Arr で返す。
/// こぼれる式（calc の Spill）として書けば範囲へこぼれ、ほかの関数の引数に書けば配列として渡る。
/// 普通の式（暗黙の交差）のセルでは、左上の値だけが入る。
/// 引数は配列数式と同じに評価する（`FILTER(A1:A9,B1:B9>0)` の比べ方を要素ごとにするため）。

///|
fn array_ctx(ctx : Ctx) -> Ctx {
  { ..ctx, array: true, }
}

///|
/// 引数を値の 2 次元の並びとして読む。比べ方などの式は要素ごとに計算する。
fn array_arg(
  args : Array[Expr],
  i : Int32,
  ctx : Ctx,
) -> Array[Array[@core.Value]] raise Fail {
  let actx = array_ctx(ctx)
  grid(eval(args[i], actx), actx)
}

///|
/// 結果の並び。空なら #CALC!、1 つの要素なら単一の値にする。
fn array_result(rows : Array[Array[@core.Value]]) -> Val raise Fail {
  if rows.length() == 0 || rows[0].length() == 0 {
    raise Fail(Calc)
  }
  if rows.length() == 1 && rows[0].length() == 1 {
    Scalar(rows[0][0])
  } else {
    Arr(rows)
  }
}

///|
fn transpose(g : Array[Array[@core.Value]]) -> Array[Array[@core.Value]] {
  if g.length() == 0 {
    return []
  }
  Array::makei(g[0].length(), j => Array::makei(g.length(), i => g[i][j]))
}

///|
/// SEQUENCE(rows, [columns], [start], [step])。rows と columns の小数部は切り捨てる。
/// 根拠: SEQUENCE の文書（https://support.microsoft.com/en-us/office/sequence-function-57467a98-57e0-4817-9f14-2eb78519ca90）。
/// FIXME: rows か columns が 0 のときの #CALC! と、負のときの #VALUE! は、実機で確かめていない。
/// 大きさの上限はシートの行と列の数にしている。
fn fn_sequence(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 4)
  let h = num_arg(args, 0, ctx).floor()
  let w = opt_num(args, 1, 1.0, ctx).floor()
  let start = opt_num(args, 2, 1.0, ctx)
  let step = opt_num(args, 3, 1.0, ctx)
  if h < 0.0 || w < 0.0 {
    raise Fail(Value)
  }
  if h == 0.0 || w == 0.0 {
    raise Fail(Calc)
  }
  if h > @core.MAX_ROWS.to_double() || w > @core.MAX_COLS.to_double() {
    raise Fail(Value)
  }
  let w = w.to_int()
  array_result(
    Array::makei(h.to_int(), i => {
      Array::makei(w, j => {
        @core.Value::Number(start + step * (i * w + j).to_double())
      })
    }),
  )
}

///|
/// 2 つの行（列）が同じか。文字列は大文字小文字を区別しない（= の演算子と同じ）。
fn same_line(a : Array[@core.Value], b : Array[@core.Value]) -> Bool {
  a.length() == b.length() &&
  a
  .iter()
  .zip(b.iter())
  .all(p => {
    match p {
      (Error(x), Error(y)) => x == y
      (Error(_), _) | (_, Error(_)) => false
      (x, y) => type_rank(x) == type_rank(y) && compare(x, y) == 0
    }
  })
}

///|
/// UNIQUE(array, [by_col], [exactly_once])。重ならない行（by_col なら列）を、最初に出た順に返す。
/// exactly_once なら、1 度だけ出た行だけを返す。
/// 根拠: UNIQUE の文書（https://support.microsoft.com/en-us/office/unique-function-c5ab87fd-30a3-4ce9-9d1a-40204fb85e1e）。
/// FIXME: 文字列の大文字小文字を区別しないことは、実機で確かめていない。
fn fn_unique(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 3)
  let g = array_arg(args, 0, ctx)
  let by_col = !absent(args, 1) && bool_arg(args, 1, ctx)
  let once = !absent(args, 2) && bool_arg(args, 2, ctx)
  let lines = if by_col { transpose(g) } else { g }
  let out = []
  for line in lines {
    let n = lines.iter().filter(l => same_line(l, line)).count()
    if (once && n != 1) || out.iter().any(l => same_line(l, line)) {
      continue
    }
    out.push(line)
  }
  array_result(if by_col { transpose(out) } else { out })
}

///|
/// FILTER(array, include, [if_empty])。include は array と同じ高さの 1 列か、同じ幅の 1 行で、
/// TRUE（0 でない数）の行（列）だけを残す。残らなければ if_empty、無ければ #CALC!。
/// 根拠: FILTER の文書「include の大きさが合わなければ #VALUE!。空の結果は #CALC!」
/// （https://support.microsoft.com/en-us/office/filter-function-f4f7cb66-82eb-4767-8f7c-4877ad80c759）。
fn fn_filter(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 3)
  let g = array_arg(args, 0, ctx)
  let inc = array_arg(args, 1, ctx)
  let h = g.length()
  let w = g[0].length()
  // 1 列で高さが合えば行を、1 行で幅が合えば列を選ぶ。1×1 の array は行として選ぶ
  let (keep, by_row) = if inc[0].length() == 1 && inc.length() == h {
    (inc.map(row => row[0]), true)
  } else if inc.length() == 1 && inc[0].length() == w {
    (inc[0], false)
  } else {
    raise Fail(Value)
  }
  let flags = keep.map(v => {
    match v {
      Error(e) => raise Fail(e)
      Empty => false
      _ => to_bool(v)
    }
  })
  let out = if by_row {
    g.iter().zip(flags.iter()).filter(p => p.1).map(p => p.0).collect()
  } else {
    g.map(row => {
      row.iter().zip(flags.iter()).filter(p => p.1).map(p => p.0).collect()
    })
  }
  if out.length() == 0 || out[0].length() == 0 {
    return if absent(args, 2) { raise Fail(Calc) } else { eval(args[2], ctx) }
  }
  array_result(out)
}

///|
/// SORT と SORTBY の sort_order の引数。1 は昇順、-1 は降順。ほかは #VALUE!。
fn sort_desc_arg(v : Double) -> Bool raise Fail {
  if v == 1.0 {
    false
  } else if v == -1.0 {
    true
  } else {
    raise Fail(Value)
  }
}

///|
/// 行の並びを、鍵の並びで安定に並べ替える。keys[k] は k 番目の鍵の、行ごとの値。
fn sort_lines(
  lines : Array[Array[@core.Value]],
  keys : Array[(Array[@core.Value], Bool)],
) -> Array[Array[@core.Value]] {
  let idx = Array::makei(lines.length(), i => i)
  // 標準の sort は安定でないので、同じ鍵なら元の位置で比べる
  idx.sort_by((x, y) => {
    for key in keys {
      let (vals, desc) = key
      let c = sort_compare(
        vals[x],
        vals[y],
        descending=desc,
        case_sensitive=false,
      )
      if c != 0 {
        return c
      }
    }
    x - y
  })
  idx.map(i => lines[i])
}

///|
/// SORT(array, [sort_index], [sort_order], [by_col])。sort_index 列目（by_col なら行目）で並べ替える。
/// sort_index と sort_order は配列を受け、sort_index の順に複数の鍵で並べる（持ち上げない）。
/// 根拠: SORT の文書（https://support.microsoft.com/en-us/office/sort-function-22f63bd0-ccc8-492f-953d-c20e8e44b86c）。
/// FIXME: sort_order が 1 つの値なら全部の鍵に当て、数が sort_index と合わなければ #VALUE! にした。
/// 文書に無く、実機で確かめていない
fn fn_sort(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 4)
  let g = array_arg(args, 0, ctx)
  let by_col = !absent(args, 3) && bool_arg(args, 3, ctx)
  let lines = if by_col { transpose(g) } else { g }
  let numbers = (i : Int32) => {
    if absent(args, i) {
      [1.0]
    } else {
      array_arg(args, i, ctx).flatten().map(x => to_number(need(x), ctx))
    }
  }
  let indexes = numbers(1)
  let orders = numbers(2)
  if orders.length() != 1 && orders.length() != indexes.length() {
    raise Fail(Value)
  }
  let keys = []
  for n, x in indexes {
    let k = x.floor()
    if k < 1.0 || k > lines[0].length().to_double() {
      raise Fail(Value)
    }
    let desc = sort_desc_arg(orders[if orders.length() == 1 { 0 } else { n }])
    let k = k.to_int() - 1
    keys.push((lines.map(l => l[k]), desc))
  }
  let out = sort_lines(lines, keys)
  array_result(if by_col { transpose(out) } else { out })
}

///|
/// SORTBY(array, by_array1, [sort_order1], ...)。by_array は array と同じ高さの 1 列（行を並べる）か、
/// 同じ幅の 1 行（列を並べる）で、どれも同じ向き。
/// 根拠: SORTBY の文書「by_array は 1 行か 1 列で、array と大きさが合わなければ #VALUE!」
/// （https://support.microsoft.com/en-us/office/sortby-function-cd2d7a62-1b93-435c-b561-d6a35134f28f）。
fn fn_sortby(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  if args.length() < 2 {
    raise Fail(Value)
  }
  let g = array_arg(args, 0, ctx)
  let keys : Array[(Array[@core.Value], Bool)] = []
  let mut by_col : Bool? = None
  let mut i = 1
  while i < args.length() {
    let b = array_arg(args, i, ctx)
    let desc = sort_desc_arg(opt_num(args, i + 1, 1.0, ctx))
    let (vals, col) = if b[0].length() == 1 && b.length() == g.length() {
      (b.map(row => row[0]), false)
    } else if b.length() == 1 && b[0].length() == g[0].length() {
      (b[0], true)
    } else {
      raise Fail(Value)
    }
    if by_col is Some(c) && c != col {
      raise Fail(Value)
    }
    by_col = Some(col)
    keys.push((vals, desc))
    i += 2
  }
  let by_col = by_col.unwrap_or(false)
  let lines = if by_col { transpose(g) } else { g }
  let out = sort_lines(lines, keys)
  array_result(if by_col { transpose(out) } else { out })
}
