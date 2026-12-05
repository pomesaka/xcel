///|
/// 文字データ（要素の中の文字）の書かれたままの形を、意味の文字列にする。
/// 実体参照と数値文字参照を文字に戻し、改行の `\r\n` と単独の `\r` を `\n` にする（XML 1.0 の 2.11）。
/// Reader が返した生の文字（`Event::Text` の中身）に使う。Reader が参照を確かめ済みなので、ここでは確かめず、
/// 壊れた参照はそのまま残す。Reader を通していない文字列には使わない。
pub fn unescape_text(raw : StringView) -> String {
  unescape(raw, false)
}

///|
/// 属性の値の書かれたままの形（引用符の内側）を、意味の文字列にする。
/// `unescape_text` に加えて、書かれたままのタブと改行を空白にする（XML 1.0 の 3.3.3、CDATA 型の属性の正規化）。
/// 参照で書いた `&#10;` などは、改行のまま残る。
fn unescape_attr(raw : StringView) -> String {
  unescape(raw, true)
}

///|
fn unescape(raw : StringView, attr : Bool) -> String {
  let n = raw.length()
  let mut plain = true
  for i in 0..<n {
    let c = raw.at(i)
    if c == '&' || c == '\r' || (attr && (c == '\n' || c == '\t')) {
      plain = false
      break
    }
  }
  if plain {
    return raw.to_owned()
  }
  let buf = StringBuilder(capacity=n)
  let mut i = 0
  while i < n {
    let c = raw.at(i)
    if c == '&' {
      match decode_reference(raw, i) {
        Some((ch, next)) => {
          buf.write_char(ch)
          i = next
        }
        None => {
          buf.write_char('&')
          i += 1
        }
      }
    } else if c == '\r' {
      buf.write_char(if attr { ' ' } else { '\n' })
      i += 1
      if i < n && raw.at(i) == '\n' {
        i += 1
      }
    } else if attr && (c == '\n' || c == '\t') {
      buf.write_char(' ')
      i += 1
    } else {
      // サロゲートの組も、code unit ごとに写せば元に戻る
      buf.write_view(raw.unsafe_view(start=i, end=i + 1))
      i += 1
    }
  }
  buf.to_string()
}

///|
/// `raw[start]` の `&` から始まる参照を読み、文字と、`;` の次の位置を返す。参照として読めなければ None。
fn decode_reference(raw : StringView, start : Int32) -> (Char, Int32)? {
  let n = raw.length()
  guard start + 1 < n else { return None }
  if raw.at(start + 1) == '#' {
    let mut i = start + 2
    let hex = i < n && raw.at(i) == 'x'
    if hex {
      i += 1
    }
    let digits_start = i
    let mut value = 0
    while i < n && raw.at(i) != ';' {
      let d = digit_value(raw.at(i), hex)
      guard d >= 0 else { return None }
      value = value * (if hex { 16 } else { 10 }) + d
      guard value <= 0x10FFFF else { return None }
      i += 1
    }
    guard i < n && i > digits_start && is_xml_char(value) else { return None }
    Some((value.unsafe_to_char(), i + 1))
  } else {
    let semi = for i in (start + 1)..<n {
      if raw.at(i) == ';' {
        break i
      }
    } nobreak {
      return None
    }
    let ch = match raw.unsafe_view(start=start + 1, end=semi) {
      "amp" => '&'
      "lt" => '<'
      "gt" => '>'
      "quot" => '"'
      "apos" => '\''
      _ => return None
    }
    Some((ch, semi + 1))
  }
}

///|
fn digit_value(c : UInt16, hex : Bool) -> Int32 {
  let c = c.to_int()
  if c >= '0' && c <= '9' {
    c - '0'
  } else if hex && c >= 'a' && c <= 'f' {
    c - 'a' + 10
  } else if hex && c >= 'A' && c <= 'F' {
    c - 'A' + 10
  } else {
    -1
  }
}

///|
/// XML 1.0 の Char の範囲か（2.2）。
fn is_xml_char(c : Int32) -> Bool {
  c == 0x9 ||
  c == 0xA ||
  c == 0xD ||
  (c >= 0x20 && c <= 0xD7FF) ||
  (c >= 0xE000 && c <= 0xFFFD) ||
  (c >= 0x10000 && c <= 0x10FFFF)
}

///|
/// 属性の値を囲む引用符。
#derive(Eq, Debug)
pub(all) enum Quote {
  Double
  Single
}

///|
pub fn Quote::to_char(self : Quote) -> Char {
  match self {
    Double => '"'
    Single => '\''
  }
}

///|
/// 意味の文字列を、文字データとして書ける形にする。`&`、`<`、`>` を参照にし、`\r` を `&#13;` にする。
/// `>` は、文字データに `]]>` を作らないために参照にする。
/// XML 1.0 で書けない文字は参照にもできないので、XmlError。
pub fn escape_text(value : StringView) -> String raise XmlError {
  escape(value, None)
}

///|
/// 意味の文字列を、`quote` で囲む属性の値として書ける形にする。
/// 読み戻したときに値が変わらないように、タブと改行も参照にする。
pub fn escape_attr(value : StringView, quote : Quote) -> String raise XmlError {
  escape(value, Some(quote))
}

///|
fn escape(value : StringView, quote : Quote?) -> String raise XmlError {
  if first_invalid_char(value) is Some(i) {
    raise XmlError(offset=i, message="character not allowed in XML")
  }
  let attr = quote is Some(_)
  let q = match quote {
    Some(q) => q.to_char().to_int()
    None => -1
  }
  let needs = value
    .code_units()
    .iter()
    .any(c => {
      let c = c.to_int()
      c == '&' ||
      c == '<' ||
      c == '>' ||
      c == '\r' ||
      c == q ||
      (attr && (c == '\n' || c == '\t'))
    })
  if !needs {
    return value.to_owned()
  }
  let buf = StringBuilder(capacity=value.length() + 16)
  for i in 0..<value.length() {
    let c = value.at(i).to_int()
    match c {
      '&' => buf.write_string("&amp;")
      '<' => buf.write_string("&lt;")
      '>' => buf.write_string("&gt;")
      '\r' => buf.write_string("&#13;")
      '"' if c == q => buf.write_string("&quot;")
      '\'' if c == q => buf.write_string("&apos;")
      '\n' if attr => buf.write_string("&#10;")
      '\t' if attr => buf.write_string("&#9;")
      _ => buf.write_view(value.unsafe_view(start=i, end=i + 1))
    }
  }
  buf.to_string()
}

///|
/// `s[i]` から始まる文字が XML 1.0 の Char（2.2）なら、その code unit の数（1 か 2）。でなければ 0。
/// 対になっていないサロゲート、U+FFFE、U+FFFF、タブと改行のほかの制御文字は Char でない。
fn xml_char_len(s : StringView, i : Int32) -> Int32 {
  let c = s.at(i).to_int()
  if c >= 0x20 && c < 0xD800 {
    1
  } else if c == '\t' || c == '\n' || c == '\r' {
    1
  } else if c >= 0xD800 && c <= 0xDBFF {
    if i + 1 < s.length() &&
      s.at(i + 1).to_int() >= 0xDC00 &&
      s.at(i + 1).to_int() <= 0xDFFF {
      2
    } else {
      0
    }
  } else if c >= 0xE000 && c <= 0xFFFD {
    1
  } else {
    0
  }
}

///|
/// XML 1.0 の Char でない最初の文字の位置。全部 Char なら None。
fn first_invalid_char(s : StringView) -> Int32? {
  let mut i = 0
  while i < s.length() {
    match xml_char_len(s, i) {
      0 => return Some(i)
      len => i += len
    }
  }
  None
}
