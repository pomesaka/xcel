///|
test "ChangeEvent: 返事に client と agent_writes を足した data を読み、欠けた欄と食い違う op は失敗にする" {
  let merge : @view.ChangeEvent = {
    change: Merge({
      version: 2,
      sheet: "S",
      change: Merged(@core.Range::parse("A1:B2").unwrap()),
      changed: 0,
    }),
    client: "c1",
    agent_writes: 3,
  }
  let sheet : Json = {
    "op": "add",
    "sheet": "T",
    "version": 2,
    "sheets": ["S", "T"],
    "changed": 0,
    "comments_removed": [],
    "undoable": false,
    "client": "",
    "agent_writes": 0,
  }
  let with_client = (j : Json) => {
    guard j is Object(o) else { return j }
    let o = o.copy()
    o["client"] = ""
    o["agent_writes"] = 0
    Json::object(o)
  }
  let range = @core.Range::parse("A1:B2").unwrap()
  let unmoved : @view.MoveReply = {
    version: 2,
    sheet: "S",
    from: range,
    to_sheet: "S",
    to: range,
    changed: 0,
    restored: @view.Restored::empty(),
    comments_moved: [],
    circular: Json::null(),
    undo: None,
    layout: None,
  }
  let unsorted : @view.SortReply = {
    version: 2,
    sheet: "S",
    range,
    moved: 0,
    changed: 0,
    restored: @view.Restored::empty(),
    comments_moved: [],
    circular: Json::null(),
    undo: None,
    layout: None,
  }
  // 同じ返事に same_rows があれば読める
  assert_true(
    @view.ChangeEvent::of_json(
      Move,
      with_client(
        @view.MoveReply::{
          ..unmoved,
          layout: Some({ version: 2, same: [2], }),
        }.to_json(),
      ),
    )
    is Ok(_),
  )
  let with_same = (j : Json) => {
    guard j is Object(o) else { return j }
    let o = o.copy()
    o["same_rows"] = [2]
    Json::object(o)
  }
  let without = (j : Json, key : String) => {
    guard j is Object(o) else { return j }
    let o = o.copy()
    o.remove(key)
    Json::object(o)
  }
  let with_op = (j : Json, op : String) => {
    guard j is Object(o) else { return j }
    let o = o.copy()
    o["op"] = Json::string(op)
    Json::object(o)
  }
  assert_eq(@view.ChangeEvent::of_json(Merge, merge.to_json()), Ok(merge))
  assert_eq(get_op(merge.to_json()), Some("merge"))
  assert_true(@view.ChangeEvent::of_json(Sheets, with_same(sheet)) is Ok(_))
  // (行, 種類, data)
  let bad : Array[(String, @view.ChangeKind, Json)] = [
    ("結合の op が解除", Merge, with_op(merge.to_json(), "unmerge")),
    ("結合の op が無い", Merge, without(merge.to_json(), "op")),
    ("client が無い", Merge, without(merge.to_json(), "client")),
    ("agent_writes が無い", Merge, without(merge.to_json(), "agent_writes")),
    ("シートの編集に same_rows が無い", Sheets, sheet),
    ("移動に same_rows が無い", Move, with_client(unmoved.to_json())),
    (
      "並べ替えに same_rows が無い",
      Sort,
      with_client(unsorted.to_json()),
    ),
    ("種類と返事が合わない", CellValues, merge.to_json()),
  ]
  for c in bad {
    assert_true(@view.ChangeEvent::of_json(c.1, c.2) is Err(_), msg=c.0)
  }
}

///|
fn get_op(j : Json) -> String? {
  match j {
    Object({ "op": String(op), .. }) => Some(op)
    _ => None
  }
}

///|
test "ChangeKind::shifts_addresses: 番地のずれる編集は行と列、移動、並べ替え、シートの編集だけ" {
  let shifting : Array[@view.ChangeKind] = [Lines, Move, Sort, Sheets]
  for event in @view.sse_events {
    guard event is Changed(kind) else { continue }
    assert_eq(
      kind.shifts_addresses(),
      shifting.contains(kind),
      msg=event.name(),
    )
  }
}

///|
test "Change::shifts_addresses: シートの event のうち、並べ替えだけは番地をずらさず、same_rows の無い data を読む" {
  let reply = (edit : @core.SheetEdit, layout : @view.RowsLayout?) => @view.SheetReply::{
    version: 2,
    edit,
    sheets: ["A", "B"],
    changed: 0,
    comments_removed: [],
    layout,
    undoable: false,
  }
  let moved = reply(Move(name="B", from=1, to=0), None)
  let c : @view.Change = Sheets(moved)
  assert_false(c.shifts_addresses())
  assert_eq(@view.Change::of_json(Sheets, moved.to_json()), Ok(c))
  // ほかのシートの編集は番地をずらし、same_rows が無ければ読まない
  let renamed = reply(Rename(from="A", to="X"), None)
  assert_true(@view.Change::Sheets(renamed).shifts_addresses())
  assert_true(@view.Change::of_json(Sheets, renamed.to_json()) is Err(_))
}
