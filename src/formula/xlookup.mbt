///|
/// XLOOKUP と XMATCH の match_mode と search_mode。省くと 0（完全一致）と 1（先頭から）。
/// 根拠: XLOOKUP の文書の match_mode（0、-1、1、2）と search_mode（1、-1、2、-2）の表
/// （https://support.microsoft.com/en-us/office/xlookup-function-b7fd680e-6d10-43e6-84f9-88eae8bf5929）。
/// FIXME: 表に無い値を #VALUE! にしている。文書に無く、実機で確かめていない。
fn xmatch_modes(
  args : Array[Expr],
  at : Int32,
  ctx : Ctx,
) -> (Int32, Int32) raise Fail {
  let mm = to_int(opt_num(args, at, 0.0, ctx))
  let sm = to_int(opt_num(args, at + 1, 1.0, ctx))
  if !(mm is (-1 | 0 | 1 | 2)) || !(sm is (-2 | -1 | 1 | 2)) {
    raise Fail(Value)
  }
  (mm, sm)
}

///|
/// 並びの中で lookup の位置（0 から）を探す。match_mode は 0 が完全一致、-1 が一致か次に小さい値、
/// 1 が一致か次に大きい値、2 がワイルドカードの一致。文字列は大文字小文字を区別しない。
/// 型の違う値、空、エラーには当たらない。search_mode が -1 なら末尾から探す。
/// FIXME: search_mode の 2 と -2（二分探索）も先頭からの線形の探索にしている。整列した並びでは同じ値を返すが、
/// 同じ値が並ぶときにどれを返すかと、整列していない並びの結果は Excel と違うことがある。
fn xmatch_index(
  lookup : @core.Value,
  items : Array[@core.Value],
  match_mode : Int32,
  search_mode : Int32,
) -> Int32? {
  let n = items.length()
  let mut best : Int32? = None
  for k in 0..<n {
    let i = if search_mode == -1 { n - 1 - k } else { k }
    let v = items[i]
    if v is (Empty | Error(_)) || type_rank(v) != type_rank(lookup) {
      continue
    }
    let exact = match (match_mode, lookup, v) {
      (2, Text(p), Text(t)) => wildcard_match(p, t)
      _ => compare(lookup, v) == 0
    }
    if exact {
      return Some(i)
    }
    let c = compare(v, lookup)
    let closer = match best {
      None => true
      Some(b) => compare(v, items[b]) * match_mode < 0
    }
    if ((match_mode == -1 && c < 0) || (match_mode == 1 && c > 0)) && closer {
      best = Some(i)
    }
  }
  best
}

///|
/// 1 行か 1 列の探す並び。縦（1 列）なら true。2 次元なら #VALUE!。
fn lookup_vector(
  g : Array[Array[@core.Value]],
) -> (Array[@core.Value], Bool) raise Fail {
  if g[0].length() == 1 {
    (g.map(row => row[0]), true)
  } else if g.length() == 1 {
    (g[0], false)
  } else {
    raise Fail(Value)
  }
}

///|
/// XLOOKUP(lookup_value, lookup_array, return_array, [if_not_found], [match_mode], [search_mode])。
/// 探す並びが縦なら return_array の i 行目を、横なら i 列目を返す。return_array が参照なら参照を返す。
/// 根拠: XLOOKUP の文書「return_array が lookup_array と大きさが合わなければ #VALUE!。
/// 見つからず if_not_found が無ければ #N/A」。
fn fn_xlookup(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 3, 6)
  let lookup = value_arg(args, 0, ctx)
  let (items, vertical) = lookup_vector(grid_arg(args, 1, ctx))
  let ret = eval(args[2], ctx)
  let rg = grid(ret, ctx)
  let len = if vertical { rg.length() } else { rg[0].length() }
  if len != items.length() {
    raise Fail(Value)
  }
  let (mm, sm) = xmatch_modes(args, 4, ctx)
  let i = match xmatch_index(lookup, items, mm, sm) {
    Some(i) => i
    None =>
      return if absent(args, 3) { raise Fail(NA) } else { eval(args[3], ctx) }
  }
  let (h, w) = (rg.length(), rg[0].length())
  let (r0, c0, r1, c1) = if vertical {
    (i, 0, i, w - 1)
  } else {
    (0, i, h - 1, i)
  }
  match ret {
    Ref(s, r) =>
      Ref(s, {
        start: offset_ref(r.start, r0, c0),
        end: offset_ref(r.start, r1, c1),
      })
    _ => {
      let out = []
      for a = r0; a <= r1; a = a + 1 {
        out.push(rg[a][c0:c1 + 1].to_owned())
      }
      if out.length() == 1 && out[0].length() == 1 {
        Scalar(out[0][0])
      } else {
        Arr(out)
      }
    }
  }
}

///|
/// XMATCH(lookup_value, lookup_array, [match_mode], [search_mode])。位置は 1 から数える。
/// 根拠: XMATCH の文書（https://support.microsoft.com/en-us/office/xmatch-function-d966da31-7a6b-4a13-a1c6-5a33ed6a0312）。
fn fn_xmatch(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 4)
  let lookup = value_arg(args, 0, ctx)
  let (items, _) = lookup_vector(grid_arg(args, 1, ctx))
  let (mm, sm) = xmatch_modes(args, 2, ctx)
  match xmatch_index(lookup, items, mm, sm) {
    Some(i) => num((i + 1).to_double())
    None => raise Fail(NA)
  }
}
