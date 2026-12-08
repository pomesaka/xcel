///|
/// シート S の sheetData の中身 rows から、ファイルから開いたブックの State を作る。
fn file_state(rows : String) -> (State, Bytes) {
  let bytes = @testbook.build(
    @testbook.with_part(
      @testbook.minimal_parts(),
      "xl/worksheets/sheet1.xml",
      Some(@testbook.sheet_xml(rows)),
    ),
  )
  let book = @xlsx.Book::open(bytes) catch { e => abort("\{e}") }
  (State::new("b.xlsx", File(path="/w/b.xlsx", book~), 46024.0), bytes)
}

///|
/// A1=1、B1==A1+1、C1 は計算できない式 c1 を、保存された値と一緒に持つ。
fn calc_rows(c1 : String) -> String {
  "<row r=\"1\"><c r=\"A1\"><v>1</v></c><c r=\"B1\"><f>A1+1</f><v>2</v></c>" +
  "<c r=\"C1\"><f>\{c1}</f><v>7</v></c></row>"
}

///|
fn write_s(s : State, e : Edits, a1 : String, value : Json) -> Unit raise {
  let body : Json = {
    "sheet": "S",
    "cells": [{ "at": Json::string(a1), "value": value }],
  }
  let (status, _, _) = send(s, e, body.stringify())
  assert_eq(status, 200)
}

///|
fn saved_bytes(s : State) -> Bytes {
  match save_bytes(s) {
    Ok((_, b)) => b
    Err(r) => abort(r.message)
  }
}

///|
fn cell_value(bytes : Bytes, a1 : String) -> @core.Value {
  let book = @xlsx.Book::open(bytes) catch { e => abort("\{e}") }
  match
    book.workbook.sheet_at(0).unwrap().get(@core.CellRef::parse(a1).unwrap()) {
    Some(c) => c.value
    None => Empty
  }
}

///|
test "save: full_calc_on_load は、計算できない式の値が古いまま残ったら立ち、下りない" {
  // (名前, シート, 順に書くセル, 期待する full_calc_on_load)
  let cases : Array[(String, String, Array[(String, Json)], Bool)] = [
    ("どちらも無い", calc_rows("Z9+1"), [], false),
    (
      "開いたときに値の無い計算できない式",
      "<row r=\"1\"><c r=\"A1\"><f>NOSUCHFN(1)</f></c></row>",
      [],
      true,
    ),
    (
      "下流が全部計算できる書き込み",
      calc_rows("NOSUCHFN(Z9)"),
      [("A1", Json::number(2.0))],
      false,
    ),
    (
      "下流に計算できない式がある書き込み",
      calc_rows("NOSUCHFN(A1)"),
      [("A1", Json::number(2.0))],
      true,
    ),
    (
      "その後で計算できない式を数で上書きしても下りない",
      calc_rows("NOSUCHFN(A1)"),
      [("A1", Json::number(2.0)), ("C1", Json::number(5.0))],
      true,
    ),
  ]
  for c in cases {
    let (s, _) = file_state(c.1)
    let e = Edits::new()
    for w in c.2 {
      write_s(s, e, w.0, w.1)
    }
    assert_eq(s.stale, c.3, msg=c.0)
    let (status, j) = match save_bytes(s) {
      Ok((path, _)) => (200, saved_json(path, e.version.now, s.stale))
      Err(r) => (r.status, error_json(r.message))
    }
    assert_eq(status, 200, msg=c.0)
    assert_eq(get(j, "full_calc_on_load"), Json::boolean(c.3), msg=c.0)
  }
}

///|
test "save: 何も書いていなければ、開いたときと同じバイト列を書く" {
  let (s, original) = file_state(calc_rows("Z9+1"))
  let e = Edits::new()
  let (path, bytes) = save_bytes(s).unwrap()
  assert_eq(path, "/w/b.xlsx")
  assert_eq(bytes, original)
  assert_eq(
    saved_json(path, e.version.now, s.stale).stringify(),
    "{\"saved\":\"/w/b.xlsx\",\"version\":0,\"saved_version\":0,\"full_calc_on_load\":false}",
  )
}

///|
test "save: 書いたセルと下流だけが変わり、保存しても版と人の変更の記録は変わらない" {
  let (s, original) = file_state(calc_rows("Z9+1"))
  let e = Edits::new()
  let body : Json = { "sheet": "S", "cells": [{ "at": "A1", "value": 5 }] }
  send(s, e, body.stringify(), writer=c1) |> ignore
  let changes = changes_json(s, e, e.human, false).stringify()
  let first = saved_bytes(s)
  let second = saved_bytes(s)
  assert_eq(first, second)
  assert_eq(e.version.now, 1)
  assert_eq(changes_json(s, e, e.human, false).stringify(), changes)
  // (セル, 元の値, 保存した値)
  let cells : Array[(String, @core.Value, @core.Value)] = [
    ("A1", Number(1.0), Number(5.0)),
    ("B1", Number(2.0), Number(6.0)),
    ("C1", Number(7.0), Number(7.0)),
  ]
  for c in cells {
    assert_eq(cell_value(original, c.0), c.1, msg=c.0)
    assert_eq(cell_value(first, c.0), c.2, msg=c.0)
  }
}

///|
test "save: 保存できないブックは 409 で断る" {
  let demo = write_state()
  assert_true(save_bytes(demo) is Err({ status: 409, .. }))
  // Book::save が書けない変更（シートを足す）
  let (s, _) = file_state(calc_rows("Z9+1"))
  s.book.add_sheet(@core.Sheet::new("Added")) |> ignore
  match save_bytes(s) {
    Err(r) => {
      assert_eq(r.status, 409)
      assert_true(r.message.contains("sheets"), msg=r.message)
    }
    Ok(_) => fail("保存できてしまった")
  }
}

///|
async test "write_atomic: 書けたら中身が変わり、書けなければ元のファイルを残す" {
  let dir = @fs.tmpdir(prefix="xcel-save")
  let path = dir + "/b.xlsx"
  @fs.write_binary(path, b"old")
  assert_true(write_atomic(path, b"new") is Ok(_))
  assert_eq(@fs.read_binary(path), b"new")
  assert_false(@fs.exists(path + ".xcel-saving"))
  // フォルダに書けなければ、一時ファイルを作れずに断る
  @fs.chmod(dir, 0o555)
  let refused = write_atomic(path, b"next")
  @fs.chmod(dir, 0o755)
  assert_true(refused is Err(_))
  assert_eq(@fs.read_binary(path), b"new")
  @fs.remove(dir, recursive=true)
}

///|
test "set: styles.xml の無いブックでは日付の形式を当てず、保存できるままにする" {
  let (s, _) = file_state(calc_rows("Z9+1"))
  let e = Edits::new()
  let body : Json = {
    "sheet": "S",
    "cells": [{ "at": "A1", "value": 46441, "num_fmt": 14 }],
  }
  let (status, reply, _) = send(s, e, body.stringify())
  assert_eq(status, 200)
  assert_false(get(reply, "written").stringify().contains("style_before"))
  assert_eq(s.book.styles.cell_formats.length(), 1)
  assert_true(save_bytes(s) is Ok(_))
}

///|
test "set: 書式の文字の num_fmt は numFmts に 1 つだけ足して当て、保存して開き直しても同じ文字" {
  let s = rules_state()
  let e = Edits::new()
  let dollar = "\"$\"#,##0"
  let set = (a1 : String) => {
    let body : Json = {
      "sheet": "タスク",
      "cells": [{ "at": Json::string(a1), "value": 1234, "num_fmt": dollar }],
    }
    send(s, e, body.stringify())
  }
  let styles = s.book.styles
  let before = styles.cell_formats.length()
  assert_eq(set("Z50").0, 200)
  assert_eq(set("Z51").0, 200)
  let sheet = s.book.sheet("タスク").unwrap()
  let style = (a1 : String) => {
    sheet.get(@core.CellRef::parse(a1).unwrap()).unwrap().style
  }
  // 2 つのセルは同じ書式で、書式は 1 つだけ増える
  assert_eq(style("Z50"), style("Z51"))
  assert_eq(styles.cell_formats.length(), before + 1)
  let id = styles.cell_formats[style("Z50")].num_fmt_id
  assert_true(id >= 164, msg="\{id}")
  assert_eq(styles.num_fmt_code(id), Some(dollar))
  assert_eq(shown(s, "タスク", "Z50"), "$1,234")
  let book = @xlsx.Book::open(saved_bytes(s)) catch { e => abort("\{e}") }
  let reopened = book.workbook
  let cell = reopened
    .sheet("タスク")
    .unwrap()
    .get(@core.CellRef::parse("Z50").unwrap())
    .unwrap()
  assert_eq(
    reopened.styles.num_fmt_code(
      reopened.styles.cell_formats[cell.style].num_fmt_id,
    ),
    Some(dollar),
  )
}

///|
test "set: 打った式はファイルの綴りで持って保存し、見せるときは接頭辞を外す" {
  let (s, _) = file_state("<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>")
  let e = Edits::new()
  // (セル, 打った式, ファイルの綴り, 見せる綴り)
  let cases = [
    (
      "B1", "textjoin(\",\", TRUE, A1:A1)", "_xlfn.TEXTJOIN(\",\",TRUE,A1:A1)", "TEXTJOIN(\",\",TRUE,A1:A1)",
    ),
    ("D1", "SEQUENCE(2)", "_xlfn.SEQUENCE(2)", "SEQUENCE(2)"),
    ("E1", "SUM(D1#)", "SUM(_xlfn.ANCHORARRAY(D1))", "SUM(D1#)"),
    (
      "F1", "SORT(D1:D2,1,-1)", "_xlfn._xlws.SORT(D1:D2,1,-1)", "SORT(D1:D2,1,-1)",
    ),
    ("G1", "LET(x,A1,x+1)", "_xlfn.LET(_xlpm.x,A1,_xlpm.x+1)", "LET(x,A1,x+1)"),
    ("H1", "SUM( A1 , 2 )", "SUM(A1,2)", "SUM(A1,2)"),
    // 端を切る参照は TRIMRANGE の呼び出しに直して持つ
    (
      "I1", "SUM(A1:.A3)", "SUM(_xlfn.TRIMRANGE(A1:A3,2,2))", "SUM(TRIMRANGE(A1:A3,2,2))",
    ),
    ("J1", "TRIMRANGE(A1:A3)", "_xlfn.TRIMRANGE(A1:A3)", "TRIMRANGE(A1:A3)"),
  ]
  for c in cases {
    let body : Json = {
      "sheet": "S",
      "cells": [{ "at": Json::string(c.0), "formula": Json::string(c.1) }],
    }
    let (status, reply, _) = send(s, e, body.stringify())
    assert_eq(status, 200, msg=c.1)
    let after = get(reply, "written").stringify()
    assert_true(
      after.contains(Json::string(c.3).stringify()),
      msg="\{c.1}: \{after}",
    )
  }
  let book = @xlsx.Book::open(saved_bytes(s)) catch { e => abort("\{e}") }
  let sheet = book.workbook.sheet_at(0).unwrap()
  for c in cases {
    let text = match sheet.get(@core.CellRef::parse(c.0).unwrap()) {
      Some({ formula: Some(f), .. }) => f.text
      _ => ""
    }
    assert_eq(text, c.2, msg=c.1)
  }
  assert_eq(cell_value(saved_bytes(s), "E1"), Number(3.0))
}

///|
/// A1:A3 に 1..3、B1:B3 に共有の式 =A1*2、C1 に普通の式 =SUM(A1:A3)、D1:D2 に共有の式 =SUM(A1:A2)、E5 に 9。
/// 値は保存された値と同じ。
fn shared_rows() -> String {
  "<row r=\"1\"><c r=\"A1\"><v>1</v></c><c r=\"B1\"><f t=\"shared\" ref=\"B1:B3\" si=\"0\">A1*2</f><v>2</v></c>" +
  "<c r=\"C1\"><f>SUM(A1:A3)</f><v>6</v></c>" +
  "<c r=\"D1\"><f t=\"shared\" ref=\"D1:D2\" si=\"1\">SUM(A1:A2)</f><v>3</v></c></row>" +
  "<row r=\"2\"><c r=\"A2\"><v>2</v></c><c r=\"B2\"><f t=\"shared\" si=\"0\"/><v>4</v></c>" +
  "<c r=\"D2\"><f t=\"shared\" si=\"1\"/><v>5</v></c></row>" +
  "<row r=\"3\"><c r=\"A3\"><v>3</v></c><c r=\"B3\"><f t=\"shared\" si=\"0\"/><v>6</v></c></row>" +
  "<row r=\"5\"><c r=\"E5\"><v>9</v></c></row>"
}

///|
test "save: 移動して元に戻してから保存すると、開いたときと同じバイト列を書く" {
  // (名前, 動かす範囲, 先)
  let cases : Array[(String, String, String)] = [
    ("値の範囲ごと動かす", "A1:A3", "G1"),
    ("範囲の参照の片方の端だけを動かす", "A1", "G1"),
    ("普通の式を上書きする", "E5", "C1"),
    ("共有の式を動かす", "B1:B3", "G1"),
    ("共有の式を上書きする", "E5", "B2"),
    (
      "共有の式の範囲の参照の片方の端だけを動かす", "A2", "G2",
    ),
  ]
  for c in cases {
    let (s, original) = file_state(shared_rows())
    let e = Edits::new()
    let cs = @comment.Comments::new()
    let (status, moved, _) = send_move(s, e, cs, {
      "sheet": "S",
      "from": Json::string(c.1),
      "to": Json::string(c.2),
    })
    assert_eq(status, 200, msg=c.0)
    let (status, _, _) = send_move(
      s,
      e,
      cs,
      undo_of(moved),
      writer=Human(client="web"),
    )
    assert_eq(status, 200, msg=c.0)
    assert_true(saved_bytes(s) == original, msg=c.0)
  }
}

///|
test "save: 普通の式を値で上書きして元に戻してから保存すると、開いたときと同じバイト列を書く" {
  let (s, original) = file_state(shared_rows())
  let e = Edits::new()
  let (_, reply, _) = send(
    s,
    e,
    "{\"sheet\":\"S\",\"cells\":[{\"at\":\"B2\",\"value\":5}]}",
    writer=c1,
  )
  let (status, _, _) = send(s, e, revert_body(reply), writer=c1)
  assert_eq(status, 200)
  assert_true(saved_bytes(s) == original)
}

///|
test "save: _xlfn. を付けずに書かれた共有の式の基準を、値で上書きして元に戻すと、保存は元の <f> を写す" {
  let rows = "<row r=\"1\"><c r=\"A1\"><v>1</v></c><c r=\"B1\" t=\"str\"><f t=\"shared\" ref=\"B1:B2\" si=\"0\">TEXTJOIN(\",\",TRUE,A1)</f><v>1</v></c></row>" +
    "<row r=\"2\"><c r=\"A2\"><v>2</v></c><c r=\"B2\" t=\"str\"><f t=\"shared\" si=\"0\"/><v>2</v></c></row>"
  let (s, original) = file_state(rows)
  let e = Edits::new()
  let (_, reply, _) = send(
    s,
    e,
    "{\"sheet\":\"S\",\"cells\":[{\"at\":\"B1\",\"value\":5}]}",
    writer=c1,
  )
  let (status, _, _) = send(s, e, revert_body(reply), writer=c1)
  assert_eq(status, 200)
  assert_true(saved_bytes(s) == original)
  // 基準の値が変わっても、元の <f> を写して組を保つ（組のほかのセルが基準を失わない）
  write_s(s, e, "A1", Json::number(3.0))
  let formula = (bytes : Bytes, a1 : String) => {
    let book = @xlsx.Book::open(bytes) catch { e => abort("\{e}") }
    book.workbook
    .sheet_at(0)
    .unwrap()
    .get(@core.CellRef::parse(a1).unwrap())
    .bind(c => c.formula)
  }
  let saved = saved_bytes(s)
  for a1 in ["B1", "B2"] {
    assert_eq(formula(saved, a1), formula(original, a1), msg=a1)
  }
  assert_eq(cell_value(saved_bytes(s), "B1"), Text("3"))
}

///|
async test "save: saved_version は保存が通ったときだけ今の版になり、book と changes の返事に出る" {
  let (_, s, hub) = comment_book()
  let e = Edits::new()
  let versions = () => {
    let b = book_reply(s, e)
    let c = changes_json(s, e, e.human, false)
    (get(b, "version"), get(b, "saved_version"), get(c, "saved_version"))
  }
  assert_eq(
    versions(),
    (Json::number(0.0), Json::number(0.0), Json::number(0.0)),
  )
  let body : Json = { "sheet": "S", "cells": [{ "at": "A1", "value": 5 }] }
  send(s, e, body.stringify(), writer=c1) |> ignore
  // 書いた後は版だけが上がる（エージェントの xcel set も同じ口を通る）
  assert_eq(
    versions(),
    (Json::number(1.0), Json::number(0.0), Json::number(0.0)),
  )
  let (status, reply) = save_reply(s, e, hub)
  assert_eq(status, 200, msg=reply.stringify())
  assert_eq(get(reply, "saved_version"), Json::number(1.0))
  assert_eq(
    versions(),
    (Json::number(1.0), Json::number(1.0), Json::number(1.0)),
  )
  // 保存できない変更（シートを足す）で断られたら、saved_version は変えない
  s.book.add_sheet(@core.Sheet::new("Added")) |> ignore
  assert_eq(save_reply(s, e, hub).0, 409)
  assert_eq(e.version.saved, 1)
}

///|
async test "write_atomic: 置き換えたファイルは元の mode を引き継ぐ" {
  // 644 は umask の既定と同じ、600 は既定より bit が少ない、664 は umask が落とす bit を持つ
  for mode in [0o644, 0o600, 0o664] {
    let dir = @fs.tmpdir(prefix="xcel-save")
    let path = dir + "/b.xlsx"
    @fs.write_binary(path, b"old")
    @fs.chmod(path, mode)
    assert_true(write_atomic(path, b"new") is Ok(_))
    assert_eq(@fs.read_binary(path), b"new")
    assert_eq(file_mode(path), Some(mode), msg="\{mode}")
    @fs.remove(dir, recursive=true)
  }
}

///|
test "write_failure_text: 分けた訳には直し方を書き、分けられなかった訳は OS の言い方を見せる" {
  // (訳, 含む文字)。パスに access や read-only を含んでも訳は変わらない
  let path = "/access/read-only/b.xlsx"
  let cases : Array[(WriteFailure, Array[String])] = [
    (ReadOnly, ["読み取り専用", "chmod u+w"]),
    (Denied("EACCES"), ["フォルダに書く権限が無い"]),
    (Other("ENOSPC: no space"), ["書けなかった", "ENOSPC: no space"]),
  ]
  for c in cases {
    let t = write_failure_text(path, c.0)
    assert_true(t.has_prefix(path), msg=t)
    for want in c.1 {
      assert_true(t.contains(want), msg=t)
    }
  }
}

///|
async test "write_failure_of: 権限の誤りは Denied、ほかは Other に分ける" {
  // (誤り, Denied か)
  let cases : Array[(Error, Bool)] = [
    (@os_error.OsError::from_errno(13, context="/access/b.xlsx"), true),
    (@os_error.OsError::from_errno(1, context="x"), true),
    (@os_error.OsError::from_errno(30, context="x"), true),
    (@os_error.OsError::from_errno(28, context="/access/read-only"), false),
    (Failure("permission"), false),
  ]
  for c in cases {
    assert_eq(write_failure_of(c.0) is Denied(_), c.1, msg="\{c.0}")
  }
}

///|
async test "save: 書けないときは断り、中身と mode と saved_version を変えず、一時ファイルを残さない" {
  // (ファイルの mode, フォルダの mode, 読み取り専用の断りか)
  let cases : Array[(Int32, Int32, Bool)] = [
    (0o444, 0o755, true),
    // group は書けるが持ち主は書けない。bit に w が 1 つでもあれば書けると見る作りを落とす
    (0o464, 0o755, true),
    // ファイルは書けるがフォルダが書けない
    (0o644, 0o555, false),
  ]
  for c in cases {
    let (file, folder, read_only) = c
    let (path, s, hub) = comment_book()
    let dir = path
      .clamped_view(end=path.length() - "/b.xlsx".length())
      .to_owned()
    let e = Edits::new()
    let body : Json = { "sheet": "S", "cells": [{ "at": "A1", "value": 5 }] }
    send(s, e, body.stringify(), writer=c1) |> ignore
    let before = @fs.read_binary(path)
    @fs.chmod(path, file)
    @fs.chmod(dir, folder)
    let (status, reply) = save_reply(s, e, hub)
    let after = @fs.read_binary(path)
    let mode = file_mode(path)
    let left = @fs.exists(path + ".xcel-saving")
    @fs.chmod(dir, 0o755)
    @fs.chmod(path, 0o644)
    let msg = "\{file} \{folder} \{reply.stringify()}"
    assert_true(status != 200, msg~)
    if read_only {
      assert_eq(status, 409, msg~)
      assert_eq(
        get(reply, "error"),
        Json::string(write_failure_text(path, ReadOnly)),
        msg~,
      )
    }
    assert_eq(after, before, msg~)
    assert_eq(mode, Some(file), msg~)
    assert_false(left, msg~)
    assert_eq(e.version.saved, 0, msg~)
    // 書き込みを許せば、同じ変更をそのまま保存できる
    assert_eq(save_reply(s, e, hub).0, 200, msg~)
    assert_eq(e.version.saved, 1, msg~)
    @fs.remove(dir, recursive=true)
  }
}

///|
/// ブックを保存したとみなす（save_reply がファイルに書けた後と同じ State::saved_through を通す）。
fn pretend_saved(s : State, cs : @comment.Comments) -> Unit {
  s.saved_through(
    s.book.line_edits().length(),
    s.book.sheet_edits().length(),
    cs,
  )
}

///|
/// ファイルに書くコメント c1 の（範囲, 1 つ目の返事の変えた範囲）。ファイルはディスクの xlsx の番地で書く。
fn file_place_of_c1(s : State, cs : @comment.Comments) -> (Json, Json) {
  guard cs.to_file_json(s.unsaved_edits())
    is Object({ "comments": Array(items), .. }) else {
    abort("コメントのファイルの形が違う")
  }
  guard items.search_by(c => get(c, "id") == "c1") is Some(k) else {
    abort("c1 が無い")
  }
  let c = items[k]
  guard get(c, "thread") is Array(thread) else { abort("thread が無い") }
  guard get(thread[1], "changed") is Array(changed) else {
    abort("changed が無い")
  }
  (get(c, "range"), get(changed[0], "range"))
}
