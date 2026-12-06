///|
/// コメントの画面の状態。サーバーから届いたコメントを id で持ち、届いた順に並べる。
/// コメントの読み方と waiting の決まりは src/comment にあり、ここでは使うだけ。

///|
/// 一覧と格子の印で見せる、コメントの状態。
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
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
/// 状態の CSS の組（画面の DOM が class と文言を選ぶ鍵）。
fn CommentStatus::key(self : CommentStatus) -> String {
  match self {
    Unsent => "unsent"
    Waiting => "waiting"
    Replied => "reply"
    Resolved => "resolved"
  }
}

///|
/// 同じ角に印が重なったときに描く順（小さいほど急ぐ）。
fn CommentStatus::urgency(self : CommentStatus) -> Int32 {
  match self {
    Unsent => 0
    Replied => 1
    Waiting => 2
    Resolved => 3
  }
}

///|
/// 人の番のコメントの数（返事あり, 届いていない）。帯の「コメント」に出す。
fn CommentBook::counts(self : CommentBook) -> (Int32, Int32) {
  let mut reply = 0
  let mut unsent = 0
  for c in self.items {
    match comment_status(c) {
      Replied => reply += 1
      Unsent => unsent += 1
      _ => ()
    }
  }
  (reply, unsent)
}

///|
/// 一覧に出すコメント。resolved で未解決か解決済みかを選び、sheet を渡せばそのシートだけにする。
/// 並びはシートの順（names の順。names に無いシートは後ろ）、その中は範囲の左上の行、列の順。
/// 状態では並べ替えない（返事が届くたびに行が動くと、読もうとした行を見失う）。
fn CommentBook::listed(
  self : CommentBook,
  names : Array[String],
  resolved~ : Bool,
  sheet? : String,
) -> Array[@comment.Comment] {
  let rank = fn(s : String) {
    match names.search(s) {
      Some(i) => i
      None => names.length()
    }
  }
  let out = self.items.filter(c => {
    c.resolved == resolved &&
    (match sheet {
      Some(s) => c.sheet == s
      None => true
    })
  })
  out.sort_by((a, b) => {
    let k = rank(a.sheet).compare(rank(b.sheet))
    if k != 0 {
      return k
    }
    let k = a.range.start.row.compare(b.range.start.row)
    if k != 0 {
      return k
    }
    a.range.start.col.compare(b.range.start.col)
  })
  out
}

///|
/// 格子の印。未解決のコメントの範囲の左上のセル（行, 列）ごとに、いちばん急ぐ状態を 1 つ。
fn CommentBook::corners(
  self : CommentBook,
  sheet : String,
) -> Array[(Int32, Int32, CommentStatus)] {
  let out : Array[(Int32, Int32, CommentStatus)] = []
  for c in self.items {
    if c.sheet != sheet || c.resolved {
      continue
    }
    let r = c.range.start.row
    let col = c.range.start.col
    let st = comment_status(c)
    match out.search_by(x => x.0 == r && x.1 == col) {
      Some(i) => if st.urgency() < out[i].2.urgency() { out[i] = (r, col, st) }
      None => out.push((r, col, st))
    }
  }
  out
}
