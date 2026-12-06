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
  match wildcard_search(pattern, within, start - 1) {
    Some(p) => num((p + 1).to_double())
    None => raise Fail(Value)
  }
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
      match text_to_number(s, ctx.env) {
        Some(n) => Number(n)
        None => Text(s)
      }
    // 真偽値は文字の TRUE、FALSE として、文字の節（4 つめ）に当てる。
    // 根拠: Apache POI の TextFormatTests.xlsx を Excel で保存した値（`;;;"hi"` で TRUE は hi）。
    Bool(b) => Text(if b { "TRUE" } else { "FALSE" })
    v => v
  }
  let format = text_arg(args, 1, ctx)
  // 空の書式は、桁も文字も無い 1 つの節として当てる。数は負なら符号だけ、ほかは空、文字はそのまま
  // （セルの表示の形式では空を General に読む）。
  // 根拠: Excel が保存した値。POI の FormatChoiceTests.xlsx で TEXT(空, 空) は ""、pycel の tests/fixtures/text.xlsx で
  // TEXT(-1, 空) は "-"、TEXT("Plugh", 空) は "Plugh"（2026-12-06 に確かめた）。
  if format == "" {
    return Scalar(
      Text(
        match v {
          Number(x) if x < 0.0 => "-"
          Text(s) => s
          _ => ""
        },
      ),
    )
  }
  // 日付と時刻の書式で表示できない値（範囲の外、1900 年基準の負の値）は #VALUE!。セルでは `#` で埋める値。
  // 根拠: Excel が保存した値。pycel の tests/fixtures/text.xlsx で TEXT(2958466, "yy") と TEXT(-1, "[h]:m") は
  // #VALUE!（2026-12-06 に確かめた）。
  match @core.NumFmt::parse(format) {
    Ok(f) =>
      match f.format_checked(v, date_system=ctx.env.date_system) {
        Some(d) => Scalar(Text(d.text))
        None => raise Fail(Value)
      }
    Err(_) => raise Fail(Value)
  }
}

///|
/// PROPER(text)。英字の並びの最初の文字を大文字に、ほかを小文字にする。英字でない文字（数字、記号、空白、
/// アポストロフィ）の後の英字は、並びの最初とみなす。
/// 根拠: PROPER の文書の例 "76BudGet" は "76Budget"、"this is a TITLE" は "This Is A Title"
/// （https://support.microsoft.com/en-us/office/proper-function-52a5a283-e8b2-49be-8506-b2887b889f94）。
/// FIXME: 英字は、大文字と小文字の区別のある文字（to_upper と to_lower で変わる文字）とした。大文字にすると 2 文字になる
/// 字（ß は SS）もそのまま置き換わる。実機で確かめていない。
fn fn_proper(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 1)
  let buf = StringBuilder()
  let mut after_letter = false
  for c in text_arg(args, 0, ctx) {
    let s = c.to_string()
    let upper = s.to_upper()
    let lower = s.to_lower()
    let is_letter = upper != lower
    buf.write_string(
      if !is_letter {
        s
      } else if after_letter {
        lower
      } else {
        upper
      },
    )
    after_letter = is_letter
  }
  Scalar(Text(buf.to_string()))
}

///|
/// REPT(text, number_times)。number_times の小数部は切り捨てる。0 なら ""、負なら #VALUE!。
/// 根拠: REPT の文書「number_times が 0 なら ""。結果は 32767 文字まで（超えると #VALUE!）」
/// （https://support.microsoft.com/en-us/office/rept-function-04c4d778-e712-43b4-9c15-d656582bb061）。
/// FIXME: 負の number_times の #VALUE! は、文書に無く、実機で確かめていない。
fn fn_rept(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 2)
  let s = text_arg(args, 0, ctx)
  let n = num_arg(args, 1, ctx).floor()
  if n < 0.0 || s.length().to_double() * n > 32767.0 {
    raise Fail(Value)
  }
  // 空の文字列は何回繰り返しても ""。回数を repeat に渡すと、空でもその回数だけ回る
  if s == "" {
    return Scalar(Text(""))
  }
  Scalar(Text(s.repeat(n.to_int())))
}

///|
/// EXACT(text1, text2)。大文字小文字を区別して、文字列として等しいか。
/// 根拠: EXACT の文書（https://support.microsoft.com/en-us/office/exact-function-d3087698-fc15-4a15-9631-12575cf29926）。
fn fn_exact(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 2)
  Scalar(Bool(text_arg(args, 0, ctx) == text_arg(args, 1, ctx)))
}
