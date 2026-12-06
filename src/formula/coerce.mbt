///|
/// 数値が要る所での変換。空は 0、真偽値は 1 と 0、文字列は数値か日付か時刻として読めれば数値、
/// 読めなければ #VALUE!。
/// 根拠: 演算子の文書の例 `="1"+"2"` は 3、`=1+"$4.00"` は 5、`=SQRT("8+1")` は #VALUE!
/// （https://support.microsoft.com/en-us/office/calculation-operators-and-precedence-in-excel-48be406d-4975-4d31-b2b8-7af9e0e2878a）。
fn to_number(v : @core.Value, ctx : Ctx) -> Double raise Fail {
  match v {
    Empty => 0.0
    Number(n) => n
    Bool(b) => if b { 1.0 } else { 0.0 }
    Text(s) =>
      match text_to_number(s, ctx.env.today) {
        Some(n) => n
        None => raise Fail(Value)
      }
    Error(e) => raise Fail(e)
  }
}

///|
/// 数の演算子（`+ - * / ^`、単項の `-`、`%`）の項を数に直す。空の文字 `""` は 0 にし、ほかは to_number と同じ。
/// Excel は `""+1` を #VALUE! にするが、Google スプレッドシートは 0 として足す。xcel は作成元を問わず 0 にする
/// （実際のブックが Google スプレッドシートで作られ、Excel の決まりで計算し直すと、行の編集だけで約 1,900 セルが
/// エラーに変わったため。2026-12-06 に pomesaka が決めた）。関数の引数と比べる演算子は、Excel の決まりのまま。
fn operator_number(v : @core.Value, ctx : Ctx) -> Double raise Fail {
  match v {
    Text("") => 0.0
    _ => to_number(v, ctx)
  }
}

///|
/// 文字列を数値として読む。符号、桁区切りの `,`、`%`、先頭の `$`、前後の空白を受ける。
/// 数値として読めなければ、日付と時刻として読む。
fn text_to_number(s : String, today : Int32) -> Double? {
  let t = s.trim(chars=" ").to_owned()
  if t.length() == 0 {
    return None
  }
  match plain_number(t) {
    Some(n) => Some(n)
    None => parse_datetime_text(t, today)
  }
}

///|
fn plain_number(t : String) -> Double? {
  let cs = t.to_array()
  let mut i = 0
  let mut neg = false
  if cs.get(i) is Some('-' | '+') {
    neg = cs[i] == '-'
    i += 1
  }
  if cs.get(i) == Some('$') {
    i += 1
  }
  let mut end = cs.length()
  let percent = end > i && cs[end - 1] == '%'
  if percent {
    end -= 1
  }
  // 桁区切りは整数部の数字の間にだけ置ける
  let buf = StringBuilder()
  let mut seen_digit = false
  let mut seen_dot = false
  let mut seen_exp = false
  let mut j = i
  while j < end {
    let c = cs[j]
    if c >= '0' && c <= '9' {
      seen_digit = true
      buf.write_char(c)
    } else if c == ',' && seen_digit && !seen_dot && !seen_exp {
      ()
    } else if c == '.' && !seen_dot && !seen_exp {
      seen_dot = true
      buf.write_char(c)
    } else if (c == 'e' || c == 'E') && seen_digit && !seen_exp {
      seen_exp = true
      buf.write_char('e')
      if cs.get(j + 1) is Some('+' | '-') {
        buf.write_char(cs[j + 1])
        j += 1
      }
      if !(cs.get(j + 1) is Some(d) && d >= '0' && d <= '9') {
        return None
      }
    } else {
      return None
    }
    j += 1
  }
  if !seen_digit {
    return None
  }
  let n = @string.parse_double(buf.to_string()) catch { _ => return None }
  let n = if percent { n / 100.0 } else { n }
  Some(if neg { -n } else { n })
}

///|
/// 文字列が要る所での変換。数値は 15 桁の一般の形、真偽値は TRUE と FALSE、空は ""。
fn to_text(v : @core.Value) -> String raise Fail {
  match v {
    Empty => ""
    Number(n) => number_to_text(n)
    Bool(b) => if b { "TRUE" } else { "FALSE" }
    Text(s) => s
    Error(e) => raise Fail(e)
  }
}

///|
/// 真偽値が要る所での変換。数値は 0 以外が TRUE、文字列は "TRUE" と "FALSE" だけを受ける。
fn to_bool(v : @core.Value) -> Bool raise Fail {
  match v {
    Empty => false
    Number(n) => n != 0.0
    Bool(b) => b
    Text(s) =>
      match s.to_upper() {
        "TRUE" => true
        "FALSE" => false
        _ => raise Fail(Value)
      }
    Error(e) => raise Fail(e)
  }
}

///|
/// 有効数字 15 桁に丸める。Excel は値を 15 桁の精度で比べ、文字列にする。
fn round15(x : Double) -> Double {
  if x == 0.0 || x.is_nan() || x.is_inf() {
    return x
  }
  // 15 桁に収まる整数はそのまま（日付と件数が多く、log10 と pow を避ける）
  if x.abs() < 1.0e15 && x == x.floor() {
    return x
  }
  let e = @math.floor(@math.log10(x.abs())).to_int()
  let scale = 14 - e
  if scale > 300 || scale < -300 {
    return x
  }
  if scale >= 0 {
    let p = @math.pow(10.0, scale.to_double())
    (x * p).round() / p
  } else {
    let p = @math.pow(10.0, (-scale).to_double())
    (x / p).round() * p
  }
}

///|
/// 数値を、Excel が `&` で文字列にするときの形にする。有効数字 15 桁で、末尾の 0 を落とす。
/// FIXME: 指数表記に切り替える境目（ここでは 1E+15 以上と 1E-10 未満）は Excel の実機で確かめていない。
/// 公式の文書には 15 桁の精度のことしか書かれていない。
fn number_to_text(x : Double) -> String {
  if x == 0.0 {
    return "0"
  }
  let r = round15(x)
  let a = r.abs()
  let sign = if r < 0.0 { "-" } else { "" }
  let e = @math.floor(@math.log10(a)).to_int()
  // 15 桁の整数の仮数
  let m = if e >= 14 {
    (a / @math.pow(10.0, (e - 14).to_double())).round()
  } else {
    (a * @math.pow(10.0, (14 - e).to_double())).round()
  }
  let (m, e) = if m >= 1.0e15 { ((m / 10.0).round(), e + 1) } else { (m, e) }
  let digits = m.to_int64().to_string()
  // 末尾の 0 を落とした有効数字
  let mut n = digits.length()
  while n > 1 && digits[n - 1] == '0' {
    n -= 1
  }
  let sig = digits[:n].to_owned()
  if e >= 15 || e < -10 {
    let mant = if sig.length() == 1 {
      sig
    } else {
      sig[:1].to_owned() + "." + sig[1:].to_owned()
    }
    let es = e.abs().to_string()
    let es = if es.length() < 2 { "0" + es } else { es }
    sign + mant + "E" + (if e < 0 { "-" } else { "+" }) + es
  } else if e < 0 {
    sign + "0." + "0".repeat(-e - 1) + sig
  } else if sig.length() <= e + 1 {
    sign + sig + "0".repeat(e + 1 - sig.length())
  } else {
    sign + sig[:e + 1].to_owned() + "." + sig[e + 1:].to_owned()
  }
}

///|
/// 文字列を、大文字小文字を区別せずに辞書順で比べる。
/// 標準ライブラリの String::compare は長さを先に比べるので使わない（"b" < "aa" になってしまう）。
fn text_compare(x : String, y : String) -> Int32 {
  x.to_lower().lexical_compare(y.to_lower())
}

///|
/// 比べるときの型の順。数値 < 文字列 < 真偽値。
/// 根拠: MATCH の文書の昇順の例「...-2, -1, 0, 1, 2, ..., A-Z, FALSE, TRUE」
/// （https://support.microsoft.com/office/match-function-e8dffd45-c762-47d6-bf89-533f4a37673a）。
fn type_rank(v : @core.Value) -> Int32 {
  match v {
    Number(_) => 0
    Text(_) => 1
    Bool(_) => 2
    Empty | Error(_) => 3
  }
}

///|
/// 2 つの値を比べ、負、0、正を返す。空のセルは、相手が数値なら 0、文字列なら ""、
/// 真偽値なら FALSE として比べる。文字列は大文字小文字を区別しない。数値は 15 桁で比べる。
/// エラーは呼ぶ側で先に除く。
fn compare(a : @core.Value, b : @core.Value) -> Int32 {
  let (a, b) = match (a, b) {
    (Empty, Empty) => return 0
    (Empty, Number(_)) => (@core.Value::Number(0.0), b)
    (Number(_), Empty) => (a, @core.Value::Number(0.0))
    (Empty, Text(_)) => (@core.Value::Text(""), b)
    (Text(_), Empty) => (a, @core.Value::Text(""))
    (Empty, Bool(_)) => (@core.Value::Bool(false), b)
    (Bool(_), Empty) => (a, @core.Value::Bool(false))
    _ => (a, b)
  }
  match (a, b) {
    (Number(x), Number(y)) => {
      let x = round15(x)
      let y = round15(y)
      if x < y {
        -1
      } else if x > y {
        1
      } else {
        0
      }
    }
    (Text(x), Text(y)) => text_compare(x, y)
    (Bool(x), Bool(y)) => x.to_int() - y.to_int()
    _ => type_rank(a) - type_rank(b)
  }
}
