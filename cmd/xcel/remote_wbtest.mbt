///|
test "parse_remote: set、changes、save の引数" {
  let ok : Array[(Array[String], String)] = [
    (
      ["set", "b.xlsx", "--sheet", "S", "A1", "=A1+1"],
      "b.xlsx POST /api/set {\"sheet\":\"S\",\"cells\":[{\"at\":\"A1\",\"formula\":\"A1+1\"}]}",
    ),
    // = が 2 つの式は、サーバーが断れるように = を残して送る（Excel も ==A1 を式の誤りにする）
    (
      ["set", "b.xlsx", "A1", "==A1"],
      "b.xlsx POST /api/set {\"sheet\":\"First\",\"cells\":[{\"at\":\"A1\",\"formula\":\"==A1\"}]}",
    ),
    (
      ["set", "b.xlsx", "A1", "'12"],
      "b.xlsx POST /api/set {\"sheet\":\"First\",\"cells\":[{\"at\":\"A1\",\"value\":\"12\"}]}",
    ),
    (
      ["set", "b.xlsx", "B2", ""],
      "b.xlsx POST /api/set {\"sheet\":\"First\",\"cells\":[{\"at\":\"B2\",\"value\":null}]}",
    ),
    (
      ["set", "b.xlsx", "B2", "-3"],
      "b.xlsx POST /api/set {\"sheet\":\"First\",\"cells\":[{\"at\":\"B2\",\"value\":-3}]}",
    ),
    (["changes", "b.xlsx"], "b.xlsx GET /api/changes -"),
    (
      ["replace", "b.xlsx", "A1:C3", "foo", "bar"],
      "b.xlsx POST /api/replace {\"sheet\":\"First\",\"range\":\"A1:C3\",\"find\":\"foo\",\"replacement\":\"bar\",\"dry_run\":false}",
    ),
    (
      ["replace", "b.xlsx", "--sheet", "S", "a1:c3", "foo", "", "--dry-run"],
      "b.xlsx POST /api/replace {\"sheet\":\"S\",\"range\":\"A1:C3\",\"find\":\"foo\",\"replacement\":\"\",\"dry_run\":true}",
    ),
    // set と違い、置き換える語の = と ' をそのまま送る（文字の中の語として書く）
    (
      ["replace", "b.xlsx", "B2", "x", "=1"],
      "b.xlsx POST /api/replace {\"sheet\":\"First\",\"range\":\"B2\",\"find\":\"x\",\"replacement\":\"=1\",\"dry_run\":false}",
    ),
    (
      ["replace", "b.xlsx", "B2", "x", "'12"],
      "b.xlsx POST /api/replace {\"sheet\":\"First\",\"range\":\"B2\",\"find\":\"x\",\"replacement\":\"'12\",\"dry_run\":false}",
    ),
    (
      ["set-validation", "b.xlsx", "--index", "0", "{\"type\":\"any\"}"],
      "b.xlsx POST /api/validations {\"sheet\":\"First\",\"rule\":{\"type\":\"any\"},\"index\":0}",
    ),
    (
      ["delete-validation", "b.xlsx", "--sheet", "S", "--index", "2"],
      "b.xlsx POST /api/validations {\"sheet\":\"S\",\"rule\":null,\"index\":2}",
    ),
    (
      ["set-cf", "b.xlsx", "{\"type\":\"unique_values\"}"],
      "b.xlsx POST /api/cf {\"sheet\":\"First\",\"rule\":{\"type\":\"unique_values\"}}",
    ),
    (
      ["delete-cf", "b.xlsx", "--priority", "3"],
      "b.xlsx POST /api/cf {\"sheet\":\"First\",\"rule\":null,\"priority\":3}",
    ),
    (["changes", "b.xlsx", "--clear"], "b.xlsx POST /api/changes/clear -"),
    (["save", "b.xlsx"], "b.xlsx POST /api/save -"),
    (
      ["rename-book", "b.xlsx", "c.xlsx"],
      "b.xlsx POST /api/book/rename {\"name\":\"c.xlsx\"}",
    ),
    (
      ["set", "b.xlsx", "c3", "1"],
      "b.xlsx POST /api/set {\"sheet\":\"First\",\"cells\":[{\"at\":\"C3\",\"value\":1}]}",
    ),
    (
      ["set", "b.xlsx", "--key", "ID=T-1", "--column", "担当", "x"],
      "b.xlsx POST /api/set {\"sheet\":\"First\",\"cells\":[{\"key\":{\"ID\":\"T-1\"},\"column\":\"担当\",\"value\":\"x\"}]}",
    ),
    (
      [
        "set", "b.xlsx", "--sheet", "S", "--key", "No=a=b", "--column", "数", "--header-rows",
        "2:3", "=1+1",
      ],
      "b.xlsx POST /api/set {\"sheet\":\"S\",\"cells\":[{\"key\":{\"No\":\"a=b\"},\"column\":\"数\",\"formula\":\"1+1\"}],\"header_rows\":{\"first\":1,\"last\":2}}",
    ),
    (
      ["insert-rows", "b.xlsx", "3"],
      "b.xlsx POST /api/rows/insert {\"sheet\":\"First\",\"at\":2,\"count\":1}",
    ),
    (
      ["delete-rows", "b.xlsx", "--sheet", "S", "1", "4"],
      "b.xlsx POST /api/rows/delete {\"sheet\":\"S\",\"at\":0,\"count\":4}",
    ),
    (
      ["insert-cols", "b.xlsx", "c"],
      "b.xlsx POST /api/cols/insert {\"sheet\":\"First\",\"at\":2,\"count\":1}",
    ),
    (
      ["delete-cols", "b.xlsx", "--sheet", "S", "AB", "3"],
      "b.xlsx POST /api/cols/delete {\"sheet\":\"S\",\"at\":27,\"count\":3}",
    ),
    (
      ["insert-cells", "b.xlsx", "--sheet", "S", "a3:b4", "--shift", "down"],
      "b.xlsx POST /api/cells/insert {\"sheet\":\"S\",\"range\":\"A3:B4\",\"shift\":\"down\"}",
    ),
    (
      ["delete-cells", "b.xlsx", "B2", "--shift", "left"],
      "b.xlsx POST /api/cells/delete {\"sheet\":\"First\",\"range\":\"B2\",\"shift\":\"left\"}",
    ),
    (
      ["delete-rows", "b.xlsx", "--drop-comments", "3"],
      "b.xlsx POST /api/rows/delete {\"sheet\":\"First\",\"at\":2,\"count\":1,\"drop_comments\":true}",
    ),
    (
      ["delete-cols", "b.xlsx", "C", "--drop-comments"],
      "b.xlsx POST /api/cols/delete {\"sheet\":\"First\",\"at\":2,\"count\":1,\"drop_comments\":true}",
    ),
    (
      ["delete-cells", "b.xlsx", "B2", "--shift", "up", "--drop-comments"],
      "b.xlsx POST /api/cells/delete {\"sheet\":\"First\",\"range\":\"B2\",\"shift\":\"up\",\"drop_comments\":true}",
    ),
    (
      ["add-sheet", "b.xlsx", "New"],
      "b.xlsx POST /api/sheets/add {\"name\":\"New\"}",
    ),
    (
      ["rename-sheet", "b.xlsx", "First", "My Sheet"],
      "b.xlsx POST /api/sheets/rename {\"sheet\":\"First\",\"name\":\"My Sheet\"}",
    ),
    (
      ["delete-sheet", "b.xlsx", "First"],
      "b.xlsx POST /api/sheets/delete {\"sheet\":\"First\"}",
    ),
    // 位置は 1 から数え、本文の to は 0 から数える
    (
      ["move-sheet", "b.xlsx", "First", "1"],
      "b.xlsx POST /api/sheets/move {\"sheet\":\"First\",\"to\":0}",
    ),
    (
      ["move-sheet", "b.xlsx", "My Sheet", "3"],
      "b.xlsx POST /api/sheets/move {\"sheet\":\"My Sheet\",\"to\":2}",
    ),
    (
      ["move", "b.xlsx", "a1:b2", "d5"],
      "b.xlsx POST /api/move {\"sheet\":\"First\",\"from\":\"A1:B2\",\"to\":\"D5\"}",
    ),
    (
      ["move", "b.xlsx", "--sheet", "S", "--to-sheet", "T", "A1", "C3"],
      "b.xlsx POST /api/move {\"sheet\":\"S\",\"from\":\"A1\",\"to\":\"C3\",\"to_sheet\":\"T\"}",
    ),
    (
      ["sort", "b.xlsx", "a1:d20", "--key", "B"],
      "b.xlsx POST /api/sort {\"sheet\":\"First\",\"range\":\"A1:D20\",\"keys\":[{\"col\":\"B\",\"order\":\"asc\"}]}",
    ),
    (
      [
        "sort", "b.xlsx", "--sheet", "S", "A1:D20", "--key", "b,c:desc,a:asc", "--header",
        "--case-sensitive",
      ],
      "b.xlsx POST /api/sort {\"sheet\":\"S\",\"range\":\"A1:D20\",\"keys\":[{\"col\":\"B\",\"order\":\"asc\"},{\"col\":\"C\",\"order\":\"desc\"},{\"col\":\"A\",\"order\":\"asc\"}],\"header\":true,\"case_sensitive\":true}",
    ),
    (
      ["merge", "b.xlsx", "b2:d4"],
      "b.xlsx POST /api/merge {\"sheet\":\"First\",\"range\":\"B2:D4\"}",
    ),
    (
      ["unmerge", "b.xlsx", "--sheet", "S", "A1:Z9"],
      "b.xlsx POST /api/unmerge {\"sheet\":\"S\",\"range\":\"A1:Z9\"}",
    ),
    (
      ["row-height", "b.xlsx", "3", "24.5"],
      "b.xlsx POST /api/rows/height {\"sheet\":\"First\",\"at\":2,\"count\":1,\"height\":24.5}",
    ),
    (
      ["row-height", "b.xlsx", "--sheet", "S", "2:5", "default"],
      "b.xlsx POST /api/rows/height {\"sheet\":\"S\",\"at\":1,\"count\":4,\"height\":null}",
    ),
    (
      ["row-height", "b.xlsx", "--sheet", "S", "2:6", "fit"],
      "b.xlsx POST /api/rows/fit {\"sheet\":\"S\",\"at\":1,\"count\":5}",
    ),
    (
      ["col-width", "b.xlsx", "c", "fit"],
      "b.xlsx POST /api/cols/fit {\"sheet\":\"First\",\"at\":2,\"count\":1}",
    ),
    (
      ["col-width", "b.xlsx", "b:d", "12"],
      "b.xlsx POST /api/cols/width {\"sheet\":\"First\",\"at\":1,\"count\":3,\"width\":12}",
    ),
    (
      ["hide-rows", "b.xlsx", "3:5"],
      "b.xlsx POST /api/rows/hidden {\"sheet\":\"First\",\"at\":2,\"count\":3,\"hidden\":true}",
    ),
    (
      ["show-rows", "b.xlsx", "--sheet", "S", "4"],
      "b.xlsx POST /api/rows/hidden {\"sheet\":\"S\",\"at\":3,\"count\":1,\"hidden\":false}",
    ),
    (
      ["hide-cols", "b.xlsx", "b:d"],
      "b.xlsx POST /api/cols/hidden {\"sheet\":\"First\",\"at\":1,\"count\":3,\"hidden\":true}",
    ),
    (
      ["show-cols", "b.xlsx", "C"],
      "b.xlsx POST /api/cols/hidden {\"sheet\":\"First\",\"at\":2,\"count\":1,\"hidden\":false}",
    ),
    (
      [
        "filter", "b.xlsx", "--sheet", "S", "{\"range\":\"A1:C9\",\"columns\":[{\"col\":\"b\",\"values\":[\"x\"]}]}",
      ],
      "b.xlsx POST /api/autofilter {\"sheet\":\"S\",\"filter\":{\"range\":\"A1:C9\",\"columns\":[{\"col\":\"B\",\"values\":[\"x\"],\"blank\":false}]}}",
    ),
    (
      ["filter", "b.xlsx", "--clear"],
      "b.xlsx POST /api/autofilter {\"sheet\":\"First\",\"filter\":null}",
    ),
    // 列を省けば 0。列だけなら行を 0 にする
    (
      ["freeze", "b.xlsx", "3"],
      "b.xlsx POST /api/freeze {\"sheet\":\"First\",\"freeze\":{\"rows\":3,\"cols\":0}}",
    ),
    (
      ["freeze", "b.xlsx", "--sheet", "S", "2", "1"],
      "b.xlsx POST /api/freeze {\"sheet\":\"S\",\"freeze\":{\"rows\":2,\"cols\":1}}",
    ),
    (
      ["freeze", "b.xlsx", "0", "2"],
      "b.xlsx POST /api/freeze {\"sheet\":\"First\",\"freeze\":{\"rows\":0,\"cols\":2}}",
    ),
    (
      ["freeze", "b.xlsx", "--clear"],
      "b.xlsx POST /api/freeze {\"sheet\":\"First\",\"freeze\":null}",
    ),
    (
      ["format", "b.xlsx", "a1:b2", "--bold"],
      "b.xlsx POST /api/format {\"sheet\":\"First\",\"range\":\"A1:B2\",\"bold\":true}",
    ),
    (
      [
        "format", "b.xlsx", "--sheet", "S", "C3", "--num-fmt", "0.00", "--no-bold",
        "--fill", "#ff8800", "--align", "center",
      ],
      "b.xlsx POST /api/format {\"sheet\":\"S\",\"range\":\"C3\",\"num_fmt\":\"0.00\",\"bold\":false,\"fill\":\"#FF8800\",\"align\":\"center\"}",
    ),
    (
      ["format", "b.xlsx", "A1", "--valign", "center"],
      "b.xlsx POST /api/format {\"sheet\":\"First\",\"range\":\"A1\",\"valign\":\"center\"}",
    ),
    (
      ["format", "b.xlsx", "A1", "--wrap"],
      "b.xlsx POST /api/format {\"sheet\":\"First\",\"range\":\"A1\",\"wrap\":true}",
    ),
    (
      ["format", "b.xlsx", "A1", "--no-wrap"],
      "b.xlsx POST /api/format {\"sheet\":\"First\",\"range\":\"A1\",\"wrap\":false}",
    ),
    (
      ["format", "b.xlsx", "A1", "--color", "#0563c1", "--underline"],
      "b.xlsx POST /api/format {\"sheet\":\"First\",\"range\":\"A1\",\"color\":\"#0563C1\",\"underline\":true}",
    ),
    (
      ["format", "b.xlsx", "A1", "--color", "none", "--no-underline"],
      "b.xlsx POST /api/format {\"sheet\":\"First\",\"range\":\"A1\",\"color\":\"none\",\"underline\":false}",
    ),
    (
      ["format", "b.xlsx", "B2:A1", "--fill", "none"],
      "b.xlsx POST /api/format {\"sheet\":\"First\",\"range\":\"A1:B2\",\"fill\":\"none\"}",
    ),
    (
      ["format", "b.xlsx", "B2:C3", "--border", "outside", "--line", "medium"],
      "b.xlsx POST /api/format {\"sheet\":\"First\",\"range\":\"B2:C3\",\"border\":\"outside\",\"line\":\"medium\"}",
    ),
    (
      ["format", "b.xlsx", "A1", "--border", "none", "--bold"],
      "b.xlsx POST /api/format {\"sheet\":\"First\",\"range\":\"A1\",\"border\":\"none\",\"line\":\"thin\",\"bold\":true}",
    ),
    // 罫線の色は大文字の #RRGGBB で送る。none は自動の色で、省いたときと同じく送らない
    (
      [
        "format", "b.xlsx", "A8:J8", "--fill", "#F2F2F2", "--border", "all", "--border-color",
        "#d9d9d9",
      ],
      "b.xlsx POST /api/format {\"sheet\":\"First\",\"range\":\"A8:J8\",\"border\":\"all\",\"line\":\"thin\",\"border_color\":\"#D9D9D9\",\"fill\":\"#F2F2F2\"}",
    ),
    (
      ["format", "b.xlsx", "A1", "--border", "bottom", "--border-color", "none"],
      "b.xlsx POST /api/format {\"sheet\":\"First\",\"range\":\"A1\",\"border\":\"bottom\",\"line\":\"thin\"}",
    ), // --sheet を省いた fix は全部のシートを直すので、最初のシートで埋めない
    (
      ["fix", "b.xlsx", "--rule", "number-as-text,padding-spaces"],
      "b.xlsx POST /api/fix {\"rules\":[\"number-as-text\",\"padding-spaces\"],\"dry_run\":false,\"max_col_chars\":30,\"height_slack\":1}",
    ),
    (
      [
        "fix", "b.xlsx", "--sheet", "S", "--rule", "heavy-borders", "--range", "a1:c3",
        "--dry-run",
      ],
      "b.xlsx POST /api/fix {\"rules\":[\"heavy-borders\"],\"dry_run\":true,\"sheet\":\"S\",\"range\":\"A1:C3\",\"max_col_chars\":30,\"height_slack\":1}",
    ),
    (
      [
        "fix", "b.xlsx", "--rule", "column-too-wide,row-height-off", "--max-col-chars",
        "10",
      ],
      "b.xlsx POST /api/fix {\"rules\":[\"column-too-wide\",\"row-height-off\"],\"dry_run\":false,\"max_col_chars\":10,\"height_slack\":1}",
    ),
  ]
  for c in ok {
    let cmd = remote_args(c.0)
    let (route, body) = remote_request(cmd.op, {
      sheets: ["First", "Second"],
      date_system: Date1900,
      today: 46024,
      build: None,
    }).unwrap()
    let m = match route.verb() {
      Get => "GET"
      Post => "POST"
    }
    let path = route.path()
    let b = match body {
      Some(j) => j.stringify()
      None => "-"
    }
    assert_eq("\{cmd.path} \{m} \{path} \{b}", c.1, msg=c.0.join(" "))
  }
}

///|
test "parse_remote: 引数の誤りを断る" {
  let bad : Array[Array[String]] = [
    ["format", "b", "A1", "--border", "box"],
    // replace は範囲、探す語、置き換える語の 3 つが要り、空の探す語と同じ語を断る
    ["replace", "b", "A1", "x"],
    ["replace", "b", "A1", "x", "y", "z"],
    ["replace", "b", "x", "a", "b"],
    ["replace", "b", "A1", "", "b"],
    ["replace", "b", "A1", "a", "a"],
    ["replace", "b", "A1", "a", "b", "--nope"],
    // fix は --rule が要り、直せない規則と知らない規則、--sheet の無い --range、--profile を断る
    ["fix", "b"],
    ["fix", "b", "--rule", "omits-adjacent"],
    ["fix", "b", "--rule", "too-many-lines"],
    // too-many-lines は直さないので、fix に --max-lines の使い道は無い
    ["fix", "b", "--rule", "column-too-wide", "--max-lines", "3"],
    ["fix", "b", "--rule", "column-too-wide", "--max-col-chars", "0"],
    ["fix", "b", "--rule", "no-such-rule"],
    ["fix", "b", "--rule", "heavy-borders", "--range", "A1:B2"],
    ["fix", "b", "--rule", "heavy-borders", "--profile", "report"],
    ["fix", "b", "--rule", "heavy-borders", "--range", "x", "--sheet", "S"],
    ["format", "b", "A1", "--border", "all", "--line", "thick"],
    ["format", "b", "A1", "--line", "thin"],
    ["format", "b", "A1", "--bold", "--border-color", "#D9D9D9"],
    ["format", "b", "A1", "--border", "all", "--border-color", "#D9D9D"],
    ["format", "b", "A1", "--border", "none", "--border-color", "#D9D9D9"],
    ["set", "b"],
    ["set", "b", "A1"],
    ["set", "b", "A1", "x", "y"],
    ["set", "b", "--x", "A1", "1"],
    ["set", "b", "ZZZ", "1"],
    ["changes", "b", "c"],
    ["save", "b", "--clear"],
    ["rename-book", "b"],
    ["rename-book", "b", "c.xlsx", "d.xlsx"],
    // --key と --column は両方そろえ、番地と一緒に書かない
    ["set", "b", "--key", "ID=1", "x"],
    ["set", "b", "--column", "担当", "x"],
    ["set", "b", "--key", "ID=1", "--column", "担当", "A1", "x"],
    ["set", "b", "--key", "ID", "--column", "担当", "x"],
    ["set", "b", "--key", "=1", "--column", "担当", "x"],
    ["set", "b", "--header-rows", "1", "A1", "x"],
    ["delete-cf", "b"],
    ["delete-validation", "b", "--index", "+1"],
    ["delete-cf", "b", "--priority", "0"],
    ["set-cf", "b", "--index", "1", "{}"],
    ["set-cf", "b", "{}", "x"],
    ["set-cf", "b", "{"],
    ["set-validation", "b", "[1]"],
    ["insert-rows", "b"],
    ["insert-rows", "b", "0"],
    ["delete-rows", "b", "1", "0"],
    ["delete-rows", "b", "1", "2", "3"],
    // 列は列の文字で書く
    ["insert-cols", "b", "3"],
    ["insert-cols", "b", "C1"],
    ["insert-cols", "b", "XFE"],
    ["delete-cols", "b", "A", "0"],
    ["insert-cells", "b", "A3:B4"],
    ["insert-cells", "b", "A3:B4", "--shift", "up"],
    ["delete-cells", "b", "A3:B4", "--shift", "down"],
    // --drop-comments は削除だけ
    ["insert-rows", "b", "3", "--drop-comments"],
    ["insert-cells", "b", "A3", "--shift", "down", "--drop-comments"],
    ["delete-sheet", "b", "First", "--drop-comments"],
    ["delete-rows", "b", "3", "--drop-comments=yes"],
    ["insert-cells", "b", "A3:", "--shift", "down"],
    ["insert-cells", "b", "--shift", "down"],
    ["add-sheet", "b"],
    ["rename-sheet", "b", "First"],
    ["delete-sheet", "b", "First", "x"],
    ["move-sheet", "b", "First"],
    ["move-sheet", "b", "First", "0"],
    ["move-sheet", "b", "First", "-1"],
    ["move-sheet", "b", "First", "1.5"],
    ["move-sheet", "b", "First", "x"],
    ["move-sheet", "b", "First", "1", "2"],
    ["move", "b", "A1"],
    ["move", "b", "A1:", "C3"],
    ["move", "b", "A1", "C3", "x"],
    ["sort", "b", "A1:D20"],
    ["sort", "b", "A1:D20", "--key", "B:up"],
    ["sort", "b", "--key", "B"],
    ["sort", "b", "A1:", "--key", "B"],
    ["sort", "b", "A1:D20", "x", "--key", "B"],
    ["sort", "b", "A1:D20", "--key", "1"],
    ["merge", "b"],
    ["merge", "b", "B2:"],
    ["unmerge", "b", "A1:B2", "x"],
    ["row-height", "b", "3"],
    ["row-height", "b", "0", "10"],
    ["row-height", "b", "5:3", "10"],
    ["row-height", "b", "C", "10"],
    ["row-height", "b", "3", "1e3"],
    ["row-height", "b", "3", "-1"],
    ["row-height", "b", "3", "wide"],
    ["col-width", "b", "3", "10"],
    ["col-width", "b", "D:B", "10"],
    ["col-width", "b", "B", "10", "x"],
    ["hide-rows", "b"],
    ["hide-rows", "b", "0"],
    ["hide-rows", "b", "5:3"],
    ["hide-rows", "b", "C"],
    ["hide-rows", "b", "3", "x"],
    ["show-cols", "b", "3"],
    ["hide-cols", "b", "D:B"],
    ["filter", "b"],
    ["filter", "b", "{"],
    ["filter", "b", "null"],
    ["filter", "b", "--clear", "{\"range\":\"A1:C9\"}"],
    [
      "filter", "b", "{\"range\":\"A1:C9\",\"columns\":[{\"col\":\"D\",\"values\":[\"x\"]}]}",
    ],
    [
      "filter", "b", "{\"range\":\"A1:C9\",\"columns\":[{\"col\":\"B\",\"kept\":true}]}",
    ],
    ["freeze", "b"],
    ["freeze", "b", "0"],
    ["freeze", "b", "0", "0"],
    ["freeze", "b", "-1"],
    ["freeze", "b", "x"],
    ["freeze", "b", "--clear", "2"],
    ["freeze", "b", "1", "2", "3"],
    ["format", "b", "--bold"],
    ["format", "b", "ZZZ", "--bold"],
    ["format", "b", "A1", "--bold", "--no-bold"],
    ["format", "b", "A1", "--wrap", "--no-wrap"],
    ["format", "b", "A1", "--fill"],
    ["format", "b", "A1", "--fill", "red"],
    ["format", "b", "A1", "--color", "blue"],
    ["format", "b", "A1", "--color", "#FFF"],
    ["format", "b", "A1", "--color"],
    ["format", "b", "A1", "--underline", "--no-underline"],
    ["format", "b", "A1", "--align", "middle"],
    ["format", "b", "A1", "--valign", "justify"],
    ["format", "b", "A1", "--valign"],
    ["format", "b", "A1"],
  ]
  for args in bad {
    let r = Ok(remote_args(args)) catch { e => Err(e) }
    assert_true(r is Err(UsageError(_)), msg=args.join(" "))
  }
}

///|
test "remote_request: シートの無いブックへ --sheet を省いた set は断る" {
  let cmd = remote_args(["set", "b.xlsx", "A1", "1"])
  assert_true(
    remote_request(cmd.op, {
      sheets: [],
      date_system: Date1900,
      today: 46024,
      build: None,
    })
    is Err(_),
  )
}

///|
test "remote_request: 1904 年基準のブックへは、日付を 1904 年基準で送り、日付の形式を添える" {
  let cmd = remote_args(["set", "b.xlsx", "A1", "2026/1/2"])
  let (_, body) = remote_request(cmd.op, {
    sheets: ["S"],
    date_system: Date1904,
    today: 46024,
    build: None,
  }).unwrap()
  assert_eq(
    body.unwrap().stringify(),
    "{\"sheet\":\"S\",\"cells\":[{\"at\":\"A1\",\"value\":44562,\"num_fmt\":14}]}",
  )
}

///|
test "check_server: 渡したブックを開いているサーバーだけを通し、返事を読めなければ断る" {
  let book = (path : String?) => {
    @view.BookReply::{
      file: "b.xlsx",
      path,
      sheets: [{ name: "S1", hidden: false, }, { name: "S2", hidden: true, }],
      circular: [],
      active: None,
      version: 0,
      saved_version: 0,
      agent_writes: 0,
      date1904: false,
      today: 46024,
      can_format: true,
      build: None,
    }.to_json()
  }
  assert_eq(
    check_server(book(Some("/w/b.xlsx")), "/w/b.xlsx")
    .map(b => (b.sheets, b.today))
    .map_err(no => no.message()),
    Ok((["S1", "S2"], 46024)),
  )
  assert_eq(
    check_server(
      book(Some("/w/b.xlsx")),
      @local.absolute_path("/w", "./b.xlsx"),
    )
    .map(b => b.sheets)
    .map_err(no => no.message()),
    Ok(["S1", "S2"]),
  )
  let without_today = match book(Some("/w/b.xlsx")) {
    Object(o) => {
      let o = o.copy()
      o.remove("today")
      Json::object(o)
    }
    j => j
  }
  // (名前, 返事, 読めない返事か)
  let refused : Array[(String, Json, Bool)] = [
    ("別のブック", book(Some("/w/c.xlsx")), false),
    ("--demo", book(None), false),
    ("オブジェクトでない", Json::string("x"), true),
    ("today が無い", without_today, true),
  ]
  for c in refused {
    let got = match check_server(c.1, "/w/b.xlsx") {
      Ok(_) => None
      Err(Absent(_)) => Some(false)
      Err(Refused(_)) => Some(true)
    }
    assert_eq(got, Some(c.2), msg=c.0)
  }
}

///|
/// replace の返事の JSON。replaced と skipped は項目の JSON の文字。
fn replace_reply(
  dry_run : Bool,
  replaced : Array[String],
  skipped : Array[String],
) -> String {
  "{\"version\":1,\"sheet\":\"S\",\"written\":[],\"cells\":[],\"circular\":[],\"dry_run\":\{dry_run},\"matched\":0,\"replacements\":0,\"replaced\":[\{replaced.join(",")}],\"skipped\":[\{skipped.join(",")}]}"
}

///|
test "exit_code: 2xx でないか、書けなかったセルがあれば 1。fix は skipped でなく failed があれば 1、replace は置き換えが無いか書けなかったセルがあれば 1" {
  let one = "{\"at\":\"A1\",\"before\":\"a\",\"after\":\"b\",\"count\":1}"
  let kept = "{\"at\":\"B1\",\"why\":\"formula\",\"now\":{\"formula\":\"A1\"}}"
  let merged = "{\"at\":\"B6\",\"why\":\"merged\",\"now\":{\"value\":\"a\"},\"merge\":\"A6:B6\"}"
  let cases : Array[(@view.Route, Int32, String, Int32)] = [
    (Set, 200, "{\"skipped\":[]}", 0),
    (Set, 200, "{\"skipped\":[{\"at\":\"A1\"}]}", 1),
    (Set, 200, "{\"changes\":[]}", 0),
    (Set, 400, "{\"error\":\"x\"}", 1),
    (Set, 404, "{\"error\":\"x\"}", 1),
    (Set, 501, "{\"error\":\"x\"}", 1),
    (Fix, 200, "{\"fixed\":[],\"skipped\":[{\"at\":\"A1\"}],\"failed\":[]}", 0),
    (Fix, 200, "{\"fixed\":[],\"skipped\":[],\"failed\":[{\"at\":\"A1\"}]}", 1),
    (Fix, 409, "{\"error\":\"x\"}", 1),
    // replace は、置き換えたセルが無いか、set が書けなかったセルがあれば 1。置き換えないと決めたセル（式など）だけなら 0。
    // dry_run の返事も同じ
    (Replace, 200, replace_reply(false, [one], []), 0),
    (Replace, 200, replace_reply(true, [one], []), 0),
    (Replace, 200, replace_reply(false, [], []), 1),
    (Replace, 200, replace_reply(false, [], [kept]), 1),
    (Replace, 200, replace_reply(false, [one], [kept]), 0),
    (Replace, 200, replace_reply(false, [one], [merged]), 1),
    (Replace, 200, "{\"replaced\":[]}", 1),
    (Replace, 400, "{\"error\":\"x\"}", 1),
  ]
  for c in cases {
    assert_eq(exit_code(c.0, c.1, @json.parse(c.2)), c.3, msg=c.2)
  }
}

///|
test "today_mismatch: --today はサーバーの今日と同じときだけ通る" {
  // (名前, check_server が /api/book から読んだ today, --today, 断るか)
  let cases : Array[(String, Int32, Int32?, Bool)] = [
    ("--today を省けば通る", 46440, None, false),
    ("同じ日", 46440, Some(46440), false),
    ("違う日", 46441, Some(46440), true),
  ]
  for c in cases {
    assert_eq(today_mismatch(c.1, c.2) is Some(_), c.3, msg=c.0)
  }
  assert_eq(
    today_mismatch(46441, Some(46440)),
    Some(
      "xcel-serve は TODAY() を 2027-02-23 で計算している。--today を外すか、XCEL_TODAY=yyyy-mm-dd を付けて xcel-serve を起動し直す",
    ),
  )
}

///|
test "read_exit: 断った返事は標準エラーに出して 1、循環を見つけた check は標準出力に出して 1" {
  let read : @view.ReadQuery = Read(
    sheet=None,
    range=None,
    with_empty_formulas=false,
    with_format=false,
  )
  let found : Json = { "circular": [{ "sheet": "S", "at": "A1" }] }
  // (名前, 問い, 状態, 返事, 終了コードと標準エラーに出すか)
  let cases : Array[(String, @view.ReadQuery, Int32, Json, (Int32, Bool))] = [
    ("読めた", read, 200, { "cells": [] }, (0, false)),
    ("断った", read, 400, { "error": "no sheet named X" }, (1, true)),
    (
      "check が循環を見つけた",
      Check(options=@view.CheckOptions::default()),
      200,
      found,
      (1, false),
    ),
    (
      "check で循環が無い",
      Check(options=@view.CheckOptions::default()),
      200,
      { "circular": [] },
      (0, false),
    ),
    (
      "断った check",
      Check(options=@view.CheckOptions::default()),
      400,
      found,
      (1, true),
    ),
  ]
  for c in cases {
    assert_eq(read_exit(c.1, c.2, c.3), c.4, msg=c.0)
  }
}

///|
test "remote_request: 年を省いた日付をサーバーの today の年にし、d-mmm の形式を添える" {
  let cmd = remote_args(["set", "b.xlsx", "A1", "1/5"])
  // 46024 は 2026/1/2
  assert_eq(
    remote_request(cmd.op, {
      sheets: ["S"],
      date_system: Date1900,
      today: 46024,
      build: None,
    }).unwrap().1
    .unwrap()
    .stringify(),
    "{\"sheet\":\"S\",\"cells\":[{\"at\":\"A1\",\"value\":46027,\"num_fmt\":16}]}",
  )
}

///|
test "parse_remote: set --cells は複数のセルを 1 本の POST /api/set にする（標準入力の JSON も同じ）" {
  let two = "{\"B2\":\"'12\",\"a1\":\"=B1\"}"
  let two_body = "{\"sheet\":\"S\",\"cells\":[{\"at\":\"A1\",\"formula\":\"B1\"},{\"at\":\"B2\",\"value\":\"12\"}]}"
  // (引数, 標準入力, 本文)
  let cases : Array[(Array[String], String?, String)] = [
    (["set", "b.xlsx", "--sheet", "S", "--cells", two], None, two_body),
    (["set", "b.xlsx", "--sheet", "S", "--cells", "-"], Some(two), two_body),
    (["set", "b.xlsx", "--sheet=S", "--cells=-"], Some(two), two_body),
    (
      ["set", "b.xlsx", "--cells", "{\"C3\":\"\"}"],
      None,
      "{\"sheet\":\"First\",\"cells\":[{\"at\":\"C3\",\"value\":null}]}",
    ),
  ]
  for c in cases {
    let cmd = remote_args(c.0, stdin?=c.1)
    let (route, body) = remote_request(cmd.op, {
      sheets: ["First"],
      date_system: Date1900,
      today: 46024,
      build: None,
    }).unwrap()
    assert_eq(route, Set, msg=c.0.join(" "))
    assert_eq(body.unwrap().stringify(), c.2, msg=c.0.join(" "))
  }
  // 上限ちょうどは通る
  let max = Map::from_array(
    Array::makei(SET_CELLS_MAX, i => ("A\{i + 1}", Json::string("1"))),
  )
  let cmd = remote_args([
    "set",
    "b.xlsx",
    "--cells",
    Json::object(max).stringify(),
  ])
  guard cmd.op is OnSheet(write=Set(Cells(cells)), ..) else { abort("cells") }
  assert_eq(cells.length(), SET_CELLS_MAX)
}

///|
test "parse_remote: set --cells の誤りは送らずに断る" {
  let over = Map::from_array(
    Array::makei(SET_CELLS_MAX + 1, i => ("A\{i + 1}", Json::string("1"))),
  )
  // (引数, 標準入力)
  let cases : Array[(Array[String], String?)] = [
    (["set", "b", "--cells", "{\"A0\":\"1\"}"], None),
    (["set", "b", "--cells", "{}"], None),
    (["set", "b", "--cells", "[]"], None),
    (["set", "b", "--cells", "{"], None),
    (["set", "b", "--cells", "{\"A1\":1}"], None),
    (["set", "b", "--cells", "{\"a1\":\"1\",\"A1\":\"2\"}"], None),
    (["set", "b", "--cells", Json::object(over).stringify()], None),
    (["set", "b", "--cells", "{\"A1\":\"1\"}", "A1", "1"], None),
    (["set", "b", "--cells", "{\"A1\":\"1\"}", "--key", "ID=1"], None),
    (
      [
        "set", "b", "--cells", "{\"A1\":\"1\"}", "--key", "ID=1", "--column", "x",
      ],
      None,
    ),
    (["set", "b", "--cells", "{\"A1\":\"1\"}", "--header-rows", "1"], None),
    (["set", "b", "--cells", "-"], Some("[1]")),
  ]
  for c in cases {
    let r = Ok(remote_args(c.0, stdin?=c.1)) catch { e => Err(e) }
    assert_true(r is Err(UsageError(_)), msg=c.0.join(" "))
  }
}

///|
test "remote_request: 1904 年基準のブックへは、--cells の日付のセルだけを 1904 年基準で送る" {
  let cmd = remote_args([
    "set", "b.xlsx", "--cells", "{\"A1\":\"2026/1/2\",\"B1\":\"5\"}",
  ])
  let (_, body) = remote_request(cmd.op, {
    sheets: ["S"],
    date_system: Date1904,
    today: 46024,
    build: None,
  }).unwrap()
  assert_eq(
    body.unwrap().stringify(),
    "{\"sheet\":\"S\",\"cells\":[{\"at\":\"A1\",\"value\":44562,\"num_fmt\":14},{\"at\":\"B1\",\"value\":5}]}",
  )
}

///|
test "parse_remote: set の --cells - のときだけ、標準入力を待つ形（CellsFromStdin）にする" {
  // (引数, 標準入力を読むか)
  let cases : Array[(Array[String], Bool)] = [
    (["set", "b", "--cells", "-"], true),
    (["set", "b", "--cells=-"], true),
    (["set", "b", "--cells", "{\"A1\":\"1\"}"], false),
    (["set", "b", "A1", "-"], false),
  ]
  for c in cases {
    let r = parse_remote(c.0[0], c.0[1:].to_owned())
    assert_eq(r is CellsFromStdin(..), c.1, msg=c.0.join(" "))
  }
}

///|
/// サーバーを通すコマンドとして解釈する（parse_cli が Remote に渡すもの）。stdin を渡せば、main と同じく
/// `--cells -` の書く先をその JSON にする。
fn remote_args(
  args : Array[String],
  stdin? : String,
) -> RemoteCommand raise UsageError {
  match (parse_cli(args), stdin) {
    (Remote(Ready(cmd)), None) => cmd
    (Remote(CellsFromStdin(path~, sheet~)), Some(text)) =>
      stdin_set(path, sheet, @utf8.encode(text))
    _ =>
      abort(
        "サーバーを通すコマンドと標準入力が合わない: " +
        args.join(" "),
      )
  }
}

///|
test "stdin_set: 標準入力は UTF-8 で読み、読めなければ断る（壊れたバイトを U+FFFD にして送らない）" {
  // (標準入力, 読めるか)
  let cases : Array[(Bytes, Bool)] = [
    (@utf8.encode("{\"A1\":\"値\"}"), true),
    (b"{\"A1\":\"\xff\"}", false),
    (b"{\"A1\":\"\xe5\x80\"}", false),
    // 先頭の BOM は落とす
    (b"\xef\xbb\xbf{\"A1\":\"1\"}", true),
  ]
  for c in cases {
    let r = Ok(stdin_set("b.xlsx", None, c.0)) catch { e => Err(e) }
    assert_eq(r is Ok(_), c.1, msg=@debug.to_string(c.0))
  }
  // 誤りの文で、UTF-8 でないことと空であることを言い分ける
  let msgs : Array[(Bytes, String)] = [
    (b"\xff", "--cells -: 標準入力を UTF-8 で読めない"),
    (b"", "--cells が空"),
    (b" \n", "--cells が空"),
  ]
  for c in msgs {
    let m = try stdin_set("b.xlsx", None, c.0) |> ignore catch {
      UsageError(m) => m
    } noraise {
      _ => "通った"
    }
    assert_eq(m, c.1)
  }
}

///|
test "json_error_at: 標準ライブラリの JSON の誤りの文から、位置と種類だけを出す（打った字を入れない）" {
  // (入力, 文)。MoonBit を上げて誤りの文の形が変わると、ここが落ちる
  let cases : Array[(String, String)] = [
    ("{\"a\": 秘}", "1 行 7 字めに読めない字"),
    ("{\n \"a\": x}", "2 行 7 字めに読めない字"),
    ("{\"a\":", "途中で終わっている"),
  ]
  for c in cases {
    let got = try {
      @json.parse(c.0) |> ignore
      "通った"
    } catch {
      e => json_error_at(e)
    }
    assert_eq((c.0, got), (c.0, c.1))
  }
}

///|
test "parse_remote: format の --color と --fill の誤りを日本語で断る" {
  // --border-color は本文の欄の名前で断る。文は src/view の format_test が照らし、ここは引数の誤りの表が断ることだけを見る
  // (引数, 断りの文)
  let cases : Array[(Array[String], String)] = [
    (
      ["format", "b", "A1", "--color", "red"],
      "--color は #RRGGBB か none: red",
    ),
    (
      ["format", "b", "A1", "--fill", "#FFF"],
      "--fill は #RRGGBB か none: #FFF",
    ),
  ]
  for c in cases {
    let msg = try remote_args(c.0) catch {
      UsageError(m) => m
    } noraise {
      _ => fail("断らなかった: " + c.0.join(" "))
    }
    assert_eq(msg, c.1, msg=c.0.join(" "))
  }
}

///|
test "lookup_port: 2 つが開いていれば読むコマンドも断り（Refused）、無ければ Absent。文に 2 つのポートか、開いているブックとポートの一覧を入れる" {
  let want = "/w/a.xlsx"
  let a : @local.RunningServer = { port: 4850, pid: 1, book: Some(want), }
  let a2 : @local.RunningServer = { port: 4852, pid: 2, book: Some(want), }
  let b : @local.RunningServer = {
    port: 4851,
    pid: 3,
    book: Some("/w/b.xlsx"),
  }
  let demo : @local.RunningServer = { port: 4853, pid: 4, book: None, }
  let far : @local.RunningServer = {
    port: 4854,
    pid: 5,
    book: Some("/x/客先.xlsx"),
  }
  // (説明, 探した結果, 期待の文。先頭の [断る] は Refused、[無い] は Absent)
  let cases : Array[(String, @local.ServerLookup, String)] = [
    (
      "2 つが開いている",
      Duplicated([a, a2]),
      "[断る] /w/a.xlsx を 2 台の xcel-serve（ポート 4850、4852）が開いている。どれに書くかを決められないので、1 台を残して止めてから打つ",
    ),
    (
      "同じフォルダのほかのブックだけ",
      Missing([b]),
      "[無い] /w/a.xlsx を開いている xcel-serve が無い。同じフォルダで開いているのは b.xlsx（ポート 4851）。xcel-serve /w/a.xlsx を起動してから打つ",
    ),
    (
      "同じフォルダのブックと、ほかのフォルダのブックと --demo",
      Missing([far, b, demo]),
      "[無い] /w/a.xlsx を開いている xcel-serve が無い。同じフォルダで開いているのは b.xlsx（ポート 4851）。ほかに 2 台が動いている。xcel-serve /w/a.xlsx を起動してから打つ",
    ),
    (
      "ほかのフォルダのブックと --demo だけ",
      Missing([far, demo]),
      "[無い] /w/a.xlsx を開いている xcel-serve が無い。動いている 2 台は、ほかのフォルダのブックか --demo か前の版を開いている。xcel-serve /w/a.xlsx を起動してから打つ",
    ),
    (
      "動いていない",
      Missing([]),
      "[無い] xcel-serve が動いていない。xcel-serve /w/a.xlsx を起動してから打つ",
    ),
  ]
  for c in cases {
    let got = match lookup_port(want, c.1) {
      Ok(p) => "ポート \{p}"
      Err(Refused(m)) => "[断る] " + m
      Err(Absent(m)) => "[無い] " + m
    }
    assert_eq(got, c.2, msg=c.0)
  }
  assert_true(lookup_port(want, Found(a)) is Ok(4850))
}

///|
test "env_port: XCEL_PORT が読めなければ、ファイルへ逃げる Absent でなく、読むコマンドも断る Refused" {
  assert_true(
    env_port(Err("XCEL_PORT は…")) is Err(Refused("XCEL_PORT は…")),
  )
}

///|
test "asked_port: 見つからず読めない返事のサーバーがあれば断り、見つかるか読めない返事が無ければ lookup_port のまま" {
  let want = "/w/a.xlsx"
  let a : @local.RunningServer = { port: 4850, pid: 1, book: Some(want), }
  let b : @local.RunningServer = {
    port: 4851,
    pid: 2,
    book: Some("/w/b.xlsx"),
  }
  // (説明, 聞いた結果, 期待。Ok はポート、Err は NoServer の種類)
  let cases : Array[(String, @local.AskedServers, Result[Int32, String])] = [
    ("見つかる", { servers: [b, a], unreadable: [], }, Ok(4850)),
    // 見つかれば、ほかに読めない返事のサーバーがあってもつなぐ
    (
      "見つかり、読めない返事もある",
      { servers: [a, b], unreadable: [4851], },
      Ok(4850),
    ),
    ("見つからない", { servers: [b], unreadable: [], }, Err("Absent")),
    (
      "見つからず、読めない返事がある",
      { servers: [b], unreadable: [4851], },
      Err("Refused"),
    ),
    (
      "2 つが開いている",
      { servers: [a, { ..a, port: 4852, }], unreadable: [], },
      Err("Refused"),
    ),
  ]
  for c in cases {
    let got = asked_port(want, c.1).map_err(no => {
      match no {
        Absent(_) => "Absent"
        Refused(_) => "Refused"
      }
    })
    assert_eq(got, c.2, msg=c.0)
  }
}

///|
test "other_book: ほかのサーバーのブックは、同じフォルダならファイル名を見せ、ほかのフォルダなら見せない" {
  // (説明, ほかのブック, 期待)
  let cases : Array[(String, String, String?)] = [
    ("同じフォルダ", "/w/b.xlsx", Some("b.xlsx")),
    ("下のフォルダ", "/w/sub/b.xlsx", None),
    ("上のフォルダ", "/b.xlsx", None),
    ("名前の頭が同じフォルダ", "/w2/b.xlsx", None),
  ]
  for c in cases {
    assert_eq(other_book("/w/a.xlsx", c.1), c.2, msg=c.0)
  }
}

///|
test "check_server: XCEL_PORT のサーバーが別のブックを開いていれば、ほかのフォルダのパスを文に出さない" {
  let book = (path : String) => {
    @view.BookReply::{
      path: Some(path),
      file: "",
      sheets: [],
      circular: [],
      active: None,
      version: 0,
      saved_version: 0,
      agent_writes: 0,
      date1904: false,
      today: 0,
      can_format: true,
      build: None,
    }.to_json()
  }
  // (説明, サーバーのブック, 期待の文)
  let cases : Array[(String, String, String)] = [
    (
      "同じフォルダ", "/w/c.xlsx", "動いている xcel-serve は別のブック（同じフォルダの c.xlsx）を開いている。xcel-serve /w/b.xlsx を起動してから打つ",
    ),
    (
      "ほかのフォルダ", "/x/客先.xlsx", "動いている xcel-serve はほかのフォルダのブックを開いている。xcel-serve /w/b.xlsx を起動してから打つ",
    ),
  ]
  for c in cases {
    let got = match check_server(book(c.1), "/w/b.xlsx") {
      Ok(_) => "ok"
      Err(no) => no.message()
    }
    assert_eq(got, c.2, msg=c.0)
  }
}

///|
test "build_mismatch: 印が組の xcel-serve と同じときだけ通し、名乗らないサーバーと組を読めないときも違うとする" {
  // (名前, サーバーの印, 組の印, 違う訳に入る語)
  let cases : Array[(String, String?, Result[String, String], String?)] = [
    ("同じ印", Some("aaaa"), Ok("aaaa"), None),
    ("違う印", Some("aaaa"), Ok("bbbb"), Some("違うビルド")),
    (
      "名乗らない前の版",
      None,
      Ok("bbbb"),
      Some("名乗らない前の版"),
    ),
    (
      "組を読めない",
      Some("aaaa"),
      Err("/x/xcel-serve"),
      Some("/x/xcel-serve"),
    ),
    (
      "名乗らず組も読めない",
      None,
      Err("/x/xcel-serve"),
      Some("比べられない"),
    ),
  ]
  for c in cases {
    let got = build_mismatch(4860, c.1, c.2)
    match (got, c.3) {
      (None, None) => ()
      (Some(m), Some(word)) => {
        assert_true(m.contains(word), msg="\{c.0}: \{m}")
        assert_true(m.contains("4860"), msg="\{c.0}: \{m}")
      }
      _ => fail("\{c.0}: \{got.unwrap_or("None")}")
    }
  }
}

///|
test "allowed_on_other_build: 違うビルドのサーバーに送るのは、保存と読むだけの操作" {
  // (引数, 送ってよいか)
  let cases : Array[(Array[String], Bool)] = [
    (["save", "b.xlsx"], true),
    (["comments", "b.xlsx"], true),
    (["changes", "b.xlsx"], true),
    (["changes", "b.xlsx", "--clear"], false),
    (["delete-rows", "b.xlsx", "--sheet", "S", "15", "1"], false),
    (["set", "b.xlsx", "--sheet", "S", "A1", "1"], false),
    (["reply", "b.xlsx", "c1", "ok"], false),
    (["resolve", "b.xlsx", "c1"], false),
  ]
  for c in cases {
    let name = c.0.join(" ")
    guard parse_cli(c.0) is Remote(Ready(cmd)) else {
      fail("\{name}: 送る要求にならない")
    }
    let op = cmd.op
    assert_eq(op.allowed_on_other_build(), c.1, msg=name)
  }
}
