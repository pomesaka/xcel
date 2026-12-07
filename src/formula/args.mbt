///|
/// 関数の引数を読む道具。どれも、引数のエラー値を Fail にして投げる。

///|
fn check_argc(args : Array[Expr], min : Int32, max : Int32) -> Unit raise Fail {
  if args.length() < min || args.length() > max {
    raise Fail(Value)
  }
}

///|
/// i 番目の引数が無いか省略されているか。
fn absent(args : Array[Expr], i : Int32) -> Bool {
  i >= args.length() || args[i] is Missing
}

///|
fn need(v : @core.Value) -> @core.Value raise Fail {
  match v {
    Error(e) => raise Fail(e)
    _ => v
  }
}

///|
fn value_arg(
  args : Array[Expr],
  i : Int32,
  ctx : Ctx,
) -> @core.Value raise Fail {
  need(scalar(eval(args[i], ctx), ctx, arg=args[i]))
}

///|
fn num_arg(args : Array[Expr], i : Int32, ctx : Ctx) -> Double raise Fail {
  to_number(value_arg(args, i, ctx), ctx)
}

///|
fn opt_num(
  args : Array[Expr],
  i : Int32,
  default : Double,
  ctx : Ctx,
) -> Double raise Fail {
  if absent(args, i) {
    default
  } else {
    num_arg(args, i, ctx)
  }
}

///|
/// 整数の引数。Excel と同じく小数部を切り捨てる。
fn int_arg(args : Array[Expr], i : Int32, ctx : Ctx) -> Int32 raise Fail {
  to_int(num_arg(args, i, ctx))
}

///|
fn to_int(x : Double) -> Int32 raise Fail {
  let t = x.floor()
  if t > 2147483647.0 || t < -2147483648.0 {
    raise Fail(Num)
  }
  t.to_int()
}

///|
fn text_arg(args : Array[Expr], i : Int32, ctx : Ctx) -> String raise Fail {
  to_text(value_arg(args, i, ctx))
}

///|
fn bool_arg(args : Array[Expr], i : Int32, ctx : Ctx) -> Bool raise Fail {
  to_bool(value_arg(args, i, ctx))
}

///|
/// 参照でなければならない引数。
fn ref_arg(
  args : Array[Expr],
  i : Int32,
  ctx : Ctx,
) -> (String, @core.Range) raise Fail {
  match eval(args[i], ctx) {
    Ref(s, r) => (s, r)
    Scalar(Error(e)) => raise Fail(e)
    _ => raise Fail(Value)
  }
}

///|
/// 値の 2 次元の並びとして読む引数（参照、配列、単一の値）。参照はシートの大きさで切る。
fn grid_arg(
  args : Array[Expr],
  i : Int32,
  ctx : Ctx,
) -> Array[Array[@core.Value]] raise Fail {
  grid(eval(args[i], ctx), ctx)
}

///|
fn grid(v : Val, ctx : Ctx) -> Array[Array[@core.Value]] raise Fail {
  match v {
    Ref(s, r) => materialize(ctx, s, r)
    Arr(rows) => rows
    Scalar(Error(e)) => raise Fail(e)
    Scalar(x) => [[x]]
    // FIXME: 範囲を 1 つの並びとして読む関数（LARGE、SMALL、RANK など）が範囲の和を受けるかは確かめていない
    Lambda(_) | Refs(_, _) | Ref3d(_, _) => raise Fail(v.unvalued_error())
  }
}

///|
/// 集計の関数の引数を 1 つずつ渡す。from_ref は、値が参照か配列の中から来たか
/// （そうなら文字列と論理値を無視する関数がある）。省略した引数は飛ばす。
fn each_item(
  args : Array[Expr],
  from : Int32,
  ctx : Ctx,
  f : (@core.Value, Bool) -> Unit raise Fail,
) -> Unit raise Fail {
  for i = from; i < args.length(); i = i + 1 {
    if args[i] is Missing {
      continue
    }
    let read = (s : String, r : @core.Range) => {
      let r = clip(ctx, s, r)
      for row = r.start.row; row <= r.end.row; row = row + 1 {
        for col = r.start.col; col <= r.end.col; col = col + 1 {
          f(cell_value(ctx, s, { row, col, }), true)
        }
      }
    }
    match eval(args[i], ctx) {
      Ref(s, r) => read(s, r)
      // 和は書いた順に範囲を読む。範囲が重なれば、重なったセルを 2 度数える（Excel の SUM((A1:A2,A2)) と同じつもり。
      // FIXME: 重なりを 2 度数えるかを文書で確かめていない）
      Refs(s, rs) => rs.each(r => read(s, r))
      // 3D 参照は、受ける関数（FnSpec の accepts_3d）のときだけ、シートの並びの順に読む
      Ref3d(sheets, r) if ctx.accepts_3d() => sheets.each(s => read(s, r))
      Ref3d(_, _) as v => raise Fail(v.unvalued_error())
      Arr(rows) =>
        for row in rows {
          for x in row {
            f(x, true)
          }
        }
      Scalar(x) => f(x, false)
      Lambda(_) as v => raise Fail(v.unvalued_error())
    }
  }
}

///|
/// 集計の関数が数える数値。参照と配列の中は数値だけ（エラーは伝える）、直接の引数は変換する。
/// 根拠: MIN の文書「直接書いた論理値と数値を表す文字列は計算に入れ、配列と参照の中の
/// 空のセル、論理値、文字列は無視する」（https://support.microsoft.com/en-us/office/min-function-61635d12-920f-4ce2-a70f-96f202dcc152）。
fn each_number(
  args : Array[Expr],
  ctx : Ctx,
  f : (Double) -> Unit,
) -> Unit raise Fail {
  each_item(args, 0, ctx, (v, from_ref) => {
    match v {
      Number(n) => f(n)
      Error(e) => raise Fail(e)
      _ if from_ref => ()
      Empty => ()
      _ => f(to_number(v, ctx))
    }
  })
}
