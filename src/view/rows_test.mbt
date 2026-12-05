///|
test "parse_row_edit は row_edit_json の形を読み、範囲の外と形の違いを断る" {
  // (JSON, 読めたときの編集の JSON, 断るか)
  let cases : Array[(Json, Bool)] = [
    ({ "kind": "insert", "at": 0, "count": 1 }, true),
    ({ "kind": "delete", "at": 4, "count": 3 }, true),
    ({ "kind": "insert", "at": 0, "count": 0 }, false),
    ({ "kind": "insert", "at": -1, "count": 1 }, false),
    ({ "kind": "insert", "at": 1.5, "count": 1 }, false),
    ({ "kind": "delete", "at": 1048575, "count": 2 }, false),
    ({ "kind": "move", "at": 0, "count": 1 }, false),
    ({ "at": 0, "count": 1 }, false),
    ("insert", false),
  ]
  for c in cases {
    match @view.parse_row_edit(c.0) {
      Ok(e) => {
        assert_true(c.1, msg=c.0.stringify())
        assert_eq(@view.row_edit_json(e), c.0)
      }
      Err(_) => assert_false(c.1, msg=c.0.stringify())
    }
  }
}

///|
test "parse_rows_body は口の kind で編集を作り、count の既定は 1、base は無くてよい" {
  // (kind, 本文, 期待する（シート, 編集の JSON, base）か Err)
  let cases : Array[(String, Json, Result[(String, Json, Int32?), Unit])] = [
    (
      "insert",
      { "sheet": "S", "at": 2 },
      Ok(("S", { "kind": "insert", "at": 2, "count": 1 }, None)),
    ),
    (
      "delete",
      { "sheet": "S", "at": 2, "count": 3, "base": 7 },
      Ok(("S", { "kind": "delete", "at": 2, "count": 3 }, Some(7))),
    ),
    ("insert", { "at": 2 }, Err(())),
    ("insert", { "sheet": "S" }, Err(())),
    ("insert", { "sheet": "S", "at": 2, "base": -1 }, Err(())),
  ]
  for c in cases {
    let got = match @view.parse_rows_body(c.0, c.1) {
      Ok(b) => Ok((b.sheet, @view.row_edit_json(b.edit), b.base))
      Err(_) => Err(())
    }
    assert_eq(got, c.2, msg=c.1.stringify())
  }
}
