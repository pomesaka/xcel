///|
/// CHOOSE(index_num, value1, ...)。index_num の小数部は切り捨てる。選んだ引数だけを評価し、参照なら参照を返す。
/// 根拠: CHOOSE の文書「index_num が 1 未満か、値の数より大きければ #VALUE!。小数は切り捨てる」
/// （https://support.microsoft.com/en-us/office/choose-function-fc5c184f-cb62-4ec7-a46e-38653b98f5bc）。
fn fn_choose(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 255)
  let k = num_arg(args, 0, ctx).floor()
  if k < 1.0 || k >= args.length().to_double() {
    raise Fail(Value)
  }
  eval(args[k.to_int()], ctx)
}

///|
/// LOOKUP の、ベクトル形式（lookup_vector と result_vector）と配列形式（引数が 2 つ）。
/// 配列形式は、列が行より多ければ 1 行目を探して最後の行を、そうでなければ（正方形を含む）1 列目を探して最後の列を返す。
/// 探し方は近似一致（lookup_value 以下の最大の値）で、並びが昇順の前提。
/// 根拠: LOOKUP の文書（https://support.microsoft.com/en-us/office/lookup-function-446d94af-663b-451d-8251-369d5e3864cb）。
/// FIXME: result_vector が lookup_vector より短く、見つけた位置が result_vector の外のときの #N/A は、
/// 文書に無く、実機で確かめていない。
fn fn_lookup(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 3)
  let lookup = value_arg(args, 0, ctx)
  let g = grid_arg(args, 1, ctx)
  let (keys, results) = if absent(args, 2) {
    let h = g.length()
    let w = g[0].length()
    if w > h {
      (g[0], g[h - 1])
    } else {
      (g.map(row => row[0]), g.map(row => row[w - 1]))
    }
  } else {
    // 検索の範囲が 2 次元なら、配列の形と同じに、列より行が多くない範囲は 1 列目、ほかは 1 行目を探す。
    // 根拠: Excel が保存した値。pycel の tests/fixtures/lookup.xlsx で LOOKUP(2, B5:C9, D5:D9) は B5:B9 で 2 を探し、
    // D5:D9 の同じ位置を返した（2026-12-06 に確かめた）。
    // FIXME: 列が行より多い 2 次元の範囲で 1 行目を探すかは確かめていない
    let keys = match vector_of(g) {
      Some((keys, _)) => keys
      None => {
        let h = g.length()
        let w = g[0].length()
        if w > h {
          g[0]
        } else {
          g.map(row => row[0])
        }
      }
    }
    guard vector_of(grid_arg(args, 2, ctx)) is Some((results, _)) else {
      raise Fail(NA)
    }
    (keys, results)
  }
  match lookup_index(lookup, keys, 1) {
    Some(i) if i < results.length() => Scalar(results[i])
    _ => raise Fail(NA)
  }
}

///|
/// INDIRECT(ref_text, [a1])。文字列を A1 形式の参照（シート名、範囲、定義された名前を含む）として読み、その参照を返す。
/// 根拠: INDIRECT の文書「ref_text が正しい参照でなければ #REF!」
/// （https://support.microsoft.com/en-us/office/indirect-function-474b3a3a-65ca-4553-b0aa-d8f9a6f2ae64）。
/// 読む先が式から分からないので、揮発性の関数として毎回計算する（refs.mbt の volatile_functions）。
/// FIXME: a1 が FALSE（R1C1 形式）と、外部のブックへの参照は #REF! にしている。
fn fn_indirect(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 2)
  let text = text_arg(args, 0, ctx)
  if !absent(args, 1) && !bool_arg(args, 1, ctx) {
    raise Fail(Ref)
  }
  let e = parse(text) catch { _ => raise Fail(Ref) }
  let is_ref = match e {
    Cell(_, _) | Area(_, _) | Name(_) => true
    Binary(Range, Cell(_, _), Cell(_, _)) => true
    _ => false
  }
  if !is_ref {
    raise Fail(Ref)
  }
  // 文字から作った参照は、式の位置でずらさない
  match eval(e, { ..ctx, drow: 0, dcol: 0, }) {
    Ref(_, _) as r => r
    Scalar(Error(err)) => raise Fail(if err is Name { Ref } else { err })
    _ => raise Fail(Ref)
  }
}
