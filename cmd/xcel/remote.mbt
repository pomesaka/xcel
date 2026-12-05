///|
/// 動いている xcel-serve を通すコマンド。ブックのファイルを読まず、サーバーの口を呼ぶ。
/// 書き込みはサーバーの 1 点を通す決まりなので、コメントのファイルも CLI からは直に書かない。
#derive(Eq, Debug)
enum Remote {
  Comments(path~ : String)
  Reply(path~ : String, id~ : String, text~ : String)
  Resolve(path~ : String, id~ : String, reopen~ : Bool)
  Channels
  /// Claude Code が .mcp.json から起動する、チャネルの MCP サーバー。root は届け先にするフォルダ
  Channel(root~ : String?)
}

///|
/// 解釈した呼び出し。ブックを読むコマンドか、サーバーを通すコマンドか。
#derive(Eq, Debug)
enum Invocation {
  Local(Command)
  Remote(Remote)
}

///|
let remote_names : Array[String] = [
  "comments", "reply", "resolve", "channels", "channel",
]

///|
/// 引数を解釈する。サーバーを通すコマンドの --help は、ほかのコマンドと同じく parse_command が返す。
fn parse_invocation(args : Array[String]) -> Invocation raise UsageError {
  match args {
    [name, .. rest] if remote_names.contains(name) &&
      !rest.contains("--help") &&
      !rest.contains("-h") => Remote(parse_remote(name, rest))
    _ => Local(parse_command(args))
  }
}

///|
fn parse_remote(
  name : String,
  rest : ArrayView[String],
) -> Remote raise UsageError {
  let bad = () => UsageError(usage_of(name))
  match name {
    "comments" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [path] else { raise bad() }
      Comments(path~)
    }
    "reply" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [path, id, text] else { raise bad() }
      guard text.trim() != "" else {
        raise UsageError("the reply text is empty")
      }
      Reply(path~, id~, text~)
    }
    "resolve" => {
      let (pos, flags) = parse_flags(rest, [], switches=["reopen"])
      guard pos is [path, id] else { raise bad() }
      Resolve(path~, id~, reopen=flags.has("reopen"))
    }
    "channels" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [] else { raise bad() }
      Channels
    }
    _ => {
      let (pos, flags) = parse_flags(rest, ["root"])
      guard pos is [] else { raise bad() }
      Channel(root=flags.get("root"))
    }
  }
}

///|
/// サーバーの番地。xcel-serve と同じく XCEL_PORT（既定 4848）。
fn server_base() -> String {
  let port = match @env.get_env_var("XCEL_PORT") {
    Some(p) => p
    None => "4848"
  }
  "http://127.0.0.1:" + port
}

///|
/// xcel-serve が置いたトークン（~/.cache/xcel/token）。
async fn read_token() -> String {
  guard @env.get_env_var("HOME") is Some(home) else {
    raise UsageError("HOME is not set; cannot find the xcel-serve token")
  }
  let path = home + "/.cache/xcel/token"
  guard @fs.exists(path) else {
    raise UsageError(
      "no xcel-serve token at \{path}; start the server with xcel-serve <book>",
    )
  }
  @fs.read_text(path).trim().to_owned()
}

///|
fn token_headers(token : String) -> Map[@http.CaseInsensitiveString, String] {
  Map([(@http.CaseInsensitiveString("x-xcel-token"), token)])
}

///|
/// サーバーの返事を、標準出力に出す JSON の文字にする。200 でなければ、サーバーの error を誤りにする。
fn server_reply(
  head : @http.ResponseHeader,
  body : @http.MessageBody,
) -> String raise UsageError {
  let text = @utf8.decode_lossy(body.binary())
  if head.code == 200 {
    return text
  }
  let msg = match (Some(@json.parse(text)) catch { _ => None }) {
    Some(Object({ "error": String(m), .. })) => m
    _ => "xcel-serve answered \{head.code}: \{text}"
  }
  raise UsageError(msg)
}

///|
/// サーバーにつながらない誤りを、起動のしかたを添えた文にする。
async fn[T] call_server(f : async () -> T) -> T {
  f() catch {
    UsageError(m) => raise UsageError(m)
    e =>
      raise UsageError(
        "cannot reach xcel-serve at \{server_base()} (\{e}); start it with xcel-serve <book>, or set XCEL_PORT",
      )
  }
}

///|
/// ブックの絶対パス。サーバーが開いているブックかを、サーバーがこれで確かめる。
async fn book_path(path : String) -> String {
  @fs.realpath(path) catch {
    _ => raise UsageError("cannot open \{path}")
  }
}

///|
/// サーバーを通すコマンドを実行し、標準出力に出す文字を返す。
async fn run_remote(r : Remote) -> String {
  match r {
    Channel(root~) => {
      run_channel(root)
      ""
    }
    Channels => {
      let token = read_token()
      call_server(async fn() {
        let (head, body) = @http.get(
          server_base() + "/api/channels",
          headers=token_headers(token),
        )
        server_reply(head, body)
      })
    }
    Comments(path~) => {
      let book = book_path(path)
      let token = read_token()
      call_server(async fn() {
        let (head, body) = @http.get(
          server_base() + "/api/comments?book=" + encode_query(book),
          headers=token_headers(token),
        )
        server_reply(head, body)
      })
    }
    Reply(path~, id~, text~) =>
      post(path, "/api/comment/reply", {
        "id": Json::string(id),
        "text": Json::string(text),
      })
    Resolve(path~, id~, reopen~) =>
      post(path, "/api/comment/resolve", {
        "id": Json::string(id),
        "reopen": Json::boolean(reopen),
      })
  }
}

///|
async fn post(
  path : String,
  endpoint : String,
  fields : Map[String, Json],
) -> String {
  fields["book"] = Json::string(book_path(path))
  let token = read_token()
  call_server(async fn() {
    let (head, body) = @http.post_json(
      server_base() + endpoint,
      Json::object(fields),
      headers=token_headers(token),
    )
    server_reply(head, body)
  })
}

///|
/// クエリの値を %xx に逃がす（英数字と -_.~ と / はそのまま）。
fn encode_query(s : String) -> String {
  let out = StringBuilder()
  let digits = "0123456789ABCDEF"
  for b in @utf8.encode(s) {
    let c = b.to_int()
    if (c >= 48 && c <= 57) ||
      (c >= 65 && c <= 90) ||
      (c >= 97 && c <= 122) ||
      c == 45 ||
      c == 95 ||
      c == 46 ||
      c == 126 ||
      c == 47 {
      out.write_char(Int32::unsafe_to_char(c))
    } else {
      out.write_char('%')
      out.write_char(digits.get_char(c / 16).unwrap())
      out.write_char(digits.get_char(c % 16).unwrap())
    }
  }
  out.to_string()
}
