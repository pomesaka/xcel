///|
/// コメントの画面の状態。サーバーから届いたコメントを id で持ち、届いた順に並べる。
/// コメントの読み方と waiting の決まりは src/comment にあり、ここでは使うだけ。

///|
/// 一覧と格子の印で見せる、コメントの状態。
#derive(Eq, Debug)
priv enum CommentStatus {
  /// 送ったのに届け先（Claude Code のセッション）が無かった。送り直す
  Unsent
  /// Claude の返事を待っている
  Waiting
  /// 最後が Claude の文で、未解決。人が読む番
  Replied
  /// 解決済み
  Resolved
}

///|
/// コメントの状態。解決が勝つ（届かないまま解決にしたものも解決済み）。
fn comment_status(c : @comment.Comment) -> CommentStatus {
  if c.resolved {
    Resolved
  } else if c.unsent {
    Unsent
  } else if c.waiting() {
    Waiting
  } else {
    Replied
  }
}

///|
/// 画面が持つコメントの全部。
priv struct CommentBook {
  items : Array[@comment.Comment]
}

///|
fn CommentBook::new() -> CommentBook {
  { items: [], }
}

///|
/// 届いたコメントで同じ id のものを置き換え、無ければ後ろに足す（SSE の event: comment と、送った返事）。
fn CommentBook::put(self : CommentBook, c : @comment.Comment) -> Unit {
  for i, x in self.items {
    if x.id == c.id {
      self.items[i] = c
      return
    }
  }
  self.items.push(c)
}

///|
/// GET /api/comments の返事で全部を置き換える。読めないコメントは飛ばし、その数を返す。
fn CommentBook::reset(self : CommentBook, j : Json) -> Int32 {
  self.items.clear()
  guard j is Object({ "comments": Array(list), .. }) else { return 0 }
  let mut bad = 0
  for item in list {
    self.items.push(@comment.Comment::from_json(item)) catch {
      _ => bad += 1
    }
  }
  bad
}

///|
/// シートのセル (r, c) に掛かる、未解決のコメント。
fn CommentBook::at(
  self : CommentBook,
  sheet : String,
  r : Int32,
  c : Int32,
) -> Array[@comment.Comment] {
  self.items.filter(x => {
    x.sheet == sheet && !x.resolved && x.range.contains({ row: r, col: c, })
  })
}

///|
/// シートの格子に印を付ける、未解決のコメントの範囲と状態。
fn CommentBook::marks(
  self : CommentBook,
  sheet : String,
) -> Array[(@core.Range, CommentStatus)] {
  self.items
  .filter(x => x.sheet == sheet && !x.resolved)
  .map(x => (x.range, comment_status(x)))
}
