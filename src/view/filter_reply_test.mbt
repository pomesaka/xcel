///|
test "FilterReply: サーバーが書いた返事を同じ値に読み、前の条件と隠れを元に戻す本文にする" {
  let r : @view.FilterReply = {
    version: 4,
    sheet: "S",
    filter: { "range": "A1:B9", "columns": [] },
    rows: [(2, 3, true)],
    before_filter: Json::null(),
    before_rows: [(2, 3, false)],
    changed: 1,
    circular: Json::null(),
  }
  assert_eq(@view.FilterReply::of_json(r.to_json()), Ok(r))
  assert_false(r.unchanged())
  assert_eq(r.undo_body(), {
    "sheet": "S",
    "filter": null,
    "rows": [{ "at": 2, "count": 2, "hidden": false }],
  })
  let same = { ..r, filter: Json::null(), rows: [], before_rows: [], }
  assert_true(same.unchanged())
  assert_true(
    @view.FilterReply::of_json({ "version": 1, "sheet": "S" }) is Err(_),
  )
}

///|
test "FilterReply::of_json: 欄の読めない返事は失敗にする" {
  let ok = @view.FilterReply::{
    version: 4,
    sheet: "S",
    filter: Json::null(),
    rows: [],
    before_filter: Json::null(),
    before_rows: [],
    changed: 0,
    circular: Json::null(),
  }.to_json()
  guard ok is Object(o) else { fail("返事の形") }
  let without = (key : String) => {
    let c = o.copy()
    c.remove(key)
    Json::object(c)
  }
  let before_rows = o.copy()
  before_rows["before"] = { "filter": null, "rows": [{ "at": -1 }] }
  // (行, 返事)
  let bad : Array[(String, Json)] = [
    ("版が無い", without("version")),
    ("rows が無い", without("rows")),
    ("before が無い", without("before")),
    ("before.rows が読めない", Json::object(before_rows)),
    ("circular が無い", without("circular")),
  ]
  for c in bad {
    assert_true(@view.FilterReply::of_json(c.1) is Err(_), msg=c.0)
  }
}
