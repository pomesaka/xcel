///|
test "ErrorReply: サーバーが書いた断りを、画面が同じ理由に読む" {
  let r : @view.ErrorReply = { error: "シートが無い", }
  assert_eq(r.to_json(), { "error": "シートが無い" })
  assert_eq(@view.error_of_reply(r.to_json()), Some("シートが無い"))
}

///|
test "error_of_reply: error が文字でなければ None" {
  // (行, 返事)
  let cases : Array[(String, Json)] = [
    ("返事でない", Json::null()),
    ("error が無い", { "ok": true }),
    ("error が文字でない", { "error": 1 }),
  ]
  for c in cases {
    assert_eq(@view.error_of_reply(c.1), None, msg=c.0)
  }
}
