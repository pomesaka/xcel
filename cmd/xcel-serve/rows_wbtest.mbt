///|
/// 行の編集を送る。kind は insert か delete。
fn send_rows(
  s : State,
  e : Edits,
  cs : @comment.Comments,
  kind : String,
  body : String,
) -> (Int32, Json, Bool) {
  handle_rows(s, e, cs, kind, body)
}

///|
test "行の編集は、セルと式をずらし、版を上げ、返事に編集と値の変わった数を書く" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let (status, reply, changed) = send_rows(
    s, e, cs, "insert", "{\"sheet\":\"zeta\",\"at\":0,\"count\":2}",
  )
  assert_eq(status, 200)
  assert_true(changed)
  assert_eq(reply, {
    "version": 1,
    "sheet": "Zeta",
    "edit": { "kind": "insert", "at": 0, "count": 2 },
    "changed": 0,
    "comments_removed": [],
  })
  assert_eq(entry_at(s, "Zeta", "A3"), Value(Number(1.0)))
  assert_eq(entry_at(s, "Zeta", "B3"), Formula("A3+1"))
  assert_eq(entry_at(s, "Alpha", "A1"), Formula("Zeta!A3*10"))
  assert_eq(e.rows_version, 1)
}

///|
test "読んだ版の後に行の編集があった書き込みは 409 で断り、後の版か版の無い書き込みは通す" {
  // (書き込みの base, 状態の番号)
  let cases : Array[(String, Int32)] = [
    (",\"base\":0", 409),
    (",\"base\":1", 409),
    (",\"base\":2", 200),
    ("", 200),
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    let cs = @comment.Comments::new()
    // 版 1 は書き込み、版 2 は行の挿入
    assert_eq(
      send(s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A5\",\"value\":1}]}").0,
      200,
    )
    assert_eq(
      send_rows(s, e, cs, "insert", "{\"sheet\":\"Zeta\",\"at\":0}").0,
      200,
    )
    let body = "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A9\",\"value\":2}]\{c.0}}"
    assert_eq(send(s, e, body).0, c.1, msg=c.0)
    // 行の編集も同じ決まりで断る
    let rows = "{\"sheet\":\"Zeta\",\"at\":3\{c.0}}"
    assert_eq(send_rows(s, e, cs, "delete", rows).0, c.1, msg="rows " + c.0)
  }
}

///|
test "断る行の編集は、ブックも版も記録も変えない" {
  // (kind, 本文, 状態の番号)
  let cases : Array[(String, String, Int32)] = [
    // 配列数式 C1:C2 の一部だけを消す
    ("delete", "{\"sheet\":\"Zeta\",\"at\":1}", 409),
    ("insert", "{\"sheet\":\"Nope\",\"at\":1}", 404),
    ("insert", "{\"sheet\":\"Zeta\",\"at\":1,\"base\":5}", 400),
    ("insert", "{\"sheet\":\"Zeta\",\"at\":-1}", 400),
    ("insert", "not json", 400),
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    let cs = @comment.Comments::new()
    let (status, reply, changed) = send_rows(s, e, cs, c.0, c.1)
    assert_eq(status, c.2, msg=c.1)
    assert_false(changed)
    assert_true(get(reply, "error") is String(_), msg=c.1)
    assert_eq(e.version, 0)
    assert_eq(entry_at(s, "Zeta", "B1"), Formula("A1+1"))
  }
}

///|
test "人の変更の記録とコメントの番地をずらし、消えた行のものは捨てる" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let _ = cs.add(
    sheet="Zeta",
    range=@core.Range::parse("A4").unwrap(),
    text="t",
    at="t1",
  )
  let _ = cs.add(
    sheet="Zeta",
    range=@core.Range::parse("A6").unwrap(),
    text="u",
    at="t2",
  )
  let body = "{\"sheet\":\"Zeta\",\"client\":\"web\",\"cells\":[{\"at\":\"A4\",\"value\":4},{\"at\":\"A6\",\"value\":6}]}"
  assert_eq(send(s, e, body).0, 200)
  // 4 行目を消す
  let (status, reply, _) = send_rows(
    s, e, cs, "delete", "{\"sheet\":\"Zeta\",\"at\":3}",
  )
  assert_eq(status, 200)
  assert_eq(get(reply, "comments_removed"), ["c1"])
  assert_eq(cs.get("c2").map(c => c.range.to_a1()), Some("A5"))
  let changes = get(changes_json(s, e, false), "changes")
  guard changes is Array(list) else { fail("changes が配列でない") }
  assert_eq(list.map(c => get(c, "at")), ["A5"])
}

///|
test "保存で書き戻せない行の編集は、ファイルのブックではモデルに当てる前に断る" {
  let bytes = @testbook.build(
    @testbook.with_part(
      @testbook.minimal_parts(),
      "xl/worksheets/sheet1.xml",
      Some(
        @testbook.sheet_xml(
          "<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>",
          after="<rowBreaks count=\"1\"><brk id=\"3\"/></rowBreaks>",
        ),
      ),
    ),
  )
  let book = @xlsx.Book::open(bytes) catch { err => abort("\{err}") }
  let s = State::new("b.xlsx", File(path="/w/b.xlsx", book~), 46024)
  let e = Edits::new()
  let name = s.book.sheet_at(0).unwrap().name()
  let (status, _, changed) = send_rows(
    s,
    e,
    @comment.Comments::new(),
    "insert",
    "{\"sheet\":" + Json::string(name).stringify() + ",\"at\":0}",
  )
  assert_eq(status, 409)
  assert_false(changed)
  assert_eq(entry_at(s, name, "A1"), Value(Number(1.0)))
  assert_eq(s.book.row_edits().length(), 0)
}

///|
test "キーで指した書き込みは、書くときの行に当たる。読んだ後に行を足しても、版を付けなければ通る" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  // Alpha: 見出し ID、担当。T-1 は 2 行目
  let head = "{\"sheet\":\"Alpha\",\"cells\":[{\"at\":\"A1\",\"value\":\"ID\"},{\"at\":\"B1\",\"value\":\"担当\"},{\"at\":\"A2\",\"value\":\"T-1\"}]}"
  assert_eq(send(s, e, head).0, 200)
  // A1 の式のセルを消してから見出しにしたので、見出しの行は 1 行目
  assert_eq(
    send_rows(s, e, cs, "insert", "{\"sheet\":\"Alpha\",\"at\":1}").0,
    200,
  )
  let (status, reply, _) = send(
    s, e, "{\"sheet\":\"Alpha\",\"cells\":[{\"key\":{\"ID\":\"T-1\"},\"column\":\"担当\",\"value\":\"x\"}]}",
  )
  assert_eq(status, 200)
  assert_eq(entry_at(s, "Alpha", "B3"), Value(Text("x")))
  guard get(reply, "written") is Array([w]) else {
    fail("written が 1 つでない")
  }
  assert_eq(get(w, "at"), "B3")
  // 当たる行が無ければ 400 で、何も書かない
  let (status, _, changed) = send(
    s, e, "{\"sheet\":\"Alpha\",\"cells\":[{\"key\":{\"ID\":\"T-9\"},\"column\":\"担当\",\"value\":\"x\"}]}",
  )
  assert_eq(status, 400)
  assert_false(changed)
}
