///|
/// `GET /files/<相対パス>`。ブックのフォルダの下の .md と .html を出す。画面が、セルのリンク（@view.LinkTarget::File）を
/// ⌘-クリックしたときに別のタブで開く。決まりは次のとおり。
/// - 出すのはブックのフォルダの下だけ。パスは @view.link_target と同じ決まりで読み（`..`、絶対パス、隠しファイル、
///   拡張子を断る）、つないだパスの realpath もブックのフォルダの realpath の下で、同じ決まりに合うものだけを出す
///   （フォルダの中の symlink で外か、隠しファイルか、ほかの拡張子へ出られないように）
/// - .md は text/plain で生のまま出す。.html は `Content-Security-Policy: sandbox` を付ける。出す HTML は API と同じ origin で
///   開くので、sandbox で別の origin に置き、スクリプトを止める。どちらも `X-Content-Type-Options: nosniff`
/// - トークンは、ヘッダーか cookie（files_cookie の名前）で受ける。新しいタブへの移動にはヘッダーを付けられず、
///   クエリに入れるとブラウザの履歴にトークンが残るため。cookie は GET /api/book の返事で付ける
/// - ブックが下のフォルダにあると、上のフォルダの資料は開けない（`..` を断るため）

///|
/// 口の path の頭。
let files_prefix = "/files/"

///|
/// トークンを入れる cookie の名前。cookie はポートで分かれないので、名前にポートを入れる（ほかのポートの xcel-serve と
/// 取り違えない）。
fn files_cookie(port : Int32) -> String {
  "xcel-\{port}"
}

///|
/// GET /api/book の返事に付ける Set-Cookie の値。HttpOnly で画面のスクリプトから読めず、SameSite=Strict でほかの
/// サイトからの移動には付かず、Path で /files/ の下にだけ送る。
fn files_set_cookie(port : Int32, token : String) -> String {
  "\{files_cookie(port)}=\{token}; HttpOnly; SameSite=Strict; Path=\{files_prefix}"
}

///|
/// Cookie ヘッダーの値から、名前が name の値。無ければ None。
fn cookie_value(header : String, name : String) -> String? {
  for part in header.split(";") {
    guard part.trim().to_owned().split_once("=") is Some((k, v)) else {
      continue
    }
    if k == name {
      return Some(v.to_owned())
    }
  }
  None
}

///|
/// ブックのフォルダ dir の下の、口の path の後ろ raw（%xx のまま）のファイル。出せるなら（中身, content-type, sandbox を
/// 付けるか）、出せなければ（状態の番号, 理由の文）。
async fn book_file(
  dir : String,
  raw : String,
) -> Result[(Bytes, String, Bool), (Int32, String)] {
  let path = match @view.link_target(raw) {
    // ブラウザは # の後ろを送らないので fragment は無い（%23 はパスの # として読む）
    File(p, ..) => p
    Refused(why) => return Err((404, why))
    Web(_) | InBook(..) =>
      return Err(
        (
          404, "ブックのフォルダの下の .md と .html だけを開ける",
        ),
      )
  }
  let missing = Err(
    (
      404,
      "ファイル（\{path}）が無い。パスは、ブックのフォルダからの相対で書く",
    ),
  )
  let real_dir = @fs.realpath(dir) catch { _ => return missing }
  let real = @fs.realpath("\{dir}/\{path}") catch { _ => return missing }
  // symlink の先も、ブックのフォルダの下の、開ける拡張子のファイルでなければ出さない
  guard real.strip_prefix(real_dir + "/") is Some(rel) &&
    @view.file_path_refusal(rel.to_owned()) is None else {
    return Err(
      (
        404,
        "ブックのフォルダの外は開けない（\{path} はフォルダの外か、開けないファイルを指す）。symlink を外し、ファイルをブックのフォルダの下に置く",
      ),
    )
  }
  let bytes = @fs.read_binary(real) catch { _ => return missing }
  // 種類は、たどった先のファイルの拡張子で決める
  if @view.is_markdown_path(rel.to_owned()) {
    Ok((bytes, "text/plain; charset=utf-8", false))
  } else {
    Ok((bytes, "text/html; charset=utf-8", true))
  }
}

///|
/// GET /files/… の返事を送る。dir はブックのフォルダ（手で組み立てたブックは None）。
async fn send_book_file(
  conn : @http.ServerConnection,
  dir : String?,
  raw : String,
) -> Unit {
  let answer = match dir {
    Some(d) => book_file(d, raw)
    None =>
      Err(
        (
          404, "ファイルから開いたブックでないので、ブックのフォルダが無い",
        ),
      )
  }
  match answer {
    Ok((bytes, content_type, sandbox)) => {
      let headers = [
        ("content-type", content_type),
        ("cache-control", "no-store"),
        ("x-content-type-options", "nosniff"),
        // 開いた HTML が外の画像などを読むときに、手元のファイルのパスを Referer で外へ出さない
        ("referrer-policy", "no-referrer"),
      ]
      if sandbox {
        headers.push(("content-security-policy", "sandbox"))
      }
      conn.send_response(200, "OK", extra_headers=header_map(headers))
      conn.write(bytes)
    }
    Err((status, why)) =>
      send_text(conn, status, "text/plain; charset=utf-8", why)
  }
}
