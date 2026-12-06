///|
/// 条件付きの集計（COUNTIF(S)、SUMIF(S)、AVERAGEIF(S)）。
/// 条件の範囲と値を読む範囲を、左上からのずれが同じセルどうしで照らす。

///|
/// 条件の範囲の 1 つ。範囲の左上と、照らす条件。
priv struct CondRange {
  sheet : String
  start : @core.CellRef
  crit : Criteria
}

///|
fn range_shape(r : @core.Range) -> (Int32, Int32) {
  (r.end.row - r.start.row + 1, r.end.col - r.start.col + 1)
}

///|
fn offset_ref(at : @core.CellRef, i : Int32, j : Int32) -> @core.CellRef {
  { row: at.row + i, col: at.col + j, }
}

///|
/// args[i] を条件として読む。エラー値の条件は伝えず、同じエラー値のセルに当てる（COUNTIF(AA7:AA13, 1/0) は
/// #DIV/0! のセルの数）。根拠: Apache POI の FormulaEvalTestData_Copy.xlsx を Excel で保存した値。
fn criteria_arg(
  args : Array[Expr],
  i : Int32,
  ctx : Ctx,
) -> Criteria raise Fail {
  parse_criteria(scalar(eval(args[i], ctx), ctx, arg=args[i]), ctx.env)
}

///|
/// args[from] から (範囲, 条件) の組を読む。範囲はどれも h×w でなければ #VALUE!。
/// 根拠: COUNTIFS の文書「追加の範囲は、最初の範囲と同じ行と列の数でなければならない」
/// （https://support.microsoft.com/en-us/office/countifs-function-dda3dc6e-f74e-4aee-88bc-aa8c2a866842）。
fn cond_ranges(
  args : Array[Expr],
  from : Int32,
  h : Int32,
  w : Int32,
  ctx : Ctx,
) -> Array[CondRange] raise Fail {
  let n = args.length() - from
  if n < 2 || n % 2 != 0 {
    raise Fail(Value)
  }
  let out = []
  for k = from; k < args.length(); k = k + 2 {
    let (s, r) = ref_arg(args, k, ctx)
    if range_shape(r) != (h, w) {
      raise Fail(Value)
    }
    let crit = criteria_arg(args, k + 1, ctx)
    out.push({ sheet: s, start: r.start, crit, })
  }
  out
}

///|
/// h×w の範囲の組を左上からのずれごとに照らし、全部の条件に当たるずれ (行, 列) を visit に渡す。
/// also は、条件は無いが値を読む範囲の左上（SUMIFS の sum_range）。
/// どの範囲のシートの大きさの外でもあるセルは、どの範囲でも空なので、1 つずつ見ずに数だけを返す
/// （どの条件も空に当たるときだけ、その数を返し、ほかは 0）。列全体の範囲で 100 万行をなめないため。
fn each_match(
  ctx : Ctx,
  h : Int32,
  w : Int32,
  conds : Array[CondRange],
  also : Array[(String, @core.CellRef)],
  visit : (Int32, Int32) -> Unit raise Fail,
) -> Double raise Fail {
  let env = ctx.env
  let mut hh = 0
  let mut ww = 0
  let sources = conds.map(c => (c.sheet, c.start))
  sources.push_iter(also.iter())
  for src in sources {
    let (s, at) = src
    let ext = (ctx.env.sheet_extent)(s).unwrap_or({ rows: 0, cols: 0, })
    hh = @cmp.maximum(hh, ext.rows - at.row)
    ww = @cmp.maximum(ww, ext.cols - at.col)
  }
  let hh = @cmp.minimum(@cmp.maximum(hh, 0), h)
  let ww = @cmp.minimum(@cmp.maximum(ww, 0), w)
  for i in 0..<hh {
    for j in 0..<ww {
      if conds
        .iter()
        .all(c => {
          c.crit.matches(
            cell_value(ctx, c.sheet, offset_ref(c.start, i, j)),
            env,
          )
        }) {
        visit(i, j)
      }
    }
  }
  let outside = h.to_double() * w.to_double() - hh.to_double() * ww.to_double()
  if outside > 0.0 && conds.iter().all(c => c.crit.matches(Empty, env)) {
    outside
  } else {
    0.0
  }
}

///|
/// 条件に当たる位置の、target の範囲の数値の和と個数。文字列と空は飛ばし、エラーは伝える。
/// 論理値は、bools なら TRUE を 1、FALSE を 0 として数え、そうでなければ飛ばす。
fn sum_matching(
  ctx : Ctx,
  bools~ : Bool = false,
  h : Int32,
  w : Int32,
  conds : Array[CondRange],
  target : (String, @core.CellRef),
) -> (Double, Int32) raise Fail {
  let (ts, tat) = target
  let mut sum = 0.0
  let mut n = 0
  // 大きさの外は空なので、和にも個数にも入らない
  let _ = each_match(ctx, h, w, conds, [target], (i, j) => {
    match cell_value(ctx, ts, offset_ref(tat, i, j)) {
      Number(x) => {
        sum += x
        n += 1
      }
      Bool(b) if bools => {
        sum += if b { 1.0 } else { 0.0 }
        n += 1
      }
      Error(e) => raise Fail(e)
      _ => ()
    }
  })
  (sum, n)
}

///|
/// COUNTIF と COUNTIFS。COUNTIF の範囲が参照でなく配列（式の結果）なら、その要素を照らす。
fn fn_countifs(
  is_single : Bool,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  if is_single {
    check_argc(args, 2, 2)
  } else if args.length() < 2 {
    raise Fail(Value)
  }
  let first = eval(args[0], ctx)
  match first {
    Ref(_, r) => {
      let (h, w) = range_shape(r)
      let conds = cond_ranges(args, 0, h, w, ctx)
      let mut n = 0.0
      let outside = each_match(ctx, h, w, conds, [], (_, _) => n += 1.0)
      num(n + outside)
    }
    _ if is_single => {
      let crit = criteria_arg(args, 1, ctx)
      let mut n = 0
      for row in grid(first, ctx) {
        for v in row {
          if crit.matches(v, ctx.env) {
            n += 1
          }
        }
      }
      num(n.to_double())
    }
    Scalar(Error(e)) => raise Fail(e)
    _ => raise Fail(Value)
  }
}

///|
/// SUMIF(range, criteria, [sum_range]) と AVERAGEIF。値を読む範囲は左上だけを使い、大きさは range に合わせる。
/// 根拠: SUMIF の文書「sum_range は range と同じ大きさと形でなくてよく、sum_range の左上のセルから
/// range と同じ大きさの範囲を足す」（https://support.microsoft.com/en-us/office/sumif-function-169b8c99-c05c-4483-a712-1697a653039b）。
fn fn_sumif(is_average : Bool, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 3)
  let (s, r) = ref_arg(args, 0, ctx)
  let (h, w) = range_shape(r)
  let conds = cond_ranges(args[0:2].to_owned(), 0, h, w, ctx)
  let target = if absent(args, 2) {
    (s, r.start)
  } else {
    let (ts, tr) = ref_arg(args, 2, ctx)
    (ts, tr.start)
  }
  let (sum, n) = sum_matching(ctx, h, w, conds, target)
  average_or_sum(is_average, sum, n)
}

///|
/// SUMIFS(sum_range, criteria_range1, criteria1, ...) と AVERAGEIFS。どの範囲も sum_range と同じ大きさ。
/// SUMIFS は sum_range の TRUE を 1、FALSE を 0 として足す。
/// 根拠: SUMIFS の文書「Sum_range の TRUE は 1、FALSE は 0 と評価する」
/// （https://support.microsoft.com/en-us/office/sumifs-function-c9e748f5-7ea7-455d-9406-611cebce642b）、
/// AVERAGEIFS の文書「AVERAGEIF と違い、criteria_range は average_range と同じ大きさと形でなければならない」
/// （https://support.microsoft.com/en-us/office/averageifs-function-48910c45-1fc0-4389-a028-f7c5c3001690）。
/// FIXME: 論理値の扱いは実機で確かめていない。SUMIFS が TRUE を足すことは文書の 1 文だけが根拠で、
/// SUMIF と AVERAGEIFS は論理値を飛ばしている（AVERAGEIFS の文書の「range の TRUE は 1」が
/// average_range を指すかは読み取れない）。
fn fn_sumifs(
  is_average : Bool,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let (target, h, w, conds) = target_and_conds(args, ctx)
  let (sum, n) = sum_matching(ctx, h, w, conds, target, bools=!is_average)
  average_or_sum(is_average, sum, n)
}

///|
/// SUMIFS、AVERAGEIFS、MAXIFS、MINIFS の引数（値を読む範囲, 条件の範囲 1, 条件 1, ...）を読む。
/// 値を読む範囲の左上、その大きさ、条件の組を返す。条件の範囲はどれも値を読む範囲と同じ大きさ。
fn target_and_conds(
  args : Array[Expr],
  ctx : Ctx,
) -> ((String, @core.CellRef), Int32, Int32, Array[CondRange]) raise Fail {
  if args.length() < 3 {
    raise Fail(Value)
  }
  let (s, r) = ref_arg(args, 0, ctx)
  let (h, w) = range_shape(r)
  ((s, r.start), h, w, cond_ranges(args, 1, h, w, ctx))
}

///|
/// 根拠: AVERAGEIF の文書「条件に当たるセルが無ければ #DIV/0!」
/// （https://support.microsoft.com/en-us/office/averageif-function-faec8e2e-0dec-4308-af69-f5576d8ac642）。
fn average_or_sum(is_average : Bool, sum : Double, n : Int32) -> Val raise Fail {
  if !is_average {
    return num(sum)
  }
  if n == 0 {
    raise Fail(Div0)
  }
  num(sum / n.to_double())
}

///|
/// MAXIFS(max_range, criteria_range1, criteria1, ...) と MINIFS。条件に当たるセルの数の最大（最小）。
/// 数でない値（文字列、論理値、空）は飛ばし、当たるセルに数が無ければ 0。範囲はどれも max_range と同じ大きさ。
/// 根拠: MAXIFS の文書（https://support.microsoft.com/en-us/office/maxifs-function-dfd611e6-da2c-488a-919b-9b6376b28883）。
/// FIXME: 当たるセルが無いときの 0 と、大きさが違うときの #VALUE! は、実機で確かめていない。
fn fn_maxifs(is_max : Bool, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let (target, h, w, conds) = target_and_conds(args, ctx)
  let (s, at) = target
  let mut acc : Double? = None
  let _ = each_match(ctx, h, w, conds, [target], (i, j) => {
    match cell_value(ctx, s, offset_ref(at, i, j)) {
      Number(x) =>
        acc = Some(
          match acc {
            None => x
            Some(a) =>
              if is_max {
                @cmp.maximum(a, x)
              } else {
                @cmp.minimum(a, x)
              }
          },
        )
      Error(e) => raise Fail(e)
      _ => ()
    }
  })
  num(acc.unwrap_or(0.0))
}
