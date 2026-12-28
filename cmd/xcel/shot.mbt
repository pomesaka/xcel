///|
/// `xcel shot`。動いている xcel-serve の画面と同じ描き方で、シートの範囲の格子を PNG にする（流れは @view の shot.mbt）。
/// CLI がするのは、印を作る、headless の Chrome を起動する、結果を待つ、Chrome を止めて後を片付ける、の 4 つだけ。

///|
/// 結果を待つ上限（ミリ秒）。
let shot_wait_ms : Int32 = 30000

///|
/// 結果を聞き直す間隔（ミリ秒）。
let shot_poll_ms : Int32 = 100

///|
/// profile を消せないときに試し直す間（ミリ秒）。Chrome の本体が終わった後も、Helper（網のサービスなど）が
/// 少しの間 profile の Default に書くことがあり、その間は消すと "Directory not empty" で失敗する。
/// 外から見た Helper の残りは 100ms ほどだった（2026-12-28）
let profile_remove_ms : Int32 = 2000

///|
/// profile を消し直す間隔（ミリ秒）。
let profile_remove_poll_ms : Int32 = 100

///|
/// Chrome の標準エラーの末尾から、断りの文に入れる字数。
let chrome_stderr_tail : Int32 = 600

///|
/// `xcel shot` の引数。
// derive はテストの比較だけが使う
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct ShotCommand {
  path : String
  sheet : String?
  /// 読めることを確かめた A1 の範囲
  range : String?
  scale : Int32
  out : String
}

///|
fn parse_shot(rest : Array[String]) -> ShotCommand raise UsageError {
  let (pos, flags) = parse_flags(rest, ["sheet", "range", "scale", "out"])
  guard pos is [path] else { raise UsageError(usage_of("shot")) }
  guard flags.get("out") is Some(out) && out != "" else {
    raise UsageError("--out <out.png> が要る。" + usage_of("shot"))
  }
  let range = parse_range(flags.get("range")).map(r => r.to_a1())
  let scale = match flags.get("scale") {
    None => @view.shot_default_scale
    Some(s) => {
      let n = @string.parse_int(s) catch {
        _ =>
          raise UsageError(
            "bad --scale \{s}: \{@view.shot_min_scale} から \{@view.shot_max_scale} の整数",
          )
      }
      guard n >= @view.shot_min_scale && n <= @view.shot_max_scale else {
        raise UsageError(
          "bad --scale \{s}: \{@view.shot_min_scale} から \{@view.shot_max_scale} の整数",
        )
      }
      n
    }
  }
  { path, sheet: flags.get("sheet"), range, scale, out, }
}

///|
/// 試す Chrome の実行ファイルの順。XCEL_CHROME があればそれだけ（無いパスなら、ほかの Chrome で撮らずに断るため）。
/// 無ければ macOS の既定の置き場、PATH の google-chrome、chromium の順。
fn chrome_candidates(env : String?, path_dirs : Array[String]) -> Array[String] {
  if env is Some(p) && p != "" {
    return [p]
  }
  let out = [
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", "/Applications/Chromium.app/Contents/MacOS/Chromium",
    "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
  ]
  for
    name in [
      "google-chrome", "google-chrome-stable", "chromium", "chromium-browser",
    ] {
    for d in path_dirs {
      if d != "" {
        out.push(d + "/" + name)
      }
    }
  }
  out
}

///|
/// 候補のうち、最初に実行できるもの。無ければ断る文。
async fn find_chrome() -> String {
  let env = @env.get_env_var("XCEL_CHROME")
  let dirs = @env.get_env_var("PATH")
    .unwrap_or("")
    .split(":")
    .map(s => s.to_owned())
    .to_array()
  for p in chrome_candidates(env, dirs) {
    if @fs.can_execute(p) {
      return p
    }
  }
  raise UsageError(chrome_missing(env))
}

///|
/// Chrome が見つからないときの断りの文。env は XCEL_CHROME。
fn chrome_missing(env : String?) -> String {
  match env {
    Some(p) if p != "" =>
      "XCEL_CHROME の \{p} を実行できない。Chrome か Chromium の実行ファイルのパスを入れる"
    _ =>
      "Chrome が見つからない。XCEL_CHROME に Chrome か Chromium の実行ファイルのパスを入れる"
  }
}

///|
/// 撮影のページの URL。印の id を # の後ろに置く（サーバーへ送られず、ログに残らない）。トークンは入れない。
fn shot_url(base : String, id : String) -> String {
  base + @view.shot_page_path + "#" + @view.shot_hash_key + "=" + id
}

///|
/// Chrome の起動の引数。トークンを入れない（ps に見える）。url は撮影のページで、# の後ろは 1 回だけ効く印の id。
fn chrome_args(profile : String, url : String) -> Array[String] {
  [
    "--headless=new",
    "--no-first-run",
    "--no-default-browser-check",
    "--disable-extensions",
    "--disable-sync",
    "--hide-scrollbars",
    "--user-data-dir=" + profile,
    url,
  ]
}

///|
/// 待った結果。
// derive はテストの表示だけが使う
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum ShotWait {
  /// 撮影のページが結果を返した
  Got(@view.ShotOutcome)
  /// 結果より先に Chrome が終わった（終了コード, 標準エラーの末尾）
  ChromeExited(Int32, String)
  /// 印が消えていた
  Gone
  /// 上限まで待っても届かなかった
  TimedOut
}

///|
/// 1 回聞いた結果と Chrome の終了から、待ちを終えるか。終えるなら待った結果。Chrome が終わっていても、結果が届いて
/// いれば結果を使う（撮ってから終わる順もある）。tail は Chrome の標準エラーの末尾。
fn shot_wait_step(
  poll : @view.ShotPoll,
  exited : Int32?,
  tail : String,
) -> ShotWait? {
  match (poll, exited) {
    (Finished(o), _) => Some(Got(o))
    (Gone, _) => Some(Gone)
    (Pending, Some(code)) => Some(ChromeExited(code, tail))
    (Pending, None) => None
  }
}

///|
/// 待った結果を、成功なら PNG の base64、失敗なら断る文にする。待ちの上限と、ページの失敗、Chrome の終了を取り違えない。
fn shot_wait_result(w : ShotWait) -> Result[String, String] {
  match w {
    Got(Png(b)) => Ok(b)
    Got(Failed(m)) => Err("撮影のページが描けなかった: \{m}")
    ChromeExited(code, tail) =>
      Err(
        "Chrome が撮る前に終わった（終了コード \{code}）" +
        (if tail == "" { "" } else { ": " + tail }),
      )
    Gone =>
      Err(
        "撮影の印が消えていた（xcel-serve を起動し直したか、期限が過ぎた）。もう一度打つ",
      )
    TimedOut =>
      Err(
        "\{shot_wait_ms / 1000} 秒待っても撮影のページから結果が届かない。xcel-serve の画面（/）を開けるかを確かめる",
      )
  }
}

///|
/// 文字の末尾の n 字（前の行の途中で切れたら、次の改行の後から）。
fn text_tail(s : String, n : Int32) -> String {
  let chars = s.trim(chars=" \n\r\t").to_owned().to_array()
  if chars.length() <= n {
    return String::from_array(chars)
  }
  let mut from = chars.length() - n
  // 行の途中から始まるなら、次の改行の後から
  for i in from..<chars.length() {
    if chars[i] == '\n' {
      from = i + 1
      break
    }
  }
  String::from_array(chars[from:])
}

///|
/// base64 を戻す。読めなければ None。
fn base64_decode(s : String) -> Bytes? {
  let value = fn(c : Char) -> Int32 {
    match c {
      'A'..<='Z' => c.to_int() - 'A'.to_int()
      'a'..<='z' => c.to_int() - 'a'.to_int() + 26
      '0'..<='9' => c.to_int() - '0'.to_int() + 52
      '+' => 62
      '/' => 63
      _ => -1
    }
  }
  let out = []
  let mut acc = 0
  let mut bits = 0
  for c in s {
    if c == '=' {
      break
    }
    let v = value(c)
    if v < 0 {
      return None
    }
    acc = ((acc << 6) | v) & 0xffffff
    bits += 6
    if bits >= 8 {
      bits -= 8
      out.push(((acc >> bits) & 0xff).to_byte())
    }
  }
  Some(Bytes::from_array(out))
}

///|
/// サーバーの断りの返事の error の文。無ければ返事のまま。
fn reply_error(j : Json) -> String {
  match j {
    Object(o) =>
      match o.get("error") {
        Some(String(m)) => m
        _ => j.stringify()
      }
    _ => j.stringify()
  }
}

///|
/// 標準出力に出す JSON。
fn shot_output(cmd : ShotCommand, spec : @view.ShotSpec) -> Json {
  {
    "out": Json::string(cmd.out),
    "sheet": Json::string(spec.sheet),
    "range": Json::string(spec.range),
    "width": Json::number(spec.width.to_double()),
    "height": Json::number(spec.height.to_double()),
    "scale": Json::number(spec.scale.to_double()),
  }
}

///|
/// 撮る。標準出力に出す JSON と、標準エラーに出す警告を返す。断るときは UsageError。
async fn run_shot(cmd : ShotCommand) -> ShotDone {
  let server = match find_server(cmd.path) {
    Ok(s) => s
    Err(no) => raise UsageError(no.message())
  }
  check_build(server, cmd.path, allowed=true)
  let req : @view.ShotRequest = {
    sheet: cmd.sheet,
    range: cmd.range,
    scale: cmd.scale,
  }
  // 前の xcel shot が消せずに残したプロファイルを消す。消せなくても撮る。印は 60 秒で消えるので、印を取る前に消す
  @local.sweep_shot_dirs()
  let (code, j) = send(server, Shot(Start), Some(req.to_json()))
  if code != 200 {
    raise UsageError(reply_error(j))
  }
  let spec = match @view.ShotSpec::of_json(j) {
    Ok(s) => s
    Err(m) =>
      raise UsageError(
        "xcel-serve の返事を読めない（\{m}）。xcel と xcel-serve を同じ版でビルドし直す",
      )
  }
  let chrome = find_chrome()
  guard @local.shot_profile_dir() is Some(profile) else {
    raise UsageError(
      "HOME が無いので、Chrome の一時の置き場を決められない",
    )
  }
  let url = shot_url(server.conn.base, spec.id)
  // 後片付けは成否に依らない。誤りは run_chrome が理由を分けて投げ、消せなかったことはその理由に添える
  let wait = run_chrome(server, chrome, profile, url, spec.id) catch {
    e => raise with_left_profile(e, remove_profile(profile))
  }
  let left = remove_profile(profile)
  let png = match shot_wait_result(wait) {
    Ok(b) => b
    Err(m) => raise with_left_profile(UsageError(m), left)
  }
  guard base64_decode(png) is Some(bytes) else {
    raise with_left_profile(
      UsageError("撮影のページが返した PNG を読めない"),
      left,
    )
  }
  @fs.write_binary(cmd.out, bytes) catch {
    e =>
      raise with_left_profile(
        UsageError("--out の \{cmd.out} に書けない: \{e}"),
        left,
      )
  }
  { out: shot_output(cmd, spec).stringify(), warning: left.map(shot_warning), }
}

///|
/// 撮れたときの出力。warning は標準エラーに出す 1 行の JSON（撮れたが profile を消せなかった）。
priv struct ShotDone {
  out : String
  warning : String?
}

///|
/// 撮れたが profile を消せなかったときに、標準エラーに出す JSON。
fn shot_warning(left : String) -> String {
  let j : Json = { "warning": Json::string(left) }
  j.stringify()
}

///|
/// 誤りに、profile を消せなかったことを添える。元の理由は前に残す。
fn with_left_profile(e : Error, left : String?) -> Error {
  guard left is Some(l) else { e }
  UsageError("\{error_message(e)}。\{l}")
}

///|
/// 消せなかった profile の文。
fn left_profile_message(profile : String, reason : String) -> String {
  "Chrome の一時の置き場 \{profile} を消せなかった（\{reason}）。撮影の Chrome が止まってから消してよい"
}

///|
/// profile を消す。Helper が書き終えるまで間を置いて試し直し、最初の失敗から profile_remove_ms を過ぎても消せなければ
/// 理由の文を返す（投げない）。remove は消す関数、wait は待つ関数（テストが差し替える）。
async fn remove_profile(
  profile : String,
  remove~ : async (String) -> Unit = p => {
    @fs.remove(p, recursive=true, allow_missing=true)
  },
  wait~ : async (Int32) -> Unit noraise = @async.sleep,
) -> String? {
  let mut elapsed = 0
  while true {
    remove(profile) catch {
      e => {
        if elapsed >= profile_remove_ms {
          return Some(left_profile_message(profile, "\{e}"))
        }
        wait(profile_remove_poll_ms)
        elapsed += profile_remove_poll_ms
        continue
      }
    }
    return None
  }
  // while true は break しないので届かない。while の値の型のために置く
  None
}

///|
/// Chrome を起動して結果を待ち、止める。止めるのは、ここで起動したプロセスだけ（task group を抜けると止まる）。
async fn run_chrome(
  server : Server,
  chrome : String,
  profile : String,
  url : String,
  id : String,
) -> ShotWait {
  @fs.mkdir(profile, permission=0o700, recursive=true, allow_existing=true)
  let log = profile + "/chrome-stderr.log"
  let mut result = TimedOut
  @async.with_task_group(async fn(group) {
    let p = @process.spawn(
      group,
      chrome,
      chrome_args(profile, url),
      stdin=Empty,
      stdout=Discard,
      stderr=ToFile(log),
      no_wait=true,
    ) catch {
      e => raise UsageError("Chrome を起動できない（\{chrome}）: \{e}")
    }
    let mut waited = 0
    while waited < shot_wait_ms {
      let exited = p.try_wait() catch { _ => Some(-1) }
      // 終わる前に結果が届いていれば、結果を使う
      let (code, j) = send(server, Shot(Result), None, query=[("id", id)])
      if code != 200 {
        raise UsageError(
          "xcel-serve が撮影の結果を返さない（\{code}）: " +
          reply_error(j),
        )
      }
      let poll = match @view.ShotPoll::of_json(j) {
        Ok(p) => p
        Err(m) =>
          raise UsageError(
            "撮影の結果を読めない（\{m}）。xcel と xcel-serve を同じ版でビルドし直す",
          )
      }
      let tail = if exited is Some(_) {
        text_tail(@fs.read_text(log) catch { _ => "" }, chrome_stderr_tail)
      } else {
        ""
      }
      if shot_wait_step(poll, exited, tail) is Some(w) {
        result = w
        break
      }
      @async.sleep(shot_poll_ms)
      waited += shot_poll_ms
    }
    p.cancel()
  })
  result
}
