///|
/// 画面と CLI は @view.Route::url で送る（下の「Route::url が逃がした値を戻す」）。ここは、ほかの道具（ブラウザで手で
/// 打った URL）の encodeURIComponent の %xx、素の ' と、空白の + も戻すことを確かめる。
test "split_query: シートの名前の %xx と + を戻し、& で区切らない" {
  // (クエリ, 期待する name)
  let cases : Array[(String, String)] = [
    ("name=A%26B&at=B1", "A&B"),
    ("name=x%3Cy%3E", "x<y>"),
    ("name=it's", "it's"),
    ("name=it%27s", "it's"),
    ("name=a%20b", "a b"),
    ("name=a+b", "a b"),
    ("name=%E6%97%A5%E6%9C%AC%E8%AA%9E", "日本語"),
    ("name=q%22t", "q\"t"),
    ("name=%2526", "%26"),
    ("name=50%25", "50%"),
  ]
  for c in cases {
    let (path, q) = split_query("/api/cell?" + c.0)
    assert_eq((path, q.get("name")), ("/api/cell", Some(c.1)), msg=c.0)
  }
}

///|
test "parse_args: ブックのパスか --demo を 1 つだけ受ける" {
  let cases : Array[(Array[String], String)] = [
    ([], "err"),
    (["b.xlsx"], "path b.xlsx"),
    (["--demo"], "demo"),
    (["a.xlsx", "b.xlsx"], "err"),
    (["--x"], "err"),
    (["--demo", "a.xlsx"], "err"),
  ]
  for c in cases {
    let got = match parse_args(c.0) {
      Ok(Demo) => "demo"
      Ok(Path(p)) => "path " + p
      Err(_) => "err"
    }
    assert_eq((c.0, got), (c.0, c.1))
  }
}

///|
test "parse_iso_date: yyyy-mm-dd を 1900 年基準のシリアル値に" {
  let cases : Array[(String, Int32?)] = [
    ("2027-02-23", Some(46441)),
    ("1900-03-01", Some(61)),
    ("2027-02-30", None),
    ("2027/02/23", None),
    ("abc", None),
    ("", None),
  ]
  for c in cases {
    assert_eq((c.0, parse_iso_date(c.0)), (c.0, c.1))
  }
}

///|
test "chunk_range: 塊の番号からセルの範囲" {
  let cases : Array[(Int32, Int32, String?)] = [
    (0, 0, Some("A1:AF64")),
    (1, 1, Some("AG65:BL128")),
    (-1, 0, None),
    (0, -1, None),
    (16383, 511, Some("XDY1048513:XFD1048576")), // シートの右下の端の塊
    (16384, 0, None),
    (0, 512, None),
  ]
  for c in cases {
    assert_eq(
      (c.0, c.1, chunk_range(c.0, c.1).map(fn(r) { r.to_a1() })),
      (c.0, c.1, c.2),
    )
  }
}

///|
async test "deliver: 書けなかった接続を外し、例外を外へ出さない" {
  let cases : Array[(Array[Int32], Array[Int32])] = [
    ([1, 2], [1, 2]), // 失敗なし
    ([1, -2], [1]), // 負の番号は書き込みで失敗する
    ([-1, -2], []),
    ([], []),
  ]
  for c in cases {
    let written = []
    let alive = deliver(c.0, fn(x) raise {
      if x < 0 {
        fail("切れた接続")
      }
      written.push(x)
    })
    assert_eq((c.0, alive, written), (c.0, c.1, c.1))
  }
}

///|
test "book_colors: ブックのテーマとパレットを使い、テーマが無ければ Office の既定" {
  let wb = @core.Workbook::new()
  assert_eq(book_colors(wb).theme, office_theme)
  let theme : Array[UInt32] = [0x111111, 0x222222]
  let indexed : Array[UInt32] = [0x333333]
  wb.styles.set_colors({ theme, indexed: Some(indexed), })
  assert_eq(book_colors(wb).theme, theme)
  assert_eq(book_colors(wb).indexed, Some(indexed))
  wb.styles.set_colors({ theme: [], indexed: Some(indexed), })
  assert_eq(book_colors(wb).theme, office_theme)
  assert_eq(book_colors(wb).indexed, Some(indexed))
}

///|
test "routes_to: 聞いているチャネルのうち、root の下にブックがあるもの" {
  let cases : Array[(String, Bool, String?, Bool)] = [
    ("/w", true, Some("/w/a/b.xlsx"), true),
    ("/w/", true, Some("/w/b.xlsx"), true),
    ("/w/a", true, Some("/w/ab/b.xlsx"), false),
    ("/w", false, Some("/w/b.xlsx"), false),
    ("/w", true, None, false),
    ("", true, Some("/w/b.xlsx"), false),
  ]
  for c in cases {
    assert_eq((c.0, routes_to(c.0, c.1, c.2)), (c.0, c.3))
  }
}

///|
test "apply_comment_op: 口ごとの書き込みと、Claude へ届けるか" {
  // 行は上から順に同じ Comments に当てる。2 行目より後は、1 行目で作った c1 を前提にする
  let cs = @comment.Comments::new()
  // ブックのシートは S と Two Sheet。大文字小文字を区別せず、ブックの綴りを返す
  let sheet_name = (n : String) => {
    ["S", "Two Sheet"].iter().find_first(s => s.to_lower() == n.to_lower())
  }
  let run = (op : @view.CommentOp, body : Map[String, Json]) => {
    let (c, d) = apply_comment_op(cs, sheet_name, op, body, "t") catch {
      @comment.CommentError(m) => return "error: " + m
    }
    let changed = match c.thread.last() {
      Some(Claude(changed~, ..)) if changed.length() > 0 =>
        " changed=" +
        changed.map(x => x.sheet + "!" + x.range.to_a1()).join(",")
      _ => ""
    }
    "\{c.id} send=\{d.name()} n=\{c.thread.length()} resolved=\{c.resolved}\{changed}"
  }
  let cases : Array[(@view.CommentOp, Map[String, Json], String)] = [
    (
      Add,
      { "sheet": "S", "range": "B2:C3", "text": "何？" },
      "c1 send=ask n=1 resolved=false",
    ),
    (
      Add,
      { "sheet": "X", "range": "A1", "text": "何？" },
      "error: シートが無い: X",
    ),
    (
      Add,
      { "sheet": "S", "range": "A0", "text": "何？" },
      "error: 範囲が読めない: A0",
    ),
    (Add, { "sheet": "S", "range": "A1", "text": " " }, "error: 本文が空"),
    (Reply, { "id": "c1", "text": "答え" }, "c1 send=none n=2 resolved=false"),
    (Send, { "id": "c1", "text": "続き" }, "c1 send=ask n=3 resolved=false"),
    (Send, { "id": "c1" }, "c1 send=ask n=3 resolved=false"),
    (Send, { "id": "c9" }, "error: コメントが無い: c9"),
    (Resolve, { "id": "c1" }, "c1 send=none n=3 resolved=true"),
    (Resolve, { "id": "c1", "reopen": true }, "c1 send=none n=3 resolved=false"),
    (Reply, { "id": "c1", "text": "" }, "error: 本文が空"),
    // 画面が、返事を待っているコメントを解決にすると、Claude へ解決を知らせる
    (
      Send,
      { "id": "c1", "text": "もう一つ" },
      "c1 send=ask n=4 resolved=false",
    ),
    (
      Resolve,
      { "id": "c1", "by": "human" },
      "c1 send=resolved n=4 resolved=true",
    ),
    // 解決済みをもう一度解決にしても、待っていないので知らせない
    (Resolve, { "id": "c1", "by": "human" }, "c1 send=none n=4 resolved=true"),
    // Claude の返事の後（待っていない）は、画面が解決にしても知らせない
    (Resolve, { "id": "c1", "reopen": true }, "c1 send=none n=4 resolved=false"),
    (Reply, { "id": "c1", "text": "済み" }, "c1 send=none n=5 resolved=false"),
    (Resolve, { "id": "c1", "by": "human" }, "c1 send=none n=5 resolved=true"),
    // 返事の変えた範囲。シートを省けばコメントのシート、引用したシート名も読み、シートはブックの綴りにする
    (
      Reply,
      {
        "id": "c1",
        "text": "直した",
        "changed": ["D6:D8", "'two sheet'!$A$1", "s!B2"],
      },
      "c1 send=none n=6 resolved=true changed=S!D6:D8,Two Sheet!A1,S!B2",
    ),
    (
      Reply,
      { "id": "c1", "text": "直した", "changed": [] },
      "c1 send=none n=7 resolved=true",
    ),
    (
      Reply,
      { "id": "c1", "text": "直した", "changed": ["D0"] },
      "error: 変えた範囲が読めない: D0（D6:D8 か シート!D6:D8 の形で書く）",
    ),
    (
      Reply,
      { "id": "c1", "text": "直した", "changed": ["Nope!A1"] },
      "error: 変えた範囲のシートが無い: Nope!A1（xcel sheets でシートの名前を確かめる）",
    ),
    (
      Reply,
      { "id": "c1", "text": "直した", "changed": "D6" },
      "error: changed が範囲の文字の配列でない",
    ),
    (
      Reply,
      { "id": "c9", "text": "直した", "changed": ["D6"] },
      "error: コメントが無い: c9",
    ),
  ]
  for c in cases {
    assert_eq((c.0, run(c.0, c.1)), (c.0, c.2))
  }
}

///|
test "local_iso と parse_utc_offset: 手元の時刻の ISO 8601" {
  assert_eq(parse_utc_offset("+0900"), Some(32400))
  assert_eq(parse_utc_offset("-0530"), Some(-19800))
  assert_eq(parse_utc_offset("0900"), None)
  assert_eq(parse_utc_offset("+09:00"), None)
  // 2026-12-05T12:03:04Z
  let ms : UInt64 = 1796472184000
  assert_eq(local_iso(ms, 32400), "2026-12-05T21:03:04+09:00")
  assert_eq(local_iso(ms, -19800), "2026-12-05T06:33:04-05:30")
  assert_eq(local_iso(ms, 0), "2026-12-05T12:03:04+00:00")
}

///|
test "range_cells: 値か式のあるセルだけを、上限まで" {
  let book = @core.Workbook::new()
  let sheet = @core.SheetDraft::new("S")
  for row in 0..<(PAYLOAD_CELLS_MAX + 1) {
    sheet
    .set({ row, col: 0, }, @core.Cell::new(Number(row.to_double())))
    .unwrap()
  }
  ignore(book.add_sheet(sheet))
  let small = range_cells(
    book,
    sheet.sheet(),
    @core.Range::parse("A1:B2").unwrap(),
  )
  assert_eq(small.0.length(), 2)
  assert_eq(small.1, false)
  let exact = range_cells(
    book,
    sheet.sheet(),
    @core.Range::parse("A1:A\{PAYLOAD_CELLS_MAX}").unwrap(),
  )
  assert_eq((exact.0.length(), exact.1), (PAYLOAD_CELLS_MAX, false))
  let over = range_cells(
    book,
    sheet.sheet(),
    @core.Range::parse("A1:A\{PAYLOAD_CELLS_MAX + 1}").unwrap(),
  )
  assert_eq((over.0.length(), over.1), (PAYLOAD_CELLS_MAX, true))
}

///|
test "split_query: @view.Route::url が逃がした値を、同じ値に戻す" {
  let values = [
    "", "a/b", "a?b", "a#b", "a&b", "a+b", "50%", "%2F", "a b", "a=b", "it's (1)!*~",
    "..//x", "q\"t<>", "日本語", "😀x", "/a b+あ",
  ]
  for v in values {
    let (path, q) = split_query(
      @view.Route::Find.url([("name", v), ("q", v), ("at", "B2")]),
    )
    assert_eq(
      (path, q.get("name"), q.get("q"), q.get("at")),
      ("/api/find", Some(v), Some(v), Some("B2")),
      msg=v,
    )
  }
}

///|
async test "send_and_record: 届いた先が 1 つも無ければ、届いていない印を立てる" {
  // (名前, 届け先, 送って生きていた先, 送ったか, 届けた数, 番)
  let cases : Array[
    (String, Array[Int32], Array[Int32], Bool, Int32, @comment.Turn),
  ] = [
    ("届け先が無いなら送らない", [], [], false, 0, Undelivered),
    ("送った先が全部切れていた", [1, 2], [], true, 0, Undelivered),
    ("1 つでも届いた", [1, 2], [2], true, 1, Waiting),
  ]
  for c in cases {
    let hub : CommentHub = {
      book_path: None,
      comments: @comment.Comments::new(),
      channels: [],
      utc_offset: 0,
    }
    let id = hub.comments.add(
        sheet="S",
        range=@core.Range::parse("A1").unwrap(),
        text="見て",
        at="t0",
      ).id
    let mut called = false
    let n = hub.send_and_record(id, c.1, _ => {
      called = true
      c.2
    })
    assert_eq(
      (called, n, hub.comments.get(id).map(x => x.turn())),
      (c.3, c.4, Some(c.5)),
      msg=c.0,
    )
  }
}

///|
/// テストが口の結果 result を（状態の番号, 返事, 変えたか）で受けるための形。route_write と同じく reply_of で分け、
/// 変えたなら broadcast_change と同じ Edits::check_bumped で版を確かめる（1 回の書き込みで版を 2 回上げる口が、テストで落ちるように）。
/// 流す event の data は、画面と同じ @view.ChangeEvent::of_json で読み戻して同じになることも確かめる。
fn parts_of(
  result : Result[Outcome, Refused],
  e : Edits,
) -> (Int32, Json, Bool) {
  let (status, reply, flow) = reply_of(result)
  if flow is Some((bumped, change)) {
    e.check_bumped(bumped)
    let ev : @view.ChangeEvent = { change, client: "c1", agent_writes: 1, }
    if @view.ChangeEvent::of_json(change.kind(), ev.to_json()) != Ok(ev) {
      abort("event の data を読み戻せない: " + ev.to_json().stringify())
    }
  }
  (status, reply, flow is Some(_))
}

///|
test "admit_body: JSON でない本文と読めない形は 400、今の版より新しい base は 400、番地がずれた後の base は 409、ほかは受けて証を返す" {
  let e = Edits::new()
  // 版を 2 にし、版 1 の後に番地のずれる編集があったことにする
  e.version.bump(e.admit(None).unwrap()) |> ignore
  e.shifted(1, Shifting::of(Sheet(Add(name="T")), restoring=false))
  e.version.bump(e.admit(None).unwrap()) |> ignore
  let parse = (j : Json) => {
    match j {
      { "base": Number(b, ..), .. } => Ok(Some(b.to_int()))
      { "ok": True, .. } => Ok(None)
      _ => Err("形が読めない")
    }
  }
  let cases : Array[(String, String, Result[Int32, (Int32, String)])] = [
    ("JSON でない", "not json", Err((400, "本文が JSON でない"))),
    ("形が読めない", "{}", Err((400, "形が読めない"))),
    ("base 無し", "{\"ok\":true}", Ok(2)),
    ("今の版", "{\"base\":2}", Ok(2)),
    (
      "新しすぎる",
      "{\"base\":3}",
      Err(
        (
          400, "base（3）が今の版（2）より新しい。読み直してから書く",
        ),
      ),
    ),
    ("ずれた後", "{\"base\":0}", Err((409, ""))),
  ]
  for c in cases {
    let got = match admit_body(e, c.1, parse, b => b) {
      Ok((_, fresh)) => Ok(fresh.at)
      Err(r) if r.status == 409 => Err((409, ""))
      Err(r) => Err((r.status, r.message))
    }
    assert_eq(got, c.2, msg=c.0)
  }
}

///|
test "reply_of: 断りは状態の番号と error と extra の欄を返し、変えたときだけ流し、返事の本文は変えた中身から書く" {
  let v = @version.Version::new()
  let b = v.bump(v.admit(None, same_layout=_ => true).unwrap())
  let reply : Json = { "ok": true }
  let change = @view.Change::Merge({
    version: 1,
    sheet: "S",
    change: Removed([]),
    changed: 0,
  })
  let refused : Refused = {
    status: 409,
    message: "塞がれている",
    extra: { "blocking": ["A1"] },
  }
  let cases : Array[
    (String, Result[Outcome, Refused], Int32, Json, @view.Change?),
  ] = [
    (
      "断り",
      Err(refused),
      409,
      { "error": "塞がれている", "blocking": ["A1"] },
      None,
    ),
    ("何も変えない", Ok(Unchanged(reply)), 200, reply, None),
    ("変えた", Ok(Changed(b, change)), 200, change.to_json(), Some(change)),
  ]
  for c in cases {
    let (status, back, flow) = reply_of(c.1)
    assert_eq(status, c.2, msg=c.0)
    assert_eq(back, c.3, msg=c.0)
    assert_eq(flow.map(p => p.1), c.4, msg=c.0)
    if flow is Some((bumped, _)) {
      assert_eq(bumped.version, b.version, msg=c.0)
    }
  }
}
