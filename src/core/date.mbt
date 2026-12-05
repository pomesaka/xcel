///|
/// Excel の 1900 年基準のシリアル値の上限（9999-12-31）。
pub const MAX_DATE_SERIAL : Int32 = 2958465

///|
/// Excel の暦での年月日。1900 年 2 月 29 日（シリアル値 60）と、
/// 1900 年 1 月 0 日（シリアル値 0）も、Excel が表示するとおりに持つ。
#derive(Eq, Compare, Debug)
pub(all) struct Date {
  year : Int32
  month : Int32
  day : Int32
}

///|
/// 曜日。Excel のシリアル値 1（1900-01-01）は日曜になる。
/// 実際の 1900-01-01 は月曜だが、Excel は 1900-02-29 を数えるので、それより前は 1 日ずれる。
#derive(Eq, Debug)
pub(all) enum Weekday {
  Sunday
  Monday
  Tuesday
  Wednesday
  Thursday
  Friday
  Saturday
}

///|
/// 日曜を 0、土曜を 6 とする番号。
pub fn Weekday::index(self : Weekday) -> Int32 {
  match self {
    Sunday => 0
    Monday => 1
    Tuesday => 2
    Wednesday => 3
    Thursday => 4
    Friday => 5
    Saturday => 6
  }
}

///|
fn weekday_of_index(i : Int32) -> Weekday {
  match i {
    0 => Sunday
    1 => Monday
    2 => Tuesday
    3 => Wednesday
    4 => Thursday
    5 => Friday
    _ => Saturday
  }
}

///|
/// Excel の暦でのうるう年。1900 年を、Excel の互換の誤りのとおりうるう年として扱う。
pub fn is_leap_year(year : Int32) -> Bool {
  year == 1900 || (year % 4 == 0 && (year % 100 != 0 || year % 400 == 0))
}

///|
/// Excel の暦での月の日数。1900 年 2 月は 29 日。
pub fn days_in_month(year : Int32, month : Int32) -> Int32 {
  match month {
    2 => if is_leap_year(year) { 29 } else { 28 }
    4 | 6 | 9 | 11 => 30
    _ => 31
  }
}

///|
/// 先発グレゴリオ暦で 1970-01-01 からの日数（Howard Hinnant の days_from_civil）。
fn days_from_civil(y : Int32, m : Int32, d : Int32) -> Int32 {
  let y = if m <= 2 { y - 1 } else { y }
  let era = (if y >= 0 { y } else { y - 399 }) / 400
  let yoe = y - era * 400
  let mp = (m + 9) % 12
  let doy = (153 * mp + 2) / 5 + d - 1
  let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
  era * 146097 + doe - 719468
}

///|
/// days_from_civil の逆。
fn civil_from_days(z : Int32) -> Date {
  let z = z + 719468
  let era = (if z >= 0 { z } else { z - 146096 }) / 146097
  let doe = z - era * 146097
  let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
  let y = yoe + era * 400
  let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
  let mp = (5 * doy + 2) / 153
  let d = doy - (153 * mp + 2) / 5 + 1
  let m = if mp < 10 { mp + 3 } else { mp - 9 }
  { year: if m <= 2 { y + 1 } else { y }, month: m, day: d, }
}

///|
/// 1899-12-31 の days_from_civil。シリアル値 1900-03-01 以降は、ここからの日数に 1 を足した値になる。
let base_days : Int32 = days_from_civil(1899, 12, 31)

///|
/// 年月日をシリアル値にする。月と日のはみ出しは Excel の DATE と同じく繰り上げ、繰り下げる
/// （13 月は翌年の 1 月、0 日は前の月の末日）。年の 0〜1899 を 1900 年代に読み替えるのは
/// DATE 関数の決まりなので、ここではしない。結果が 0〜MAX_DATE_SERIAL の外なら None。
pub fn date_to_serial(year : Int32, month : Int32, day : Int32) -> Int32? {
  // 月のはみ出しを年へ寄せる。
  let m0 = month - 1
  let y = year + (if m0 >= 0 { m0 / 12 } else { (m0 - 11) / 12 })
  let m = m0 - (y - year) * 12 + 1
  if y < 1900 || y > 9999 {
    return None
  }
  // その月の 1 日のシリアル値に、day - 1 を足す。1900 年 3 月より前は、偽の 2 月 29 日の分を引く。
  let first = days_from_civil(y, m, 1) -
    base_days +
    (if y > 1900 || m >= 3 { 1 } else { 0 })
  let serial = first + day - 1
  if serial < 0 || serial > MAX_DATE_SERIAL {
    None
  } else {
    Some(serial)
  }
}

///|
/// シリアル値の整数部を、Excel の暦の年月日にする。0 は 1900-01-00、60 は 1900-02-29。
/// 負の値と MAX_DATE_SERIAL を超える値は None（Excel は #### か #NUM! にする）。
pub fn serial_to_date(serial : Int32) -> Date? {
  if serial < 0 || serial > MAX_DATE_SERIAL {
    None
  } else if serial == 0 {
    Some({ year: 1900, month: 1, day: 0, })
  } else if serial < 60 {
    civil_from_days(base_days + serial) |> Some
  } else if serial == 60 {
    Some({ year: 1900, month: 2, day: 29, })
  } else {
    civil_from_days(base_days + serial - 1) |> Some
  }
}

///|
/// シリアル値の曜日。Excel の WEEKDAY と同じく、偽の 1900-02-29 より前も数えたとおりに続ける。
/// 負の値は None。
pub fn weekday(serial : Int32) -> Weekday? {
  if serial < 0 {
    None
  } else {
    // シリアル値 0 は土曜、1 は日曜。
    Some(weekday_of_index((serial + 6) % 7))
  }
}

///|
/// serial から months か月ずらした月の末日のシリアル値（Excel の EOMONTH）。
/// serial の小数部は捨ててから渡す。範囲の外は None。
pub fn end_of_month(serial : Int32, months : Int32) -> Int32? {
  guard serial_to_date(serial) is Some(d) else { return None }
  // 1900-01-00 は 1900 年 1 月として数える（EOMONTH(0,0) は 31）。
  guard date_to_serial(d.year, d.month + months, 1) is Some(first) else {
    return None
  }
  guard serial_to_date(first) is Some(target) else { return None }
  let serial = first + days_in_month(target.year, target.month) - 1
  if serial > MAX_DATE_SERIAL {
    None
  } else {
    Some(serial)
  }
}

///|
/// serial から months か月ずらした同じ日のシリアル値（Excel の EDATE）。
/// 行き先の月に同じ日が無ければ、その月の末日にする。範囲の外は None。
pub fn add_months(serial : Int32, months : Int32) -> Int32? {
  guard serial_to_date(serial) is Some(d) else { return None }
  guard date_to_serial(d.year, d.month + months, 1) is Some(first) else {
    return None
  }
  guard serial_to_date(first) is Some(target) else { return None }
  let last = days_in_month(target.year, target.month)
  let day = if d.day > last { last } else { d.day }
  let serial = first + day - 1
  if serial > MAX_DATE_SERIAL {
    None
  } else {
    Some(serial)
  }
}

///|
/// 日付と時刻。時刻は、シリアル値の小数部を指定の桁で丸めた値。
#derive(Eq, Debug)
pub(all) struct DateTime {
  date : Date
  /// 日付の部分のシリアル値。
  serial : Int32
  hour : Int32
  minute : Int32
  second : Int32
  /// 秒の小数部を、丸めた桁の数で表した整数。subsecond_digits が 2 なら 0〜99。
  subsecond : Int32
}

///|
/// シリアル値を日付と時刻に分ける。秒の小数を subsecond_digits 桁（0〜3）に丸め、
/// 丸めて 24:00:00 になれば翌日に繰り上げる。表示の形式が秒を出さないときも、
/// Excel は秒（か指定の小数の桁）で丸めてから時と分を出すので、それに合わせて桁を渡す。
/// 範囲の外か、NaN と無限大は None。
pub fn serial_to_datetime(
  serial : Double,
  subsecond_digits~ : Int32 = 0,
) -> DateTime? {
  if serial.is_nan() || serial.is_inf() || serial < 0.0 {
    return None
  }
  let digits = if subsecond_digits < 0 {
    0
  } else if subsecond_digits > 3 {
    3
  } else {
    subsecond_digits
  }
  let mut scale = 1
  for _ in 0..<digits {
    scale = scale * 10
  }
  // 1 日を 86400 * scale 等分した単位で丸める。
  let units_per_day = 86400.0 * scale.to_double()
  let total = (serial * units_per_day).round()
  if total > (MAX_DATE_SERIAL.to_double() + 1.0) * units_per_day {
    return None
  }
  let day_units = units_per_day.to_int64()
  let total = total.to_int64()
  let days = (total / day_units).to_int()
  let rest = total % day_units
  guard serial_to_date(days) is Some(date) else { return None }
  let sub = (rest % scale.to_int64()).to_int()
  let secs = (rest / scale.to_int64()).to_int()
  Some({
    date,
    serial: days,
    hour: secs / 3600,
    minute: secs % 3600 / 60,
    second: secs % 60,
    subsecond: sub,
  })
}

///|
/// `yyyy-mm-dd`。時刻が 0 でなければ `yyyy-mm-ddThh:mm:ss`。CLI と表が日付を返すときの綴り。
/// シリアル値 0（1900-01-00）と 60（1900-02-29）は、Excel の暦のとおり実在しない日付の綴りになる。
pub fn DateTime::to_iso(self : DateTime) -> String {
  let p = fn(n : Int32, w : Int32) { n.to_string().pad_start(w, '0') }
  let d = self.date
  let date = "\{p(d.year, 4)}-\{p(d.month, 2)}-\{p(d.day, 2)}"
  if self.hour == 0 && self.minute == 0 && self.second == 0 {
    date
  } else {
    "\{date}T\{p(self.hour, 2)}:\{p(self.minute, 2)}:\{p(self.second, 2)}"
  }
}

///|
/// 時、分、秒を 1 日に対する割合にする。はみ出しは割合のまま返す（25 時は 1.0416…）。
/// 1 日の内に収めるのは TIME 関数の決まりなので、呼ぶ側で行う。
pub fn time_to_fraction(
  hour : Int32,
  minute : Int32,
  second : Double,
) -> Double {
  (hour.to_double() * 3600.0 + minute.to_double() * 60.0 + second) / 86400.0
}
