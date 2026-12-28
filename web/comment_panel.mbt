///|
/// コメントのパネル（格子の右に並ぶ。狭い幅では下から出る）の状態と、DOM に渡す形。
/// 状態は MoonBit が持ち、DOM は dom_comments.mbt の render_comment_panel が、ここで作った JSON のとおりに組む。

///|
/// パネルに出しているもの。
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum PanelView {
  /// コメントの一覧
  List
  /// 1 件のやりとり（コメントの id）
  Thread(String)
}

///|
/// コメントの全部を読んだか。
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum CommentsLoad {
  Loading
  Loaded
  /// 読めなかった。理由を帯でなくパネルに出す
  Failed(String)
}

///|
/// 送っている途中の書き込み。同時には 1 つだけ送る（二度押しで同じ文を 2 回送らない）。
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum Sending {
  NewComment
  Reply
  Resend
  /// 解決にするか、未解決に戻す
  Resolve
}

///|
/// 送れなかった理由を出す所。セルの横の書く枠から送ったものはその枠（new）、ほかはパネルの出しているビューの送る操作の
/// 近く（やりとりなら返事の欄の上、一覧なら一覧の上。view）。理由は、失敗した操作のそばにだけ出す。
fn Sending::error_at(self : Sending) -> String {
  match self {
    NewComment => "new"
    Reply | Resend | Resolve => "view"
  }
}

///|
/// DOM に渡す送り方の名前。
fn Sending::key(self : Sending) -> String {
  match self {
    NewComment => "new"
    Reply => "reply"
    Resend => "resend"
    Resolve => "resolve"
  }
}

///|
/// セルの横に出す書く枠の宛先。開いたときに選んでいた範囲で、開いている間は変えない
/// （選ぶ範囲が変わると枠を閉じる。comment_ui.mbt の render_compose_anchor）。
/// FIXME: 枠を開いている間にほかの書き手（CLI、ほかの画面）が行か列かシートを変えても、宛先をずらさない
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct ComposeAt {
  sheet : String
  range : @core.Range
}

///|
/// 書きかけを覚えておく鍵（シートと範囲）。
fn ComposeAt::key(self : ComposeAt) -> String {
  self.sheet + "!" + self.range.to_a1()
}

///|
priv struct CommentPanel {
  book : CommentBook
  mut view : PanelView
  /// 一覧で解決済みを見ているか（偽なら未解決）
  mut show_resolved : Bool
  /// 一覧を開いているシートだけにするか
  mut this_sheet : Bool
  /// 解決にした直後のコメント。一覧の上に「元に戻す」を出し、次の操作（keeps_undo）か UNDO_SHOWN_MS で消す
  mut undo : ResolvedNote?
  mut load : CommentsLoad
  mut sending : Sending?
  /// 最後に送れなかった送り方と理由（その送る欄の上に出す）。送り直すか、別の画面へ移ると消す
  mut send_error : (Sending, String)?
  /// 開いているセルの横の書く枠の宛先。閉じていれば None
  mut compose : ComposeAt?
  /// 送らずに閉じた枠の書きかけ（ComposeAt::key から文）。同じ範囲で開き直すと戻す。送れたら消す。
  /// 画面の中だけに持ち、読み込み直すと消える（ほかの書き手が行を動かすと、残した範囲が別のセルを指すため）
  drafts : Map[String, String]
  /// やりとりの「続けて書く」の書きかけ（コメントの id から文）。書く欄は 1 つの要素をやりとりの間で使い回すので、
  /// ほかのやりとりへ移るときに残し、戻ったときに欄へ戻す（CommentPanel::show）。決まりは drafts と同じで、
  /// 画面の中だけに持ち、送れたら消す
  reply_drafts : Map[String, String]
  /// シートの名前から、使っている範囲の写し（GET /api/region の used。セルが無ければ None）。やりとりの Claude の文で、
  /// シート名の無い番地を押せる片にするかを決める（@view.text_parts）。版を上げる event で全部捨て、描くときに取り直す
  used : Map[String, @core.Range?]
  /// used を取りにいっているシート。同じシートを重ねて聞かない
  asking_used : Map[String, Unit]
}

///|
fn CommentPanel::new() -> CommentPanel {
  {
    book: CommentBook::new(),
    view: List,
    show_resolved: false,
    this_sheet: false,
    undo: None,
    load: Loading,
    sending: None,
    send_error: None,
    compose: None,
    drafts: Map([]),
    reply_drafts: Map([]),
    used: Map([]),
    asking_used: Map([]),
  }
}

///|
/// やりとりの画面で見ているコメント。一覧なら None。パネルが開いているかは見ない（App.side）。
fn CommentPanel::thread(self : CommentPanel) -> @comment.Comment? {
  guard self.view is Thread(id) else { return None }
  self.book.items.search_by(c => c.id == id).map(i => self.book.items[i])
}

///|
/// パネルに出すものを view にする。画面の操作で view を変えるときは、ここを通す。やりとりから離れるときは、書く欄の文 typed を
/// そのやりとりの書きかけに残す（空白だけなら消す）。同じやりとりのままなら残さない（欄はそのまま）。
fn CommentPanel::show(
  self : CommentPanel,
  view : PanelView,
  typed : String,
) -> Unit {
  if self.view is Thread(id) && view != self.view {
    if typed.trim() == "" {
      self.reply_drafts.remove(id)
    } else {
      self.reply_drafts[id] = typed
    }
  }
  self.view = view
}

///|
/// 書く枠から送れたコメント id のやりとりを、パネルに開くか。開くなら view を id にして true を返す。
/// 狭い幅では開かない（下から出るシートが格子の下半分を覆い、続けて書くセルが見えなくなる）。
/// パネルを閉じていても開く（送ることは返事を待つ操作で、返事は開いたやりとりに出る）。
/// エージェントの変更の一覧を開いていても、コメントのパネルに替える（置き場は 1 つで、替えないと送ったやりとりが
/// 見えない。替えるのは人が送った直後で、その人の操作の結果）。
/// 返事が届いたときは開かない（take_comment）。閉じたのも、ほかを見ているのも人の操作なので覆さない。
fn CommentPanel::open_sent(
  self : CommentPanel,
  id : String,
  typed : String,
  narrow~ : Bool,
) -> Bool {
  if narrow {
    return false
  }
  self.show(Thread(id), typed)
  self.send_error = None
  true
}

///|
/// やりとりの続けて書く欄から送れた。そのやりとりの書きかけを消す。
fn CommentPanel::reply_sent(self : CommentPanel, id : String) -> Unit {
  self.reply_drafts.remove(id)
}

///|
/// 開いているやりとりが、シート sheet の範囲 range に付いたコメントなら、その id。⌘⌥M で、同じ範囲に 2 件目を
/// 書く枠を開く代わりに、そのやりとりの「続けて書く」へ移るのに使う。
fn CommentPanel::thread_at(
  self : CommentPanel,
  sheet : String,
  range : @core.Range,
) -> String? {
  guard self.thread() is Some(c) && c.sheet == sheet && c.range == range else {
    return None
  }
  Some(c.id)
}

///|
/// 範囲 at の横に書く枠を開く。同じ範囲の書きかけがあれば、描くときに欄へ戻す（model の compose.draft）。
fn CommentPanel::open_compose(self : CommentPanel, at : ComposeAt) -> Unit {
  self.compose = Some(at)
  self.send_error = None
}

///|
/// 書く枠を閉じる。draft は欄の書きかけで、捨てずに範囲ごとに残す（ui-design の「入力した内容を保つ」）。空なら消す。
/// 送っている間は閉じない（送れなかった理由を出す所が無くなる）。閉じたら true。
fn CommentPanel::close_compose(self : CommentPanel, draft : String) -> Bool {
  guard self.compose is Some(at) && !(self.sending is Some(NewComment)) else {
    return false
  }
  if draft.trim() == "" {
    self.drafts.remove(at.key())
  } else {
    self.drafts[at.key()] = draft
  }
  self.compose = None
  if self.send_error is Some((NewComment, _)) {
    self.send_error = None
  }
  true
}

///|
/// 書く枠から送れた。その範囲の書きかけを消して、枠を閉じる。
fn CommentPanel::compose_sent(self : CommentPanel, at : ComposeAt) -> Unit {
  self.drafts.remove(at.key())
  self.compose = None
}

///|
/// パネルの外の、画面の今の状態。
priv struct Around {
  /// シートの並び（タブの順）
  names : Array[String]
  /// 開いているシート
  sheet : String
  /// 選んだセル
  at : @core.CellRef
  /// 選んだ範囲
  range : @core.Range
  /// 今日の日付（YYYY-MM-DD）。今日のやりとりは時刻だけを出す
  today : String
  /// SSE がつながっているか
  connected : Bool
  /// 開いたファイルの名前（--demo は空）。コメントの置き場（<名前>.xcel.json）を書く枠に出す
  file : String
}

///|
/// やりとりの時刻の出し方。今日なら 20:41、ほかの日なら 12/5 20:41。形の違う文字はそのまま。
fn message_time(at : String, today : String) -> String {
  guard at.length() >= 16 else { return at }
  let day = at.unsafe_substring(start=0, end=10)
  let time = at.unsafe_substring(start=11, end=16)
  if day == today {
    return time
  }
  // 2 桁の数（先頭の 0 を落とす）
  let num = fn(s : String) {
    let mut n = 0
    for ch in s {
      n = n * 10 + (ch.to_int() - '0'.to_int())
    }
    n
  }
  let month = num(at.unsafe_substring(start=5, end=7))
  let date = num(at.unsafe_substring(start=8, end=10))
  "\{month}/\{date} \{time}"
}

///|
fn status_json(st : CommentStatus) -> Json {
  Json::string(st.key())
}

///|
/// DOM に渡すパネルの形。キーと値の意味は dom_comments.mbt の render_comment_panel の説明にある。
fn CommentPanel::model(
  self : CommentPanel,
  around : Around,
  open~ : Bool,
) -> Json {
  let (reply, unsent) = self.book.counts()
  let here = self.book.at(around.sheet, around.at.row, around.at.col)
  let selected : ComposeAt = { sheet: around.sheet, range: around.range, }
  let draft = Json::boolean(self.drafts.contains(selected.key()))
  let cell : Json = match here {
    // コメントの無いセルでは、選んでいる範囲に書く入口にする
    [] =>
      {
        "write": Json::boolean(true),
        "range": Json::string(around.range.to_a1()),
        "draft": draft,
      }
    [c] => {
      let st = comment_status(c)
      {
        "id": Json::string(c.id),
        "status": status_json(st),
        "range": Json::string(c.range.to_a1()),
        "draft": draft,
      }
    }
    list => { "count": Json::number(list.length().to_double()), "draft": draft }
  }
  let o : Map[String, Json] = {
    "open": Json::boolean(open),
    "view": Json::string(
      match self.view {
        List => "list"
        Thread(_) => "thread"
      },
    ),
    "reply": Json::number(reply.to_double()),
    "unsent": Json::number(unsent.to_double()),
    "cell": cell,
    "connected": Json::boolean(around.connected),
    "sending": match self.sending {
      None => Json::string("")
      Some(s) => Json::string(s.key())
    },
    // 送れなかった理由と、それを出す所（{"at": "new" | "view", "text"}）
    "send_error": match self.send_error {
      Some((s, e)) =>
        { "at": Json::string(s.error_at()), "text": Json::string(e) }
      None => Json::null()
    },
    // セルの横の書く枠。開いていなければ null。draft は開いたときに欄へ戻す書きかけ
    "compose": match self.compose {
      None => Json::null()
      Some(at) =>
        {
          "key": Json::string(at.key()),
          "sheet": Json::string(at.sheet),
          "range": Json::string(at.range.to_a1()),
          "store": Json::string(comment_store(around.file)),
          "draft": Json::string(self.drafts.get(at.key()).unwrap_or("")),
        }
    },
  }
  match self.view {
    List => o["list"] = self.list_model(around, here)
    Thread(_) =>
      match self.thread() {
        Some(c) =>
          o["thread"] = thread_model(
            c,
            around.today,
            around.names,
            self.used.get(c.sheet).unwrap_or(None),
            draft=self.reply_drafts.get(c.id).unwrap_or(""),
          )
        // 開いていたコメントが無くなった（行を消して範囲ごと消えた）。一覧を出す
        None => {
          o["view"] = Json::string("list")
          o["list"] = self.list_model(around, here)
        }
      }
  }
  Json::object(o)
}

///|
fn CommentPanel::list_model(
  self : CommentPanel,
  around : Around,
  here : Array[@comment.Comment],
) -> Json {
  let o : Map[String, Json] = {
    "show_resolved": Json::boolean(self.show_resolved),
    "this_sheet": Json::boolean(self.this_sheet),
  }
  match self.load {
    Loading => {
      o["state"] = Json::string("loading")
      return Json::object(o)
    }
    Failed(msg) => {
      o["state"] = Json::string("error")
      o["error"] = Json::string(msg)
      return Json::object(o)
    }
    Loaded => o["state"] = Json::string("ok")
  }
  let sheet = if self.this_sheet { Some(around.sheet) } else { None }
  let pool = self.book.items.filter(c => {
    match sheet {
      Some(s) => c.sheet == s
      None => true
    }
  })
  let n_open = pool.filter(c => !c.resolved).length()
  o["n_open"] = Json::number(n_open.to_double())
  o["n_resolved"] = Json::number((pool.length() - n_open).to_double())
  o["total"] = Json::number(self.book.items.length().to_double())
  match self.undo.bind(u => self.book.items.search_by(c => c.id == u.id)) {
    Some(i) => {
      let c = self.book.items[i]
      o["undo"] = {
        "id": Json::string(c.id),
        "range": Json::string(c.range.to_a1()),
      }
    }
    None => ()
  }
  let items = self.book.listed(
    around.names,
    resolved=self.show_resolved,
    sheet?,
  )
  let groups : Array[Json] = []
  let mut cur : (String, Array[Json])? = None
  let flush = fn(g : (String, Array[Json])?) {
    match g {
      Some((s, rows)) =>
        groups.push({
          "sheet": if self.this_sheet {
            Json::null()
          } else {
            Json::string(s)
          },
          "rows": Json::array(rows),
        })
      None => ()
    }
  }
  for c in items {
    let row : Json = {
      "id": Json::string(c.id),
      "range": Json::string(c.range.to_a1()),
      "status": status_json(comment_status(c)),
      "excerpt": Json::string(c.thread[0].text()),
      "current": Json::boolean(here.iter().any(h => h.id == c.id)),
    }
    match cur {
      Some((s, rows)) if s == c.sheet => rows.push(row)
      _ => {
        flush(cur)
        cur = Some((c.sheet, [row]))
      }
    }
  }
  flush(cur)
  o["groups"] = Json::array(groups)
  if empty_list(self.book.items.length(), groups.length(), self.show_resolved)
    is Some(e) {
    o["empty"] = e
  }
  Json::object(o)
}

///|
/// 一覧に出すコメントが無いときの文（{"text"}）。書く入口はセルの横の書く枠で、ここには置かない。
/// 何が無いかだけを出す（書き方の説明は足さない。右クリックの「コメント」と数式バーの「書く」が入口を見せる）。
/// 出すものがあれば None。
fn empty_list(total : Int32, shown : Int32, show_resolved : Bool) -> Json? {
  if total == 0 {
    Some({ "text": "コメントはまだ無い" })
  } else if shown == 0 {
    Some({
      "text": Json::string(
        if show_resolved {
          "解決済みのコメントは無い"
        } else {
          "未解決のコメントは無い"
        },
      ),
    })
  } else {
    None
  }
}

///|
/// names はブックのシートの名前、used はコメントのシートの使っている範囲。Claude の文の中の番地を、押すと移る片
/// （parts）にするのに使う。draft は続けて書く欄に戻す書きかけで、DOM は出すやりとりが替わったときだけ欄に入れる。
fn thread_model(
  c : @comment.Comment,
  today : String,
  names : Array[String],
  used : @core.Range?,
  draft~ : String,
) -> Json {
  let st = comment_status(c)
  let last = c.thread.length() - 1
  let messages = c.thread.mapi((i, m) => {
    let human = m is Human(..)
    let o : Map[String, Json] = {
      "by": Json::string(if human { "human" } else { "claude" }),
      "at": Json::string(m.at()),
      "time": Json::string(message_time(m.at(), today)),
      "text": Json::string(m.text()),
      "unsent": Json::boolean(i == last && human && st is Unsent),
    }
    if m is Claude(text~, changed~, ..) {
      o["parts"] = Json::array(
        @view.text_parts(text, c.sheet, names, used).map(p => p.to_json()),
      )
      if changed.length() > 0 {
        o["changed"] = Json::array(changed.map(x => changed_part(x, c.sheet)))
      }
    }
    Json::object(o)
  })
  {
    "id": Json::string(c.id),
    "sheet": Json::string(c.sheet),
    "range": Json::string(c.range.to_a1()),
    "status": status_json(st),
    "resolved": Json::boolean(c.resolved),
    "messages": Json::array(messages),
    "draft": Json::string(draft),
  }
}

///|
/// 返事の変えた範囲の 1 つを、押すと移る片（{"text", "go"}）にする。文字はコメントのシートなら範囲だけ、ほかのシートなら
/// 「シート!範囲」（人が読む文字なので、シートの名前を引用符で囲まない）。go は link_target の `#` を除いた形で、
/// いつもシートを付け、式と同じく要るときは引用する（返事の文の番地の片と同じ形）。
fn changed_part(x : @comment.ChangedRange, sheet : String) -> Json {
  let a1 = x.range.to_a1()
  {
    "text": Json::string(if x.sheet == sheet { a1 } else { x.sheet + "!" + a1 }),
    "go": Json::string(@formula.quoted_sheet_name(x.sheet) + "!" + a1),
  }
}

///|
/// パネルの DOM から届く操作。dom_comments.mbt の setup_comment_panel の kind と arg を、境界で読む。
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum CommentAction {
  Toggle
  Close
  /// パネルの中で Esc。格子へ focus を戻す（パネルは開いたまま）
  Esc
  Open(String)
  Back
  Filter(resolved~ : Bool)
  ThisSheet
  /// 選んでいる範囲の横に書く枠を開く（右クリックの「コメント」、⌘⌥M、数式バーの「書く」）。arg は、枠を開いていれば
  /// その書きかけ（先に閉じて残す）
  New(String)
  /// 書く枠を閉じる。draft は欄の書きかけ。to_grid なら focus を格子へ戻す（Esc と閉じるボタン。枠の外を押したときは
  /// 押した所に focus がある）
  CloseCompose(draft~ : String, to_grid~ : Bool)
  SendNew(String)
  SendReply(String)
  Resend(String)
  ResolveIt(String)
  Reopen(String)
  UndoClose
  /// 帯の 2 行目の、選んだセルのコメントの入口
  Cell
  Reload
  /// Claude の文の中の番地を押した。arg は行き先（link_target の `#` を除いた形）
  Go(String)
  /// Claude の返事の変えた範囲を押した。arg は Go と同じ形。移った先を光らせる
  GoChanged(String)
}

///|
/// DOM の kind と arg を操作に読む。知らない kind は None。
fn CommentAction::parse(kind : String, arg : String) -> CommentAction? {
  match kind {
    "toggle" => Some(Toggle)
    "close" => Some(Close)
    "esc" => Some(Esc)
    "open" => Some(Open(arg))
    "back" => Some(Back)
    "filter" => Some(Filter(resolved=arg == "resolved"))
    "this_sheet" => Some(ThisSheet)
    "new" => Some(New(arg))
    "compose_esc" => Some(CloseCompose(draft=arg, to_grid=true))
    "compose_blur" => Some(CloseCompose(draft=arg, to_grid=false))
    "send_new" => Some(SendNew(arg))
    "send_reply" => Some(SendReply(arg))
    "resend" => Some(Resend(arg))
    "resolve" => Some(ResolveIt(arg))
    "reopen" => Some(Reopen(arg))
    "undo_close" => Some(UndoClose)
    "cell" => Some(Cell)
    "reload" => Some(Reload)
    "go" => Some(Go(arg))
    "go_changed" => Some(GoChanged(arg))
    _ => None
  }
}

///|
/// 解決にした後に focus を移す行。一覧（ids）で、解決にした id のすぐ下、無ければすぐ上。どちらも無ければ None。
fn next_after(ids : Array[String], id : String) -> String? {
  guard ids.search(id) is Some(i) else { return None }
  match ids.get(i + 1) {
    Some(n) => Some(n)
    None => if i > 0 { ids.get(i - 1) } else { None }
  }
}

///|
/// 届いたコメントで、Claude の返事が新しく付いたか（読み上げる）。前の状態が無ければ、新しく来たコメント。
fn newly_replied(before : CommentStatus?, after : CommentStatus) -> Bool {
  after is Replied && !(before is Some(Replied))
}

///|
/// コメントの置き場のファイルの名前。xlsx には入らない（サーバーの comments.mbt が <ブック>.xcel.json に書く）。
/// ファイルを開いていなければ空。
fn comment_store(file : String) -> String {
  if file == "" {
    ""
  } else {
    file + ".xcel.json"
  }
}

///|
/// 解決にした直後の「〈範囲〉を解決にした 元に戻す」の帯。1 回の解決ごとに作る。
priv struct ResolvedNote {
  id : String
  /// 帯を出した時刻（now のミリ秒）
  shown_at : Double
}

///|
/// 時刻 now に、解決の帯 undo をまだ出しておくか。出してから UNDO_SHOWN_MS たった帯は消す。同じコメントを解決し直した
/// 後の帯は新しい時刻を持つので、前の帯の時間では消えない。
fn undo_at(undo : ResolvedNote?, now : Double) -> ResolvedNote? {
  undo.filter(u => now - u.shown_at < UNDO_SHOWN_MS)
}

///|
/// 解決の帯を出しておく時間（ミリ秒）。読む間は消えず、関係の無い後の操作で戻す口が残り続けない長さ
const UNDO_SHOWN_MS : Double = 10000.0

///|
/// パネルの操作 action の後も、解決の帯 undo（解決にしたコメントの id）を残すか。帯の「元に戻す」だけが残し、
/// ほかの操作（帯を閉じる、一覧の切り替え、ほかのコメントを開くなど）は次の操作として帯を消す。
fn keeps_undo(action : CommentAction, undo : String?) -> Bool {
  match (action, undo) {
    (Reopen(id), Some(u)) => id == u
    _ => false
  }
}
