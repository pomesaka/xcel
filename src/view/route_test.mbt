///|
fn verb_name(r : @view.Route) -> String {
  match r.verb() {
    Get => "Get"
    Post => "Post"
  }
}

///|
test "Route: どの口も、メソッドと path から同じ口に読み戻せ、メソッドと path の組はほかの口と重ならない" {
  let seen : Map[String, @view.Route] = Map([])
  for r in @view.routes {
    assert_eq(@view.Route::parse(r.verb(), r.path()), Some(r), msg=r.path())
    let key = verb_name(r) + " " + r.path()
    assert_eq(seen.get(key), None, msg=key)
    seen[key] = r
  }
}

///|
/// 口ごとの綴り（メソッドと path）。ワイルドカードを書かずに全部の構成子を並べるので、Route に構成子を足すと
/// 網羅の検査がここで止める。足したら spelled_arms を上げ、routes にも足す（下のテストが数を比べる）。
fn spelled(r : @view.Route) -> String {
  match r {
    Book => "Get /api/book"
    Cell => "Get /api/cell"
    Sheet => "Get /api/sheet"
    Cells => "Get /api/cells"
    Range => "Get /api/range"
    Region => "Get /api/region"
    FillDown => "Get /api/fill-down"
    Edge => "Get /api/edge"
    Find => "Get /api/find"
    Validate => "Get /api/validate"
    Events => "Get /api/events"
    Read => "Post /api/read"
    Changes => "Get /api/changes"
    AgentChanges => "Get /api/agent-changes"
    ChangesClear => "Post /api/changes/clear"
    AgentChangesClear => "Post /api/agent-changes/clear"
    Save => "Post /api/save"
    BookRename => "Post /api/book/rename"
    Set => "Post /api/set"
    Format => "Post /api/format"
    Fix => "Post /api/fix"
    Replace => "Post /api/replace"
    Move => "Post /api/move"
    Sort => "Post /api/sort"
    AutoFilter => "Post /api/autofilter"
    Freeze => "Post /api/freeze"
    Sheets(AddSheet) => "Post /api/sheets/add"
    Sheets(RenameSheet) => "Post /api/sheets/rename"
    Sheets(DeleteSheet) => "Post /api/sheets/delete"
    Sheets(MoveSheet) => "Post /api/sheets/move"
    Merge(Merge) => "Post /api/merge"
    Merge(Unmerge) => "Post /api/unmerge"
    Rules(Validation) => "Post /api/validations"
    Rules(Cf) => "Post /api/cf"
    Size(Rows) => "Post /api/rows/height"
    Size(Cols) => "Post /api/cols/width"
    Fit(Rows) => "Post /api/rows/fit"
    Fit(Cols) => "Post /api/cols/fit"
    Hidden(Rows) => "Post /api/rows/hidden"
    Hidden(Cols) => "Post /api/cols/hidden"
    Lines(Rows, Insert) => "Post /api/rows/insert"
    Lines(Rows, Delete) => "Post /api/rows/delete"
    Lines(Cols, Insert) => "Post /api/cols/insert"
    Lines(Cols, Delete) => "Post /api/cols/delete"
    ShiftCells(Insert) => "Post /api/cells/insert"
    ShiftCells(Delete) => "Post /api/cells/delete"
    Comments => "Get /api/comments"
    Comment(Add) => "Post /api/comments"
    Comment(Send) => "Post /api/comment/send"
    Comment(Reply) => "Post /api/comment/reply"
    Comment(Resolve) => "Post /api/comment/resolve"
    Channel => "Get /api/channel"
    Channels => "Get /api/channels"
    Shot(Start) => "Post /api/shot"
    Shot(Spec) => "Get /api/shot/spec"
    Shot(Done) => "Post /api/shot/done"
    Shot(Result) => "Get /api/shot/result"
  }
}

///|
/// spelled の腕の数。
let spelled_arms = 57

///|
test "Route::path と verb は、これまでの口の綴りを変えず、routes はどの口も持つ" {
  assert_eq(@view.routes.length(), spelled_arms)
  // 同じ口が 2 回入り、ほかの口が抜けた並びも止める
  let distinct : Map[String, Unit] = Map([])
  for r in @view.routes {
    distinct[spelled(r)] = ()
  }
  assert_eq(distinct.length(), spelled_arms)
  for r in @view.routes {
    assert_eq(verb_name(r) + " " + r.path(), spelled(r))
    assert_true(@view.is_api_path(r.path()), msg=r.path())
  }
}

///|
test "Route::parse: 知らない path と、メソッドだけが違う口は None" {
  let cases : Array[(@view.Method, String)] = [
    (Get, "/api/set"),
    (Post, "/api/book"),
    (Post, "/api/cols/move"),
    (Get, "/api/book/"),
    (Get, "/api/book/rename"),
    (Get, "/"),
  ]
  for c in cases {
    assert_eq(@view.Route::parse(c.0, c.1), None, msg=c.1)
  }
}

///|
test "Route::url は値を逃がしてクエリを並びのまま付け、クエリが無ければ path だけ" {
  // サーバーが戻すことは serve_wbtest の「split_query: @view.Route::url が逃がした値を、同じ値に戻す」が確かめる
  let cases : Array[(@view.Route, Array[(String, String)], String)] = [
    (Book, [], "/api/book"),
    (
      Range,
      [("name", "/a b+あ"), ("range", "A1:B2")],
      "/api/range?name=/a%20b%2B%E3%81%82&range=A1%3AB2",
    ),
    (Events, [("k", "abc")], "/api/events?k=abc"),
    // 英数字と -_.~ と / は逃がさない
    (Find, [("q", "aZ9-_.~/")], "/api/find?q=aZ9-_.~/"),
  ]
  for c in cases {
    assert_eq(c.0.url(c.1), c.2)
  }
}

///|
/// event ごとの名前。ワイルドカードを書かずに全部の構成子（ChangeKind も）を並べるので、種類を足すと網羅の検査がここで
/// 止める。足したら sse_event_arms を上げ、sse_events にも足す（下のテストが数を比べる）。
fn sse_spelled(e : @view.SseEvent) -> String {
  match e {
    Changed(CellValues) => "change"
    Changed(Lines) => "rows"
    Changed(Format) => "format"
    Changed(Size) => "size"
    Changed(Merge) => "merge"
    Changed(Sheets) => "sheets"
    Changed(Rules) => "rules"
    Changed(Move) => "move"
    Changed(Hidden) => "hidden"
    Changed(AutoFilter) => "autofilter"
    Changed(Freeze) => "freeze"
    Changed(Sort) => "sort"
    Changed(Fix) => "fix"
    Changed(Replace) => "replace"
    CommentChanged => "comment"
    Saved => "saved"
    AgentSeen => "agent-seen"
    Renamed => "renamed"
  }
}

///|
/// sse_spelled の腕の数。
let sse_event_arms = 18

///|
test "SseEvent: 画面が聞く event はどの種類も持ち、名前を変えず、名前から読み戻せる" {
  let distinct : Map[String, Unit] = Map([])
  for e in @view.sse_events {
    assert_eq(e.name(), sse_spelled(e))
    assert_eq(@view.SseEvent::parse(e.name()), Some(e), msg=e.name())
    distinct[e.name()] = ()
  }
  assert_eq(@view.sse_events.length(), sse_event_arms)
  assert_eq(distinct.length(), sse_event_arms)
  assert_eq(@view.SseEvent::parse("hello"), None)
}

///|
test "SseEvent::frame は 1 件の SSE の文を組む" {
  assert_eq(
    @view.SseEvent::Saved.frame({ "version": 3 }),
    "event: saved\ndata: {\"version\":3}\n\n",
  )
}

///|
test "Route::url は、対になっていないサロゲートを含む値でも abort しない" {
  // UTF-8 の逃がし方は @url.percent_encode のテストが、残す文字は上の Route::url のテストが照らす
  let lone = String::from_array([Int32::unsafe_to_char(0xD800)])
  assert_eq(
    @view.Route::Find.url([("q", "a" + lone)]),
    "/api/find?q=a%EF%BF%BD",
  )
}

///|
test "Route::url が逃がした値を、@url.percent_decode が同じ値に戻す（サーバーの split_query が使う）" {
  let values = [
    "", "a/b", "a?b", "a#b", "a&b", "a+b", "50%", "%2F", "a b", "a=b", "it's (1)!*~",
    "..//x", "q\"t<>", "日本語", "😀x", "é", "aZ9-_.~/",
  ]
  for v in values {
    let url = @view.Route::Find.url([("q", v)])
    guard url.strip_prefix("/api/find?q=") is Some(sent) else { abort(url) }
    assert_eq(@url.percent_decode(sent.to_owned()), v, msg=v)
  }
}
