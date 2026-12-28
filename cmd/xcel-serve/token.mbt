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
  load_token_at(path)
}

///|
/// path に置いてあるトークン。無ければ作って置く。
/// 一時のファイルに書いてから、置き換えない rename で置く。2 台を同時に起動すると、先に置いた方のトークンを
/// 後の方も使う。置き換えると、先の方が覚えたトークンと食い違い、そのサーバーが 401 を返す。
async fn load_token_at(path : String) -> String {
  if @local.read_token_at(path) is Some(saved) {
    return saved
  }
  guard random_hex(24) is Some(token) && random_hex(8) is Some(tag) else {
    fail("乱数を取れない")
  }
  let dir = path[:path.rev_find("/").unwrap()].to_owned()
  @fs.mkdir(dir, permission=0o700, recursive=true, allow_existing=true)
  let tmp = path + ".\{tag}.tmp"
  @fs.write_text(tmp, token, permission=0o600)
  try {
    @fs.rename(tmp, path, replace=false)
    token
  } catch {
    _ =>
      match @local.read_token_at(path) {
        Some(saved) => {
          @fs.remove(tmp, allow_missing=true)
          saved
        }
        // 置いてあるのが短いか空（前の版が書きかけで止まった）なら、置き換える。この枝は排他でなく、2 台が同時に
        // 入ると先の 1 台が 401 を返す。書きかけで止まった後にしか通らないので、許す
        None => {
          errdefer @async.protect_from_cancel(() => {
            @fs.remove(tmp, allow_missing=true)
          })
          @fs.rename(tmp, path)
          token
        }
      }
  }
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

///|
/// 乱数を 16 進の文字にする（トークンと撮影の印の id）。乱数を取れなければ None。
fn random_hex(n : Int32) -> String? {
  guard @env.rand(n) is Some(bytes) else { return None }
  let hex = StringBuilder()
  let digits = "0123456789abcdef"
  for b in bytes {
    let v = b.to_int()
    hex.write_char(digits.get_char(v / 16).unwrap())
    hex.write_char(digits.get_char(v % 16).unwrap())
  }
  Some(hex.to_string())
}
