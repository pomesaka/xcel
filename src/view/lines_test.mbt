///|
test "parse_line_edit は line_edit_json の形を読み、範囲の外と形の違いを断る" {
  // (JSON, 読めるか。読めたら line_edit_json で同じ JSON に戻る)
  let cases : Array[(Json, Bool)] = [
    ({ "axis": "rows", "kind": "insert", "at": 0, "count": 1 }, true),
    ({ "axis": "rows", "kind": "delete", "at": 4, "count": 3 }, true),
    ({ "axis": "cols", "kind": "insert", "at": 16383, "count": 1 }, true),
    ({ "axis": "cols", "kind": "delete", "at": 2, "count": 3 }, true),
    // 列は 16384 列まで。行なら通る位置でも断る
    ({ "axis": "cols", "kind": "insert", "at": 16384, "count": 1 }, false),
    ({ "axis": "cols", "kind": "delete", "at": 16383, "count": 2 }, false),
    ({ "axis": "diagonal", "kind": "insert", "at": 0, "count": 1 }, false),
    ({ "kind": "insert", "at": 0, "count": 0 }, false),
    ({ "kind": "insert", "at": -1, "count": 1 }, false),
    ({ "kind": "insert", "at": 1.5, "count": 1 }, false),
    ({ "kind": "delete", "at": 1048575, "count": 2 }, false),
    ({ "kind": "move", "at": 0, "count": 1 }, false),
    ({ "at": 0, "count": 1 }, false),
    ("insert", false),
  ]
  for c in cases {
    match @view.parse_line_edit(c.0) {
      Ok(e) => {
        assert_true(c.1, msg=c.0.stringify())
        assert_eq(@view.line_edit_json(e), c.0)
      }
      Err(_) => assert_false(c.1, msg=c.0.stringify())
    }
  }
}

///|
test "parse_rows_body は口の作り方で編集を作り、count の既定は 1、base は無くてよい" {
  // (挿入か, 本文, 期待する（シート, 編集の JSON, base）か Err)
  let cases : Array[(Bool, Json, Result[(String, Json, Int32?), Unit])] = [
    (
      true,
      { "sheet": "S", "at": 2 },
      Ok(("S", { "axis": "rows", "kind": "insert", "at": 2, "count": 1 }, None)),
    ),
    (
      false,
      { "sheet": "S", "at": 2, "count": 3, "base": 7 },
      Ok(
        (
          "S",
          { "axis": "rows", "kind": "delete", "at": 2, "count": 3 },
          Some(7),
        ),
      ),
    ),
    (true, { "at": 2 }, Err(())),
    (true, { "sheet": "S" }, Err(())),
    (true, { "sheet": "S", "at": 2, "base": -1 }, Err(())),
    (
      true,
      { "sheet": "S", "at": 2, "base": 5, "deleted": 5 },
      Ok(
        (
          "S",
          { "axis": "rows", "kind": "insert", "at": 2, "count": 1 },
          Some(5),
        ),
      ),
    ),
    // deleted は base と一緒に、挿入の口だけで書く
    (true, { "sheet": "S", "at": 2, "deleted": 5 }, Err(())),
    (false, { "sheet": "S", "at": 2, "base": 5, "deleted": 5 }, Err(())),
    (true, { "sheet": "S", "at": 2, "base": 5, "deleted": -1 }, Err(())),
  ]
  for c in cases {
    let make : (Int32, Int32) -> @core.LineEdit = if c.0 {
      (at, count) => Insert(axis=Rows, at~, count~, across=Whole)
    } else {
      (at, count) => Delete(axis=Rows, at~, count~, across=Whole)
    }
    let got = match @view.parse_rows_body(c.1, make) {
      Ok(b) => {
        // to_json で書いた本文は、同じ本文として読み直せる
        assert_eq(
          @view.parse_rows_body(b.to_json(), make).map(x => x.to_json()),
          Ok(b.to_json()),
        )
        Ok((b.sheet, @view.line_edit_json(b.edit), b.base))
      }
      Err(_) => Err(())
    }
    assert_eq(got, c.2, msg=c.1.stringify())
  }
}

///|
test "parse_line_edit は axis が無ければ行の編集にする" {
  assert_eq(
    @view.parse_line_edit({ "kind": "insert", "at": 2, "count": 1 }),
    Ok(Insert(axis=Rows, at=2, count=1, across=Whole)),
  )
}
