///|
/// 動いている xcel-serve を通すコマンド（set、changes、save、comments、reply、resolve）。
/// 書き込みはサーバーの 1 点を通すので、CLI はファイルを直に書かない。サーバーが無ければ断る。
priv enum RemoteOp {
  /// input は打ったままの文字。ブックの日付の基準が分かってから @view.parse_entry で読む
  Set(sheet~ : String?, at~ : @core.CellRef, input~ : String)
  Changes(clear~ : Bool)
  Save
  Comments
  Reply(id~ : String, text~ : String)
  Resolve(id~ : String, reopen~ : Bool)
}

///|
priv struct RemoteCommand {
  path : String
  op : RemoteOp
}

///|
/// args がサーバーを通すコマンドなら読む。ほかのコマンドなら None（parse_command に任せる）。
fn parse_remote(args : Array[String]) -> RemoteCommand? raise UsageError {
  guard args is [name, .. rest] else { return None }
  let bad = () => UsageError(usage_of(name))
  match name {
    "set" => {
      let (pos, flags) = parse_flags(rest, ["sheet"])
      guard pos is [path, a1, input] else { raise bad() }
      // 番地は Excel と同じく小文字でも受ける
      guard @core.CellRef::parse(a1.to_upper()) is Some(at) else {
        raise UsageError("not a cell address: " + a1)
      }
      Some({ path, op: Set(sheet=flags.get("sheet"), at~, input~), })
    }
    "changes" => {
      let (pos, flags) = parse_flags(rest, [], switches=["clear"])
      guard pos is [path] else { raise bad() }
      Some({ path, op: Changes(clear=flags.has("clear")), })
    }
    "save" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [path] else { raise bad() }
      Some({ path, op: Save, })
    }
    "comments" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [path] else { raise bad() }
      Some({ path, op: Comments, })
    }
    "reply" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [path, id, text] else { raise bad() }
      guard text.trim() != "" else { raise UsageError("返事の本文が空") }
      Some({ path, op: Reply(id~, text~), })
    }
    "resolve" => {
      let (pos, flags) = parse_flags(rest, [], switches=["reopen"])
      guard pos is [path, id] else { raise bad() }
      Some({ path, op: Resolve(id~, reopen=flags.has("reopen")), })
    }
    _ => None
  }
}

///|
/// サーバーが開いているブックについて、CLI が知る要のあること。
priv struct ServedBook {
  sheets : Array[String]
  date_system : @core.DateSystem
}

///|
/// GET /api/book の返事から、渡したブック（絶対パス）を開いているサーバーかを確かめる。
fn check_server(book : Json, want : String) -> Result[ServedBook, String] {
  let start = "xcel-serve \{want} を起動してから打つ"
  match book {
    Object(o) =>
      match o.get("path") {
        Some(String(p)) if p == want => {
          let names = []
          if o.get("sheets") is Some(Array(list)) {
            for s in list {
              if s is Object(so) && so.get("name") is Some(String(n)) {
                names.push(n)
              }
            }
          }
          Ok({
            sheets: names,
            date_system: if o.get("date1904") is Some(True) {
              Date1904
            } else {
              Date1900
            },
          })
        }
        Some(String(p)) =>
          Err(
            "動いている xcel-serve は別のブック（\{p}）を開いている。" +
            start,
          )
        _ =>
          Err(
            "動いている xcel-serve はファイルを開いていない（--demo）。" +
            start,
          )
      }
    _ => Err("xcel-serve の返事を読めない。" + start)
  }
}

///|
priv enum Method {
  GET
  POST
}

///|
/// 送る要求（方法, API のパス, 本文）。--sheet を省いた set は、最初のシートに書く。
fn remote_request(
  op : RemoteOp,
  book : ServedBook,
) -> Result[(Method, String, Json?), String] {
  match op {
    Set(sheet~, at~, input~) => {
      let name = match sheet {
        Some(s) => s
        None =>
          match book.sheets {
            [first, ..] => first
            [] => return Err("ブックにシートが無い")
          }
      }
      let typed = @view.parse_input(input, date_system=book.date_system)
      let body : @view.SetBody = {
        sheet: name,
        cells: [
          {
            at,
            entry: typed.entry,
            expect: None,
            style: typed.num_fmt.map(n => @view.StyleWrite::Typed(n)),
          },
        ],
        client: "",
        base: None,
      }
      Ok((POST, "/api/set", Some(body.to_json())))
    }
    Changes(clear=false) => Ok((GET, "/api/changes", None))
    Changes(clear=true) => Ok((POST, "/api/changes/clear", None))
    Save => Ok((POST, "/api/save", None))
    Comments => Ok((GET, "/api/comments", None))
    Reply(id~, text~) =>
      Ok(
        (
          POST,
          "/api/comment/reply",
          Some({ "id": Json::string(id), "text": Json::string(text) }),
        ),
      )
    Resolve(id~, reopen~) =>
      Ok(
        (
          POST,
          "/api/comment/resolve",
          Some({ "id": Json::string(id), "reopen": Json::boolean(reopen) }),
        ),
      )
  }
}

///|
/// 返事から終了コードを決める。2xx でないか、set で書けなかったセル（skipped）があれば 1。
fn exit_code(status : Int32, reply : Json) -> Int32 {
  if status < 200 || status >= 300 {
    return 1
  }
  match reply {
    Object(o) =>
      match o.get("skipped") {
        Some(Array(list)) if !list.is_empty() => 1
        _ => 0
      }
    _ => 0
  }
}

///|
/// 2xx でない返事は、ほかのコマンドの誤りと同じく標準エラーに出す（docs/agent-guide.md の決まり）。
fn stderr_reply(status : Int32) -> Bool {
  status < 200 || status >= 300
}

///|
/// サーバーを通して実行し、（出す JSON, 終了コード, 標準エラーに出すか）を返す。
/// サーバーにつながらないか、別のブックを開いていれば UsageError。
async fn run_remote(cmd : RemoteCommand) -> (String, Int32, Bool) {
  let want = @local.resolve(cmd.path)
  let start = "xcel-serve \{want} を起動してから打つ"
  guard @local.read_token() is Some(token) else {
    raise UsageError(
      "xcel-serve が動いたことが無い（トークンが無い）。" +
      start,
    )
  }
  let base = "http://127.0.0.1:\{@local.port()}"
  let headers : Map[@http.CaseInsensitiveString, String] = Map([])
  headers[@http.CaseInsensitiveString("x-xcel-token")] = token
  let (_, book_body) = @http.get(base + "/api/book", headers~) catch {
    _ =>
      raise UsageError(
        "xcel-serve につながらない（ポート \{@local.port()}）。" +
        start,
      )
  }
  let book = book_body.json() catch {
    _ => raise UsageError("xcel-serve の返事を読めない。" + start)
  }
  let served = match check_server(book, want) {
    Ok(s) => s
    Err(m) => raise UsageError(m)
  }
  let (meth, path, body) = match remote_request(cmd.op, served) {
    Ok(r) => r
    Err(m) => raise UsageError(m)
  }
  let (head, reply) = try {
    match (meth, body) {
      (GET, _) => @http.get(base + path, headers~)
      (POST, Some(j)) => @http.post_json(base + path, j, headers~)
      (POST, None) => @http.post_text(base + path, "", headers~)
    }
  } catch {
    _ =>
      raise UsageError(
        "xcel-serve との通信が途中で切れた（ポート \{@local.port()}）。" +
        start,
      )
  }
  let j = reply.json() catch {
    _ =>
      raise UsageError("xcel-serve の返事を読めない（\{head.code}）")
  }
  (j.stringify(), exit_code(head.code, j), stderr_reply(head.code))
}
