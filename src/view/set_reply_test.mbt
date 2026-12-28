///|
test "SetReply: サーバーが書いた /api/set の返事を、画面が同じ値に読む" {
  let a1 = @core.CellRef::parse("A1").unwrap()
  let base : @view.SetReply = {
    version: 3,
    sheet: "S",
    written: [],
    skipped: [],
    cells: [],
    circular: Json::null(),
    renamed: [],
    hints: [],
  }
  // (行, 返事)
  let cases : Array[(String, @view.SetReply)] = [
    ("何も書かなかった", base),
    (
      "書いて、ほかで変わったセルを飛ばし、表の列の名前を変えた",
      {
        ..base,
        written: [
          {
            at: a1,
            before: Value(Empty),
            after: Formula("B1+1"),
            style_before: Some(0),
            style_after: Some(2),
            before_kind: None,
          },
        ],
        skipped: [{ at: a1, now: Value(Number(1)), why: Changed, }],
        cells: [(a1, "2")],
        hints: [
          {
            range: @core.Range::parse("A12:D12").unwrap(),
            above: @core.Range::parse("A11:D11").unwrap(),
            text: "t",
          },
        ],
        renamed: [
          {
            sheet: "S",
            table: "T",
            range: @core.Range::parse("A1:B3").unwrap(),
            from: "x",
            to: "y",
          },
        ],
      },
    ),
  ]
  for c in cases {
    assert_eq(@view.SetReply::of_json(c.1.to_json()), Ok(c.1), msg=c.0)
  }
  // hints が空なら欄を書かない（無ければ空と読む）
  guard base.to_json() is Object(o) else { fail("not object") }
  assert_eq(o.contains("hints"), false)
}

///|
test "SetReply::of_json: 欄の読めない返事は、飛ばさずに失敗にする" {
  // (行, 返事)
  let cases : Array[(String, Json)] = [
    ("返事でない", Json::null()),
    ("版が無い", { "sheet": "S", "circular": null }),
    ("シートが無い", { "version": 1, "circular": null }),
    ("circular が無い", { "version": 1, "sheet": "S" }),
    (
      "written の項目が読めない",
      {
        "version": 1,
        "sheet": "S",
        "circular": null,
        "written": [{ "at": "A1" }],
      },
    ),
    (
      "cells の番地が読めない",
      {
        "version": 1,
        "sheet": "S",
        "circular": null,
        "cells": [{ "at": "?", "text": "" }],
      },
    ),
    (
      "hints が並びでない",
      { "version": 1, "sheet": "S", "circular": null, "hints": "x" },
    ),
    (
      "written が並びでない",
      { "version": 1, "sheet": "S", "circular": null, "written": {} },
    ),
    (
      "skipped の項目が読めない",
      {
        "version": 1,
        "sheet": "S",
        "circular": null,
        "skipped": [{ "at": "A1" }],
      },
    ),
    (
      "renamed の範囲が読めない",
      {
        "version": 1,
        "sheet": "S",
        "circular": null,
        "renamed": [
          { "sheet": "S", "table": "T", "range": "?", "from": "a", "to": "b" },
        ],
      },
    ),
  ]
  for c in cases {
    assert_true(@view.SetReply::of_json(c.1) is Err(_), msg=c.0)
  }
}

///|
test "Written::of_json: 読めない欄は失敗にする" {
  // (行, 項目)
  let cases : Array[(String, Json)] = [
    ("before が無い", { "at": "A1", "after": { "value": 1 } }),
    (
      "style_before が数でない",
      { "at": "A1", "before": {}, "after": {}, "style_before": "x" },
    ),
    (
      "before_kind が読めない",
      { "at": "A1", "before": {}, "after": {}, "before_kind": "foo" },
    ),
  ]
  for c in cases {
    assert_true(@view.Written::of_json(c.1) is Err(_), msg=c.0)
  }
}
