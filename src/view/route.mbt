///|
/// xcel-serve の口（HTTP のメソッドと path）と、版を上げる SSE の event の種類。サーバーが受ける口、CLI と画面が送る先、
/// 画面が聞く event の名前を、ここだけで決める。口の path の文字を書くのは Route::path だけ、event の名前を書くのは
/// ChangeKind::event_name と SseEvent::name だけにする。
/// ほかのファイルに `"/api/` と `"event: ` を書かないことは、scripts/lint.sh の rule_api と rule_event が止める。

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
  /// 開いているブックの名前の変更（POST /api/book/rename。xlsx とコメントのファイルを一緒に動かす）
  BookRename
  // 版を上げる口
  Set
  Format
  /// xcel fix の直し（値と書式を 1 つの版で）
  Fix
  /// xcel replace の置き換え（範囲の文字の値のセルの、語の置き換え）
  Replace
  Move
  Sort
  AutoFilter
  /// 行と列の固定（POST /api/freeze）
  Freeze
  Sheets(SheetOp)
  Merge(MergeOp)
  Rules(RuleOp)
  Size(@core.Axis)
  /// 行の高さか列の幅を中身に合わせる（POST /api/rows/fit と /api/cols/fit）
  Fit(@core.Axis)
  Hidden(@core.Axis)
  Lines(@core.Axis, LineOp)
  ShiftCells(LineOp)
  // コメントとチャネル
  Comments
  Comment(CommentOp)
  Channel
  Channels
  /// xcel shot の撮影（shot.mbt）
  Shot(ShotOp)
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
  BookRename,
  Set,
  Format,
  Fix,
  Replace,
  Move,
  Sort,
  AutoFilter,
  Freeze,
  Sheets(AddSheet),
  Sheets(RenameSheet),
  Sheets(DeleteSheet),
  Sheets(MoveSheet),
  Merge(Merge),
  Merge(Unmerge),
  Rules(Validation),
  Rules(Cf),
  Size(Rows),
  Size(Cols),
  Fit(Rows),
  Fit(Cols),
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
  Shot(Start),
  Shot(Spec),
  Shot(Done),
  Shot(Result),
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
    BookRename => "/api/book/rename"
    Set => "/api/set"
    Format => "/api/format"
    Fix => "/api/fix"
    Replace => "/api/replace"
    Move => "/api/move"
    Sort => "/api/sort"
    AutoFilter => "/api/autofilter"
    Freeze => "/api/freeze"
    Sheets(AddSheet) => "/api/sheets/add"
    Sheets(RenameSheet) => "/api/sheets/rename"
    Sheets(DeleteSheet) => "/api/sheets/delete"
    Sheets(MoveSheet) => "/api/sheets/move"
    Merge(Merge) => "/api/merge"
    Merge(Unmerge) => "/api/unmerge"
    Rules(Validation) => "/api/validations"
    Rules(Cf) => "/api/cf"
    Size(Rows) => "/api/rows/height"
    Size(Cols) => "/api/cols/width"
    Fit(Rows) => "/api/rows/fit"
    Fit(Cols) => "/api/cols/fit"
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
    Shot(Start) => "/api/shot"
    Shot(Spec) => "/api/shot/spec"
    Shot(Done) => "/api/shot/done"
    Shot(Result) => "/api/shot/result"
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
    | Channels
    | Shot(Spec)
    | Shot(Result) => Get
    Read
    | ChangesClear
    | AgentChangesClear
    | Save
    | BookRename
    | Set
    | Format
    | Fix
    | Replace
    | Move
    | Sort
    | AutoFilter
    | Freeze
    | Sheets(_)
    | Merge(_)
    | Rules(_)
    | Size(_)
    | Fit(_)
    | Hidden(_)
    | Lines(_)
    | ShiftCells(_)
    | Comment(_)
    | Shot(Start)
    | Shot(Done) => Post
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
/// クエリの値を %xx に逃がす（英数字と -_.~ と / はそのまま）。サーバーの split_query が @url.percent_decode で戻す。
/// 対になっていないサロゲート（画面の入力欄から入りうる）は U+FFFD にする（@url.percent_encode）。
fn encode_query(s : String) -> String {
  @url.percent_encode(s, c => {
    c.is_ascii_alphabetic() ||
    c.is_ascii_digit() ||
    c is ('-' | '_' | '.' | '~' | '/')
  })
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
  /// 行と列の固定（POST /api/freeze）
  Freeze
  Sort
  /// xcel fix の直し（POST /api/fix）。値と書式が 1 つの版で変わる
  Fix
  /// xcel replace の置き換え（POST /api/replace）。値だけが変わる
  Replace
}

///|
/// 番地のずれる編集（行と列とセルの挿入と削除、範囲の移動、並べ替え、シートの編集）か。この種類の event は番地の並び
/// （same_rows）を持ち、画面は前の番地で控えたもの（切り取りの範囲、元に戻すの歩）をそのまま使えない。
pub fn ChangeKind::shifts_addresses(self : ChangeKind) -> Bool {
  match self {
    Lines | Move | Sort | Sheets => true
    CellValues
    | Format
    | Size
    | Merge
    | Rules
    | Hidden
    | AutoFilter
    | Freeze
    | Fix
    | Replace => false
  }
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
    Freeze => "freeze"
    Sort => "sort"
    Fix => "fix"
    Replace => "replace"
  }
}

///|
/// 画面の SSE（GET /api/events）に流す event。名前を書くのは SseEvent::name だけ、1 件の文（`event: …\ndata: …`）を組むのは
/// SseEvent::frame だけにする。接続の初めの hello と、チャネル（GET /api/channel）の流れは入れない。
#derive(Eq, Debug)
pub(all) enum SseEvent {
  /// 版を上げた変更。data は ChangeEvent（口の返事に client と agent_writes を足したもの）
  Changed(ChangeKind)
  /// コメントが変わった。data は {"comment": …}
  CommentChanged
  /// 保存した。data は version と saved_version。版は上げない
  Saved
  /// ほかの画面でエージェントの変更の一覧を空にした。data は {"agent_writes": 0}。版は上げない
  AgentSeen
  /// 開いているブックの名前を変えた。data は RenamedEvent（book_reply.mbt）。版は上げない
  Renamed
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
  Changed(Freeze),
  Changed(Sort),
  Changed(Fix),
  Changed(Replace),
  CommentChanged,
  Saved,
  AgentSeen,
  Renamed,
]

///|
/// SSE の event の名前。
pub fn SseEvent::name(self : SseEvent) -> String {
  match self {
    Changed(kind) => kind.event_name()
    CommentChanged => "comment"
    Saved => "saved"
    AgentSeen => "agent-seen"
    Renamed => "renamed"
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
