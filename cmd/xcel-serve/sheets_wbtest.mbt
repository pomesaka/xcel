///|
test "POST /api/sheets/*: 足す、名前を変える、消す。式を書き換え、消したシートを指す式は #REF! にして計算する" {
  let s = write_state()
  let e = Edits::new()
  let hub = @comment.Comments::new()
  // Alpha!A1 は Zeta!A1*10（= 10）
  let (status, reply, changed) = handle_sheet(
    s,
    e,
    hub,
    RenameSheet,
    "{\"sheet\":\"zeta\",\"name\":\"Zed\"}",
  )
  assert_eq((status, changed, e.version), (200, true, 1), msg=reply.stringify())
  assert_eq(get(reply, "sheets"), ["Zed", "Alpha"])
  assert_eq(get(reply, "from"), "Zeta")
  assert_eq(entry_at(s, "Alpha", "A1"), Formula("Zed!A1*10"))
  // 名前の変更の後も、書き込みは下流を計算する
  let (status, _, _) = send(
    s, e, "{\"sheet\":\"Zed\",\"cells\":[{\"at\":\"A1\",\"value\":3}]}",
  )
  assert_eq(status, 200)
  assert_eq(
    s.book
    .sheet("Alpha")
    .unwrap()
    .get(@core.CellRef::parse("A1").unwrap())
    .map(c => c.value),
    Some(Number(30.0)),
  )
  let (status, reply, _) = handle_sheet(
    s,
    e,
    hub,
    AddSheet,
    "{\"name\":\"New\"}",
  )
  assert_eq(status, 200, msg=reply.stringify())
  assert_eq(get(reply, "sheets"), ["Zed", "Alpha", "New"])
  let (status, reply, _) = handle_sheet(
    s,
    e,
    hub,
    DeleteSheet,
    "{\"sheet\":\"Zed\"}",
  )
  assert_eq(status, 200, msg=reply.stringify())
  assert_eq(get(reply, "sheets"), ["Alpha", "New"])
  assert_eq(get(reply, "changed"), 1)
  let a1 = s.book
    .sheet("Alpha")
    .unwrap()
    .get(@core.CellRef::parse("A1").unwrap())
  assert_eq(a1.map(c => c.value), Some(Error(Ref)))
  assert_eq(entry_at(s, "Alpha", "A1"), Formula("#REF!*10"))
}

///|
test "POST /api/sheets/*: 誤った要求は断り、何も変えない" {
  // (口, 本文, 状態の番号)
  let cases : Array[(@view.SheetOp, String, Int32)] = [
    (AddSheet, "{", 400),
    (AddSheet, "{}", 400),
    (AddSheet, "{\"name\":\"a/b\"}", 400),
    (AddSheet, "{\"name\":\"\"}", 400),
    (AddSheet, "{\"name\":\"alpha\"}", 409),
    (RenameSheet, "{\"sheet\":\"Zeta\"}", 400),
    (RenameSheet, "{\"sheet\":\"Nope\",\"name\":\"X\"}", 404),
    (RenameSheet, "{\"sheet\":\"Zeta\",\"name\":\"ALPHA\"}", 409),
    (RenameSheet, "{\"sheet\":\"Zeta\",\"name\":\"X\",\"base\":9}", 400),
    (DeleteSheet, "{\"sheet\":\"Nope\"}", 404),
    (DeleteSheet, "{\"sheet\":\"Zeta\",\"base\":\"x\"}", 400),
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    let (status, _, changed) = handle_sheet(
      s,
      e,
      @comment.Comments::new(),
      c.0,
      c.1,
    )
    assert_eq((status, changed, e.version), (c.2, false, 0), msg=c.1)
    assert_eq(s.book.sheets().map(x => x.name()), ["Zeta", "Alpha"], msg=c.1)
    assert_eq(s.book.sheet_edits(), [], msg=c.1)
  }
  // 最後の見えるシートは消せない
  let s = write_state()
  let e = Edits::new()
  assert_eq(
    handle_sheet(
      s,
      e,
      @comment.Comments::new(),
      DeleteSheet,
      "{\"sheet\":\"Zeta\"}",
    ).0,
    200,
  )
  assert_eq(
    handle_sheet(
      s,
      e,
      @comment.Comments::new(),
      DeleteSheet,
      "{\"sheet\":\"Alpha\"}",
    ).0,
    409,
  )
  // コメントのあるシートの名前の変更と削除は断る
  let s = write_state()
  let hub = @comment.Comments::new()
  let _ = hub.add(
    sheet="Zeta",
    range=@core.Range::parse("A1").unwrap(),
    text="見て",
    at="2026-12-06T10:00:00+09:00",
  ) catch {
    _ => abort("コメントを足せない")
  }
  assert_eq(
    handle_sheet(
      s,
      Edits::new(),
      hub,
      RenameSheet,
      "{\"sheet\":\"Zeta\",\"name\":\"X\"}",
    ).0,
    409,
  )
  assert_eq(
    handle_sheet(s, Edits::new(), hub, DeleteSheet, "{\"sheet\":\"Zeta\"}").0,
    409,
  )
  assert_eq(
    handle_sheet(
      s,
      Edits::new(),
      hub,
      RenameSheet,
      "{\"sheet\":\"Alpha\",\"name\":\"X\"}",
    ).0,
    200,
  )
}

///|
test "シートの編集の後に保存でき、開き直すと同じシートの並びと式に読める" {
  let (s, _) = file_state("<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>")
  let e = Edits::new()
  let hub = @comment.Comments::new()
  assert_eq(handle_sheet(s, e, hub, AddSheet, "{\"name\":\"T\"}").0, 200)
  assert_eq(
    send(
      s, e, "{\"sheet\":\"T\",\"cells\":[{\"at\":\"B2\",\"formula\":\"S!A1+1\"}]}",
    ).0,
    200,
  )
  assert_eq(
    handle_sheet(s, e, hub, RenameSheet, "{\"sheet\":\"S\",\"name\":\"Src\"}").0,
    200,
  )
  let reopened = @xlsx.Book::open(saved_bytes(s)) catch { e => abort("\{e}") }
  assert_eq(reopened.workbook.sheets().map(x => x.name()), ["Src", "T"])
  let b2 = reopened.workbook
    .sheet("T")
    .unwrap()
    .get(@core.CellRef::parse("B2").unwrap())
  assert_eq(
    b2.map(c => (c.value, c.formula.map(f => f.text))),
    Some((Number(2.0), Some("Src!A1+1"))),
  )
}

///|
test "シートを消すと、名前の定義を通して読む式も計算し直す" {
  let s = write_state()
  let e = Edits::new()
  s.book
  .add_defined_name({
    name: "top",
    local_sheet: None,
    formula: "Zeta!$A$1",
    hidden: false,
  })
  .unwrap()
  s.book
  .add_defined_name({
    name: "twice",
    local_sheet: None,
    formula: "top*2",
    hidden: false,
  })
  .unwrap()
  s.calc = @calc.Calc::new(s.book, today=0)
  assert_eq(
    send(
      s, e, "{\"sheet\":\"Alpha\",\"cells\":[{\"at\":\"B1\",\"formula\":\"top+1\"},{\"at\":\"B2\",\"formula\":\"twice\"}]}",
    ).0,
    200,
  )
  let value = (a1 : String) => {
    s.book
    .sheet("Alpha")
    .unwrap()
    .get(@core.CellRef::parse(a1).unwrap())
    .map(c => c.value)
  }
  assert_eq((value("B1"), value("B2")), (Some(Number(2.0)), Some(Number(2.0))))
  let (status, reply, _) = handle_sheet(
    s,
    e,
    @comment.Comments::new(),
    DeleteSheet,
    "{\"sheet\":\"Zeta\"}",
  )
  assert_eq(status, 200, msg=reply.stringify())
  assert_eq((value("B1"), value("B2")), (Some(Error(Ref)), Some(Error(Ref))))
}

///|
test "人の変更の記録は、名前を変えたシートでは新しい名前に付け替え、消したシートでは消す" {
  let s = write_state()
  let e = Edits::new()
  let hub = @comment.Comments::new()
  assert_eq(
    send(
      s, e, "{\"sheet\":\"Zeta\",\"client\":\"w\",\"cells\":[{\"at\":\"A1\",\"value\":5}]}",
    ).0,
    200,
  )
  assert_eq(
    send(
      s, e, "{\"sheet\":\"Alpha\",\"client\":\"w\",\"cells\":[{\"at\":\"C3\",\"value\":5}]}",
    ).0,
    200,
  )
  // シートの名前の集まり（並びは見ない）
  let sorted = (a : Array[String]) => {
    a.sort()
    a
  }
  let sheets = () => sorted(e.pending.keys().map(k => k.sheet).collect())
  assert_eq(
    handle_sheet(
      s,
      e,
      hub,
      RenameSheet,
      "{\"sheet\":\"Zeta\",\"name\":\"Zed\"}",
    ).0,
    200,
  )
  assert_eq(sheets(), sorted(["Alpha", "Zed"]))
  assert_eq(handle_sheet(s, e, hub, DeleteSheet, "{\"sheet\":\"Zed\"}").0, 200)
  assert_eq(sheets(), ["Alpha"])
}

///|
test "保存で書き戻せないシートの編集は、モデルに当てる前に 409 で断る" {
  let parts = @testbook.with_part(
    @testbook.minimal_parts(),
    "xl/charts/chart1.xml",
    Some("<c:chartSpace><c:f>S!$A$1:$A$3</c:f></c:chartSpace>"),
  )
  let book = @xlsx.Book::open(@testbook.build(parts)) catch {
    e => abort("\{e}")
  }
  let s = State::new("b.xlsx", File(path="/w/b.xlsx", book~), 46024.0)
  let e = Edits::new()
  let hub = @comment.Comments::new()
  assert_eq(handle_sheet(s, e, hub, AddSheet, "{\"name\":\"T\"}").0, 200)
  let (status, reply, changed) = handle_sheet(
    s,
    e,
    hub,
    RenameSheet,
    "{\"sheet\":\"S\",\"name\":\"R\"}",
  )
  assert_eq((status, changed), (409, false), msg=reply.stringify())
  assert_eq(s.book.sheets().map(x => x.name()), ["S", "T"])
  assert_eq(handle_sheet(s, e, hub, DeleteSheet, "{\"sheet\":\"S\"}").0, 409)
}

///|
test "同じ綴りへの名前の変更は、版を上げず流さない" {
  let s = write_state()
  let e = Edits::new()
  let (status, reply, changed) = handle_sheet(
    s,
    e,
    @comment.Comments::new(),
    RenameSheet,
    "{\"sheet\":\"zeta\",\"name\":\"Zeta\"}",
  )
  assert_eq(
    (status, changed, e.version),
    (200, false, 0),
    msg=reply.stringify(),
  )
  assert_eq(s.book.sheet_edits(), [])
}
