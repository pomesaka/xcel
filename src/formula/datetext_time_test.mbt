///|
test "時刻の文字は、最後の欄のはみ出しを足し、2 つの欄の後ろの小数点で分と秒に読む" {
  let day = 86400.0
  // (文字, 1 日の割合、秒を書いたか)。値は pycel の tests/fixtures/text.xlsx に Excel が保存した値の元の時刻
  let cases : Array[(String, (Double, Bool)?)] = [
    ("13:30", Some(((13.0 * 3600.0 + 30.0 * 60.0) / day, false))),
    ("23:99", Some(((23.0 * 3600.0 + 99.0 * 60.0) / day, false))),
    ("23:9999", Some(((23.0 * 3600.0 + 9999.0 * 60.0) / day, false))),
    ("0:59:99", Some(((59.0 * 60.0 + 99.0) / day, true))),
    ("0:0:9999", Some((9999.0 / day, true))),
    ("59:9999.0", Some(((59.0 * 60.0 + 9999.0) / day, true))),
    ("23:59.012345", Some(((23.0 * 60.0 + 59.012345) / day, true))),
    ("23:59.", Some(((23.0 * 3600.0 + 59.0 * 60.0) / day, false))),
    ("24:99", None),
    ("23:10000", None),
    ("0:0:10000", None),
    ("59:10000.0", None),
    ("25:30", Some(((25.0 * 3600.0 + 30.0 * 60.0) / day, false))),
    ("1:2:3:4", None),
    ("a:1", None),
    ("1:-2.5", None),
    ("1:2.5e1", None),
  ]
  for c in cases {
    let got = @formula.read_datetime_text(c.0, year=None).map(r => {
      match r {
        (x, Time(seconds~, ..)) => (x, seconds)
        (x, _) => (-x, false)
      }
    })
    match (got, c.1) {
      (Some((x, s)), Some((want, ws))) => {
        assert_true((x - want).abs() < 1.0e-12, msg=c.0)
        assert_eq(s, ws, msg=c.0)
      }
      (None, None) => ()
      _ => fail("\{c.0} の読みが期待と違う")
    }
  }
}
