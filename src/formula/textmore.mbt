///|
/// 文字の関数の残り（正規表現、通貨の形、値を文字にする関数、全角と半角、バイトで数える関数）。

///|
/// textmore.mbt の関数を呼ぶ。名前が無ければ None。
fn dispatch_text(
  name : String,
  args : Array[Expr],
  ctx : Ctx,
) -> Val? raise Fail {
  let v = match name {
    "REGEXTEST" => fn_regextest(args, ctx)
    "REGEXEXTRACT" => fn_regexextract(args, ctx)
    "REGEXREPLACE" => fn_regexreplace(args, ctx)
    _ => return None
  }
  Some(v)
}

///|
/// 正規表現の関数の case_sensitivity（0 は区別する、1 は区別しない）。省くと 0。
/// FIXME: 0 と 1 のほかの値を #VALUE! にした。文書に無く、実機で確かめていない
fn regex_icase(args : Array[Expr], i : Int32, ctx : Ctx) -> Bool raise Fail {
  match opt_num(args, i, 0.0, ctx).floor() {
    0.0 => false
    1.0 => true
    _ => raise Fail(Value)
  }
}

///|
/// REGEXTEST(text, pattern, [case_sensitivity])。text のどこかが pattern に合えば TRUE。
/// 根拠: REGEXTEST の文書（https://support.microsoft.com/en-us/office/regextest-function-7d38200b-5e5c-4196-b4e6-9bff73afbd31）。
/// 方言は PCRE2（regex.mbt）。読めない pattern は #VALUE!（FIXME: 文書に無く、実機で確かめていない）。
/// FIXME: text に配列や範囲を渡すと、ほかの文字の関数と同じく暗黙の交差で 1 つの値にしている。Excel は要素ごとにこぼす
fn fn_regextest(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 3)
  let text = text_arg(args, 0, ctx)
  let re = Regex::parse(text_arg(args, 1, ctx), regex_icase(args, 2, ctx))
  Scalar(Bool(re.find_from(text.to_array(), 0) is Some(_)))
}

///|
/// REGEXEXTRACT(text, pattern, [return_mode], [case_sensitivity])。return_mode は 0 で最初の一致、1 で一致の全部、
/// 2 で最初の一致の組（`( )`）ごとの文字。結果はいつも文字。
/// 根拠: REGEXEXTRACT の文書（https://support.microsoft.com/en-us/excel/regexextract-function）。
/// FIXME: 文書に無く、実機で確かめていない決め: 一致しなければ #N/A。1 は縦に、2 は横に並べる。2 で合わなかった組は ""、
/// 組の無い式で 2 なら #N/A。return_mode が 0 から 2 のほかなら #VALUE!
fn fn_regexextract(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 4)
  let text = text_arg(args, 0, ctx).to_array()
  let pattern = text_arg(args, 1, ctx)
  let mode = opt_num(args, 2, 0.0, ctx).floor()
  let re = Regex::parse(pattern, regex_icase(args, 3, ctx))
  let whole = (m : RxMatch) => String::from_array(text[m.start():m.end()])
  match mode {
    0.0 =>
      match re.find_from(text, 0) {
        Some(m) => Scalar(Text(whole(m)))
        None => raise Fail(NA)
      }
    1.0 => {
      let all = re.find_all(text)
      if all.is_empty() {
        raise Fail(NA)
      }
      Arr(all.map(m => [@core.Value::Text(whole(m))]))
    }
    2.0 =>
      match re.find_from(text, 0) {
        Some(m) if re.groups > 0 =>
          Arr([
            Array::makei(re.groups, g => {
              @core.Value::Text(m.group(text, g + 1).unwrap_or(""))
            }),
          ])
        _ => raise Fail(NA)
      }
    _ => raise Fail(Value)
  }
}

///|
/// REGEXREPLACE(text, pattern, replacement, [occurrence], [case_sensitivity])。occurrence が 0（既定）なら全部の一致を、
/// 正なら前から、負なら後ろから数えたその回の一致だけを置き換える。replacement の `$n` は n 番の組。
/// 根拠: REGEXREPLACE の文書（https://support.microsoft.com/en-us/excel/functions/regexreplace-function）。
/// replacement の書き方は PCRE2 の置き換えにならい、`$n`、`${n}`、`${name}`、`$$`（`$` の文字）を読む。
/// FIXME: 文書に無く、実機で確かめていない決め: 一致が無いか、occurrence の回が無ければ text をそのまま返す。
/// 無い組と、後ろが数字でも `{` でも `$` でもない `$` は #VALUE!（PCRE2 の置き換えのエラー）
fn fn_regexreplace(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 3, 5)
  let text = text_arg(args, 0, ctx).to_array()
  let pattern = text_arg(args, 1, ctx)
  let replacement = text_arg(args, 2, ctx).to_array()
  let occurrence = to_int(opt_num(args, 3, 0.0, ctx))
  let re = Regex::parse(pattern, regex_icase(args, 4, ctx))
  let all = re.find_all(text)
  let pick = if occurrence > 0 {
    occurrence - 1
  } else if occurrence < 0 {
    all.length() + occurrence
  } else {
    -1
  }
  if occurrence != 0 && (pick < 0 || pick >= all.length()) {
    return Scalar(Text(String::from_array(text[:])))
  }
  let buf = StringBuilder()
  let mut pos = 0
  for k, m in all {
    if occurrence != 0 && k != pick {
      continue
    }
    buf.write_string(String::from_array(text[pos:m.start()]))
    expand_replacement(re, replacement, text, m, buf)
    pos = m.end()
  }
  buf.write_string(String::from_array(text[pos:]))
  Scalar(Text(buf.to_string()))
}

///|
/// 置き換えの文字の `$n`、`${n}`、`${name}`、`$$` を、一致の組で埋めて buf に書く。
fn expand_replacement(
  re : Regex,
  r : Array[Char],
  text : Array[Char],
  m : RxMatch,
  buf : StringBuilder,
) -> Unit raise Fail {
  let mut i = 0
  while i < r.length() {
    let c = r[i]
    i += 1
    if c != '$' {
      buf.write_char(c)
      continue
    }
    guard i < r.length() else { raise Fail(Value) }
    let g = if r[i] == '$' {
      i += 1
      buf.write_char('$')
      continue
    } else if r[i].is_ascii_digit() {
      let mut n = 0
      while i < r.length() && r[i].is_ascii_digit() {
        n = @cmp.minimum(n * 10 + (r[i].to_int() - '0'.to_int()), 100000)
        i += 1
      }
      n
    } else if r[i] == '{' {
      let start = i + 1
      let mut j = start
      while j < r.length() && r[j] != '}' {
        j += 1
      }
      guard j < r.length() && j > start else { raise Fail(Value) }
      let key = String::from_array(r[start:j])
      i = j + 1
      if r[start].is_ascii_digit() {
        @string.parse_int(key) catch {
          _ => raise Fail(Value)
        }
      } else {
        match re.names.search_by(x => x.0 == key) {
          Some(k) => re.names[k].1
          None => raise Fail(Value)
        }
      }
    } else {
      raise Fail(Value)
    }
    if g > re.groups {
      raise Fail(Value)
    }
    buf.write_string(m.group(text, g).unwrap_or(""))
  }
}
