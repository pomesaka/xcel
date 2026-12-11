///|
/// 画面のスクリプト（GET /app.js）の ETag。中身の FNV-1a（64 ビット）と長さから作る。
/// WHY 中身から: 更新の時刻は、作業コピーを切り替えてビルドし直すと、同じ中身でも変わる。
fn app_js_etag(body : Bytes) -> String {
  let mut h = 0xcbf29ce484222325UL
  for b in body {
    h = (h ^ b.to_uint64()) * 0x100000001b3UL
  }
  "\"" + h.to_string(radix=16) + "-" + body.length().to_string(radix=16) + "\""
}

///|
/// 画面が送った If-None-Match が、今のスクリプトの ETag を含むか。含めば中身を送らず 304 で返す。
/// 値は `"a", "b"` のように並ぶことがあり、`*` はどの版にも当たる。
fn app_js_fresh(if_none_match : String?, etag : String) -> Bool {
  guard if_none_match is Some(v) else { return false }
  v
  .split(",")
  .any(fn(t) {
    let t = t.trim(char_set=" \t").to_owned()
    t == etag || t == "W/" + etag || t == "*"
  })
}

///|
/// 画面のスクリプトの中身と ETag。サーバーを起動したときに 1 回だけ読む（AppJs::load）。
/// WHY 起動したときに読む: 画面の HTML と CSS（index.mbt）はバイナリに埋めてある。頼まれるたびにファイルを読み直すと、
/// scripts/install.sh で置き直した後、置き直す前から動いているサーバーが、新しいスクリプトを古い HTML と一緒に配る。
/// 新しいスクリプトは古い HTML に無い要素を探して起動の途中で止まり、画面が白くなる。
/// WHY NOT 版の印を比べて帯に知らせる: native と js は別々にビルドするので、同じ印を両方に入れる仕組みが要る。
/// 起動したときに読めば、HTML とスクリプトはそのとき置いてあるものの組で揃い、動いている間に食い違わない。
/// 揃わないのは、install.sh が xcel-serve を置いてから web.js を置くまでの間に起動したときだけで、起動し直せば直る。
/// 代わりに、js をビルドし直したら、サーバーを起動し直すまで画面に出ない。
priv struct AppJs {
  body : Bytes
  etag : String
}

///|
/// path のスクリプトを読む。無いか読めなければ、その理由（起動のときに標準エラーに出す）。
async fn AppJs::load(path : String) -> Result[AppJs, String] {
  if !@fs.exists(path) {
    return Err(
      "画面のスクリプト \{path} が無い。moon build --target js --release で作り、xcel-serve を起動し直す",
    )
  }
  let body = @fs.read_binary(path) catch {
    e => return Err("画面のスクリプト \{path} を読めない: \{e}")
  }
  Ok({ body, etag: app_js_etag(body), })
}

///|
/// GET /app.js。起動したときに読んだ中身（js）を送る。中身が画面の控えと同じなら 304 を返す。
/// cache-control は no-cache で、画面は使う前に毎回確かめる（サーバーを起動し直した後に、古いスクリプトを使い続けない）。
async fn send_app_js(
  conn : @http.ServerConnection,
  js : AppJs?,
  if_none_match : String?,
) -> Unit {
  guard js is Some(js) else {
    send_json(
      conn, 404, "{\"error\": \"画面のスクリプトを起動のときに読めなかった。理由は xcel-serve の標準エラーにある\"}",
    )
    return
  }
  let fresh = app_js_fresh(if_none_match, js.etag)
  let (code, reason) = if fresh { (304, "Not Modified") } else { (200, "OK") }
  conn.send_response(
    code,
    reason,
    extra_headers=header_map([
      ("content-type", "text/javascript; charset=utf-8"),
      ("cache-control", "no-cache"),
      ("etag", js.etag),
    ]),
  )
  if !fresh {
    conn.write(js.body)
  }
}
