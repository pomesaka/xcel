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
  // ワイルドカードは二分探索と組めない（formulas のテストのブックを Excel で保存した値で #VALUE!）。
  if mm == 2 && (sm == 2 || sm == -2) {
    raise Fail(Value)
  }
  (mm, sm)
}

///|
/// 並びの中で lookup の位置（0 から）を探す。match_mode は 0 が完全一致、-1 が一致か次に小さい値、
/// 1 が一致か次に大きい値、2 がワイルドカードの一致。文字列は大文字小文字を区別しない。
/// 空とエラーには当たらない。完全一致とワイルドカードは型の同じ値にだけ当たり、次に小さい値と次に大きい値は、
/// 型の違う値も並べ替えの順（数、文字、FALSE、TRUE。空の lookup はどれより大きい）で比べる。
/// 根拠: 並べ替えの文書の既定の順（数、文字、論理値、エラー、空は最後）と、formulas（Python）のテストのブックを
/// Excel で保存した値（XMATCH(文字,{FALSE,2.1,TRUE,4.1},-1) は 4、XMATCH(空,…,-1) は 3）。
/// search_mode が -1 なら末尾から探す。
/// search_mode の 2 と -2 は二分探索（binary_index）。
fn xmatch_index(
  lookup : @core.Value,
  items : Array[@core.Value],
  match_mode : Int32,
  search_mode : Int32,
) -> Int32? {
  if search_mode == 2 || search_mode == -2 {
    return binary_index(lookup, items, match_mode, search_mode == -2)
  }
  let n = items.length()
  let mut best : Int32? = None
  for k in 0..<n {
    let i = if search_mode == -1 { n - 1 - k } else { k }
    let v = items[i]
    if v is (Empty | Error(_)) {
      continue
    }
    let exact = type_rank(v) == type_rank(lookup) &&
      (match (match_mode, lookup, v) {
        (2, Text(p), Text(t)) => wildcard_match(p, t)
        _ => compare(lookup, v) == 0
      })
    if exact {
      return Some(i)
    }
    let c = if lookup is Empty { -1 } else { compare(v, lookup) }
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
/// 評価の結果の形（行と列の数）。参照はシートの大きさで切らない形にする。
/// 列全体の参照を、シートごとに違う大きさで切ってから比べると、Excel では合う形が合わなくなるため。
fn val_shape(v : Val) -> (Int32, Int32) {
  match v {
    Ref(_, r) => range_shape(r)
    Arr(rows) => (rows.length(), rows[0].length())
    // 範囲の和は形を持たない。1×1 とし、値を読む所（grid）が #VALUE! にする
    Scalar(_) | Lambda(_) | Refs(_, _) | Ref3d(_, _) => (1, 1)
  }
}

///|
/// 探す並びの引数。表（参照はシートの大きさで切る）、向き（縦なら true）、切る前の長さ。2 次元なら #VALUE!。
fn lookup_arg(
  args : Array[Expr],
  i : Int32,
  ctx : Ctx,
) -> (Table, Bool, Int32) raise Fail {
  let v = eval(args[i], ctx)
  let table = table_of(v, ctx)
  guard table.orientation() is Some(vertical) else { raise Fail(Value) }
  let (h, w) = val_shape(v)
  (table, vertical, if vertical { h } else { w })
}

///|
/// 探す並びで lookup の位置を探す。先頭からの完全一致は索引で引けるので Table::indexed_exact を通す
/// （match_mode 0 はワイルドカードを効かせない）。ほかは並びにして xmatch_index でなめる。
fn xmatch_table(
  lookup : @core.Value,
  table : Table,
  vertical : Bool,
  match_mode : Int32,
  search_mode : Int32,
) -> Int32? {
  if match_mode == 0 &&
    search_mode == 1 &&
    table.indexed_exact(vertical, lookup, wildcards=false) is Some(found) {
    return found
  }
  let items = if vertical { table.column(0) } else { table.row(0) }
  xmatch_index(lookup, items, match_mode, search_mode)
}

///|
/// XLOOKUP(lookup_value, lookup_array, return_array, [if_not_found], [match_mode], [search_mode])。
/// 探す並びが縦なら return_array の i 行目を、横なら i 列目を返す。return_array が参照なら参照を返す。
/// 根拠: XLOOKUP の文書「見つからず if_not_found が無ければ #N/A」。
/// FIXME: return_array の大きさが lookup_array と合わないときの #VALUE! は、文書に無く、実機で確かめていない。
fn fn_xlookup(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 3, 6)
  let lookup = value_arg(args, 0, ctx)
  let (table, vertical, len) = lookup_arg(args, 1, ctx)
  let ret = match eval(args[2], ctx) {
    Scalar(Error(e)) => raise Fail(e)
    v => v
  }
  let (h, w) = val_shape(ret)
  if (if vertical { h } else { w }) != len {
    raise Fail(Value)
  }
  let (mm, sm) = xmatch_modes(args, 4, ctx)
  match xmatch_table(lookup, table, vertical, mm, sm) {
    Some(i) =>
      if vertical {
        sub_val(ret, i, i, 0, w - 1)
      } else {
        sub_val(ret, 0, h - 1, i, i)
      }
    None => if absent(args, 3) { raise Fail(NA) } else { eval(args[3], ctx) }
  }
}

///|
/// XMATCH(lookup_value, lookup_array, [match_mode], [search_mode])。位置は 1 から数える。
/// 根拠: XMATCH の文書（https://support.microsoft.com/en-us/office/xmatch-function-d966da31-7a6b-4a13-a1c6-5a33ed6a0312）。
/// FIXME: 見つからないときの #N/A は、文書に無く、実機で確かめていない。
fn fn_xmatch(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 4)
  let lookup = value_arg(args, 0, ctx)
  let (table, vertical, _) = lookup_arg(args, 1, ctx)
  let (mm, sm) = xmatch_modes(args, 2, ctx)
  match xmatch_table(lookup, table, vertical, mm, sm) {
    Some(i) => num((i + 1).to_double())
    None => raise Fail(NA)
  }
}

///|
/// 二分探索。並びが lookup の型を含めて昇順（desc なら降順）に並ぶとみなし、真ん中（(lo + hi) / 2）と比べて
/// 範囲を半分にする。完全一致が見つかればその位置、ほかは match_mode -1 なら最後に lookup より小さかった位置、
/// 1 なら最後に大きかった位置。
/// FIXME: Excel の二分探索の進め方は文書に無い。真ん中の取り方と、同じ値が並ぶときにどれを返すかは、formulas の
/// テストのブックを Excel で保存した値に合うかで選んだ。整列していない並びの結果は Excel と違うことがある
fn binary_index(
  lookup : @core.Value,
  items : Array[@core.Value],
  match_mode : Int32,
  desc : Bool,
) -> Int32? {
  let mut lo = 0
  let mut hi = items.length() - 1
  let mut below : Int32? = None
  let mut above : Int32? = None
  while lo <= hi {
    let mid = (lo + hi) / 2
    let v = items[mid]
    let c0 = if v is Error(_) {
      1
    } else if lookup is Empty {
      if v is Empty {
        0
      } else {
        -1
      }
    } else if v is Empty {
      1
    } else {
      compare(v, lookup)
    }
    let c = if desc { -c0 } else { c0 }
    if c0 == 0 && type_rank(v) == type_rank(lookup) {
      return Some(mid)
    }
    if c < 0 {
      below = Some(mid)
      lo = mid + 1
    } else {
      above = Some(mid)
      hi = mid - 1
    }
  }
  match match_mode {
    -1 => if desc { above } else { below }
    1 => if desc { below } else { above }
    _ => None
  }
}
