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
    // drop_comments は削除の口だけで、真偽値で書く
    (
      false,
      { "sheet": "S", "at": 2, "drop_comments": true },
      Ok(("S", { "axis": "rows", "kind": "delete", "at": 2, "count": 1 }, None)),
    ),
    (true, { "sheet": "S", "at": 2, "drop_comments": true }, Err(())),
    (true, { "sheet": "S", "at": 2, "drop_comments": false }, Err(())),
    (false, { "sheet": "S", "at": 2, "drop_comments": "yes" }, Err(())),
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

///|
test "帯の編集の JSON は across を持ち、読み直すと同じ。across が無ければ Whole" {
  let band : @core.LineEdit = Insert(
    axis=Rows,
    at=2,
    count=1,
    across=Band(first=1, last=3),
  )
  let j = @view.line_edit_json(band)
  assert_eq(j, {
    "axis": "rows",
    "kind": "insert",
    "at": 2,
    "count": 1,
    "across": { "first": 1, "last": 3 },
  })
  assert_eq(@view.parse_line_edit(j), Ok(band))
  let whole : Json = { "axis": "cols", "kind": "delete", "at": 2, "count": 1 }
  assert_eq(
    @view.parse_line_edit(whole),
    Ok(Delete(axis=Cols, at=2, count=1, across=Whole)),
  )
  // 行と列の口の本文も across を読む（セルの口の undo）
  let body : Json = {
    "sheet": "S",
    "at": 2,
    "count": 1,
    "across": { "first": 1, "last": 3 },
  }
  let r = @view.parse_rows_body(body, (at, count) => {
    Delete(axis=Rows, at~, count~, across=Whole)
  }).unwrap()
  assert_eq(
    r.edit,
    Delete(axis=Rows, at=2, count=1, across=Band(first=1, last=3)),
  )
  assert_eq(r.to_json(), body)
  // 逆向きの帯は断る
  let bad : Json = {
    "sheet": "S",
    "at": 2,
    "across": { "first": 3, "last": 1 },
  }
  assert_true(
    @view.parse_rows_body(bad, (at, count) => {
      Insert(axis=Rows, at~, count~, across=Whole)
    })
    is Err(_),
  )
}

///|
test "セルの口の本文は range と shift を読み、口に合わない向きと形の誤りを断る" {
  // (挿入か削除か, 本文, 読めた編集)
  let cases : Array[(@view.LineOp, Json, @core.LineEdit?)] = [
    (
      Insert,
      { "sheet": "S", "range": "A3:B4", "shift": "down" },
      Some(Insert(axis=Rows, at=2, count=2, across=Band(first=0, last=1))),
    ),
    (
      Insert,
      { "sheet": "S", "range": "A3:B4", "shift": "right" },
      Some(Insert(axis=Cols, at=0, count=2, across=Band(first=2, last=3))),
    ),
    (
      Delete,
      { "sheet": "S", "range": "A3:B4", "shift": "up" },
      Some(Delete(axis=Rows, at=2, count=2, across=Band(first=0, last=1))),
    ),
    (
      Delete,
      { "sheet": "S", "range": "A3:B4", "shift": "left" },
      Some(Delete(axis=Cols, at=0, count=2, across=Band(first=2, last=3))),
    ),
    (
      Insert,
      { "sheet": "S", "range": "a3:b4", "shift": "down" },
      Some(Insert(axis=Rows, at=2, count=2, across=Band(first=0, last=1))),
    ),
    (Insert, { "sheet": "S", "range": "A3:B4", "shift": "up" }, None),
    (Delete, { "sheet": "S", "range": "A3:B4", "shift": "right" }, None),
    (Insert, { "sheet": "S", "range": "A3:B4", "shift": "x" }, None),
    (Insert, { "sheet": "S", "range": "A3:", "shift": "down" }, None),
    (Insert, { "sheet": "S", "range": "A3" }, None),
    (Insert, { "range": "A3", "shift": "down" }, None),
    (Insert, { "sheet": "S", "range": "A3", "shift": "down", "base": -1 }, None),
    // drop_comments は削除の口だけで、真偽値で書く
    (
      Delete,
      { "sheet": "S", "range": "A3", "shift": "up", "drop_comments": true },
      Some(Delete(axis=Rows, at=2, count=1, across=Band(first=0, last=0))),
    ),
    (
      Insert,
      { "sheet": "S", "range": "A3", "shift": "down", "drop_comments": true },
      None,
    ),
    (
      Delete,
      { "sheet": "S", "range": "A3", "shift": "up", "drop_comments": 1 },
      None,
    ),
  ]
  for c in cases {
    let got = @view.parse_cells_body(c.1, c.0).map(b => b.edit()).to_option()
    assert_eq(got, c.2, msg=c.1.stringify())
  }
  let body : @view.CellsBody = {
    sheet: "S",
    range: @core.Range::parse("A3:B4").unwrap(),
    shift: Down,
    base: Some(4),
    drop_comments: false,
  }
  assert_eq(
    @view.parse_cells_body(body.to_json(), Insert).map(b => b.base),
    Ok(Some(4)),
  )
}

///|
test "RowsBody::to_json: 手で組んでいた行と列の本文と同じ JSON を書く" {
  let ins = @view.LineOp::Insert.line_edit(Rows)
  // (行, 本文, JSON)
  let cases : Array[(String, @view.RowsBody, Json)] = [
    (
      "CLI（版なし）",
      {
        sheet: "S",
        edit: ins(2, 3),
        base: None,
        deleted: None,
        drop_comments: false,
      },
      { "sheet": "S", "at": 2, "count": 3 },
    ),
    (
      "画面（版あり）",
      {
        sheet: "S",
        edit: ins(2, 3),
        base: Some(7),
        deleted: None,
        drop_comments: false,
      },
      { "sheet": "S", "at": 2, "count": 3, "base": 7 },
    ),
  ]
  for c in cases {
    assert_eq(c.1.to_json(), c.2, msg=c.0)
  }
}

///|
test "drop_comments: 真なら読んで書き、無ければ偽で、偽は本文に書かない" {
  let rows = (j : Json) => {
    @view.parse_rows_body(j, (at, count) => {
      Delete(axis=Rows, at~, count~, across=Whole)
    })
  }
  let cells = (j : Json) => @view.parse_cells_body(j, Delete)
  let cases : Array[(Json, Bool)] = [
    ({ "sheet": "S", "at": 2, "drop_comments": true }, true),
    ({ "sheet": "S", "at": 2, "drop_comments": false }, false),
    ({ "sheet": "S", "at": 2 }, false),
  ]
  for c in cases {
    let b = rows(c.0).unwrap()
    assert_eq(b.drop_comments, c.1, msg=c.0.stringify())
    assert_eq(rows(b.to_json()).map(x => x.drop_comments), Ok(c.1))
    assert_eq(b.to_json() is Object(o) && o.contains("drop_comments"), c.1)
  }
  let b = cells({
    "sheet": "S",
    "range": "A3",
    "shift": "up",
    "drop_comments": true,
  }).unwrap()
  assert_true(b.drop_comments)
  assert_eq(cells(b.to_json()).map(x => x.drop_comments), Ok(true))
}
