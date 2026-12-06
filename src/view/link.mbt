///|
/// セルのリンクの行き先（HYPERLINK の link_location）を、画面がどう開くかに読む。

///|
/// 画面が ⌘-クリックしたセルのリンクをどう開くか。
#derive(Eq, Debug)
pub(all) enum LinkTarget {
  /// ブラウザの別のタブで開く URL（http、https、mailto だけ）
  Web(String)
  /// ブックの中の行き先（`#Sheet2!A1`）。sheet が None なら今のシート
  InBook(sheet~ : String?, range~ : @core.Range)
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
    None =>
      Refused(
        "ファイルへのリンク（\{link}）は開かない（開くのは http、https、mailto とブックの中の番地だけ）",
      )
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
