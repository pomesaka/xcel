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
/// トークンのファイル。~/.cache/xcel/token。HOME が無ければ None。
pub fn token_path() -> String? {
  @env.get_env_var("HOME").map(h => h + "/.cache/xcel/token")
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
