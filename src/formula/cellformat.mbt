///|
/// 表示の形式のコードを、CELL("format") が返す分類のコードにする。
/// 根拠: CELL の文書の表（General は G、0 は F0、#,##0.00 は ,2、0% は P0、0.00E+00 は S2、
/// m/d/yy は D4、d-mmm-yy は D1、d-mmm は D2、mmm-yy は D3、mm/dd は D5、h:mm:ss AM/PM は D6、
/// h:mm AM/PM は D7、h:mm:ss は D8、h:mm は D9。負の数に色を付けると末尾に -、括弧なら ()）
/// （https://support.microsoft.com/en-us/office/cell-function-51bd39a5-f338-4dbe-a33f-955d67c2b2cf）。
/// FIXME: 表に無い形式（yyyy/mm/dd、m/d、ddd、@ など）の分類は、文書の表からの推し量りで、実機で確かめていない。
/// 日付の形式はどれも D で始まるので、LEFT(CELL("format"),1)="D" の判定は合う。
pub fn cell_format_code(format : String) -> String {
  let sections = split_sections(format)
  let first = sections[0]
  let neg = if sections.length() > 1 { sections[1] } else { "" }
  let suffix = (if neg.contains("[Red]") || neg.contains("[RED]") {
      "-"
    } else {
      ""
    }) +
    (if neg.contains("(") { "()" } else { "" })
  let body = strip_literals(first).to_lower()
  if body == "general" || body == "" {
    return "G"
  }
  if body == "@" {
    return "@"
  }
  if is_date_format(body) {
    return date_code(body) + suffix
  }
  if body.contains("?/") {
    return "G"
  }
  let decimals = count_decimals(body)
  let code = if body.contains("e+") || body.contains("e-") {
    "S"
  } else if body.contains("%") {
    "P"
  } else if first.contains("$") || first.contains("¥") || first.contains("[$") {
    "C"
  } else if body.contains(",") {
    ","
  } else {
    "F"
  }
  code + decimals.to_string() + suffix
}

///|
/// `;` で区切った節。引用の中の `;` では切らない。
fn split_sections(format : String) -> Array[String] {
  let out = []
  let buf = StringBuilder()
  let mut quoted = false
  for c in format {
    if c == '"' {
      quoted = !quoted
    }
    if c == ';' && !quoted {
      out.push(buf.to_string())
      buf.reset()
    } else {
      buf.write_char(c)
    }
  }
  out.push(buf.to_string())
  out
}

///|
/// 引用した文字、`\` で逃がした文字、`[...]`（色と条件）、`_` と `*` の後の 1 文字を除く。
fn strip_literals(s : String) -> String {
  let buf = StringBuilder()
  let cs = s.to_array()
  let mut i = 0
  while i < cs.length() {
    let c = cs[i]
    if c == '"' {
      i += 1
      while i < cs.length() && cs[i] != '"' {
        i += 1
      }
    } else if c == '\\' || c == '_' || c == '*' {
      i += 1
    } else if c == '[' {
      while i < cs.length() && cs[i] != ']' {
        i += 1
      }
    } else {
      buf.write_char(c)
    }
    i += 1
  }
  buf.to_string()
}

///|
fn is_date_format(body : String) -> Bool {
  body.contains("y") ||
  body.contains("d") ||
  body.contains("h") ||
  body.contains("s") ||
  (body.contains("m") && !body.contains("0") && !body.contains("#"))
}

///|
fn date_code(body : String) -> String {
  let has_y = body.contains("y")
  let has_m = body.contains("m")
  let has_d = body.contains("d")
  let has_h = body.contains("h")
  let has_s = body.contains("s")
  let ampm = body.contains("am/pm") || body.contains("a/p")
  if has_h && !has_y && !has_d {
    return match (has_s, ampm) {
      (true, true) => "D6"
      (false, true) => "D7"
      (true, false) => "D8"
      (false, false) => "D9"
    }
  }
  let month_name = body.contains("mmm")
  if has_y && has_d {
    if month_name {
      "D1"
    } else {
      "D4"
    }
  } else if has_d && month_name {
    "D2"
  } else if has_y {
    "D3"
  } else if has_d && has_m {
    "D5"
  } else {
    // FIXME: 曜日だけ（ddd）などの分類は確かめていない
    "D4"
  }
}

///|
/// 小数点の後の 0 と # の数。
fn count_decimals(body : String) -> Int32 {
  match body.find(".") {
    None => 0
    Some(i) => {
      let mut n = 0
      for c in body[i + 1:] {
        if c == '0' || c == '#' {
          n += 1
        } else {
          break
        }
      }
      n
    }
  }
}
