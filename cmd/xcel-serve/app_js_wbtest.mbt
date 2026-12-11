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
async test "AppJs::load: 読めたら中身と ETag、無ければ理由" {
  let dir = @fs.tmpdir(prefix="xcel-appjs")
  defer @fs.remove(dir, recursive=true)
  let path = dir + "/web.js"
  assert_true(AppJs::load(path) is Err(_))
  @fs.write_binary(path, b"js")
  assert_true(
    AppJs::load(path) is Ok(js) &&
    js.body == b"js" &&
    js.etag == app_js_etag(b"js"),
  )
}
