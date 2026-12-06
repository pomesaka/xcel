///|
/// 配列の形を変える関数（VSTACK、HSTACK、TAKE、DROP、CHOOSECOLS、CHOOSEROWS、TOCOL、TOROW、WRAPROWS、
/// WRAPCOLS、EXPAND）。引数は配列数式と同じに評価し（array_arg）、結果は array_result で返す。
/// 範囲の空のセルは空のまま返し、こぼすときに 0 になる（`=A1:A3` をこぼすのと同じ）。
/// 列の向きの関数は、行の向きの関数を転置して作る。
/// FIXME: 結果がシートより大きいときの #NUM! は、EXPAND の行と列の数のほかは見ていない。

///|
/// 埋める値の引数。省けば #N/A。エラー値もそのまま埋める。
fn pad_arg(args : Array[Expr], i : Int32, ctx : Ctx) -> @core.Value raise Fail {
  if absent(args, i) {
    Error(NA)
  } else {
    arg_value(args[i], ctx)
  }
}

///|
/// 省ける数の引数。小数部は 0 の向きに切り捨てる。
fn opt_count(args : Array[Expr], i : Int32, ctx : Ctx) -> Int32? raise Fail {
  if absent(args, i) {
    None
  } else {
    Some(int_trunc(num_arg(args, i, ctx)))
  }
}

///|
/// 行の並びを縦に積む。幅の足りない行は pad で埋める。
fn stack_rows(
  parts : Array[Array[Array[@core.Value]]],
  pad : @core.Value,
) -> Array[Array[@core.Value]] {
  let w = parts.fold(init=0, (m, p) => @cmp.maximum(m, p[0].length()))
  let out = []
  for p in parts {
    for row in p {
      out.push(
        Array::makei(w, j => if j < row.length() { row[j] } else { pad }),
      )
    }
  }
  out
}

///|
/// VSTACK(array1, [array2], ...) と HSTACK。VSTACK は縦に、HSTACK は横に並べ、足りない所は #N/A。
/// 根拠: VSTACK の文書（https://support.microsoft.com/en-us/excel/functions/vstack-function）、
/// HSTACK の文書（https://support.microsoft.com/en-us/excel/functions/hstack-function）。
fn fn_stack(vertical : Bool, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  if args.length() < 1 {
    raise Fail(Value)
  }
  // 3D 参照は、シートの並びの順に、シートごとの範囲を 1 つの部分として積む
  // （FIXME: 3D 参照の文書は VSTACK と HSTACK が受けるとだけ書き、積む順は書いていない）
  let actx = array_ctx(ctx)
  let parts = []
  for a in args {
    match eval(a, actx) {
      Ref3d(sheets, r) => sheets.each(s => parts.push(materialize(actx, s, r)))
      v => parts.push(grid(v, actx))
    }
  }
  if vertical {
    array_result(stack_rows(parts, Error(NA)))
  } else {
    array_result(transpose(stack_rows(parts.map(transpose), Error(NA))))
  }
}

///|
/// 並びの先頭か末尾から n 個の位置（0 から）。負の n は末尾から。|n| が長さを超えれば全部。
fn take_span(len : Int32, n : Int32) -> (Int32, Int32) {
  let k = @cmp.minimum(n.abs(), len)
  if n >= 0 {
    (0, k)
  } else {
    (len - k, len)
  }
}

///|
/// TAKE(array, rows, [columns]) と DROP。rows か columns を省くと、その向きは全部を残す（DROP は何も除かない）。
/// 負の数は末尾から数える。TAKE の 0 は #CALC!、DROP の 0 はその向きで何も除かない。何も残らなければ #CALC!。
/// 根拠: TAKE の文書「rows か columns が 0 なら #CALC!」
/// （https://support.microsoft.com/en-us/excel/functions/take-function）、
/// DROP の文書（https://support.microsoft.com/en-us/excel/functions/drop-function）。DROP の文書にも同じ文があるが、
/// Excel が保存した値では、DROP の rows が 0 か空のセルなら元の配列で、全部を除けば #CALC!（リッチな値の errorType 13）だった
fn fn_take_drop(take : Bool, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 3)
  let g = array_arg(args, 0, ctx)
  let rows = opt_count(args, 1, ctx)
  let cols = opt_count(args, 2, ctx)
  if take && (rows is Some(0) || cols is Some(0)) {
    raise Fail(Calc)
  }
  let pick = (len : Int32, n : Int32?) => {
    match n {
      None => (0, len)
      Some(n) => {
        let (a, b) = take_span(len, n)
        if take {
          (a, b)
        } else if n >= 0 {
          (b, len)
        } else {
          (0, a)
        }
      }
    }
  }
  let (r0, r1) = pick(g.length(), rows)
  let (c0, c1) = pick(g[0].length(), cols)
  array_result(
    Array::makei(r1 - r0, i => Array::makei(c1 - c0, j => g[r0 + i][c0 + j])),
  )
}

///|
/// CHOOSEROWS(array, row_num1, [row_num2], ...) と CHOOSECOLS。番号は配列でも渡せ、負の数は末尾から。
/// 0 か、行（列）の数を超える番号は #VALUE!。
/// 根拠: CHOOSEROWS の文書（https://support.microsoft.com/en-us/excel/functions/chooserows-function）、
/// CHOOSECOLS の文書（https://support.microsoft.com/en-us/excel/functions/choosecols-function）。
fn fn_choose_lines(
  by_row : Bool,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  if args.length() < 2 {
    raise Fail(Value)
  }
  let g = array_arg(args, 0, ctx)
  let lines = if by_row { g } else { transpose(g) }
  let out = []
  for i = 1; i < args.length(); i = i + 1 {
    for row in array_arg(args, i, ctx) {
      for v in row {
        let k = int_trunc(to_number(need(v), ctx))
        if k == 0 || k.abs() > lines.length() {
          raise Fail(Value)
        }
        out.push(lines[if k > 0 { k - 1 } else { lines.length() + k }])
      }
    }
  }
  array_result(if by_row { out } else { transpose(out) })
}

///|
/// TOCOL(array, [ignore], [scan_by_column]) と TOROW。ignore は 0（全部残す）、1（空を除く）、2（エラーを除く）、
/// 3（両方を除く）。scan_by_column が TRUE なら列の順に読む。何も残らなければ #CALC!。
/// 根拠: TOCOL の文書（https://support.microsoft.com/en-us/excel/functions/tocol-function）、
/// TOROW の文書（https://support.microsoft.com/en-us/excel/functions/torow-function）。
/// FIXME: ignore が 0 から 3 の外のときの #VALUE! は、実機で確かめていない。
fn fn_to_line(to_col : Bool, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 3)
  let g = array_arg(args, 0, ctx)
  let ignore = int_trunc(opt_num(args, 1, 0.0, ctx))
  if ignore < 0 || ignore > 3 {
    raise Fail(Value)
  }
  let by_col = !absent(args, 2) && bool_arg(args, 2, ctx)
  let items : Array[@core.Value] = []
  let lines = if by_col { transpose(g) } else { g }
  for row in lines {
    for v in row {
      match v {
        Empty if ignore % 2 == 1 => ()
        Error(_) if ignore >= 2 => ()
        _ => items.push(v)
      }
    }
  }
  if items.is_empty() {
    raise Fail(Calc)
  }
  array_result(if to_col { items.map(v => [v]) } else { [items] })
}

///|
/// WRAPROWS(vector, wrap_count, [pad_with]) と WRAPCOLS。1 行か 1 列の vector を、wrap_count 個ずつの行（列）に
/// 折り返す。最後の行（列）の足りない所は pad_with（省けば #N/A）。
/// 根拠: WRAPROWS の文書「vector が 1 行か 1 列でなければ #VALUE!。wrap_count が 1 未満なら #NUM!」
/// （https://support.microsoft.com/en-us/excel/functions/wraprows-function）、
/// WRAPCOLS の文書（https://support.microsoft.com/en-us/excel/functions/wrapcols-function）。
/// FIXME: wrap_count が要素の数より大きいときは、文書の「行は wrap_count 個で、足りなければ埋める」に従い
/// 1 行を wrap_count 個まで埋める。同じ文書の「1 行のまま返す」とどちらか、実機で確かめていない。
fn fn_wrap(rows : Bool, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 3)
  let g = array_arg(args, 0, ctx)
  let items = if g.length() == 1 {
    g[0]
  } else if g[0].length() == 1 {
    g.map(r => r[0])
  } else {
    raise Fail(Value)
  }
  let w = int_trunc(num_arg(args, 1, ctx))
  if w < 1 {
    raise Fail(Num)
  }
  let pad = pad_arg(args, 2, ctx)
  let h = (items.length() + w - 1) / w
  let out = Array::makei(h, i => {
    Array::makei(w, j => {
      let k = i * w + j
      if k < items.length() {
        items[k]
      } else {
        pad
      }
    })
  })
  array_result(if rows { out } else { transpose(out) })
}

///|
/// EXPAND(array, rows, [columns], [pad_with])。array を rows 行、columns 列に広げ、広げた所を pad_with
/// （省けば #N/A）で埋める。rows か columns を省くと元の大きさ。元より小さければ #VALUE!、シートより大きければ #NUM!。
/// 根拠: EXPAND の文書（https://support.microsoft.com/en-us/excel/functions/expand-function）。
fn fn_expand(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 4)
  let g = array_arg(args, 0, ctx)
  let h = opt_count(args, 1, ctx).unwrap_or(g.length())
  let w = opt_count(args, 2, ctx).unwrap_or(g[0].length())
  if h < g.length() || w < g[0].length() {
    raise Fail(Value)
  }
  if h > @core.MAX_ROWS || w > @core.MAX_COLS {
    raise Fail(Num)
  }
  let pad = pad_arg(args, 3, ctx)
  array_result(
    Array::makei(h, i => {
      Array::makei(w, j => {
        if i < g.length() && j < g[0].length() {
          g[i][j]
        } else {
          pad
        }
      })
    }),
  )
}
