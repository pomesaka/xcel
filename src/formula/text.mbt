///|
/// FIND と SEARCH。within_text の start_num 文字目から find_text を探し、見つかった位置（1 から）を返す。
/// FIND は大文字小文字を区別し、ワイルドカードを使わない。SEARCH は区別せず、? と * と ~ を使う。
/// 根拠: FIND の文書「find_text が "" なら start_num を返す。start_num が 0 以下か within_text の長さより
/// 大きいか、見つからなければ #VALUE!」
/// （https://support.microsoft.com/en-us/office/find-findb-functions-c7912941-af2a-4bdf-a553-d0d89b0a0628）、
/// SEARCH の文書（https://support.microsoft.com/en-us/office/search-searchb-functions-9ab04538-0e55-4719-a72e-b6f54513b495）。
/// FIXME: find_text が "" で within_text も "" のとき（start_num 1 が長さ 0 より大きい）は、文書のとおり #VALUE! にしている。実機で確かめていない。
fn fn_find(is_search : Bool, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 3)
  let pattern = text_arg(args, 0, ctx)
  let within = text_arg(args, 1, ctx)
  let start = to_int(opt_num(args, 2, 1.0, ctx))
  if start < 1 || start > within.length() {
    raise Fail(Value)
  }
  if pattern == "" {
    return num(start.to_double())
  }
  if !is_search {
    return match within[start - 1:].find(pattern) {
      Some(k) => num((start + k).to_double())
      None => raise Fail(Value)
    }
  }
  for p = start - 1; p < within.length(); p = p + 1 {
    if wildcard_prefix_match(pattern, within[p:].to_owned()) {
      return num((p + 1).to_double())
    }
  }
  raise Fail(Value)
}

///|
/// SUBSTITUTE(text, old_text, new_text, [instance_num])。大文字小文字を区別する。
/// instance_num を省くと全部を、書けばその回目だけを置き換える。
/// 根拠: SUBSTITUTE の文書
/// （https://support.microsoft.com/en-us/office/substitute-function-6434944e-a904-4336-a9b0-1e58df3bc332）。
/// FIXME: instance_num が 1 未満のときの #VALUE! と、old_text が "" のとき text をそのまま返すことは、
/// 文書に無く、実機で確かめていない。
fn fn_substitute(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 3, 4)
  let s = text_arg(args, 0, ctx)
  let old = text_arg(args, 1, ctx)
  let new = text_arg(args, 2, ctx)
  let instance = if absent(args, 3) {
    None
  } else {
    Some(int_arg(args, 3, ctx))
  }
  if instance is Some(k) && k < 1 {
    raise Fail(Value)
  }
  if old == "" {
    return Scalar(Text(s))
  }
  let buf = StringBuilder()
  let mut rest = s[:]
  let mut seen = 0
  while rest.find(old) is Some(k) {
    seen += 1
    buf.write_view(rest[:k])
    if instance is None || instance == Some(seen) {
      buf.write_string(new)
    } else {
      buf.write_string(old)
    }
    rest = rest[k + old.length():]
  }
  buf.write_view(rest)
  Scalar(Text(buf.to_string()))
}

///|
/// TEXT(value, format_text)。値を表示の形式で文字にする。数値に読める文字列は数値にしてから形式を当て、
/// 空のセルは 0 にする。読めない形式は #VALUE!。
/// 根拠: TEXT の文書（https://support.microsoft.com/en-us/office/text-function-20d5ac4d-7b94-49fd-bb38-93d29371225c）。
/// FIXME: 東アジアの形式など NumFmt が Unsupported で断る形式も #VALUE! にしている。
fn fn_text(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 2)
  let v = match value_arg(args, 0, ctx) {
    Empty => @core.Value::Number(0.0)
    Text(s) =>
      match text_to_number(s, ctx.env.today) {
        Some(n) => Number(n)
        None => Text(s)
      }
    v => v
  }
  match @core.NumFmt::parse(text_arg(args, 1, ctx)) {
    Ok(f) => Scalar(Text(f.format(v).text))
    Err(_) => raise Fail(Value)
  }
}
