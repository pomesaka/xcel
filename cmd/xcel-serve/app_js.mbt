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
/// 最後に送ったスクリプトのファイルの印（更新の時刻と大きさ）と、その中身の ETag。
/// 印が前と同じなら、ファイルを読んでハッシュを取り直さずに ETag を使う（304 の応答を約 4.5ms から縮める）。
/// 鍵は中身のハッシュのままで、印は読み直しを省くためだけに使う。
priv struct AppJsCache {
  mut stamp : (@fs.Timestamp, Int64)?
  mut etag : String
}

///|
fn AppJsCache::new() -> AppJsCache {
  { stamp: None, etag: "", }
}

///|
/// ファイルを読まずに 304 を返してよいか。控えの印（cached）が今の印（now）と同じで、画面の控えが控えの ETag と合うときだけ真。
/// 印が違うか控えが無ければ、中身を読んでハッシュを取り直す。
fn[S : Eq] app_js_skip_read(
  cached : S?,
  now : S,
  etag : String,
  if_none_match : String?,
) -> Bool {
  cached == Some(now) && app_js_fresh(if_none_match, etag)
}

///|
/// GET /app.js。ファイルの印が変わっていれば読み直し（ビルドし直した画面をサーバーの起動し直し無しで使うため）、
/// 中身が画面の控えと同じなら 304 を返す。cache-control は no-cache で、画面は使う前に毎回確かめる
/// （古いスクリプトを使い続けない）。
async fn send_app_js(
  conn : @http.ServerConnection,
  cache : AppJsCache,
  js_path : String,
  if_none_match : String?,
) -> Unit {
  if !@fs.exists(js_path) {
    send_json(
      conn, 404, "{\"error\": \"画面のスクリプトが無い。moon build --target js --release で作る\"}",
    )
    return
  }
  // 印を読んでから中身を読む。読む間に書き換わっても、次の印が控えと違うので読み直す
  let stamp = (@fs.mtime(js_path), @fs.file_size(js_path))
  let body = if app_js_skip_read(cache.stamp, stamp, cache.etag, if_none_match) {
    None
  } else {
    let b = @fs.read_binary(js_path)
    cache.stamp = Some(stamp)
    cache.etag = app_js_etag(b)
    Some(b)
  }
  let fresh = app_js_fresh(if_none_match, cache.etag)
  let (code, reason) = if fresh { (304, "Not Modified") } else { (200, "OK") }
  conn.send_response(
    code,
    reason,
    extra_headers=header_map([
      ("content-type", "text/javascript; charset=utf-8"),
      ("cache-control", "no-cache"),
      ("etag", cache.etag),
    ]),
  )
  if !fresh && body is Some(b) {
    conn.write(b)
  }
}
