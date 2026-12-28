///|
/// テスト用のブック。シートの並びは Zeta、Alpha（名前の順と逆）。
/// Zeta: A1=1、B1==A1+1、C1:C2 は配列数式 =A1:A2。Alpha: A1==Zeta!A1*10。
fn write_state() -> State {
  State::new(Built(write_book()), 46024.0)
}

///|
/// write_state のブック。State を作る前に足したいもの（名前の定義など）があるテストが使う。
fn write_book() -> @core.Workbook {
  let wb = @core.Workbook::new()
  let z = @core.SheetDraft::new("Zeta")
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  z.set(at("A1"), @core.Cell::new(Number(1.0))) |> ignore
  z.set(at("B1"), @core.Cell::new(Empty, formula=@core.Formula::normal("A1+1")))
  |> ignore
  z.set(
    at("C1"),
    @core.Cell::new(Empty, formula={
      text: "A1:A2",
      kind: Array(@core.Range::parse("C1:C2").unwrap()),
    }),
  )
  |> ignore
  let a = @core.SheetDraft::new("Alpha")
  a.set(
    at("A1"),
    @core.Cell::new(Empty, formula=@core.Formula::normal("Zeta!A1*10")),
  )
  |> ignore
  wb.add_sheet(z) |> ignore
  wb.add_sheet(a) |> ignore
  wb
}

///|
/// 本文を送り、（状態の番号, 返事, change を流すか）。
fn send(
  s : State,
  e : Edits,
  body : String,
  writer~ : Writer = Agent,
) -> (Int32, Json, Bool) {
  parts_of(handle_set(s, e, body, writer~), e)
}

///|
/// テストの画面の書き手（x-xcel-client で c1 を名乗る）。
let c1 : Writer = Human(client="c1")

///|
/// x-xcel-client の名乗り c の書き手（空ならエージェント）。
fn as_writer(c : String) -> Writer {
  Writer::of_header(Some(c))
}

///|
fn get(j : Json, key : String) -> Json {
  match j {
    Object(o) => o.get(key).unwrap_or(Json::null())
    _ => Json::null()
  }
}

///|
/// テストが返事の JSON を見る。サーバーの changes_reply で組み、画面の ChangesReply::of_json で同じ値に読み戻せることも確かめる。
fn changes_json(s : State, e : Edits, log : ChangeLog, clear : Bool) -> Json {
  let r = changes_reply(s, e, log, clear)
  let j = r.to_json()
  if @view.ChangesReply::of_json(j) != Ok(r) {
    abort("changes の返事を読み戻せない: " + j.stringify())
  }
  j
}

///|
/// シート sheet のセル a1 の中身。
fn entry_at(s : State, sheet : String, a1 : String) -> @view.Entry {
  @view.entry_of_cell(
    s.book.sheet(sheet).unwrap().get(@core.CellRef::parse(a1).unwrap()),
  )
}

///|
fn shown(s : State, sheet : String, a1 : String) -> String {
  match
    @view.cell_view(
      s.book,
      s.book.sheet(sheet).unwrap(),
      @core.CellRef::parse(a1).unwrap(),
    ) {
    Some(v) => v.text
    None => ""
  }
}

///|
test "set: 書いて版を 1 上げ、written と、同じシートで変わったセルの表示を返す" {
  let s = write_state()
  let e = Edits::new()
  let (status, reply, changed) = send(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":2}]}",
  )
  assert_eq(status, 200)
  assert_true(changed)
  assert_eq(e.version.now, 1)
  assert_eq(
    get(reply, "written").stringify(),
    "[{\"at\":\"A1\",\"before\":{\"value\":1},\"after\":{\"value\":2}}]",
  )
  let cells = get(reply, "cells").stringify()
  assert_true(cells.contains("{\"at\":\"A1\",\"text\":\"2\"}"), msg=cells)
  assert_true(cells.contains("{\"at\":\"B1\",\"text\":\"3\"}"), msg=cells)
  // 別のシートで変わったセル（Alpha!A1）は cells に入れない
  assert_eq(shown(s, "Alpha", "A1"), "20")
  assert_false(cells.contains("20"), msg=cells)
}

///|
test "set: 式は = が付いていてもいなくても、= を除いて持つ" {
  for f in ["=A1*2", "A1*2"] {
    let s = write_state()
    let e = Edits::new()
    let (status, _, _) = send(
      s,
      e,
      "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"D1\",\"formula\":\"\{f}\"}]}",
    )
    assert_eq(status, 200, msg=f)
    assert_eq(entry_at(s, "Zeta", "D1"), Formula("A1*2"), msg=f)
    assert_eq(shown(s, "Zeta", "D1"), "2", msg=f)
  }
}

///|
test "set: 1 つの要求でいくつのセルを書いても、版は 1 だけ上がる" {
  let s = write_state()
  let e = Edits::new()
  let (_, reply, changed) = send(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":2},{\"at\":\"F9\",\"value\":3}]}",
  )
  assert_true(changed)
  assert_eq(e.version.now, 1)
  guard get(reply, "written") is Array(written) else { fail("written") }
  assert_eq(written.length(), 2)
}

///|
test "set: 断るときは 1 つも書かず、版も上げない" {
  let ok = "{\"at\":\"A1\",\"value\":9}"
  let cases : Array[(String, Int32)] = [
    ("{\"sheet\":\"Zeta\",\"cells\":[]}", 400),
    ("{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\"}]}", 400),
    ("{\"sheet\":\"Zeta\",\"cells\":[\{ok},{\"at\":\"ZZZ\",\"value\":1}]}", 400),
    (
      "{\"sheet\":\"Zeta\",\"cells\":[\{ok},{\"at\":\"B2\",\"formula\":\"=1+\"}]}",
      400,
    ),
    ("{\"sheet\":\"Nope\",\"cells\":[\{ok}]}", 404),
    ("{\"sheet\":\"Zeta\",\"cells\":[\{ok}],\"base\":1}", 400),
    ("{\"sheet\":\"Zeta\",\"cells\":[\{ok}],\"base\":-1}", 400),
    // 同じセルを 2 回書く本文
    ("{\"sheet\":\"Zeta\",\"cells\":[\{ok},{\"at\":\"a1\",\"value\":3}]}", 400),
    // 式の先頭の = が 2 つ（Excel も打った式を誤りにする）
    (
      "{\"sheet\":\"Zeta\",\"cells\":[\{ok},{\"at\":\"B2\",\"formula\":\"==A1\"}]}",
      400,
    ),
    (
      "{\"sheet\":\"Zeta\",\"cells\":[\{ok},{\"at\":\"B2\",\"formula\":\"= =A1\"}]}",
      400,
    ),
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    let (status, reply, changed) = send(s, e, c.0)
    assert_eq(status, c.1, msg=c.0)
    assert_true(get(reply, "error") is String(_), msg=c.0)
    assert_false(changed, msg=c.0)
    assert_eq(e.version.now, 0, msg=c.0)
    assert_eq(entry_at(s, "Zeta", "A1"), Value(Number(1.0)), msg=c.0)
  }
}

///|
test "set: base が今の版と同じか古ければ書く" {
  let s = write_state()
  let e = Edits::new()
  let body = (base : Int32, v : Int32) => {
    "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":\{v}}],\"base\":\{base}}"
  }
  assert_eq(send(s, e, body(0, 5)).0, 200)
  assert_eq(send(s, e, body(1, 6)).0, 200)
  assert_eq(send(s, e, body(0, 7)).0, 200)
  assert_eq(e.version.now, 3)
}

///|
test "set: expect が今と違うセルと、配列数式の範囲の一部は書かずに skipped" {
  let cases : Array[(String, String, Bool)] = [
    // (cells, skipped の JSON, 書いたか)
    ("{\"at\":\"A1\",\"value\":2,\"expect\":{\"value\":1}}", "[]", true),
    (
      "{\"at\":\"A1\",\"value\":2,\"expect\":{\"value\":7}}", "[{\"at\":\"A1\",\"why\":\"changed\",\"now\":{\"value\":1}}]",
      false,
    ),
    ("{\"at\":\"D9\",\"value\":2,\"expect\":{\"value\":null}}", "[]", true),
    (
      "{\"at\":\"C2\",\"value\":2}", "[{\"at\":\"C2\",\"why\":\"array\",\"now\":{\"value\":0},\"owner\":\"C1\"}]",
      false,
    ),
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    let (status, reply, changed) = send(
      s,
      e,
      "{\"sheet\":\"Zeta\",\"cells\":[\{c.0}]}",
    )
    assert_eq(status, 200, msg=c.0)
    assert_eq(
      get(reply, "skipped").stringify(),
      c.1,
      msg=c.0 + " " + reply.stringify(),
    )
    assert_eq(changed, c.2, msg=c.0)
    assert_eq(e.version.now, if c.2 { 1 } else { 0 }, msg=c.0)
  }
  // 配列数式の持ち主（左上）も書かない（書くと普通の式に変わる）
  let s0 = write_state()
  let e0 = Edits::new()
  let (_, reply, changed) = send(
    s0, e0, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"C1\",\"value\":2}]}",
  )
  assert_false(changed)
  assert_eq(
    get(reply, "skipped").stringify(),
    "[{\"at\":\"C1\",\"why\":\"array\",\"now\":{\"formula\":\"A1:A2\"},\"owner\":\"C1\"}]",
  )
  // 書いたセルと skipped が混ざると、版は 1 上がり、change は流す
  let s = write_state()
  let e = Edits::new()
  let (_, reply, changed) = send(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":2},{\"at\":\"C2\",\"value\":2}]}",
  )
  assert_true(changed)
  assert_eq(e.version.now, 1)
  assert_eq(get(reply, "skipped").stringify().contains("array"), true)
}

///|
/// changes の [[シート, 番地, before, after], ...]。
fn change_list(s : State, e : Edits, clear~ : Bool = false) -> String {
  match get(changes_json(s, e, e.human, clear), "changes") {
    Array(list) =>
      list
      .map(c => {
        "\{get(c, "sheet").stringify()} \{get(c, "at").stringify()} \{get(c, "before").stringify()} \{get(c, "after").stringify()}"
      })
      .join("\n")
    _ => "?"
  }
}

///|
test "changes: 人（x-xcel-client を名乗る）の書き込みだけを、セルごとに最初の before で記録する" {
  let s = write_state()
  let e = Edits::new()
  let human = (a1 : String, v : String) => {
    send(
      s,
      e,
      "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"\{a1}\",\"value\":\{v}}]}",
      writer=c1,
    )
  }
  let agent = (a1 : String, v : String, writer : Writer) => {
    send(
      s,
      e,
      "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"\{a1}\",\"value\":\{v}}]}",
      writer~,
    )
  }
  human("A1", "2") |> ignore
  human("A1", "3") |> ignore
  agent("D1", "5", Agent) |> ignore
  // 空の名乗りもエージェント
  agent("D2", "5", Writer::of_header(Some(""))) |> ignore
  // 下流の B1 は再計算で変わったが、人が書いたのは A1 だけ
  assert_eq(change_list(s, e), "\"Zeta\" \"A1\" {\"value\":1} {\"value\":3}")
  // 人の後にエージェントが同じセルを書くと、人の変更の記録から外す
  agent("A1", "4", Agent) |> ignore
  assert_eq(change_list(s, e), "")
}

///|
test "changes: 元に戻したセルは出さず、シートの並び、行、列の順に出す" {
  let s = write_state()
  let e = Edits::new()
  let human = (sheet : String, a1 : String, v : String) => {
    send(
      s,
      e,
      "{\"sheet\":\"\{sheet}\",\"cells\":[{\"at\":\"\{a1}\",\"value\":\{v}}]}",
      writer=c1,
    )
  }
  human("Zeta", "A1", "2") |> ignore
  human("Zeta", "A1", "1") |> ignore
  assert_eq(change_list(s, e), "")
  human("Alpha", "A1", "7") |> ignore
  human("Zeta", "A2", "7") |> ignore
  human("Zeta", "B1", "7") |> ignore
  assert_eq(
    change_list(s, e),
    "\"Zeta\" \"B1\" {\"formula\":\"A1+1\"} {\"value\":7}\n\"Zeta\" \"A2\" {\"value\":null} {\"value\":7}\n\"Alpha\" \"A1\" {\"formula\":\"Zeta!A1*10\"} {\"value\":7}",
  )
}

///|
test "changes の clear: 返してから記録を消す。その後の before は clear した時点の中身" {
  let s = write_state()
  let e = Edits::new()
  let human = (v : String) => {
    send(
      s,
      e,
      "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":\{v}}]}",
      writer=c1,
    )
  }
  human("2") |> ignore
  assert_eq(
    change_list(s, e, clear=true),
    "\"Zeta\" \"A1\" {\"value\":1} {\"value\":2}",
  )
  assert_eq(change_list(s, e), "")
  assert_eq(e.version.now, 1)
  human("3") |> ignore
  assert_eq(change_list(s, e), "\"Zeta\" \"A1\" {\"value\":2} {\"value\":3}")
}

///|
/// 返事の written を戻す本文（画面の元に戻すと同じ @view.revert_body を通す）。
fn revert_body(reply : Json) -> String {
  let r = @view.SetReply::of_json(reply).unwrap()
  @view.revert_body(r.sheet, r.written, version=Some(r.version))
  .to_json()
  .stringify()
}

///|
test "元に戻す: before を書き戻すと元の中身に戻り、ほかで変わっていれば戻さない" {
  // 式のセルを値で書いて戻すと、式に戻り、下流も再計算される
  let s = write_state()
  let e = Edits::new()
  let (_, reply, _) = send(
    s,
    e,
    "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"B1\",\"value\":50}]}",
    writer=c1,
  )
  assert_eq(shown(s, "Zeta", "B1"), "50")
  let (status, back, _) = send(s, e, revert_body(reply), writer=c1)
  assert_eq(status, 200)
  assert_eq(get(back, "skipped").stringify(), "[]")
  assert_eq(entry_at(s, "Zeta", "B1"), Formula("A1+1"))
  assert_eq(shown(s, "Zeta", "B1"), "2")
  assert_eq(change_list(s, e), "")
  // 空だったセルに書いて戻すと、input は ""
  let (_, reply, _) = send(
    s,
    e,
    "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"E5\",\"value\":\"x\"}]}",
    writer=c1,
  )
  send(s, e, revert_body(reply), writer=c1) |> ignore
  let sheet = s.book.sheet("Zeta").unwrap()
  assert_eq(
    get(
      cell_input_json(s, e, sheet, @core.CellRef::parse("E5").unwrap()),
      "input",
    ),
    Json::string(""),
  )
  // 戻す前にエージェントが書き換えていれば、戻さずに skipped で返す
  let (_, reply, _) = send(
    s,
    e,
    "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":2}]}",
    writer=c1,
  )
  send(s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":8}]}")
  |> ignore
  let (_, back, changed) = send(s, e, revert_body(reply), writer=c1)
  assert_false(changed)
  assert_eq(
    get(back, "skipped").stringify(),
    "[{\"at\":\"A1\",\"why\":\"changed\",\"now\":{\"value\":8}}]",
  )
  assert_eq(entry_at(s, "Zeta", "A1"), Value(Number(8.0)))
}

///|
test "book と cell の返事に version、book にエージェントの書き込みの数。--demo の path は null" {
  let s = write_state()
  let e = Edits::new()
  send(s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":2}]}")
  |> ignore
  let b = book_reply(s, e).to_json()
  // CLI と画面が読む BookReply で読み戻して同じになる
  assert_eq(@view.BookReply::of_json(b), Ok(book_reply(s, e)))
  assert_eq(get(b, "version"), Json::number(1.0))
  assert_eq(get(b, "path"), Json::null())
  // x-xcel-client を名乗らない書き込みはエージェントの書き込み
  assert_eq(get(b, "agent_writes"), Json::number(1.0))
  let sheet = s.book.sheet("Zeta").unwrap()
  let c = cell_input_json(s, e, sheet, @core.CellRef::parse("B1").unwrap())
  assert_eq(get(c, "input"), Json::string("=A1+1"))
  assert_eq(get(c, "version"), Json::number(1.0))
  assert_eq(
    get(changes_json(s, e, e.human, false), "version"),
    Json::number(1.0),
  )
}

///|
test "pending_changes: 並び順の無いセル（シートが無い）は出さず、before は最初の中身、版は最後に書いた版、操作は合わせたもの" {
  let log = ChangeLog::new()
  let k = (sheet : String) => {
    ({ sheet, at: { row: 0, col: 0, }, } : @calc.CellKey)
  }
  log.track(k("A"), Value(Number(1.0)), op=SetCells(styled=false), version=1)
  log.track(k("A"), Formula("B1", Normal), op=Move, version=3)
  log.track(k("Gone"), Value(Number(1.0)), op=SetCells(styled=false), version=2)
  let out = pending_changes(
    log.cells,
    key => if key.sheet == "A" { Some(0) } else { None },
    _ => Value(Number(5.0)),
  )
  assert_eq(out.length(), 1)
  assert_eq(out[0].1, { before: Value(Number(1.0)), op: Move, version: 3, })
}

///|
test "set: 中身の変わらない書き込みは書かず、版も上げない" {
  let s = write_state()
  let e = Edits::new()
  // (本文, 書き手)
  let cases : Array[(String, Writer)] = [
    ("{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":1}]}", c1),
    ("{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"D4\",\"value\":null}]}", Agent),
    (
      "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"B1\",\"formula\":\"=A1+1\"}]}",
      Agent,
    ),
  ]
  for c in cases {
    let (body, writer) = c
    let (status, reply, changed) = send(s, e, body, writer~)
    assert_eq(status, 200, msg=body)
    assert_false(changed, msg=body)
    assert_eq(get(reply, "written").stringify(), "[]", msg=body)
    assert_eq(get(reply, "skipped").stringify(), "[]", msg=body)
  }
  assert_eq(e.version.now, 0)
  assert_eq(change_list(s, e), "")
}

///|
/// シート Zeta のセル a1 の書式の番号。セルが無ければ None。
fn style_at(s : State, a1 : String) -> Int32? {
  s.book
  .sheet("Zeta")
  .unwrap()
  .get(@core.CellRef::parse(a1).unwrap())
  .map(c => c.style)
}

///|
test "set: 標準のセルにだけ打った形の形式を当て、元に戻すと書式も戻る" {
  let s = write_state()
  let e = Edits::new()
  let date = (a1 : String, extra : String) => {
    "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"\{a1}\",\"value\":46441\{extra}}]}"
  }
  let (_, reply, _) = send(s, e, date("D1", ",\"num_fmt\":14"), writer=c1)
  let derived = style_at(s, "D1").unwrap()
  assert_true(derived != 0)
  assert_eq(s.book.styles.cell_formats[derived].num_fmt_id, 14)
  assert_eq(
    get(reply, "written").stringify(),
    "[{\"at\":\"D1\",\"before\":{\"value\":null},\"after\":{\"value\":46441},\"style_before\":0,\"style_after\":\{derived}}]",
  )
  assert_eq(shown(s, "Zeta", "D1"), "2/23/2027")
  // 同じ形式をもう一度当てても、書式は増えない（どのセルに当てるかの決まりは src/view の plan_write のテスト）
  send(s, e, date("E1", ",\"num_fmt\":14"), writer=c1) |> ignore
  assert_eq(style_at(s, "E1"), Some(derived))
  // 元に戻すと、中身と書式が書く前に戻る
  let (_, back, _) = send(s, e, revert_body(reply), writer=c1)
  assert_eq(get(back, "skipped").stringify(), "[]")
  assert_eq(entry_at(s, "Zeta", "D1"), Value(Empty))
  assert_eq(style_at(s, "D1"), Some(0))
}

///|
test "set: 改行のある文字は折り返しを当て、元に戻すと書式も戻る" {
  let s = write_state()
  let e = Edits::new()
  let text = (a1 : String, t : String) => {
    "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"\{a1}\",\"value\":\"\{t}\"}]}"
  }
  let (_, reply, _) = send(s, e, text("D1", "a\\nb"), writer=c1)
  let wrapped = style_at(s, "D1").unwrap()
  assert_true(s.book.styles.cell_formats[wrapped].wrap)
  assert_eq(
    get(reply, "written").stringify(),
    "[{\"at\":\"D1\",\"before\":{\"value\":null},\"after\":{\"value\":\"a\\nb\"},\"style_before\":0,\"style_after\":\{wrapped}}]",
  )
  // もう 1 つのセルにも同じ書式を使い回す（どのセルに当てるかの決まりは src/view の plan_write のテスト）
  send(s, e, text("E1", "c\\nd"), writer=c1) |> ignore
  assert_eq(style_at(s, "E1"), Some(wrapped))
  // 元に戻すと、中身と書式が書く前に戻る
  let (_, back, _) = send(s, e, revert_body(reply), writer=c1)
  assert_eq(get(back, "skipped").stringify(), "[]")
  assert_eq(entry_at(s, "Zeta", "D1"), Value(Empty))
  assert_eq(style_at(s, "D1"), Some(0))
}

///|
test "set: 書いた後に書式が替わったセルは、元に戻すで値も書式も戻さない" {
  let s = write_state()
  let e = Edits::new()
  let (_, reply, _) = send(
    s,
    e,
    "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"D1\",\"value\":46441,\"num_fmt\":14}]}",
    writer=c1,
  )
  // 間にエージェントが同じセルを太字にした
  assert_eq(
    parts_of(
      handle_format(s, e, "{\"sheet\":\"Zeta\",\"range\":\"D1\",\"bold\":true}"),
      e,
    ).0,
    200,
  )
  let bold = style_at(s, "D1").unwrap()
  let (status, back, changed) = send(s, e, revert_body(reply), writer=c1)
  assert_eq((status, changed), (200, false))
  assert_eq(
    get(back, "skipped").stringify(),
    "[{\"at\":\"D1\",\"why\":\"changed\",\"now\":{\"value\":46441},\"style_now\":\{bold}}]",
  )
  assert_eq(style_at(s, "D1"), Some(bold))
  assert_eq(entry_at(s, "Zeta", "D1"), Value(Number(46441.0)))
}

///|
test "set: 書式の表に無い style は書かず invalid で返し、読める書式の文字は numFmts に足して当てる" {
  // (書式の欄, 断るか)。どの書式を断るかの決まりは src/view の plan_write のテスト。ここは返事の形と、書式の表に足すことを見る
  let cases : Array[(String, Bool)] = [
    ("\"style\":99,\"style_expect\":0", true),
    ("\"num_fmt\":\"\\\"$\\\"#,##0\"", false),
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    let (_, reply, changed) = send(
      s,
      e,
      "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"D1\",\"value\":1,\{c.0}}]}",
    )
    assert_eq(changed, !c.1, msg=c.0)
    assert_eq(
      get(reply, "skipped").stringify().contains("\"why\":\"invalid\""),
      c.1,
      msg=c.0,
    )
    assert_eq(style_at(s, "D1") is None, c.1, msg=c.0)
    assert_eq(
      s.book.styles.cell_formats.length(),
      if c.1 {
        1
      } else {
        2
      },
      msg=c.0,
    )
  }
}

///|
test "set の返事と book の返事は、ブック全体の今の循環を circular で返し、無ければ空の配列" {
  let s = write_state()
  let e = Edits::new()
  assert_eq(get(book_reply(s, e).to_json(), "circular"), [])
  let (_, reply, _) = send(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"formula\":\"B1\"}]}",
  )
  let want : Json = [
    { "sheet": "Zeta", "at": "A1" },
    { "sheet": "Zeta", "at": "B1" },
  ]
  assert_eq(get(reply, "circular"), want)
  // 打ったばかりの循環の式は、前の値が無いので 0
  assert_eq(shown(s, "Zeta", "A1"), "0")
  // 循環と関係の無いセルを書いても、ほかのシートの循環を返し続ける
  let (_, reply, _) = send(
    s, e, "{\"sheet\":\"Alpha\",\"cells\":[{\"at\":\"B1\",\"value\":5}]}",
  )
  assert_eq(get(reply, "circular"), want)
  assert_eq(get(book_reply(s, e).to_json(), "circular"), want)
  // 循環を壊すと空になる
  let (_, reply, _) = send(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":1}]}",
  )
  assert_eq(get(reply, "circular"), [])
}

///|
test "保存された値のある循環のブックを開くと、book の返事に circular が入る" {
  let (s, _) = file_state(
    "<row r=\"1\"><c r=\"A1\"><f>B1+1</f><v>7</v></c><c r=\"B1\"><f>A1</f><v>7</v></c></row>",
  )
  let e = Edits::new()
  assert_eq(get(book_reply(s, e).to_json(), "circular"), [
    { "sheet": "S", "at": "A1" },
    { "sheet": "S", "at": "B1" },
  ])
  assert_eq(shown(s, "S", "A1"), "7")
}

///|
test "set: style_set は今の書式に関わらず当て、値が同じでも書式が違えば書く" {
  let s = write_state()
  let e = Edits::new()
  let n = s.book.styles.with_num_fmt(0, 14).value
  // (名前, 本文, 書き手, 状態, 版, A1 の書式)
  let cases : Array[(String, String, Writer, Int32, Int32, Int32)] = [
    (
      "値が同じで書式だけ違う",
      "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":1,\"style_set\":\{n}}]}",
      Human(client="c"),
      200,
      1,
      n,
    ),
    (
      "値も書式も同じなら書かない",
      "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":1,\"style_set\":\{n}}]}",
      Human(client="c"),
      200,
      1,
      n,
    ),
    (
      "表に無い番号は書かずに invalid",
      "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":5,\"style_set\":999}]}",
      Agent,
      200,
      1,
      n,
    ),
    (
      "num_fmt と一緒には書けない",
      "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":5,\"style_set\":0,\"num_fmt\":14}]}",
      Agent,
      400,
      1,
      n,
    ),
  ]
  for c in cases {
    let (status, _, _) = send(s, e, c.1, writer=c.2)
    assert_eq(status, c.3, msg=c.0)
    assert_eq(e.version.now, c.4, msg=c.0)
    let style = s.book
      .sheet("Zeta")
      .unwrap()
      .get(@core.CellRef::parse("A1").unwrap())
      .unwrap().style
    assert_eq(style, c.5, msg=c.0)
  }
  // 書式だけを変えた書き込みは、人の変更の記録に入れない
  assert_eq(e.human.cells.length(), 0)
}

///|
test "set: cells は 1 回に cell_write_limit セルまで" {
  let s = write_state()
  let e = Edits::new()
  let body = (n : Int32) => {
    let cells = Array::makei(n, i => "{\"at\":\"D\{i + 1}\",\"value\":1}")
    "{\"sheet\":\"Zeta\",\"cells\":[" + cells.join(",") + "]}"
  }
  let (status, reply, _) = send(s, e, body(@view.cell_write_limit + 1))
  assert_eq(status, 400)
  assert_true(get(reply, "error").stringify().contains("65536"))
  let (status, _, _) = send(s, e, body(3))
  assert_eq(status, 200)
}

///|
test "range_input_json: 範囲のセルの打った形、表示の文字、書式の番号を行ごとに返す" {
  let s = write_state()
  let zeta = s.book.sheet("Zeta").unwrap()
  let (status, j) = range_input_json(s, zeta, "a1:b2")
  assert_eq(status, 200)
  assert_eq(
    get(j, "rows").stringify(),
    "[[{\"value\":1,\"text\":\"1\",\"style\":0},{\"formula\":\"A1+1\",\"text\":\"2\",\"style\":0}],[{\"value\":null,\"text\":\"\",\"style\":0},{\"value\":null,\"text\":\"\",\"style\":0}]]",
  )
  // (名前, 範囲, 状態)
  let cases : Array[(String, String, Int32)] = [
    ("範囲でない", "zz", 400),
    ("上限を越える", "A1:B32769", 400),
    ("上限ちょうど", "A1:B32768", 200),
  ]
  for c in cases {
    assert_eq(range_input_json(s, zeta, c.1).0, c.2, msg=c.0)
  }
}

///|
test "set: 式の限りを超える式は、超えた限りを error に書いて断る。接頭辞を足して限りを超える式は書ける" {
  let deep = "(".repeat(4000) + "1" + ")".repeat(4000)
  let why = try {
    @formula.parse(deep) |> ignore
    ""
  } catch {
    @formula.ParseError(message~, ..) => message
  }
  let s = write_state()
  let e = Edits::new()
  let (status, reply, changed) = send(
    s,
    e,
    "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"B2\",\"formula\":\"=\{deep}\"}]}",
  )
  assert_eq(status, 400)
  assert_true(get(reply, "error") is String(m) && m.contains(why))
  assert_false(changed)
  assert_eq(e.version.now, 0)
  // 打った綴りで 8,192 文字。サーバーが `_xlfn.` と `_xlpm.` を足して持つ
  let text = "a".repeat(8192 - 16)
  let long = "LET(x,\\\"" + text + "\\\",LEN(x))"
  let (status, _, _) = send(
    s,
    e,
    "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"B2\",\"formula\":\"=\{long}\"}]}",
  )
  assert_eq(status, 200)
}

///|
test "GET /api/cell: HYPERLINK の式のセルだけ link に評価した行き先を返し、書いた値に追う" {
  let s = write_state()
  let e = Edits::new()
  let (status, reply, _) = send(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"D1\",\"formula\":\"HYPERLINK(\\\"https://example.com/\\\"&A1,\\\"開く\\\")\"}]}",
  )
  assert_eq(status, 200, msg=reply.stringify())
  let sheet = s.book.sheet("Zeta").unwrap()
  let link = at => {
    guard cell_input_json(s, e, sheet, @core.CellRef::parse(at).unwrap())
      is Object(o) else {
      fail("オブジェクトでない")
    }
    o.get("link")
  }
  assert_eq(link("D1"), Some(Json::string("https://example.com/1")))
  assert_eq(link("B1"), None)
  assert_eq(link("A1"), None)
  let (status, _, _) = send(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":7}]}",
  )
  assert_eq(status, 200)
  assert_eq(link("D1"), Some(Json::string("https://example.com/7")))
}

///|
test "GET /api/cell: Google の書き出しの包みの式のセルだけ google に元の式を返す" {
  let s = write_state()
  let e = Edits::new()
  let (status, reply, _) = send(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"D1\",\"formula\":\"IFERROR(__xludf.DUMMYFUNCTION(\\\"=GOOGLEFINANCE(\\\"\\\"X\\\"\\\")\\\"),5)\"},{\"at\":\"D2\",\"formula\":\"IFERROR(__xludf.DUMMYFUNCTION(\\\"\\\"\\\"COMPUTED_VALUE\\\"\\\"\\\"),6)\"}]}",
  )
  assert_eq(status, 200, msg=reply.stringify())
  let sheet = s.book.sheet("Zeta").unwrap()
  let google = at => {
    guard cell_input_json(s, e, sheet, @core.CellRef::parse(at).unwrap())
      is Object(o) else {
      fail("オブジェクトでない")
    }
    o.get("google")
  }
  assert_eq(
    google("D1"),
    Some({ "formula": Json::string("GOOGLEFINANCE(\"X\")") }),
  )
  assert_eq(google("D2"), Some({ "array_part": true }))
  assert_eq(google("A1"), None)
  // 包みの式は計算し、IFERROR が書き出した値を返す
  assert_eq(
    sheet.get(@core.CellRef::parse("D1").unwrap()).map(c => c.value),
    Some(Number(5.0)),
  )
}

///|
test "set: /api/book の today で打った日付と時刻を読み、標準のセルには打った形の形式を、日付の形式のセルには形式を変えずに書く" {
  let s = write_state()
  let e = Edits::new()
  // write_state の今日は 2026/1/2
  let today = match get(book_reply(s, e).to_json(), "today") {
    Number(n, ..) => n.to_int()
    _ => panic()
  }
  assert_eq(today, 46024)
  // E 列を日付の形式（14）にしておく
  for r in 1..<=8 {
    send(
      s,
      e,
      "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"E\{r}\",\"value\":1,\"num_fmt\":14}]}",
    )
    |> ignore
  }
  // (打った文字, 標準のセル D に出る文字, 日付の形式のセル E に出る文字)
  let cases : Array[(String, String, String)] = [
    ("12/2", "2-Dec", "12/2/2026"),
    ("1/5", "5-Jan", "1/5/2026"),
    ("1月5日", "5-Jan", "1/5/2026"),
    ("5-Jan", "5-Jan", "1/5/2026"),
    ("9:30", "9:30", "1/0/1900"),
    ("2026/1/2", "1/2/2026", "1/2/2026"),
    ("1.2", "1.2", "1/1/1900"),
    ("2.1.1", "2.1.1", "2.1.1"),
  ]
  for i, c in cases {
    let typed = @view.parse_input(c.0, today=Some(today))
    let cell = (col : String) => {
      let o = match typed.entry.to_json() {
        Object(o) => o
        _ => panic()
      }
      o["at"] = Json::string("\{col}\{i + 1}")
      if typed.num_fmt is Some(Builtin(n)) {
        o["num_fmt"] = Json::number(n.to_double())
      }
      Json::object(o).stringify()
    }
    send(s, e, "{\"sheet\":\"Zeta\",\"cells\":[\{cell("D")},\{cell("E")}]}")
    |> ignore
    assert_eq(shown(s, "Zeta", "D\{i + 1}"), c.1, msg=c.0)
    assert_eq(shown(s, "Zeta", "E\{i + 1}"), c.2, msg=c.0)
  }
}

///|
/// write_state の Zeta の A2:A3 に、行だけで決まる $A1 と列だけで決まる A$1 を比べて太字と塗りを当てる規則
/// （評価器が部分木の値を控える形）を足し、A2 に 2 を書いた状態。A2 は A1 が 5 より大きいと太字で赤く塗る。
fn bold_rule_state() -> (State, Edits) {
  let s = write_state()
  let e = Edits::new()
  let z = s.book.sheet("Zeta").unwrap()
  s.book.styles.dxfs.push({
    num_fmt: None,
    bold: Some(true),
    italic: None,
    font_color: None,
    fill: Some(Solid(Rgb(0xFFFF0000))),
  })
  z
  .add_conditional_format({
    ranges: [@core.Range::parse("A2:A3").unwrap()],
    rules: [
      {
        kind: Expression("AND($A1>5,A$1>5)"),
        priority: 1,
        stop_if_true: false,
        dxf: Some(s.book.styles.dxfs.length() - 1),
      },
    ],
  })
  .unwrap()
  // 文字の無いセルは塊に入らないので、A2 に値を置く
  send(s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A2\",\"value\":2}]}")
  |> ignore
  (s, e)
}

///|
test "GET /api/cells: 条件付き書式は、書き込みの後の塊を新しい値で当てる" {
  let (s, e) = bold_rule_state()
  let z = s.book.sheet("Zeta").unwrap()
  let bold_a2 = () => {
    guard s.chunk_json(z, 0, 0, e.version.now) is Some(j) else {
      fail("塊が無い")
    }
    let mut bold = false
    @view.each_chunk_cell(j, d => {
      if d.row == 1 && d.col == 0 && (d.flags & @view.FLAG_BOLD) != 0 {
        bold = true
      }
    })
    bold
  }
  assert_false(bold_a2())
  let (status, _, _) = send(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A1\",\"value\":9}]}",
  )
  assert_eq(status, 200)
  assert_true(bold_a2())
}

///|
test "GET /api/cells と POST /api/read の cf: 重複の規則は、書き込みの後の値の数で塗る" {
  let s = write_state()
  let e = Edits::new()
  let z = s.book.sheet("Zeta").unwrap()
  s.book.styles.dxfs.push({
    num_fmt: None,
    bold: Some(true),
    italic: None,
    font_color: None,
    fill: Some(Solid(Rgb(0xFFFF0000))),
  })
  z
  .add_conditional_format({
    ranges: [@core.Range::parse("A2:A3").unwrap()],
    rules: [
      {
        kind: DuplicateValues,
        priority: 1,
        stop_if_true: false,
        dxf: Some(s.book.styles.dxfs.length() - 1),
      },
    ],
  })
  .unwrap()
  send(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A2\",\"value\":1},{\"at\":\"A3\",\"value\":2}]}",
  )
  |> ignore
  // 塊の中で太字のセルの行（0 から）
  let bold_rows = () => {
    guard s.chunk_json(z, 0, 0, e.version.now) is Some(j) else {
      fail("塊が無い")
    }
    let rows = []
    @view.each_chunk_cell(j, d => {
      if d.col == 0 && (d.flags & @view.FLAG_BOLD) != 0 {
        rows.push(d.row)
      }
    })
    rows.sort()
    rows
  }
  // xcel cf が塗る行の数
  let painted = () => {
    let body = @view.ReadQuery::Cf(
      sheet=Some("Zeta"),
      range=@core.Range::parse("A2:A3"),
      header_row=None,
      rule=None,
    ).to_json()
    let (status, j) = read_reply(s, e, body.stringify())
    assert_eq(status, 200, msg=j.stringify())
    // 同じ塗りが続く行は bands にまとまる
    guard j is Object(o) &&
      o.get("bars") is Some(Array(bars)) &&
      o.get("bands") is Some(Array(bands)) else {
      fail("bars か bands が無い: " + j.stringify())
    }
    bands.fold(init=bars.length(), (n, b) => {
      guard b is Object(o) && o.get("row_count") is Some(Number(k, ..)) else {
        fail("row_count が無い")
      }
      n + k.to_int()
    })
  }
  assert_eq(bold_rows(), [])
  assert_eq(painted(), 0)
  let (status, _, _) = send(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"A3\",\"value\":1}]}",
  )
  assert_eq(status, 200)
  assert_eq(bold_rows(), [1, 2])
  assert_eq(painted(), 2)
}

///|
test "元に戻す: 書き戻す式は、書く前の種類（普通の式か、こぼれる式か）で置く" {
  // (名前, 書く前に打つ式（None なら write_state の B1 の普通の式のまま）, 期待する種類が普通の式か)
  let cases : Array[(String, String?, Bool)] = [
    ("ファイルの普通の式", None, true),
    ("人が打った式", Some("A1+2"), false),
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    if c.1 is Some(f) {
      let (status, _, _) = send(
        s,
        e,
        "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"B1\",\"formula\":\"\{f}\"}]}",
      )
      assert_eq(status, 200, msg=c.0)
    }
    let (_, reply, _) = send(
      s,
      e,
      "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"B1\",\"value\":50}]}",
      writer=c1,
    )
    let (status, _, _) = send(s, e, revert_body(reply), writer=c1)
    assert_eq(status, 200, msg=c.0)
    let kind = s.book
      .sheet("Zeta")
      .unwrap()
      .get(@core.CellRef::parse("B1").unwrap())
      .unwrap().formula.unwrap().kind
    assert_eq(kind is Normal, c.2, msg=c.0)
  }
}

///|
test "POST /api/set: メモのあるセルに書いても、中身を消しても、xlsx のメモは残る" {
  let wb = write_book()
  let at = @core.CellRef::parse("D4").unwrap()
  let memo : @core.Note = Memo({ author: "x", at: None, text: "n", })
  // メモは xlsx から読むもので、口では書けないので、State を作る前のブックに置く
  wb
  .setup_writer()
  .set(wb.sheet("Zeta").unwrap(), at, @core.Cell::new(Empty, note=memo))
  |> ignore
  let s = State::new(Built(wb), 46024.0)
  let e = Edits::new()
  for
    body in [
      "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"D4\",\"value\":5}]}", "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"D4\",\"value\":null}]}",
    ] {
    assert_eq(send(s, e, body).0, 200, msg=body)
    assert_eq(
      s.book.sheet("Zeta").unwrap().get(at).bind(c => c.note),
      Some(memo),
      msg=body,
    )
  }
}

///|
test "set: 表の見出しに、列の名前にそろえると今と同じになる値を書いても、書かず版も上げない" {
  let wb = @core.Workbook::new()
  let z = @core.SheetDraft::new("Zeta")
  z.set({ row: 0, col: 0, }, @core.Cell::new(Text("Column1"))) |> ignore
  z.set({ row: 0, col: 1, }, @core.Cell::new(Text("b"))) |> ignore
  wb.add_sheet(z) |> ignore
  wb
  .add_table("Zeta", {
    name: "T1",
    range: @core.Range::parse("A1:B3").unwrap(),
    header_rows: 1,
    totals_rows: 0,
    columns: [
      { name: "Column1", calculated: None, totals_formula: None, },
      { name: "b", calculated: None, totals_formula: None, },
    ],
    auto_filter: None,
  })
  .unwrap()
  let s = State::new(Built(wb), 46024.0)
  let e = Edits::new()
  // (本文の cells, 書くか)
  let cases : Array[(String, Bool)] = [
    ("[{\"at\":\"A1\",\"value\":\"\"}]", false),
    ("[{\"at\":\"B1\",\"value\":\"c\"}]", true),
  ]
  for c in cases {
    let v = e.version.now
    let (_, reply, _) = send(s, e, "{\"sheet\":\"Zeta\",\"cells\":\{c.0}}")
    assert_eq(get(reply, "written") != Json::array([]), c.1, msg=c.0)
    assert_eq(e.version.now == v + 1, c.1, msg=c.0)
  }
}

///|
/// POST /api/move に送る。
fn post_move(
  s : State,
  e : Edits,
  cs : @comment.Comments,
  body : String,
  writer~ : Writer = Agent,
) -> (Int32, Json, Bool) {
  parts_of(handle_move(s, e, cs, body, writer~), e)
}

///|
/// POST /api/sort に送る。
fn post_sort(
  s : State,
  e : Edits,
  cs : @comment.Comments,
  body : String,
  writer~ : Writer = Agent,
) -> (Int32, Json, Bool) {
  parts_of(handle_sort(s, e, cs, body, writer~), e)
}

///|
test "POST /api/set: 罫線のある行の下に書式の無い行を書くと、書き込みは通り、hints で知らせる" {
  let wb = @core.Workbook::new()
  let st = wb.styles
  st.borders.push({
    ..@core.Border::none(),
    bottom: Some({ style: Thin, color: None, }),
  })
  st.cell_formats.push(@core.CellFormat::new(border_id=st.borders.length() - 1))
  let boxed = st.cell_formats.length() - 1
  let d = @core.SheetDraft::new("S")
  d.set({ row: 10, col: 0, }, @core.Cell::new(Text("x"), style=boxed)).unwrap()
  d.set({ row: 10, col: 1, }, @core.Cell::new(Text("y"), style=boxed)).unwrap()
  wb.add_sheet(d) |> ignore
  let s = State::new(Built(wb), 46024.0)
  let e = Edits::new()
  let (status, reply, changed) = send(
    s, e, "{\"sheet\":\"S\",\"cells\":[{\"at\":\"A12\",\"value\":\"a\"},{\"at\":\"B12\",\"value\":\"30%\"}]}",
  )
  assert_eq((status, changed, e.version.now), (200, true, 1))
  guard get(reply, "written") is Array(written) else {
    fail("written が無い")
  }
  assert_eq(written.length(), 2)
  guard get(reply, "hints") is Array(hints) else {
    fail("hints が無い: " + reply.stringify())
  }
  assert_eq(hints.map(h => (get(h, "range"), get(h, "above"))), [
    (Json::string("A12:B12"), Json::string("A11:B11")),
  ])
  // 書式のある行の下でなければ、欄を書かない
  let (_, reply, _) = send(
    s, e, "{\"sheet\":\"S\",\"cells\":[{\"at\":\"A20\",\"value\":\"a\"}]}",
  )
  assert_eq(get(reply, "hints"), Json::null())
}

///|
test "POST /api/set: 人（画面）の書き込みの返事には、エージェントなら付く hints を書かない" {
  // (書き手, hints を書くか)
  let cases : Array[(Writer, Bool)] = [(Agent, true), (c1, false)]
  for c in cases {
    let wb = @core.Workbook::new()
    let st = wb.styles
    st.borders.push({
      ..@core.Border::none(),
      bottom: Some({ style: Thin, color: None, }),
    })
    st.cell_formats.push(
      @core.CellFormat::new(border_id=st.borders.length() - 1),
    )
    let d = @core.SheetDraft::new("S")
    d.set({ row: 10, col: 0, }, @core.Cell::new(Text("x"), style=1)).unwrap()
    wb.add_sheet(d) |> ignore
    let s = State::new(Built(wb), 46024.0)
    let e = Edits::new()
    let (status, reply, _) = send(
      s,
      e,
      "{\"sheet\":\"S\",\"cells\":[{\"at\":\"A12\",\"value\":\"a\"}]}",
      writer=c.0,
    )
    assert_eq(status, 200)
    assert_eq(get(reply, "hints") is Array([_, ..]), c.1, msg=reply.stringify())
  }
}

///|
test "book_reply: 起動したときに決めたビルドの印を build に出し、決められなければ欄を書かない" {
  let e = Edits::new()
  // (名前, State の印)
  let cases : Array[(String, String?)] = [
    ("印がある", Some("0123456789abcdef")),
    ("読めなかった", None),
  ]
  for c in cases {
    let s = State::new(Built(write_book()), 46024.0, build=c.1)
    let b = book_reply(s, e)
    assert_eq(b.build, c.1, msg=c.0)
    guard b.to_json() is Object(o) else { fail("\{c.0}: object でない") }
    assert_eq(o.get("build") is Some(_), c.1 is Some(_), msg=c.0)
  }
}
