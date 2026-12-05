///|
/// 画面の試作のサーバー。xlsx の読み込みが入るまでは、手で組み立てたブックを返す。
/// - GET /            画面の HTML（秘密が無いのでトークン無し）
/// - GET /app.js      画面のスクリプト（web/ を js でビルドしたもの）
/// - GET /api/sheet   シートを JSON で（@view.sheet_grid の形）
/// - GET /api/events  SSE。セルが変わると change を流す
/// - POST /api/set?at=A1&v=文字  1 つのセルを書き換える（書き込みはここを通る形の骨組み）
/// API はトークン（ヘッダー x-xcel-token か、EventSource のためにクエリの k）を求める。
async fn main {
  let port = match @env.get_env_var("XCEL_PORT") {
    Some(p) => @string.parse_int(p) catch { _ => 4848 }
    None => 4848
  }
  let js_path = match @env.get_env_var("XCEL_WEB_JS") {
    Some(p) => p
    None => "_build/js/release/build/web/web.js"
  }
  let rows = env_int("XCEL_DEMO_ROWS", 1200)
  let cols = env_int("XCEL_DEMO_COLS", 700)
  let token = load_token()
  let state = State::new(demo_book(rows, cols))
  let hosts = ["127.0.0.1:\{port}", "localhost:\{port}"]
  let server = @http.Server(
    @socket.Addr::parse("127.0.0.1:\{port}"),
    reuse_addr=true,
  )
  @stdio.stdout.write(@utf8.encode("http://127.0.0.1:\{port}/#k=\{token}\n"))
  server.run_forever(allow_failure=true, async fn(req, conn) {
    // WHY Host と Origin を見る: ほかのサイトのページが、ブラウザ越しにこのサーバーを使えないようにする（xwb と同じ）
    let host = req.headers.get("host").unwrap_or("")
    let origin_ok = match req.headers.get("origin") {
      Some(o) =>
        hosts.contains(
          if o.has_prefix("http://") {
            o[7:].to_owned()
          } else {
            o
          },
        )
      None => true
    }
    if !hosts.contains(host) || !origin_ok {
      send_json(
        conn, 403, "{\"error\": \"この接続元からは使えない\"}",
      )
      return
    }
    let (path, query) = split_query(req.path)
    if path.has_prefix("/api/") {
      let given = match req.headers.get("x-xcel-token") {
        Some(t) => t
        None => query.get("k").unwrap_or("")
      }
      if !same_token(given, token) {
        send_json(
          conn, 401, "{\"error\": \"トークンが合わない。表示された URL で開き直す\"}",
        )
        return
      }
    }
    match (req.meth, path) {
      (Get, "/") => send_text(conn, 200, "text/html; charset=utf-8", INDEX_HTML)
      (Get, "/app.js") =>
        if @fs.exists(js_path) {
          send_text(
            conn,
            200,
            "text/javascript; charset=utf-8",
            @fs.read_text(js_path),
          )
        } else {
          send_json(
            conn, 404, "{\"error\": \"画面のスクリプトが無い。moon build --target js --release で作る\"}",
          )
        }
      (Get, "/api/sheet") => {
        let wb = state.book
        let sheet = match query.get("name") {
          Some(n) => wb.sheet(n)
          None => wb.sheet_at(0)
        }
        match sheet {
          Some(s) =>
            send_json(
              conn,
              200,
              @view.sheet_grid(wb, s, demo_colors()).stringify(),
            )
          None => send_json(conn, 404, "{\"error\": \"シートが無い\"}")
        }
      }
      (Get, "/api/events") => state.subscribe(conn)
      (Post, "/api/set") => {
        conn.skip_request_body()
        match
          state.set(query.get("at").unwrap_or(""), query.get("v").unwrap_or("")) {
          Ok(change) => send_json(conn, 200, change)
          Err(e) =>
            send_json(
              conn,
              400,
              "{\"error\": " + Json::string(e).stringify() + "}",
            )
        }
      }
      _ => send_json(conn, 404, "{\"error\": \"無い\"}")
    }
  })
}

///|
fn env_int(name : String, default : Int32) -> Int32 {
  match @env.get_env_var(name) {
    Some(v) => @string.parse_int(v) catch { _ => default }
    None => default
  }
}

///|
/// パスとクエリを分ける。クエリの値は %xx と + を戻す。
fn split_query(raw : String) -> (String, Map[String, String]) {
  let q : Map[String, String] = Map([])
  guard raw.find("?") is Some(i) else { return (raw, q) }
  for part in raw[i + 1:].split("&") {
    match part.find("=") {
      Some(j) =>
        q.set(decode(part[:j].to_owned()), decode(part[j + 1:].to_owned()))
      None => q.set(decode(part.to_owned()), "")
    }
  }
  (raw[:i].to_owned(), q)
}

///|
fn decode(s : String) -> String {
  let bytes : Array[Byte] = []
  let src = @utf8.encode(s)
  let mut i = 0
  while i < src.length() {
    let b = src[i]
    if b == b'%' && i + 2 < src.length() {
      match (hex(src[i + 1]), hex(src[i + 2])) {
        (Some(h), Some(l)) => {
          bytes.push((h * 16 + l).to_byte())
          i = i + 3
          continue
        }
        _ => ()
      }
    }
    bytes.push(if b == b'+' { b' ' } else { b })
    i = i + 1
  }
  @utf8.decode_lossy(Bytes::from_array(bytes))
}

///|
fn hex(b : Byte) -> Int32? {
  let c = b.to_int()
  if c >= 48 && c <= 57 {
    Some(c - 48)
  } else if c >= 97 && c <= 102 {
    Some(c - 87)
  } else if c >= 65 && c <= 70 {
    Some(c - 55)
  } else {
    None
  }
}

///|
async fn send_text(
  conn : @http.ServerConnection,
  status : Int32,
  content_type : String,
  body : String,
) -> Unit {
  conn.send_response(
    status,
    if status == 200 {
      "OK"
    } else {
      "Error"
    },
    extra_headers=header_map([
      ("content-type", content_type),
      ("cache-control", "no-store"),
    ]),
  )
  conn.write(@utf8.encode(body))
}

///|
async fn send_json(
  conn : @http.ServerConnection,
  status : Int32,
  body : String,
) -> Unit {
  send_text(conn, status, "application/json; charset=utf-8", body)
}
