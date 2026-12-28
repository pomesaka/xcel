///|
/// 置き換えのテストのブック。値は作り物。
/// A1=文字 foo1、B1==A1&"x"（foo1x）、C1==LEN(A1)（式の文字に foo が無い）、A2=1234.5（#,##0.00）、B2=TRUE、C2=#N/A、
/// A3=文字 abc12、B3=文字 ABC、C3=文字 x=1、E1==SEQUENCE(2)、E2=こぼれた 2、A5=文字 foo（範囲 A1:E3 の外）。
fn replace_book() -> (@core.Workbook, @core.Sheet) {
  let wb = @core.Workbook::new()
  wb.styles.cell_formats.push(
    @core.CellFormat::new(num_fmt_id=4, font_id=0, fill_id=0),
  )
  let s = @core.SheetDraft::new("S")
  let put = (a1 : String, cell : @core.Cell) => s.set(cref(a1), cell).unwrap()
  put("A1", @core.Cell::new(Text("foo1")))
  put(
    "B1",
    @core.Cell::new(Text("foo1x"), formula=@core.Formula::normal("A1&\"x\"")),
  )
  put(
    "C1",
    @core.Cell::new(Number(4.0), formula=@core.Formula::normal("LEN(A1)")),
  )
  put("A2", @core.Cell::new(Number(1234.5), style=1))
  put("B2", @core.Cell::new(Bool(true)))
  put("C2", @core.Cell::new(Error(NA)))
  put("A3", @core.Cell::new(Text("abc12")))
  put("B3", @core.Cell::new(Text("ABC")))
  put("C3", @core.Cell::new(Text("x=1")))
  put(
    "E1",
    @core.Cell::new(Number(1.0), formula=@core.Formula::normal("SEQUENCE(2)")),
  )
  put("E2", @core.Cell::new(Number(2.0)))
  put("A5", @core.Cell::new(Text("foo")))
  let _ = wb.add_sheet(s)
  (wb, s.sheet())
}

///|
test "replace_plan: 配列数式の範囲の左上でないセルと、結合の左上でないセルは置き換えずに残す" {
  let wb = @core.Workbook::new()
  let s = @core.SheetDraft::new("S")
  let put = (a1 : String, cell : @core.Cell) => s.set(cref(a1), cell).unwrap()
  let r = (a1 : String) => @core.Range::parse(a1).unwrap()
  // A1:A2 は配列数式（持ち主の A1 は範囲の外から読む）、C1:D1 は結合で D1 に文字が残っている
  put(
    "A1",
    @core.Cell::new(Text("foo"), formula={
      text: "F1:F2",
      kind: Array(r("A1:A2")),
    }),
  )
  put("A2", @core.Cell::new(Text("foo")))
  put("C1", @core.Cell::new(Text("foo")))
  put("D1", @core.Cell::new(Text("foo")))
  s.add_merge(r("C1:D1")).unwrap()
  let _ = wb.add_sheet(s)
  let p = @view.replace_plan(wb, s.sheet(), r("A2:D2"), "foo", "x", _ => false)
  assert_eq(plan_lines(p), ([], ["A2 in_array"]))
  let p = @view.replace_plan(wb, s.sheet(), r("A1:D1"), "foo", "x", _ => false)
  assert_eq(plan_lines(p), (["C1 foo→x×1"], ["A1 formula", "D1 in_merge"]))
}

///|
test "KeepReason: 綴りは set の skipped の why と重ならない（ReplaceReply::of_json が why で分ける）" {
  let set_whys = ["changed", "merged", "array", "invalid"]
  for r in @view.keep_reasons {
    assert_false(set_whys.contains(r.to_name()), msg=r.to_name())
  }
  assert_eq(@view.keep_reasons.iter().map(r => r.to_name()).collect(), [
    "formula", "spilled", "in_array", "in_merge", "not_text",
  ])
}

///|
/// 計画を `番地 before→after×count` と `番地 why` の並びにする。
fn plan_lines(p : @view.ReplacePlan) -> (Array[String], Array[String]) {
  (
    p.edits.map(e => "\{e.at.to_a1()} \{e.before}→\{e.after}×\{e.count}"),
    p.kept.map(k => "\{k.at.to_a1()} \{k.why.to_name()}"),
  )
}

///|
test "replace_plan: 範囲の文字のセルだけを置き換え、ほかの種類の当たりは理由と一緒に残す" {
  let (wb, s) = replace_book()
  let spilled = (at : @core.CellRef) => at == cref("E2")
  let range = @core.Range::parse("A1:E3").unwrap()
  // (探す, 置き換える, edits, kept)
  let cases : Array[(String, String, Array[String], Array[String])] = [
    // 文字のセル。範囲の外の A5 は入らない。式の値（B1 の foo1x）に当たる式は formula
    ("foo", "bar", ["A1 foo1→bar1×1"], ["B1 formula"]),
    // 式の文字に当たる
    ("LEN", "X", [], ["C1 formula"]),
    // 数の表示の文字と数式バーの文字
    ("1,234", "x", [], ["A2 not_text"]),
    ("1234.5", "x", [], ["A2 not_text"]),
    ("TRU", "x", [], ["B2 not_text"]),
    ("N/A", "x", [], ["C2 not_text"]),
    // こぼれた先は spilled、持ち主の E1 は式の文字（SEQUENCE(2)）に当たって formula。並びは行の順
    (
      "2",
      "x",
      ["A3 abc12→abc1x×1"],
      ["E1 formula", "A2 not_text", "E2 spilled"],
    ),
    // 大文字と小文字、全角と半角を区別する
    ("abc", "", ["A3 abc12→12×1"], []),
    ("ABC", "", ["B3 ABC→×1"], []),
    ("Ａ", "x", [], []),
    // 当たらない
    ("zzz", "x", [], []),
  ]
  for c in cases {
    let p = @view.replace_plan(wb, s, range, c.0, c.1, spilled)
    assert_eq(plan_lines(p), (c.2, c.3), msg=c.0)
  }
}

///|
test "replace_plan: 並びは行の順、行の中は列の順" {
  let (wb, s) = replace_book()
  let range = @core.Range::parse("A1:E3").unwrap()
  let p = @view.replace_plan(wb, s, range, "1", "9", _ => false)
  assert_eq(p.edits.map(e => e.at.to_a1()), ["A1", "A3", "C3"])
}

///|
test "Replaced::write: 置き換えた後の文字は数や式に読めても文字のまま、空なら空のセル" {
  let cases : Array[(String, @view.Entry)] = [
    ("12", Value(Text("12"))),
    ("=1", Value(Text("=1"))),
    ("2026-01-01", Value(Text("2026-01-01"))),
    ("TRUE", Value(Text("TRUE"))),
    ("", Value(Empty)),
  ]
  for c in cases {
    let r : @view.Replaced = {
      at: cref("A1"),
      before: "x",
      after: c.0,
      count: 1,
    }
    let w = r.write()
    assert_eq(w.entry, c.1, msg=c.0)
    assert_eq(w.expect, Some(Value(Text("x"))))
    assert_eq(w.style, None)
  }
}

///|
test "parse_replace_body: 受ける形と断る形" {
  let ok : Array[(String, @view.ReplaceBody)] = [
    (
      "{\"sheet\":\"S\",\"range\":\"A1:C3\",\"find\":\"a\",\"replacement\":\"b\",\"dry_run\":true,\"base\":3}",
      {
        sheet: "S",
        range: @core.Range::parse("A1:C3").unwrap(),
        find: "a",
        replacement: "b",
        dry_run: true,
        base: Some(3),
      },
    ),
    (
      "{\"sheet\":\"S\",\"range\":\"B2\",\"find\":\"a\",\"replacement\":\"\"}",
      {
        sheet: "S",
        range: @core.Range::parse("B2").unwrap(),
        find: "a",
        replacement: "",
        dry_run: false,
        base: None,
      },
    ),
  ]
  for c in ok {
    assert_eq(@view.parse_replace_body(@json.parse(c.0)), Ok(c.1), msg=c.0)
    // CLI が組む本文を、サーバーが同じ値に読む
    assert_eq(@view.parse_replace_body(c.1.to_json()), Ok(c.1), msg=c.0)
  }
  let bad : Array[(String, String)] = [
    (
      "{\"sheet\":\"S\",\"range\":\"A1\",\"find\":\"\",\"replacement\":\"b\"}", "探す語が空",
    ),
    (
      "{\"sheet\":\"S\",\"range\":\"A1\",\"find\":\"a\",\"replacement\":\"a\"}",
      "探す語と置き換える語が同じ",
    ),
    (
      "{\"sheet\":\"S\",\"range\":\"x\",\"find\":\"a\",\"replacement\":\"b\"}", "range が読めない: x",
    ),
    (
      "{\"sheet\":\"S\",\"range\":\"A1\",\"find\":1,\"replacement\":\"b\"}", "find に探す語を書く",
    ),
    (
      "{\"sheet\":\"S\",\"range\":\"A1\",\"find\":\"a\"}", "replacement に置き換える語を書く（消すなら \"\"）",
    ),
    (
      "{\"sheet\":\"S\",\"range\":\"A1\",\"find\":\"a\",\"replacement\":\"b\",\"dry_run\":1}",
      "dry_run は真偽",
    ),
    (
      "{\"range\":\"A1\",\"find\":\"a\",\"replacement\":\"b\"}", "sheet にシートの名前を書く",
    ),
  ]
  for c in bad {
    assert_eq(@view.parse_replace_body(@json.parse(c.0)), Err(c.1), msg=c.0)
  }
}

///|
test "ReplaceReply: kept と set の skipped を why で分けて読み戻し、matched は置き換えた、kept、skipped の全部を数える" {
  let set : @view.SetReply = {
    version: 3,
    sheet: "S",
    written: [
      {
        at: cref("A3"),
        before: Value(Text("foo")),
        after: Value(Text("x")),
        style_before: None,
        style_after: None,
        before_kind: None,
      },
    ],
    skipped: [{ at: cref("A2"), now: Value(Text("foo2")), why: Changed, }],
    cells: [(cref("A3"), "x")],
    circular: Json::null(),
    renamed: [],
    hints: [],
  }
  let reply : @view.ReplaceReply = {
    set,
    dry_run: false,
    replaced: [{ at: cref("A3"), before: "foo", after: "x", count: 1, }],
    kept: [{ at: cref("B1"), why: Formula, now: Formula("A1&\"foo\""), }],
  }
  let j = reply.to_json()
  guard j is Object(o) else { fail("オブジェクトでない") }
  assert_eq(o.get("matched"), Some(Json::number(3.0)))
  // skipped には kept、set の skipped の順に並ぶ
  guard o.get("skipped") is Some(Array(skipped)) else {
    fail("skipped が無い")
  }
  assert_eq(
    skipped.map(k => if k is Object(o) { o.get("why") } else { None }),
    [Some(Json::string("formula")), Some(Json::string("changed"))],
  )
  assert_eq(@view.ReplaceReply::of_json(j), Ok(reply))
}
