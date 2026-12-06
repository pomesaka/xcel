///|
/// 関数の値（LAMBDA）を受ける関数（BYROW、BYCOL、MAP、REDUCE、SCAN、MAKEARRAY）。
/// 根拠はそれぞれの文書。どれも「LAMBDA が不正か引数の数が合わなければ #VALUE!」
/// （https://support.microsoft.com/en-us/excel/functions/byrow-function ほか、関数の名前を変えた URL）。
/// FIXME: 文書の例の結果は画像だけで、例を写したテストの期待値は式から出した。

///|
/// i 番目の引数の関数の値。省けば #CALC!（BYROW の文書「LAMBDA を渡さなければ #CALC」）、関数の値でなければ #VALUE!。
fn lambda_arg(args : Array[Expr], i : Int32, ctx : Ctx) -> Closure raise Fail {
  if absent(args, i) {
    raise Fail(Calc)
  }
  match eval(args[i], ctx) {
    Lambda(c) => c
    Scalar(Error(e)) => raise Fail(e)
    _ => raise Fail(Value)
  }
}

///|
/// 関数の値が返した値を、1 つの値にする。1 つのセルの参照と 1×1 の配列は、その値。それより大きければ None。
fn single_value(v : Val, ctx : Ctx) -> @core.Value? raise Fail {
  match v {
    Scalar(x) => Some(x)
    Ref(_, r) if r.start == r.end => Some(scalar(v, ctx))
    Arr(rows) if rows.length() == 1 && rows[0].length() == 1 => Some(rows[0][0])
    Lambda(_) => Some(Error(v.unvalued_error()))
    _ => None
  }
}

///|
/// 要素ごとに呼んだ結果の値。1 つの値でなければ #CALC!。
/// FIXME: MAP、SCAN、MAKEARRAY で関数の値が配列を返したときの #CALC! は、文書に無く、実機で確かめていない。
fn element_value(v : Val, ctx : Ctx) -> @core.Value raise Fail {
  single_value(v, ctx).unwrap_or(Error(Calc))
}

///|
/// BYROW(array, lambda(row)) と BYCOL。行（列）ごとに関数の値を呼び、1 列（1 行）の結果にする。
/// 文書「LAMBDA が 1 つの値でないものを返せば #CALC」。
fn fn_by_line(by_row : Bool, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 2)
  let g = array_arg(args, 0, ctx)
  let c = lambda_arg(args, 1, ctx)
  let lines = if by_row { g } else { transpose(g) }
  let out = []
  for line in lines {
    let r = call_closure(
      c,
      [Arr(if by_row { [line] } else { line.map(v => [v]) })],
      ctx,
    )
    match single_value(r, ctx) {
      Some(x) => out.push(x)
      None => raise Fail(Calc)
    }
  }
  array_result(if by_row { out.map(x => [x]) } else { [out] })
}

///|
/// MAP(array1, [array2, ...], lambda)。配列の要素ごとに、同じ位置の要素を並べて関数の値を呼ぶ。
/// FIXME: 配列の大きさが違うときは、配列の演算と同じく大きいほうに揃え、足りない所を #N/A にしている。
/// 文書に無く、実機で確かめていない。
fn fn_map(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  if args.length() < 2 {
    raise Fail(Value)
  }
  let n = args.length() - 1
  let grids = Array::makei(n, i => array_arg(args, i, ctx))
  let c = lambda_arg(args, n, ctx)
  let h = grids.fold(init=0, (m, g) => @cmp.maximum(m, g.length()))
  let w = grids.fold(init=0, (m, g) => @cmp.maximum(m, g[0].length()))
  let out = []
  for i = 0; i < h; i = i + 1 {
    let row = []
    for j = 0; j < w; j = j + 1 {
      let vals = grids.map(g => Scalar(broadcast(g, i, j).unwrap_or(Error(NA))))
      row.push(element_value(call_closure(c, vals, ctx), ctx))
    }
    out.push(row)
  }
  array_result(out)
}

///|
/// REDUCE と SCAN の、初めの値と、関数の値に渡す要素。initial_value を省けば（書かないか空にすれば）、
/// 配列の最初の値を初めの値にし、残りの要素を渡す（REDUCE の文書「省けば配列の最初の値を初めの値にする」）。
/// FIXME: 最初の値を関数の値にもう一度渡すのかと、`REDUCE(,…)` と書かない形の違いは、文書に無く、実機で確かめていない。
/// SCAN の文書には省いたときの決まりが無く、REDUCE と同じにしている。
fn fold_args(
  args : Array[Expr],
  ctx : Ctx,
) -> (Val?, Array[@core.Value], Closure) raise Fail {
  let (init, a, l) = match args.length() {
    2 => (None, 0, 1)
    3 =>
      (if args[0] is Missing { None } else { Some(eval(args[0], ctx)) }, 1, 2)
    _ => raise Fail(Value)
  }
  let items = array_arg(args, a, ctx).iter().flat_map(r => r.iter()).collect()
  (init, items, lambda_arg(args, l, ctx))
}

///|
/// REDUCE([initial_value], array, lambda(accumulator, value))。要素を行の順に渡して積み上げ、最後の値を返す。
/// 積み上げた値は配列でもよい（VSTACK で行を足していく使い方）。
fn fn_reduce(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let (init, items, c) = fold_args(args, ctx)
  let (start, from) = match init {
    Some(v) => (v, 0)
    None => (Scalar(items[0]), 1)
  }
  let mut acc = start
  for k = from; k < items.length(); k = k + 1 {
    acc = call_closure(c, [acc, Scalar(items[k])], ctx)
  }
  acc
}

///|
/// SCAN([initial_value], array, lambda(accumulator, value))。REDUCE の途中の値を、array と同じ形で返す。
fn fn_scan(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let (init, items, c) = fold_args(args, ctx)
  let w = array_arg(args, args.length() - 2, ctx)[0].length()
  let out : Array[@core.Value] = []
  let mut acc = match init {
    Some(v) => v
    None => {
      out.push(items[0])
      Scalar(items[0])
    }
  }
  for k = out.length(); k < items.length(); k = k + 1 {
    acc = call_closure(c, [acc, Scalar(items[k])], ctx)
    out.push(element_value(acc, ctx))
  }
  array_result(
    Array::makei(out.length() / w, i => out[i * w:(i + 1) * w].to_owned()),
  )
}

///|
/// MAKEARRAY(rows, cols, lambda(row, col))。行と列の番号（1 から）で関数の値を呼んだ値の配列を作る。
/// 文書「rows か cols が 1 未満か数でなければ #VALUE!」
/// （https://support.microsoft.com/en-us/excel/functions/makearray-function）。
/// FIXME: 小数の rows と cols は切り捨てている。シートより大きいときの #NUM! は、文書に無く、実機で確かめていない。
fn fn_makearray(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 3, 3)
  let size = (i : Int32) => {
    match value_arg(args, i, ctx) {
      Number(x) if x >= 1.0 => x.floor()
      _ => raise Fail(Value)
    }
  }
  let h = size(0)
  let w = size(1)
  if h > @core.MAX_ROWS.to_double() || w > @core.MAX_COLS.to_double() {
    raise Fail(Num)
  }
  let c = lambda_arg(args, 2, ctx)
  let out = []
  for i = 1; i <= h.to_int(); i = i + 1 {
    let row = []
    for j = 1; j <= w.to_int(); j = j + 1 {
      let r = call_closure(
        c,
        [Scalar(Number(i.to_double())), Scalar(Number(j.to_double()))],
        ctx,
      )
      row.push(element_value(r, ctx))
    }
    out.push(row)
  }
  array_result(out)
}
