///|
test "POST /api/merge と /api/unmerge: 結合して版を 1 上げ、解除は掛かる結合を全部外して返す" {
  let s = write_state()
  let e = Edits::new()
  let z = s.book.sheet("Zeta").unwrap()
  let (status, reply, changed) = parts_of(
    handle_merge(s, e, Merge, "{\"sheet\":\"Zeta\",\"range\":\"A3:B4\"}"),
    e,
  )
  assert_eq((status, changed, e.version.now), (200, true, 1))
  assert_eq(get(reply, "merged"), "A3:B4")
  // 左上だけに値があるなら結合できる
  let (status, _, _) = parts_of(
    handle_merge(s, e, Merge, "{\"sheet\":\"Zeta\",\"range\":\"A1:A2\"}"),
    e,
  )
  assert_eq((status, e.version.now), (200, 2))
  assert_eq(z.merges().map(m => m.to_a1()), ["A3:B4", "A1:A2"])
  let (status, reply, changed) = parts_of(
    handle_merge(s, e, Unmerge, "{\"sheet\":\"Zeta\",\"range\":\"A2:A3\"}"),
    e,
  )
  assert_eq((status, changed, e.version.now), (200, true, 3))
  // 画面が読む型（@view.MergeReply）で、同じ JSON に読み戻せる
  assert_eq(@view.MergeReply::of_json(reply).map(r => r.to_json()), Ok(reply))
  assert_eq(get(reply, "removed"), ["A3:B4", "A1:A2"])
  assert_eq(z.merges(), [])
  // 何も外れなければ版は上がらず、流さない
  let (status, reply, changed) = parts_of(
    handle_merge(s, e, Unmerge, "{\"sheet\":\"Zeta\",\"range\":\"A1:Z9\"}"),
    e,
  )
  assert_eq((status, changed, e.version.now), (200, false, 3))
  assert_eq(get(reply, "removed"), [])
}

///|
test "POST /api/merge: 誤った要求と、塞がれた範囲は断り、何も変えない" {
  // (操作, 本文, 状態の番号, 塞いでいるセル)。Zeta: A1 は値、B1 は式、C1:C2 は配列数式、D5 はこぼれる式（D5:E5）、
  // F1:G1 は結合
  let cases : Array[(@view.MergeOp, String, Int32, Json)] = [
    (Merge, "{", 400, Json::null()),
    (Merge, "{\"sheet\":\"Zeta\"}", 400, Json::null()),
    (Merge, "{\"sheet\":\"Zeta\",\"range\":\"B2:\"}", 400, Json::null()),
    (Merge, "{\"sheet\":\"Zeta\",\"range\":\"B2\"}", 400, Json::null()),
    (Merge, "{\"sheet\":\"Nope\",\"range\":\"A3:B4\"}", 404, Json::null()),
    (
      Merge,
      "{\"sheet\":\"Zeta\",\"range\":\"A3:B4\",\"base\":5}",
      400,
      Json::null(),
    ),
    (
      Unmerge,
      "{\"sheet\":\"Zeta\",\"range\":\"F1\",\"base\":\"x\"}",
      400,
      Json::null(),
    ),
    (Merge, "{\"sheet\":\"Zeta\",\"range\":\"E1:F2\"}", 409, Json::null()),
    // 既にある結合と重なり、中身にも塞がれるなら、先に重なりで断る（blocking は無い）
    (Merge, "{\"sheet\":\"Zeta\",\"range\":\"A1:F1\"}", 409, Json::null()),
    (Merge, "{\"sheet\":\"Zeta\",\"range\":\"A1:B1\"}", 409, ["B1"]),
    (Merge, "{\"sheet\":\"Zeta\",\"range\":\"B2:C3\"}", 409, ["C1"]),
    (Merge, "{\"sheet\":\"Zeta\",\"range\":\"C1:D1\"}", 409, ["C1"]),
    (Merge, "{\"sheet\":\"Zeta\",\"range\":\"E4:E6\"}", 409, ["D5"]),
    (Merge, "{\"sheet\":\"Zeta\",\"range\":\"D5:D6\"}", 409, ["D5"]),
  ]
  for c in cases {
    // D5 の式は D5:E5 にこぼれる。こぼれた値のある式は、State を作る前のブックに置く
    let wb = write_book()
    let w = wb.setup_writer()
    let z = wb.sheet("Zeta").unwrap()
    w.set(
      z,
      @core.CellRef::parse("D5").unwrap(),
      @core.Cell::new(Number(1.0), formula={
        text: "SEQUENCE(1,2)",
        kind: Spill(@core.Range::parse("D5:E5").unwrap()),
      }),
    )
    |> ignore
    w.set(z, @core.CellRef::parse("E5").unwrap(), @core.Cell::new(Number(2.0)))
    |> ignore
    let s = State::new("t.xlsx", Built(wb), 46024.0)
    s.calc.merge("Zeta", @core.Range::parse("F1:G1").unwrap()).unwrap()
    |> ignore
    let e = Edits::new()
    let (status, reply, changed) = parts_of(handle_merge(s, e, c.0, c.1), e)
    assert_eq((status, changed, e.version.now), (c.2, false, 0), msg=c.1)
    assert_eq(get(reply, "blocking"), c.3, msg=c.1)
    assert_eq(z.merges().map(m => m.to_a1()), ["F1:G1"], msg=c.1)
  }
}

///|
test "結合した後に保存でき、開き直すと同じ結合に読める" {
  let (s, orig) = file_state("<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>")
  let e = Edits::new()
  assert_eq(
    parts_of(
      handle_merge(s, e, Merge, "{\"sheet\":\"S\",\"range\":\"A1:C2\"}"),
      e,
    ).0,
    200,
  )
  let reopened = @xlsx.Book::open(saved_bytes(s)) catch { e => abort("\{e}") }
  assert_eq(
    reopened.workbook.sheet("S").unwrap().merges().map(m => m.to_a1()),
    ["A1:C2"],
  )
  // 解除すると、元と同じバイト列で保存する
  assert_eq(
    parts_of(
      handle_merge(s, e, Unmerge, "{\"sheet\":\"S\",\"range\":\"B2\"}"),
      e,
    ).0,
    200,
  )
  assert_eq(saved_bytes(s), orig)
}

///|
test "結合の中の左上のほかのセルには書かず、空にするのは受ける" {
  // (本文の cells, 書いた数, 飛ばした理由)
  let cases : Array[(String, Int32, Array[Json])] = [
    ("[{\"at\":\"B3\",\"value\":5}]", 0, ["merged"]),
    ("[{\"at\":\"B3\",\"formula\":\"A1\"}]", 0, ["merged"]),
    ("[{\"at\":\"A3\",\"value\":5}]", 1, []),
    ("[{\"at\":\"C3\",\"value\":5}]", 1, []),
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    assert_eq(
      parts_of(
        handle_merge(s, e, Merge, "{\"sheet\":\"Zeta\",\"range\":\"A3:B4\"}"),
        e,
      ).0,
      200,
    )
    let (status, reply, _) = send(
      s,
      e,
      "{\"sheet\":\"Zeta\",\"cells\":" + c.0 + "}",
    )
    assert_eq(status, 200, msg=c.0)
    let written = match get(reply, "written") {
      Array(a) => a.length()
      _ => -1
    }
    let why = match get(reply, "skipped") {
      Array(a) => a.map(x => get(x, "why"))
      _ => []
    }
    assert_eq((written, why), (c.1, c.2), msg=c.0)
  }
  // ファイルが結合の中に値を持っていれば、空にできる。B1 の式に塞がれるので、編集でなく State の前に結合する
  let wb = write_book()
  let z = wb.sheet("Zeta").unwrap()
  wb.setup_writer().add_merge(z, @core.Range::parse("A1:B1").unwrap()).unwrap()
  let s = State::new("t.xlsx", Built(wb), 46024.0)
  let e = Edits::new()
  let (_, reply, _) = send(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"B1\",\"value\":null}]}",
  )
  assert_eq(get(reply, "skipped"), [], msg=reply.stringify())
  assert_eq(
    z.get(@core.CellRef::parse("B1").unwrap()).map(c => (c.value, c.formula)),
    Some((Empty, None)),
  )
}

///|
test "event: merge は返事に op と書いた画面の client を足して流す" {
  let reply : @view.MergeReply = {
    version: 1,
    sheet: "S",
    change: Removed([@core.Range::parse("A1:B2").unwrap()]),
    changed: 0,
  }
  let ev = change_event(Merge(reply), Human(client="c1"), agent_writes=0)
  assert_true(ev.has_prefix("event: merge\ndata: "), msg=ev)
  let data = @json.parse(
    ev.split("data: ").collect()[1].to_owned().trim_end(chars="\n").to_owned(),
  ) catch {
    _ => abort(ev)
  }
  assert_eq(data, {
    "version": 1,
    "sheet": "S",
    "removed": ["A1:B2"],
    "changed": 0,
    "op": "unmerge",
    "client": "c1",
    "agent_writes": 0,
  })
}

///|
test "POST /api/unmerge: こぼれる先の結合を解くと、持ち主がこぼし直し、値の変わったセルの数を返事の changed に載せる" {
  let s = write_state()
  let e = Edits::new()
  let (status, _, _) = parts_of(
    handle_merge(s, e, Merge, "{\"sheet\":\"Zeta\",\"range\":\"H2:I2\"}"),
    e,
  )
  assert_eq(status, 200)
  send(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"H1\",\"formula\":\"SEQUENCE(3)\"}]}",
  )
  |> ignore
  assert_eq(shown(s, "Zeta", "H1"), "#SPILL!")
  let (status, reply, changed) = parts_of(
    handle_merge(s, e, Unmerge, "{\"sheet\":\"Zeta\",\"range\":\"H2\"}"),
    e,
  )
  assert_eq((status, changed), (200, true))
  for c in [("H1", "1"), ("H2", "2"), ("H3", "3")] {
    assert_eq(shown(s, "Zeta", c.0), c.1, msg=c.0)
  }
  // こぼした H2 と H3 の値が変わった（H1 は #SPILL! から 1 に）
  assert_eq(get(reply, "changed"), 3)
}

///|
test "POST /api/merge: set で打った式（1 セルのこぼれる式）を左上にすれば結合できる" {
  let s = write_state()
  let e = Edits::new()
  let (status, _, _) = send(
    s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"D1\",\"formula\":\"=HYPERLINK(\\\"https://example.com\\\",\\\"例\\\")\"}]}",
  )
  assert_eq((status, e.version.now), (200, 1))
  let (status, reply, changed) = parts_of(
    handle_merge(s, e, Merge, "{\"sheet\":\"Zeta\",\"range\":\"D1:E1\"}"),
    e,
  )
  assert_eq((status, changed, e.version.now), (200, true, 2))
  assert_eq(get(reply, "merged"), "D1:E1")
}
