///|
/// 区切りで文字を切る関数（TEXTSPLIT、TEXTBEFORE、TEXTAFTER）。
/// 配列の評価で text に範囲や配列を渡すと、要素ごとに計算する（持ち上げ、call_lifted）。
/// FIXME: TEXTSPLIT は要素ごとの結果が配列なので、持ち上げると要素ごとの左上の値だけになる。Excel の値は確かめていない。
/// FIXME: match_mode 1 の大文字小文字の区別のなさは to_lower で比べており、ASCII の外の文字で長さの変わる小文字は見ていない。

///|
/// 区切りの引数。1 つの文字か、文字の配列（どれかに当たれば区切り）。空の文字列も入る。
fn delimiters_arg(
  args : Array[Expr],
  i : Int32,
  ctx : Ctx,
) -> Array[String] raise Fail {
  let out = []
  for row in array_arg(args, i, ctx) {
    for v in row {
      out.push(to_text(v))
    }
  }
  out
}

///|
/// 区切りの見つかった所。at は文字の位置（0 から）、len は区切りの長さ。
priv struct Hit {
  at : Int32
  len : Int32
}

///|
/// text の中の区切りを前から順に、重ならないように探す。同じ位置に当たる区切りが 2 つ以上なら長いほう。
/// 空の区切りは探さない。fold は大文字小文字を区別しない。
fn find_hits(text : String, delims : Array[String], fold : Bool) -> Array[Hit] {
  let norm = (s : String) => if fold { s.to_lower() } else { s }
  let cs = norm(text).to_array()
  let ds = delims.filter(d => d != "").map(d => norm(d).to_array())
  let out = []
  let mut p = 0
  while p < cs.length() {
    let mut best = 0
    for d in ds {
      if d.length() > best &&
        p + d.length() <= cs.length() &&
        matches_at(cs, p, d) {
        best = d.length()
      }
    }
    if best > 0 {
      out.push({ at: p, len: best, })
      p += best
    } else {
      p += 1
    }
  }
  out
}

///|
/// cs の p 文字目から d が続くか。
fn matches_at(cs : Array[Char], p : Int32, d : Array[Char]) -> Bool {
  for i, c in d {
    if cs[p + i] != c {
      return false
    }
  }
  true
}

///|
/// 文字の位置 [a, b) を切り出す。
fn slice_chars(cs : Array[Char], a : Int32, b : Int32) -> String {
  String::from_array(cs[a:b])
}

///|
/// text を区切りで切る。ignore_empty なら空の切れ端を除く。
fn split_by(
  text : String,
  delims : Array[String],
  fold : Bool,
  ignore_empty : Bool,
) -> Array[String] {
  let cs = text.to_array()
  let out = []
  let mut from = 0
  for h in find_hits(text, delims, fold) {
    out.push(slice_chars(cs, from, h.at))
    from = h.at + h.len
  }
  out.push(slice_chars(cs, from, cs.length()))
  if ignore_empty {
    out.filter(s => s != "")
  } else {
    out
  }
}

///|
/// TEXTSPLIT(text, col_delimiter, [row_delimiter], [ignore_empty], [match_mode], [pad_with])。
/// 行の区切りで行に切り、それぞれを列の区切りで切る。短い行の残りは pad_with（省けば #N/A）。結果は文字のまま。
/// 根拠: TEXTSPLIT の文書（https://support.microsoft.com/en-US/excel/functions/textsplit-function）。
/// FIXME: 列と行の区切りがどちらも無いか空の文字列だけのときの #VALUE! と、ignore_empty で何も残らないときの
/// #CALC! は、文書に無く、実機で確かめていない。
fn fn_textsplit(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 6)
  let text = text_arg(args, 0, ctx)
  let cols = if absent(args, 1) { [] } else { delimiters_arg(args, 1, ctx) }
  let rows = if absent(args, 2) { [] } else { delimiters_arg(args, 2, ctx) }
  if (cols + rows).iter().all(d => d == "") {
    raise Fail(Value)
  }
  let ignore_empty = !absent(args, 3) && bool_arg(args, 3, ctx)
  let fold = match_mode_arg(args, 4, ctx)
  let pad = pad_arg(args, 5, ctx)
  let lines = split_by(text, rows, fold, ignore_empty).map(line => {
    split_by(line, cols, fold, ignore_empty).map(s => @core.Value::Text(s))
  })
  let lines = lines.filter(l => !l.is_empty())
  if lines.is_empty() {
    raise Fail(Calc)
  }
  array_result(stack_rows(lines.map(l => [l]), pad))
}

///|
/// match_mode。0（既定）は大文字小文字を区別し、1 は区別しない。ほかは #VALUE!。
fn match_mode_arg(args : Array[Expr], i : Int32, ctx : Ctx) -> Bool raise Fail {
  match int_trunc(opt_num(args, i, 0.0, ctx)) {
    0 => false
    1 => true
    _ => raise Fail(Value)
  }
}

///|
/// TEXTBEFORE(text, delimiter, [instance_num], [match_mode], [match_end], [if_not_found]) と TEXTAFTER。
/// instance_num 回目（負なら末尾から数えて）の区切りの前（後）の文字を返す。match_end が 1 なら、
/// 文字の終わり（末尾から数えるときは始まり）も区切りとみなす。
/// 根拠: TEXTBEFORE の文書「instance_num が 0 か text の長さより大きければ #VALUE!。区切りが見つからないか、
/// instance_num が区切りの数より大きければ #N/A。空の区切りは、instance_num が正なら空の文字を、負なら text の
/// 全体を返す」（https://support.microsoft.com/en-us/office/textbefore-function-d099c28a-dba8-448e-ac6c-f086d0fa1b29）、
/// TEXTAFTER の文書（https://support.microsoft.com/office/textafter-function-c8db2546-5b51-416a-9690-c7e6722e90b4）。
fn fn_text_around(
  before : Bool,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  check_argc(args, 2, 6)
  let text = text_arg(args, 0, ctx)
  let delims = delimiters_arg(args, 1, ctx)
  let n = int_trunc(opt_num(args, 2, 1.0, ctx))
  let fold = match_mode_arg(args, 3, ctx)
  let match_end = !absent(args, 4) && bool_arg(args, 4, ctx)
  let cs = text.to_array()
  // 文書「text が空なら空の文字を返す」
  if cs.is_empty() {
    return Scalar(Text(""))
  }
  if n == 0 || n.abs() > cs.length() {
    raise Fail(Value)
  }
  let not_found = () => {
    if absent(args, 5) {
      raise Fail(NA)
    }
    eval(args[5], ctx)
  }
  // 空の区切りは、探す向きの端ですぐに当たる
  let hit : Hit? = if delims.iter().any(d => d == "") {
    Some({ at: if n > 0 { 0 } else { cs.length() }, len: 0, })
  } else {
    let hits = find_hits(text, delims, fold)
    if match_end {
      if n > 0 {
        hits.push({ at: cs.length(), len: 0, })
      } else {
        hits.insert(0, { at: 0, len: 0, })
      }
    }
    let k = if n > 0 { n - 1 } else { hits.length() + n }
    if k >= 0 && k < hits.length() {
      Some(hits[k])
    } else {
      None
    }
  }
  match hit {
    None => not_found()
    Some(h) =>
      Scalar(
        Text(
          if before {
            slice_chars(cs, 0, h.at)
          } else {
            slice_chars(cs, h.at + h.len, cs.length())
          },
        ),
      )
  }
}
