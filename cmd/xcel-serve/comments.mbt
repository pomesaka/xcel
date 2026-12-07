///|
/// コメントの口と、Claude Code のチャネル（xcel channel）の届け先。xwb の server.ts の channel と comment/send と同じ形。
/// - GET  /api/comments                 コメントの一覧
/// - POST /api/comments                 {sheet, range, text}。人が新しいコメントを書き、Claude へ送る
/// - POST /api/comment/send             {id, text}。人の文を足して送る。text が空なら、今の中身を送り直す
/// - POST /api/comment/reply            {id, text}。Claude の返事（xcel reply）
/// - POST /api/comment/resolve          {id, reopen, by?}。解決済みにする（reopen: true で戻す）。by が "human"（画面）で、
///   Claude の返事を待っていたコメントを解決にしたら、Claude へ解決の知らせ（kind "resolved"）を届ける。
///   by を省くのは Claude（CLI と道具）で、自分で解決したので知らせない
/// - GET  /api/channel?root=&pid=&listening=  SSE。チャネルのプロセスがつなぎ、feedback を受ける
/// - GET  /api/channels                 つながっているチャネル
/// CLI は、先に GET /api/book の path で、渡されたブックをこのサーバーが開いているかを確かめてから呼ぶ（cmd/xcel の check_server）。
/// 変わったコメントは、画面の SSE（/api/events）に event: comment（data は {"comment": …}）で流す。画面は id で置き換える。
/// 消す口を足すときは、event: comment でなく別の名前で流す（置き換えでは消えないため）。

///|
/// Claude Code のセッションが起動したチャネル。
priv struct Channel {
  /// このフォルダより下にあるブックのコメントを受け取る。セッションの作業フォルダ
  root : String
  pid : Int64
  /// セッションがチャネルを聞く旗つきで起動されたか。旗の無いセッションは届いた知らせを黙って捨てるので、届け先に数えない
  listening : Bool
  conn : @http.ServerConnection
}

///|
/// サーバーが持つコメントと、つながっているチャネル。
priv struct CommentHub {
  /// 開いたブックの絶対パス（@local.resolve）。--demo では None で、ファイルに書かず、どのチャネルにも届けない
  book_path : String?
  comments : @comment.Comments
  channels : Array[Channel]
  /// 手元の時刻帯の UTC からのずれ（秒）。やりとりの時刻に付ける
  utc_offset : Int32
}

///|
/// コメントを置くファイル。ブックの横に置き、xlsx には書かない（取引先へ渡す xlsx に Claude とのやりとりを残さないため）。
/// FIXME: 置き場は pomesaka の答え待ちの仮置き。変えるときはここだけを直す
fn comments_path(book_path : String) -> String {
  book_path + ".xcel.json"
}

///|
/// ブックの横のコメントを読む。ファイルが無ければ空。読めないファイルは起動を断る（上書きしてやりとりを消さないため）。
async fn CommentHub::open(
  book_path : String?,
  utc_offset : Int32,
) -> CommentHub {
  let file = book_path.map(comments_path)
  let comments = if file is Some(f) && @fs.exists(f) {
    @comment.Comments::parse(@fs.read_text(f)) catch {
      @comment.CommentError(m) =>
        die("コメントのファイルを読めない（\{f}）: \{m}")
      e => die("コメントのファイルを読めない（\{f}）: \{e}")
    }
  } else {
    @comment.Comments::new()
  }
  { book_path, comments, channels: [], utc_offset, }
}

///|
/// コメントをファイルに書く。書きかけのファイルを残さないよう、隣に書いてから置き換える。
/// 守る決まり: ファイルの名前と番地は、いつもディスクの xlsx と合う。コメントがディスクの名前と番地を持ち
/// （Comments::to_file_json）、unsaved は保存の後に足したコメントにだけ逆にたどる。xlsx を保存したら、
/// Comments::saved で名前と番地を揃えてからもう一度書く。
async fn CommentHub::save(
  self : CommentHub,
  unsaved : ArrayView[@comment.BookEdit],
) -> Unit {
  guard self.book_path is Some(book) else { return }
  let path = comments_path(book)
  let tmp = path + ".tmp"
  @fs.write_text(
    tmp,
    self.comments.to_file_json(unsaved).stringify(indent=2) + "\n",
  )
  @fs.rename(tmp, path, replace=true)
}

///|
/// 届け先のチャネル。旗つきで起動され、作業フォルダの下にブックがあるもの。
fn CommentHub::targets(self : CommentHub) -> Array[Channel] {
  self.channels.filter(c => routes_to(c.root, c.listening, self.book_path))
}

///|
/// root で聞いているチャネルへ、book_path のコメントを届けるか。`/w/a` は `/w/ab/b.xlsx` を受けない。
fn routes_to(root : String, listening : Bool, book_path : String?) -> Bool {
  guard book_path is Some(book_path) else { return false }
  listening &&
  root != "" &&
  book_path.has_prefix(if root.has_suffix("/") { root } else { root + "/" })
}

///|
/// 手元の時刻の ISO 8601（`2026-12-05T21:03:00+09:00`）。
fn CommentHub::now(self : CommentHub) -> String {
  local_iso(@env.now(), self.utc_offset)
}

///|
/// UNIX 時刻（ミリ秒）と UTC からのずれ（秒）から、手元の時刻の ISO 8601 を作る。
fn local_iso(ms : UInt64, utc_offset : Int32) -> String {
  let secs = (ms / 1000).reinterpret_as_int64() + utc_offset.to_int64()
  let days = secs / 86400
  let rest = (secs % 86400).to_int()
  // 1970-01-01 は 1900 年基準のシリアル値で 25569
  let date = @core.serial_to_date(days.to_int() + 25569).unwrap()
  let two = (n : Int32) => if n < 10 { "0\{n}" } else { n.to_string() }
  let sign = if utc_offset < 0 { "-" } else { "+" }
  let off = utc_offset.abs() / 60
  "\{date.year}-\{two(date.month)}-\{two(date.day)}T\{two(rest / 3600)}:\{two(rest / 60 % 60)}:\{two(rest % 60)}\{sign}\{two(off / 60)}:\{two(off % 60)}"
}

///|
/// `date +%z` の `+0900` を秒に。読めなければ None。
fn parse_utc_offset(s : String) -> Int32? {
  guard s.length() == 5 &&
    (s.has_prefix("+") || s.has_prefix("-")) &&
    s[1:].iter().all(c => c >= '0' && c <= '9') else {
    return None
  }
  let h = (s.get_char(1).unwrap().to_int() - 48) * 10 +
    (s.get_char(2).unwrap().to_int() - 48)
  let m = (s.get_char(3).unwrap().to_int() - 48) * 10 +
    (s.get_char(4).unwrap().to_int() - 48)
  let v = (h * 60 + m) * 60
  Some(if s.has_prefix("-") { -v } else { v })
}

///|
/// 送る中身に入れるセルの数の上限。広い範囲のコメントで、届く文が長くなりすぎないようにする。
const PAYLOAD_CELLS_MAX : Int32 = 200

///|
/// 範囲の中の、値か式のあるセル。
fn range_cells(
  book : @core.Workbook,
  sheet : @core.Sheet,
  range : @core.Range,
) -> (Array[Json], Bool) {
  let out : Array[Json] = []
  for row in range.start.row..<=range.end.row {
    for col in range.start.col..<=range.end.col {
      let at : @core.CellRef = { row, col, }
      guard @view.cell_view(book, sheet, at) is Some(v) else { continue }
      if v.text == "" && v.formula is None {
        continue
      }
      if out.length() == PAYLOAD_CELLS_MAX {
        return (out, true)
      }
      let cell : Map[String, Json] = {
        "ref": Json::string(at.to_a1()),
        "text": Json::string(v.text),
      }
      if v.date is Some(d) {
        cell["date"] = Json::string(d)
      }
      if v.formula is Some(f) {
        cell["formula"] = Json::string(@formula.display_formula(f.text))
      }
      out.push(Json::object(cell))
    }
  }
  (out, false)
}

///|
/// コメントの書き込みのあとに、Claude へ何を届けるか。
priv enum Delivery {
  /// 届けない（Claude の返事、Claude が解決した、未解決に戻した）
  Silent
  /// 人の文を届ける（kind "comment"）。届け先が無ければ unsent を立てる
  Ask
  /// 返事を待っていたコメントを人が解決にしたと届ける（kind "resolved"）。届かなくても unsent は立てない
  /// （頼みは取り下げたので、送り直すものが無い）
  ResolvedNotice
}

///|
/// テストの出力に使う名前。
#warnings("-unused_value")
fn Delivery::name(self : Delivery) -> String {
  match self {
    Silent => "none"
    Ask => "ask"
    ResolvedNotice => "resolved"
  }
}

///|
/// 書き込みのあとの知らせを届け、届けた数を返す。Silent は何もしない。
async fn CommentHub::notify(
  self : CommentHub,
  state : State,
  c : @comment.Comment,
  d : Delivery,
) -> Int32 {
  match d {
    Silent => 0
    Ask => self.deliver(state, c)
    ResolvedNotice => {
      let targets = self.targets()
      if targets.is_empty() {
        return 0
      }
      let line = c.resolved_payload(
        book=self.book_path.unwrap_or(""),
        at=self.now(),
      )
      self.send_feedback(state, c, "resolved", line, targets).length()
    }
  }
}

///|
/// 知らせを届け先へ流し、書けたチャネルを返す。書けなかったチャネル（セッションが終わった）は届け先から外す。
async fn CommentHub::send_feedback(
  self : CommentHub,
  state : State,
  c : @comment.Comment,
  kind : String,
  line : Json,
  targets : Array[Channel],
) -> Array[Channel] {
  let data : Json = {
    "book": Json::string(self.book_path.unwrap_or("")),
    "title": Json::string(state.file),
    "meta": {
      "kind": Json::string(kind),
      "comment": Json::string(c.id),
      "sheet": Json::string(c.sheet),
      "range": Json::string(c.range.to_a1()),
    },
    "line": line,
  }
  let text = "event: feedback\ndata: " + data.stringify() + "\n\n"
  let alive = deliver(targets, async fn(ch) {
    ch.conn.write(@utf8.encode(text))
  })
  self.channels.retain(ch => {
    !targets.iter().any(t => physical_equal(t, ch)) ||
    alive.iter().any(a => physical_equal(a, ch))
  })
  alive
}

///|
/// コメントを届け先のチャネルへ流し、届けた数を返す。届け先が無ければ unsent の印を立てる。
async fn CommentHub::deliver(
  self : CommentHub,
  state : State,
  c : @comment.Comment,
) -> Int32 {
  let targets = self.targets()
  if targets.is_empty() {
    let _ = self.comments.set_unsent(c.id, true)
    return 0
  }
  let (cells, truncated) = match state.book.sheet(c.sheet) {
    Some(s) => range_cells(state.book, s, c.range)
    None => ([], false)
  }
  let line = c.payload(
    book=self.book_path.unwrap_or(""),
    at=self.now(),
    cells~,
    cells_truncated=truncated,
  )
  let alive = self.send_feedback(state, c, "comment", line, targets)
  let _ = self.comments.set_unsent(c.id, alive.is_empty())
  alive.length()
}

///|
/// 届いていない頼み（Comments::unsent_asks）を、今の届け先へ送り直す。送るたびに直前の状態を見直し、
/// ほかのチャネルのつなぎ込みが先に送っていれば（unsent が外れている）送らない。送ったら保存し、画面へ流す。
async fn CommentHub::resend_unsent(self : CommentHub, state : State) -> Unit {
  let ids = self.comments.unsent_asks().map(c => c.id)
  let changed = []
  for id in ids {
    guard self.comments.get(id) is Some(c) && c.unsent else { continue }
    if self.deliver(state, c) > 0 {
      changed.push(c)
    }
  }
  if changed.is_empty() {
    return
  }
  self.save(state.unsaved_edits())
  for c in changed {
    state.broadcast(
      "event: comment\ndata: " +
      ({ "comment": c.to_json() } : Json).stringify() +
      "\n\n",
    )
  }
}

///|
/// 本文の JSON を読む（文字は body_text で読む）。空の本文は空の object。読めなければ Err（400 で返す文）。
async fn read_body(
  conn : @http.ServerConnection,
) -> Result[Map[String, Json], String] {
  let text = match body_text(conn) {
    Ok(t) => t
    Err(m) => return Err(m)
  }
  if text == "" {
    return Ok(Map([]))
  }
  let j = @json.parse(text) catch {
    e => return Err("本文が読めない: \{e}")
  }
  match j {
    Object(o) => Ok(o)
    _ => Err("本文は JSON の object で書く")
  }
}

///|
fn body_string(body : Map[String, Json], key : String) -> String {
  match body.get(key) {
    Some(String(s)) => s
    _ => ""
  }
}

///|
/// コメントの口を受け持つ。受け持った（返事を書いた）ら true。
async fn comment_route(
  state : State,
  hub : CommentHub,
  req : @http.RequestHeader,
  path : String,
  query : Map[String, String],
  conn : @http.ServerConnection,
) -> Bool {
  let error = async fn(status : Int32, msg : String) {
    send_json(
      conn,
      status,
      "{\"error\": " + Json::string(msg).stringify() + "}",
    )
  }
  match (req.meth, path) {
    (Get, "/api/channel") => {
      let channel = {
        root: query.get("root").unwrap_or(""),
        pid: @string.parse_int64(query.get("pid").unwrap_or("0")) catch {
          _ => 0
        },
        listening: query.get("listening") == Some("1"),
        conn,
      }
      if channel.root == "" || !channel.root.has_prefix("/") {
        error(400, "root にフォルダの絶対パスを渡す")
        return true
      }
      // WHY 素の TCP で返す: チャネルのプロセスが終わったことに、次の知らせを送る前に気づくため。
      // 閉じた接続への最初の書き込みはエラーにならないので、書けたかでは届いたかを決められない。
      // 素の TCP にすると、相手が閉じたことを read の None で知れる。応答は connection: close で終わりを示す
      conn.skip_request_body()
      conn.enter_passthrough_mode()
      conn.write(
        @utf8.encode(
          "HTTP/1.1 200 OK\r\ncontent-type: text/event-stream\r\ncache-control: no-cache\r\nconnection: close\r\n\r\nevent: hello\ndata: {}\n\n",
        ),
      )
      hub.channels.push(channel)
      defer hub.channels.retain(c => !physical_equal(c, channel))
      // 届け先が無い間に送られた頼みを、このチャネルが受けるなら送り直す
      if routes_to(channel.root, channel.listening, hub.book_path) {
        hub.resend_unsent(state) catch {
          e =>
            eprintln(
              "xcel-serve: 届いていないコメントを送り直せない: \{e}",
            )
        }
      }
      @async.with_task_group(async fn(g) {
        // 20 秒ごとにコメントの行を送り、黙って切れた接続（相手の機械が止まった）にも気づく
        g.spawn_bg(no_wait=true, async fn() {
          while true {
            @async.sleep(20000)
            conn.write(@utf8.encode(": beat\n\n"))
          }
        })
        // チャネルは何も送ってこないので、読めるのは閉じたときだけ
        while (conn.read() catch { _ => None }) is Some(_) {
          continue
        }
      }) catch {
        _ => ()
      }
      // 閉じずに返すと、サーバーが素の TCP のまま次の要求を読みにいき、プロセスごと落ちる
      conn.close()
      return true
    }
    (Get, "/api/channels") => {
      conn.skip_request_body()
      let list = hub.channels.map(c => {
        Json::object({
          "root": Json::string(c.root),
          "pid": Json::number(c.pid.to_double()),
          "listening": Json::boolean(c.listening),
        })
      })
      send_json(conn, 200, Json::array(list).stringify())
      return true
    }
    (Get, "/api/comments") => {
      conn.skip_request_body()
      let out : Json = {
        "book": match hub.book_path {
          Some(p) => Json::string(p)
          None => Json::null()
        },
        "comments": Json::array(hub.comments.items.map(c => c.to_json())),
      }
      send_json(conn, 200, out.stringify())
      return true
    }
    (Post, "/api/comments")
    | (Post, "/api/comment/send")
    | (Post, "/api/comment/reply")
    | (Post, "/api/comment/resolve") => ()
    _ => return false
  }
  let body = match read_body(conn) {
    Ok(b) => b
    Err(m) => {
      error(400, m)
      return true
    }
  }
  let (c, delivery) = apply_comment_op(
    hub.comments,
    name => state.book.sheet(name).map(s => s.name()),
    path,
    body,
    hub.now(),
  ) catch {
    @comment.CommentError(msg) => {
      error(400, msg)
      return true
    }
  }
  // 変えた後は、届けるのに失敗しても、保存と通知はする（変えたコメントをメモリにだけ残さない）
  let sessions = if !(delivery is Silent) {
    Some(
      hub.notify(state, c, delivery) catch {
        e => {
          eprintln(
            "xcel-serve: コメント \{c.id} を届けられない: \{e}",
          )
          ignore(hub.comments.set_unsent(c.id, true)) catch {
            _ => ()
          }
          0
        }
      },
    )
  } else {
    None
  }
  hub.save(state.unsaved_edits()) catch {
    e => {
      error(
        500,
        "コメントをファイルに保存できない（\{e}）。画面に出ているコメントはファイルに無い",
      )
      return true
    }
  }
  let j = c.to_json()
  state.broadcast(
    "event: comment\ndata: " + ({ "comment": j } : Json).stringify() + "\n\n",
  )
  let out : Map[String, Json] = { "comment": j }
  if sessions is Some(n) {
    out["sessions"] = Json::number(n.to_double())
  }
  send_json(conn, 200, Json::object(out).stringify())
  true
}

///|
/// 返事の本文の changed（["D6:D8", "Two!A1", …]。xcel reply の --changed）を、変えた範囲に読む。シートを省いた範囲は
/// コメントのシート。番地の読み方はブックの中のリンクの行き先と同じ（@view.link_target）。読めない範囲と、ブックに無い
/// シートは断る（Claude が書き間違えた範囲を、押しても移れない片として残さない）。changed が無ければ空。
fn read_changed(
  comments : @comment.Comments,
  sheet_name : (String) -> String?,
  id : String,
  body : Map[String, Json],
) -> Array[@comment.ChangedRange] raise @comment.CommentError {
  let list = match body.get("changed") {
    None | Some(Null) => return []
    Some(Array(list)) => list
    _ =>
      raise @comment.CommentError(
        "changed が範囲の文字の配列でない",
      )
  }
  guard comments.get(id) is Some(c) else {
    raise @comment.CommentError("コメントが無い: " + id)
  }
  list.map(j => {
    guard j is String(text) else {
      raise @comment.CommentError(
        "changed が範囲の文字の配列でない",
      )
    }
    guard @view.link_target("#" + text.trim().to_owned())
      is InBook(sheet~, range~) else {
      raise @comment.CommentError(
        "変えた範囲が読めない: \{text}（D6:D8 か シート!D6:D8 の形で書く）",
      )
    }
    let want = sheet.unwrap_or(c.sheet)
    guard sheet_name(want) is Some(name) else {
      raise @comment.CommentError(
        "変えた範囲のシートが無い: \{text}（xcel sheets でシートの名前を確かめる）",
      )
    }
    @comment.ChangedRange::new(name, range)
  })
}

///|
/// コメントの書き込みの口（path）を、本文（body）のとおりにコメントへ当てる。at はやりとりの時刻。
/// sheet_name は、ブックにあるシートならブックの綴りの名前を、無ければ None を返す（大文字小文字を区別しない）。
/// 返すのは変わったコメントと、Claude へ何を届けるか。届けるのは呼ぶ側。
fn apply_comment_op(
  comments : @comment.Comments,
  sheet_name : (String) -> String?,
  path : String,
  body : Map[String, Json],
  at : String,
) -> (@comment.Comment, Delivery) raise @comment.CommentError {
  let id = body_string(body, "id")
  let text = body_string(body, "text")
  match path {
    "/api/comments" => {
      let sheet = body_string(body, "sheet")
      guard sheet_name(sheet) is Some(sheet) else {
        raise @comment.CommentError("シートが無い: " + sheet)
      }
      guard @core.Range::parse(body_string(body, "range")) is Some(range) else {
        raise @comment.CommentError(
          "範囲が読めない: " + body_string(body, "range"),
        )
      }
      (comments.add(sheet~, range~, text~, at~), Ask)
    }
    "/api/comment/send" =>
      // 本文が空なら、今の中身を送り直す（届け先が無かったときの「送り直す」）
      if text.trim() == "" {
        match comments.get(id) {
          Some(c) => (c, Ask)
          None => raise @comment.CommentError("コメントが無い: " + id)
        }
      } else {
        (comments.say(id, Human(at~, text~)), Ask)
      }
    "/api/comment/reply" => {
      let changed = read_changed(comments, sheet_name, id, body)
      (comments.say(id, Claude(at~, text~, changed~)), Silent)
    }
    "/api/comment/resolve" => {
      let resolve = !(body.get("reopen") is Some(True))
      // 解決にする前に、Claude が頼みを受けて返事を書いているところか（waiting）を見る
      let was_waiting = comments.get(id).map(c => c.waiting()).unwrap_or(false)
      let c = comments.set_resolved(id, resolve)
      let by_human = body_string(body, "by") == "human"
      (
        c,
        if resolve && was_waiting && by_human {
          ResolvedNotice
        } else {
          Silent
        },
      )
    }
    _ => raise @comment.CommentError("知らない口: " + path)
  }
}
