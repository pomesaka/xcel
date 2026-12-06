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
/// sheet と range は今のブックの名前と A1 の番地で持ち、行と列の挿入と削除では Comments::edit_lines でずらし、
/// シートの名前の変更では Comments::edit_sheet で付け替える。
/// ファイルに書く名前と番地は place が持つ（保存していない編集では変わらない）。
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
  /// ディスクの xlsx のシートの名前と番地での置き場。ファイルに書く名前と番地
  priv mut place : FilePlace
}

///|
/// コメントの、ディスクの xlsx（最後に保存したブック）のシートの名前と番地での置き場。
/// 守る決まりは「ファイルの名前と番地は、いつもディスクの xlsx と合う」。
/// WHY 今の範囲から逆に求めない: 保存していない削除で縮んだか消えた範囲は、逆に当てても元の広さに戻らない
#derive(Eq, Debug)
priv enum FilePlace {
  /// 保存したブックのシートの名前と番地。保存していない行と列の編集とシートの名前の変更では変わらない。
  /// 保存したら今の名前と範囲に揃える
  OnDisk(String, @core.Range)
  /// 最後の保存の後に足したコメント。ディスクの名前と番地を持たないので、保存していない編集を今の名前と範囲に
  /// 逆に当てて書く（place_on_disk）
  Added
}

///|
/// 保存していないブックの編集の 1 つ。コメントのディスクの名前と番地を、今の名前と範囲から逆にたどるのに、
/// 行と列の編集とシートの編集を当てた順に並べて渡す。Lines のシートの名前は、当てた時点の名前。
#derive(Eq, Debug)
pub(all) enum BookEdit {
  Lines(String, @core.LineEdit)
  Sheet(@core.SheetEdit)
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
  /// 保存していない行か列の削除で範囲が全部消えたコメント。ディスクの xlsx にはまだその行か列があるので、
  /// 保存するまではファイルに残す（起動し直すとディスクの番地で戻る）。画面と API には出さない
  priv gone : Array[Comment]
}

///|
/// コメントの読み書きの誤り。
pub(all) suberror CommentError {
  CommentError(String)
}

///|
/// シートの行か列の編集に合わせて、コメントの範囲をずらす。範囲が全部消えたコメントは、やりとりごと消す
/// （Excel も、消した行のメモを消す）。消したコメントの id を返す。sheet は大文字小文字を区別しない。
/// 消したコメントのうちディスクの番地を持つものは、保存するまでファイルに残す（gone）。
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
      None => {
        removed.push(c.id)
        if c.place is OnDisk(_, _) {
          self.gone.push(c)
        }
      }
    }
  }
  self.items.clear()
  self.items.append(kept)
  removed
}

///|
/// 行か列の削除で消えたか範囲の変わったコメントの控え。Comments::delete_lines が作り、Comments::undo_delete が書き戻す。
/// 項目は（削除の前のコメント、削除の後の範囲。消えたら None、並びの位置）。
pub struct DeletedComments {
  sheet : String
  edit : @core.LineEdit
  priv items : Array[(Comment, @core.Range?, Int32)]
}

///|
/// 行か列を消し（Comments::edit_lines）、元に戻すための控えも返す。消したコメントの id も返す。
pub fn Comments::delete_lines(
  self : Comments,
  sheet : String,
  edit : @core.LineEdit,
) -> (Array[String], DeletedComments) {
  let lower = sheet.to_lower()
  let items = []
  for i, c in self.items {
    if c.sheet.to_lower() == lower {
      let after = edit.range(c.range)
      if after != Some(c.range) {
        items.push(({ ..c, thread: c.thread.copy(), }, after, i))
      }
    }
  }
  (self.edit_lines(sheet, edit), { sheet, edit, items, })
}

///|
/// 削除を元に戻す。同じ位置に足した行か列に合わせて範囲をずらし（edit は足す編集）、消えたコメントを書き戻し、
/// 範囲の変わったコメントのうち今も削除の後の範囲のものを、削除の前の範囲に戻す。書き戻したコメントの id を返す。
/// 削除の後にほかで消したか範囲を変えたコメントは戻さない。
pub fn Comments::undo_delete(
  self : Comments,
  d : DeletedComments,
  edit : @core.LineEdit,
) -> Array[String] {
  // 範囲を戻すかは、足す前の今の範囲（削除の後の位置のまま）で決める
  let shrunk = d.items.filter(p => {
    p.1 is Some(after) && self.get(p.0.id) is Some(now) && now.range == after
  })
  self.edit_lines(d.sheet, edit) |> ignore
  let restored = []
  for p in shrunk {
    if self.get(p.0.id) is Some(now) {
      self.items[self.items.search_by(c => c.id == now.id).unwrap()] = {
        ..now,
        range: p.0.range,
      }
      restored.push(p.0.id)
    }
  }
  for p in d.items {
    if p.1 is Some(_) || self.get(p.0.id) is Some(_) {
      continue
    }
    // 保存の前に消えたコメントは gone にある。ディスクの xlsx にまだその行か列があるので、置き場を持ったまま戻す。
    // gone に無いのは、削除の後に保存したもの。ディスクの xlsx にその行か列は無く、戻すのは保存していない挿入の
    // 行か列なので、保存の後に足したコメントと同じに、保存していない編集を逆にたどって書く
    let c = match self.gone.search_by(g => g.id == p.0.id) {
      Some(k) => self.gone.remove(k)
      None => { ..p.0, place: Added, }
    }
    self.items.insert(
      if p.2 < self.items.length() {
        p.2
      } else {
        self.items.length()
      },
      { ..c, range: p.0.range, },
    )
    restored.push(p.0.id)
  }
  restored
}

///|
/// 範囲の移動（Excel の切り取りと貼り付け）に合わせて、全部が元の範囲の中にあるコメントを先へ動かす。
/// 動かしたコメントの id を返す。一部だけ重なるコメントと、先の範囲で上書きされたセルのコメントは変えない
/// （コメントは人と Claude のやりとりなので、セルの中身と一緒に消さない）。
/// ファイルに書く置き場（place）は変えない。ディスクの xlsx では、保存するまで中身は元の番地にある。
/// FIXME: 保存の後に足したコメント（Added）を動かすと、保存の前にファイルへ書く番地が、ディスクの xlsx の中身の番地とずれる
/// （移動は保存していない編集の並び BookEdit に入らないため）
pub fn Comments::move_range(
  self : Comments,
  mv : @core.RangeMove,
) -> Array[String] {
  let moved = []
  for i, c in self.items {
    match mv.moved_range(c.sheet, c.range) {
      Some(r) => {
        self.items[i] = { ..c, sheet: mv.to_sheet, range: r, }
        moved.push(c.id)
      }
      None => ()
    }
  }
  moved
}

///|
/// 行の並べ替えに合わせて、1 つの行の中にあり、列が並べる範囲の中のコメントを、行と一緒に動かす。動かした id を返す。
/// いくつもの行に掛かるコメントと、列が範囲をはみ出すコメントは動かさない（どの行についていくか決まらない）。
/// ファイルに書く置き場（place）は変えない（範囲の移動と同じ。同じ FIXME がある）。
pub fn Comments::sort_rows(
  self : Comments,
  order : @core.RowOrder,
) -> Array[String] {
  let moved = []
  for i, c in self.items {
    let r = c.range
    guard r.start.row == r.end.row &&
      order.range.contains(r.start) &&
      order.range.contains(r.end) else {
      continue
    }
    match order.moved(c.sheet, r.start) {
      Some(to) => {
        self.items[i] = {
          ..c,
          range: { start: to, end: { ..r.end, row: to.row, }, },
        }
        moved.push(c.id)
      }
      None => ()
    }
  }
  moved
}

///|
pub fn Comments::new() -> Comments {
  { items: [], gone: [], }
}

///|
/// xlsx を保存した。ディスクの名前と番地を今の名前と範囲に揃え、保存していない削除で消えたコメントをファイルからも除く。
/// unsaved は、保存したバイト列に入らなかったブックの編集（当てた順）。ふつうは空。保存を書いている間に
/// 届いた編集だけが入り、その分は今の名前と範囲から逆にたどってディスクの名前と番地にする。
pub fn Comments::saved(self : Comments, unsaved : ArrayView[BookEdit]) -> Unit {
  for c in self.items {
    let (sheet, range, _) = place_on_disk(c, unsaved)
    c.place = OnDisk(sheet, range)
  }
  self.gone.clear()
}

///|
/// 保存していない編集を、コメントの今の名前と範囲から逆にたどった（シートの名前, 番地, 足した行か列の直前に寄せたか）。
/// 保存の後に足したシートのコメントは、今の名前と範囲を返す（ディスクにそのシートは無い）。
fn place_on_disk(
  c : Comment,
  unsaved : ArrayView[BookEdit],
) -> (String, @core.Range, Bool) {
  let mut sheet = c.sheet
  let mut range = c.range
  let mut snapped = false
  for i = unsaved.length() - 1; i >= 0; i = i - 1 {
    let lower = sheet.to_lower()
    match unsaved[i] {
      Lines(s, edit) =>
        if s.to_lower() == lower {
          let (back, s) = edit.range_before(range)
          range = back
          snapped = snapped || s
        }
      Sheet(Rename(from~, to~)) => if to.to_lower() == lower { sheet = from }
      // ディスクにそのシートは無いので、今の名前と範囲で書く
      Sheet(Add(name~)) =>
        if name.to_lower() == lower {
          return (c.sheet, c.range, false)
        }
      Sheet(Delete(..)) => ()
    }
  }
  (sheet, range, snapped)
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
  for c in self.items.iter().concat(self.gone.iter()) {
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
    place: Added,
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
/// ファイルに書く形。守る決まりは「ファイルの名前と番地は、いつもディスクの xlsx と合う」（FilePlace）。
/// ディスクの名前と番地を持つコメントはそれで書く。保存していない削除で消えたコメント（gone）も書く。
/// 最後の保存の後に足したコメントだけは、保存していないブックの編集（unsaved、当てた順）を今の名前と範囲から
/// 逆にたどって書く（place_on_disk）。保存していない挿入の行か列にだけあるものは、直前に寄せて snapped を立てる。
/// シートの名前は大文字小文字を区別しない。
pub fn Comments::to_file_json(
  self : Comments,
  unsaved : ArrayView[BookEdit],
) -> Json {
  let file = (c : Comment) => {
    match c.place {
      OnDisk(sheet, range) => { ..c, sheet, range, }.to_json()
      Added => {
        let (sheet, range, snapped) = place_on_disk(c, unsaved)
        { ..c, sheet, range, snapped: c.snapped || snapped, }.to_json()
      }
    }
  }
  let items = self.items.iter().concat(self.gone.iter()).map(file).collect()
  items.sort_by_key(j => id_number(j))
  { "version": Json::number(1), "comments": Json::array(items) }
}

///|
/// ファイルに並べる順の鍵（id の数）。
fn id_number(j : Json) -> Int32 {
  guard j is Object(o) &&
    o.get("id") is Some(String(id)) &&
    id.strip_prefix("c") is Some(rest) else {
    return 0
  }
  @string.parse_int(rest) catch {
    _ => 0
  }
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
    place: OnDisk(sheet, range),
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

///|
/// 届いていないまま残っている頼み。unsent が立ち、解決しておらず、最後が人の文のコメント。
/// チャネルがつながったときに、サーバーがこれを送り直す（解決したものは頼みを取り下げたので送らない）。
pub fn Comments::unsent_asks(self : Comments) -> Array[Comment] {
  self.items.filter(c => {
    c.unsent && !c.resolved && c.thread.last() is Some({ by: Human, .. })
  })
}

///|
/// 人が、Claude の返事を待っている（waiting）コメントを解決にしたときに Claude へ届ける知らせの中身。
/// 頼んだことをもう続けなくてよいと伝える。kind は "resolved" で、payload（kind "comment"）と同じ鍵で場所を持つ。
pub fn Comment::resolved_payload(
  self : Comment,
  book~ : String,
  at~ : String,
) -> Json {
  {
    "at": Json::string(at),
    "kind": Json::string("resolved"),
    "id": Json::string(self.id),
    "book": Json::string(book),
    "sheet": Json::string(self.sheet),
    "range": Json::string(self.range.to_a1()),
  }
}

///|
/// sheet のシートに未解決のコメントがあるか。大文字小文字を区別しない。シートの削除を断るのに使う。
/// 行か列の削除で範囲が消えて保存を待つコメント（gone）は数えない（画面と API に無く、人が読めないため）。
pub fn Comments::open_on_sheet(self : Comments, sheet : String) -> Bool {
  let lower = sheet.to_lower()
  self.items.iter().any(c => c.sheet.to_lower() == lower && !c.resolved)
}

///|
/// シートの編集に合わせて、コメントのシートを付け替える。名前を変えたシートのコメントは新しい名前にし、
/// 消したシートのコメントは消して、その id を返す。消すのは呼ぶ側が open_on_sheet で断った後の、解決済みのコメントだけ。
/// 消したコメントのうちディスクの番地を持つものは、保存するまでファイルに残す（gone）。
/// ファイルに書く名前（place）は変えない。シートの名前は大文字小文字を区別しない。
pub fn Comments::edit_sheet(
  self : Comments,
  edit : @core.SheetEdit,
) -> Array[String] {
  let removed = []
  match edit {
    Add(..) => ()
    Rename(from~, to~) => {
      let lower = from.to_lower()
      for i, c in self.items {
        if c.sheet.to_lower() == lower {
          self.items[i] = { ..c, sheet: to, }
        }
      }
    }
    Delete(name~) => {
      let lower = name.to_lower()
      let kept = []
      for c in self.items {
        if c.sheet.to_lower() != lower {
          kept.push(c)
          continue
        }
        removed.push(c.id)
        if c.place is OnDisk(_, _) {
          self.gone.push(c)
        }
      }
      self.items.clear()
      self.items.append(kept)
    }
  }
  removed
}
