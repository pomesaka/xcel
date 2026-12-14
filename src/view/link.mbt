///|
/// セルのリンクの行き先を、画面がどう開くかに読む。行き先は、HYPERLINK の式、xlsx のハイパーリンクの部品、
/// 値の文字の順に最初のもの（cell_link）。

///|
/// 画面が ⌘-クリックしたセルのリンクをどう開くか。
#derive(Eq, Debug)
pub(all) enum LinkTarget {
  /// ブラウザの別のタブで開く URL（http、https、mailto だけ）
  Web(String)
  /// ブックの中の行き先（`#Sheet2!A1`）。sheet が None なら今のシート
  InBook(sheet~ : String?, range~ : @core.Range)
  /// ブックのフォルダを起点にした相対パス（%xx を戻した、`/` 区切りの文字）。区画に空、`.`、`..`、`.` で始まる名前を
  /// 含まず、拡張子は .md、.html、.htm。サーバーの `GET /files/` が出す。fragment は `#` の後ろ（%xx のまま）で、
  /// 開いた HTML の中の場所（ハイパーリンクの部品の Target と location の両方を持つ行き先は `page.html#場所` になる）
  File(String, fragment~ : String?)
  /// 開かない行き先。理由は帯に出す文
  Refused(String)
}

///|
/// ブラウザで開いてよい URL の scheme。file: や javascript: のように、手元のファイルや画面のスクリプトに届くものは開かない。
let web_schemes : Array[String] = ["http", "https", "mailto"]

///|
/// link を読む。`#` で始まればブックの中（シート名は `'…'` で囲んでよく、`''` は `'` 1 つ）、
/// scheme が http、https、mailto なら Web、ほかは Refused。
/// FIXME: `#名前`（定義された名前への行き先）と、ほかのブック（`[Book.xlsx]Sheet1!A1`）は、まだ開かない
pub fn link_target(link : String) -> LinkTarget {
  if link.has_prefix("#") {
    return in_book_target(link)
  }
  match link_scheme(link) {
    Some(s) if web_schemes.contains(s.to_lower()) => Web(link)
    Some(s) =>
      Refused(
        "\{s}: のリンクは開かない（開くのは http、https、mailto だけ）",
      )
    None => file_target(link)
  }
}

///|
/// 開けるファイルの拡張子（小文字）。ブックの隣の xlsx、.env、鍵のファイルを出さないために絞る。
let file_extensions : Array[String] = [".md", ".html", ".htm"]

///|
/// 拡張子が .md（大文字小文字を区別しない）のパスか。サーバーの /files/ が、生の文字で出すかを決める。
pub fn is_markdown_path(path : String) -> Bool {
  path.to_lower().has_suffix(".md")
}

///|
/// scheme の無い行き先を、ブックのフォルダからの相対パスとして読む。最初の `#` で fragment を分け（%xx を戻す前に
/// 分けるので、`%23` はファイル名の `#`）、パスの %xx を戻してから（URL の path なので + は戻さない）、
/// file_path_refusal で確かめる。
fn file_target(link : String) -> LinkTarget {
  let (raw, fragment) = match link.split_once("#") {
    Some((p, f)) => (p.to_owned(), Some(f.to_owned()))
    None => (link, None)
  }
  let path = @url.percent_decode(raw, form=false)
  match file_path_refusal(path) {
    Some(why) => Refused(why)
    None => File(path, fragment~)
  }
}

///|
/// %xx を戻した後のパス path を、ブックのフォルダの下の開けるファイルとして出せない理由。出せるなら None。
/// 空、`\`、`/` で始まる、制御文字を含む、区画に空か `.` で始まるもの（`.`、`..`、隠しファイル）があるもの、
/// 拡張子が .md、.html、.htm でないものを断る。サーバーの /files/ は、symlink をたどった先の名前もこれで確かめる
/// （実際の名前なので %xx を戻さない）。
pub fn file_path_refusal(path : String) -> String? {
  let outside = "ブックのフォルダの外は開けない（\{path}）。資料をブックのフォルダの下に置き、そこからの相対パスをリンクに書く"
  if path.is_empty() ||
    path.contains("\\") ||
    path.has_prefix("/") ||
    path.iter().any(c => c.to_int() < 0x20 || c.to_int() == 0x7F) {
    return Some(outside)
  }
  for seg in path.split("/") {
    if seg is ("" | "." | "..") {
      return Some(outside)
    }
    if seg.has_prefix(".") {
      return Some(
        ". で始まる名前（\{seg}）は開かない。資料の名前か、その上のフォルダの名前を . で始まらないものに変える",
      )
    }
  }
  let lower = path.to_lower()
  guard file_extensions.iter().any(e => lower.has_suffix(e)) else {
    return Some(
      "このファイル（\{path}）は開かない。開けるのは .md と .html だけで、ほかの種類は Finder などで開く",
    )
  }
  None
}

///|
/// File のパスを開く、サーバーの `GET /files/` の path。区画ごとに、英数字と `-._~` のほかを %xx に逃がす（`#` と `?` を
/// URL の区切りに読ませない）。サーバーは同じ link_target で読み戻す。fragment があれば `#` の後ろに付ける。
pub fn file_url(path : String, fragment? : String) -> String {
  let keep = (c : Char) => {
    c.is_ascii_alphabetic() ||
    c.is_ascii_digit() ||
    c is ('-' | '.' | '_' | '~')
  }
  "/files/" +
  path
  .split("/")
  .map(seg => @url.percent_encode(seg.to_owned(), keep))
  .join("/") +
  fragment.map(f => "#" + f).unwrap_or("")
}

///|
/// 値の文字から導くリンク。前後の空白を除いた全体が、空白を含まない http か https の URL か、開けるファイルの
/// 相対パス（File）のときだけ、その文字。文中の URL は拾わない（格子は canvas で、セルの中の文字の位置で押し分けられない）。
/// 開けない文字はただの文字なので、理由を返さず None にする。
pub fn text_link(text : String) -> String? {
  let t = text.trim().to_owned()
  if t.is_empty() || t.contains(" ") || t.contains("\t") || t.contains("\n") {
    return None
  }
  match link_target(t) {
    Web(_) if link_scheme(t).map(s => s.to_lower()) is Some("http" | "https") =>
      Some(t)
    File(_, ..) => Some(t)
    _ => None
  }
}

///|
/// セルのリンクの行き先。HYPERLINK の式の行き先（formula）、そのセルを含むハイパーリンクの部品の行き先（part）、
/// 値の文字（text。text_link で読む）の順に、最初にあるもの。
/// WHY 式を部品より先にする: Excel は部品が勝つが、部品は xcel から書けない。式を先にすると、エージェントが式を
/// 書き換えて行き先を直せる
pub fn cell_link(
  formula~ : String?,
  part~ : String?,
  text~ : String?,
) -> String? {
  match (formula, part) {
    (Some(f), _) => Some(f)
    (None, Some(p)) => Some(p)
    (None, None) => text.bind(text_link)
  }
}

///|
/// URL の scheme（`:` の前）。英字で始まり、英数字と `+`、`-`、`.` だけが続くもの（RFC 3986）。無ければ None。
/// 1 文字は Windows のドライブ（`C:\a.xlsx`）なので scheme と見ない。
fn link_scheme(link : String) -> String? {
  guard link.find(":") is Some(i) && i > 1 else { return None }
  let s = link.clamped_view(end=i)
  for k, ch in s {
    let ok = ch.is_ascii_alphabetic() ||
      (k > 0 && (ch.is_ascii_digit() || ch is ('+' | '-' | '.')))
    if !ok {
      return None
    }
  }
  Some(s.to_owned())
}

///|
/// `#` の後を、シート名と範囲に分けて読む。
fn in_book_target(link : String) -> LinkTarget {
  let body = link.clamped_view(start=1)
  let (sheet, at) = match body.rev_find("!") {
    Some(i) =>
      (
        Some(unquote_sheet(body.clamped_view(end=i))),
        body.clamped_view(start=i + 1),
      )
    None => (None, body)
  }
  let cells = at.to_owned().replace_all(old="$", new="").to_upper()
  match (sheet, @core.Range::parse(cells)) {
    (Some(""), _) =>
      Refused("リンクの行き先（\{link}）のシート名が空")
    (_, Some(range)) => InBook(sheet~, range~)
    (_, None) =>
      Refused(
        "リンクの行き先（\{link}）の番地を読めない（名前への行き先は、まだ開けない）",
      )
  }
}

///|
/// `'…'` で囲んだシート名を外し、中の `''` を `'` にする。囲んでいなければそのまま。
fn unquote_sheet(s : StringView) -> String {
  if s.length() >= 2 && s.has_prefix("'") && s.has_suffix("'") {
    s
    .clamped_view(start=1, end=s.length() - 1)
    .to_owned()
    .replace_all(old="''", new="'")
  } else {
    s.to_owned()
  }
}
