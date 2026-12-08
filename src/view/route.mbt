///|
/// xcel-serve の口（HTTP のメソッドと path）と、版を上げる SSE の event の種類。サーバーが受ける口、CLI と画面が送る先、
/// 画面が聞く event の名前を、ここだけで決める。口の path の文字を書くのは Route::path だけ、event の名前を書くのは
/// ChangeKind::event_name と SseEvent::name だけにする。
/// FIXME: scripts/lint.sh に、このファイルの外の `"/api/` を止める規則を足し、SSE の event の規則を SseEvent::frame に合わせる

///|
/// 口のメソッド。
#derive(Eq, Debug)
pub(all) enum Method {
  Get
  Post
}

///|
/// 行か列の、またはセルの、挿入か削除か。
#derive(Eq, Debug)
pub(all) enum LineOp {
  Insert
  Delete
}

///|
/// コメントの書き込みの口。
#derive(Eq, Debug)
pub(all) enum CommentOp {
  /// POST /api/comments。範囲に新しいコメントを書く
  Add
  /// 人の言葉を足して Claude へ送る（本文が空なら送り直す）
  Send
  /// Claude の返事
  Reply
  /// 解決にするか、開き直す
  Resolve
}

///|
/// xcel-serve の口。path に値は入らない（シートやセルはクエリか本文で渡す）。
/// 構成子を足したら routes にも足す。routes に無い口は、Route::parse が読まず、サーバーが 404 を返す
#derive(Eq, Debug)
pub(all) enum Route {
  // 読む口
  Book
  Cell
  Sheet
  Cells
  Range
  Region
  FillDown
  Edge
  Find
  Validate
  Events
  Read
  Changes
  AgentChanges
  // 版を上げずに状態を変える口
  ChangesClear
  AgentChangesClear
  Save
  // 版を上げる口
  Set
  Format
  Move
  Sort
  AutoFilter
  Sheets(SheetOp)
  Merge(MergeOp)
  Rules(RuleOp)
  Size(@core.Axis)
  Hidden(@core.Axis)
  Lines(@core.Axis, LineOp)
  ShiftCells(LineOp)
  // コメントとチャネル
  Comments
  Comment(CommentOp)
  Channel
  Channels
}

///|
/// どの口も 1 つずつ。Route::parse はここから引く。
pub let routes : ReadOnlyArray[Route] = [
  Book,
  Cell,
  Sheet,
  Cells,
  Range,
  Region,
  FillDown,
  Edge,
  Find,
  Validate,
  Events,
  Read,
  Changes,
  AgentChanges,
  ChangesClear,
  AgentChangesClear,
  Save,
  Set,
  Format,
  Move,
  Sort,
  AutoFilter,
  Sheets(AddSheet),
  Sheets(RenameSheet),
  Sheets(DeleteSheet),
  Merge(Merge),
  Merge(Unmerge),
  Rules(Validation),
  Rules(Cf),
  Size(Rows),
  Size(Cols),
  Hidden(Rows),
  Hidden(Cols),
  Lines(Rows, Insert),
  Lines(Rows, Delete),
  Lines(Cols, Insert),
  Lines(Cols, Delete),
  ShiftCells(Insert),
  ShiftCells(Delete),
  Comments,
  Comment(Add),
  Comment(Send),
  Comment(Reply),
  Comment(Resolve),
  Channel,
  Channels,
]

///|
/// 口の path（クエリを除く）。
pub fn Route::path(self : Route) -> String {
  match self {
    Book => "/api/book"
    Cell => "/api/cell"
    Sheet => "/api/sheet"
    Cells => "/api/cells"
    Range => "/api/range"
    Region => "/api/region"
    FillDown => "/api/fill-down"
    Edge => "/api/edge"
    Find => "/api/find"
    Validate => "/api/validate"
    Events => "/api/events"
    Read => "/api/read"
    Changes => "/api/changes"
    AgentChanges => "/api/agent-changes"
    ChangesClear => "/api/changes/clear"
    AgentChangesClear => "/api/agent-changes/clear"
    Save => "/api/save"
    Set => "/api/set"
    Format => "/api/format"
    Move => "/api/move"
    Sort => "/api/sort"
    AutoFilter => "/api/autofilter"
    Sheets(AddSheet) => "/api/sheets/add"
    Sheets(RenameSheet) => "/api/sheets/rename"
    Sheets(DeleteSheet) => "/api/sheets/delete"
    Merge(Merge) => "/api/merge"
    Merge(Unmerge) => "/api/unmerge"
    Rules(Validation) => "/api/validations"
    Rules(Cf) => "/api/cf"
    Size(Rows) => "/api/rows/height"
    Size(Cols) => "/api/cols/width"
    Hidden(Rows) => "/api/rows/hidden"
    Hidden(Cols) => "/api/cols/hidden"
    Lines(axis, op) => "/api/\{axis_name(axis)}/\{op.name()}"
    ShiftCells(op) => "/api/cells/\{op.name()}"
    Comments | Comment(Add) => "/api/comments"
    Comment(Send) => "/api/comment/send"
    Comment(Reply) => "/api/comment/reply"
    Comment(Resolve) => "/api/comment/resolve"
    Channel => "/api/channel"
    Channels => "/api/channels"
  }
}

///|
/// 口のメソッド。
pub fn Route::verb(self : Route) -> Method {
  match self {
    Book
    | Cell
    | Sheet
    | Cells
    | Range
    | Region
    | FillDown
    | Edge
    | Find
    | Validate
    | Events
    | Changes
    | AgentChanges
    | Comments
    | Channel
    | Channels => Get
    Read
    | ChangesClear
    | AgentChangesClear
    | Save
    | Set
    | Format
    | Move
    | Sort
    | AutoFilter
    | Sheets(_)
    | Merge(_)
    | Rules(_)
    | Size(_)
    | Hidden(_)
    | Lines(_)
    | ShiftCells(_)
    | Comment(_) => Post
  }
}

///|
/// 口の URL（サーバーの基の後ろ）。query は (名前, 値) の並びで、値を encode_query で逃がして並びのまま付ける。
pub fn Route::url(self : Route, query : Array[(String, String)]) -> String {
  if query.is_empty() {
    return self.path()
  }
  self.path() + "?" + query.map(q => q.0 + "=" + encode_query(q.1)).join("&")
}

///|
/// クエリの値を %xx に逃がす（英数字と -_.~ と / はそのまま）。サーバーの decode（cmd/xcel-serve/main.mbt）が戻す。
/// 対になっていないサロゲート（画面の入力欄から入りうる）は、ブラウザの URLSearchParams と同じく U+FFFD にする。
/// @utf8.encode は native でそれを abort する（"invalid surrogate pair"。MoonBit 1.0.0-rc1、2026-12 に native で確認）ので使わない。
fn encode_query(s : String) -> String {
  let out = StringBuilder()
  let digits = "0123456789ABCDEF"
  for c in utf8_bytes(s) {
    if (c >= 48 && c <= 57) ||
      (c >= 65 && c <= 90) ||
      (c >= 97 && c <= 122) ||
      c == 45 ||
      c == 95 ||
      c == 46 ||
      c == 126 ||
      c == 47 {
      out.write_char(Int32::unsafe_to_char(c))
    } else {
      out.write_char('%')
      out.write_char(digits.get_char(c / 16).unwrap())
      out.write_char(digits.get_char(c % 16).unwrap())
    }
  }
  out.to_string()
}

///|
/// s の UTF-8 のバイト。対になっていないサロゲートは U+FFFD のバイトにする。
fn utf8_bytes(s : String) -> Array[Int32] {
  let out = []
  for ch in s {
    let c = ch.to_int()
    let c = if c >= 0xD800 && c <= 0xDFFF { 0xFFFD } else { c }
    if c < 0x80 {
      out.push(c)
    } else if c < 0x800 {
      out.push(0xC0 | (c >> 6))
      out.push(0x80 | (c & 0x3F))
    } else if c < 0x10000 {
      out.push(0xE0 | (c >> 12))
      out.push(0x80 | ((c >> 6) & 0x3F))
      out.push(0x80 | (c & 0x3F))
    } else {
      out.push(0xF0 | (c >> 18))
      out.push(0x80 | ((c >> 12) & 0x3F))
      out.push(0x80 | ((c >> 6) & 0x3F))
      out.push(0x80 | (c & 0x3F))
    }
  }
  out
}

///|
/// path（クエリを除く）が口の下にあるか。サーバーは、口の下の要求にだけトークンを求める。どの Route::path もこの下にある。
pub fn is_api_path(path : String) -> Bool {
  path.has_prefix("/api/")
}

///|
/// メソッドと path（クエリを除く）の口。無ければ None（サーバーは 404 を返す。メソッドだけが違うときも同じ）。
pub fn Route::parse(verb : Method, path : String) -> Route? {
  routes.iter().find_first(r => r.verb() == verb && r.path() == path)
}

///|
/// 口の path に入る名前。
fn LineOp::name(self : LineOp) -> String {
  match self {
    Insert => "insert"
    Delete => "delete"
  }
}

///|
/// 版を上げた変更の SSE の event の種類。data は口の返事に client と agent_writes を足したもの。
/// 版を上げない知らせ（comment、saved、agent-seen）は入れない。
#derive(Eq, Debug)
pub(all) enum ChangeKind {
  /// セルの値か式の書き込み（POST /api/set）
  CellValues
  /// 行と列の挿入と削除、セルの挿入と削除
  Lines
  Format
  Size
  Merge
  Sheets
  Rules
  Move
  Hidden
  AutoFilter
  Sort
}

///|
/// SSE の event の名前。
pub fn ChangeKind::event_name(self : ChangeKind) -> String {
  match self {
    CellValues => "change"
    Lines => "rows"
    Format => "format"
    Size => "size"
    Merge => "merge"
    Sheets => "sheets"
    Rules => "rules"
    Move => "move"
    Hidden => "hidden"
    AutoFilter => "autofilter"
    Sort => "sort"
  }
}

///|
/// 画面の SSE（GET /api/events）に流す event。名前を書くのは SseEvent::name だけ、1 件の文（`event: …\ndata: …`）を組むのは
/// SseEvent::frame だけにする。接続の初めの hello と、チャネル（GET /api/channel）の流れは入れない。
#derive(Eq, Debug)
pub(all) enum SseEvent {
  /// 版を上げた変更。data は口の返事に client と agent_writes を足したもの
  Changed(ChangeKind)
  /// コメントが変わった。data は {"comment": …}
  CommentChanged
  /// 保存した。data は version と saved_version。版は上げない
  Saved
  /// ほかの画面でエージェントの変更の一覧を空にした。data は {"agent_writes": 0}。版は上げない
  AgentSeen
}

///|
/// 画面が聞く event の全部。SseEvent::parse はここから引く。
pub let sse_events : ReadOnlyArray[SseEvent] = [
  Changed(CellValues),
  Changed(Lines),
  Changed(Format),
  Changed(Size),
  Changed(Merge),
  Changed(Sheets),
  Changed(Rules),
  Changed(Move),
  Changed(Hidden),
  Changed(AutoFilter),
  Changed(Sort),
  CommentChanged,
  Saved,
  AgentSeen,
]

///|
/// SSE の event の名前。
pub fn SseEvent::name(self : SseEvent) -> String {
  match self {
    Changed(kind) => kind.event_name()
    CommentChanged => "comment"
    Saved => "saved"
    AgentSeen => "agent-seen"
  }
}

///|
/// event の名前の種類。画面が聞かない名前なら None。
pub fn SseEvent::parse(name : String) -> SseEvent? {
  sse_events.iter().find_first(e => e.name() == name)
}

///|
/// SSE の 1 件の文。
pub fn SseEvent::frame(self : SseEvent, data : Json) -> String {
  "event: \{self.name()}\ndata: " + data.stringify() + "\n\n"
}
