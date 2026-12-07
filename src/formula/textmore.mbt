///|
/// 文字の関数の残り（正規表現、通貨の形、値を文字にする関数、全角と半角、バイトで数える関数）。

///|
/// textmore.mbt の関数の仕様。
fn text_specs() -> Array[FnSpec] {
  [
    spec(
      "REGEXTEST",
      Documented(["text", "pattern", "[case_sensitivity]"]),
      Native((args, ctx) => fn_regextest(args, ctx)),
    ),
    spec(
      "REGEXEXTRACT",
      Documented(["text", "pattern", "[return_mode]", "[case_sensitivity]"]),
      Native((args, ctx) => fn_regexextract(args, ctx)),
    ),
    spec(
      "REGEXREPLACE",
      Documented([
        "text", "pattern", "replacement", "[occurrence]", "[case_sensitivity]",
      ]),
      Native((args, ctx) => fn_regexreplace(args, ctx)),
    ),
    spec(
      "DOLLAR",
      Documented(["number", "[decimals]"]),
      Native((args, ctx) => fn_dollar(args, ctx)),
    ),
    spec(
      "VALUETOTEXT",
      Documented(["value", "[format]"]),
      Native((args, ctx) => fn_valuetotext(args, ctx)),
    ),
    spec(
      "ARRAYTOTEXT",
      Documented(["array", "[format]"]),
      Native((args, ctx) => fn_arraytotext(args, ctx)),
    ),
    spec(
      "ENCODEURL",
      Documented(["text"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        Scalar(Text(encode_url(text_arg(args, 0, ctx))))
      }),
    ),
  ]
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
/// text に配列や範囲を渡すと、配列の評価では要素ごとに計算する（持ち上げ、call_lifted）。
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

///|
/// DOLLAR(number, [decimals])。通貨の形 `$#,##0.00_);($#,##0.00)` の文字にする。decimals を省くと 2、負なら小数点の左で丸める。
/// 根拠: DOLLAR の文書（https://support.microsoft.com/en-us/office/dollar-function-a6cd05d9-9740-4ad3-a469-8109d18ff611）、
/// [MS-OI29500] の DOLLAR「decimals が 127 より大きければ #VALUE!」
/// （https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/8c4980c3-abb2-44b8-8791-0b5b00c8546a）。
/// FIXME: 通貨の記号は言語の設定で変わる（日本語なら ¥）。ここでは FIXED や TEXT と同じく en-US の $ にした
fn fn_dollar(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 2)
  let x = num_arg(args, 0, ctx)
  let d = if absent(args, 1) { 2 } else { int_trunc(num_arg(args, 1, ctx)) }
  if d > 127 {
    raise Fail(Value)
  }
  let text = fixed_text(x, d, true)
  Scalar(
    Text(
      if text.has_prefix("-") {
        "($" + text[1:].to_owned() + ")"
      } else {
        "$" + text
      },
    ),
  )
}

///|
/// VALUETOTEXT と ARRAYTOTEXT の format（0 は読みやすい形、1 は式に書ける形）。ほかの値は #VALUE!。
fn to_text_format(args : Array[Expr], i : Int32, ctx : Ctx) -> Bool raise Fail {
  match opt_num(args, i, 0.0, ctx) {
    0.0 => false
    1.0 => true
    _ => raise Fail(Value)
  }
}

///|
/// 1 つの値の文字。strict なら文字を `"` で囲み、中の `"` を 2 つにする。数、論理値、エラー値は囲まない。
fn value_as_text(v : @core.Value, strict : Bool) -> String {
  match v {
    Text(s) if strict => "\"" + s.replace_all(old="\"", new="\"\"") + "\""
    Text(s) => s
    Number(x) => number_to_text(x)
    Bool(b) => if b { "TRUE" } else { "FALSE" }
    Error(e) => e.to_excel()
    Empty => ""
  }
}

///|
/// VALUETOTEXT(value, [format])。値を文字にする。範囲や配列は要素ごとに文字にする。
/// 根拠: VALUETOTEXT の文書「0 は一般の表示の形と同じ文字、1 は文字を引用符で囲む（論理値、数、エラー値は囲まない）。
/// format が 0 と 1 のほかなら #VALUE!」（https://support.microsoft.com/en-us/office/valuetotext-function-5fff61a2-301a-4ab2-9ffa-0a5242a08fea）
fn fn_valuetotext(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 2)
  let strict = to_text_format(args, 1, ctx)
  // エラー値も文字にするので、エラーをそのまま通す lift1 は使わない
  match operand(eval(args[0], ctx), ctx) {
    Arr(rows) =>
      Arr(rows.map(row => row.map(v => Text(value_as_text(v, strict)))))
    Scalar(v) => Scalar(Text(value_as_text(v, strict)))
    Ref(_, _) => raise Fail(Value)
    Lambda(_) | Refs(_, _) | Ref3d(_, _) as v => raise Fail(v.unvalued_error())
  }
}

///|
/// ARRAYTOTEXT(array, [format])。0 は要素を行の順に `, ` でつなぎ、1 は `{1,"a";2,"b"}` の形にする。
/// 根拠: ARRAYTOTEXT の文書の例「{TRUE,#VALUE!;1234.01234,"Seattle";"Hello","1,123"}」
/// （https://support.microsoft.com/en-us/office/arraytotext-function-9cdcad46-2fa5-4c6b-ac92-14e7bc862b8b）。
/// FIXME: 文書の Remarks は 1 で入力と同じ形の配列を返すと書き、例は 1 つの文字を返している。例に合わせた。
/// 空のセルは、どちらの形でも何も書かない（実機で確かめていない）
fn fn_arraytotext(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 2)
  let strict = to_text_format(args, 1, ctx)
  let rows = grid_arg(args, 0, ctx)
  let buf = StringBuilder()
  if strict {
    buf.write_char('{')
  }
  for i, row in rows {
    for j, v in row {
      if i > 0 || j > 0 {
        buf.write_string(
          if !strict {
            ", "
          } else if j == 0 {
            ";"
          } else {
            ","
          },
        )
      }
      buf.write_string(value_as_text(v, strict))
    }
  }
  if strict {
    buf.write_char('}')
  }
  Scalar(Text(buf.to_string()))
}

///|
/// ENCODEURL の変換。英数字と `-` `_` `.` `~` は残し、ほかの文字は UTF-8 のバイトごとに `%` と大文字の 16 進の
/// 2 桁にする。根拠: ENCODEURL の文書「英数字でない文字の一部を、% と 16 進の数に置き換える」と、例の
/// `http://contoso.sharepoint.com/Finance/Profit and Loss Statement.xlsx` が
/// `http%3A%2F%2Fcontoso.sharepoint.com%2FFinance%2FProfit%20and%20Loss%20Statement.xlsx` になること
/// （https://support.microsoft.com/en-us/office/encodeurl-function-07c7fb90-7c60-4bff-8687-fac50fe33d0e 、2026-12-06 に読んだ）。
/// FIXME: 残す文字を `-` `_` `~` まで広げたのと、英数字でない文字を UTF-8 で数えるのは、RFC 3986 の unreserved に
/// 合わせた推測で、文書の例に無い。Windows の Excel で確かめていない
fn encode_url(s : String) -> String {
  let out = StringBuilder()
  let hex = "0123456789ABCDEF"
  for c in s {
    if (c >= 'A' && c <= 'Z') ||
      (c >= 'a' && c <= 'z') ||
      (c >= '0' && c <= '9') ||
      c is ('-' | '_' | '.' | '~') {
      out.write_char(c)
    } else {
      for b in utf8_bytes(c.to_int()) {
        out.write_char('%')
        out.write_char(hex[b >> 4].unsafe_to_char())
        out.write_char(hex[b & 15].unsafe_to_char())
      }
    }
  }
  out.to_string()
}

///|
/// 符号位置の UTF-8 のバイト。
fn utf8_bytes(u : Int32) -> Array[Int32] {
  if u < 0x80 {
    [u]
  } else if u < 0x800 {
    [0xC0 | (u >> 6), 0x80 | (u & 0x3F)]
  } else if u < 0x10000 {
    [0xE0 | (u >> 12), 0x80 | ((u >> 6) & 0x3F), 0x80 | (u & 0x3F)]
  } else {
    [
      0xF0 | (u >> 18),
      0x80 | ((u >> 12) & 0x3F),
      0x80 | ((u >> 6) & 0x3F),
      0x80 | (u & 0x3F),
    ]
  }
}
