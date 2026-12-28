///|
/// 画面のサーバー。`xcel-serve <book.xlsx>` でブックを開き、ブラウザに見せる。
/// `xcel-serve --demo` は手で組み立てた試作のブック（XCEL_DEMO_ROWS、XCEL_DEMO_COLS、XCEL_DEMO_DENSE）。
/// - GET /            画面の HTML（秘密が無いのでトークン無し）
/// - GET /app.js      画面のスクリプト（web/ を js でビルドしたもの。起動したときに読んだもの。ETag が合えば 304。app_js.mbt）
/// - GET /api/book    ファイル名、絶対パス、版、シートの一覧、ブックの循環参照（State::circular_json）
/// - GET /api/sheet?name=S        シートの形（@view.SheetShape）
/// - GET /api/cells?name=S&r=R&c=C  塊 (R, C) のセル（@view.grid_chunk）
/// - GET /api/cell?name=S&at=B3   数式バーに出す文字
/// - POST /api/read  読むコマンド（xcel read、table、cf など）の問いに、今の値で答える（read.mbt の read_reply）
/// - GET /api/events  SSE。セルが変わると change を流す
/// - POST /api/set    本文の JSON のセルを書いて再計算する（edit.mbt の handle_set）
/// - GET /api/changes、POST /api/changes/clear  人の変更の記録
/// - GET /api/agent-changes、POST /api/agent-changes/clear  エージェントの変更の記録（画面の一覧。clear は「一覧を空にする」で、
///   開いている画面へ event: agent-seen を流す）
/// - POST /api/save   開いたファイルに上書きする（edit.mbt の save_reply）
/// - コメントとチャネルの口は comments.mbt（open_channel、send_channels、send_comments、write_comment）
/// - 行と列の挿入と削除の口は lines.mbt（handle_rows）、セルの挿入と削除の口も同じ所（handle_cells）
/// - 範囲の移動の口は moves.mbt（handle_move）
/// - 並べ替えの口は sort.mbt（handle_sort）
/// - シートの口は sheets.mbt（handle_sheet）。番地のずれる編集とシートの編集の口は、どれも route_edit で読み、流し、返す
/// API はトークン（ヘッダー x-xcel-token か、EventSource のためにクエリの k）を求める。
async fn main {
  let source = match parse_args(@env.args()[1:].to_owned()) {
    Ok(s) => s
    Err(msg) => die(msg)
  }
  // ビルドの印は、何よりも先に読む。ブックを開く数秒の間に scripts/install.sh が入れ替えると、古い中身で動くのに
  // 新しい印を名乗り、CLI が書き込みを送ってしまう
  let build = @local.own_build()
  let port = match @local.port() {
    Ok(p) => p
    Err(msg) => die(msg)
  }
  let js_path = match @env.get_env_var("XCEL_WEB_JS") {
    Some(p) => p
    None => "_build/js/release/build/web/web.js"
  }
  // HTML（バイナリに埋めたもの）と同じ時に揃えるため、起動したときに 1 回だけ読む（AppJs）
  let app_js = match AppJs::load(js_path) {
    Ok(js) => Some(js)
    Err(msg) => {
      @stdio.stderr.write(@utf8.encode(msg + "\n"))
      None
    }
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
  let opened = match source {
    Demo =>
      Opened::Built(
        demo_book(
          env_int("XCEL_DEMO_ROWS", 1200),
          env_int("XCEL_DEMO_COLS", 700),
        ),
      )
    Path(path) => {
      let resolved = @local.resolve(path)
      // 大きなブックは開くのに時間がかかるので、読む前に断る。2 台を同時に起動しても、ブックのロックを取れるのは
      // 1 台だけ。サーバーに聞く（refuse_if_open）のは、断りの文にポートを入れるためと、ロックを持たない前の版の
      // サーバーを数えるため
      let hold = match @local.locks_dir() {
        Some(dir) =>
          match (Ok(@local.hold_book(dir, resolved)) catch { e => Err(e) }) {
            Ok(Some(f)) => Some((dir, f))
            Err(e) =>
              die("ブックのロックを \{dir} に取れない: \{e}")
            Ok(None) => {
              refuse_if_open(resolved, token)
              die(
                "\{resolved} は、起動の途中のほかの xcel-serve が開いている。そのサーバーを使うか、止めてから起動する",
              )
            }
          }
        None => None
      }
      refuse_if_open(resolved, token)
      let bytes = @fs.read_binary(path) catch {
        e => die("ブックのファイルを読めない: \{e}")
      }
      let book = @xlsx.Book::open(bytes) catch {
        e => die("xlsx として読めない: \{e}")
      }
      Opened::File(place=BookPlace::at(resolved, hold~), book~)
    }
  }
  // 表示の形式の地域は、CLI がファイルを読むときと同じ手元の環境で決める
  opened.workbook().styles.set_locale(@local.locale())
  let t1 = @env.now()
  let state = State::new(opened, now, build~)
  let edits = Edits::new()
  let shots = ShotTickets::new()
  let comments = CommentHub::open(opened.place(), local_utc_offset())
  let t2 = @env.now()
  let hosts = ["127.0.0.1:\{port}", "localhost:\{port}"]
  let server = @http.Server(
    @socket.Addr::parse("127.0.0.1:\{port}"),
    reuse_addr=true,
  )
  // 動いているサーバーの記録。チャネルは、これで XCEL_PORT の違うサーバーにもつなぐ。SIGINT、SIGTERM、SIGHUP では
  // 取り消しで defer が走って消える（moonbitlang/async の set_global_cancellation_signals の既定。1.0.0-rc1、
  // scripts/channel-e2e.py が SIGTERM で確かめる）。SIGKILL で残った記録は、チャネルが PID で見分けて読まない。
  // その PID がほかのプロセスに使い回されると、次にこのポートで起動するまで、チャネルはつながらないログを出し続ける
  // 名前の変更（BookPlace::rename）は、この記録の book も書き直す
  let record = match @local.servers_dir() {
    Some(dir) => {
      if opened.place() is Some(place) {
        place.record = Some((dir, port))
      }
      Some(@local.register_server(dir, port, opened.path()))
    }
    None => None
  }
  defer (if record is Some(p) { @fs.remove(p, allow_missing=true) })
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
    // ブックのフォルダの .md と .html（files.mbt）。新しいタブで開くので、トークンは cookie でも受ける
    if path.strip_prefix(files_prefix) is Some(raw) {
      let given = match req.headers.get("x-xcel-token") {
        Some(t) => t
        None =>
          req.headers
          .get("cookie")
          .bind(c => cookie_value(c, files_cookie(port)))
          .unwrap_or("")
      }
      if !(req.meth is Get) {
        send_json(conn, 404, "{\"error\": \"無い\"}")
      } else if !same_token(given, token) {
        send_text(
          conn, 401, "text/plain; charset=utf-8", "トークンが合わない。xcel の画面を開き直してから、もう一度リンクを押す",
        )
      } else {
        send_book_file(conn, state.opened.dir(), raw.to_owned())
      }
      return
    }
    let verb : @view.Method? = match req.meth {
      Get => Some(Get)
      Post => Some(Post)
      _ => None
    }
    // 名乗った文字（トークンか、撮影の印の id）と、それがトークンだったか。印は撮影のページの口だけを通す（shot.mbt）
    let mut credential = ""
    let mut by_token = true
    if @view.is_api_path(path) {
      credential = match req.headers.get("x-xcel-token") {
        Some(t) => t
        None => query.get("k").unwrap_or("")
      }
      if !same_token(credential, token) {
        let shot_ok = verb.bind(v => @view.Route::parse(v, path)) is Some(r) &&
          shots.admit(credential, r, query.get("name"), @env.now()) is Some(_)
        if !shot_ok {
          send_json(
            conn, 401, "{\"error\": \"トークンが合わない。表示された URL で開き直す\"}",
          )
          return
        }
        by_token = false
      }
    }
    // 書き手。画面は x-xcel-client で名乗り、CLI は名乗らない。書いたセルをどちらの変更の記録に入れるかと、版を上げる
    // event の data の client（画面が自分の書き込みか、ほかの書き手の書き込みかを見分ける）を、これだけで決める。
    // WHY ヘッダーで受ける: 光らせる判定は、記録しない書き込み（書式、大きさなど）も含む全部の口に要る。本文には書き手を持たない
    let writer = Writer::of_header(req.headers.get("x-xcel-client"))
    match (req.meth, path) {
      (Get, "/") => {
        send_text(conn, 200, "text/html; charset=utf-8", index_html)
        return
      }
      (Get, p) if p == @view.shot_page_path => {
        send_text(conn, 200, "text/html; charset=utf-8", shot_html)
        return
      }
      (Get, "/app.js") => {
        send_app_js(conn, app_js, req.headers.get("if-none-match"))
        return
      }
      _ => ()
    }
    // メソッドだけが違う口も、知らない path と同じ 404
    guard verb.bind(v => @view.Route::parse(v, path)) is Some(route) else {
      send_json(conn, 404, "{\"error\": \"無い\"}")
      return
    }
    let sheet_of = fn() {
      match query.get("name") {
        Some(n) => state.book.sheet(n)
        None => state.book.sheet_at(0)
      }
    }
    match route {
      // 画面が開いて最初に取る口なので、ここで /files/ のトークンの cookie を付ける
      Book =>
        send_text(
          conn,
          200,
          "application/json; charset=utf-8",
          book_reply(state, edits).to_json().stringify(),
          extra=[("set-cookie", files_set_cookie(port, token))],
        )
      Cell =>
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
      Validate =>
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
      Read => {
        guard read_text(conn) is Some(body) else { return }
        let (status, j) = read_reply(state, edits, body)
        send_json(conn, status, j.stringify())
      }
      Find => {
        let (status, j) = find_reply(state, sheet_of(), query)
        send_json(conn, status, j.stringify())
      }
      Changes =>
        send_json(
          conn,
          200,
          changes_reply(state, edits, edits.human, false).to_json().stringify(),
        )
      ChangesClear => {
        conn.skip_request_body()
        send_json(
          conn,
          200,
          changes_reply(state, edits, edits.human, true).to_json().stringify(),
        )
      }
      AgentChanges =>
        send_json(
          conn,
          200,
          changes_reply(state, edits, edits.agent, false).to_json().stringify(),
        )
      AgentChangesClear => {
        conn.skip_request_body()
        let reply = changes_reply(state, edits, edits.agent, true).to_json()
        // ほかに開いている画面の帯の件数も 0 にする（版は上げない）
        state.broadcast(@view.SseEvent::AgentSeen.frame({ "agent_writes": 0 }))
        send_json(conn, 200, reply.stringify())
      }
      Save => {
        conn.skip_request_body()
        let before = edits.version.saved
        let (status, j) = save_reply(state, edits, comments)
        // xlsx を書けたら（後でコメントのファイルに失敗して 500 でも）、開いている画面の「保存していない」の印を消す。
        // CLI の xcel save も画面の保存もここを通る
        if edits.version.saved != before {
          let saved : @view.SavedEvent = {
            version: edits.version.now,
            saved_version: edits.version.saved,
          }
          state.broadcast(@view.SseEvent::Saved.frame(saved.to_json()))
        }
        send_json(conn, status, j.stringify())
      }
      BookRename => {
        guard read_text(conn) is Some(body) else { return }
        let (status, j, event) = rename_reply(state, body)
        if event is Some(data) {
          state.broadcast(@view.SseEvent::Renamed.frame(data))
        }
        send_json(conn, status, j.stringify())
      }
      Sheet =>
        match sheet_of() {
          Some(s) =>
            send_json(
              conn,
              200,
              @view.SheetShape::of_sheet(s).to_json().stringify(),
            )
          None => send_json(conn, 404, "{\"error\": \"シートが無い\"}")
        }
      Cells => {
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
            match state.chunk_json(s, r, c, edits.version.now) {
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
      Range =>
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
      Region =>
        match sheet_of() {
          None => send_json(conn, 404, "{\"error\": \"シートが無い\"}")
          Some(s) => {
            let (status, j) = region_reply(s, query.get("at").unwrap_or(""))
            send_json(conn, status, j.stringify())
          }
        }
      FillDown =>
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
      Edge =>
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
      Events => state.subscribe(conn)
      Set =>
        route_write(
          state,
          edits,
          conn,
          body => handle_set(state, edits, body, writer~),
          writer,
        )
        |> ignore
      // 画面は、流れた event: sheets を受けて /api/book（シートの並び）を取り直す
      Sheets(op) =>
        route_edit(
          state,
          edits,
          comments,
          conn,
          "シートの編集",
          body => handle_sheet(state, edits, comments.comments, op, body),
          writer,
        )
      Merge(op) =>
        route_write(
          state,
          edits,
          conn,
          body => handle_merge(state, edits, op, body),
          writer,
        )
        |> ignore
      Rules(op) =>
        route_write(
          state,
          edits,
          conn,
          body => handle_rules(state, edits, op, body),
          writer,
        )
        |> ignore
      Size(axis) =>
        route_write(
          state,
          edits,
          conn,
          body => handle_size(state, edits, axis, body),
          writer,
        )
        |> ignore
      Fit(axis) =>
        route_write(
          state,
          edits,
          conn,
          body => handle_fit(state, edits, axis, body),
          writer,
        )
        |> ignore
      Hidden(axis) =>
        route_write(
          state,
          edits,
          conn,
          body => handle_hidden(state, edits, axis, body),
          writer,
        )
        |> ignore
      AutoFilter =>
        route_write(
          state,
          edits,
          conn,
          body => handle_autofilter(state, edits, body),
          writer,
        )
        |> ignore
      Freeze =>
        route_write(
          state,
          edits,
          conn,
          body => handle_freeze(state, edits, body),
          writer,
        )
        |> ignore
      Format =>
        route_write(
          state,
          edits,
          conn,
          body => handle_format(state, edits, body),
          writer,
        )
        |> ignore
      Fix =>
        route_write(
          state,
          edits,
          conn,
          body => handle_fix(state, edits, body, writer~),
          writer,
        )
        |> ignore
      Replace =>
        route_write(
          state,
          edits,
          conn,
          body => handle_replace(state, edits, body, writer~),
          writer,
        )
        |> ignore
      Lines(axis, op) =>
        route_edit(
          state,
          edits,
          comments,
          conn,
          "行の編集",
          body => {
            handle_rows(
              state,
              edits,
              comments.comments,
              op.line_edit(axis),
              body,
              writer~,
            )
          },
          writer,
        )
      ShiftCells(op) =>
        route_edit(
          state,
          edits,
          comments,
          conn,
          "行の編集",
          body => {
            handle_cells(state, edits, comments.comments, op, body, writer~)
          },
          writer,
        )
      Move =>
        route_edit(
          state,
          edits,
          comments,
          conn,
          "範囲の移動",
          body => handle_move(state, edits, comments.comments, body, writer~),
          writer,
        )
      Sort =>
        route_edit(
          state,
          edits,
          comments,
          conn,
          "並べ替え",
          body => handle_sort(state, edits, comments.comments, body, writer~),
          writer,
        )
      Channel => open_channel(state, comments, query, conn)
      Channels => send_channels(comments, conn)
      Comments => send_comments(comments, conn)
      Comment(op) => write_comment(state, comments, op, conn)
      Shot(op) =>
        handle_shot(state, shots, op, conn, credential, by_token, query)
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
/// 動いているほかのサーバーが book（resolve の形）を開いていれば、起動を断って終わる。開いているかは CLI と同じく
/// サーバーに聞いて決める（@local.ask_servers）。まだ記録を書いていないので、このサーバーは数えない。
async fn refuse_if_open(book : String, token : String) -> Unit {
  let asked = @local.ask_servers(@local.running_servers(), token)
  if already_open(asked.servers, book) is Some(m) {
    die(m)
  }
}

///|
/// 動いているサーバー running（@local.ask_servers が答えを聞いたもの）のどれかが book（resolve の形）を開いていれば、起動を断る文。
/// WHY 断る: 2 つのサーバーが同じブックを開くと、片方の保存がもう片方の変更を消し、CLI はどちらに書くかを決められない
/// （cmd/xcel の lookup_port は読むコマンドも断る）。2 つを同時に起動したときは、ブックのロック（@local.hold_book）が断る。
/// ロックを持たない前の版のサーバーと同時に起動したときは、2 つが立ちうる（前の版はすぐ入れ替わるので、照らし直しは持たない）。
fn already_open(
  running : Array[@local.RunningServer],
  book : String,
) -> String? {
  let ports = match @local.lookup_server(running, book) {
    Missing(_) => return None
    Found(s) => [s.port]
    Duplicated(list) => list.map(s => s.port)
  }
  let at = ports.map(p => p.to_string()).join("、")
  Some(
    "\{book} は、動いている xcel-serve（ポート \{at}）が開いている。" +
    "そのサーバーを使うか、止めてから起動する",
  )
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
        q.set(
          @url.percent_decode(part[:j].to_owned()),
          @url.percent_decode(part[j + 1:].to_owned()),
        )
      None => q.set(@url.percent_decode(part.to_owned()), "")
    }
  }
  (raw[:i].to_owned(), q)
}

///|
async fn send_text(
  conn : @http.ServerConnection,
  status : Int32,
  content_type : String,
  body : String,
  extra~ : Array[(String, String)] = [],
) -> Unit {
  conn.send_response(
    status,
    if status == 200 {
      "OK"
    } else {
      "Error"
    },
    extra_headers=header_map(
      [("content-type", content_type), ("cache-control", "no-store"), ..extra],
    ),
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
/// 要求の本文を UTF-8 の文字で読む（body_of_bytes）。読めなければ Err に 400 で返す文。本文を読む口は
/// どれもこれを通す（read_text と、コメントの口の read_body）。
async fn body_text(conn : @http.ServerConnection) -> Result[String, String] {
  let bytes = conn.read_all() catch {
    e => {
      // ReaderError は Show を持たないので、Error に広げて文にする
      let e : Error = e
      return Err("本文が読めない: \{e}")
    }
  }
  body_of_bytes(bytes)
}

///|
/// 本文のバイト列を UTF-8 の文字にする。UTF-8 でなければ（途中で切れた字も）Err（400 で返す文）。
/// WHY 壊れたバイトを U+FFFD に置き換えない（decode_lossy にしない）: 人が書いたコメントの文や打った値が、
/// エラー無しに別の文字のまま記録と保存に残る。CLI の標準入力の set（cmd/xcel の stdin_set）も同じ理由で断る
fn body_of_bytes(bytes : Bytes) -> Result[String, String] {
  let text = @utf8.decode(bytes) catch {
    _ => return Err("本文を UTF-8 で読めない")
  }
  Ok(text)
}

///|
/// 本文を body_text で読む。読めなければ 400 を返して None。
async fn read_text(conn : @http.ServerConnection) -> String? {
  match body_text(conn) {
    Ok(text) => Some(text)
    Err(m) => {
      send_json(conn, 400, error_json(m).stringify())
      None
    }
  }
}

///|
/// 書き込みの口の結果。ブックを変えたと返すには、版を上げた証（Bumped）が要る。
/// 断るときは Outcome でなく Refused を返す（口は (String) -> Result[Outcome, Refused]）。
priv enum Outcome {
  /// 何も変えなかった。返事の状態の番号は 200
  Unchanged(Json)
  /// ブックを変え、版を上げた。返事の状態の番号は 200。返事の本文と流す event は、変えた中身から書く
  Changed(@version.Bumped, @view.Change)
}

///|
/// 返事 reply と、この書き込みで上げた版（上げなければ None）から、口の結果を作る。
fn Outcome::of(reply : @view.Change, bumped : @version.Bumped?) -> Outcome {
  match bumped {
    Some(b) => Changed(b, reply)
    None => Unchanged(reply.to_json())
  }
}

///|
/// 口の結果から、返事の状態の番号と本文、流すもの（上げた版の証と、変えた中身）を決める。流すのは変えたときだけで、
/// 断りと何も変えなかった書き込みは流さない。
fn reply_of(
  result : Result[Outcome, Refused],
) -> (Int32, Json, (@version.Bumped, @view.Change)?) {
  match result {
    Err(r) => (r.status, r.to_json(), None)
    Ok(Unchanged(reply)) => (200, reply, None)
    Ok(Changed(bumped, change)) =>
      (200, change.to_json(), Some((bumped, change)))
  }
}

///|
/// 書き込みの口の前置き。本文の JSON を読み（読めなければ 400）、parse で本文の形を読み（読めなければ 400、文は parse が返す）、
/// base で取り出した読んだ版を確かめる（Edits::admit）。受けた本文と、版を上げるのに要る確かめた証を返す。
/// 口はどれもこれで本文を受ける。証が無いと版を上げられない（Version::bump）ので、版の確かめを書き忘れた口は型検査で落ちる。
fn[T] admit_body(
  edits : Edits,
  body : String,
  parse : (Json) -> Result[T, String],
  base : (T) -> Int32?,
) -> Result[(T, @version.Fresh), Refused] {
  let j = @json.parse(body) catch {
    _ => return Err(refused(400, "本文が JSON でない"))
  }
  let req = match parse(j) {
    Ok(r) => r
    Err(m) => return Err(refused(400, m))
  }
  match edits.admit(base(req)) {
    Ok(fresh) => Ok((req, fresh))
    Err(r) => Err(r)
  }
}

///|
/// 書き込みの口。本文を読んで handle に渡し、変わったら先に流してから返事を書く。返事を受けた書き手が続けて読んでも、
/// 画面と同じ版を見る。流す event の種類と data は、口が返した変えた中身（@view.Change）で決まる。返すのは、変わったか。
async fn route_write(
  state : State,
  edits : Edits,
  conn : @http.ServerConnection,
  handle : (String) -> Result[Outcome, Refused],
  writer : Writer,
) -> Bool {
  guard read_text(conn) is Some(body) else { return false }
  let (status, reply, flow) = reply_of(handle(body))
  if flow is Some((bumped, change)) {
    state.broadcast_change(edits, bumped, change, writer)
  }
  send_json(conn, status, reply.stringify())
  flow is Some(_)
}

///|
/// 番地のずれる編集とシートの編集の口（行、セル、範囲の移動、並べ替え、シート）。route_write で当てて返し、変わったら
/// コメントのファイルを書き直す。範囲が全部消えたコメントと、消したシートのコメントのうち保存の後に足したものを
/// ファイルから除き、動いたコメントの今の番地を書く。ずらしたコメントは、ディスクの xlsx の番地で書くので変わらない。
/// what は、ファイルを書けないときの知らせに入れる編集の呼び名。
async fn route_edit(
  state : State,
  edits : Edits,
  comments : CommentHub,
  conn : @http.ServerConnection,
  what : String,
  handle : (String) -> Result[Outcome, Refused],
  writer : Writer,
) -> Unit {
  if route_write(state, edits, conn, handle, writer) {
    comments.save(state.unsaved_edits()) catch {
      e =>
        eprintln(
          "xcel-serve: \{what}の後にコメントのファイルを書けない: \{e}",
        )
    }
  }
}
