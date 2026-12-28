///|
test "POST /api/sheets/*: 足す、名前を変える、消す。式を書き換え、消したシートを指す式は #REF! にして計算する" {
  let s = write_state()
  let e = Edits::new()
  let hub = @comment.Comments::new()
  // Alpha!A1 は Zeta!A1*10（= 10）
  let (status, reply, changed) = parts_of(
    handle_sheet(
      s,
      e,
      hub,
      RenameSheet,
      "{\"sheet\":\"zeta\",\"name\":\"Zed\"}",
    ),
    e,
  )
  assert_eq(
    (status, changed, e.version.now),
    (200, true, 1),
    msg=reply.stringify(),
  )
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
  let (status, reply, _) = parts_of(
    handle_sheet(s, e, hub, AddSheet, "{\"name\":\"New\"}"),
    e,
  )
  assert_eq(status, 200, msg=reply.stringify())
  assert_eq(get(reply, "sheets"), ["Zed", "Alpha", "New"])
  let (status, reply, _) = parts_of(
    handle_sheet(s, e, hub, DeleteSheet, "{\"sheet\":\"Zed\"}"),
    e,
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
    (MoveSheet, "{\"sheet\":\"Zeta\"}", 400),
    (MoveSheet, "{\"sheet\":\"Nope\",\"to\":1}", 404),
    (MoveSheet, "{\"sheet\":\"Zeta\",\"to\":2}", 400),
    (MoveSheet, "{\"sheet\":\"Zeta\",\"to\":-1}", 400),
    (MoveSheet, "{\"sheet\":\"Zeta\",\"to\":1,\"base\":9}", 400),
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    let (status, _, changed) = parts_of(
      handle_sheet(s, e, @comment.Comments::new(), c.0, c.1),
      e,
    )
    assert_eq((status, changed, e.version.now), (c.2, false, 0), msg=c.1)
    assert_eq(s.book.sheets().map(x => x.name()), ["Zeta", "Alpha"], msg=c.1)
    assert_eq(s.book.sheet_edits(), [], msg=c.1)
  }
  // 最後の見えるシートは消せない
  let s = write_state()
  let e = Edits::new()
  assert_eq(
    parts_of(
      handle_sheet(
        s,
        e,
        @comment.Comments::new(),
        DeleteSheet,
        "{\"sheet\":\"Zeta\"}",
      ),
      e,
    ).0,
    200,
  )
  assert_eq(
    parts_of(
      handle_sheet(
        s,
        e,
        @comment.Comments::new(),
        DeleteSheet,
        "{\"sheet\":\"Alpha\"}",
      ),
      e,
    ).0,
    409,
  )
  // 未解決のコメントのあるシートの削除は断る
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
    parts_of(
      handle_sheet(s, Edits::new(), hub, DeleteSheet, "{\"sheet\":\"zeta\"}"),
      e,
    ).0,
    409,
  )
  assert_eq(s.book.sheets().map(x => x.name()), ["Zeta", "Alpha"])
  assert_true(hub.get("c1") is Some(_))
}

///|
test "シートの編集の後に保存でき、開き直すと同じシートの並びと式に読める" {
  let (s, _) = file_state("<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>")
  let e = Edits::new()
  let hub = @comment.Comments::new()
  assert_eq(
    parts_of(handle_sheet(s, e, hub, AddSheet, "{\"name\":\"T\"}"), e).0,
    200,
  )
  assert_eq(
    send(
      s, e, "{\"sheet\":\"T\",\"cells\":[{\"at\":\"B2\",\"formula\":\"S!A1+1\"}]}",
    ).0,
    200,
  )
  assert_eq(
    parts_of(
      handle_sheet(s, e, hub, RenameSheet, "{\"sheet\":\"S\",\"name\":\"Src\"}"),
      e,
    ).0,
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
  let built = write_book()
  let e = Edits::new()
  built
  .add_defined_name({
    name: "top",
    local_sheet: None,
    formula: "Zeta!$A$1",
    hidden: false,
  })
  .unwrap()
  built
  .add_defined_name({
    name: "twice",
    local_sheet: None,
    formula: "top*2",
    hidden: false,
  })
  .unwrap()
  // 名前の定義を足したブックで、計算を作る
  let s = State::new(Built(built), 46024.0)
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
  let (status, reply, _) = parts_of(
    handle_sheet(
      s,
      e,
      @comment.Comments::new(),
      DeleteSheet,
      "{\"sheet\":\"Zeta\"}",
    ),
    e,
  )
  assert_eq(status, 200, msg=reply.stringify())
  assert_eq((value("B1"), value("B2")), (Some(Error(Ref)), Some(Error(Ref))))
}

///|
test "人の変更の記録と人が消した行（removed）は、名前を変えたシートでは新しい名前に付け替え、消したシートでは消す" {
  let s = write_state()
  let e = Edits::new()
  let hub = @comment.Comments::new()
  assert_eq(
    send(
      s,
      e,
      "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":5}]}",
      writer=Human(client="w"),
    ).0,
    200,
  )
  assert_eq(
    send(
      s,
      e,
      "{\"sheet\":\"Alpha\",\"cells\":[{\"at\":\"C3\",\"value\":5}]}",
      writer=Human(client="w"),
    ).0,
    200,
  )
  for sheet in ["Zeta", "Alpha"] {
    let make = (at, count) => {
      @core.LineEdit::Delete(axis=Rows, at~, count~, across=Whole)
    }
    let body = "{\"sheet\":\"\{sheet}\",\"at\":9}"
    assert_eq(
      parts_of(handle_rows(s, e, hub, make, body, writer=Human(client="w")), e).0,
      200,
    )
  }
  let removed = () => {
    guard get(changes_json(s, e, e.human, false), "removed") is Array(list) else {
      abort("removed が配列でない")
    }
    list.map(r => get(r, "sheet"))
  }
  // シートの名前の集まり（並びは見ない）
  let sorted = (a : Array[String]) => {
    a.sort()
    a
  }
  let sheets = () => sorted(e.human.cells.keys().map(k => k.sheet).collect())
  assert_eq(
    parts_of(
      handle_sheet(
        s,
        e,
        hub,
        RenameSheet,
        "{\"sheet\":\"Zeta\",\"name\":\"Zed\"}",
      ),
      e,
    ).0,
    200,
  )
  assert_eq(sheets(), sorted(["Alpha", "Zed"]))
  assert_eq(removed(), ["Zed", "Alpha"])
  assert_eq(
    parts_of(handle_sheet(s, e, hub, DeleteSheet, "{\"sheet\":\"Zed\"}"), e).0,
    200,
  )
  assert_eq(sheets(), ["Alpha"])
  assert_eq(removed(), ["Alpha"])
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
  let s = State::new(File(place=BookPlace::at("/w/b.xlsx"), book~), 46024.0)
  let e = Edits::new()
  let hub = @comment.Comments::new()
  assert_eq(
    parts_of(handle_sheet(s, e, hub, AddSheet, "{\"name\":\"T\"}"), e).0,
    200,
  )
  let (status, reply, changed) = parts_of(
    handle_sheet(s, e, hub, RenameSheet, "{\"sheet\":\"S\",\"name\":\"R\"}"),
    e,
  )
  assert_eq((status, changed), (409, false), msg=reply.stringify())
  assert_eq(s.book.sheets().map(x => x.name()), ["S", "T"])
  assert_eq(
    parts_of(handle_sheet(s, e, hub, DeleteSheet, "{\"sheet\":\"S\"}"), e).0,
    409,
  )
}

///|
test "同じ綴りへの名前の変更は、版を上げず流さない" {
  let s = write_state()
  let e = Edits::new()
  let (status, reply, changed) = parts_of(
    handle_sheet(
      s,
      e,
      @comment.Comments::new(),
      RenameSheet,
      "{\"sheet\":\"zeta\",\"name\":\"Zeta\"}",
    ),
    e,
  )
  assert_eq(
    (status, changed, e.version.now),
    (200, false, 0),
    msg=reply.stringify(),
  )
  assert_eq(s.book.sheet_edits(), [])
}

///|
/// コメントの置き場を開き直したときの (id, シート)。
async fn reopened_sheets(path : String) -> Array[(String, String)] {
  let hub = CommentHub::open(Some(BookPlace::at(path)), 0)
  hub.comments.items.map(c => (c.id, c.sheet))
}

///|
async test "コメントのあるシートの名前を変えると、API は新しい名前、ファイルは保存するまでディスクの名前" {
  let (path, s, hub) = comment_book()
  let e = Edits::new()
  let _ = hub.comments.add(
    sheet="S",
    range=@core.Range::parse("A3").unwrap(),
    text="x",
    at="t",
  )
  assert_eq(save_reply(s, e, hub).0, 200)
  let (status, reply, _) = parts_of(
    handle_sheet(
      s,
      e,
      hub.comments,
      RenameSheet,
      "{\"sheet\":\"s\",\"name\":\"T\"}",
    ),
    e,
  )
  assert_eq(status, 200, msg=reply.stringify())
  assert_eq(hub.comments.get("c1").map(c => c.sheet), Some("T"))
  hub.save(s.unsaved_edits())
  assert_eq(reopened_sheets(path), [("c1", "S")])
  assert_eq(save_reply(s, e, hub).0, 200)
  assert_eq(reopened_sheets(path), [("c1", "T")])
}

///|
async test "シートの削除は、未解決のコメントがあれば断り、解決済みか保存を待つ消えたコメントだけなら受ける" {
  // (コメントの状態, 状態の番号)
  let cases = [("open", 409), ("resolved", 200), ("gone", 200)]
  for c in cases {
    let (path, s, hub) = comment_book()
    let e = Edits::new()
    assert_eq(
      parts_of(
        handle_sheet(s, e, hub.comments, AddSheet, "{\"name\":\"T\"}"),
        e,
      ).0,
      200,
    )
    let _ = hub.comments.add(
      sheet="S",
      range=@core.Range::parse("A3").unwrap(),
      text="x",
      at="t",
    )
    assert_eq(save_reply(s, e, hub).0, 200)
    match c.0 {
      "resolved" => ignore(hub.comments.set_resolved("c1", true))
      "gone" =>
        assert_eq(
          send_rows(
            s,
            e,
            hub.comments,
            "delete",
            "{\"sheet\":\"S\",\"at\":2,\"count\":1,\"drop_comments\":true}",
          ).0,
          200,
        )
      _ => ()
    }
    let version = e.version.now
    let (status, reply, changed) = parts_of(
      handle_sheet(s, e, hub.comments, DeleteSheet, "{\"sheet\":\"S\"}"),
      e,
    )
    assert_eq(status, c.1, msg="\{c.0}: \{reply.stringify()}")
    if status == 409 {
      assert_false(changed)
      assert_eq(e.version.now, version)
      assert_eq(s.book.sheets().map(x => x.name()), ["S", "T"])
      assert_true(hub.comments.get("c1") is Some(_))
    }
    ignore(path)
  }
}

///|
async test "消したシートの解決済みのコメントは、ディスクにあれば保存まで残り、保存の後に足したものはすぐ消える" {
  let (path, s, hub) = comment_book()
  let e = Edits::new()
  assert_eq(
    parts_of(handle_sheet(s, e, hub.comments, AddSheet, "{\"name\":\"T\"}"), e).0,
    200,
  )
  let r = @core.Range::parse("A3").unwrap()
  let _ = hub.comments.add(sheet="S", range=r, text="x", at="t")
  assert_eq(save_reply(s, e, hub).0, 200)
  let _ = hub.comments.add(sheet="S", range=r, text="y", at="t")
  let _ = hub.comments.set_resolved("c1", true)
  let _ = hub.comments.set_resolved("c2", true)
  let (status, reply, _) = parts_of(
    handle_sheet(s, e, hub.comments, DeleteSheet, "{\"sheet\":\"S\"}"),
    e,
  )
  assert_eq(status, 200, msg=reply.stringify())
  assert_eq(get(reply, "comments_removed"), ["c1", "c2"])
  hub.save(s.unsaved_edits())
  assert_eq(reopened_sheets(path), [("c1", "S")])
  assert_eq(save_reply(s, e, hub).0, 200)
  assert_eq(reopened_sheets(path), [])
}

///|
test "unsaved_edits: 保存の後の行の編集とシートの編集を当てた順に並べる" {
  let (s, _) = file_state("<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>")
  let e = Edits::new()
  let hub = @comment.Comments::new()
  let rows = (sheet : String) => {
    assert_eq(
      send_rows(
        s,
        e,
        hub,
        "insert",
        "{\"sheet\":\"\{sheet}\",\"at\":0,\"count\":1}",
      ).0,
      200,
    )
  }
  rows("S")
  // ここまでを保存したとみなす
  s.saved_line_edits = 1
  rows("S")
  assert_eq(
    parts_of(
      handle_sheet(s, e, hub, RenameSheet, "{\"sheet\":\"S\",\"name\":\"T\"}"),
      e,
    ).0,
    200,
  )
  rows("T")
  assert_eq(
    parts_of(handle_sheet(s, e, hub, AddSheet, "{\"name\":\"N\"}"), e).0,
    200,
  )
  let ins : @core.LineEdit = Insert(axis=Rows, at=0, count=1, across=Whole)
  let want : Array[@core.BookEdit] = [
    Lines("S", ins),
    Sheet(Rename(from="S", to="T")),
    Lines("T", ins),
    Sheet(Add(name="N")),
  ]
  assert_eq(s.unsaved_edits().to_owned(), want)
  s.saved_line_edits = 3
  s.saved_sheet_edits = 1
  assert_eq(s.unsaved_edits().to_owned(), [Sheet(Add(name="N"))])
}

///|
test "active_after_edits: 選ばれていたシートの名前を、開いた後のシートの編集に合わせる" {
  // (名前, 編集, 期待)
  let cases : Array[(String, Array[@core.SheetEdit], String?)] = [
    ("編集が無い", [], Some("A")),
    (
      "名前を変えた（大文字小文字を問わない）",
      [Rename(from="a", to="B")],
      Some("B"),
    ),
    (
      "2 回名前を変えた",
      [Rename(from="A", to="B"), Rename(from="B", to="C")],
      Some("C"),
    ),
    (
      "ほかのシートを足して消した",
      [Add(name="X"), Delete(name="X")],
      Some("A"),
    ),
    ("消した", [Rename(from="A", to="B"), Delete(name="b")], None),
  ]
  for c in cases {
    assert_eq(active_after_edits("A", c.1), c.2, msg=c.0)
  }
}

///|
/// 間のシートを消しても 3D 参照の式の綴りは変わらないので、消す前の計算（Calc::sheet_readers）から計算し直す式を拾う。
test "POST /api/sheets/delete: 3D 参照の間のシートを消すと、綴りはそのままで値を計算し直す" {
  let s = write_state()
  let e = Edits::new()
  let hub = @comment.Comments::new()
  for name in ["B", "C"] {
    let (status, reply, _) = parts_of(
      handle_sheet(s, e, hub, AddSheet, "{\"name\":\"\{name}\"}"),
      e,
    )
    assert_eq(status, 200, msg=reply.stringify())
  }
  // シートは Zeta、Alpha、B、C の順。Alpha!A1 は Zeta!A1*10（= 10）
  for
    body in [
      "{\"sheet\":\"B\",\"cells\":[{\"at\":\"A1\",\"value\":5}]}", "{\"sheet\":\"C\",\"cells\":[{\"at\":\"A1\",\"value\":7}]}",
      "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"D1\",\"formula\":\"=SUM(Alpha:C!A1)\"}]}",
    ] {
    let (status, reply, _) = send(s, e, body)
    assert_eq(status, 200, msg=reply.stringify())
  }
  let d1 = () => {
    s.book
    .sheet("Zeta")
    .unwrap()
    .get(@core.CellRef::parse("D1").unwrap())
    .map(c => c.value)
  }
  assert_eq(d1(), Some(Number(22.0)))
  let (status, reply, _) = parts_of(
    handle_sheet(s, e, hub, DeleteSheet, "{\"sheet\":\"B\"}"),
    e,
  )
  assert_eq(status, 200, msg=reply.stringify())
  assert_eq(get(reply, "changed"), 1)
  assert_eq(d1(), Some(Number(17.0)))
  assert_eq(entry_at(s, "Zeta", "D1"), Formula("SUM(Alpha:C!A1)"))
}

///|
/// 循環の 2 つのセル（Alpha!C1 と C2）と、Zeta!A1 を読む D1 と D2、両方を足す D3 を書いた状態。
fn circular_state() -> (State, Edits) {
  let s = write_state()
  let e = Edits::new()
  let (status, reply, _) = send(
    s, e, "{\"sheet\":\"Alpha\",\"cells\":[{\"at\":\"C1\",\"formula\":\"C2\"},{\"at\":\"C2\",\"formula\":\"C1\"},{\"at\":\"D1\",\"formula\":\"Zeta!A1\"},{\"at\":\"D2\",\"formula\":\"Zeta!A1\"},{\"at\":\"D3\",\"formula\":\"D1+D2\"}]}",
  )
  assert_eq(status, 200, msg=reply.stringify()) catch {
    _ => abort("循環の状態を作れない")
  }
  (s, e)
}

///|
test "シートの名前の変更と削除の後も、循環の印を新しい名前で残す" {
  let (s, e) = circular_state()
  let hub = @comment.Comments::new()
  let marks = (sheet : String) => {
    "[{\"sheet\":\"\{sheet}\",\"at\":\"C1\"},{\"sheet\":\"\{sheet}\",\"at\":\"C2\"}]"
  }
  assert_eq(s.circular_json().stringify(), marks("Alpha"))
  let (status, reply, _) = parts_of(
    handle_sheet(
      s,
      e,
      hub,
      RenameSheet,
      "{\"sheet\":\"Alpha\",\"name\":\"Beta\"}",
    ),
    e,
  )
  assert_eq(status, 200, msg=reply.stringify())
  assert_eq(s.circular_json().stringify(), marks("Beta"))
  let (status, reply, _) = parts_of(
    handle_sheet(s, e, hub, DeleteSheet, "{\"sheet\":\"Zeta\"}"),
    e,
  )
  assert_eq(status, 200, msg=reply.stringify())
  assert_eq(s.circular_json().stringify(), marks("Beta"))
}

///|
test "シートの削除の changed は、消したシートを読む式とその下流を 1 回ずつ数える" {
  let (s, e) = circular_state()
  let (status, reply, _) = parts_of(
    handle_sheet(
      s,
      e,
      @comment.Comments::new(),
      DeleteSheet,
      "{\"sheet\":\"Zeta\"}",
    ),
    e,
  )
  assert_eq(status, 200, msg=reply.stringify())
  // #REF! になった Alpha!A1、D1、D2 と、D1 と D2 の両方の下流の D3
  assert_eq(get(reply, "changed"), 4)
}

///|
test "POST /api/sheets/move: 並びを変えて版を 1 つ上げ、同じ位置なら版を上げず、並べ替えの前の base の書き込みも通る" {
  let s = write_state()
  let e = Edits::new()
  let hub = @comment.Comments::new()
  let (status, reply, changed) = parts_of(
    handle_sheet(s, e, hub, MoveSheet, "{\"sheet\":\"alpha\",\"to\":0}"),
    e,
  )
  assert_eq(
    (status, changed, e.version.now),
    (200, true, 1),
    msg=reply.stringify(),
  )
  assert_eq(get(reply, "op"), "move")
  assert_eq(get(reply, "sheet"), "Alpha")
  assert_eq(get(reply, "from_index"), 1)
  assert_eq(get(reply, "to_index"), 0)
  // 式の綴りを書き換えない並べ替えは、逆の並べ替えで元に戻せる
  assert_eq(get(reply, "undoable"), true)
  assert_eq(get(reply, "sheets"), ["Alpha", "Zeta"])
  // 番地は変わらないので、並べ替えの前に読んだ版の書き込みも通る
  let (status, _, _) = send(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":5}],\"base\":0}",
  )
  assert_eq(status, 200)
  // 同じ位置へは何もせず、版も上げない
  let before = e.version.now
  let (status, reply, changed) = parts_of(
    handle_sheet(s, e, hub, MoveSheet, "{\"sheet\":\"Alpha\",\"to\":0}"),
    e,
  )
  assert_eq(
    (status, changed, e.version.now),
    (200, false, before),
    msg=reply.stringify(),
  )
  // 戻すと元の並び
  let (status, _, _) = parts_of(
    handle_sheet(s, e, hub, MoveSheet, "{\"sheet\":\"Alpha\",\"to\":1}"),
    e,
  )
  assert_eq(status, 200)
  assert_eq(s.book.sheets().map(x => x.name()), ["Zeta", "Alpha"])
}
