///|
/// 見出し ID、担当、数。T-2 は 2 行ある。B1:D1 の結合はない。
fn keyed_book() -> @core.Workbook {
  book([
    (
      "S",
      [
        ("A1", Text("ID"), 0),
        ("B1", Text("担当"), 0),
        ("C1", Text("数"), 0),
        ("A2", Text("T-1"), 0),
        ("B2", Text("x"), 0),
        ("A3", Number(7.0), 0),
        ("A4", Text("T-2"), 0),
        ("A5", Text("T-2"), 0),
      ],
    ),
  ])
}

///|
test "locate_by_key はキーの値で行を、見出しで列を決め、当たらないか重なれば断る" {
  // (キー, 値, 欄, 期待する番地か Err)
  let cases : Array[(String, String, String, Result[String, Unit])] = [
    ("ID", "T-1", "担当", Ok("B2")),
    ("ID", "T-1", "数", Ok("C2")),
    ("ID", "7", "担当", Ok("B3")),
    ("ID", "T-9", "担当", Err(())),
    ("ID", "T-2", "担当", Err(())),
    ("ID", "T-1", "無い欄", Err(())),
    ("無いキー", "T-1", "担当", Err(())),
  ]
  let wb = keyed_book()
  let s = wb.sheet("S").unwrap()
  for c in cases {
    let got = match @view.locate_by_key(wb, s, key=c.0, value=c.1, column=c.2) {
      Ok(at) => Ok(at.to_a1())
      Err(_) => Err(())
    }
    assert_eq(got, c.3, msg=c.0 + "=" + c.1 + " " + c.2)
  }
}

///|
test "locate_by_key は複数の列にまたがる欄を断る" {
  let wb = tree([("T-1", 0, "a")])
  let s = wb.sheet("S").unwrap()
  assert_true(
    @view.locate_by_key(wb, s, key="ID", value="T-1", column="タスク")
    is Err(_),
  )
}

///|
test "resolve_keyed_cells はキーで指したセルを番地に直し、ほかの欄とセルはそのまま残す" {
  // (本文, 期待する本文か Err)
  let cases : Array[(Json, Result[Json, Unit])] = [
    (
      {
        "sheet": "S",
        "base": 3,
        "cells": [
          { "key": { "ID": "T-1" }, "column": "担当", "value": "y" },
          { "at": "C9", "value": 1 },
        ],
      },
      Ok({
        "sheet": "S",
        "base": 3,
        "cells": [{ "at": "B2", "value": "y" }, { "at": "C9", "value": 1 }],
      }),
    ),
    // 見出しの段を指す
    (
      {
        "sheet": "S",
        "header_rows": { "first": 0, "last": 0 },
        "cells": [{ "key": { "ID": "7" }, "column": "数", "value": 1 }],
      },
      Ok({ "sheet": "S", "cells": [{ "at": "C3", "value": 1 }] }),
    ),
    // キーの無い本文はそのまま
    (
      { "sheet": "S", "cells": [{ "at": "A1", "value": 1 }] },
      Ok({ "sheet": "S", "cells": [{ "at": "A1", "value": 1 }] }),
    ),
    (
      {
        "sheet": "S",
        "cells": [
          { "at": "A1", "key": { "ID": "T-1" }, "column": "担当", "value": 1 },
        ],
      },
      Err(()),
    ),
    (
      { "sheet": "S", "cells": [{ "key": { "ID": "T-1" }, "value": 1 }] },
      Err(()),
    ),
    // キーで指していてシートが無い
    (
      {
        "sheet": "Nope",
        "cells": [{ "key": { "ID": "T-1" }, "column": "担当", "value": 1 }],
      },
      Err(()),
    ),
    // 見出しの段の形が違う
    (
      {
        "sheet": "S",
        "header_rows": 1,
        "cells": [{ "key": { "ID": "T-1" }, "column": "担当", "value": 1 }],
      },
      Err(()),
    ),
    // キーに欄が 2 つ、キーの値が文字でない
    (
      {
        "sheet": "S",
        "cells": [
          { "key": { "ID": "T-1", "担当": "x" }, "column": "数", "value": 1 },
        ],
      },
      Err(()),
    ),
    (
      {
        "sheet": "S",
        "cells": [{ "key": { "ID": 7 }, "column": "数", "value": 1 }],
      },
      Err(()),
    ),
    (
      {
        "sheet": "S",
        "cells": [{ "key": { "ID": "T-2" }, "column": "担当", "value": 1 }],
      },
      Err(()),
    ),
  ]
  let wb = keyed_book()
  for c in cases {
    let got = match @view.resolve_keyed_cells(wb, c.0) {
      Ok(j) => Ok(j)
      Err(_) => Err(())
    }
    assert_eq(got, c.1, msg=c.0.stringify())
  }
}
