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
test "Route::path と verb は、これまでの口の綴りを変えず、routes はどの口も持つ" {
  let cases : Array[(@view.Route, String)] = [
    (Book, "Get /api/book"),
    (Cell, "Get /api/cell"),
    (Sheet, "Get /api/sheet"),
    (Cells, "Get /api/cells"),
    (Range, "Get /api/range"),
    (Region, "Get /api/region"),
    (FillDown, "Get /api/fill-down"),
    (Edge, "Get /api/edge"),
    (Find, "Get /api/find"),
    (Validate, "Get /api/validate"),
    (Events, "Get /api/events"),
    (Read, "Post /api/read"),
    (Changes, "Get /api/changes"),
    (AgentChanges, "Get /api/agent-changes"),
    (ChangesClear, "Post /api/changes/clear"),
    (AgentChangesClear, "Post /api/agent-changes/clear"),
    (Save, "Post /api/save"),
    (Set, "Post /api/set"),
    (Format, "Post /api/format"),
    (Move, "Post /api/move"),
    (Sort, "Post /api/sort"),
    (AutoFilter, "Post /api/autofilter"),
    (Sheets(AddSheet), "Post /api/sheets/add"),
    (Sheets(RenameSheet), "Post /api/sheets/rename"),
    (Sheets(DeleteSheet), "Post /api/sheets/delete"),
    (Merge(Merge), "Post /api/merge"),
    (Merge(Unmerge), "Post /api/unmerge"),
    (Rules(Validation), "Post /api/validations"),
    (Rules(Cf), "Post /api/cf"),
    (Size(Rows), "Post /api/rows/height"),
    (Size(Cols), "Post /api/cols/width"),
    (Hidden(Rows), "Post /api/rows/hidden"),
    (Hidden(Cols), "Post /api/cols/hidden"),
    (Lines(Rows, Insert), "Post /api/rows/insert"),
    (Lines(Rows, Delete), "Post /api/rows/delete"),
    (Lines(Cols, Insert), "Post /api/cols/insert"),
    (Lines(Cols, Delete), "Post /api/cols/delete"),
    (ShiftCells(Insert), "Post /api/cells/insert"),
    (ShiftCells(Delete), "Post /api/cells/delete"),
    (Comments, "Get /api/comments"),
    (Comment(Add), "Post /api/comments"),
    (Comment(Send), "Post /api/comment/send"),
    (Comment(Reply), "Post /api/comment/reply"),
    (Comment(Resolve), "Post /api/comment/resolve"),
    (Channel, "Get /api/channel"),
    (Channels, "Get /api/channels"),
  ]
  for c in cases {
    assert_eq(verb_name(c.0) + " " + c.0.path(), c.1)
    assert_true(@view.routes.contains(c.0), msg=c.1)
  }
  assert_eq(@view.routes.length(), cases.length())
}

///|
test "Route::parse: 知らない path と、メソッドだけが違う口は None" {
  let cases : Array[(@view.Method, String)] = [
    (Get, "/api/set"),
    (Post, "/api/book"),
    (Post, "/api/cols/move"),
    (Get, "/api/book/"),
    (Get, "/"),
  ]
  for c in cases {
    assert_eq(@view.Route::parse(c.0, c.1), None, msg=c.1)
  }
}

///|
test "ChangeKind::event_name は、画面が聞く event の名前を変えない" {
  let cases : Array[(@view.ChangeKind, String)] = [
    (CellValues, "change"),
    (Lines, "rows"),
    (Format, "format"),
    (Size, "size"),
    (Merge, "merge"),
    (Sheets, "sheets"),
    (Rules, "rules"),
    (Move, "move"),
    (Hidden, "hidden"),
    (AutoFilter, "autofilter"),
    (Sort, "sort"),
  ]
  for c in cases {
    assert_eq(c.0.event_name(), c.1)
  }
}
