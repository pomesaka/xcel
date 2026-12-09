///|
test "FormatReply: サーバーが書いた返事を同じ値に読み、読めない返事は失敗にする" {
  let a1 = @core.CellRef::parse("A1").unwrap()
  let r : @view.FormatReply = {
    version: 3,
    sheet: "S",
    range: @core.Range::parse("A1:B1"),
    formatted: [{ at: a1, before: 0, after: 5, }],
    skipped: [{ at: a1, style_now: 2, }],
    cells: [(a1, "1.50")],
  }
  assert_eq(@view.FormatReply::of_json(r.to_json()), Ok(r))
  let restore = { ..r, range: None, skipped: [], cells: [], }
  assert_eq(@view.FormatReply::of_json(restore.to_json()), Ok(restore))
  // (行, 返事)
  let bad : Array[(String, Json)] = [
    ("版が無い", { "sheet": "S" }),
    (
      "formatted の番号が無い",
      {
        "version": 1,
        "sheet": "S",
        "formatted": [{ "at": "A1", "style_before": 0 }],
      },
    ),
    ("range が読めない", { "version": 1, "sheet": "S", "range": "?" }),
    (
      "cells の番地が読めない",
      { "version": 1, "sheet": "S", "cells": [{ "at": "?", "text": "" }] },
    ),
  ]
  for c in bad {
    assert_true(@view.FormatReply::of_json(c.1) is Err(_), msg=c.0)
  }
}
