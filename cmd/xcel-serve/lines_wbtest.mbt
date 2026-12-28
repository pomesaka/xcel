///|
/// 行の編集を送る。kind は insert か delete。
fn send_rows(
  s : State,
  e : Edits,
  cs : @comment.Comments,
  kind : String,
  body : String,
) -> (Int32, Json, Bool) {
  let make : (Int32, Int32) -> @core.LineEdit = if kind == "insert" {
    (at, count) => Insert(axis=Rows, at~, count~, across=Whole)
  } else {
    (at, count) => Delete(axis=Rows, at~, count~, across=Whole)
  }
  let (status, reply, changed) = parts_of(
    handle_rows(s, e, cs, make, body, writer=Agent),
    e,
  )
  // 通った返事は、画面が読む型（@view.LinesReply）で、同じ JSON に読み戻せること
  if status == 200 {
    assert_eq(@view.LinesReply::of_json(reply).map(r => r.to_json()), Ok(reply)) catch {
      e => abort(e.to_string())
    }
  }
  (status, reply, changed)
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
    "edit": { "axis": "rows", "kind": "insert", "at": 0, "count": 2 },
    "changed": 0,
    "comments_removed": [],
    "circular": [],
    "undo": { "sheet": "Zeta", "at": 0, "count": 2, "base": 1 },
    "same_rows": [1],
  })
  assert_eq(entry_at(s, "Zeta", "A3"), Value(Number(1.0)))
  assert_eq(entry_at(s, "Zeta", "B3"), Formula("A3+1"))
  assert_eq(entry_at(s, "Alpha", "A1"), Formula("Zeta!A3*10"))
  assert_eq(e.layout.version, 1)
}

///|
test "LineOp::line_edit は軸と挿入か削除から、行か列の全体の編集を作る" {
  let cases : Array[(@core.Axis, @view.LineOp, @core.LineEdit)] = [
    (Rows, Insert, Insert(axis=Rows, at=3, count=2, across=Whole)),
    (Rows, Delete, Delete(axis=Rows, at=3, count=2, across=Whole)),
    (Cols, Insert, Insert(axis=Cols, at=3, count=2, across=Whole)),
    (Cols, Delete, Delete(axis=Cols, at=3, count=2, across=Whole)),
  ]
  for c in cases {
    let made = c.1.line_edit(c.0)(3, 2)
    assert_eq(made, c.2)
    assert_eq(@view.line_route(made), Lines(c.0, c.1))
  }
}

///|
test "列の編集は、/api/cols の口でセルと式を列でずらし、人の変更の記録とコメントの番地も列でずらす" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let _ = cs.add(
    sheet="Zeta",
    range=@core.Range::parse("B1").unwrap(),
    text="t",
    at="t1",
  )
  let _ = cs.add(
    sheet="Zeta",
    range=@core.Range::parse("A1").unwrap(),
    text="u",
    at="t2",
  )
  let body = "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"C9\",\"value\":4}]}"
  assert_eq(send(s, e, body, writer=Human(client="web")).0, 200)
  let make = (at, count) => {
    @core.LineEdit::Insert(axis=Cols, at~, count~, across=Whole)
  }
  let (status, reply, changed) = parts_of(
    handle_rows(
      s,
      e,
      cs,
      make,
      "{\"sheet\":\"zeta\",\"at\":0,\"count\":2}",
      writer=Agent,
    ),
    e,
  )
  assert_eq(status, 200)
  assert_true(changed)
  assert_eq(get(reply, "edit"), {
    "axis": "cols",
    "kind": "insert",
    "at": 0,
    "count": 2,
  })
  assert_eq(entry_at(s, "Zeta", "C1"), Value(Number(1.0)))
  assert_eq(entry_at(s, "Zeta", "D1"), Formula("C1+1"))
  assert_eq(entry_at(s, "Alpha", "A1"), Formula("Zeta!C1*10"))
  assert_eq(cs.get("c1").map(c => c.range.to_a1()), Some("D1"))
  let changes = get(changes_json(s, e, e.human, false), "changes")
  guard changes is Array(list) else { fail("changes が配列でない") }
  assert_eq(list.map(c => get(c, "at")), ["E9"])
  // 列 C（元の A）を消すと、そこのコメントを除き、消えたセルを読む式は #REF! になる
  let del = (at, count) => {
    @core.LineEdit::Delete(axis=Cols, at~, count~, across=Whole)
  }
  let (status, reply, _) = parts_of(
    handle_rows(
      s,
      e,
      cs,
      del,
      "{\"sheet\":\"Zeta\",\"at\":2,\"drop_comments\":true}",
      writer=Agent,
    ),
    e,
  )
  assert_eq(status, 200)
  assert_eq(get(reply, "comments_removed"), ["c2"])
  assert_eq(cs.get("c1").map(c => c.range.to_a1()), Some("C1"))
  assert_eq(entry_at(s, "Zeta", "C1"), Formula("#REF!+1"))
  assert_eq(e.layout.version, 3)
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
    // 書式も同じ決まりで断る
    let format = "{\"sheet\":\"Zeta\",\"range\":\"A1\",\"bold\":true\{c.0}}"
    assert_eq(
      parts_of(handle_format(s, e, format), e).0,
      c.1,
      msg="format " + c.0,
    )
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
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    let cs = @comment.Comments::new()
    let (status, reply, changed) = send_rows(s, e, cs, c.0, c.1)
    assert_eq(status, c.2, msg=c.1)
    assert_false(changed)
    assert_true(get(reply, "error") is String(_), msg=c.1)
    assert_eq(e.version.now, 0)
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
  let body = "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A4\",\"value\":4},{\"at\":\"A6\",\"value\":6}]}"
  assert_eq(send(s, e, body, writer=Human(client="web")).0, 200)
  // ほかのシートの記録は動かない
  let other = "{\"sheet\":\"Alpha\",\"cells\":[{\"at\":\"B9\",\"value\":9}]}"
  assert_eq(send(s, e, other, writer=Human(client="web")).0, 200)
  // 4 行目を消す
  let (status, reply, _) = send_rows(
    s, e, cs, "delete", "{\"sheet\":\"Zeta\",\"at\":3,\"drop_comments\":true}",
  )
  assert_eq(status, 200)
  assert_eq(get(reply, "comments_removed"), ["c1"])
  assert_eq(cs.get("c2").map(c => c.range.to_a1()), Some("A5"))
  let changes = get(changes_json(s, e, e.human, false), "changes")
  guard changes is Array(list) else { fail("changes が配列でない") }
  assert_eq(list.map(c => (get(c, "sheet"), get(c, "at"))), [
    ("Zeta", "A5"),
    ("Alpha", "B9"),
  ])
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
  let s = State::new(File(place=BookPlace::at("/w/b.xlsx"), book~), 46024)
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
  assert_eq(s.book.line_edits().length(), 0)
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

///|
/// 一時のフォルダに、A3 に 7 を持つシート S のブックを置き、ファイルから開いた State とコメントの置き場を作る。
async fn comment_book() -> (String, State, CommentHub) {
  let dir = @fs.tmpdir(prefix="xcel-rows")
  let path = dir + "/b.xlsx"
  let bytes = @testbook.build(
    @testbook.with_part(
      @testbook.minimal_parts(),
      "xl/worksheets/sheet1.xml",
      Some(@testbook.sheet_xml("<row r=\"3\"><c r=\"A3\"><v>7</v></c></row>")),
    ),
  )
  @fs.write_binary(path, bytes)
  let book = @xlsx.Book::open(bytes) catch { err => abort("\{err}") }
  // サーバー（main）と同じく、State とコメントの置き場は 1 つの BookPlace を持つ
  let place = BookPlace::at(path)
  let s = State::new(File(place~, book~), 46024)
  (path, s, CommentHub::open(Some(place), 0))
}

///|
/// 1 行目の前に 2 行足し、足した行の A1 と、元の A3（今の A5）にコメントを付けて、ファイルに書く。
async fn insert_and_comment(s : State, e : Edits, hub : CommentHub) -> Unit {
  assert_eq(
    send_rows(
      s,
      e,
      hub.comments,
      "insert",
      "{\"sheet\":\"S\",\"at\":0,\"count\":2}",
    ).0,
    200,
  )
  let r = (a1 : String) => @core.Range::parse(a1).unwrap()
  let _ = hub.comments.add(sheet="S", range=r("A1"), text="new", at="t1")
  let _ = hub.comments.add(sheet="S", range=r("A5"), text="old", at="t2")
  hub.save(s.unsaved_edits())
}

///|
/// コメントの置き場を開き直したときの (id, 範囲, snapped)。
async fn reopened_comments(path : String) -> Array[(String, String, Bool)] {
  let hub = CommentHub::open(Some(BookPlace::at(path)), 0)
  hub.comments.items.map(c => (c.id, c.range.to_a1(), c.snapped))
}

///|
async test "行の編集の後、保存せずに開き直すと、コメントはディスクの xlsx の番地にあり、足した行のものは寄せた印が立つ" {
  let (path, s, hub) = comment_book()
  let e = Edits::new()
  insert_and_comment(s, e, hub)
  // サーバーの中では今の番地
  assert_eq(hub.comments.get("c2").map(c => c.range.to_a1()), Some("A5"))
  // ディスクの xlsx は行を足す前のまま。A3 の 7 に、コメント c2 が付いている
  let disk = @xlsx.Book::open(@fs.read_binary(path)) catch {
    err => abort("\{err}")
  }
  assert_eq(
    disk.workbook
    .sheet("S")
    .unwrap()
    .get(@core.CellRef::parse("A3").unwrap())
    .map(c => c.value),
    Some(Number(7.0)),
  )
  assert_eq(reopened_comments(path), [("c1", "A1", true), ("c2", "A3", false)])
  @fs.remove(path.rev_split_once("/").unwrap().0.to_owned(), recursive=true)
}

///|
async test "保存した後に保存せずに行を消して開き直すと、縮んだか消えたコメントはディスクの xlsx の番地で戻る" {
  let (path, s, hub) = comment_book()
  let e = Edits::new()
  let r = (a1 : String) => @core.Range::parse(a1).unwrap()
  let _ = hub.comments.add(sheet="S", range=r("B2:C3"), text="t", at="t1")
  let _ = hub.comments.add(sheet="S", range=r("A2"), text="u", at="t2")
  assert_eq(save_reply(s, e, hub).0, 200)
  // 2 行目を消す。保存はしない。main.mbt の口と同じく、編集の後にコメントのファイルを書く
  let (status, reply, _) = send_rows(
    s,
    e,
    hub.comments,
    "delete",
    "{\"sheet\":\"S\",\"at\":1,\"drop_comments\":true}",
  )
  assert_eq(status, 200)
  assert_eq(get(reply, "comments_removed"), ["c2"])
  hub.save(s.unsaved_edits())
  assert_eq(hub.comments.get("c1").map(c => c.range.to_a1()), Some("B2:C2"))
  // 起動し直すと、ディスクの xlsx には 2 行目が残っているので、コメントも元の番地
  assert_eq(reopened_comments(path), [
    ("c1", "B2:C3", false),
    ("c2", "A2", false),
  ])
  @fs.remove(path.rev_split_once("/").unwrap().0.to_owned(), recursive=true)
}

///|
async test "行の編集の後に保存して開き直すと、コメントは今の番地にあり、寄せた印は立たない" {
  let (path, s, hub) = comment_book()
  let e = Edits::new()
  insert_and_comment(s, e, hub)
  let (status, _) = save_reply(s, e, hub)
  assert_eq(status, 200)
  let disk = @xlsx.Book::open(@fs.read_binary(path)) catch {
    err => abort("\{err}")
  }
  assert_eq(
    disk.workbook
    .sheet("S")
    .unwrap()
    .get(@core.CellRef::parse("A5").unwrap())
    .map(c => c.value),
    Some(Number(7.0)),
  )
  assert_eq(reopened_comments(path), [("c1", "A1", false), ("c2", "A5", false)])
  @fs.remove(path.rev_split_once("/").unwrap().0.to_owned(), recursive=true)
}

///|
test "行の編集の返事の circular は、ずれた後の番地でブック全体の循環を返す" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  send(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"formula\":\"B1\"}]}",
  )
  |> ignore
  let (_, reply, _) = send_rows(
    s, e, cs, "insert", "{\"sheet\":\"Zeta\",\"at\":0,\"count\":1}",
  )
  assert_eq(get(reply, "circular"), [
    { "sheet": "Zeta", "at": "A2" },
    { "sheet": "Zeta", "at": "B2" },
  ])
}

///|
/// 削除の返事の undo を、挿入の口へ送る。
fn send_undo(
  s : State,
  e : Edits,
  cs : @comment.Comments,
  reply : Json,
) -> (Int32, Json, Bool) {
  send_rows(s, e, cs, "insert", get(reply, "undo").stringify())
}

///|
fn value_at(s : State, sheet : String, a1 : String) -> @core.Value {
  s.book.sheet(sheet).unwrap().get(@core.CellRef::parse(a1).unwrap()).unwrap().value
}

///|
/// Zeta の A1:A5 に 1..5、A7 に =SUM(A1:A5)、A4:B4 の結合、A5 のコメント。Alpha!A1 に =Zeta!A5*10。
fn undo_state() -> (State, @comment.Comments) raise {
  let wb = @core.Workbook::new()
  let z = @core.SheetDraft::new("Zeta")
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  for i in 1..<=5 {
    z.set(at("A\{i}"), @core.Cell::new(Number(i.to_double()), style=i))
    |> ignore
  }
  z.set(
    at("A7"),
    @core.Cell::new(Empty, formula=@core.Formula::normal("SUM(A1:A5)")),
  )
  |> ignore
  z.add_merge(@core.Range::parse("A4:B4").unwrap()).unwrap()
  let a = @core.SheetDraft::new("Alpha")
  a.set(
    at("A1"),
    @core.Cell::new(Empty, formula=@core.Formula::normal("Zeta!A5*10")),
  )
  |> ignore
  wb.add_sheet(z) |> ignore
  wb.add_sheet(a) |> ignore
  let cs = @comment.Comments::new()
  let _ = cs.add(
    sheet="Zeta",
    range=@core.Range::parse("A5").unwrap(),
    text="t",
    at="t1",
  )
  (State::new(Built(wb), 46024.0), cs)
}

///|
test "行の削除の undo を挿入の口へ送ると、消えたセル、縮んだ式と #REF! の式、結合、コメントを戻し、計算し直す" {
  let (s, cs) = undo_state()
  let e = Edits::new()
  let (status, reply, _) = send_rows(
    s, e, cs, "delete", "{\"sheet\":\"Zeta\",\"at\":3,\"count\":2,\"drop_comments\":true}",
  )
  assert_eq(status, 200)
  assert_eq(get(reply, "undo"), {
    "sheet": "Zeta",
    "at": 3,
    "count": 2,
    "base": 1,
    "deleted": 1,
  })
  assert_eq(entry_at(s, "Zeta", "A5"), Formula("SUM(A1:A3)"))
  assert_eq(entry_at(s, "Alpha", "A1"), Formula("#REF!*10"))
  assert_eq(get(reply, "comments_removed"), ["c1"])
  let (status, back, flows) = send_undo(s, e, cs, reply)
  assert_eq(status, 200)
  assert_true(flows)
  assert_eq(get(back, "restored"), { "comments": ["c1"], "skipped": [] })
  assert_eq(entry_at(s, "Zeta", "A4"), Value(Number(4.0)))
  assert_eq(entry_at(s, "Zeta", "A5"), Value(Number(5.0)))
  let z = s.book.sheet("Zeta").unwrap()
  assert_eq(z.get(@core.CellRef::parse("A5").unwrap()).unwrap().style, 5)
  assert_eq(entry_at(s, "Zeta", "A7"), Formula("SUM(A1:A5)"))
  assert_eq(value_at(s, "Zeta", "A7"), Number(15.0))
  assert_eq(entry_at(s, "Alpha", "A1"), Formula("Zeta!A5*10"))
  assert_eq(value_at(s, "Alpha", "A1"), Number(50.0))
  assert_eq(z.merges().map(r => r.to_a1()), ["A4:B4"])
  assert_eq(cs.get("c1").map(c => c.range.to_a1()), Some("A5"))
  // 戻した返事の undo は削除の口へ送るやり直し
  assert_eq(get(back, "undo"), {
    "sheet": "Zeta",
    "at": 3,
    "count": 2,
    "base": 2,
  })
  // 控えは 1 回だけ使える
  assert_eq(send_undo(s, e, cs, reply).0, 409)
}

///|
test "削除の後に行の編集があれば 409 で、削除の後に変わった式は戻さず skipped に入れる" {
  let (s, cs) = undo_state()
  let e = Edits::new()
  let (_, reply, _) = send_rows(
    s, e, cs, "delete", "{\"sheet\":\"Zeta\",\"at\":3,\"count\":2,\"drop_comments\":true}",
  )
  let body = "{\"sheet\":\"Alpha\",\"cells\":[{\"at\":\"A1\",\"value\":7}]}"
  assert_eq(send(s, e, body).0, 200)
  let (status, back, _) = send_undo(s, e, cs, reply)
  assert_eq(status, 200)
  assert_eq(get(back, "restored"), {
    "comments": ["c1"],
    "skipped": [{ "sheet": "Alpha", "at": "A1" }],
  })
  assert_eq(entry_at(s, "Alpha", "A1"), Value(Number(7.0)))
  // 削除の後の行の編集
  let (_, again, _) = send_rows(
    s, e, cs, "delete", "{\"sheet\":\"Zeta\",\"at\":0}",
  )
  assert_eq(
    send_rows(s, e, cs, "insert", "{\"sheet\":\"Zeta\",\"at\":9}").0,
    200,
  )
  assert_eq(send_undo(s, e, cs, again).0, 409)
}

///|
test "deleted の削除と本文のシートか位置か数が合わなければ 400、base が無ければ 400 で、何も変えない" {
  let (s, cs) = undo_state()
  let e = Edits::new()
  let (_, reply, _) = send_rows(
    s, e, cs, "delete", "{\"sheet\":\"Zeta\",\"at\":3,\"count\":2,\"drop_comments\":true}",
  )
  let bodies = [
    "{\"sheet\":\"Alpha\",\"at\":3,\"count\":2,\"base\":1,\"deleted\":1}", "{\"sheet\":\"Zeta\",\"at\":2,\"count\":2,\"base\":1,\"deleted\":1}",
    "{\"sheet\":\"Zeta\",\"at\":3,\"count\":1,\"base\":1,\"deleted\":1}", "{\"sheet\":\"Zeta\",\"at\":3,\"count\":2,\"deleted\":1}",
  ]
  for b in bodies {
    assert_eq(send_rows(s, e, cs, "insert", b).0, 400, msg=b)
  }
  assert_eq(e.version.now, 1)
  // 合う本文は通る
  assert_eq(send_undo(s, e, cs, reply).0, 200)
}

///|
test "削除の後に結合を変えると、結合は戻さず skipped に sheet と part で返す" {
  let (s, cs) = undo_state()
  let e = Edits::new()
  let (_, reply, _) = send_rows(
    s, e, cs, "delete", "{\"sheet\":\"Zeta\",\"at\":3,\"count\":2,\"drop_comments\":true}",
  )
  s.calc.merge("Zeta", @core.Range::parse("D1:E1").unwrap()).unwrap() |> ignore
  let (status, back, _) = send_undo(s, e, cs, reply)
  assert_eq(status, 200)
  assert_eq(get(get(back, "restored"), "skipped"), [
    { "sheet": "Zeta", "part": "merges" },
  ])
  assert_eq(entry_at(s, "Zeta", "A4"), Value(Number(4.0)))
}

///|
test "ハイパーリンクに掛かる削除は、undo を null にし、undo_blocked に理由を入れる。掛からない削除には入れない" {
  let bytes = @testbook.build(
    @testbook.with_part(
      @testbook.minimal_parts(),
      "xl/worksheets/sheet1.xml",
      Some(
        @testbook.sheet_xml(
          "<row r=\"1\"><c r=\"A1\"><v>1</v></c></row><row r=\"3\"><c r=\"A3\"><v>3</v></c></row>",
          after="<hyperlinks><hyperlink ref=\"A1\" location=\"A3\"/></hyperlinks>",
        ),
      ),
    ),
  )
  let book = @xlsx.Book::open(bytes) catch { err => abort("\{err}") }
  let s = State::new(File(place=BookPlace::at("/w/b.xlsx"), book~), 46024)
  let e = Edits::new()
  let name = Json::string(s.book.sheet_at(0).unwrap().name()).stringify()
  let cs = @comment.Comments::new()
  let (_, free, _) = send_rows(
    s,
    e,
    cs,
    "delete",
    "{\"sheet\":\{name},\"at\":2}",
  )
  assert_true(get(free, "undo") is Object(_))
  assert_true(free is Object(o) && !o.contains("undo_blocked"))
  let (status, blocked, _) = send_rows(
    s,
    e,
    cs,
    "delete",
    "{\"sheet\":\{name},\"at\":0}",
  )
  assert_eq(status, 200)
  assert_eq(get(blocked, "undo"), Json::null())
  assert_true(get(blocked, "undo_blocked") is String(why) && why != "")
}

///|
/// 行の削除の後に保存してから元に戻すと、返事の変えた範囲は、次に保存するまで削除の後の番地（ディスクの番地）で書く。
/// 削除の前にも保存して、返事の変えた範囲にディスクの番地を持たせる。
test "行の削除の後に保存して元に戻すと、返事の変えた範囲は、次の保存までディスクの番地で書く" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let at = (a1 : String) => @core.Range::parse(a1).unwrap()
  let _ = cs.add(sheet="Zeta", range=at("A1"), text="見て", at="t1")
  let _ = cs.say(
    "c1",
    Claude(at="t2", text="直した", changed=[
      @comment.ChangedRange::new("Zeta", at("A5")),
    ]),
  )
  pretend_saved(s, cs)
  let (status, deleted, _) = send_rows(
    s, e, cs, "delete", "{\"sheet\":\"Zeta\",\"at\":2,\"count\":1}",
  )
  assert_eq(status, 200)
  pretend_saved(s, cs)
  assert_eq(file_place_of_c1(s, cs), ("A1", "A4"))
  let (status, _, _) = send_undo(s, e, cs, deleted)
  assert_eq(status, 200)
  assert_eq(file_place_of_c1(s, cs), ("A1", "A4"))
  pretend_saved(s, cs)
  assert_eq(file_place_of_c1(s, cs), ("A1", "A5"))
}

///|
/// 保存を書いている間に届いた削除は、ディスクの xlsx に入っていない。保存が済んだ後に元に戻すと、消えた行にあった
/// 返事の変えた範囲は、ディスクの番地（消えた行）のまま書く。
test "保存を書いている間に届いた行の削除を元に戻すと、消えた返事の変えた範囲はディスクの番地で書く" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let at = (a1 : String) => @core.Range::parse(a1).unwrap()
  let _ = cs.add(sheet="Zeta", range=at("A1"), text="見て", at="t1")
  let _ = cs.say(
    "c1",
    Claude(at="t2", text="直した", changed=[
      @comment.ChangedRange::new("Zeta", at("A4")),
    ]),
  )
  pretend_saved(s, cs)
  // 保存が書き始めたときの、ディスクに入る編集の数
  let saving = (s.book.line_edits().length(), s.book.sheet_edits().length())
  let (status, deleted, _) = send_rows(
    s, e, cs, "delete", "{\"sheet\":\"Zeta\",\"at\":3,\"count\":1}",
  )
  assert_eq(status, 200)
  // 保存が書き終わった。削除はディスクに入っていない
  s.saved_through(saving.0, saving.1, cs)
  let (status, _, _) = send_undo(s, e, cs, deleted)
  assert_eq(status, 200)
  assert_eq(file_place_of_c1(s, cs), ("A1", "A4"))
}

///|
/// 削除の後に保存してから元に戻すと、消えた行にあった返事の変えた範囲は、ディスクにその行が無いので、戻す挿入を逆に
/// たどって直前の行に寄せて書く。次の保存で元の番地になる。
test "行の削除を保存してから元に戻すと、消えた返事の変えた範囲は次の保存まで直前の行に寄せて書く" {
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let at = (a1 : String) => @core.Range::parse(a1).unwrap()
  let _ = cs.add(sheet="Zeta", range=at("A1"), text="見て", at="t1")
  let _ = cs.say(
    "c1",
    Claude(at="t2", text="直した", changed=[
      @comment.ChangedRange::new("Zeta", at("A4")),
    ]),
  )
  pretend_saved(s, cs)
  let (status, deleted, _) = send_rows(
    s, e, cs, "delete", "{\"sheet\":\"Zeta\",\"at\":3,\"count\":1}",
  )
  assert_eq(status, 200)
  pretend_saved(s, cs)
  let (status, _, _) = send_undo(s, e, cs, deleted)
  assert_eq(status, 200)
  assert_eq(file_place_of_c1(s, cs), ("A1", "A3"))
  pretend_saved(s, cs)
  assert_eq(file_place_of_c1(s, cs), ("A1", "A4"))
}

///|
test "行の編集で、計算できない式を計算し直したら、State.stale を立てる" {
  // C1 は xcel が計算できない関数を読む。開いた直後は計算しないので stale は立たない
  let (s, _) = file_state(calc_rows("NOSUCHFN(A1)"))
  assert_false(s.stale)
  // 行を入れると C1 の式の参照がずれて書き換わり、計算し直す
  let (status, reply, _) = send_rows(
    s,
    Edits::new(),
    @comment.Comments::new(),
    "insert",
    "{\"sheet\":\"S\",\"at\":0,\"count\":1}",
  )
  assert_eq(status, 200, msg=reply.stringify())
  assert_true(s.stale)
}

///|
test "エージェントの行の削除は、範囲が全部消える未解決のコメントがあれば 409 で断り、何も変えない" {
  let (s, cs) = undo_state()
  let e = Edits::new()
  // c2 は A4:A6 で、5 行目を消しても縮んで残る
  let _ = cs.add(
    sheet="Zeta",
    range=@core.Range::parse("A4:A6").unwrap(),
    text="u",
    at="t2",
  )
  let (status, reply, flows) = send_rows(
    s, e, cs, "delete", "{\"sheet\":\"Zeta\",\"at\":4}",
  )
  assert_eq(status, 409)
  assert_false(flows)
  assert_eq(reply, open_comments_refused([cs.get("c1").unwrap()]).to_json())
  assert_eq(e.version.now, 0)
  assert_eq(entry_at(s, "Zeta", "A5"), Value(Number(5.0)))
  assert_eq(cs.get("c1").map(c => c.range.to_a1()), Some("A5"))
  assert_eq(cs.get("c2").map(c => c.range.to_a1()), Some("A4:A6"))
  assert_eq(e.agent.cells.length() + e.human.cells.length(), 0)
  assert_eq(e.kept.length(), 0)
}

///|
test "行の削除で範囲が全部消える未解決のコメントは、エージェントの drop_comments と人の削除では断らずに消す" {
  // どのコメントを断るかは src/comment の open_lost_by の表が見る。ここは書き手と drop_comments の決まりだけ
  // (名前, 書き手, 本文)
  let cases : Array[(String, Writer, String)] = [
    (
      "drop_comments で消す",
      Agent,
      "{\"sheet\":\"Zeta\",\"at\":4,\"drop_comments\":true}",
    ),
    (
      "人の削除は今のまま消す",
      Human(client="web"),
      "{\"sheet\":\"Zeta\",\"at\":4}",
    ),
  ]
  for c in cases {
    let (s, cs) = undo_state()
    let e = Edits::new()
    let del = (at, count) => {
      @core.LineEdit::Delete(axis=Rows, at~, count~, across=Whole)
    }
    let (status, reply, _) = parts_of(
      handle_rows(s, e, cs, del, c.2, writer=c.1),
      e,
    )
    assert_eq(status, 200, msg=c.0)
    assert_eq(get(reply, "comments_removed"), ["c1"], msg=c.0)
  }
}

///|
async test "コメントごと行を消して保存し、開き直して足したコメントは、消えたコメントの id を使い回さない" {
  let (path, s, hub) = comment_book()
  let e = Edits::new()
  let r = (a1 : String) => @core.Range::parse(a1).unwrap()
  let _ = hub.comments.add(sheet="S", range=r("A1"), text="t", at="t1")
  let _ = hub.comments.add(sheet="S", range=r("A2"), text="u", at="t2")
  let (status, reply, _) = send_rows(
    s,
    e,
    hub.comments,
    "delete",
    "{\"sheet\":\"S\",\"at\":1,\"drop_comments\":true}",
  )
  assert_eq(status, 200)
  assert_eq(get(reply, "comments_removed"), ["c2"])
  assert_eq(save_reply(s, e, hub).0, 200)
  assert_eq(reopened_comments(path), [("c1", "A1", false)])
  let again = CommentHub::open(Some(BookPlace::at(path)), 0)
  let c = again.comments.add(sheet="S", range=r("B1"), text="v", at="t3")
  assert_eq(c.id, "c3")
  @fs.remove(path.rev_split_once("/").unwrap().0.to_owned(), recursive=true)
}
