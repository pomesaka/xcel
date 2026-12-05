///|
/// API を呼ぶのに要る秘密のトークン。xwb と同じく、~/.cache/xcel/token（本人だけが読める）に置き、
/// 無ければ作る。起動し直しても、開いたままの画面が使えるように、起動のたびには作り直さない。
/// ブラウザには URL の # の後ろ（#k=…）で渡す。# の後ろはサーバーに送られず、履歴のリファラーにも乗らない。
async fn load_token() -> String {
  guard @local.token_path() is Some(path) else {
    fail(
      "HOME が無いので、トークンの置き場所を決められない",
    )
  }
  if @local.read_token() is Some(saved) {
    return saved
  }
  guard @env.rand(24) is Some(bytes) else { fail("乱数を取れない") }
  let hex = StringBuilder()
  let digits = "0123456789abcdef"
  for b in bytes {
    let n = b.to_int()
    hex.write_char(digits.get_char(n / 16).unwrap())
    hex.write_char(digits.get_char(n % 16).unwrap())
  }
  let token = hex.to_string()
  let dir = path[:path.rev_find("/").unwrap()].to_owned()
  @fs.mkdir(dir, permission=0o700, recursive=true, allow_existing=true)
  @fs.write_text(path, token, permission=0o600)
  token
}

///|
/// 長さが同じなら、どこで違っても同じ回数だけ比べる（違う位置を時間から推し量らせない）。
fn same_token(given : String, token : String) -> Bool {
  if given.length() != token.length() {
    return false
  }
  let mut diff = 0
  for i in 0..<given.length() {
    diff = diff |
      (given.code_unit_at(i).to_int() ^ token.code_unit_at(i).to_int())
  }
  diff == 0
}
