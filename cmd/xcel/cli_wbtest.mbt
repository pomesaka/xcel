///|
fn run_sample(args : Array[String]) -> Json raise {
  let out = execute(parse_command(args), @testbook.sample())
  @json.parse(out.stdout)
}

///|
/// JSON のオブジェクトの欄。オブジェクトでなければ None。
fn field(j : Json, key : String) -> Json? {
  if j is Object(o) {
    o.get(key)
  } else {
    None
  }
}

///|
/// read の出力から、ref が一致するセル。
fn cell_of(read : Json, a1 : String) -> Json? {
  guard field(read, "cells") is Some(Array(cells)) else { return None }
  for c in cells {
    if field(c, "ref") == Some(Json::string(a1)) {
      return Some(c)
    }
  }
  None
}

///|
test "sheets: 名前、位置、使っている範囲、隠し、固定" {
  assert_eq(run_sample(["sheets", "book.xlsx"]), [
    {
      "name": "タスク",
      "index": 0,
      "used_range": "A1:J8",
      "hidden": false,
      "freeze": { "rows": 1, "cols": 2 },
    },
    { "name": "グラフ", "index": 1, "used_range": null, "hidden": false },
    { "name": "一覧", "index": 2, "used_range": "A1:A3", "hidden": true },
    { "name": "記録", "index": 3, "used_range": "A1", "hidden": true },
  ])
}

///|
test "read: セルの出力の形" {
  let read = run_sample(["read", "book.xlsx"])
  let cases : Array[(String, Json?)] = [
    (
      "A2",
      Some({ "ref": "A2", "value": "設計", "type": "text", "text": "設計" }),
    ),
    (
      "B2",
      Some({
        "ref": "B2",
        "value": 46440,
        "type": "number",
        "text": "2027/02/22",
        "date": "2027-02-22",
      }),
    ),
    (
      "B3",
      Some({
        "ref": "B3",
        "value": 46441.5,
        "type": "number",
        "text": "2027/02/23",
        "date": "2027-02-23T12:00:00",
      }),
    ),
    (
      "C3",
      Some({
        "ref": "C3",
        "value": 46443.5,
        "type": "number",
        "text": "2/25",
        "date": "2027-02-25T12:00:00",
        "formula": "B3+2",
      }),
    ),
    (
      "D2",
      Some({
        "ref": "D2",
        "value": 46442,
        "type": "number",
        "text": "Wed",
        "date": "2027-02-24",
        "formula": "C2",
      }),
    ),
    ("E2", Some({ "ref": "E2", "value": true, "type": "bool", "text": "TRUE" })),
    (
      "G2",
      Some({
        "ref": "G2",
        "value": "#DIV/0!",
        "type": "error",
        "text": "#DIV/0!",
        "formula": "1/0",
      }),
    ),
    (
      "C7",
      Some({
        "ref": "C7",
        "value": 1234567,
        "type": "number",
        "text": "1,234,567",
      }),
    ),
    (
      "D7",
      Some({
        "ref": "D7",
        "value": null,
        "type": "empty",
        "text": "",
        "formula": "C7*2",
      }),
    ),
    (
      "B8",
      Some({
        "ref": "B8",
        "value": 1234568,
        "type": "number",
        "text": "1234568",
        "formula": "D7+1",
      }),
    ),
    ("H2", None),
    ("B6", None),
  ]
  for c in cases {
    assert_eq(cell_of(read, c.0), c.1, msg=c.0)
  }
  // 表示の形式の番号がどこにも無いセルは、text の代わりに text_error
  guard cell_of(read, "E7") is Some(e7) else { fail("no E7") }
  assert_true(field(e7, "text") is None)
  assert_true(field(e7, "text_error") is Some(String(_)))
  assert_eq(field(read, "merged"), Some(["A6:C6"]))
}

///|
test "read: --sheet、--range、merged" {
  let second = run_sample(["read", "book.xlsx", "--sheet", "一覧"])
  assert_eq(field(second, "sheet"), Some(Json::string("一覧")))
  let ranged = run_sample(["read", "book.xlsx", "--range=B2:C3"])
  guard field(ranged, "cells") is Some(Array(cells)) else { fail("no cells") }
  assert_eq(cells.map(c => field(c, "ref")), [
    Some("B2"),
    Some("C2"),
    Some("B3"),
    Some("C3"),
  ])
  // 一部だけ掛かる結合は、切り取らずに全体を返す
  assert_eq(
    field(run_sample(["read", "book.xlsx", "--range", "C6:D9"]), "merged"),
    Some(["A6:C6"]),
  )
  assert_eq(
    field(run_sample(["read", "book.xlsx", "--range", "D6:D9"]), "merged"),
    Some([]),
  )
}

///|
test "1904 年基準のブックの date は、1900 年基準と同じ日付" {
  let parts = @testbook.with_part(
    @testbook.with_part(
      @testbook.minimal_parts(
        styles="<cellXfs><xf numFmtId=\"0\"/><xf numFmtId=\"14\"/></cellXfs>",
      ),
      "xl/workbook.xml",
      Some(
        @testbook.workbook_xml(
          "<workbookPr date1904=\"1\"/><sheets><sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/></sheets>",
        ),
      ),
    ),
    "xl/worksheets/sheet1.xml",
    Some(
      @testbook.sheet_xml(
        "<row r=\"1\"><c r=\"A1\" s=\"1\"><v>\{46440 - 1462}</v></c></row>",
      ),
    ),
  )
  let out = execute(parse_command(["read", "b.xlsx"]), @testbook.build(parts))
  assert_eq(
    cell_of(@json.parse(out.stdout), "A1").bind(c => field(c, "date")),
    Some(Json::string("2027-02-22")),
  )
}

///|
test "引数の誤りと読めないブックは UsageError か XlsxError" {
  let bad_args = [
    [],
    ["bogus"],
    ["sheets", "a", "b"],
    ["read"],
    ["read", "b", "--bogus", "1"],
    ["read", "b", "--sheet"],
    ["read", "b", "--sheet", "A", "--sheet", "A"],
    ["resave", "in"],
    ["sheets", "b", "--sheet", "x"],
  ]
  for args in bad_args {
    let _ = parse_command(args) catch {
      UsageError(_) as e => {
        assert_true(error_json(e).has_prefix("{\"error\":"))
        continue
      }
    }
    fail("accepted \{args.join(" ")}")
  }
  let exec_errors : Array[(Array[String], Bytes)] = [
    (["read", "b", "--sheet", "Missing"], @testbook.sample()),
    (["read", "b", "--range", "A1:"], @testbook.sample()),
    (["read", "b"], b"not a zip"),
  ]
  for c in exec_errors {
    let err : Error? = try {
      execute(parse_command(c.0), c.1) |> ignore
      None
    } catch {
      e => Some(e)
    }
    guard err is Some(e) else { fail("accepted \{c.0.join(" ")}") }
    assert_true(field(@json.parse(error_json(e)), "error") is Some(String(_)))
  }
}

///|
test "resave: Book を通して書くバイト列が元と同じ" {
  let sample = @testbook.sample()
  let out = execute(parse_command(["resave", "in.xlsx", "out.xlsx"]), sample)
  assert_eq(out.file, Some(("out.xlsx", sample)))
  assert_eq(field(@json.parse(out.stdout), "same"), Some(Json::boolean(true)))
}

///|
test "read: 共有の式をずらせなかったセルは、formula の代わりに shared_from" {
  let parts = @testbook.with_part(
    @testbook.minimal_parts(),
    "xl/worksheets/sheet1.xml",
    Some(
      @testbook.sheet_xml(
        "<row r=\"1\"><c r=\"A1\"><f t=\"shared\" ref=\"A1:A2\" si=\"0\">1+(</f><v>0</v></c></row>" +
        "<row r=\"2\"><c r=\"A2\"><f t=\"shared\" si=\"0\"/><v>0</v></c></row>",
      ),
    ),
  )
  let out = @json.parse(
    execute(parse_command(["read", "b.xlsx"]), @testbook.build(parts)).stdout,
  )
  guard cell_of(out, "A2") is Some(a2) else { fail("no A2") }
  assert_eq(field(a2, "formula"), None)
  assert_eq(field(a2, "shared_from"), Some(Json::string("A1")))
  assert_eq(
    cell_of(out, "A1").bind(c => field(c, "formula")),
    Some(Json::string("1+(")),
  )
}
