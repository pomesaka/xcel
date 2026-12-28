///|
/// 開いたブックのファイルの置き場。xlsx の今の絶対パスと、ブックに付くファイル（コメントのファイル comments_path）の起点。
/// State（Opened::File）と CommentHub が同じ 1 つを持つ。
/// 守る決まり: path を替えるのは BookPlace::rename だけで、xlsx、コメントのファイル、サーバーの記録を 1 回で動かす。
/// path のファイルに書く所（保存の save_reply、コメントの CommentHub::save）と rename は lock を取る。
/// 取らずに書くと、動かしている間に元の名前へ書き戻し、元の名前のファイルができる。
priv struct BookPlace {
  /// xlsx の絶対パス（@local.resolve の形）
  mut path : String
  lock : @async.Mutex
  /// 動いているサーバーの記録（置き場, ポート）。書いたら rename も書き直す。記録の置き場が無ければ None
  mut record : (String, Int32)?
  /// path のブックのロック（@local.hold_book）と、その置き場。rename は新しい path のロックに持ち替える。
  /// HOME が無いときとテストは None
  mut hold : (String, @fs.File)?
}

///|
/// path（resolve の形）の置き場。記録はまだ書いていない。hold は path のブックのロック。
fn BookPlace::at(
  path : String,
  hold~ : (String, @fs.File)? = None,
) -> BookPlace {
  { path, lock: @async.Mutex(), record: None, hold, }
}

///|
/// 今の xlsx のファイル名（画面の帯とタブの題、GET /api/book の file）。
fn BookPlace::file(self : BookPlace) -> String {
  base_name(self.path)
}

///|
/// 動かすファイルの組（元, 先）。xlsx を先に置き、続けてブックに付くファイル。
/// ブックに付くファイルを足すときは、ここに足す（rename_plan が動かす先の有無を、rename が動かす順を、これで決める）。
fn moving_pairs(from : String, to : String) -> Array[(String, String)] {
  [(from, to), (comments_path(from), comments_path(to))]
}

///|
/// 名前の変更の、今のパス path と新しい名前 name から、新しい絶対パス。名前が使えなければ断りの文。
/// 新しい名前は同じフォルダの中のファイル名だけを受ける（フォルダをまたぐ移動は、/files/ の起点と
/// チャネルの届け先が変わるので、今は受けない）。
fn rename_target(path : String, name : String) -> Result[String, String] {
  let bad = (why : String) => Err("新しい名前 \{name}: " + why)
  if name.contains("/") {
    return bad(
      "フォルダを含めず、ファイル名だけを書く（フォルダをまたぐ移動はできない）",
    )
  }
  let lower = name.to_lower()
  if !lower.has_suffix(".xlsx") || lower == ".xlsx" {
    return bad(".xlsx で終わるファイル名を書く")
  }
  if name.contains("\u0000") {
    return bad("NUL を含められない")
  }
  let dir = match path.rev_split_once("/") {
    Some((d, _)) => d.to_owned()
    None => "."
  }
  let to = dir + "/" + name
  // 大文字と小文字だけが違う名前も同じとする。macOS の既定のファイルシステムは同じファイルとみなすので、
  // 動かす先があるとして断る文（409）になり、どちらにしても動かせない
  if to.to_lower() == path.to_lower() {
    return bad(
      "今と同じ名前（大文字と小文字だけの違いも同じとみなす）",
    )
  }
  Ok(to)
}

///|
/// 名前の変更で動かしたもの。to は新しい xlsx の絶対パス、moved は動かしたファイル（元, 先）。
/// warning は、ファイルは動いたが、サーバーの記録を書き直せなかった訳と、それで起きること。
priv struct RenameDone {
  moved : Array[(String, String)]
  warning : String?
}

///|
/// 名前の変更が通らなかった訳。
priv enum RenameFailure {
  /// 何も動かさずに断った
  Refused(Refused)
  /// 途中で失敗し、動かしたものを元に戻した。中身は失敗の訳
  RolledBack(String)
  /// 途中で失敗し、戻すのにも失敗した。moved は今も動いたままのファイル（元, 先）。xlsx が入っていれば path はその先
  Stranded(reason~ : String, moved~ : Array[(String, String)])
}

///|
/// 置き場の xlsx とブックに付くファイルを、同じフォルダの name に動かし、path とサーバーの記録を書き換える。
/// 動かす先にどれか 1 つでもあれば、何も動かさずに断る。動かすのは置き換えない rename で、調べてから動かすまでの間に
/// ほかのプロセスが置いても、上書きしない（@fs.rename の replace=false は、MoonBit 1.0.0-rc1 の async の runtime/fs.c で
/// macOS は renameatx_np の RENAME_EXCL、Linux は renameat2 の RENAME_NOREPLACE）。
/// 戻すのにも失敗して xlsx が新しい名前に残ったときは、path をそこに合わせる（Stranded の moved に xlsx が入る）。
/// mover はファイルを 1 つ動かす（テストが、途中の失敗を作るのに差し替える。口からは既定の fs_move）。
async fn BookPlace::rename(
  self : BookPlace,
  name : String,
  mover~ : async (String, String) -> Unit = fs_move,
) -> Result[RenameDone, RenameFailure] {
  self.lock.acquire()
  defer self.lock.release()
  let to = match rename_target(self.path, name) {
    Ok(t) => t
    Err(m) => return Err(Refused(refused(400, m)))
  }
  let pairs = moving_pairs(self.path, to)
  for p in pairs {
    if @fs.exists(p.1) {
      return Err(
        Refused(
          refused(
            409,
            "\{p.1} が既にある。別の名前にするか、そのファイルを片付けてから打つ",
          ),
        ),
      )
    }
  }
  guard @fs.exists(self.path) else {
    return Err(
      Refused(
        refused(
          409,
          "\{self.path} が無い（サーバーの外で動かされたか消された）。動かせないので、保存（xcel save）で書き直してから打つ",
        ),
      ),
    )
  }
  // 動かす前に新しい名前のロックを取る。動かした後に取ると、その間に新しい名前で起動した xcel-serve がロックを取り、
  // 同じブックを 2 台が開く
  let next = match self.hold {
    Some((dir, _)) =>
      match (Ok(@local.hold_book(dir, to)) catch { e => Err(e) }) {
        Ok(Some(f)) => Some(f)
        Ok(None) =>
          return Err(
            Refused(
              refused(
                409,
                "\{to} を、ほかの xcel-serve が開こうとしている。別の名前にするか、そのサーバーを止めてから打つ",
              ),
            ),
          )
        Err(e) =>
          return Err(
            Refused(
              refused(
                500,
                "\{to} のロックを取れない（\{e}）。動かしていない",
              ),
            ),
          )
      }
    None => None
  }
  let moved : Array[(String, String)] = []
  for i, p in pairs {
    // xlsx（先頭）は必ず動かす。ブックに付くファイルは、あるものだけを動かす
    if i > 0 && !@fs.exists(p.0) {
      continue
    }
    mover(p.0, p.1) catch {
      e => {
        let failure = undo_moves(
          moved,
          "\{p.0} を動かせない（\{e}）",
          mover,
        )
        // xlsx が新しい名前に残ったなら、path をそこに合わせる。元の path のままだと、次の保存が元の名前に
        // 新しく書き、xlsx が 2 つになる
        if failure is Stranded(moved=left, ..) && left.contains(pairs[0]) {
          self.moved_to(to, next) |> ignore
        } else if next is Some(f) {
          f.close()
        }
        return Err(failure)
      }
    }
    moved.push(p)
  }
  let warning = self.moved_to(to, next)
  Ok({ moved, warning, })
}

///|
/// xlsx が to に動いたので、path とサーバーの記録の book を to にし、ブックのロックを next（rename が動かす前に取った
/// to のロック）に持ち替える。記録を書き直せなければその訳。
async fn BookPlace::moved_to(
  self : BookPlace,
  to : String,
  next : @fs.File?,
) -> String? {
  self.path = to
  if (self.hold, next) is (Some((dir, old)), Some(f)) {
    self.hold = Some((dir, f))
    old.close()
  }
  match self.record {
    Some((dir, port)) =>
      try {
        @local.register_server(dir, port, Some(to)) |> ignore
        None
      } catch {
        e =>
          Some(
            "サーバーの記録を書き直せない（\{e}）。CLI は XCEL_PORT を付けないとこのサーバーを見つけられない。サーバーを起動し直すと直る",
          )
      }
    None => None
  }
}

///|
/// from のファイルを to へ動かす。to が既にあれば置き換えずに失敗する。
async fn fs_move(from : String, to : String) -> Unit {
  @fs.rename(from, to, replace=false)
}

///|
/// 動かしたもの moved を、後ろから元に戻す。戻せたら RolledBack、戻せないものが残れば Stranded（残ったもの）。
async fn undo_moves(
  moved : Array[(String, String)],
  reason : String,
  mover : async (String, String) -> Unit,
) -> RenameFailure {
  let left : Array[(String, String)] = []
  for p in moved.rev() {
    mover(p.1, p.0) catch {
      _ => left.push(p)
    }
  }
  if left.is_empty() {
    RolledBack(reason + "。動かしたものは元の名前に戻した")
  } else {
    Stranded(
      reason=reason + "。元に戻せないファイルがある",
      moved=left.rev(),
    )
  }
}

///|
/// POST /api/book/rename の（状態の番号, 返事, 画面に流す event の data）。本文は {"name": 新しいファイル名}。
/// 保存していない変更は保存せずに持ったまま動かす（版と saved_version は変えない。次の保存は新しい名前に書く）。
/// WHY 保存しない: ディスクの xlsx とコメントのファイルは、どちらも最後に保存した時の名前と番地で揃っている
/// （CommentHub::save の決まり）。名前だけを替えても揃ったままなので、人が保存を選ぶ前に書かない。
async fn rename_reply(state : State, body : String) -> (Int32, Json, Json?) {
  let parsed = @json.parse(body) catch {
    _ => return (400, error_json("本文が JSON でない"), None)
  }
  guard parsed is Object(o) && o.get("name") is Some(String(name)) else {
    return (
      400,
      error_json("本文は {\"name\": 新しいファイル名} の JSON"),
      None,
    )
  }
  guard state.opened.place() is Some(place) else {
    return (
      409,
      error_json(
        "--demo のブックはファイルが無いので名前を変えられない",
      ),
      None,
    )
  }
  let result = place.rename(name)
  rename_answer(result, place)
}

///|
/// 名前の変更の結果 result と、変えた後の置き場 place から、口の（状態の番号, 返事, 画面に流す event の data）。
/// 動かせたら 200（記録を書き直せなければ warning を付ける）、断ったらその番号、途中で失敗したら 500。
/// 戻せなかったファイルがあれば、500 の返事の moved にそれを入れる。
fn rename_answer(
  result : Result[RenameDone, RenameFailure],
  place : BookPlace,
) -> (Int32, Json, Json?) {
  match result {
    Ok(done) => {
      let path = place.path
      let file = place.file()
      let reply : @view.RenameReply = {
        path,
        file,
        moved: done.moved,
        warning: done.warning,
      }
      let event : @view.RenamedEvent = { path, file, }
      (200, reply.to_json(), Some(event.to_json()))
    }
    Err(Refused(r)) => (r.status, r.to_json(), None)
    Err(RolledBack(m)) => (500, error_json(m), None)
    Err(Stranded(reason~, moved~)) => {
      let j = error_json(reason)
      if j is Object(o) {
        o["moved"] = Json::array(
          moved.map(m => { "from": Json::string(m.0), "to": Json::string(m.1) }),
        )
      }
      (500, j, None)
    }
  }
}
