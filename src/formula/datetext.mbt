///|
/// 日付と時刻の文字列をシリアル値にする。DATEVALUE と、文字列の数値への変換が使う。
/// 読む形:
/// - 日付: `2026/1/5`、`2026-01-05`、`1/5/2026`（月/日/年）、`1/5`（今年）、`2026年1月5日`、`1月5日`、
///   `5-Jan-2026`、`5-Jan`、`Jan 5, 2026`
/// - 時刻: `13:30`、`13:30:15`、`1:30 PM`。日付の後に空白を挟んで続けてもよい
///
/// 年を省くと today の年を使う。2 桁の年は 0〜29 を 2000 年代、30〜99 を 1900 年代にする。
/// 根拠: DATEVALUE の文書の例 `DATEVALUE("2011/02/23")` は 40597、`DATEVALUE("8/22/2011")` は 40777、
/// 年を省くと今年（https://support.microsoft.com/en-us/office/datevalue-function-df8b07d4-7761-4a93-bc33-b7471bbff252）。
/// FIXME: 月/日/年と日/月/年のどちらで読むかは Excel ではロケールで決まる。ここでは米国の月/日/年に固定している。
/// 返す値は env.date_system の基準のシリアル値。時刻だけの文字（1 日の割合）はずらさない。
fn parse_datetime_text(s : String, env : Env) -> Double? {
  match read_datetime_text(s, year=Some(this_year(env.today))) {
    Some((x, Time(..))) => Some(x)
    Some((x, _)) => Some(env.date_system.from_1900(x))
    None => None
  }
}

///|
/// 日付と時刻の文字列の、書いてあった形。セルに打ったときに当てる表示の形式を決めるのに使う。
#derive(Eq, Debug)
pub(all) enum DateTextShape {
  /// 年を書いた日付
  Date
  /// 年を省いた日付（`1/5`、`1月5日`、`5-Jan`）
  DateNoYear
  /// 日付と時刻
  DateTime
  /// 時刻だけ。seconds は秒を書いたか、ampm は AM か PM を書いたか
  Time(seconds~ : Bool, ampm~ : Bool)
}

///|
/// parse_datetime_text と同じ形を読み、シリアル値（1900 年基準）と書いてあった形を返す。
/// 年を省いた日付は year の年にする。year が None なら、年を省いた日付は読まない（None）。
/// セルに打った文字（@view.parse_input）もこれで読み、DATEVALUE と同じ形を日付にする。
pub fn read_datetime_text(
  s : String,
  year~ : Int32?,
) -> (Double, DateTextShape)? {
  let parts = s
    .split(" ")
    .filter(p => p.length() > 0)
    .map(p => p.to_owned())
    .collect()
  if parts.length() == 0 {
    return None
  }
  // 末尾の AM/PM と時刻を外す
  let mut ampm : String? = None
  let mut n = parts.length()
  let last = parts[n - 1].to_upper()
  if last == "AM" || last == "PM" {
    ampm = Some(last)
    n -= 1
  }
  let mut time = 0.0
  let mut time_text : String? = None
  if n > 0 && parts[n - 1].contains(":") {
    match parse_time(parts[n - 1], ampm) {
      Some(t) => {
        time = t
        time_text = Some(parts[n - 1])
        n -= 1
      }
      None => return None
    }
  } else if ampm is Some(_) {
    return None
  }
  if n == 0 {
    return match time_text {
      Some(t) =>
        Some(
          (time, Time(seconds=t.split(":").count() == 3, ampm=ampm is Some(_))),
        )
      None => None
    }
  }
  let date_text = parts[:n]
    .iter()
    .fold(init="", (acc, p) => if acc == "" { p } else { acc + " " + p })
  match parse_date(date_text, year) {
    Some((d, year_written)) => {
      let shape = if time_text is Some(_) {
        DateTime
      } else if year_written {
        Date
      } else {
        DateNoYear
      }
      Some((d.to_double() + time, shape))
    }
    None => None
  }
}

///|
fn parse_time(s : String, ampm : String?) -> Double? {
  let fields = s.split(":").map(p => p.to_owned()).collect()
  if fields.length() < 2 || fields.length() > 3 {
    return None
  }
  let h = small_int(fields[0])
  let m = small_int(fields[1])
  let sec = if fields.length() == 3 {
    plain_number(fields[2])
  } else {
    Some(0.0)
  }
  match (h, m, sec) {
    (Some(h), Some(m), Some(sec)) if m < 60 && sec >= 0.0 && sec < 60.0 => {
      let h = match ampm {
        None => h
        Some(_) if h < 1 || h > 12 => return None
        Some("AM") => if h == 12 { 0 } else { h }
        Some(_) => if h == 12 { 12 } else { h + 12 }
      }
      Some(@core.time_to_fraction(h, m, sec))
    }
    _ => None
  }
}

///|
/// 数字だけでできた 0 以上の整数（9 桁まで）。
fn small_int(s : String) -> Int32? {
  if s.length() == 0 || s.length() > 9 {
    return None
  }
  for c in s {
    if c < '0' || c > '9' {
      return None
    }
  }
  Some(@string.parse_int(s) catch { _ => return None })
}

///|
let month_names : Array[String] = [
  "JANUARY", "FEBRUARY", "MARCH", "APRIL", "MAY", "JUNE", "JULY", "AUGUST", "SEPTEMBER",
  "OCTOBER", "NOVEMBER", "DECEMBER",
]

///|
/// 英語の月の名前（3 文字の略か全部）を 1〜12 にする。
fn month_of_name(s : String) -> Int32? {
  let up = s.to_upper()
  for i, name in month_names {
    if up == name || (up.length() == 3 && name.has_prefix(up)) {
      return Some(i + 1)
    }
  }
  None
}

///|
fn expand_year(y : Int32, digits : Int32) -> Int32 {
  if digits <= 2 {
    if y < 30 {
      2000 + y
    } else {
      1900 + y
    }
  } else {
    y
  }
}

///|
/// 年月日を、はみ出しを許さずにシリアル値にする（`2026/2/30` は読めない）。
fn valid_date(y : Int32, m : Int32, d : Int32) -> Int32? {
  if y < 1900 || y > 9999 || m < 1 || m > 12 || d < 1 {
    return None
  }
  if d > @core.days_in_month(y, m) {
    return None
  }
  @core.date_to_serial(y, m, d)
}

///|
fn this_year(today : Int32) -> Int32 {
  match @core.serial_to_date(today) {
    Some(d) => d.year
    None => 1900
  }
}

///|
/// 日付を読み、シリアル値と、年を書いたかを返す。年を省いた形は year の年にし、year が None なら読まない。
fn parse_date(s : String, year : Int32?) -> (Int32, Bool)? {
  // 2026年1月5日、1月5日
  if s.contains("月") {
    let (y, rest) = match s.split("年").map(p => p.to_owned()).collect() {
      [y, rest] => (small_int(y).map(y => (y, true)), rest)
      [rest] => (year.map(y => (y, false)), rest)
      _ => return None
    }
    guard rest.strip_suffix("日") is Some(md) else { return None }
    match md.split("月").map(p => p.to_owned()).collect() {
      [m, d] =>
        match (y, small_int(m), small_int(d)) {
          (Some((y, w)), Some(m), Some(d)) =>
            return valid_date(y, m, d).map(v => (v, w))
          _ => return None
        }
      _ => return None
    }
  }
  // Jan 5, 2026
  if s.contains(" ") {
    let words = s.split(" ").map(p => p.trim(chars=",").to_owned()).collect()
    match words {
      [mon, d, y] =>
        match (month_of_name(mon), small_int(d), small_int(y)) {
          (Some(m), Some(d), Some(yy)) =>
            return valid_date(expand_year(yy, y.length()), m, d).map(v => {
              (v, true)
            })
          _ => return None
        }
      _ => return None
    }
  }
  let sep = if s.contains("/") { "/" } else { "-" }
  let fields = s.split(sep).map(p => p.to_owned()).collect()
  // 5-Jan-2026、5-Jan
  if fields.length() >= 2 && month_of_name(fields[1]) is Some(m) {
    let d = small_int(fields[0])
    let y = if fields.length() == 3 {
      match small_int(fields[2]) {
        Some(yy) => Some((expand_year(yy, fields[2].length()), true))
        None => None
      }
    } else if fields.length() == 2 {
      year.map(y => (y, false))
    } else {
      None
    }
    return match (y, d) {
      (Some((y, w)), Some(d)) => valid_date(y, m, d).map(v => (v, w))
      _ => None
    }
  }
  let nums = fields.map(small_int)
  if nums.iter().any(x => x is None) {
    return None
  }
  let v = nums.map(x => x.unwrap())
  match v {
    // 年/月/日（年が 3 桁以上）
    [y, m, d] if fields[0].length() >= 3 =>
      valid_date(y, m, d).map(v => (v, true))
    // 月/日/年
    [m, d, y] =>
      valid_date(expand_year(y, fields[2].length()), m, d).map(v => (v, true))
    // 年/月（その月の 1 日）
    [y, m] if fields[0].length() >= 3 => valid_date(y, m, 1).map(v => (v, true))
    // 月/日（year の年）
    [m, d] =>
      match year {
        Some(y) => valid_date(y, m, d).map(v => (v, false))
        None => None
      }
    _ => None
  }
}
