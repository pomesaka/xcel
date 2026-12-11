///|
test "SheetReply: 返事を組み、読み戻すと同じ値になり、編集を読めない返事は失敗にする" {
  let edits : Array[@core.SheetEdit] = [
    Add(name="S2"),
    Rename(from="旧", to="新"),
    Delete(name="S2"),
    Move(name="S2", from=2, to=0),
  ]
  for e in edits {
    let r : @view.SheetReply = {
      version: 3,
      edit: e,
      sheets: ["S1"],
      changed: 0,
      comments_removed: [],
      layout: Some({ version: 3, same: [3], }),
      undoable: false,
    }
    assert_eq(@view.SheetReply::of_json(r.to_json()), Ok(r))
  }
  let unchanged : @view.SheetReply = {
    version: 3,
    edit: Rename(from="S", to="S"),
    sheets: ["S"],
    changed: 0,
    comments_removed: [],
    layout: None,
    undoable: false,
  }
  assert_eq(@view.SheetReply::of_json(unchanged.to_json()), Ok(unchanged))
  // 読めない返事
  let parse = (s : String) => @json.parse(s) catch { _ => Json::null() }
  for
    s in [
      "{\"op\":\"rename\",\"sheet\":\"新\"}", "{\"op\":\"move\",\"sheet\":\"S2\"}",
      "{\"op\":\"add\"}",
    ] {
    assert_true(@view.SheetReply::of_json(parse(s)) is Err(_), msg=s)
  }
}

///|
test "parse_sheet_body: move は sheet と to（0 から数える位置）を読み、to が無いか数でなければ断る" {
  let parse = (s : String) => @json.parse(s) catch { _ => Json::null() }
  assert_eq(
    @view.parse_sheet_body(
      parse("{\"sheet\":\"S\",\"to\":0,\"base\":4}"),
      MoveSheet,
    ),
    Ok(Move(sheet="S", to=0, base=Some(4))),
  )
  for s in ["{\"sheet\":\"S\"}", "{\"sheet\":\"S\",\"to\":\"1\"}", "{\"to\":1}"] {
    assert_true(@view.parse_sheet_body(parse(s), MoveSheet) is Err(_), msg=s)
  }
  // 本文を組んで読み戻すと同じ
  let body : @view.SheetBody = Move(sheet="S", to=2, base=None)
  assert_eq(@view.parse_sheet_body(body.to_json(), MoveSheet), Ok(body))
}
