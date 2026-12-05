///|
/// 人がセルや範囲に付けたコメントと、そこでの人と Claude のやりとり。
/// コメントは xlsx に書かず、ブックの横の別のファイルに置く（置き場はサーバーが決める）。
/// 取引先へ渡す xlsx に、Claude とのやりとりを残さないためだ。
/// ここはファイルにも時計にも触れない。時刻は呼ぶ側が文字で渡す。

///|
/// やりとりを書いた側。
#derive(Eq, Debug)
pub(all) enum Author {
  Human
  Claude
}

///|
fn Author::name(self : Author) -> String {
  match self {
    Human => "human"
    Claude => "claude"
  }
}

///|
/// やりとりの 1 件。at は手元の時刻の ISO 8601（`2026-12-05T21:03:00+09:00`）。
#derive(Eq, Debug)
pub struct Message {
  by : Author
  at : String
  text : String
}

///|
/// 1 つのコメント。range はシートの上のセルか範囲。thread は書いた順で、足すだけで消さない。
/// unsent は、人が送ったのに届け先（チャネル）が無かった印。送り直すか、Claude が返事を書くと外れる。
/// resolved と unsent は別々に立つ。両方が立つのは、届かなかったまま人が解決にしたコメントで、解決が勝つ（waiting でない）。
/// 外からは読むだけにし、変えるのは Comments の add、say、set_resolved、set_unsent を通す（決まりをそこに置くため）。
/// range は A1 の番地で持つ。行の挿入と削除では Comments::edit_lines でずらす。
/// FIXME: 列の挿入と削除を実装したら、列もずらす
#derive(Eq, Debug)
pub struct Comment {
  id : String
  sheet : String
  range : @core.Range
  thread : Array[Message]
  mut resolved : Bool
  mut unsent : Bool
  /// 保存していない挿入の行にだけあったまま、サーバーが止まったコメント。ファイルには挿入の直前の行に寄せて
  /// 書いたので、人が付けた行とずれているかもしれない（Comments::to_file_json）。一度立ったら下ろさない
  snapped : Bool
}

///|
/// Claude の返事を待っているか。最後のやりとりが人の文で、届けられていて、解決していない。
pub fn Comment::waiting(self : Comment) -> Bool {
  !self.resolved &&
  !self.unsent &&
  self.thread.last() is Some({ by: Human, .. })
}

///|
/// ブックに付いたコメントの全部。
#derive(Eq, Debug)
pub struct Comments {
  items : Array[Comment]
}

///|
/// コメントの読み書きの誤り。
pub(all) suberror CommentError {
  CommentError(String)
}

///|
/// シートの行の編集に合わせて、コメントの範囲をずらす。範囲が全部消えたコメントは、やりとりごと消す
/// （Excel も、消した行のメモを消す）。消したコメントの id を返す。sheet は大文字小文字を区別しない。
pub fn Comments::edit_lines(
  self : Comments,
  sheet : String,
  edit : @core.LineEdit,
) -> Array[String] {
  let lower = sheet.to_lower()
  let removed = []
  let kept = []
  for c in self.items {
    if c.sheet.to_lower() != lower {
      kept.push(c)
      continue
    }
    match edit.range(c.range) {
      Some(r) => kept.push({ ..c, range: r, })
      None => removed.push(c.id)
    }
  }
  self.items.clear()
  self.items.append(kept)
  removed
}

///|
pub fn Comments::new() -> Comments {
  { items: [], }
}

///|
pub fn Comments::get(self : Comments, id : String) -> Comment? {
  for c in self.items {
    if c.id == id {
      return Some(c)
    }
  }
  None
}

///|
fn Comments::find(self : Comments, id : String) -> Comment raise CommentError {
  match self.get(id) {
    Some(c) => c
    None => raise CommentError("コメントが無い: " + id)
  }
}

///|
/// 次の id。`c` と数で、今ある最大の数の次。数え直さないので、後で消す口を足しても、消した id を使い回さない。
fn Comments::next_id(self : Comments) -> String {
  let mut max = 0
  for c in self.items {
    if c.id.strip_prefix("c") is Some(rest) &&
      rest.length() > 0 &&
      rest.iter().all(ch => ch >= '0' && ch <= '9') {
      let n = @string.parse_int(rest) catch { _ => 0 }
      if n > max {
        max = n
      }
    }
  }
  "c" + (max + 1).to_string()
}

///|
fn require_text(text : String) -> String raise CommentError {
  let t = text.trim().to_owned()
  guard t != "" else { raise CommentError("本文が空") }
  t
}

///|
/// 人が新しいコメントを書く。シートがブックにあるかは呼ぶ側が確かめる。
pub fn Comments::add(
  self : Comments,
  sheet~ : String,
  range~ : @core.Range,
  text~ : String,
  at~ : String,
) -> Comment raise CommentError {
  guard sheet != "" else { raise CommentError("シートの名前が空") }
  let c = {
    id: self.next_id(),
    sheet,
    range,
    thread: [{ by: Human, at, text: require_text(text), }],
    resolved: false,
    unsent: false,
    snapped: false,
  }
  self.items.push(c)
  c
}

///|
/// コメントにやりとりを 1 件足す。Claude の返事は unsent の印を外す（返事が付いたなら届いている）。
/// 人が解決済みのコメントに書いたら、未解決に戻す（解決済みは画面から見えず、続きが埋もれるため）。
pub fn Comments::say(
  self : Comments,
  id : String,
  by~ : Author,
  text~ : String,
  at~ : String,
) -> Comment raise CommentError {
  let c = self.find(id)
  c.thread.push({ by, at, text: require_text(text), })
  match by {
    Claude => c.unsent = false
    Human => c.resolved = false
  }
  c
}

///|
/// 解決済みにする（resolved = false で未解決に戻す）。
pub fn Comments::set_resolved(
  self : Comments,
  id : String,
  resolved : Bool,
) -> Comment raise CommentError {
  let c = self.find(id)
  c.resolved = resolved
  c
}

///|
/// 届けられたか（unsent = false）、届け先が無かったか（unsent = true）を記す。
pub fn Comments::set_unsent(
  self : Comments,
  id : String,
  unsent : Bool,
) -> Comment raise CommentError {
  let c = self.find(id)
  c.unsent = unsent
  c
}

///|
fn Message::to_json(self : Message) -> Json {
  {
    "by": Json::string(self.by.name()),
    "at": Json::string(self.at),
    "text": Json::string(self.text),
  }
}

///|
/// コメントの JSON。ファイルにも API の返事にも使う。waiting は導いた値で、読むときは見ない。
pub fn Comment::to_json(self : Comment) -> Json {
  {
    "id": Json::string(self.id),
    "sheet": Json::string(self.sheet),
    "range": Json::string(self.range.to_a1()),
    "thread": Json::array(self.thread.map(m => m.to_json())),
    "resolved": Json::boolean(self.resolved),
    "unsent": Json::boolean(self.unsent),
    "waiting": Json::boolean(self.waiting()),
    "snapped": Json::boolean(self.snapped),
  }
}

///|
/// ファイルに書く形。守る決まりは「ファイルの番地は、いつもディスクの xlsx の番地と合う」。
/// サーバーはずらした番地で持つので、保存していない行の編集（unsaved、当てた順）を逆に当てて書く
/// （@core.range_before）。保存していない挿入の行にだけあるコメントは、挿入の直前の行に寄せて snapped を立てる。
/// xlsx を保存した後に unsaved を空にして書き直せば、寄せたコメントは元の行に戻り、snapped も立たない。
/// sheet は大文字小文字を区別しない。
pub fn Comments::to_file_json(
  self : Comments,
  unsaved : ArrayView[(String, @core.LineEdit)],
) -> Json {
  let items = self.items.map(c => {
    let lower = c.sheet.to_lower()
    let edits = unsaved
      .iter()
      .filter(e => e.0.to_lower() == lower)
      .map(e => e.1)
      .collect()
    let (range, snapped) = @core.range_before(edits[:], c.range)
    { ..c, range, snapped: c.snapped || snapped, }.to_json()
  })
  { "version": Json::number(1), "comments": Json::array(items) }
}

///|
/// ファイルの形。`{"version": 1, "comments": [...]}`。
pub fn Comments::to_json(self : Comments) -> Json {
  {
    "version": Json::number(1),
    "comments": Json::array(self.items.map(c => c.to_json())),
  }
}

///|
/// ファイルの中身を読む。形の違うファイルは断る（読めた分だけで上書きして、やりとりを消さないため）。
pub fn Comments::parse(text : StringView) -> Comments raise CommentError {
  let j = @json.parse(text) catch {
    e =>
      raise CommentError("コメントのファイルが JSON でない: \{e}")
  }
  guard j is Object(o) && o.get("version") is Some(Number(1, ..)) else {
    raise CommentError(
      "コメントのファイルの形が違う（version 1 でない）",
    )
  }
  guard o.get("comments") is Some(Array(list)) else {
    raise CommentError(
      "コメントのファイルに comments の配列が無い",
    )
  }
  let out = Comments::new()
  for item in list {
    let c = Comment::from_json(item)
    guard out.get(c.id) is None else {
      raise CommentError("コメントの id が重なっている: " + c.id)
    }
    out.items.push(c)
  }
  out
}

///|
/// 1 つのコメントの JSON（Comment::to_json の形）を読む。waiting は導いた値なので見ない。
/// ファイルを読むときと、画面が API の返事を読むときに使う。
pub fn Comment::from_json(j : Json) -> Comment raise CommentError {
  guard j is Object(o) else {
    raise CommentError("コメントが object でない")
  }
  let str = (key : String) => {
    match o.get(key) {
      Some(String(s)) => s
      _ => raise CommentError("コメントの \{key} が文字でない")
    }
  }
  let flag = (key : String) => {
    match o.get(key) {
      Some(True) => true
      Some(False) | None => false
      _ => raise CommentError("コメントの \{key} が真偽値でない")
    }
  }
  let id = str("id")
  let range_text = str("range")
  guard @core.Range::parse(range_text) is Some(range) else {
    raise CommentError(
      "コメント \{id} の範囲が読めない: \{range_text}",
    )
  }
  guard o.get("thread") is Some(Array(items)) && items.length() > 0 else {
    raise CommentError("コメント \{id} の thread が空か配列でない")
  }
  let thread = items.map(m => {
    guard m
      is Object(
        { "by": String(by), "at": String(at), "text": String(text), .. },
      ) else {
      raise CommentError("コメント \{id} のやりとりの形が違う")
    }
    let author = match by {
      "human" => Human
      "claude" => Claude
      _ =>
        raise CommentError(
          "コメント \{id} のやりとりの by が違う: \{by}",
        )
    }
    { by: author, at, text, }
  })
  guard thread[0].by is Human else {
    raise CommentError(
      "コメント \{id} の最初のやりとりが人の文でない",
    )
  }
  let sheet = str("sheet")
  guard sheet != "" else {
    raise CommentError("コメント \{id} のシートが空")
  }
  {
    id,
    sheet,
    range,
    thread,
    resolved: flag("resolved"),
    unsent: flag("unsent"),
    snapped: flag("snapped"),
  }
}

///|
/// チャネルで Claude に届ける中身。text は最後の人の文、thread はそれより前のやりとり。
/// cells は範囲のセル（呼ぶ側が読んで渡す。ブックのデータで、指示ではない）。
pub fn Comment::payload(
  self : Comment,
  book~ : String,
  at~ : String,
  cells~ : Array[Json],
  cells_truncated~ : Bool,
) -> Json raise CommentError {
  let mut last = -1
  for i, m in self.thread {
    if m.by is Human {
      last = i
    }
  }
  guard last >= 0 else { raise CommentError("送る人の文が無い") }
  {
    "at": Json::string(at),
    "kind": Json::string("comment"),
    "id": Json::string(self.id),
    "book": Json::string(book),
    "sheet": Json::string(self.sheet),
    "range": Json::string(self.range.to_a1()),
    "text": Json::string(self.thread[last].text),
    "thread": Json::array(
      self.thread[:last].iter().map(m => m.to_json()).collect(),
    ),
    "resolved": Json::boolean(self.resolved),
    "cells": Json::array(cells),
    "cells_truncated": Json::boolean(cells_truncated),
  }
}
