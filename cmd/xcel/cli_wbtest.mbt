///|
/// 手元のファイルを読むコマンドとして解釈する（parse_cli が Local に渡すもの）。
fn local_args(args : Array[String]) -> Command raise UsageError {
  match parse_cli(args) {
    Local(c) => c
    _ => abort("手元のコマンドでない: " + args.join(" "))
  }
}

///|
fn run_sample(args : Array[String]) -> Json raise {
  let out = execute(local_args(args), _ => @testbook.sample())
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
      "drawing": null,
      "freeze": { "rows": 1, "cols": 2 },
    },
    {
      "name": "グラフ",
      "index": 1,
      "used_range": null,
      "kind": "chart",
      "visibility": "visible",
      "drawing": null,
    },
    {
      "name": "一覧",
      "index": 2,
      "used_range": "A1:A3",
      "kind": "worksheet",
      "visibility": "hidden",
      "drawing": null,
    },
    {
      "name": "記録",
      "index": 3,
      "used_range": "A1",
      "kind": "worksheet",
      "visibility": "very_hidden",
      "drawing": null,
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
  let out = execute(local_args(["read", "b.xlsx"]), _ => @testbook.build(parts))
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
    ["read", "b", "--with-format=1"],
    ["read", "b", "--with-format", "--with-format"],
    ["read", "b", "--sheet", "--range", "A1"],
    ["diff", "a"],
    ["diff", "a", "b", "c"],
    ["diff", "a", "b", "--sheet", "S"],
    ["diff", "a", "b", "--header-rows", "1"],
    ["dump", "a", "b"],
    ["check"],
    ["check", "a", "b"],
    ["check", "b", "--sheet", "S"],
    ["check", "b", "--profile", "bogus"],
    ["check", "b", "--rule", "bogus"],
    ["check", "b", "--rule", "omits-adjacent,bogus"],
    ["check", "b", "--no-rule", "bogus"],
    ["check", "b", "--limit", "0"],
    ["check", "b", "--limit", "a"],
    ["check", "b", "--max-col-chars", "0"],
    ["check", "b", "--max-lines", "1.5"],
    ["check", "b", "--height-slack", "-1"],
    ["check", "b", "--height-slack", "abc"],
    ["check", "b", "--profile", "report", "--profile", "data"],
    ["rules", "b.xlsx"],
    ["rules", "--profile", "bogus"],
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
    let _ = local_args(args) catch {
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
      execute(local_args(c.0), _ => c.1) |> ignore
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
  let out = execute(local_args(["resave", "in.xlsx", "out.xlsx"]), _ => sample)
  guard out.file is Some(Replace(path, bytes)) else {
    fail("置き換えて書かない")
  }
  assert_eq(path, "out.xlsx")
  assert_true(bytes == sample)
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
    execute(local_args(["read", "b.xlsx"]), _ => @testbook.build(parts)).stdout,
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
    let msg = try local_args(args) catch {
      e => error_json(e)
    } noraise {
      _ => "accepted"
    }
    assert_eq(msg, "{\"error\":\"unknown flag --x\"}")
  }
  // 受け付ける指定
  assert_eq(
    local_args(["table", "b", "--header-rows=1:3"]),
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
    local_args(["table", "b", "--header-rows", "2:2"]),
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
    local_args(["cf", "b", "--today", "2027-02-22"]),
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
    execute(local_args(["sheets", "b"]), _ => book).stdout,
  )
  guard sheets is Array(list) else { fail("not an array") }
  assert_eq(list.map(s => (field(s, "kind"), field(s, "used_range"))), [
    (Some("worksheet"), Some(Json::null())),
    (Some("macro"), Some(Json::null())),
    (Some("dialog"), Some(Json::null())),
  ])
  let read = @json.parse(
    execute(local_args(["read", "b", "--sheet", "M"]), _ => book).stdout,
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
    execute(local_args(["table", "b", "--header-rows", "1:2"]), _ => book).stdout,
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
      local_args(["diff", "a", "b", "--key", "ID", "--header-rows", "1:2"]),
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
  let pos = @json.parse(execute(local_args(["diff", "a", "b"]), read).stdout)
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
      local_args([
        "diff", "a", "b", "--sheet", "タスク", "--key", "タスク",
      ]),
      same,
    ).stdout,
  )
  for
    name in ["added", "removed", "changed", "added_columns", "removed_columns"] {
    assert_eq(field(k, name), Some([]), msg=name)
  }
  assert_eq(@json.parse(execute(local_args(["diff", "a", "b"]), same).stdout), {
    "added_sheets": [],
    "removed_sheets": [],
    "cells": [],
  })
}

///|
test "dump: ブックの全セル" {
  let out = execute(local_args(["dump", "b"]), _ => @testbook.sample()).stdout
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
  let read = @json.parse(execute(local_args(["read", "a"]), _ => a).stdout)
  assert_eq(
    cell_of(read, "A1").bind(c => field(c, "formula")),
    Some(Json::string("DAYS(2,1)")),
  )
  assert_eq(
    execute(local_args(["dump", "a"]), _ => a).stdout,
    "S!A1\t1\t=DAYS(2,1)\n",
  )
  let d = @json.parse(
    execute(local_args(["diff", "a", "b"]), p => if p == "a" { a } else { b }).stdout,
  )
  guard field(d, "cells") is Some(Array([c])) else { fail("no cell") }
  assert_eq(
    field(c, "before").bind(x => field(x, "formula")),
    Some(Json::string("DAYS(2,1)")),
  )
  let r = execute(local_args(["resave", "a", "o"]), _ => a)
  guard r.file is Some(Replace("o", bytes)) else {
    fail("置き換えて書かない")
  }
  assert_true(bytes == a)
}

///|
test "read: 式の結果が空の文字列のセルは --with-empty-formulas で出す" {
  let book = formula_book(
    "<row r=\"1\"><c r=\"A1\" t=\"str\"><f>\"\"</f><v></v></c><c r=\"B1\" t=\"str\"><f>\"x\"</f><v>x</v></c></row>",
  )
  let refs = (args : Array[String]) => {
    let j = @json.parse(execute(local_args(args), _ => book).stdout)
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
test "read --with-format: ファイルから読んでも、書式だけのセルを書式と一緒に出す" {
  let j = @json.parse(
    execute(local_args(["read", "b", "--with-format"]), _ => @testbook.sample()).stdout,
  )
  guard field(j, "cells") is Some(Array(cells)) else { fail(j.stringify()) }
  // 見本のブックの H2 は値が無く書式（s="4"）だけのセル
  let h2 = cells.filter(c => field(c, "ref") == Some("H2"))
  assert_eq(h2.length(), 1, msg=j.stringify())
  guard h2[0] is Object(o) else { fail("H2 がオブジェクトでない") }
  assert_true(o.contains("format"), msg=h2[0].stringify())
  let plain = @json.parse(
    execute(local_args(["read", "b"]), _ => @testbook.sample()).stdout,
  )
  guard field(plain, "cells") is Some(Array(plain_cells)) else { fail("") }
  assert_true(
    plain_cells.iter().all(c => !(c is Object(o) && o.contains("format"))),
  )
  // --with-format が無ければ、書式だけのセルは出さない
  assert_true(plain_cells.iter().all(c => field(c, "ref") != Some("H2")))
}

///|
test "cf: ガントの棒" {
  let cf = (args : Array[String]) => {
    @json.parse(
      execute(local_args(args), _ => @testbook.sample(), now=0.0).stdout,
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
      local_args(["cf", "b", "--range", "H2:J2", "--today", "2027-02-22"]),
      _ => book,
    ).stdout,
  )
  guard field(out, "bars") is Some(Array([bar])) else { fail("no bar") }
  assert_eq(field(bar, "fill"), Some(Json::string("#112233")))
}

///|
test "validations: 範囲、種類、選択肢" {
  let out = @json.parse(
    execute(local_args(["validations", "b", "--today", "2027-02-22"]), _ => {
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
  // どのコマンドの種類でも、ほかの引数に依らず使い方（parse_cli はコマンドを解釈する前に help_of を見る）
  let cases : Array[(Array[String], HelpTopic?)] = [
    (["--help"], Some(All)),
    (["-h"], Some(All)),
    (["help"], Some(All)),
    (["help", "cf"], Some(Of("cf"))),
    (["cf", "--help"], Some(Of("cf"))),
    (["cf", "b", "--rule", "3", "--help"], Some(Of("cf"))),
    (["--help", "cf"], Some(Of("cf"))),
    (["set", "b.xlsx", "A1", "1", "--help"], Some(Of("set"))),
    (["add-sheet", "b.xlsx", "--help"], Some(Of("add-sheet"))),
    (["sort", "--help"], Some(Of("sort"))),
    (["help", "reply"], Some(Of("reply"))),
    (["channels", "--help"], Some(Of("channels"))),
    (["shot", "b.xlsx", "--out", "a.png", "--help"], Some(Of("shot"))),
    (["set", "b.xlsx", "A1", "1"], None),
    // -- の後ろの --help は本文
    (["reply", "b.xlsx", "c1", "--", "--help"], None),
    (["foo", "--help"], None),
  ]
  for c in cases {
    assert_eq(help_of(c.0), c.1, msg=c.0.join(" "))
    if c.1 is Some(topic) {
      assert_true(parse_cli(c.0) is Help(t) && t == topic, msg=c.0.join(" "))
    }
  }
  let all = help_text(All)
  for c in commands {
    assert_true(all.contains(c.usage), msg=c.name)
  }
  let one = help_text(Of("cf"))
  assert_true(one.has_prefix("xcel cf <book>"))
  assert_true(!one.contains("xcel read"))
  // 引数の誤りの文は、そのコマンドの使い方
  let msg = try local_args(["cf"]) catch {
    e => error_json(e)
  } noraise {
    _ => "accepted"
  }
  assert_true(msg.contains("xcel cf <book>"))
  // 知らないコマンドは、--help を付けても誤り
  for args in [["foo", "--help"], ["help", "foo"]] {
    let r = try local_args(args) catch {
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
      execute(local_args(args), _ => @testbook.sample(), now=0.0).stdout,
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
      local_args(["cf", "b", "--range", "H2:J2", "--today", "2027-02-22"]),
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
test "parse_cli: コメントとチャネルのコマンドの引数" {
  let show = (args : Array[String]) => {
    match parse_cli(args) {
      Help(topic) => "help \{@debug.to_string(topic)}"
      Channel(Channels) => "Channels"
      Channel(Run(root~)) => "Run(root=\{@debug.to_string(root)})"
      Remote(CellsFromStdin(..)) => "stdin"
      Remote(Ready(cmd)) => {
        let (route, body) = remote_request(cmd.op, {
          sheets: ["S"],
          date_system: Date1900,
          today: 46024,
          build: None,
        }).unwrap()
        let m = match route.verb() {
          Get => "GET"
          Post => "POST"
        }
        let path = route.path()
        "\{cmd.path} \{m} \{path} \{body.map(b => b.stringify()).unwrap_or("-")}"
      }
      Local(_) => "local"
      Shot(_) => "shot"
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
    (["channel", "--help"], "help Of(\"channel\")"),
    (["comments"], "usage: xcel comments <book>"),
    (["comments", "a", "b"], "usage: xcel comments <book>"),
    (
      ["reply", "b.xlsx", "c1", "直した", "--changed", "D6:D8, 'a,b'!A1"],
      "b.xlsx POST /api/comment/reply {\"id\":\"c1\",\"text\":\"直した\",\"changed\":[\"D6:D8\",\"'a,b'!A1\"]}",
    ),
    (
      ["reply", "b.xlsx", "c1", "直した", "--changed", "D6,,E1"],
      "bad --changed D6,,E1: ranges such as D6:D8 or Sheet2!A1, separated by commas",
    ),
    (
      ["reply", "b.xlsx", "c1", "直した", "--changed"],
      "--changed needs a value",
    ),
    (
      ["reply", "b.xlsx", "c1"],
      "usage: xcel reply <book> <コメントの id> <本文> [--changed <範囲>[,<範囲>…]]",
    ),
    (["reply", "b.xlsx", "c1", "  "], "返事の本文が空"),
    (["resolve", "b.xlsx", "c1", "--reopen=1"], "--reopen takes no value"),
    (["resolve", "b.xlsx", "c1", "--x"], "unknown flag --x"),
    (["channels", "x"], "usage: xcel channels"),
    // -h はコマンドの前でだけ使い方。後ろでは位置の引数の 1 つ（channels は位置の引数を取らないので断る）
    (["channels", "-h"], "usage: xcel channels"),
    // -- の後ろは、-- で始まっても本文
    (
      ["reply", "b.xlsx", "c1", "--", "--help の話"],
      "b.xlsx POST /api/comment/reply {\"id\":\"c1\",\"text\":\"--help の話\"}",
    ),
    // -- は本のパスの前にも置ける
    (
      ["reply", "--", "b.xlsx", "c1", "本文"],
      "b.xlsx POST /api/comment/reply {\"id\":\"c1\",\"text\":\"本文\"}",
    ),
    // 本文がちょうど -- （2 つ目の -- は位置の引数）
    (
      ["reply", "b.xlsx", "c1", "--", "--"],
      "b.xlsx POST /api/comment/reply {\"id\":\"c1\",\"text\":\"--\"}",
    ),
    // -- の後ろのフラグは位置の引数なので、余った引数で断る
    (
      ["reply", "b.xlsx", "c1", "--", "本文", "--changed", "A1"],
      "usage: xcel reply <book> <コメントの id> <本文> [--changed <範囲>[,<範囲>…]]",
    ),
    // 値の要るフラグの直後の -- は区切りで、値の欠け
    (["set", "b.xlsx", "--sheet", "--", "A1", "1"], "--sheet needs a value"),
    (
      ["set", "b.xlsx", "A1", "--", "--x"],
      "b.xlsx POST /api/set {\"sheet\":\"S\",\"cells\":[{\"at\":\"A1\",\"value\":\"--x\"}]}",
    ),
    // シートのコマンドも -- の決まりと知らないフラグの決まりに従う
    (
      ["add-sheet", "b.xlsx", "--", "--x"],
      "b.xlsx POST /api/sheets/add {\"name\":\"--x\"}",
    ),
    (
      ["rename-sheet", "b.xlsx", "S", "--", "--x"],
      "b.xlsx POST /api/sheets/rename {\"sheet\":\"S\",\"name\":\"--x\"}",
    ),
    (
      ["delete-sheet", "b.xlsx", "--", "--x"],
      "b.xlsx POST /api/sheets/delete {\"sheet\":\"--x\"}",
    ),
    // replace の探す語も、-- の後ろなら -- で始まる語
    (
      ["replace", "b.xlsx", "A1:B2", "--", "--x", "y"],
      "b.xlsx POST /api/replace {\"sheet\":\"S\",\"range\":\"A1:B2\",\"find\":\"--x\",\"replacement\":\"y\",\"dry_run\":false}",
    ),
    (["add-sheet", "b.xlsx", "--x"], "unknown flag --x"),
    (["delete-sheet", "b.xlsx", "--x"], "unknown flag --x"),
    // 引数の空の --cells も、標準入力の空と同じ誤り
    (["set", "b.xlsx", "--cells="], "--cells が空"),
    // JSON の誤りの文に、打った字を入れない
    (
      ["set", "b.xlsx", "--cells", "{\"A1\": 秘密}"],
      "--cells が JSON でない（1 行 8 字めに読めない字）",
    ),
    (
      ["set", "b.xlsx", "--cells", "{\"A1\":"],
      "--cells が JSON でない（途中で終わっている）",
    ),
    (
      ["filter", "b.xlsx", "{\"a\": 秘}"],
      "フィルターが JSON でない（1 行 7 字めに読めない字）",
    ),
    (
      ["set-validation", "b.xlsx", "{\"a\": 秘}"],
      "規則が JSON でない（1 行 7 字めに読めない字）",
    ),
    (["rename-sheet", "b.xlsx", "--sheet", "x"], "unknown flag --sheet"),
    (["channel", "--root"], "--root needs a value"),
  ]
  for c in cases {
    let got = show(c.0) catch { UsageError(m) => m }
    assert_eq((c.0, got), (c.0, c.1))
  }
}

///|
/// 標準入力の 1 行の読み方（rpc_line）の結果を比べやすい文字にする。Unreadable は、返す JSON とログ。
fn show_rpc(line : String) -> String {
  show_rpc_bytes(@utf8.encode(line))
}

///|
fn show_rpc_bytes(bytes : Bytes) -> String {
  match rpc_line(bytes) {
    Answer(j) => j.stringify()
    Unreadable(answer~, log~) => answer.stringify() + " " + log
    Initialized => "initialized"
    Ignore => "ignore"
  }
}

///|
test "rpc_route: initialize、ping、知らせに答え、道具は持たない" {
  let req = (id : String, rpc_method : String, params : String) => {
    "{\"jsonrpc\":\"2.0\",\"id\":\{id},\"method\":\"\{rpc_method}\",\"params\":\{params}}"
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
      "道具を持たないので、tools/list は method not found",
      req("2", "tools/list", "{}"),
      error("2", -32601, "method not found: tools/list"),
    ),
    (
      "tools/call も method not found（返事は CLI の xcel reply で書く）",
      req(
        "3", "tools/call", "{\"name\":\"reply\",\"arguments\":{\"book\":\"/w/b.xlsx\",\"comment\":\"c1\",\"text\":\"x\"}}",
      ),
      error("3", -32601, "method not found: tools/call"),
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
    (
      "JSON でない行は parse error（id を省く）", "not json", "{\"jsonrpc\":\"2.0\",\"error\":{\"code\":-32700,\"message\":\"Parse error\"}} 標準入力の 1 行を JSON として読めない（8 バイト）",
    ),
    (
      "JSON だがオブジェクトでない行は Invalid Request", "[1]", "{\"jsonrpc\":\"2.0\",\"error\":{\"code\":-32600,\"message\":\"Invalid Request\"}} 標準入力の 1 行が JSON-RPC の要求のオブジェクトでない",
    ),
    (
      "数だけの行も Invalid Request", "1", "{\"jsonrpc\":\"2.0\",\"error\":{\"code\":-32600,\"message\":\"Invalid Request\"}} 標準入力の 1 行が JSON-RPC の要求のオブジェクトでない",
    ),
    (
      "null の行も Invalid Request", "null", "{\"jsonrpc\":\"2.0\",\"error\":{\"code\":-32600,\"message\":\"Invalid Request\"}} 標準入力の 1 行が JSON-RPC の要求のオブジェクトでない",
    ),
    (
      "jsonrpc の無い要求は、その id で Invalid Request", "{\"id\":5,\"method\":\"ping\"}",
      "{\"jsonrpc\":\"2.0\",\"id\":5,\"error\":{\"code\":-32600,\"message\":\"Invalid Request\"}} 標準入力の 1 行が jsonrpc 2.0 か method を持たない",
    ),
    (
      "method の無い要求も、その id で Invalid Request", "{\"jsonrpc\":\"2.0\",\"id\":\"x\"}",
      "{\"jsonrpc\":\"2.0\",\"id\":\"x\",\"error\":{\"code\":-32600,\"message\":\"Invalid Request\"}} 標準入力の 1 行が jsonrpc 2.0 か method を持たない",
    ),
    (
      "id も method も無ければ id を省く", "{\"jsonrpc\":\"2.0\"}", "{\"jsonrpc\":\"2.0\",\"error\":{\"code\":-32600,\"message\":\"Invalid Request\"}} 標準入力の 1 行が jsonrpc 2.0 か method を持たない",
    ),
    (
      "jsonrpc の無い知らせも Invalid Request（initialized と読まない）",
      "{\"method\":\"notifications/initialized\"}", "{\"jsonrpc\":\"2.0\",\"error\":{\"code\":-32600,\"message\":\"Invalid Request\"}} 標準入力の 1 行が jsonrpc 2.0 か method を持たない",
    ),
    (
      "jsonrpc が 2.0 でない要求", "{\"jsonrpc\":\"1.0\",\"id\":1,\"method\":\"ping\"}",
      "{\"jsonrpc\":\"2.0\",\"id\":1,\"error\":{\"code\":-32600,\"message\":\"Invalid Request\"}} 標準入力の 1 行が jsonrpc 2.0 か method を持たない",
    ),
    (
      "method が文字でない要求", "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":1}",
      "{\"jsonrpc\":\"2.0\",\"id\":2,\"error\":{\"code\":-32600,\"message\":\"Invalid Request\"}} 標準入力の 1 行が jsonrpc 2.0 か method を持たない",
    ),
    (
      "id が null の要求は、id を省いた Invalid Request", "{\"jsonrpc\":\"2.0\",\"id\":null,\"method\":\"ping\"}",
      "{\"jsonrpc\":\"2.0\",\"error\":{\"code\":-32600,\"message\":\"Invalid Request\"}} 標準入力の 1 行の id が null",
    ),
    (
      "id が文字でも数でもない要求は id を省く", "{\"jsonrpc\":\"2.0\",\"id\":true,\"method\":\"ping\"}",
      "{\"jsonrpc\":\"2.0\",\"error\":{\"code\":-32600,\"message\":\"Invalid Request\"}} 標準入力の 1 行の id が文字でも数でもない",
    ),
    // 受け付け続ける形
    (
      "params の無い要求", "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"ping\"}",
      "{\"jsonrpc\":\"2.0\",\"id\":3,\"result\":{}}",
    ),
    (
      "余分な欄のある要求", "{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"ping\",\"params\":{},\"x\":1}",
      "{\"jsonrpc\":\"2.0\",\"id\":4,\"result\":{}}",
    ),
    (
      "整数でない数の id もそのまま返す", "{\"jsonrpc\":\"2.0\",\"id\":1.5,\"method\":\"ping\"}",
      "{\"jsonrpc\":\"2.0\",\"id\":1.5,\"result\":{}}",
    ),
    ("空の行は要求でない", " ", "ignore"),
  ]
  for c in cases {
    assert_eq((c.0, show_rpc(c.1)), (c.0, c.2))
  }
  // UTF-8 で読めない行も parse error
  assert_eq(
    // 届く 1 行は区切りの改行を含まない（read_until）
    show_rpc_bytes(b"{\"method\":\"\xff\"}"),
    "{\"jsonrpc\":\"2.0\",\"error\":{\"code\":-32700,\"message\":\"Parse error\"}} 標準入力の 1 行を UTF-8 で読めない（14 バイト）",
  )
}

///|
test "rpc_route: initialize はチャネルだけを宣言し（道具は宣言しない）、答えられる版だけを返す" {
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
      Some({ "experimental": { "claude/channel": Json::empty_object() } }),
    )
    assert_eq(r.get("serverInfo"), Some({ "name": "xcel", "version": "0.1.0" }))
    // 返事の案内は CLI の xcel reply と xcel resolve
    guard r.get("instructions") is Some(String(text)) else {
      fail("instructions が無い")
    }
    assert_true(text.contains("xcel reply") && text.contains("xcel resolve"))
  }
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
test "check は保存された値のある循環をファイルから見つけ、無ければ空の配列を出す" {
  // (シート S の行, 出力, 終了コードを 1 にするか)
  let cases : Array[(String, String, Bool)] = [
    (
      "<row r=\"1\"><c r=\"A1\"><f>B1+1</f><v>7</v></c><c r=\"B1\"><f>A1</f><v>7</v></c><c r=\"C1\"><f>A1+1</f><v>8</v></c></row>",
      "{\"circular\":[{\"sheet\":\"S\",\"at\":\"A1\"},{\"sheet\":\"S\",\"at\":\"B1\"}],\"broken_refs\":[],\"warnings\":[],\"suggestions\":[],\"summary\":{\"inconsistent-formula\":0,\"omits-adjacent\":0},\"suggestions_truncated\":false,\"source\":\"file\"}",
      true,
    ),
    (
      "<row r=\"1\"><c r=\"A1\"><v>1</v></c><c r=\"B1\"><f>A1</f><v>1</v></c></row>",
      "{\"circular\":[],\"broken_refs\":[],\"warnings\":[],\"suggestions\":[],\"summary\":{\"inconsistent-formula\":0,\"omits-adjacent\":0},\"suggestions_truncated\":false,\"source\":\"file\"}",
      false,
    ),
    // 上のセルを読む OFFSET の基準に自分を渡す式（能力の確かめのブックに多い形）は、循環でない
    (
      "<row r=\"1\"><c r=\"A1\"><v>1</v></c></row><row r=\"2\"><c r=\"A2\"><f>IF(OFFSET(A2,-1,0)=\"\",\"\",COUNTA(OFFSET($A$1,0,0,ROW(A2)-1,1)))</f><v>1</v></c></row>",
      "{\"circular\":[],\"broken_refs\":[],\"warnings\":[],\"suggestions\":[],\"summary\":{\"inconsistent-formula\":0,\"omits-adjacent\":0},\"suggestions_truncated\":false,\"source\":\"file\"}",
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
    let out = execute(local_args(["check", "b.xlsx"]), _ => bytes)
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
  let out = execute(local_args(["check", "b.xlsx"]), _ => bytes)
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
    execute(local_args(["cf", "b", "--rules"]), _ => @testbook.sample()).stdout,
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
  @json.parse(execute(local_args(args), _ => filtered_book()).stdout)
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
        local_args(["read", "b.xlsx"]),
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

///|
test "parse_cli: 表のどのコマンドも、表の種類の解釈が名前を読む（読まなければ abort で落ちる）" {
  for c in commands {
    // 引数の誤りは構わない。表の種類の解釈が名前を読まないと、届かない腕の abort で落ちる
    let _ = Ok(parse_cli([c.name])) catch { e => Err(e) }
  }
  let unknown = Ok(parse_cli(["foo"])) catch { e => Err(e) }
  assert_true(unknown is Err(UsageError(m)) && m == usage_line())
}

///|
test "utf8_text: チャネルの 1 行は UTF-8 で読み、読めない行は None（その行だけを捨てる）" {
  // (バイト列, 読めた文字)
  let cases : Array[(Bytes, String?)] = [
    (@utf8.encode("{\"method\":\"値\"}\n"), Some("{\"method\":\"値\"}\n")),
    (b"", Some("")),
    (b"\xff\xfe\n", None),
    (b"event: feedback\ndata: \xe5\x80\n\n", None),
  ]
  for c in cases {
    assert_eq(utf8_text(c.0), c.1, msg=@debug.to_string(c.0))
  }
  assert_eq(
    unreadable("標準入力の 1 行", b"\xff\xfe"),
    "標準入力の 1 行を UTF-8 で読めない（2 バイト）",
  )
}

///|
test "check の引数を提案の選び方にし、知らない規則は xcel rules を見るよう断る" {
  let d = @view.CheckOptions::default()
  let cases : Array[(Array[String], @view.CheckOptions)] = [
    ([], d),
    (
      [
        "--profile", "report", "--rule", "omits-adjacent", "--no-rule", "inconsistent-formula",
        "--limit", "5",
      ],
      {
        profile: Report,
        rules: [OmitsAdjacent],
        no_rules: [InconsistentFormula],
        limit: 5,
        limits: @view.LayoutLimits::default(),
      },
    ),
    (
      ["--max-col-chars", "10", "--max-lines", "3", "--height-slack", "0"],
      {
        ..d,
        limits: { max_col_chars: 10, max_lines: 3, height_slack_lines: 0, },
      },
    ),
    (
      ["--rule", "omits-adjacent, inconsistent-formula,"],
      { ..d, rules: [OmitsAdjacent, InconsistentFormula], },
    ),
    (["--profile", "data"], { ..d, profile: Data, }),
  ]
  for c in cases {
    assert_eq(
      local_args(["check", "b.xlsx", ..c.0]),
      Query(path="b.xlsx", query=Check(options=c.1), today=None),
      msg=c.0.join(" "),
    )
  }
  let e = try local_args(["check", "b.xlsx", "--rule", "bogus"]) catch {
    UsageError(m) => m
  } noraise {
    _ => "通った"
  }
  assert_true(e.contains("xcel rules"), msg=e)
}

///|
test "xcel rules はブックを読まずに規則の登録を出す" {
  let never = fn(_ : String) -> Bytes raise {
    raise Failure("ブックを読んだ")
  }
  let cases : Array[(Array[String], String)] = [
    ([], @view.rules_json(None).stringify()),
    (["--profile", "report"], @view.rules_json(Some(Report)).stringify()),
    (["--markdown"], @view.rules_markdown()),
  ]
  for c in cases {
    let out = execute(local_args(["rules", ..c.0]), never)
    assert_eq(out.stdout, c.1, msg=c.0.join(" "))
    assert_eq(out.failed, false)
  }
}

///|
test "servers_to_join: まだつないでいないサーバーと、同じポートで起動し直したサーバーを選ぶ" {
  let joined : Map[Int32, Int32] = { 4871: 100, 4873: 200 }
  let running : Array[@local.RunningServer] = [
    { port: 4871, pid: 100, book: None, }, // つないでいる
    { port: 4873, pid: 201, book: None, }, // 起動し直した
    { port: 4875, pid: 300, book: None, }, // 新しい
  ]
  assert_eq(servers_to_join(running, joined), [
    { port: 4873, pid: 201, book: None, },
    { port: 4875, pid: 300, book: None, },
  ])
  assert_eq(servers_to_join([], joined), [])
}

///|
test "parse_cli: new はブックのパスと、くり返せる --sheet を読む。.xlsx でないパスと余りの引数は断る" {
  let ok : Array[(Array[String], Command)] = [
    (["new", "b.xlsx"], New(path="b.xlsx", sheets=[])),
    (["new", "d/B.XLSX"], New(path="d/B.XLSX", sheets=[])),
    (
      ["new", "b.xlsx", "--sheet", "表", "--sheet", "メモ"],
      New(path="b.xlsx", sheets=["表", "メモ"]),
    ),
    (["new", "--sheet=x", "b.xlsx"], New(path="b.xlsx", sheets=["x"])),
  ]
  for c in ok {
    assert_eq(local_args(c.0), c.1, msg=c.0.join(" "))
  }
  let bad = [
    ["new"],
    ["new", "a.xlsx", "b.xlsx"],
    ["new", "b.xlsm"],
    ["new", "b"],
    ["new", ".xlsx"],
    ["new", "d/.XLSX"],
    ["new", "b.xlsx", "--sheet"],
    ["new", "b.xlsx", "--range", "A1"],
  ]
  for args in bad {
    let _ = local_args(args) catch { UsageError(_) => continue }
    fail("accepted \{args.join(" ")}")
  }
}

///|
test "new: 空のブックを、--sheet の名前の順のシートで、無ければ作るとして書く" {
  let cases : Array[(Array[String], Array[String])] = [
    ([], ["Sheet1"]),
    (["表"], ["表"]),
    (["表", "メモ", "Sheet1"], ["表", "メモ", "Sheet1"]),
    (["Sheet1", "B"], ["Sheet1", "B"]),
    (["sheet1"], ["sheet1"]),
  ]
  for c in cases {
    let out = execute(New(path="n.xlsx", sheets=c.0), _ => abort("読まない"))
    guard out.file is Some(CreateNew(path, bytes)) else {
      fail("作るとして書かない")
    }
    assert_eq(path, "n.xlsx")
    let book = @xlsx.Book::open(bytes)
    assert_eq(book.workbook.sheets().map(s => s.name()), c.1)
    assert_true(book.can_add_formats())
    assert_eq(
      @json.parse(out.stdout),
      Json::object({
        "path": Json::string("n.xlsx"),
        "sheets": Json::array(c.1.map(n => Json::string(n))),
      }),
    )
  }
}

///|
test "new: シートの名前の断りを、サーバーのシートの口と同じ文で返す" {
  let cases : Array[(Array[String], @core.ModelError)] = [
    // 1 つめは Sheet1 の名前の変更、2 つめは追加で、大文字と小文字だけが違う重なり
    (["Abc", "aBC"], DuplicateSheetName("aBC")),
    (["x/y"], InvalidSheetName("x/y")),
  ]
  for c in cases {
    let err = try {
      execute(New(path="n.xlsx", sheets=c.0), _ => abort("読まない"))
      |> ignore
      ""
    } catch {
      UsageError(m) => m
      e => "\{e}"
    }
    assert_eq(err, @view.sheet_name_refusal(c.1).unwrap(), msg=c.0.join(","))
  }
}

///|
async test "create_file: まだ無ければ作り、既にあるかフォルダが無ければ理由を返して上書きしない" {
  let dir = "_build/create_file_test"
  @fs.mkdir(dir, recursive=true, allow_existing=true)
  let path = "\{dir}/n.xlsx"
  @fs.remove(path, allow_missing=true)
  defer @fs.remove(path, allow_missing=true)
  create_file(path, b"first")
  assert_true(@fs.read_binary(path) == b"first")
  let refusal = async fn(p : String) -> String {
    try {
      create_file(p, b"second")
      ""
    } catch {
      UsageError(m) => m
      e => "\{e}"
    }
  }
  assert_eq(
    refusal(path),
    "\{path} は既にある。上書きしないので、別の名前にするか、消してから作る",
  )
  assert_true(@fs.read_binary(path) == b"first")
  let missing = "\{dir}/無い/n.xlsx"
  assert_eq(
    refusal(missing),
    "\{missing} のフォルダが無い。フォルダは作らないので、先に作る",
  )
}

///|
test "read: ハイパーリンクの部品の範囲にあるセルに link を付け、値の文字の URL には付けない" {
  let rel_ns = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
  let sheet = @testbook.sheet_xml(
    "<row r=\"1\"><c r=\"A1\"><v>1</v></c><c r=\"B1\"><v>2</v></c></row>" +
    "<row r=\"2\"><c r=\"A2\" t=\"inlineStr\"><is><t>https://example.com/</t></is></c></row>",
    after="<hyperlinks><hyperlink ref=\"A1\" r:id=\"rId1\"/><hyperlink ref=\"B1:B5\" location=\"S!A2\"/></hyperlinks>",
  )
  let rels = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\r\n" +
    "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
    "<Relationship Id=\"rId1\" Type=\"\{rel_ns}/hyperlink\" Target=\"notes/x.md\" TargetMode=\"External\"/>" +
    "</Relationships>"
  let parts = @testbook.with_part(
    @testbook.minimal_parts(),
    "xl/worksheets/sheet1.xml",
    Some(sheet),
  )
  let parts = @testbook.with_part(
    parts,
    "xl/worksheets/_rels/sheet1.xml.rels",
    Some(rels),
  )
  let bytes = @testbook.build(parts)
  let out = execute(local_args(["read", "b.xlsx"]), _ => bytes)
  guard field(@json.parse(out.stdout), "cells") is Some(Array(cells)) else {
    fail("cells が無い")
  }
  let links = cells.map(c => (field(c, "ref"), field(c, "link")))
  assert_eq(links, [
    (Some(Json::string("A1")), Some(Json::string("notes/x.md"))),
    (Some(Json::string("B1")), Some(Json::string("#S!A2"))),
    (Some(Json::string("A2")), None),
  ])
}

///|
test "channels_report: 全部のサーバーの答えをまとめ、チャネルに port と stale、サーバーに book と stale を足す" {
  let ok = (text : String) => {
    let j = @json.parse(text) catch { _ => panic() }
    match channel_list(j) {
      Some(list) => Ok(list)
      None => Err(unreadable_channels)
    }
  }
  let servers : Array[@local.RunningServer] = [
    { port: 4848, pid: 21, book: Some("/w/a.xlsx"), },
    { port: 4850, pid: 22, book: None, },
    { port: 4851, pid: 23, book: Some("/w/b.xlsx"), },
  ]
  let answers : Array[
    (@local.RunningServer, Result[Array[Map[String, Json]], String]),
  ] = [
    (
      servers[0],
      ok(
        "[{\"root\": \"/w\", \"pid\": 11, \"listening\": true}, {\"root\": \"/v\", \"pid\": 12, \"listening\": false}]",
      ),
    ),
    // 同じチャネル（11）が 2 台につながれば 2 件
    (servers[1], ok("[{\"root\": \"/w\", \"pid\": 11, \"listening\": true}]")),
    // 聞けなかったサーバーは error を書き、ほかの答えは返す
    (servers[2], Err("xcel-serve につながらない（ポート 4851）")),
  ]
  // 11 と 21 は古い、12 は新しい、ほかは読めない
  let stale = (pid : Int32) => {
    match pid {
      11 | 21 => Some(true)
      12 => Some(false)
      _ => None
    }
  }
  assert_eq(channels_report(answers, stale), {
    "channels": [
      {
        "root": "/w",
        "pid": 11,
        "listening": true,
        "port": 4848,
        "stale": true,
      },
      {
        "root": "/v",
        "pid": 12,
        "listening": false,
        "port": 4848,
        "stale": false,
      },
      {
        "root": "/w",
        "pid": 11,
        "listening": true,
        "port": 4850,
        "stale": true,
      },
    ],
    "servers": [
      { "port": 4848, "pid": 21, "book": "/w/a.xlsx", "stale": true },
      { "port": 4850, "pid": 22, "book": Json::null(), "stale": Json::null() },
      {
        "port": 4851,
        "pid": 23,
        "book": "/w/b.xlsx",
        "stale": Json::null(),
        "error": "xcel-serve につながらない（ポート 4851）",
      },
    ],
  })
}

///|
test "channel_list: オブジェクトの一覧だけを読み、一覧でないか、オブジェクトでない要素があれば読まない" {
  let cases : Array[(String, Int32?)] = [
    ("[]", Some(0)),
    ("[{\"pid\": 1}, {\"pid\": 2}]", Some(2)),
    ("{}", None),
    ("[{\"pid\": 1}, 1]", None),
    ("null", None),
  ]
  for c in cases {
    assert_eq(channel_list(@json.parse(c.0)).map(l => l.length()), c.1, msg=c.0)
  }
}

///|
test "channels_report: 動いているサーバーが無ければ、どちらの一覧も空" {
  assert_eq(channels_report([], _ => None), { "channels": [], "servers": [] })
}

///|
test "stale_notice: 古い中身で動いているチャネルの知らせは、/mcp で reconnect する直し方を持つ" {
  guard stale_notice() is Object(o) &&
    o.get("method") is Some(String("notifications/claude/channel")) &&
    o.get("params") is Some(Object(p)) &&
    p.get("content") is Some(String(c)) else {
    fail("知らせの形でない")
  }
  assert_true(c.contains("/mcp") && c.contains("reconnect"), msg=c)
  // 受け方は、同じ版のチャネルが initialize で渡す instructions に載る（知らせと受け方がいつも組で届く）
  guard p.get("meta") is Some(Object(m)) && m.get("kind") is Some(String(kind)) else {
    fail("知らせに kind が無い")
  }
  let line = channel_instructions
    .split("\n")
    .find_first(l => l.contains("kind=\"\{kind}\""))
  guard line is Some(l) else {
    fail("instructions に kind=\"\{kind}\" の受け方が無い")
  }
  assert_true(l.contains("/mcp") && l.contains("reconnect"), msg=l.to_owned())
}
