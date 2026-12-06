///|
/// 画面のサーバー。`xcel-serve <book.xlsx>` でブックを開き、ブラウザに見せる。
/// `xcel-serve --demo` は手で組み立てた試作のブック（XCEL_DEMO_ROWS、XCEL_DEMO_COLS、XCEL_DEMO_DENSE）。
/// - GET /            画面の HTML（秘密が無いのでトークン無し）
/// - GET /app.js      画面のスクリプト（web/ を js でビルドしたもの）
/// - GET /api/book    ファイル名、絶対パス、版、シートの一覧、ブックの循環参照（State::circular_json）
/// - GET /api/sheet?name=S        シートの形（@view.sheet_layout）
/// - GET /api/cells?name=S&r=R&c=C  塊 (R, C) のセル（@view.grid_chunk）
/// - GET /api/cell?name=S&at=B3   数式バーに出す文字
/// - GET /api/table?name=S&range=A1:F9&header_rows=3:4&key=K  範囲を xwb の表の要素にしたもの（table_reply）
/// - GET /api/events  SSE。セルが変わると change を流す
/// - POST /api/set    本文の JSON のセルを書いて再計算する（edit.mbt の handle_set）
/// - GET /api/changes、POST /api/changes/clear  人の変更の記録
/// - POST /api/save   開いたファイルに上書きする（edit.mbt の save_reply）
/// - コメントとチャネルの口は comments.mbt（comment_route）
/// - 行の挿入と削除の口は rows.mbt（handle_rows）
/// - 範囲の移動の口は moves.mbt（handle_move）
/// - 並べ替えの口は sort.mbt（handle_sort）
/// API はトークン（ヘッダー x-xcel-token か、EventSource のためにクエリの k）を求める。
async fn main {
  let source = match parse_args(@env.args()[1:].to_owned()) {
    Ok(s) => s
    Err(msg) => die(msg)
  }
  let port = @local.port()
  let js_path = match @env.get_env_var("XCEL_WEB_JS") {
    Some(p) => p
    None => "_build/js/release/build/web/web.js"
  }
  // XCEL_TODAY を渡すと、TODAY() はその日、NOW() はその日の 0 時になる
  let now = match @env.get_env_var("XCEL_TODAY") {
    Some(d) =>
      match parse_iso_date(d) {
        Some(n) => n.to_double()
        None =>
          die("XCEL_TODAY は暦にある日を yyyy-mm-dd で書く: " + d)
      }
    None => local_now()
  }
  let token = load_token()
  let t0 = @env.now()
  let (file, opened) = match source {
    Demo =>
      (
        "demo.xlsx",
        Opened::Built(
          demo_book(
            env_int("XCEL_DEMO_ROWS", 1200),
            env_int("XCEL_DEMO_COLS", 700),
          ),
        ),
      )
    Path(path) => {
      let bytes = @fs.read_binary(path) catch {
        e => die("ブックのファイルを読めない: \{e}")
      }
      let book = @xlsx.Book::open(bytes) catch {
        e => die("xlsx として読めない: \{e}")
      }
      (base_name(path), Opened::File(path=@local.resolve(path), book~))
    }
  }
  let t1 = @env.now()
  let state = State::new(file, opened, now)
  let edits = Edits::new()
  let comments = CommentHub::open(opened.path(), local_utc_offset())
  let t2 = @env.now()
  let hosts = ["127.0.0.1:\{port}", "localhost:\{port}"]
  let server = @http.Server(
    @socket.Addr::parse("127.0.0.1:\{port}"),
    reuse_addr=true,
  )
  @stdio.stdout.write(@utf8.encode("http://127.0.0.1:\{port}/#k=\{token}\n"))
  // 速さを比べるための記録。ファイル名や値は出さない
  @stdio.stdout.write(@utf8.encode("open_ms=\{t1 - t0} recalc_ms=\{t2 - t1}\n"))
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
    if comment_route(state, comments, req, path, query, conn) {
      return
    }
    let sheet_of = fn() {
      match query.get("name") {
        Some(n) => state.book.sheet(n)
        None => state.book.sheet_at(0)
      }
    }
    match (req.meth, path) {
      (Get, "/") => send_text(conn, 200, "text/html; charset=utf-8", index_html)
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
      (Get, "/api/book") =>
        send_json(conn, 200, book_reply(state, edits).stringify())
      (Get, "/api/cell") =>
        match
          (
            sheet_of(),
            @core.CellRef::parse(query.get("at").unwrap_or("").to_upper()),
          ) {
          (None, _) =>
            send_json(conn, 404, "{\"error\": \"シートが無い\"}")
          (_, None) =>
            send_json(
              conn, 400, "{\"error\": \"at にセルの番地（B3 など）を渡す\"}",
            )
          (Some(s), Some(at)) =>
            send_json(
              conn,
              200,
              cell_input_json(state, edits, s, at).stringify(),
            )
        }
      (Get, "/api/validate") =>
        match
          (
            sheet_of(),
            @core.CellRef::parse(query.get("at").unwrap_or("").to_upper()),
          ) {
          (None, _) =>
            send_json(conn, 404, "{\"error\": \"シートが無い\"}")
          (_, None) =>
            send_json(
              conn, 400, "{\"error\": \"at にセルの番地（B3 など）を渡す\"}",
            )
          (Some(s), Some(at)) =>
            send_json(
              conn,
              200,
              validate_reply(state, s, at, query.get("input").unwrap_or("")).stringify(),
            )
        }
      (Get, "/api/table") => {
        let (status, j) = table_reply(state.book, sheet_of(), query)
        send_json(conn, status, j.stringify())
      }
      (Get, "/api/find") => {
        let (status, j) = find_reply(state, sheet_of(), query)
        send_json(conn, status, j.stringify())
      }
      (Get, "/api/changes") =>
        send_json(conn, 200, changes_json(state, edits, false).stringify())
      (Post, "/api/changes/clear") => {
        conn.skip_request_body()
        send_json(conn, 200, changes_json(state, edits, true).stringify())
      }
      (Post, "/api/save") => {
        conn.skip_request_body()
        let (status, j) = save_reply(state, edits, comments)
        send_json(conn, status, j.stringify())
      }
      (Get, "/api/sheet") =>
        match sheet_of() {
          Some(s) => send_json(conn, 200, @view.sheet_layout(s).stringify())
          None => send_json(conn, 404, "{\"error\": \"シートが無い\"}")
        }
      (Get, "/api/cells") => {
        let num = fn(key : String) -> Int32? {
          match query.get(key) {
            Some(v) => Some(@string.parse_int(v)) catch { _ => None }
            None => None
          }
        }
        match (sheet_of(), num("r"), num("c")) {
          (None, _, _) =>
            send_json(conn, 404, "{\"error\": \"シートが無い\"}")
          (Some(s), Some(r), Some(c)) =>
            match state.chunk_json(s, r, c) {
              Some(j) => send_json(conn, 200, j.stringify())
              None =>
                send_json(
                  conn, 400, "{\"error\": \"r と c がシートの範囲の外\"}",
                )
            }
          _ =>
            send_json(
              conn, 400, "{\"error\": \"r と c に塊の番号（0 からの整数）を渡す\"}",
            )
        }
      }
      (Get, "/api/range") =>
        match sheet_of() {
          None => send_json(conn, 404, "{\"error\": \"シートが無い\"}")
          Some(s) => {
            let (status, j) = range_reply(
              state,
              edits,
              s,
              query.get("range").unwrap_or(""),
              query.get("base").unwrap_or(""),
            )
            send_json(conn, status, j.stringify())
          }
        }
      (Get, "/api/region") =>
        match sheet_of() {
          None => send_json(conn, 404, "{\"error\": \"シートが無い\"}")
          Some(s) => {
            let (status, j) = region_reply(s, query.get("at").unwrap_or(""))
            send_json(conn, status, j.stringify())
          }
        }
      (Get, "/api/fill-down") =>
        match sheet_of() {
          None => send_json(conn, 404, "{\"error\": \"シートが無い\"}")
          Some(s) => {
            let (status, j) = fill_down_reply(
              s,
              query.get("range").unwrap_or(""),
            )
            send_json(conn, status, j.stringify())
          }
        }
      (Get, "/api/edge") =>
        match sheet_of() {
          None => send_json(conn, 404, "{\"error\": \"シートが無い\"}")
          Some(s) => {
            let (status, j) = edge_reply(
              s,
              query.get("at").unwrap_or(""),
              query.get("dir").unwrap_or(""),
            )
            send_json(conn, status, j.stringify())
          }
        }
      (Get, "/api/events") => state.subscribe(conn)
      (Post, "/api/set") => {
        let body = @utf8.decode(conn.read_all()) catch {
          _ => {
            send_json(
              conn, 400, "{\"error\": \"本文を UTF-8 で読めない\"}",
            )
            return
          }
        }
        let (status, reply, changed) = handle_set(state, edits, body)
        // 先に流してから返事を書く。返事を受けた書き手が続けて読んでも、画面と同じ版を見る
        if changed {
          state.broadcast("event: change\ndata: " + reply.stringify() + "\n\n")
        }
        send_json(conn, status, reply.stringify())
      }
      (Post, "/api/sheets/add" | "/api/sheets/rename" | "/api/sheets/delete") => {
        let body = @utf8.decode(conn.read_all()) catch {
          _ => {
            send_json(
              conn, 400, "{\"error\": \"本文を UTF-8 で読めない\"}",
            )
            return
          }
        }
        // 口はこの match で 3 つに絞っている
        guard @view.sheet_route(path) is Some(op) else {
          send_json(conn, 404, "{\"error\": \"無い\"}")
          return
        }
        let (status, reply, changed) = handle_sheet(
          state,
          edits,
          comments.comments,
          op,
          body,
        )
        // /api/set と同じく、先に流してから返事を書く。画面は /api/book（シートの並び）を取り直す
        if changed {
          state.broadcast("event: sheets\ndata: " + reply.stringify() + "\n\n")
        }
        send_json(conn, status, reply.stringify())
        // 消したシートのコメントのうち、保存の後に足したものをファイルから除く。ほかはディスクの名前で書くので変わらない
        if changed {
          comments.save(state.unsaved_edits()) catch {
            e =>
              eprintln(
                "xcel-serve: シートの編集の後にコメントのファイルを書けない: \{e}",
              )
          }
        }
      }
      (Post, "/api/merge" | "/api/unmerge") => {
        let body = @utf8.decode(conn.read_all()) catch {
          _ => {
            send_json(
              conn, 400, "{\"error\": \"本文を UTF-8 で読めない\"}",
            )
            return
          }
        }
        // 口はこの match で 2 つに絞っている
        guard @view.merge_route(path) is Some(op) else {
          send_json(conn, 404, "{\"error\": \"無い\"}")
          return
        }
        let (status, reply, changed) = handle_merge(state, edits, op, body)
        // /api/set と同じく、先に流してから返事を書く
        if changed {
          state.broadcast(merge_event(reply, op))
        }
        send_json(conn, status, reply.stringify())
      }
      (Post, "/api/validations" | "/api/cf") => {
        let body = @utf8.decode(conn.read_all()) catch {
          _ => {
            send_json(
              conn, 400, "{\"error\": \"本文を UTF-8 で読めない\"}",
            )
            return
          }
        }
        // 口はこの match で 2 つに絞っている
        guard @view.rule_route(path) is Some(op) else {
          send_json(conn, 404, "{\"error\": \"無い\"}")
          return
        }
        let (status, reply, changed) = handle_rules(state, edits, op, body)
        // /api/set と同じく、先に流してから返事を書く
        if changed {
          state.broadcast("event: rules\ndata: " + reply.stringify() + "\n\n")
        }
        send_json(conn, status, reply.stringify())
      }
      (Post, "/api/rows/height" | "/api/cols/width") => {
        let body = @utf8.decode(conn.read_all()) catch {
          _ => {
            send_json(
              conn, 400, "{\"error\": \"本文を UTF-8 で読めない\"}",
            )
            return
          }
        }
        // 口はこの match で 2 つに絞っている
        guard @view.size_route(path) is Some(axis) else {
          send_json(conn, 404, "{\"error\": \"無い\"}")
          return
        }
        let (status, reply, changed) = handle_size(state, edits, axis, body)
        // /api/set と同じく、先に流してから返事を書く
        if changed {
          state.broadcast("event: size\ndata: " + reply.stringify() + "\n\n")
        }
        send_json(conn, status, reply.stringify())
      }
      (Post, "/api/rows/hidden" | "/api/cols/hidden") => {
        let body = @utf8.decode(conn.read_all()) catch {
          _ => {
            send_json(
              conn, 400, "{\"error\": \"本文を UTF-8 で読めない\"}",
            )
            return
          }
        }
        // 口はこの match で 2 つに絞っている
        guard @view.hidden_route(path) is Some(axis) else {
          send_json(conn, 404, "{\"error\": \"無い\"}")
          return
        }
        let (status, reply, changed) = handle_hidden(state, edits, axis, body)
        // /api/set と同じく、先に流してから返事を書く
        if changed {
          state.broadcast("event: hidden\ndata: " + reply.stringify() + "\n\n")
        }
        send_json(conn, status, reply.stringify())
      }
      (Post, "/api/autofilter") => {
        let body = @utf8.decode(conn.read_all()) catch {
          _ => {
            send_json(
              conn, 400, "{\"error\": \"本文を UTF-8 で読めない\"}",
            )
            return
          }
        }
        let (status, reply, changed) = handle_autofilter(state, edits, body)
        // /api/set と同じく、先に流してから返事を書く
        if changed {
          state.broadcast(
            "event: autofilter\ndata: " + reply.stringify() + "\n\n",
          )
        }
        send_json(conn, status, reply.stringify())
      }
      (Post, "/api/format") => {
        let body = @utf8.decode(conn.read_all()) catch {
          _ => {
            send_json(
              conn, 400, "{\"error\": \"本文を UTF-8 で読めない\"}",
            )
            return
          }
        }
        let (status, reply, changed) = handle_format(state, edits, body)
        // /api/set と同じく、先に流してから返事を書く
        if changed {
          state.broadcast("event: format\ndata: " + reply.stringify() + "\n\n")
        }
        send_json(conn, status, reply.stringify())
      }
      (
        Post,
        "/api/rows/insert"
        | "/api/rows/delete"
        | "/api/cols/insert"
        | "/api/cols/delete",
      ) => {
        let body = @utf8.decode(conn.read_all()) catch {
          _ => {
            send_json(
              conn, 400, "{\"error\": \"本文を UTF-8 で読めない\"}",
            )
            return
          }
        }
        // 口はこの match で 4 つに絞っている
        guard @view.line_edit_route(path) is Some(make) else {
          send_json(conn, 404, "{\"error\": \"無い\"}")
          return
        }
        let (status, reply, changed) = handle_rows(
          state,
          edits,
          comments.comments,
          make,
          body,
        )
        // /api/set と同じく、先に流してから返事を書く
        if changed {
          state.broadcast("event: rows\ndata: " + reply.stringify() + "\n\n")
        }
        send_json(conn, status, reply.stringify())
        // 範囲が全部消えたコメントをファイルから除く。ずらしたコメントは、ディスクの xlsx の番地で書くので変わらない
        if changed {
          comments.save(state.unsaved_edits()) catch {
            e =>
              eprintln(
                "xcel-serve: 行の編集の後にコメントのファイルを書けない: \{e}",
              )
          }
        }
      }
      (Post, "/api/move") => {
        let body = @utf8.decode(conn.read_all()) catch {
          _ => {
            send_json(
              conn, 400, "{\"error\": \"本文を UTF-8 で読めない\"}",
            )
            return
          }
        }
        let (status, reply, changed) = handle_move(
          state,
          edits,
          comments.comments,
          body,
        )
        // /api/set と同じく、先に流してから返事を書く
        if changed {
          state.broadcast("event: move\ndata: " + reply.stringify() + "\n\n")
        }
        send_json(conn, status, reply.stringify())
        // 動いたコメントの今の番地を書く。ファイルの番地（ディスクの xlsx の番地）は変わらない
        if changed {
          comments.save(state.unsaved_edits()) catch {
            e =>
              eprintln(
                "xcel-serve: 範囲の移動の後にコメントのファイルを書けない: \{e}",
              )
          }
        }
      }
      (Post, "/api/sort") => {
        let body = @utf8.decode(conn.read_all()) catch {
          _ => {
            send_json(
              conn, 400, "{\"error\": \"本文を UTF-8 で読めない\"}",
            )
            return
          }
        }
        let (status, reply, changed) = handle_sort(
          state,
          edits,
          comments.comments,
          body,
        )
        // /api/set と同じく、先に流してから返事を書く
        if changed {
          state.broadcast("event: sort\ndata: " + reply.stringify() + "\n\n")
        }
        send_json(conn, status, reply.stringify())
        // 動いたコメントの今の番地を書く。ファイルの番地（ディスクの xlsx の番地）は変わらない
        if changed {
          comments.save(state.unsaved_edits()) catch {
            e =>
              eprintln(
                "xcel-serve: 並べ替えの後にコメントのファイルを書けない: \{e}",
              )
          }
        }
      }
      _ => send_json(conn, 404, "{\"error\": \"無い\"}")
    }
  })
}

///|
/// 起動を断る。CLI と同じく、標準エラーに {"error": …} を書き、終了コード 1 で終わる。
async fn[T] die(msg : String) -> T {
  @stdio.stderr.write(
    @utf8.encode("{\"error\": " + Json::string(msg).stringify() + "}\n"),
  )
  @env.exit(1)
}

///|
/// 開くブック。
priv enum Source {
  Demo
  Path(String)
}

///|
/// 引数はブックのパス 1 つか --demo だけ。余った引数と知らないフラグは断る。
fn parse_args(args : Array[String]) -> Result[Source, String] {
  match args {
    ["--demo"] => Ok(Demo)
    [a] if a.has_prefix("-") => Err("知らないフラグ: " + a)
    [path] => Ok(Path(path))
    [] =>
      Err("開く .xlsx のパスを渡す（試作のブックは --demo）")
    _ => Err("引数が多い。ブックのパスを 1 つだけ渡す")
  }
}

///|
/// パスの最後の部分。
fn base_name(path : String) -> String {
  match path.rev_find("/") {
    Some(i) => path[i + 1:].to_owned()
    None => path
  }
}

///|
/// `yyyy-mm-dd` を 1900 年基準のシリアル値に。読めない日付と、暦に無い日付は None。
fn parse_iso_date(s : String) -> Int32? {
  let parts = s.split("-").collect()
  guard parts.length() == 3 else { return None }
  let n = fn(p : StringView) -> Int32? {
    Some(@string.parse_int(p.to_owned())) catch {
      _ => None
    }
  }
  match (n(parts[0]), n(parts[1]), n(parts[2])) {
    (Some(y), Some(m), Some(d)) =>
      // date_to_serial は 2 月 30 日のような日を翌月へ繰り越すので、戻して同じ日かを確かめる
      match @core.date_to_serial(y, m, d) {
        Some(n) =>
          match @core.serial_to_date(n) {
            Some(back) if back.year == y && back.month == m && back.day == d =>
              Some(n)
            _ => None
          }
        None => None
      }
    _ => None
  }
}

///|
/// 手元の時間帯での今の日付と時刻のシリアル値。TODAY() と NOW() を Excel と同じ時刻にするため、
/// UTC でなく date コマンドの日付と時刻を使う。
async fn local_now() -> Double {
  let mut text = ""
  @async.with_task_group(async fn(g) {
    let child = @process.spawn(
      g,
      "/bin/date",
      ["+%Y-%m-%d %H %M %S"],
      stdout=Collect,
    )
    defer child.stdout.close()
    text = child.stdout.text.read_all()
  })
  let bad = "今日の日付を読めない。XCEL_TODAY=yyyy-mm-dd で渡す: " +
    text
  guard text.trim().split(" ").to_array() is [d, h, mi, s] &&
    parse_iso_date(d.to_owned()) is Some(day) else {
    die(bad)
  }
  let int = (v : StringView) => {
    @string.parse_int(v, radix=10) catch {
      _ => die(bad)
    }
  }
  day.to_double() + @core.time_to_fraction(int(h), int(mi), int(s).to_double())
}

///|
/// 手元の時刻帯の UTC からのずれ（秒）。コメントのやりとりの時刻に付ける。local_now と同じく date コマンドに聞く。
async fn local_utc_offset() -> Int32 {
  let mut text = ""
  @async.with_task_group(async fn(g) {
    let child = @process.spawn(g, "/bin/date", ["+%z"], stdout=Collect)
    defer child.stdout.close()
    text = child.stdout.text.read_all()
  })
  match parse_utc_offset(text.trim().to_owned()) {
    Some(n) => n
    None => die("手元の時刻帯を読めない: " + text)
  }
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

///|
/// GET /api/table の返事（状態, 本文）。書き込みの入った今の値で、`xcel table --as xwb` と同じ形を返す。
/// range、header_rows（`3` か `3:4`、1 から数える）、key は省ける。省いたときの決めは `xcel table` と同じ。
fn table_reply(
  wb : @core.Workbook,
  sheet : @core.Sheet?,
  query : Map[String, String],
) -> (Int32, Json) {
  let bad = (msg : String) => (400, ({ "error": Json::string(msg) } : Json))
  guard sheet is Some(sheet) else {
    return (404, { "error": "シートが無い" })
  }
  let range = match query.get("range") {
    None => None
    Some(r) =>
      match @core.Range::parse(r.to_upper()) {
        Some(r) => Some(r)
        None => return bad("range に範囲（A1:F9 など）を渡す")
      }
  }
  let header = match query.get("header_rows") {
    None => None
    Some(h) =>
      match @view.HeaderRows::parse(h) {
        Ok(h) => Some(h)
        Err(BadRow(t)) =>
          return bad(
            "header_rows の \{t} は 1 から数える行の番号でない",
          )
        Err(Reversed) =>
          return bad(
            "header_rows の始まりの行が終わりの行より後",
          )
      }
  }
  match @view.text_table(wb, sheet, header?, range?, key?=query.get("key")) {
    Ok(t) => (200, t.to_xwb_json())
    Err(KeyNotFound(k, _)) => bad("見出しに \{k} が無い")
    Err(AmbiguousKey(k, _, hits)) =>
      bad(
        "key の \{k} が 2 つ以上の見出しに当たる: \{hits.join(", ")}",
      )
    Err(NoHeaderRow) =>
      bad(
        "見出しの行を決められない（範囲に値のあるセルが無い）",
      )
    Err(BadHeaderRows(h)) =>
      bad("見出しの段 \{h.first + 1}:\{h.last + 1} が読めない")
    Err(SheetNotFound(_, _)) => (404, { "error": "シートが無い" })
  }
}
