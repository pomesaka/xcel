///|
test "年月日とシリアル値の往復" {
  let cases : Array[(Int32, Int32, Int32, Int32)] = [
    (1900, 1, 0, 0),
    (1900, 1, 1, 1),
    (1900, 2, 28, 59),
    (1900, 2, 29, 60), // Excel の互換の誤り。実在しない日
    (1900, 3, 1, 61),
    (1999, 12, 31, 36525),
    (2000, 1, 1, 36526),
    (2024, 1, 1, 45292),
    (2024, 2, 29, 45351),
    (9999, 12, 31, 2958465),
  ]
  for case in cases {
    let (y, m, d, serial) = case
    assert_eq(@core.date_to_serial(y, m, d), Some(serial))
    assert_eq(
      @core.serial_to_date(serial),
      Some({ year: y, month: m, day: d, }),
    )
  }
}

///|
test "月と日のはみ出しを繰り上げる" {
  let cases : Array[(Int32, Int32, Int32, Int32?)] = [
    (2024, 13, 1, Some(45658)), // 2025-01-01
    (2024, 0, 1, Some(45261)), // 2023-12-01
    (2024, -11, 1, Some(44927)), // 2023-01-01
    (2024, 3, 0, Some(45351)), // 2024-02-29
    (2024, 1, 32, Some(45323)), // 2024-02-01
    (1900, 2, 30, Some(61)), // Excel の暦では 1900 年 2 月は 29 日まで
    (1900, 3, 0, Some(60)),
    (1899, 12, 31, None),
    (1900, 1, -1, None),
    (10000, 1, 1, None),
    (9999, 12, 32, None),
  ]
  for case in cases {
    let (y, m, d, want) = case
    assert_eq(@core.date_to_serial(y, m, d), want)
  }
}

///|
test "範囲の外のシリアル値" {
  for s in [-1, 2958466] {
    assert_eq(@core.serial_to_date(s), None)
  }
}

///|
test "曜日" {
  let cases : Array[(Int32, @core.Weekday)] = [
    (0, Saturday),
    (1, Sunday),
    (59, Tuesday),
    (60, Wednesday),
    (61, Thursday), // 1900-03-01 からは実際の曜日と合う
    (45292, Monday), // 2024-01-01
    (45351, Thursday), // 2024-02-29
  ]
  for case in cases {
    let (serial, want) = case
    assert_eq(@core.weekday(serial), Some(want))
  }
  assert_eq(@core.weekday(-1), None)
  assert_eq(@core.Weekday::Saturday.index(), 6)
}

///|
test "月末と月のずらし" {
  // (起点, ずらす月, EOMONTH, EDATE)
  let cases : Array[(Int32, Int32, Int32?, Int32?)] = [
    (45292, 0, Some(45322), Some(45292)), // 2024-01-01 → 01-31, 01-01
    (45322, 1, Some(45351), Some(45351)), // 2024-01-31 → 02-29, 02-29
    (45382, -1, Some(45351), Some(45351)), // 2024-03-31 → 02-29, 02-29
    (45322, 12, Some(45688), Some(45688)), // 2024-01-31 → 2025-01-31
    (0, 0, Some(31), Some(0)),
    (31, 1, Some(60), Some(60)), // 1900-01-31 → 1900-02-29
    (2958465, 1, None, None),
    (1, -1, None, None),
  ]
  for case in cases {
    let (serial, months, eom, edate) = case
    assert_eq(@core.end_of_month(serial, months), eom)
    assert_eq(@core.add_months(serial, months), edate)
  }
}

///|
test "シリアル値の時刻" {
  // (シリアル値, 秒の小数の桁, 日付のシリアル値, 時, 分, 秒, 秒の小数)
  let cases : Array[(Double, Int32, Int32, Int32, Int32, Int32, Int32)] = [
    (45292.5, 0, 45292, 12, 0, 0, 0),
    (1.0 / 3.0, 0, 0, 8, 0, 0, 0),
    (0.999999, 0, 1, 0, 0, 0, 0), // 23:59:59.9136 は秒で丸めて翌日
    (0.999999, 2, 0, 23, 59, 59, 91),
    (45292.0 + 1.5 / 86400.0, 0, 45292, 0, 0, 2, 0), // 1.5 秒は 2 秒へ
    (45292.0 + 1.26 / 86400.0, 1, 45292, 0, 0, 1, 3),
  ]
  for case in cases {
    let (serial, digits, day, h, m, s, sub) = case
    let dt = @core.serial_to_datetime(serial, subsecond_digits=digits).unwrap()
    assert_eq(
      (dt.serial, dt.hour, dt.minute, dt.second, dt.subsecond),
      (day, h, m, s, sub),
    )
  }
  assert_eq(@core.serial_to_datetime(-0.5), None)
  assert_eq(@core.serial_to_datetime(0.0 / 0.0), None)
  assert_eq(@core.serial_to_datetime(2958466.0), None)
}

///|
test "時刻を割合にする" {
  assert_eq(@core.time_to_fraction(12, 0, 0.0), 0.5)
  assert_eq(@core.time_to_fraction(6, 0, 0.0), 0.25)
  assert_eq(@core.time_to_fraction(30, 0, 0.0), 1.25)
}
