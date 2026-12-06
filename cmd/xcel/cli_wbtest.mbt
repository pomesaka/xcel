///|
fn run_sample(args : Array[String]) -> Json raise {
  let out = execute(parse_command(args), _ => @testbook.sample())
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
test "sheets: 名前、位置、使っている範囲、種類、見え方、固定" {
  assert_eq(run_sample(["sheets", "book.xlsx"]), [
    {
      "name": "タスク",
      "index": 0,
      "used_range": "A1:J8",
      "kind": "worksheet",
      "visibility": "visible",
      "freeze": { "rows": 1, "cols": 2 },
    },
    {
      "name": "グラフ",
      "index": 1,
      "used_range": null,
      "kind": "chart",
      "visibility": "visible",
    },
    {
      "name": "一覧",
      "index": 2,
      "used_range": "A1:A3",
      "kind": "worksheet",
      "visibility": "hidden",
    },
    {
      "name": "記録",
      "index": 3,
      "used_range": "A1",
      "kind": "worksheet",
      "visibility": "very_hidden",
    },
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
      // 計算の結果の無い式は、計算した値で埋めて computed を付ける
      Some({
        "ref": "D7",
        "value": 2469134,
        "type": "number",
        "text": "2469134",
        "formula": "C7*2",
        "computed": true,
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
  // 表示の形式の番号がどこにも無いセルは、General の text と、理由の text_error
  guard cell_of(read, "E7") is Some(e7) else { fail("no E7") }
  assert_eq(field(e7, "text"), Some(Json::string("1")))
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
  let out = execute(parse_command(["read", "b.xlsx"]), _ => {
    @testbook.build(parts)
  })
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
    ["find"],
    ["find", "b"],
    ["find", "b", ""],
    ["find", "b", "x", "y"],
    ["find", "b", "x", "--sheet"],
    ["find", "b", "x", "--case=1"],
    ["find", "b", "x", "--case", "--case"],
    ["table", "b", "--x"],
    ["table", "b", "--x", "1"],
    ["table", "b", "--x=1"],
    ["table", "b", "--sheet", "S", "--sheet=S"],
    ["table", "b", "--header-rows"],
    ["table", "b", "--header-rows", "3:2"],
    ["table", "b", "--header-rows", "0"],
    ["table", "b", "--header-rows", "0:2"],
    ["table", "b", "--header-rows", "-1"],
    ["table", "b", "--header-rows", "a"],
    ["table", "b", "--header-rows", "2:"],
    ["table", "b", "--with-empty-formulas"],
    ["read", "b", "--with-empty-formulas=1"],
    ["read", "b", "--with-empty-formulas", "--with-empty-formulas"],
    ["read", "b", "--sheet", "--range", "A1"],
    ["diff", "a"],
    ["diff", "a", "b", "c"],
    ["diff", "a", "b", "--sheet", "S"],
    ["diff", "a", "b", "--header-rows", "1"],
    ["dump", "a", "b"],
    ["check"],
    ["check", "a", "b"],
    ["check", "b", "--sheet", "S"],
    ["cf", "b", "--today", "2027/02/22"],
    ["cf", "b", "--today", "2027-02-30"],
    ["cf", "b", "--header-row", "0"],
    ["validations", "b", "--range", "A1"],
    ["read", "b", "--sheet"],
    ["read", "b", "--sheet", "A", "--sheet", "A"],
    ["resave", "in"],
    ["sheets", "b", "--sheet", "x"],
    ["table", "b", "--header-rows", "+3"],
    ["table", "b", "--header-rows", "0x3"],
    ["table", "b", "--header-rows", "1_0"],
    ["cf", "b", "--rule", "0"],
    ["cf", "b", "--rule", "a"],
    ["cf", "b", "--rules", "--rule", "1"],
    ["cf", "b", "--rules", "--range", "A1"],
    ["cf", "b", "--rules=1"],
    ["cf", "b", "--today", "2027-+2-22"],
    ["read", "b", "--key", "ID"],
    ["table", "b", "--as"],
    ["table", "b", "--as", "csv"],
    ["table", "b", "--as", ""],
    ["table", "b", "--as", "xwb", "--as", "xwb"],
    ["read", "b", "--as", "xwb"],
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
    (["table", "b", "--sheet", "Missing"], @testbook.sample()),
    (["validations", "b", "--sheet", "Missing"], @testbook.sample()),
    (
      ["diff", "a", "b", "--sheet", "タスク", "--key", "無い見出し"],
      @testbook.sample(),
    ),
    (["read", "b", "--range", "A1:"], @testbook.sample()),
    (
      ["table", "b", "--sheet", "タスク", "--key", "無い見出し"],
      @testbook.sample(),
    ),
    (["read", "b"], b"not a zip"),
  ]
  for c in exec_errors {
    let err : Error? = try {
      execute(parse_command(c.0), _ => c.1) |> ignore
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
  let out = execute(parse_command(["resave", "in.xlsx", "out.xlsx"]), _ =>
    sample)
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
    execute(parse_command(["read", "b.xlsx"]), _ => @testbook.build(parts)).stdout,
  )
  guard cell_of(out, "A2") is Some(a2) else { fail("no A2") }
  assert_eq(field(a2, "formula"), None)
  assert_eq(field(a2, "shared_from"), Some(Json::string("A1")))
  assert_eq(
    cell_of(out, "A1").bind(c => field(c, "formula")),
    Some(Json::string("1+(")),
  )
}

///|
test "知らないフラグは値の有無に依らず unknown flag" {
  for
    args in [
      ["table", "b", "--x"],
      ["table", "b", "--x", "1"],
      ["table", "b", "--x=1"],
    ] {
    let msg = try parse_command(args) catch {
      e => error_json(e)
    } noraise {
      _ => "accepted"
    }
    assert_eq(msg, "{\"error\":\"unknown flag --x\"}")
  }
  // 受け付ける指定
  assert_eq(
    parse_command(["table", "b", "--header-rows=1:3"]),
    Query(
      path="b",
      query=Table(
        sheet=None,
        header=Some({ first: 0, last: 2, }),
        range=None,
        key=None,
        xwb=false,
      ),
      today=None,
    ),
  )
  assert_eq(
    parse_command(["table", "b", "--header-rows", "2:2"]),
    Query(
      path="b",
      query=Table(
        sheet=None,
        header=Some({ first: 1, last: 1, }),
        range=None,
        key=None,
        xwb=false,
      ),
      today=None,
    ),
  )
  assert_eq(
    parse_command(["cf", "b", "--today", "2027-02-22"]),
    Query(
      path="b",
      query=Cf(sheet=None, range=None, header_row=None, rule=None),
      today=Some(46440),
    ),
  )
}

///|
test "マクロとダイアログのシートは、種類を返し空のシートとして読む" {
  let parts = @testbook.minimal_parts()
  let parts = @testbook.with_part(
    parts,
    "xl/workbook.xml",
    Some(
      @testbook.workbook_xml(
        "<sheets><sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/><sheet name=\"M\" sheetId=\"2\" r:id=\"rId8\"/><sheet name=\"D\" sheetId=\"3\" r:id=\"rId9\"/></sheets>",
      ),
    ),
  )
  let rels = parts.search_by(p => p.0 == "xl/_rels/workbook.xml.rels").unwrap()
  let ns = "http://schemas.microsoft.com/office/2006/relationships"
  let std = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
  let body = parts[rels].1.replace(
    old="</Relationships>",
    new="<Relationship Id=\"rId8\" Type=\"\{ns}/xlMacrosheet\" Target=\"macrosheets/sheet1.xml\"/>" +
      "<Relationship Id=\"rId9\" Type=\"\{std}/dialogsheet\" Target=\"dialogsheets/sheet1.xml\"/></Relationships>",
  )
  let parts = @testbook.with_part(
    parts,
    "xl/_rels/workbook.xml.rels",
    Some(body),
  )
  let macro_sheet = @testbook.sheet_xml(
    "<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>",
  )
  let parts = @testbook.with_part(
    parts,
    "xl/macrosheets/sheet1.xml",
    Some(macro_sheet),
  )
  let parts = @testbook.with_part(
    parts,
    "xl/dialogsheets/sheet1.xml",
    Some(macro_sheet),
  )
  let book = @testbook.build(parts)
  let sheets = @json.parse(
    execute(parse_command(["sheets", "b"]), _ => book).stdout,
  )
  guard sheets is Array(list) else { fail("not an array") }
  assert_eq(list.map(s => (field(s, "kind"), field(s, "used_range"))), [
    (Some("worksheet"), Some(Json::null())),
    (Some("macro"), Some(Json::null())),
    (Some("dialog"), Some(Json::null())),
  ])
  let read = @json.parse(
    execute(parse_command(["read", "b", "--sheet", "M"]), _ => book).stdout,
  )
  assert_eq(field(read, "cells"), Some([]))
}

///|
test "table --as xwb: xwb の表の要素だけを、表示の文字で出す" {
  for args in [["--as", "xwb"], ["--as=xwb"]] {
    let t = run_sample(
      ["table", "book.xlsx", "--sheet", "タスク", "--range", "A1:G4"] + args,
    )
    guard t is Object(o) else { fail("not an object") }
    assert_eq(o.keys().collect(), ["type", "head", "rows"])
    assert_eq(field(t, "type"), Some("table"))
    let plain = run_sample([
      "table", "book.xlsx", "--sheet", "タスク", "--range", "A1:G4",
    ])
    guard (
        field(t, "head"),
        field(plain, "columns"),
        field(t, "rows"),
        field(plain, "rows"),
      )
      is (
        Some(Array(head)),
        Some(Array(cols)),
        Some(Array(rows)),
        Some(Array(prows)),
      ) else {
      fail("no head or rows")
    }
    assert_eq(head, cols.map(c => field(c, "header").unwrap()))
    assert_eq(rows.length(), prows.length())
    // 行はどれも欄と同じ数の文字
    for r in rows {
      guard r is Array(cells) else { fail("row is not an array") }
      assert_eq(cells.length(), head.length())
      assert_true(cells.iter().all(c => c is String(_)))
    }
  }
}

///|
test "table: 見出し付きの行の形" {
  let t = run_sample([
    "table", "book.xlsx", "--sheet", "タスク", "--range", "A1:G4",
  ])
  assert_eq(field(t, "header_rows"), Some([1, 1]))
  guard field(t, "rows") is Some(Array(rows)) else { fail("no rows") }
  assert_eq(rows[0], {
    "row": 2,
    "cells": {
      "タスク": "設計",
      "開始": "2027-02-22",
      "終了": "2027-02-24",
      "曜日": "2027-02-24",
      "完了": true,
      "状態": "完了",
      "エラー": "#DIV/0!",
    },
  })
}

///|
/// 2 段の見出しと、階層を表す 3 列の欄を持つシート。
fn tree_book(rows : String) -> Bytes {
  let strings = "<si><t>ID</t></si><si><t>タスク</t></si><si><t>予定</t></si><si><t>開始</t></si><si><t>終了</t></si>"
  let parts = @testbook.with_part(
    @testbook.minimal_parts(shared_strings=strings),
    "xl/worksheets/sheet1.xml",
    Some(
      @testbook.sheet_xml(
        "<row r=\"1\"><c r=\"A1\" t=\"s\"><v>0</v></c><c r=\"B1\" t=\"s\"><v>1</v></c><c r=\"E1\" t=\"s\"><v>2</v></c></row>" +
        "<row r=\"2\"><c r=\"E2\" t=\"s\"><v>3</v></c><c r=\"F2\" t=\"s\"><v>4</v></c></row>" +
        rows,
        after="<mergeCells count=\"3\"><mergeCell ref=\"A1:A2\"/><mergeCell ref=\"B1:D2\"/><mergeCell ref=\"E1:F1\"/></mergeCells>",
      ),
    ),
  )
  @testbook.build(parts)
}

///|
test "table: 2 段の見出しと階層の欄" {
  let book = tree_book(
    "<row r=\"3\"><c r=\"A3\" t=\"inlineStr\"><is><t>T1</t></is></c><c r=\"C3\" t=\"inlineStr\"><is><t>画面</t></is></c><c r=\"E3\"><v>1</v></c></row>",
  )
  let t = @json.parse(
    execute(parse_command(["table", "b", "--header-rows", "1:2"]), _ => book).stdout,
  )
  assert_eq(
    field(t, "columns"),
    Some([
      { "header": "ID", "col": "A" },
      { "header": "タスク", "col": "B", "to_col": "D" },
      { "header": "予定/開始", "col": "E" },
      { "header": "予定/終了", "col": "F" },
    ]),
  )
  assert_eq(
    field(t, "rows"),
    Some([
      {
        "row": 3,
        "cells": { "ID": "T1", "タスク": "画面", "予定/開始": 1 },
        "levels": { "タスク": 1 },
      },
    ]),
  )
}

///|
test "diff: キーで比べる、位置で比べる" {
  let a = tree_book(
    "<row r=\"3\"><c r=\"A3\" t=\"inlineStr\"><is><t>T1</t></is></c><c r=\"C3\" t=\"inlineStr\"><is><t>画面</t></is></c><c r=\"E3\"><v>1</v></c></row>",
  )
  let b = tree_book(
    "<row r=\"3\"><c r=\"A3\" t=\"inlineStr\"><is><t>T1</t></is></c><c r=\"D3\" t=\"inlineStr\"><is><t>画面</t></is></c><c r=\"E3\"><v>2</v></c></row>",
  )
  let read : (String) -> Bytes raise = p => if p == "a" { a } else { b }
  let keyed = @json.parse(
    execute(
      parse_command(["diff", "a", "b", "--key", "ID", "--header-rows", "1:2"]),
      read,
    ).stdout,
  )
  assert_eq(
    field(keyed, "changed"),
    Some([
      {
        "key": "T1",
        "before_row": 3,
        "after_row": 3,
        "columns": [
          {
            "header": "タスク",
            "before": { "value": "画面", "text": "画面" },
            "after": { "value": "画面", "text": "画面" },
            "before_level": 1,
            "after_level": 2,
          },
          {
            "header": "予定/開始",
            "before": { "value": 1, "text": "1" },
            "after": { "value": 2, "text": "2" },
          },
        ],
      },
    ]),
  )
  let pos = @json.parse(execute(parse_command(["diff", "a", "b"]), read).stdout)
  guard field(pos, "cells") is Some(Array(cells)) else { fail("no cells") }
  assert_eq(cells.map(c => field(c, "ref")), [
    Some("C3"),
    Some("D3"),
    Some("E3"),
  ])
  // 同じブックどうしは空
  let same : (String) -> Bytes raise = _ => @testbook.sample()
  let k = @json.parse(
    execute(
      parse_command([
        "diff", "a", "b", "--sheet", "タスク", "--key", "タスク",
      ]),
      same,
    ).stdout,
  )
  for
    name in ["added", "removed", "changed", "added_columns", "removed_columns"] {
    assert_eq(field(k, name), Some([]), msg=name)
  }
  assert_eq(
    @json.parse(execute(parse_command(["diff", "a", "b"]), same).stdout),
    { "added_sheets": [], "removed_sheets": [], "cells": [] },
  )
}

///|
test "dump: ブックの全セル" {
  let out = execute(parse_command(["dump", "b"]), _ => @testbook.sample()).stdout
  let lines = out.split("\n").map(l => l.to_owned()).to_array()
  assert_eq(lines[0], "タスク!A1\tタスク")
  assert_true(lines.contains("タスク!C2\t2/24\t=B2+2"))
  assert_true(lines.contains("タスク!A7\t直接\\t書いた"))
}

///|
/// A1 に式を持つ 1 枚のブック。
fn formula_book(cells : String) -> Bytes {
  @testbook.build(
    @testbook.with_part(
      @testbook.minimal_parts(),
      "xl/worksheets/sheet1.xml",
      Some(@testbook.sheet_xml(cells)),
    ),
  )
}

///|
test "式の接頭辞: 見せるときだけ外す" {
  let a = formula_book(
    "<row r=\"1\"><c r=\"A1\"><f>_xlfn.DAYS(2,1)</f><v>1</v></c></row>",
  )
  let b = formula_book(
    "<row r=\"1\"><c r=\"A1\"><f>_xlfn.DAYS(3,1)</f><v>2</v></c></row>",
  )
  let read = @json.parse(execute(parse_command(["read", "a"]), _ => a).stdout)
  assert_eq(
    cell_of(read, "A1").bind(c => field(c, "formula")),
    Some(Json::string("DAYS(2,1)")),
  )
  assert_eq(
    execute(parse_command(["dump", "a"]), _ => a).stdout,
    "S!A1\t1\t=DAYS(2,1)\n",
  )
  let d = @json.parse(
    execute(parse_command(["diff", "a", "b"]), p => if p == "a" { a } else { b }).stdout,
  )
  guard field(d, "cells") is Some(Array([c])) else { fail("no cell") }
  assert_eq(
    field(c, "before").bind(x => field(x, "formula")),
    Some(Json::string("DAYS(2,1)")),
  )
  let r = execute(parse_command(["resave", "a", "o"]), _ => a)
  assert_eq(r.file, Some(("o", a)))
}

///|
test "read: 式の結果が空の文字列のセルは --with-empty-formulas で出す" {
  let book = formula_book(
    "<row r=\"1\"><c r=\"A1\" t=\"str\"><f>\"\"</f><v></v></c><c r=\"B1\" t=\"str\"><f>\"x\"</f><v>x</v></c></row>",
  )
  let refs = (args : Array[String]) => {
    let j = @json.parse(execute(parse_command(args), _ => book).stdout)
    guard field(j, "cells") is Some(Array(cells)) else { return [] }
    cells.map(c => field(c, "ref"))
  }
  assert_eq(refs(["read", "b"]), [Some("B1")])
  assert_eq(refs(["read", "b", "--with-empty-formulas"]), [
    Some("A1"),
    Some("B1"),
  ])
}

///|
test "cf: ガントの棒" {
  let cf = (args : Array[String]) => {
    @json.parse(
      execute(parse_command(args), _ => @testbook.sample(), now=0.0).stdout,
    )
  }
  let bars = (j : Json) => {
    match field(j, "bars") {
      Some(Array(bs)) =>
        bs.map(b => {
          (
            field(b, "from"),
            field(b, "to"),
            field(b, "from_header"),
            field(b, "fill"),
          )
        })
      _ => []
    }
  }
  let out = cf([
    "cf", "b", "--sheet", "タスク", "--range", "H2:J4", "--today", "2027-02-22",
  ])
  assert_eq(bars(out), [
    (
      Some("H2"),
      Some("J2"),
      Some(Json::string("2027-02-22")),
      Some(Json::string("#4472C4")),
    ),
    (
      Some("J3"),
      Some("J3"),
      Some(Json::string("2027-02-24")),
      Some(Json::string("#4472C4")),
    ),
    (
      Some("J4"),
      Some("J4"),
      Some(Json::string("2027-02-24")),
      Some(Json::string("#4472C4")),
    ),
  ])
  // 省くと、範囲の列でシートの上から最初に値のある行（1 行目の日付）
  assert_eq(field(out, "header_row"), Some(Json::number(1)))
  // 見出しの行を指すと、その行の値。棒の行（書式だけ）を指せば見出しは無い
  let out2 = cf([
    "cf", "b", "--sheet", "タスク", "--range", "H2:J4", "--header-row", "2",
  ])
  assert_eq(bars(out2)[0].2, Some(Json::null()))
  assert_eq(field(out2, "header_row"), Some(Json::number(2)))
}

///|
test "cf: テーマの色の塗りを theme1.xml の色で出す" {
  let parts = @testbook.sample_parts()
  let i = parts.search_by(p => p.0 == "xl/styles.xml").unwrap()
  let styles = parts[i].1.replace(
    old="<bgColor rgb=\"FF4472C4\"/>",
    new="<bgColor theme=\"4\"/>",
  )
  let parts = @testbook.with_part(parts, "xl/styles.xml", Some(styles))
  let j = parts.search_by(p => p.0 == "xl/_rels/workbook.xml.rels").unwrap()
  let rels = parts[j].1.replace(
    old="</Relationships>",
    new="<Relationship Id=\"rId9\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme\" Target=\"theme/theme1.xml\"/></Relationships>",
  )
  let parts = @testbook.with_part(
    parts,
    "xl/_rels/workbook.xml.rels",
    Some(rels),
  )
  let slot = (name : String, rgb : String) => {
    "<a:\{name}><a:srgbClr val=\"\{rgb}\"/></a:\{name}>"
  }
  let scheme = "<a:dk1><a:sysClr val=\"windowText\" lastClr=\"000000\"/></a:dk1>" +
    slot("lt1", "FFFFFF") +
    slot("dk2", "44546A") +
    slot("lt2", "E7E6E6") +
    slot("accent1", "112233") +
    ["accent2", "accent3", "accent4", "accent5", "accent6", "hlink", "folHlink"]
    .map(n => slot(n, "000000"))
    .join("")
  let theme = "<?xml version=\"1.0\"?><a:theme xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\"><a:themeElements><a:clrScheme name=\"t\">\{scheme}</a:clrScheme></a:themeElements></a:theme>"
  let parts = @testbook.with_part(parts, "xl/theme/theme1.xml", Some(theme))
  let book = @testbook.build(parts)
  let out = @json.parse(
    execute(
      parse_command(["cf", "b", "--range", "H2:J2", "--today", "2027-02-22"]),
      _ => book,
    ).stdout,
  )
  guard field(out, "bars") is Some(Array([bar])) else { fail("no bar") }
  assert_eq(field(bar, "fill"), Some(Json::string("#112233")))
}

///|
test "validations: 範囲、種類、選択肢" {
  let out = @json.parse(
    execute(parse_command(["validations", "b", "--today", "2027-02-22"]), _ => {
      @testbook.sample()
    }).stdout,
  )
  assert_eq(out, {
    "sheet": "タスク",
    "rules": [
      {
        "index": 0,
        "ranges": ["F2:F4"],
        "type": "list",
        "source": "一覧!$A$1:$A$3",
        "choices": ["未着手", "着手", "完了"],
        "allow_blank": true,
        "show_dropdown": true,
        "error_style": "stop",
        "show_prompt": true,
        "show_error": true,
        "prompt": { "title": "状態", "text": "一覧から選ぶ" },
      },
      {
        "index": 1,
        "ranges": ["B2:B4"],
        "type": "custom",
        "formula": "NOT(ISERROR(DATEVALUE(TEXT(B2,\"yyyy/mm/dd\"))))",
        "allow_blank": false,
        "show_dropdown": false,
        "error_style": "warning",
        "show_prompt": false,
        "show_error": false,
        "error": { "title": "日付", "text": "日付を入れる" },
      },
    ],
    "source": "file",
  })
}

///|
test "--help: コマンドの一覧と、コマンドごとの使い方" {
  let cases : Array[(Array[String], Command)] = [
    (["--help"], Help(None)),
    (["-h"], Help(None)),
    (["help"], Help(None)),
    (["help", "cf"], Help(Some("cf"))),
    (["cf", "--help"], Help(Some("cf"))),
    (["cf", "b", "--rule", "3", "--help"], Help(Some("cf"))),
    (["--help", "cf"], Help(Some("cf"))),
  ]
  for c in cases {
    assert_eq(parse_command(c.0), c.1, msg=c.0.join(" "))
  }
  let all = execute(Help(None), _ => b"").stdout
  for c in commands {
    assert_true(all.contains(c.1), msg=c.0)
  }
  let one = execute(Help(Some("cf")), _ => b"").stdout
  assert_true(one.has_prefix("xcel cf <book>"))
  assert_true(!one.contains("xcel read"))
  // 引数の誤りの文は、そのコマンドの使い方
  let msg = try parse_command(["cf"]) catch {
    e => error_json(e)
  } noraise {
    _ => "accepted"
  }
  assert_true(msg.contains("xcel cf <book>"))
  // 知らないコマンドは、--help を付けても誤り
  for args in [["foo", "--help"], ["help", "foo"]] {
    let r = try parse_command(args) catch {
      UsageError(_) => "error"
    } noraise {
      _ => "accepted"
    }
    assert_eq(r, "error", msg=args.join(" "))
  }
}

///|
test "cf: 棒に規則の priority を付け、--rule で絞る" {
  let cf = (args : Array[String]) => {
    @json.parse(
      execute(parse_command(args), _ => @testbook.sample(), now=0.0).stdout,
    )
  }
  let base = [
    "cf", "b", "--sheet", "タスク", "--range", "H2:J4", "--today", "2027-02-22",
  ]
  let out = cf(base)
  guard field(out, "bars") is Some(Array(bars)) else { fail("no bars") }
  let rules = bars.map(b => field(b, "rule"))
  assert_true(rules.iter().all(r => r is Some(Number(_, ..))))
  guard rules[0] is Some(Number(p, ..)) else { fail("no rule") }
  // 行 3 と行 4 は同じ並びだが、行 2 が違うので、規則は帯にならない
  assert_eq(field(out, "bands"), Some([]))
  assert_eq(field(out, "warnings"), Some([]))
  let p = p.to_int().to_string()
  guard field(cf(base + ["--rule", p]), "bars") is Some(Array(same)) else {
    fail("no bars")
  }
  assert_eq(same.length(), bars.length())
  assert_eq(field(cf(base + ["--rule", "99"]), "bars"), Some([]))
}

///|
test "cf: テーマが読めなくても開き、warnings に出す" {
  let parts = @testbook.sample_parts()
  let j = parts.search_by(p => p.0 == "xl/_rels/workbook.xml.rels").unwrap()
  let rels = parts[j].1.replace(
    old="</Relationships>",
    new="<Relationship Id=\"rId9\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme\" Target=\"theme/theme1.xml\"/></Relationships>",
  )
  let parts = @testbook.with_part(
    parts,
    "xl/_rels/workbook.xml.rels",
    Some(rels),
  )
  // clrScheme の枠が足りないテーマ
  let theme = "<?xml version=\"1.0\"?><a:theme xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\"><a:themeElements><a:clrScheme name=\"t\"></a:clrScheme></a:themeElements></a:theme>"
  let parts = @testbook.with_part(parts, "xl/theme/theme1.xml", Some(theme))
  let book = @testbook.build(parts)
  let out = @json.parse(
    execute(
      parse_command(["cf", "b", "--range", "H2:J2", "--today", "2027-02-22"]),
      _ => book,
    ).stdout,
  )
  guard field(out, "warnings") is Some(Array([String(w)])) else {
    fail("no warning")
  }
  assert_true(w.has_prefix("theme colors are not read"))
  // RGB の塗りは出る
  guard field(out, "bars") is Some(Array([_])) else { fail("no bar") }
}

///|
test "table: --key の見出しを key に返し、キーが続くうちは表を終えない" {
  // 表の終わりと子の名前での解決は view の表のテストで確かめる。ここは出力の欄
  let t = run_sample([
    "table", "book.xlsx", "--sheet", "タスク", "--range", "A1:G4", "--key", "タスク",
  ])
  guard field(t, "rows") is Some(Array(rows)) else { fail("no rows") }
  assert_eq(rows.length(), 3)
  assert_eq(field(t, "key"), Some(Json::string("タスク")))
  assert_eq(field(t, "end_row"), Some(Json::null()))
  let no_key = run_sample(["table", "book.xlsx", "--sheet", "タスク"])
  assert_eq(field(no_key, "key"), Some(Json::null()))
}

///|
test "parse_remote と parse_channel_command: コメントとチャネルのコマンドの引数" {
  let show = (args : Array[String]) => {
    let ch = parse_channel_command(args)
    match ch {
      Some(Channels) => return "Channels"
      Some(Run(root~)) => return "Run(root=\{@debug.to_string(root)})"
      None => ()
    }
    match parse_remote(args) {
      Some(cmd) => {
        let (meth, path, body) = remote_request(cmd.op, {
          sheets: ["S"],
          date_system: Date1900,
          today: None,
        }).unwrap()
        let m = match meth {
          GET => "GET"
          POST => "POST"
        }
        "\{cmd.path} \{m} \{path} \{body.map(b => b.stringify()).unwrap_or("-")}"
      }
      None => "local"
    }
  }
  let cases : Array[(Array[String], String)] = [
    (["comments", "b.xlsx"], "b.xlsx GET /api/comments -"),
    (
      ["reply", "b.xlsx", "c1", "見ました"],
      "b.xlsx POST /api/comment/reply {\"id\":\"c1\",\"text\":\"見ました\"}",
    ),
    (
      ["resolve", "b.xlsx", "c1"],
      "b.xlsx POST /api/comment/resolve {\"id\":\"c1\",\"reopen\":false}",
    ),
    (
      ["resolve", "b.xlsx", "c1", "--reopen"],
      "b.xlsx POST /api/comment/resolve {\"id\":\"c1\",\"reopen\":true}",
    ),
    (["channels"], "Channels"),
    (["channel"], "Run(root=None)"),
    (["channel", "--root", "/w"], "Run(root=Some(\"/w\"))"),
    (["channel", "--help"], "local"),
    (["comments"], "usage: xcel comments <book>"),
    (["comments", "a", "b"], "usage: xcel comments <book>"),
    (
      ["reply", "b.xlsx", "c1"],
      "usage: xcel reply <book> <コメントの id> <本文>",
    ),
    (["reply", "b.xlsx", "c1", "  "], "返事の本文が空"),
    (["resolve", "b.xlsx", "c1", "--reopen=1"], "--reopen takes no value"),
    (["resolve", "b.xlsx", "c1", "--x"], "unknown flag --x"),
    (["channels", "x"], "usage: xcel channels"),
    (["channel", "--root"], "--root needs a value"),
  ]
  for c in cases {
    let got = show(c.0) catch { UsageError(m) => m }
    assert_eq((c.0, got), (c.0, c.1))
  }
}

///|
/// rpc_route の結果を比べやすい文字にする。道具の呼び出しは、CLI と同じくサーバーに送る要求にする。
fn show_rpc(line : String) -> String {
  match rpc_route(line) {
    Answer(j) => j.stringify()
    CallTool(id~, call~) => {
      let (_, path, body) = remote_request(call.op, {
        sheets: ["S"],
        date_system: Date1900,
        today: None,
      }).unwrap()
      "call \{id.stringify()} \{call.path} \{path} \{body.map(b => b.stringify()).unwrap_or("-")}"
    }
    ToolError(id~, message~) => tool_result(id, message, true).stringify()
    Initialized => "initialized"
    Ignore => "ignore"
  }
}

///|
test "rpc_route: initialize、ping、道具の一覧と呼び出し、知らせ" {
  let req = (id : String, rpc_method : String, params : String) => {
    "{\"jsonrpc\":\"2.0\",\"id\":\{id},\"method\":\"\{rpc_method}\",\"params\":\{params}}"
  }
  let call = (args : String) => {
    req("3", "tools/call", "{\"name\":\"reply\",\"arguments\":\{args}}")
  }
  let tool_error = (id : String, message : String) => {
    "{\"jsonrpc\":\"2.0\",\"id\":\{id},\"result\":{\"content\":[{\"type\":\"text\",\"text\":\"\{message}\"}],\"isError\":true}}"
  }
  let error = (id : String, code : Int32, message : String) => {
    "{\"jsonrpc\":\"2.0\",\"id\":\{id},\"error\":{\"code\":\{code},\"message\":\"\{message}\"}}"
  }
  let cases : Array[(String, String, String)] = [
    (
      "ping には空",
      req("\"a\"", "ping", "{}"),
      "{\"jsonrpc\":\"2.0\",\"id\":\"a\",\"result\":{}}",
    ),
    (
      "reply は CLI の xcel reply と同じ要求",
      call(
        "{\"book\":\"/w/b.xlsx\",\"comment\":\"c1\",\"text\":\"見ました\"}",
      ),
      "call 3 /w/b.xlsx /api/comment/reply {\"id\":\"c1\",\"text\":\"見ました\"}",
    ),
    (
      "resolve は reopen を渡す",
      req(
        "4", "tools/call", "{\"name\":\"resolve\",\"arguments\":{\"book\":\"/w/b.xlsx\",\"comment\":\"c1\",\"reopen\":true}}",
      ),
      "call 4 /w/b.xlsx /api/comment/resolve {\"id\":\"c1\",\"reopen\":true}",
    ),
    (
      "resolve の reopen を省けば解決にする",
      req(
        "5", "tools/call", "{\"name\":\"resolve\",\"arguments\":{\"book\":\"/w/b.xlsx\",\"comment\":\"c1\"}}",
      ),
      "call 5 /w/b.xlsx /api/comment/resolve {\"id\":\"c1\",\"reopen\":false}",
    ),
    (
      "reply の本文が空なら、CLI と同じ文で道具の失敗にする",
      call("{\"book\":\"/w/b.xlsx\",\"comment\":\"c1\",\"text\":\" \"}"),
      tool_error("3", "返事の本文が空"),
    ),
    (
      "book が無ければ道具の失敗にする",
      call("{\"comment\":\"c1\",\"text\":\"x\"}"),
      tool_error("3", "reply: book と comment に文字を渡す"),
    ),
    (
      "arguments が無ければ道具の失敗にする",
      req("3", "tools/call", "{\"name\":\"reply\"}"),
      tool_error("3", "reply: book と comment に文字を渡す"),
    ),
    (
      "reopen が真偽値でなければ道具の失敗にする",
      req(
        "8", "tools/call", "{\"name\":\"resolve\",\"arguments\":{\"book\":\"/w/b.xlsx\",\"comment\":\"c1\",\"reopen\":\"true\"}}",
      ),
      tool_error("8", "resolve: reopen は true か false"),
    ),
    (
      "知らない道具は、引数より先に名前で断る",
      req("6", "tools/call", "{\"name\":\"set\",\"arguments\":{}}"),
      error("6", -32602, "unknown tool: set"),
    ),
    (
      "知らない要求は method not found",
      req("7", "resources/list", "{}"),
      error("7", -32601, "method not found: resources/list"),
    ),
    (
      "initialized の知らせ", "{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}",
      "initialized",
    ),
    (
      "ほかの知らせには返さない", "{\"jsonrpc\":\"2.0\",\"method\":\"notifications/cancelled\",\"params\":{}}",
      "ignore",
    ),
    ("JSON でない行", "not json", "ignore"),
  ]
  for c in cases {
    assert_eq((c.0, show_rpc(c.1)), (c.0, c.2))
  }
}

///|
test "rpc_route: initialize はチャネルと道具を宣言し、答えられる版だけを返す" {
  // (求める版, 返す版)。2026-07-28 で返すと、Claude Code はチャネルとして登録しない
  let cases : Array[(String?, String)] = [
    (Some("2025-03-26"), "2025-03-26"),
    (Some("2025-11-25"), "2025-11-25"),
    (Some("2026-07-28"), "2025-11-25"),
    (None, "2025-11-25"),
  ]
  for c in cases {
    let params : Json = match c.0 {
      Some(v) => { "protocolVersion": Json::string(v) }
      None => Json::empty_object()
    }
    let line : Json = {
      "jsonrpc": "2.0",
      "id": 1,
      "method": "initialize",
      "params": params,
    }
    guard rpc_route(line.stringify()) is Answer(answer) &&
      answer is Object({ "result": Object(r), .. }) else {
      fail("initialize の返事の形が違う")
    }
    assert_eq((c.0, r.get("protocolVersion")), (c.0, Some(Json::string(c.1))))
    assert_eq(
      r.get("capabilities"),
      Some({
        "experimental": { "claude/channel": Json::empty_object() },
        "tools": Json::empty_object(),
      }),
    )
    assert_eq(r.get("serverInfo"), Some({ "name": "xcel", "version": "0.1.0" }))
    assert_true(r.get("instructions") is Some(String(_)))
  }
  guard rpc_route("{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/list\"}")
    is Answer(Object({ "result": Object({ "tools": Array(tools), .. }), .. })) else {
    fail("tools/list の返事の形が違う")
  }
  assert_eq(
    tools.map(t => {
      guard t is Object({ "name": String(n), .. }) else { "" }
      n
    }),
    ["reply", "resolve"],
  )
}

///|
test "channel_notification: feedback を notifications/claude/channel にする" {
  let data : Json = {
    "book": "/w/b.xlsx",
    "title": "b.xlsx",
    "meta": {
      "kind": "comment",
      "comment": "c1",
      "sheet": "S",
      "range": "A1",
      "n": 3,
    },
    "line": { "id": "c1", "text": "何？" },
  }
  assert_eq(
    channel_notification(data.stringify()),
    Some({
      "jsonrpc": "2.0",
      "method": "notifications/claude/channel",
      "params": {
        "content": Json::string(
          ({ "id": "c1", "text": "何？" } : Json).stringify(),
        ),
        "meta": {
          "book": "/w/b.xlsx",
          "title": "b.xlsx",
          "kind": "comment",
          "comment": "c1",
          "sheet": "S",
          "range": "A1",
        },
      },
    }),
  )
  assert_eq(channel_notification("{\"book\": \"x\"}"), None)
}

///|
test "listens_in_args と sse_block" {
  let cases : Array[(String, Bool)] = [
    ("claude --dangerously-load-development-channels server:xcel", true),
    ("claude --channels server:xwb server:xcel", true),
    ("claude --channels server:xwb", false),
    ("claude --channels server:xwb --add-dir /w/xcel", false),
    ("claude --channels plugin:xcel", true),
    ("xcel claude", false),
    ("claude", false),
  ]
  for c in cases {
    assert_eq((c.0, listens_in_args(c.0)), (c.0, c.1))
  }
  assert_eq(
    sse_block("event: feedback\ndata: {\"a\":1}\n\n"),
    Some(("feedback", "{\"a\":1}")),
  )
  assert_eq(sse_block(": beat\n\n"), None)
  assert_eq(sse_block("data: x\n"), Some(("message", "x")))
}

///|
test "decode: encode_query は空白、+、日本語を逃がす" {
  // サーバーの decode（serve_wbtest の同じ名前のテスト）が、これを "/a b+あ" に戻す
  assert_eq(encode_query("/a b+あ"), "/a%20b%2B%E3%81%82")
}

///|
test "check は保存された値のある循環をファイルから見つけ、無ければ空の配列を出す" {
  // (シート S の行, 出力, 終了コードを 1 にするか)
  let cases : Array[(String, String, Bool)] = [
    (
      "<row r=\"1\"><c r=\"A1\"><f>B1+1</f><v>7</v></c><c r=\"B1\"><f>A1</f><v>7</v></c><c r=\"C1\"><f>A1+1</f><v>8</v></c></row>",
      "{\"circular\":[{\"sheet\":\"S\",\"at\":\"A1\"},{\"sheet\":\"S\",\"at\":\"B1\"}],\"broken_refs\":[],\"warnings\":[],\"source\":\"file\"}",
      true,
    ),
    (
      "<row r=\"1\"><c r=\"A1\"><v>1</v></c><c r=\"B1\"><f>A1</f><v>1</v></c></row>",
      "{\"circular\":[],\"broken_refs\":[],\"warnings\":[],\"source\":\"file\"}",
      false,
    ),
    // 上のセルを読む OFFSET の基準に自分を渡す式（能力の確かめのブックに多い形）は、循環でない
    (
      "<row r=\"1\"><c r=\"A1\"><v>1</v></c></row><row r=\"2\"><c r=\"A2\"><f>IF(OFFSET(A2,-1,0)=\"\",\"\",COUNTA(OFFSET($A$1,0,0,ROW(A2)-1,1)))</f><v>1</v></c></row>",
      "{\"circular\":[],\"broken_refs\":[],\"warnings\":[],\"source\":\"file\"}",
      false,
    ),
  ]
  for c in cases {
    let bytes = @testbook.build(
      @testbook.with_part(
        @testbook.minimal_parts(),
        "xl/worksheets/sheet1.xml",
        Some(@testbook.sheet_xml(c.0)),
      ),
    )
    let out = execute(parse_command(["check", "b.xlsx"]), _ => bytes)
    assert_eq(out.stdout, c.1, msg=c.0)
    assert_eq(out.failed, c.2, msg=c.0)
  }
}

///|
test "check は読めなかった表を warnings に出し、終了コードは 0" {
  let rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
  let parts = @testbook.with_part(
    @testbook.minimal_parts(),
    "xl/worksheets/sheet1.xml",
    Some(
      @testbook.sheet_xml(
        "<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>",
        after="<tableParts count=\"1\"><tablePart r:id=\"rId1\"/></tableParts>",
      ),
    ),
  )
  let parts = @testbook.with_part(
    parts,
    "xl/worksheets/_rels/sheet1.xml.rels",
    Some(
      "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"\{rel}/table\" Target=\"../tables/table1.xml\"/></Relationships>",
    ),
  )
  // 列の数（1）が範囲の幅（2）と違う
  let parts = @testbook.with_part(
    parts,
    "xl/tables/table1.xml",
    Some(
      "<table xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" id=\"1\" displayName=\"T1\" ref=\"A1:B2\"><tableColumns count=\"1\"><tableColumn id=\"1\" name=\"a\"/></tableColumns></table>",
    ),
  )
  let bytes = @testbook.build(parts)
  let out = execute(parse_command(["check", "b.xlsx"]), _ => bytes)
  assert_false(out.failed)
  guard @json.parse(out.stdout) is Object(o) &&
    o.get("warnings") is Some(Array([String(w)])) else {
    fail("warnings が 1 件でない: \{out.stdout}")
  }
  assert_true(w.has_prefix("the table xl/tables/table1.xml is not read: "))
}

///|
test "cf --rules: 規則そのものを priority の順に、書く形と同じ形で出す" {
  let out = @json.parse(
    execute(parse_command(["cf", "b", "--rules"]), _ => @testbook.sample()).stdout,
  )
  let rules = match out {
    Object(
      { "sheet": String("タスク"), "x14": False, "rules": Array(rs), .. },
    ) => rs
    _ => fail("形が違う: \{out.stringify()}")
  }
  assert_eq(rules.length(), 4)
  assert_eq(rules[0], {
    "priority": 1,
    "ranges": ["H2:J4"],
    "type": "expression",
    "formula": "H$1=TODAY()",
    "stop_if_true": false,
    "dxf": 1,
    "format": {
      "fill": null,
      "font_color": null,
      "bold": true,
      "italic": null,
      "num_fmt": "0.0",
    },
  })
  assert_eq(rules[3], {
    "priority": 4,
    "ranges": ["B2:B4", "D2:D4"],
    "type": "other",
    "xlsx_type": "dataBar",
    "stop_if_true": false,
    "dxf": null,
    "format": null,
  })
}

///|
/// 見出し A1:B1、値 A2:B6。行 3 と 4 と 6 が隠れ、列 C:D と F が隠れ、A1:B6 にオートフィルター（A 列の値の一覧）。
fn filtered_book() -> Bytes {
  let rows = "<row r=\"1\"><c r=\"A1\" t=\"inlineStr\"><is><t>k</t></is></c><c r=\"B1\" t=\"inlineStr\"><is><t>v</t></is></c></row>" +
    "<row r=\"2\"><c r=\"A2\"><v>1</v></c><c r=\"B2\"><v>10</v></c></row>" +
    "<row r=\"3\" hidden=\"1\"><c r=\"A3\"><v>2</v></c><c r=\"B3\"><v>20</v></c></row>" +
    "<row r=\"4\" hidden=\"1\"><c r=\"A4\"><v>3</v></c><c r=\"B4\"><v>30</v></c></row>" +
    "<row r=\"5\"><c r=\"A5\"><v>1</v></c><c r=\"B5\"><v>50</v></c></row>" +
    "<row r=\"6\" hidden=\"1\"><c r=\"A6\"><v>4</v></c><c r=\"B6\"><v>60</v></c></row>"
  let sheet = @testbook.sheet_xml(
    rows,
    after="<autoFilter ref=\"A1:B6\"><filterColumn colId=\"0\"><filters><filter val=\"1\"/></filters></filterColumn></autoFilter>",
  ).replace(
    old="<sheetData>",
    new="<cols><col min=\"3\" max=\"4\" hidden=\"1\"/><col min=\"6\" max=\"6\" width=\"5\" hidden=\"1\"/></cols><sheetData>",
  )
  @testbook.build(
    @testbook.with_part(
      @testbook.minimal_parts(),
      "xl/worksheets/sheet1.xml",
      Some(sheet),
    ),
  )
}

///|
fn run_filtered(args : Array[String]) -> Json raise {
  @json.parse(execute(parse_command(args), _ => filtered_book()).stdout)
}

///|
test "read: 隠れた行と列を続く範囲の名前で、オートフィルターを filter で返す" {
  let filter : Json = {
    "range": "A1:B6",
    "columns": [{ "col": "A", "values": ["1"], "blank": false }],
  }
  let read = run_filtered(["read", "b.xlsx"])
  assert_eq(field(read, "hidden_rows"), Some(["3:4", "6"]))
  assert_eq(field(read, "hidden_cols"), Some(["C:D", "F"]))
  assert_eq(field(read, "filter"), Some(filter))
  // 範囲を渡すと、その範囲に掛かる行と列だけ
  let part = run_filtered(["read", "b.xlsx", "--range", "A4:D5"])
  assert_eq(field(part, "hidden_rows"), Some(["4"]))
  assert_eq(field(part, "hidden_cols"), Some(["C:D"]))
  // 隠れた行も cells に入る
  assert_true(cell_of(read, "A3") is Some(_))
  // フィルターの無いシートは null
  let plain = run_sample(["read", "book.xlsx", "--sheet", "一覧"])
  assert_eq(field(plain, "hidden_cols"), Some([]))
  assert_eq(field(plain, "filter"), Some(Json::null()))
}

///|
test "table: 隠れた行も返して hidden を付け、上に filter を付ける" {
  let t = run_filtered(["table", "b.xlsx"])
  guard field(t, "rows") is Some(Array(rows)) else { fail("no rows") }
  assert_eq(rows.map(r => (field(r, "row"), field(r, "hidden"))), [
    (Some(2), None),
    (Some(3), Some(true)),
    (Some(4), Some(true)),
    (Some(5), None),
    (Some(6), Some(true)),
  ])
  assert_eq(field(field(t, "filter").unwrap(), "range"), Some("A1:B6"))
}

///|
test "find: ファイルを読み、@view.find_cells で探す（共有の式の子も展開した式で見る）" {
  // (名前, 引数, (シート, 番地, 数式バーの文字))
  let cases : Array[(String, Array[String], Array[(String, String, String)])] = [
    (
      "共有の式の子",
      ["find", "book.xlsx", "B3+2", "--formulas"],
      [("タスク", "C3", "=B3+2")],
    ),
    (
      "--case で大文字小文字を区別する",
      ["find", "book.xlsx", "b3+2", "--formulas", "--case"],
      [],
    ),
    (
      "--sheet で絞る",
      ["find", "book.xlsx", "B3+2", "--formulas", "--sheet", "一覧"],
      [],
    ),
  ]
  for c in cases {
    let out = run_sample(c.1)
    let got = match field(out, "hits") {
      Some(Array(hits)) =>
        hits.map(h => {
          (
            str_of(field(h, "sheet")),
            str_of(field(h, "at")),
            str_of(field(h, "input")),
          )
        })
      _ => []
    }
    assert_eq(got, c.2, msg=c.0)
    assert_eq(field(out, "truncated"), Some(Json::boolean(false)), msg=c.0)
  }
}

///|
fn str_of(j : Json?) -> String {
  match j {
    Some(String(s)) => s
    _ => ""
  }
}

///|
test "read: 番号 14 の日付の text は、渡した地域の短い日付" {
  // 見本のブックの B2（46440）の書式を、番号 14 の書式（cellXfs の 5）に替える
  let parts = @testbook.sample_parts().map(p => {
    if p.0 == "xl/worksheets/sheet1.xml" {
      (p.0, p.1.replace(old="<c r=\"B2\" s=\"1\">", new="<c r=\"B2\" s=\"5\">"))
    } else {
      p
    }
  })
  let cases : Array[(String, String)] = [
    ("ja_JP.UTF-8", "2027/2/22"),
    ("C", "2/22/2027"),
  ]
  for c in cases {
    let out = @json.parse(
      execute(
        parse_command(["read", "b.xlsx"]),
        _ => @testbook.build(parts),
        locale=@core.Locale::from_lang(c.0),
      ).stdout,
    )
    assert_eq(
      (c.0, cell_of(out, "B2").bind(b => field(b, "text"))),
      (c.0, Some(Json::string(c.1))),
    )
  }
}
