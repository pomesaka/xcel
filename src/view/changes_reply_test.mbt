///|
test "ChangesReply: 同じ値に読む（行と列とセルの帯、more）" {
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  let cell = (before : @view.RecordedEntry, op : @view.WriteOp) => @view.ChangedCell::{
    sheet: "S",
    at: at("B2"),
    before,
    after: Formula("A1+1"),
    text: "3",
    before_text: "1",
    after_text: "=A1+1",
    version: 2,
    op,
  }
  let band = (span : @view.RemovedSpan, more : Int32) => @view.RemovedBand::{
    sheet: "S",
    span,
    version: 3,
    cells: [(at("A3"), Value(Number(3.0)))],
    more,
  }
  let reply : @view.ChangesReply = {
    version: 3,
    saved_version: 1,
    // before と op の読み方は recorded_test が見る。ここは 1 件で足りる
    changes: [cell(Formula("B1", Spill), SetCells(styled=true))],
    removed: [
      band(Rows(first=6, last=7), 0),
      band(Cols(first=1, last=2), 4),
      band(Cells(@core.Range::parse("B2:C4").unwrap(), Leftward), 0),
      band(Cells(@core.Range::parse("A3").unwrap(), Upward), 0),
    ],
  }
  assert_eq(@view.ChangesReply::of_json(reply.to_json()), Ok(reply))
  // 返事の形（docs/agent-guide.md の「人が画面で変えたこと」）
  assert_eq(reply.removed.map(b => b.to_json().stringify()), [
    "{\"sheet\":\"S\",\"range\":\"7:8\",\"version\":3,\"shift\":\"up\",\"cells\":[{\"at\":\"A3\",\"before\":{\"value\":3}}]}",
    "{\"sheet\":\"S\",\"range\":\"B:C\",\"version\":3,\"shift\":\"left\",\"cells\":[{\"at\":\"A3\",\"before\":{\"value\":3}}],\"more\":4}",
    "{\"sheet\":\"S\",\"range\":\"B2:C4\",\"version\":3,\"shift\":\"left\",\"cells\":[{\"at\":\"A3\",\"before\":{\"value\":3}}]}",
    "{\"sheet\":\"S\",\"range\":\"A3\",\"version\":3,\"shift\":\"up\",\"cells\":[{\"at\":\"A3\",\"before\":{\"value\":3}}]}",
  ])
}

///|
test "ChangedCell::of_json: 式の種類の既定を通し、欠けた欄と読めない op は失敗にする" {
  let change = (before : Json, extra : Map[String, Json]) => {
    let o : Map[String, Json] = {
      "sheet": "S",
      "at": "A1",
      "before": before,
      "after": { "value": 1 },
      "text": "1",
      "before_text": "",
      "after_text": "1",
      "version": 2,
      "op": "set",
      "styled": false,
    }
    for k, v in extra {
      o[k] = v
    }
    Json::object(o)
  }
  let f : Json = { "formula": "B1" }
  // (名前, 項目, 読んだ（前の中身, 操作）。読めなければ None)
  let cases : Array[(String, Json, (@view.RecordedEntry, @view.WriteOp)?)] = [
    (
      "種類の無い式は普通の式",
      change(f, Map([])),
      Some((Formula("B1", Normal), SetCells(styled=false))),
    ),
    (
      "読めない種類も普通の式",
      change(f, { "before_kind": "x" }),
      Some((Formula("B1", Normal), SetCells(styled=false))),
    ),
    (
      "値に付いた種類は捨てる",
      change({ "value": 3 }, { "before_kind": "normal" }),
      Some((Value(Number(3.0)), SetCells(styled=false))),
    ),
    (
      "styled の無い set",
      change({ "value": 3 }, { "styled": Json::null() }),
      None,
    ),
    (
      "version が無い",
      change({ "value": 3 }, { "version": Json::null() }),
      None,
    ),
    ("at が番地でない", change({ "value": 3 }, { "at": "x" }), None),
    (
      "after_text が無い",
      change({ "value": 3 }, { "after_text": Json::null() }),
      None,
    ),
  ]
  for c in cases {
    assert_eq(
      @view.ChangedCell::of_json(c.1).map(r => (r.before, r.op)).to_option(),
      c.2,
      msg=c.0,
    )
  }
}

///|
test "RemovedBand::of_json: 綴りと向きの合わない帯、欠けた欄は失敗にする" {
  let band = (range : String, shift : String, extra : Map[String, Json]) => {
    let o : Map[String, Json] = {
      "sheet": "S",
      "range": range,
      "version": 3,
      "shift": shift,
      "cells": [],
    }
    for k, v in extra {
      o[k] = v
    }
    Json::object(o)
  }
  // (名前, 項目, 読んだ帯。読めなければ None)
  let cases : Array[(String, Json, @view.RemovedSpan?)] = [
    ("行", band("3:5", "up", Map([])), Some(Rows(first=2, last=4))),
    ("列", band("B:C", "left", Map([])), Some(Cols(first=1, last=2))),
    (
      "セル",
      band("B2:C4", "left", Map([])),
      Some(Cells(@core.Range::parse("B2:C4").unwrap(), Leftward)),
    ),
    ("左へ詰めた行", band("3:5", "left", Map([])), None),
    ("上へ詰めた列", band("B:C", "up", Map([])), None),
    ("挿入の向き", band("B2:C4", "down", Map([])), None),
    ("読めない範囲", band("x", "up", Map([])), None),
    ("version が無い", band("3:5", "up", { "version": Json::null() }), None),
    ("cells が無い", band("3:5", "up", { "cells": Json::null() }), None),
    ("more が 0", band("3:5", "up", { "more": 0 }), None),
  ]
  for c in cases {
    assert_eq(
      @view.RemovedBand::of_json(c.1).map(b => b.span).to_option(),
      c.2,
      msg=c.0,
    )
  }
}

///|
test "ChangesReply::of_json: changes か removed の無い返事は失敗にする" {
  let cases : Array[(String, Json)] = [
    ("changes が無い", { "version": 1, "saved_version": 0, "removed": [] }),
    ("removed が無い", { "version": 1, "saved_version": 0, "changes": [] }),
    ("saved_version が無い", { "version": 1, "changes": [], "removed": [] }),
  ]
  for c in cases {
    assert_true(@view.ChangesReply::of_json(c.1) is Err(_), msg=c.0)
  }
}
