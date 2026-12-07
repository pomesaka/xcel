///|
/// xcel-serve の口（HTTP のメソッドと path）と、版を上げる SSE の event の種類。サーバーが受ける口、CLI と画面が送る先、
/// 画面が聞く event の名前を、ここだけで決める。口の path の文字を書くのは Route::path だけ、event の名前を書くのは
/// ChangeKind::event_name だけにする。
/// FIXME: web/ に残る文字の path と event の名前を Route と ChangeKind に寄せ、このファイルの外の `"/api/` を止める検査を足す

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
pub let routes : Array[Route] = [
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
