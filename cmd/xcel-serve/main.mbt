///|
/// 画面のサーバー。`xcel-serve <book.xlsx>` でブックを開き、ブラウザに見せる。
/// `xcel-serve --demo` は手で組み立てた試作のブック（XCEL_DEMO_ROWS、XCEL_DEMO_COLS、XCEL_DEMO_DENSE）。
/// - GET /            画面の HTML（秘密が無いのでトークン無し）
/// - GET /app.js      画面のスクリプト（web/ を js でビルドしたもの）
/// - GET /api/book    ファイル名、絶対パス、版、シートの一覧、ブックの循環参照（State::circular_json）
/// - GET /api/sheet?name=S        シートの形（@view.sheet_layout）
/// - GET /api/cells?name=S&r=R&c=C  塊 (R, C) のセル（@view.grid_chunk）
/// - GET /api/cell?name=S&at=B3   数式バーに出す文字
/// - POST /api/read  読むコマンド（xcel read、table、cf など）の問いに、今の値で答える（read.mbt の read_reply）
/// - GET /api/events  SSE。セルが変わると change を流す
/// - POST /api/set    本文の JSON のセルを書いて再計算する（edit.mbt の handle_set）
/// - GET /api/changes、POST /api/changes/clear  人の変更の記録
/// - GET /api/agent-changes、POST /api/agent-changes/clear  エージェントの変更の記録（画面の一覧。clear は「一覧を空にする」で、
///   開いている画面へ event: agent-seen を流す）
/// - POST /api/save   開いたファイルに上書きする（edit.mbt の save_reply）
/// - コメントとチャネルの口は comments.mbt（comment_route）
/// - 行と列の挿入と削除の口は lines.mbt（handle_rows）、セルの挿入と削除の口も同じ所（handle_cells）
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
    // 書いた画面の名乗り（画面が x-xcel-client で送る。CLI は送らないので空）。版を上げる event の data に付け、画面が
    // 自分の書き込みか、ほかの書き手（CLI か、ほかの画面）の書き込みかを見分ける。
    // WHY 本文の client と別に持つ: 本文の client は人の変更の記録（changes）に入れる口（set、move、sort）だけが持つ。
    // 光らせる判定は、記録しない書き込み（書式、大きさなど）も含む全部の口に要るので、口ごとの本文でなくヘッダーで受ける。
    // 画面は同じ App.client を両方に入れる
    let client = req.headers.get("x-xcel-client").unwrap_or("")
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
      (Post, "/api/read") => {
        let body = @utf8.decode(conn.read_all()) catch {
          _ => {
            send_json(
              conn, 400, "{\"error\": \"本文を UTF-8 で読めない\"}",
            )
            return
          }
        }
        let (status, j) = read_reply(state, edits, body)
        send_json(conn, status, j.stringify())
      }
      (Get, "/api/find") => {
        let (status, j) = find_reply(state, sheet_of(), query)
        send_json(conn, status, j.stringify())
      }
      (Get, "/api/changes") =>
        send_json(
          conn,
          200,
          changes_json(state, edits, edits.human, false).stringify(),
        )
      (Post, "/api/changes/clear") => {
        conn.skip_request_body()
        send_json(
          conn,
          200,
          changes_json(state, edits, edits.human, true).stringify(),
        )
      }
      (Get, "/api/agent-changes") =>
        send_json(
          conn,
          200,
          changes_json(state, edits, edits.agent, false).stringify(),
        )
      (Post, "/api/agent-changes/clear") => {
        conn.skip_request_body()
        let reply = changes_json(state, edits, edits.agent, true)
        // ほかに開いている画面の帯の件数も 0 にする（版は上げない）
        state.broadcast("event: agent-seen\ndata: {\"agent_writes\":0}\n\n")
        send_json(conn, 200, reply.stringify())
      }
      (Post, "/api/save") => {
        conn.skip_request_body()
        let before = edits.saved_version
        let (status, j) = save_reply(state, edits, comments)
        // xlsx を書けたら（後でコメントのファイルに失敗して 500 でも）、開いている画面の「保存していない」の印を消す。
        // CLI の xcel save も画面の保存もここを通る
        if edits.saved_version != before {
          let saved : Json = {
            "version": Json::number(edits.version.to_double()),
            "saved_version": Json::number(edits.saved_version.to_double()),
          }
          state.broadcast("event: saved\ndata: " + saved.stringify() + "\n\n")
        }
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
            match state.chunk_json(s, r, c, edits.version) {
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
          state.broadcast_change(edits, "change", reply, client)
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
          state.broadcast_change(edits, "sheets", reply, client)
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
          state.broadcast_change(edits, "merge", merge_data(reply, op), client)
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
          state.broadcast_change(edits, "rules", reply, client)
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
          state.broadcast_change(edits, "size", reply, client)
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
          state.broadcast_change(edits, "hidden", reply, client)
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
          state.broadcast_change(edits, "autofilter", reply, client)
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
          state.broadcast_change(edits, "format", reply, client)
        }
        send_json(conn, status, reply.stringify())
      }
      (
        Post,
        "/api/rows/insert"
        | "/api/rows/delete"
        | "/api/cols/insert"
        | "/api/cols/delete"
        | "/api/cells/insert"
        | "/api/cells/delete",
      ) => {
        let body = @utf8.decode(conn.read_all()) catch {
          _ => {
            send_json(
              conn, 400, "{\"error\": \"本文を UTF-8 で読めない\"}",
            )
            return
          }
        }
        // 口はこの match で 6 つに絞っている
        let (status, reply, changed) = if path.has_prefix("/api/cells/") {
          handle_cells(
            state,
            edits,
            comments.comments,
            path == @view.cells_edit_path(true),
            body,
            client~,
          )
        } else {
          guard @view.line_edit_route(path) is Some(make) else {
            send_json(conn, 404, "{\"error\": \"無い\"}")
            return
          }
          handle_rows(state, edits, comments.comments, make, body, client~)
        }
        // /api/set と同じく、先に流してから返事を書く
        if changed {
          state.broadcast_change(edits, "rows", reply, client)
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
          state.broadcast_change(edits, "move", reply, client)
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
          state.broadcast_change(edits, "sort", reply, client)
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
