///|
/// CLI（cmd/xcel）とサーバー（cmd/xcel-serve）が同じに決める、手元の決め。
/// サーバーの置き場（ポート）、トークンの置き場、ブックのパスの比べ方。
/// 片方だけ変えると、CLI が動いているサーバーを見つけられなくなるので、ここに 1 つだけ置く。
pub const DEFAULT_PORT : Int32 = 4848

///|
/// サーバーのポート。XCEL_PORT があればそれ、無ければ DEFAULT_PORT。XCEL_PORT が読めなければ Err（parse_port）。
pub fn port() -> Result[Int32, String] {
  port_override().map(p => p.unwrap_or(DEFAULT_PORT))
}

///|
/// XCEL_PORT で決めたポート（parse_port）。
/// CLI は、付いていればそのポートだけを使い、無ければ動いているサーバーの記録からブックで探す（lookup_server）。
pub fn port_override() -> Result[Int32?, String] {
  parse_port(@env.get_env_var("XCEL_PORT"))
}

///|
/// XCEL_PORT の値 raw を読む。付いていなければ Ok(None)、1 から 65535 の整数なら Ok(Some)、ほかは Err（断りの文）。
/// WHY 読めない値を既定に戻さない: 記録で探すか既定のポートに移ると、打った人が指したのと違うサーバーにつなぐか、
/// 違うポートでサーバーを起動する。
pub fn parse_port(raw : String?) -> Result[Int32?, String] {
  guard raw is Some(text) else { return Ok(None) }
  let bad = "XCEL_PORT は 1 から 65535 の整数で書く: \{text}"
  let p = @string.parse_int(text) catch { _ => return Err(bad) }
  if p >= 1 && p <= 65535 {
    Ok(Some(p))
  } else {
    Err(bad)
  }
}

///|
/// サーバーとチャネルと CLI が手元に置くものの置き場。~/.cache/xcel。HOME が無ければ None。
fn cache_dir() -> String? {
  @env.get_env_var("HOME").map(h => h + "/.cache/xcel")
}

///|
/// トークンのファイル。~/.cache/xcel/token。HOME が無ければ None。
pub fn token_path() -> String? {
  cache_dir().map(d => d + "/token")
}

///|
/// 置いてあるトークン。無いか短ければ None（サーバーが動いたことが無い）。
pub async fn read_token() -> String? {
  guard token_path() is Some(path) else { return None }
  read_token_at(path)
}

///|
/// path に置いてあるトークン。無いか短ければ None。
pub async fn read_token_at(path : String) -> String? {
  guard @fs.exists(path) else { return None }
  let saved = @fs.read_text(path).trim().to_owned()
  if saved.length() >= 32 {
    Some(saved)
  } else {
    None
  }
}

///|
/// path を、cwd を起点にした絶対パスにし、"."、".." と重なった "/" を除く。
/// サーバーが開いたブックと、CLI に渡されたブックが同じかを、この形で比べる。シンボリックリンクはたどらない。
pub fn absolute_path(cwd : String, path : String) -> String {
  let joined = if path.has_prefix("/") { path } else { cwd + "/" + path }
  let parts : Array[String] = []
  for p in joined.split("/") {
    match p.to_owned() {
      "" | "." => ()
      ".." => parts.pop() |> ignore
      s => parts.push(s)
    }
  }
  "/" + parts.join("/")
}

///|
/// 今の作業フォルダを起点にした絶対パス。作業フォルダを読めなければ path のまま。
pub fn absolute(path : String) -> String {
  match @env.current_dir() {
    Some(cwd) => absolute_path(cwd, path)
    None => path
  }
}

///|
/// ブックを比べる形のパス。ファイルがあれば、シンボリックリンクをたどった実のパス（macOS の /tmp は /private/tmp）。
/// 無いか読めなければ absolute。サーバーと CLI の両方がこれで比べる。
pub async fn resolve(path : String) -> String {
  @fs.realpath(path) catch {
    _ => absolute(path)
  }
}

///|
/// 表示の形式の地域（組み込みの番号 14 と 22 の日付の書式など）。CLI とサーバーが同じ書式で表示の文字を出すよう、ここで決める。
pub fn locale() -> @core.Locale {
  @core.Locale::from_lang(time_locale_name(@env.get_env_var))
}

///|
/// 日付と時刻の地域の名前。POSIX の順で LC_ALL、LC_TIME、LANG の、最初に空でない値。どれも無ければ空。
fn time_locale_name(get : (String) -> String?) -> String {
  for name in ["LC_ALL", "LC_TIME", "LANG"] {
    if get(name) is Some(v) && v != "" {
      return v
    }
  }
  ""
}

///|
/// このプロセスの PID。
pub fn own_pid() -> Int32 {
  c_getpid()
}

///|
extern "C" fn c_getpid() -> Int32 = "xcel_getpid"

///|
/// pid のプロセスが動いているか（0 以下を断る理由は process.c）。
pub fn pid_alive(pid : Int32) -> Bool {
  c_pid_alive(pid) != 0
}

///|
extern "C" fn c_pid_alive(pid : Int32) -> Int32 = "xcel_pid_alive"

///|
/// 動いているプロセスの、起動したときの形。古い中身で動いているかを stale_since で比べる元。
/// 起動の時刻は fork した時刻なので、シェルの包み（~/.local/bin/xcel-serve）が本体を exec する数 ms の間に入れ直すと、
/// 新しい中身でも古いと出る。
#derive(Eq, Debug)
pub(all) struct ProcessImage {
  /// exec に渡したパス（絶対パス。symlink はたどらない）
  path : String
  /// 起動した時刻（エポックからのマイクロ秒）
  started : Int64
}

///|
/// pid のプロセスの ProcessImage。プロセスが無い、ほかの利用者のもの、パスが絶対パスでない、macOS でないなど、
/// 読めなければ None。引数の全部を読むので重い（kern.argmax の大きさを確保する）。くり返し比べるなら 1 回だけ読む。
pub fn process_image(pid : Int32) -> ProcessImage? {
  let started = c_proc_start_us(pid)
  guard started >= 0L else { return None }
  let buf = FixedArray::make(4096, b'\x00')
  let n = c_proc_exec_path(pid, buf, buf.length())
  guard n > 0 && buf[0] == b'/' else { return None }
  let path = @utf8.decode_lossy(Bytes::makei(n, i => buf[i]))
  Some({ path, started, })
}

///|
/// image のプロセスが古い中身で動いているか。起動した後に、起動したパス（symlink ならたどった先）のファイルが
/// 更新されていれば古い。ファイルを読めなければ None（古くないとは言えない）。
/// WHY 中身でなく時刻で比べる: scripts/install.sh は rename で入れ替えるので、動いているプロセスは古い中身のまま走り、
/// パスは新しいファイルを指す。中身の印をプロセスに持たせる形では、印を持たない前の版のプロセスを見分けられない。
/// install.sh は中身が同じファイルを置き換えないので、時刻が進めば中身も違う。
/// チャネル（xcel channel の自己診断。image を 1 回だけ読んで 2 秒ごとに比べる）と xcel channels（process_stale）が、
/// これで比べる。
pub fn stale_since(image : ProcessImage) -> Bool? {
  let path = @utf8.encode(image.path + "\u0000")
  let modified = c_file_mtime_us(path)
  guard modified >= 0L else { return None }
  Some(modified > image.started)
}

///|
/// pid のプロセスが古い中身で動いているか（process_image を読んで stale_since で比べる）。読めなければ None。
pub fn process_stale(pid : Int32) -> Bool? {
  process_image(pid).bind(stale_since)
}

///|
extern "C" fn c_proc_start_us(pid : Int32) -> Int64 = "xcel_proc_start_us"

///|
#borrow(buf)
extern "C" fn c_proc_exec_path(
  pid : Int32,
  buf : FixedArray[Byte],
  cap : Int32,
) -> Int32 = "xcel_proc_exec_path"

///|
#borrow(path)
extern "C" fn c_file_mtime_us(path : Bytes) -> Int64 = "xcel_file_mtime_us"

///|
/// 動いている xcel-serve の 1 つ。servers_dir の下の、ポートの名前のファイルに、PID と開いたブックを書いて残す。
/// WHY 残す: XCEL_PORT を変えて 2 つめのサーバーを起動すると、チャネル（xcel channel）は既定のポートしか知らず、
/// そのブックのコメントが Claude Code に届かなかった。チャネルはこの記録で、動いているサーバー全部につなぐ。
/// CLI は、この記録の book で、渡されたブックを開いたサーバーのポートを決める（lookup_server）。
#derive(Eq, Debug)
pub(all) struct RunningServer {
  port : Int32
  pid : Int32
  /// 開いたブックの、resolve で比べる形のパス。--demo（ファイルを開いていない）と、book を書かない前の版のサーバーは None
  book : String?
}

///|
/// 動いているサーバーの記録の置き場。~/.cache/xcel/servers（トークンと同じ所）。HOME が無ければ None。
pub fn servers_dir() -> String? {
  cache_dir().map(d => d + "/servers")
}

///|
/// 使い捨てのプロファイルの名前の頭。名前は shot-<そのプロファイルを使う xcel shot の PID>。
let shot_prefix = "shot-"

///|
/// xcel shot が起動する Chrome の使い捨てのプロファイル。~/.cache/xcel/shot-<このプロセスの PID>。HOME が無ければ None。
pub fn shot_profile_dir() -> String? {
  cache_dir().map(d => d + "/" + shot_prefix + "\{own_pid()}")
}

///|
/// ~/.cache/xcel の下の名前 names のうち、前の xcel shot が消せずに残したプロファイル。名前が shot-<PID> の形で、
/// PID が自分（me）でなく、生きていない（alive が偽）もの。生きている PID のものは、ほかの xcel shot が使っている。
pub fn stale_shot_dirs(
  names : Array[String],
  alive : (Int32) -> Bool,
  me : Int32,
) -> Array[String] {
  names.filter(n => {
    guard n.strip_prefix(shot_prefix) is Some(rest) else { return false }
    let pid = @string.parse_int(rest) catch { _ => return false }
    // shot_profile_dir が作る綴りだけ（shot-015、shot-+1 は作らない）
    "\{pid}" == rest.to_owned() && pid > 0 && pid != me && !alive(pid)
  })
}

///|
/// 前の xcel shot が消せずに残したプロファイル（stale_shot_dirs のうちフォルダのもの）を消す。読めないか消せなければ、そのままにして
/// 撮影を止めない（次の起動でまた試す）。
/// WHY 名前の PID で決める: 消せずに残るのは、xcel shot が止めた後も Chrome の Helper が書き続けたときで、そのとき
/// xcel shot はもう終わっている。親を失った Helper がまだ書いていれば、消した後に書きかけの一部が残るが、それも次の
/// 起動で消える。Helper の生き死にを調べるより、置き場が溜まらないことを優先した
pub async fn sweep_shot_dirs() -> Unit {
  guard cache_dir() is Some(dir) else { return }
  let names = @fs.readdir(dir) catch { _ => return }
  for n in stale_shot_dirs(names, pid_alive, own_pid()) {
    let path = dir + "/" + n
    // 置き場はフォルダ。同じ名前のファイルとリンクは xcel shot が作ったものでないので触らない
    let kind = @fs.kind(path, follow_symlink=false) catch { _ => continue }
    guard kind is Directory else { continue }
    @fs.remove(path, recursive=true, allow_missing=true) catch {
      _ => ()
    }
  }
}

///|
/// dir に、port で待つこのプロセスと、開いたブック book（resolve の形。--demo なら None）の記録を書き、そのパスを返す。
/// サーバーは終わるときにこれを消す。同じポートの古い記録（止まったサーバーの残り）は上書きする。
/// ポートは同時に 1 つのプロセスしか待てない。
pub async fn register_server(
  dir : String,
  port : Int32,
  book : String?,
) -> String {
  @fs.mkdir(dir, permission=0o700, recursive=true, allow_existing=true)
  let path = dir + "/" + port.to_string()
  @fs.write_text(path, record_text(own_pid(), book), permission=0o600)
  path
}

///|
/// 記録の中身。{"pid": 123, "book": "/a/b.xlsx"}（book が None なら書かない）。
fn record_text(pid : Int32, book : String?) -> String {
  let o : Map[String, Json] = { "pid": Json::number(pid.to_double()) }
  if book is Some(b) {
    o["book"] = Json::string(b)
  }
  Json::object(o).stringify() + "\n"
}

///|
/// 記録の中身を（PID, ブック）に読む。前の版のサーバーが書いた PID だけの形（"123\n"）は、ブックを None にする。
/// 読めなければ None。
fn parse_record(text : String) -> (Int32, String?)? {
  let t = text.trim().to_owned()
  let old = Some(@string.parse_int(t)) catch { _ => None }
  if old is Some(pid) {
    return Some((pid, None))
  }
  let j = @json.parse(t) catch { _ => return None }
  guard j is Object(o) && o.get("pid") is Some(Number(n, ..)) else {
    return None
  }
  match o.get("book") {
    None => Some((n.to_int(), None))
    Some(String(b)) => Some((n.to_int(), Some(b)))
    Some(_) => None
  }
}

///|
/// dir の記録のうち、PID が alive なものを、ポートの順に返す。dir が無いか読めなければ空。
/// 名前がポートの数でないファイル、中身を読めないファイル（parse_record）、止まったサーバー（SIGKILL などで消せなかった記録）は除く。
pub async fn running_servers_in(
  dir : String,
  alive : (Int32) -> Bool,
) -> Array[RunningServer] {
  let names = @fs.readdir(dir) catch { _ => return [] }
  let found : Array[RunningServer] = []
  for name in names {
    let port = @string.parse_int(name) catch { _ => continue }
    let text = @fs.read_text(dir + "/" + name) catch { _ => continue }
    guard parse_record(text) is Some((pid, book)) else { continue }
    if alive(pid) {
      found.push({ port, pid, book, })
    }
  }
  found.sort_by_key(s => s.port)
  found
}

///|
/// この Mac で動いている xcel-serve（servers_dir の記録のうち、PID が動いているもの）。
pub async fn running_servers() -> Array[RunningServer] {
  match servers_dir() {
    Some(dir) => running_servers_in(dir, pid_alive)
    None => []
  }
}

///|
/// 動いているサーバーの記録から、あるブックを開いたものを探した結果。
#derive(Eq, Debug)
pub(all) enum ServerLookup {
  /// そのブックを開いたサーバーが 1 つだけある
  Found(RunningServer)
  /// 同じブックを 2 つ以上のサーバーが開いている（ポートの順）。どちらに書くかを決められないので、つながない
  Duplicated(Array[RunningServer])
  /// そのブックを開いたサーバーが無い。中身は動いているサーバーの全部（断りの文に出す一覧）
  Missing(Array[RunningServer])
}

///|
/// 動いているサーバー running（running_servers の答え）のうち、book（resolve の形）を開いたものを探す。
/// 記録の book が None のサーバー（--demo と前の版）は、どのブックとも合わないとする。
/// WHY 記録だけで決めて、つないで確かめるのは呼ぶ側: 記録は PID が使い回されると古いまま残るので、
/// 選んだサーバーの GET /api/book の path を呼ぶ側が確かめる。
pub fn lookup_server(
  running : Array[RunningServer],
  book : String,
) -> ServerLookup {
  match running.filter(s => s.book == Some(book)) {
    [one] => Found(one)
    [] => Missing(running)
    many => Duplicated(many)
  }
}

///|
/// 動いているサーバーの記録 running の各々に、GET /api/book で開いたブックを聞いた結果。
#derive(Eq, Debug)
pub(all) struct AskedServers {
  /// 答えたサーバー。book は記録でなく返事の path（--demo は None）。つながらない記録は入れない
  servers : Array[RunningServer]
  /// つながったが返事を読めなかった（xcel と xcel-serve の版の食い違い）サーバーのポート。book は記録のまま servers にも入る
  unreadable : Array[Int32]
}

///|
/// running の各々のポートに token でつなぎ、開いたブックを聞く。CLI がつなぐ先を探すのと、xcel-serve が同じブックの
/// 2 台目を断るのが、これを通して同じに決める。
/// WHY 記録だけで決めない: 記録は PID が使い回されると、サーバーがいないのに残る。記録だけで決めると、CLI は
/// 「起動してから打つ」と言い、xcel-serve は「開いている」と言って起動せず、記録を手で消すまでそのブックを開けない。
/// 前の版のサーバーは記録にブックを書かないので、聞かないと照らせない。
pub async fn ask_servers(
  running : Array[RunningServer],
  token : String,
) -> AskedServers {
  let servers : Array[RunningServer] = []
  let unreadable : Array[Int32] = []
  let headers = Map([(@http.CaseInsensitiveString("x-xcel-token"), token)])
  for s in running {
    let body = try {
      let (_, body) = @http.get(
        "http://127.0.0.1:\{s.port}" + @view.Route::Book.path(),
        headers~,
      )
      body.json()
    } catch {
      // つながらない（落ちた、PID を使い回した記録）か、JSON でない
      _ => continue
    }
    match @view.BookReply::of_json(body) {
      Ok(reply) => servers.push({ ..s, book: reply.path, })
      Err(_) => {
        servers.push(s)
        unreadable.push(s.port)
      }
    }
  }
  { servers, unreadable, }
}
