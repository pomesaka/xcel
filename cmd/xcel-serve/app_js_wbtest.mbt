///|
test "app_js_etag は中身だけで決まり、1 バイト違えば変わる" {
  let a = app_js_etag(b"console.log(1)")
  assert_eq(a, app_js_etag(b"console.log(1)"))
  assert_true(a != app_js_etag(b"console.log(2)"))
  assert_true(a != app_js_etag(b"console.log(1) "))
  assert_true(a.has_prefix("\"") && a.has_suffix("\""))
}

///|
test "app_js_fresh は If-None-Match の並びに今の ETag があるときだけ真" {
  let etag = "\"abc-10\""
  let cases : Array[(String?, Bool)] = [
    (None, false),
    (Some(""), false),
    (Some("\"abc-10\""), true),
    (Some("W/\"abc-10\""), true),
    (Some("\"old-10\", \"abc-10\""), true),
    (Some("\"old-10\""), false),
    (Some("abc-10"), false),
    (Some("*"), true),
  ]
  for c in cases {
    assert_eq(app_js_fresh(c.0, etag), c.1, msg=c.0.unwrap_or("None"))
  }
}

///|
test "app_js_skip_read は、印が控えと同じで画面の控えが ETag と合うときだけ読み直さない" {
  let etag = "\"abc-10\""
  // (控えの印, 今の印, If-None-Match, 読まずに 304 にするか)
  let cases : Array[((Int32, Int32)?, (Int32, Int32), String?, Bool)] = [
    (Some((1, 10)), (1, 10), Some(etag), true),
    (Some((1, 10)), (1, 10), Some("\"old-10\""), false), // 画面の控えが古い
    (Some((1, 10)), (1, 10), None, false), // 画面が控えを持たない
    (Some((1, 10)), (2, 10), Some(etag), false), // 時刻が違う
    (Some((1, 10)), (1, 11), Some(etag), false), // 大きさが違う
    (None, (1, 10), Some(etag), false), // 控えが無い（起動して初めて）
  ]
  for i, c in cases {
    assert_eq(app_js_skip_read(c.0, c.1, etag, c.2), c.3, msg="case \{i}")
  }
}
