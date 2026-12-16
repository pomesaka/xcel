///|
/// CLI（cmd/xcel）とサーバー（cmd/xcel-serve）が同じに決める、手元の決め。
/// サーバーの置き場（ポート）、トークンの置き場、ブックのパスの比べ方。
/// 片方だけ変えると、CLI が動いているサーバーを見つけられなくなるので、ここに 1 つだけ置く。
pub const DEFAULT_PORT : Int32 = 4848

///|
/// サーバーのポート。XCEL_PORT があればそれ、無いか読めなければ DEFAULT_PORT。
pub fn port() -> Int32 {
  match @env.get_env_var("XCEL_PORT") {
    Some(p) => @string.parse_int(p) catch { _ => DEFAULT_PORT }
    None => DEFAULT_PORT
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
  guard token_path() is Some(path) && @fs.exists(path) else { return None }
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
/// 動いている xcel-serve の 1 つ。servers_dir の下の、ポートの名前のファイルに PID を書いて残す。
/// WHY 残す: XCEL_PORT を変えて 2 つめのサーバーを起動すると、チャネル（xcel channel）は既定のポートしか知らず、
/// そのブックのコメントが Claude Code に届かなかった。チャネルはこの記録で、動いているサーバー全部につなぐ。
#derive(Eq, Debug)
pub(all) struct RunningServer {
  port : Int32
  pid : Int32
}

///|
/// 動いているサーバーの記録の置き場。~/.cache/xcel/servers（トークンと同じ所）。HOME が無ければ None。
pub fn servers_dir() -> String? {
  cache_dir().map(d => d + "/servers")
}

///|
/// xcel shot が起動する Chrome の使い捨てのプロファイル。~/.cache/xcel/shot-<このプロセスの PID>。HOME が無ければ None。
pub fn shot_profile_dir() -> String? {
  cache_dir().map(d => d + "/shot-\{own_pid()}")
}

///|
/// dir に、port で待つこのプロセスの記録を書き、そのパスを返す。サーバーは終わるときにこれを消す。
/// 同じポートの古い記録（止まったサーバーの残り）は上書きする。ポートは同時に 1 つのプロセスしか待てない。
pub async fn register_server(dir : String, port : Int32) -> String {
  @fs.mkdir(dir, permission=0o700, recursive=true, allow_existing=true)
  let path = dir + "/" + port.to_string()
  @fs.write_text(path, own_pid().to_string() + "\n", permission=0o600)
  path
}

///|
/// dir の記録のうち、PID が alive なものを、ポートの順に返す。dir が無いか読めなければ空。
/// 名前がポートの数でないファイル、中身が PID の数でないファイル、止まったサーバー（SIGKILL などで消せなかった記録）は除く。
pub async fn running_servers_in(
  dir : String,
  alive : (Int32) -> Bool,
) -> Array[RunningServer] {
  let names = @fs.readdir(dir) catch { _ => return [] }
  let found : Array[RunningServer] = []
  for name in names {
    let port = @string.parse_int(name) catch { _ => continue }
    let text = @fs.read_text(dir + "/" + name) catch { _ => continue }
    let pid = @string.parse_int(text.trim()) catch { _ => continue }
    if alive(pid) {
      found.push({ port, pid, })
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
