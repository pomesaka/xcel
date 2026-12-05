///|
test "sheet_edit_fields と sheet_edit_of_reply: 返事の欄を組み、読み戻すと同じ編集になる" {
  let edits : Array[@core.SheetEdit] = [
    Add(name="S2"),
    Rename(from="旧", to="新"),
    Delete(name="S2"),
  ]
  for e in edits {
    let j = Json::object(@view.sheet_edit_fields(e))
    assert_eq(@view.sheet_edit_of_reply(j), Some(e))
  }
  // 読めない返事
  let parse = (s : String) => @json.parse(s) catch { _ => Json::null() }
  for
    s in [
      "{\"op\":\"rename\",\"sheet\":\"新\"}", "{\"op\":\"move\",\"sheet\":\"S2\"}",
      "{\"op\":\"add\"}",
    ] {
    assert_eq(@view.sheet_edit_of_reply(parse(s)), None, msg=s)
  }
}
