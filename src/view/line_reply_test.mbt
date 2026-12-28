///|
test "LinesReply: 挿入、戻せない削除、削除を戻した返事を同じ値に読む" {
  let del : @core.LineEdit = Delete(axis=Rows, at=2, count=1, across=Whole)
  let ins : @core.LineEdit = Insert(axis=Rows, at=2, count=1, across=Whole)
  let base : @view.LinesReply = {
    version: 4,
    sheet: "S",
    edit: ins,
    changed: 1,
    comments_removed: [],
    circular: Json::null(),
    undo: Some({
      sheet: "S",
      edit: del,
      base: Some(4),
      deleted: None,
      drop_comments: false,
    }),
    undo_blocked: None,
    restored: None,
    layout: { version: 4, same: [4], },
  }
  // (行, 返事)
  let cases : Array[(String, @view.LinesReply)] = [
    ("挿入", base),
    (
      "戻せない削除",
      {
        ..base,
        edit: del,
        undo: None,
        undo_blocked: Some("表に掛かる"),
        comments_removed: ["c1"],
      },
    ),
    (
      "削除を戻した",
      {
        ..base,
        undo: Some({
          sheet: "S",
          edit: del,
          base: Some(4),
          deleted: None,
          drop_comments: false,
        }),
        restored: Some({
          comments: ["c2"],
          skipped: [Part(sheet=Some("S"), part="merges")],
        }),
      },
    ),
    (
      "削除の undo は挿入の口へ deleted を持つ",
      {
        ..base,
        edit: del,
        undo: Some({
          sheet: "S",
          edit: ins,
          base: Some(4),
          deleted: Some(4),
          drop_comments: false,
        }),
      },
    ),
  ]
  for c in cases {
    assert_eq(@view.LinesReply::of_json(c.1.to_json()), Ok(c.1), msg=c.0)
  }
}

///|
test "HiddenReply と SizeReply: サーバーが書いた返事を同じ値に読み、元に戻す本文を作る" {
  let h : @view.HiddenReply = {
    version: 6,
    sheet: "S",
    axis: Cols,
    at: 1,
    count: 3,
    hidden: true,
    before: [{ at: 1, count: 3, hidden: false, }],
    skipped: [{ at: 5, count: 1, hidden: true, }],
    changed: 0,
    circular: Json::null(),
  }
  assert_eq(@view.HiddenReply::of_json(h.to_json()), Ok(h))
  assert_eq(h.undo_bodies(), [
    {
      sheet: "S",
      axis: Cols,
      at: 1,
      count: 3,
      hidden: false,
      expect: Some(true),
      base: Some(6),
    },
  ])
  let z : @view.SizeReply = {
    version: 8,
    sheet: "S",
    axis: Rows,
    single: Some({ at: 0, count: 2, size: Some(30), }),
    before: [
      {
        at: 0,
        count: 2,
        to: { size: Some(15), expect: Some(Some(30)), fit: true, },
      },
    ],
    skipped: [{ at: 4, count: 1, size: None, why: Custom, }],
  }
  assert_eq(@view.SizeReply::of_json(z.to_json()), Ok(z))
  assert_eq(z.undo_body().map(b => b.spans), Some(z.before))
  assert_eq({ ..z, before: [], }.undo_body(), None)
}

///|
test "行と列の返事の of_json: 欄の読めない返事は失敗にする" {
  let lines : Array[(String, Json)] = [
    ("版が無い", { "sheet": "S" }),
    (
      "same_rows が無い",
      {
        "version": 1,
        "sheet": "S",
        "edit": { "axis": "rows", "kind": "insert", "at": 0, "count": 1 },
        "changed": 0,
        "comments_removed": [],
        "circular": null,
        "undo": null,
      },
    ),
  ]
  assert_true(
    @view.LinesReply::of_json({
      "version": 1,
      "sheet": "S",
      "edit": { "axis": "rows", "kind": "insert", "at": 0, "count": 1 },
      "changed": 0,
      "comments_removed": [],
      "circular": null,
      "undo": null,
      "same_rows": [1],
    })
    is Err(_),
    msg="挿入の返事に undo が無い",
  )
  for c in lines {
    assert_true(@view.LinesReply::of_json(c.1) is Err(_), msg=c.0)
  }
  assert_true(
    @view.HiddenReply::of_json({
      "version": 1,
      "sheet": "S",
      "axis": "rows",
      "at": 0,
      "count": 1,
      "hidden": "yes",
      "circular": null,
    })
    is Err(_),
  )
  assert_true(
    @view.SizeReply::of_json({
      "version": 1,
      "sheet": "S",
      "axis": "cols",
      "skipped": [{ "at": 0, "count": 1, "width": 3, "why": "other" }],
    })
    is Err(_),
  )
}
