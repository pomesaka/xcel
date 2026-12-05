///|
/// 読んだ表示の形式を、CELL("format") が返す分類のコードにする。形式の解釈は core の NumFmt に任せる。
/// 分数の書式は NumFmt が読めない（Unsupported）ので、呼ぶ側（fn_cell）で G にする。
/// 根拠: CELL の文書の表（General は G、0 は F0、#,##0.00 は ,2、$#,##0_);($#,##0) は C0、
/// [Red] 付きは C0-、0% は P0、0.00E+00 は S2、分数は G、m/d/yy は D4、d-mmm-yy は D1、d-mmm は D2、
/// mmm-yy は D3、mm/dd は D5、h:mm:ss AM/PM は D6、h:mm AM/PM は D7、h:mm:ss は D8、h:mm は D9。
/// 負の数に色を付けると末尾に -）
/// （https://support.microsoft.com/en-us/office/cell-function-51bd39a5-f338-4dbe-a33f-955d67c2b2cf）。
/// FIXME: 正の数を括弧で囲む書式で末尾に付く () は、NumFmtSummary に 1 つめの節の括弧が無いので付けていない。
/// FIXME: 表に無い形式（yyyy/mm/dd、m/d、ddd、@ など）の分類は、表からの推し量りで、実機で確かめていない。
/// 日付の形式はどれも D で始まるので、LEFT(CELL("format"),1)="D" の判定は合う。
pub fn cell_format_code(fmt : @core.NumFmt) -> String {
  let s = fmt.summary()
  let red = if s.negative_red { "-" } else { "" }
  match s.kind {
    GeneralKind => "G"
    TextKind => "@"
    DateKind => date_code(s) + red
    NumberKind => {
      let code = if s.scientific {
        "S"
      } else if s.percent {
        "P"
      } else if s.currency {
        "C"
      } else if s.thousands {
        ","
      } else {
        "F"
      }
      code + s.decimals.to_string() + red
    }
  }
}

///|
fn date_code(s : @core.NumFmtSummary) -> String {
  let has_date = s.year || s.month_number || s.month_name || s.day || s.weekday
  if !has_date {
    return match (s.second, s.ampm) {
      (true, true) => "D6"
      (false, true) => "D7"
      (true, false) => "D8"
      (false, false) => "D9"
    }
  }
  if s.year && s.day {
    if s.month_name {
      "D1"
    } else {
      "D4"
    }
  } else if s.day && s.month_name {
    "D2"
  } else if s.year {
    "D3"
  } else if s.day && s.month_number {
    "D5"
  } else {
    // FIXME: 曜日だけ（ddd）などの分類は確かめていない
    "D4"
  }
}
