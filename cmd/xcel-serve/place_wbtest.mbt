///|
test "already_open: 同じブックを開いたサーバーが無ければ起動し、あれば開いているポートを入れて断る" {
  let book = "/w/a.xlsx"
  let a1 : @local.RunningServer = { port: 4848, pid: 1, book: Some(book), }
  let a2 : @local.RunningServer = { port: 4850, pid: 2, book: Some(book), }
  let b : @local.RunningServer = {
    port: 4849,
    pid: 3,
    book: Some("/w/b.xlsx"),
  }
  // どのサーバーが合うかの組み合わせは lookup_server の表（cmd/local）が見る。ここは断りの文の形だけ
  // (説明, 記録, 期待)
  let cases : Array[(String, Array[@local.RunningServer], String?)] = [
    ("別のブックだけ", [b], None),
    (
      "1 つが開いている",
      [b, a1],
      Some(
        "/w/a.xlsx は、動いている xcel-serve（ポート 4848）が開いている。そのサーバーを使うか、止めてから起動する",
      ),
    ),
    (
      "2 つが開いている",
      [a1, b, a2],
      Some(
        "/w/a.xlsx は、動いている xcel-serve（ポート 4848、4850）が開いている。そのサーバーを使うか、止めてから起動する",
      ),
    ),
  ]
  for c in cases {
    assert_eq(already_open(c.1, book), c.2, msg=c.0)
  }
}

///|
test "rename_target: 同じフォルダの .xlsx の名前だけを受け、新しい絶対パスにする" {
  let path = "/w/b.xlsx"
  // (新しい名前, 期待。Err は断ること)
  let cases : Array[(String, Result[String, Unit])] = [
    ("c.xlsx", Ok("/w/c.xlsx")),
    ("C.XLSX", Ok("/w/C.XLSX")),
    ("..xlsx", Ok("/w/..xlsx")),
    ("見積.xlsx", Ok("/w/見積.xlsx")),
    ("sub/c.xlsx", Err(())),
    ("../c.xlsx", Err(())),
    ("c.xls", Err(())),
    ("c.xlsx.bak", Err(())),
    (".", Err(())),
    ("..", Err(())),
    (".xlsx", Err(())),
    ("", Err(())),
    ("c\u0000.xlsx", Err(())),
    ("b.xlsx", Err(())),
    // macOS の既定のファイルシステムでは同じファイル
    ("B.xlsx", Err(())),
  ]
  for c in cases {
    assert_eq(rename_target(path, c.0).map_err(_ => ()), c.1, msg=c.0)
  }
}

///|
/// tmpdir に b.xlsx（中身 "x"）と、comments が真ならコメントのファイル（中身 "c"）を置き、その置き場とフォルダを返す。
async fn placed(comments : Bool) -> (BookPlace, String) {
  let dir = @fs.tmpdir(prefix="xcel-rename")
  let path = dir + "/b.xlsx"
  @fs.write_text(path, "x")
  if comments {
    @fs.write_text(comments_path(path), "c")
  }
  (BookPlace::at(path), dir)
}

///|
/// フォルダの中のファイルの名前を、辞書順に。
async fn names_in(dir : String) -> Array[String] {
  let names = @fs.readdir(dir)
  names.sort_by((a, b) => a.lexical_compare(b))
  names
}

///|
async test "BookPlace::rename: xlsx とコメントのファイルを動かし、path と記録を書き換える。コメントのファイルが無ければ xlsx だけ" {
  for comments in [true, false] {
    let (place, dir) = placed(comments)
    defer @async.protect_from_cancel(() => @fs.remove(dir, recursive=true))
    let records = dir + "/servers"
    place.record = Some((records, 4871))
    let done = match place.rename("c.xlsx") {
      Ok(d) => d
      Err(_) => abort("動かせない")
    }
    let moved = [(dir + "/b.xlsx", dir + "/c.xlsx")]
    if comments {
      moved.push((dir + "/b.xlsx.xcel.json", dir + "/c.xlsx.xcel.json"))
    }
    assert_eq(done.moved, moved, msg="comments=\{comments}")
    assert_eq(done.warning, None)
    assert_eq(place.path, dir + "/c.xlsx")
    assert_eq(place.file(), "c.xlsx")
    assert_eq(
      names_in(dir),
      if comments {
        ["c.xlsx", "c.xlsx.xcel.json", "servers"]
      } else {
        ["c.xlsx", "servers"]
      },
    )
    assert_eq(@fs.read_text(dir + "/c.xlsx"), "x")
    assert_eq(
      @local.running_servers_in(records, @local.pid_alive).map(s => s.book),
      [Some(dir + "/c.xlsx")],
    )
  }
}

///|
async test "BookPlace::rename: 動かす先に xlsx かコメントのファイルがあれば、何も動かさずに 409 で断る" {
  // (説明, 先に置くファイル)
  let cases : Array[(String, String)] = [
    ("xlsx", "c.xlsx"),
    ("コメントのファイルだけ", "c.xlsx.xcel.json"),
  ]
  for c in cases {
    let (place, dir) = placed(true)
    defer @async.protect_from_cancel(() => @fs.remove(dir, recursive=true))
    @fs.write_text(dir + "/" + c.1, "先")
    let got = match place.rename("c.xlsx") {
      Err(Refused(r)) => r.status
      _ => 0
    }
    assert_eq(got, 409, msg=c.0)
    assert_eq(place.path, dir + "/b.xlsx", msg=c.0)
    assert_eq(@fs.read_text(dir + "/b.xlsx"), "x", msg=c.0)
    assert_eq(@fs.read_text(dir + "/" + c.1), "先", msg=c.0)
  }
}

///|
async test "BookPlace::rename: 元の xlsx が無ければ 409 で断る" {
  let (place, dir) = placed(false)
  defer @async.protect_from_cancel(() => @fs.remove(dir, recursive=true))
  @fs.remove(place.path)
  assert_true(place.rename("c.xlsx") is Err(Refused({ status: 409, .. })))
  assert_eq(place.path, dir + "/b.xlsx")
}

///|
async test "BookPlace::rename: コメントのファイルを動かせなければ xlsx を戻し、戻すのにも失敗すれば動いたままのものを返す" {
  // (説明, 戻しも失敗させるか)
  for undo_fails in [false, true] {
    let (place, dir) = placed(true)
    defer @async.protect_from_cancel(() => @fs.remove(dir, recursive=true))
    let calls : Array[(String, String)] = []
    // コメントのファイルを動かすのと、（undo_fails なら）xlsx を戻すのを失敗させる
    let mover = async fn(from : String, to : String) -> Unit {
      calls.push((from, to))
      if from.has_suffix(".xcel.json") ||
        (undo_fails && to.has_suffix("/b.xlsx")) {
        fail("動かせない")
      }
      fs_move(from, to)
    }
    let b = dir + "/b.xlsx"
    let c = dir + "/c.xlsx"
    match (undo_fails, place.rename("c.xlsx", mover~)) {
      (false, Err(RolledBack(_))) =>
        assert_eq(names_in(dir), ["b.xlsx", "b.xlsx.xcel.json"])
      (true, Err(Stranded(moved~, ..))) => {
        assert_eq(moved, [(b, c)])
        assert_eq(names_in(dir), ["b.xlsx.xcel.json", "c.xlsx"])
      }
      _ => abort("undo_fails=\{undo_fails} の結果が違う")
    }
    // xlsx、コメントのファイル（失敗）、xlsx の戻しの順に呼ぶ
    assert_eq(calls, [(b, c), (comments_path(b), comments_path(c)), (c, b)])
    // 戻せたら path は元のまま。xlsx が新しい名前に残ったら、次の保存がそこに書くよう path を合わせる
    assert_eq(
      place.path,
      if undo_fails {
        c
      } else {
        b
      },
      msg="undo_fails=\{undo_fails}",
    )
  }
}

///|
async test "rename_reply: 保存していない変更は持ったまま動かし、版を変えず、後の保存とコメントは新しい名前に書く" {
  let (path, s, hub) = comment_book()
  let dir = path[:path.rev_find("/").unwrap()].to_owned()
  defer @async.protect_from_cancel(() => @fs.remove(dir, recursive=true))
  let e = Edits::new()
  let body : Json = { "sheet": "S", "cells": [{ "at": "A1", "value": 5 }] }
  send(s, e, body.stringify()) |> ignore
  let (status, reply, event) = rename_reply(s, "{\"name\": \"c.xlsx\"}")
  assert_eq(status, 200, msg=reply.stringify())
  let to = dir + "/c.xlsx"
  assert_eq(
    @view.RenameReply::of_json(reply).map(r => (r.path, r.file)),
    Ok((to, "c.xlsx")),
  )
  assert_eq(
    event.map(j => j.stringify()),
    Some(({ "path": Json::string(to), "file": "c.xlsx" } : Json).stringify()),
  )
  // 保存はしていない
  assert_eq((e.version.now, e.version.saved), (1, 0))
  let b = book_reply(s, e)
  assert_eq((b.file, b.path), ("c.xlsx", Some(to)))
  assert_eq(hub.book_path(), Some(to))
  // 後の保存とコメントは新しい名前に書き、元の名前を作り直さない
  let (saved, _) = save_reply(s, e, hub)
  assert_eq(saved, 200)
  let _ = hub.comments.add(
    sheet="S",
    range=@core.Range::parse("A1").unwrap(),
    text="t",
    at="t1",
  )
  hub.save(s.unsaved_edits())
  assert_eq(names_in(dir), ["c.xlsx", "c.xlsx.xcel.json"])
  let disk = @xlsx.Book::open(@fs.read_binary(to)) catch {
    err => abort("\{err}")
  }
  assert_eq(
    disk.workbook
    .sheet("S")
    .unwrap()
    .get(@core.CellRef::parse("A1").unwrap())
    .map(c => c.value),
    Some(@core.Value::Number(5.0)),
  )
}

///|
async test "rename_reply: --demo と、読めない本文は断る" {
  let wb = @core.Workbook::new()
  let s = State::new(Built(wb), 46024.0)
  // (本文, 期待の状態の番号)
  let cases : Array[(String, Int32)] = [
    ("{\"name\": \"c.xlsx\"}", 409),
    ("{}", 400),
    ("{\"name\": 1}", 400),
    ("[]", 400),
    ("c.xlsx", 400),
  ]
  for c in cases {
    assert_eq(rename_reply(s, c.0).0, c.1, msg=c.0)
  }
}

///|
async test "BookPlace::rename: 動かしている間に始めた保存とコメントの書き出しは、終わるのを待って新しい名前に書く" {
  let (path, s, hub) = comment_book()
  let dir = path[:path.rev_find("/").unwrap()].to_owned()
  defer @async.protect_from_cancel(() => @fs.remove(dir, recursive=true))
  // コメントのファイルを置き、動かすのを 2 回にする（xlsx の後にもう 1 回待つ所ができる）
  hub.save(s.unsaved_edits())
  let e = Edits::new()
  guard s.opened.place() is Some(place) else { abort("置き場が無い") }
  let saved = []
  @async.with_task_group(async fn(g) {
    let mover = async fn(from : String, to : String) -> Unit {
      fs_move(from, to)
      // xlsx を動かした直後、path を書き換える前に、保存とコメントの書き出しを始める
      if to.has_suffix("/c.xlsx") {
        g.spawn_bg(async fn() { saved.push(save_reply(s, e, hub).0) })
        g.spawn_bg(async fn() { hub.save(s.unsaved_edits()) })
      }
    }
    assert_true(place.rename("c.xlsx", mover~) is Ok(_))
  })
  assert_eq(saved, [200])
  // 元の名前のファイルを作り直していない
  assert_eq(names_in(dir), ["c.xlsx", "c.xlsx.xcel.json"])
}

///|
test "rename_answer: 記録を書き直せなければ 200 に warning、途中の失敗は 500 で、戻せなかったものを moved に出す" {
  // 動かせたときの path、file、event は rename_reply のテストが見る
  let moved = [("/w/b.xlsx", "/w/c.xlsx")]
  let to = "/w/c.xlsx"
  // (説明, 結果, 期待の（状態の番号, 返事, event）)
  let cases : Array[
    (String, Result[RenameDone, RenameFailure], (Int32, String, String?)),
  ] = [
    (
      "記録を書き直せない",
      Ok({ moved, warning: Some("記録の誤り"), }),
      (
        200,
        "{\"path\":\"/w/c.xlsx\",\"file\":\"c.xlsx\",\"moved\":[{\"from\":\"/w/b.xlsx\",\"to\":\"/w/c.xlsx\"}],\"warning\":\"記録の誤り\"}",
        Some("{\"path\":\"/w/c.xlsx\",\"file\":\"c.xlsx\"}"),
      ),
    ),
    (
      "断った",
      Err(Refused(refused(409, "先がある"))),
      (409, "{\"error\":\"先がある\"}", None),
    ),
    (
      "戻した",
      Err(RolledBack("戻した")),
      (500, "{\"error\":\"戻した\"}", None),
    ),
    (
      "戻せない",
      Err(Stranded(reason="戻せない", moved~)),
      (
        500,
        "{\"error\":\"戻せない\",\"moved\":[{\"from\":\"/w/b.xlsx\",\"to\":\"/w/c.xlsx\"}]}",
        None,
      ),
    ),
  ]
  for c in cases {
    let (status, reply, event) = rename_answer(c.1, BookPlace::at(to))
    assert_eq(
      (status, reply.stringify(), event.map(j => j.stringify())),
      c.2,
      msg=c.0,
    )
  }
}

///|
async test "BookPlace::rename: ブックのロックを新しい名前に持ち替え、元の名前のロックを放す" {
  let (place, dir) = placed(false)
  defer @async.protect_from_cancel(() => @fs.remove(dir, recursive=true))
  let locks = dir + "/locks"
  let from = place.path
  guard @local.hold_book(locks, from) is Some(f) else {
    abort("ロックを取れない")
  }
  place.hold = Some((locks, f))
  guard place.rename("c.xlsx") is Ok(done) else { abort("動かせない") }
  assert_eq(done.warning, None)
  // 新しい名前は、このサーバーが持っているので取れない。元の名前は放したので取れる
  assert_true(@local.hold_book(locks, dir + "/c.xlsx") is None)
  // files_wbtest が並んで ln を起動すると、fork から exec までの間は子もロックの fd を持つので、少し待って取り直す
  let mut released = None
  for _ in 0..<50 {
    released = @local.hold_book(locks, from)
    if released is Some(_) {
      break
    }
    @async.sleep(10)
  }
  guard released is Some(old) else {
    abort("元の名前のロックを放していない")
  }
  old.close()
  if place.hold is Some((_, f)) {
    f.close()
  }
}

///|
async test "BookPlace::rename: 新しい名前のロックをほかが持っていれば、何も動かさずに 409 で断る" {
  let (place, dir) = placed(false)
  defer @async.protect_from_cancel(() => @fs.remove(dir, recursive=true))
  let locks = dir + "/locks"
  guard @local.hold_book(locks, place.path) is Some(mine) else {
    abort("ロックを取れない")
  }
  place.hold = Some((locks, mine))
  guard @local.hold_book(locks, dir + "/c.xlsx") is Some(other) else {
    abort("ロックを取れない")
  }
  guard place.rename("c.xlsx") is Err(Refused(r)) else { abort("断らない") }
  assert_eq(r.status, 409)
  assert_eq(place.path, dir + "/b.xlsx")
  assert_eq(names_in(dir), ["b.xlsx", "locks"])
  other.close()
  mine.close()
}
