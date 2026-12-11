///|
/// 集計を番号で選ぶ関数（SUBTOTAL、AGGREGATE）。
/// 根拠: SUBTOTAL の文書（https://support.microsoft.com/en-us/office/subtotal-function-7b027003-f060-4ade-9040-e478765b9939、
/// 2026-12-06 に読んだ）。AGGREGATE は VBA の WorksheetFunction の文書（https://learn.microsoft.com/en-us/office/vba/api/excel.worksheetfunction.aggregate、
/// 2026-12-06 に読んだ。support.microsoft.com の頁は 403 で読めなかった）による。
/// 範囲の中の SUBTOTAL と AGGREGATE の式のセル（入れ子の集計）と、隠れた行は、Env の cell_formula と row_visibility で除く。
/// フィルターで隠れた行は、SUBTOTAL ではどの番号でも除く（文書「フィルターの結果に入らない行は、function_num に
/// よらず無視する」）。AGGREGATE では、隠れた行を除く options のときだけ除く。
/// FIXME: AGGREGATE がフィルターで隠れた行をどう扱うかは、文書に無く、実機で確かめていない。
/// 行の非表示が変わったときは、src/calc が Expr::reads_row_visibility の式を計算し直す。

///|
/// 式がシートの並びの位置を読む関数（SHEET、SHEETS）を含むか。シートを並べ替えたときに、計算し直す式を選ぶのに使う。
pub fn Expr::reads_sheet_order(self : Expr) -> Bool {
  let mut v = false
  self.each_node(e => {
    if e is Call(name, _) &&
      registry().get(name) is Some({ reads_sheet_order: true, .. }) {
      v = true
    }
  })
  v
}

///|
/// 式が行の見え方を読む関数（SUBTOTAL、AGGREGATE）を含むか。行を隠すか見せたときに、計算し直す式を選ぶのに使う。
pub fn Expr::reads_row_visibility(self : Expr) -> Bool {
  let mut v = false
  self.each_node(e => {
    if e is Call(name, _) &&
      registry().get(name) is Some({ reads_row_visibility: true, .. }) {
      v = true
    }
  })
  v
}

///|
/// aggregate.mbt の関数の仕様。
fn aggregate_specs() -> Array[FnSpec] {
  [
    spec(
      "SUBTOTAL",
      Documented(["function_num", "ref1", "[ref2]", "..."]),
      (args, ctx) => fn_subtotal(args, ctx),
      reads_row_visibility=true,
      aggregates_from=Some(1),
    ),
    spec(
      "AGGREGATE",
      Documented(["function_num", "options", "ref1", "[ref2]", "..."]),
      (args, ctx) => fn_aggregate(args, ctx),
      prefix=Xlfn,
      reads_row_visibility=true,
      aggregates_from=Some(2),
    ),
  ]
}

///|
/// SUBTOTAL(function_num, ref1, ...)。function_num は 1〜11 か 101〜111（AVERAGE、COUNT、COUNTA、MAX、MIN、
/// PRODUCT、STDEV、STDEVP、SUM、VAR、VARP の順）。ほかの番号は #VALUE!。
/// FIXME: 番号の範囲の外を #VALUE! にすることは、文書に無く、実機で確かめていない。
fn fn_subtotal(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let f = int_arg(args, 0, ctx)
  let code = if f >= 1 && f <= 11 {
    f
  } else if f >= 101 && f <= 111 {
    f - 100
  } else {
    raise Fail(Value)
  }
  let vals = ref_values(
    args,
    1,
    ctx,
    skip_nested=true,
    skip_rows=if f > 100 { [Hidden, Filtered] } else { [Filtered] },
  )
  num(aggregate_values(code, vals, false, None))
}

///|
/// AGGREGATE(function_num, options, ref1, ...) と AGGREGATE(function_num, options, array, k)。
/// function_num の 1〜11 は SUBTOTAL と同じ、12 MEDIAN、13 MODE.SNGL、14 LARGE、15 SMALL、16 PERCENTILE.INC、
/// 17 QUARTILE.INC、18 PERCENTILE.EXC、19 QUARTILE.EXC。14〜19 は配列の形で、4 番目の引数 k が要る（無ければ #VALUE!）。
/// options は 0〜7 で、省けば 0。2、3、6、7 はエラー値を飛ばす（ほかの意味は上の FIXME）。
/// 根拠: AGGREGATE の文書の function_num と options の表、「2 番目の ref が要るのに無ければ #VALUE!」。
/// FIXME: 番号と options の範囲の外を #VALUE! にすること、1〜13 に配列を渡したときの扱い（文書は使えないとだけ書く。
/// ここでは参照と同じに集計する）は、実機で確かめていない。
fn fn_aggregate(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let f = int_arg(args, 0, ctx)
  let opt = if absent(args, 1) { 0 } else { int_arg(args, 1, ctx) }
  if f < 1 || f > 19 || opt < 0 || opt > 7 {
    raise Fail(Value)
  }
  let skip_errors = opt == 2 || opt == 3 || opt == 6 || opt == 7
  if f >= 14 {
    if args.length() != 4 || absent(args, 3) {
      raise Fail(Value)
    }
    let vals = []
    for row in grid_arg(args, 2, ctx) {
      vals.append(row)
    }
    let k = num_arg(args, 3, ctx)
    return num(aggregate_values(f, vals, skip_errors, Some(k)))
  }
  let vals = ref_values(
    args,
    2,
    ctx,
    skip_nested=opt <= 3,
    skip_rows=if opt % 2 == 1 { [Hidden, Filtered] } else { [] },
  )
  num(aggregate_values(f, vals, skip_errors, None))
}

///|
/// from 番目からの引数の値を並べる。どれも参照の中の値として扱う（直接の数も数を表す文字列も変換しない）。
/// 参照の中の、skip_nested なら SUBTOTAL か AGGREGATE を含む式のセルを、見え方が skip_rows にある行を除く。
/// 配列と直接の値は除かない。
fn ref_values(
  args : Array[Expr],
  from : Int32,
  ctx : Ctx,
  skip_nested~ : Bool,
  skip_rows~ : Array[RowVisibility],
) -> Array[@core.Value] raise Fail {
  let vals = []
  for i = from; i < args.length(); i = i + 1 {
    if args[i] is Missing {
      continue
    }
    let read = (s : String, r : @core.Range) => {
      let r = clip(ctx, s, r)
      for row = r.start.row; row <= r.end.row; row = row + 1 {
        if skip_rows.length() > 0 &&
          skip_rows.contains((ctx.env.row_visibility)(s, row)) {
          continue
        }
        for col = r.start.col; col <= r.end.col; col = col + 1 {
          let at : @core.CellRef = { row, col, }
          if skip_nested && is_nested_aggregate((ctx.env.cell_formula)(s, at)) {
            continue
          }
          vals.push(cell_value(ctx, s, at))
        }
      }
    }
    match eval(args[i], ctx) {
      Ref(s, r) => read(s, r)
      Refs(s, rs) => rs.each(r => read(s, r))
      // SUBTOTAL と AGGREGATE は 3D 参照の文書の関数の表に無い
      Ref3d(_, _) as v => raise Fail(v.unvalued_error())
      Arr(rows) =>
        for row in rows {
          vals.append(row)
        }
      Scalar(x) => vals.push(x)
      Lambda(_) as v => raise Fail(v.unvalued_error())
    }
  }
  vals
}

///|
/// 式が SUBTOTAL か AGGREGATE を呼ぶか。
/// 根拠: SUBTOTAL の文書「ref の中に別の小計（入れ子の小計）があれば、二重に数えないように無視する」。
/// FIXME: 式のどこかで呼べば除いている。式の一部で呼ぶだけのセル（=SUBTOTAL(9,A1:A3)*2 など）も除くかは、
/// 実機で確かめていない。
/// FIXME: 関数の名前の集合を、仕様（FnSpec）の外に文字列で書いている。式の木（Expr の Call）が関数の名前を文字列で持つ間は残る
fn is_nested_aggregate(e : Expr?) -> Bool {
  guard e is Some(e) else { return false }
  let mut found = false
  e.each_node(n => if n is Call("SUBTOTAL" | "AGGREGATE", _) { found = true })
  found
}

///|
/// 番号の集計を値の並びにかける。数値だけを使い、文字列、論理値、空は飛ばす。COUNTA は空でない値を数える。
/// skip_errors でなければ、エラー値は COUNT と COUNTA を除いて結果のエラーになる。
fn aggregate_values(
  code : Int32,
  vals : Array[@core.Value],
  skip_errors : Bool,
  k : Double?,
) -> Double raise Fail {
  if code == 3 {
    let mut n = 0
    for v in vals {
      match v {
        Empty => ()
        Error(_) if skip_errors => ()
        _ => n += 1
      }
    }
    return n.to_double()
  }
  let xs = []
  for v in vals {
    match v {
      Number(x) => xs.push(x)
      Error(e) if !skip_errors && code != 2 => raise Fail(e)
      _ => ()
    }
  }
  match code {
    1 => {
      if xs.length() == 0 {
        raise Fail(Div0)
      }
      mean(xs)
    }
    2 => xs.length().to_double()
    4 | 5 => {
      if xs.length() == 0 {
        return 0.0
      }
      let mut acc = xs[0]
      for x in xs {
        acc = if code == 4 {
          @cmp.maximum(acc, x)
        } else {
          @cmp.minimum(acc, x)
        }
      }
      acc
    }
    6 => {
      if xs.length() == 0 {
        return 0.0
      }
      let mut p = 1.0
      for x in xs {
        p *= x
      }
      p
    }
    7 => variance(xs, sample=true).sqrt()
    8 => variance(xs, sample=false).sqrt()
    9 => sum_of(xs)
    10 => variance(xs, sample=true)
    11 => variance(xs, sample=false)
    12 => {
      if xs.length() == 0 {
        raise Fail(Num)
      }
      xs.sort()
      let n = xs.length()
      if n % 2 == 1 {
        xs[n / 2]
      } else {
        (xs[n / 2 - 1] + xs[n / 2]) / 2.0
      }
    }
    13 => {
      guard modes_of(xs).get(0) is Some(m) else { raise Fail(NA) }
      m
    }
    _ => {
      let k = k.unwrap_or(0.0)
      xs.sort()
      match code {
        14 | 15 => {
          let k = k.ceil()
          if k < 1.0 || k > xs.length().to_double() {
            raise Fail(Num)
          }
          let k = k.to_int()
          if code == 14 {
            xs[xs.length() - k]
          } else {
            xs[k - 1]
          }
        }
        16 => percentile_inc(xs, k)
        17 => {
          let q = k.floor()
          if q < 0.0 || q > 4.0 {
            raise Fail(Num)
          }
          percentile_inc(xs, q / 4.0)
        }
        18 => percentile_exc(xs, k)
        _ => {
          let q = k.floor()
          if q <= 0.0 || q >= 4.0 {
            raise Fail(Num)
          }
          percentile_exc(xs, q / 4.0)
        }
      }
    }
  }
}

///|
/// 集計の関数のまとめる値の引数 1 つの形。
#derive(Eq, Debug)
pub(all) enum AggregatedArg {
  /// 書かれた参照（`A1:A9`、`Sheet2!B1`）
  Range(RefUse)
  /// 参照にならない式（数、計算、値を返す関数）
  Value
  /// 評価するまで指す範囲が決まらない参照（定義された名前、範囲の和 `(A1:A3,C1)`、構造化参照、OFFSET などの参照を
  /// 返す関数）。どこを含むか分からないので、範囲の隣を入れ忘れたとは言えない
  Unresolved
}

///|
fn aggregated_arg(a : Expr) -> AggregatedArg {
  if static_ref(a) is Some(u) {
    return Range(u)
  }
  match a {
    Paren(x) => aggregated_arg(x)
    Name(_)
    | SheetName(_, _)
    | Union(_)
    | Structured(_)
    | Ref3d(_, _)
    | External(_, _)
    | Binary(Range | Intersect, _, _) => Unresolved
    _ if a.may_return_reference() => Unresolved
    _ => Value
  }
}

///|
/// 式の中の集計の関数（aggregates_from のある関数）の呼び出しごとに、まとめる値の引数の形を前から並べる。
/// xcel check の omits-adjacent が、範囲の隣を入れ忘れた集計を探すのに使う。
pub fn Expr::aggregated_args(self : Expr) -> Array[Array[AggregatedArg]] {
  let out : Array[Array[AggregatedArg]] = []
  self.each_node(e => {
    guard e is Call(name, args) && aggregates_from(name) is Some(k) else {
      return
    }
    let data = if k <= args.length() { args[k:].to_owned() } else { [] }
    out.push(data.map(aggregated_arg))
  })
  out
}
