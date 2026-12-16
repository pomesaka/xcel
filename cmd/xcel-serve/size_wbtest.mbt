///|
test "POST /api/cols/width と /api/rows/height: 大きさを替え、版を 1 上げ、替える前の大きさをまとめて返す" {
  let s = write_state()
  let e = Edits::new()
  let z = s.book.sheet("Zeta").unwrap()
  z.set_column_width(1, 1, Some(20.0)).unwrap()
  let (status, reply, changed) = parts_of(
    handle_size(
      s,
      e,
      Cols,
      "{\"sheet\":\"Zeta\",\"at\":0,\"count\":3,\"width\":12.5}",
    ),
    e,
  )
  assert_eq((status, changed, e.version.now), (200, true, 1))
  // 画面が読む型（@view.SizeReply）で、同じ JSON に読み戻せる
  assert_eq(@view.SizeReply::of_json(reply).map(r => r.to_json()), Ok(reply))
  assert_eq(get(reply, "axis"), "cols")
  assert_eq(get(reply, "size"), 12.5)
  assert_eq(get(reply, "before"), [
    { "at": 0, "count": 1, "width": Json::null(), "expect": 12.5 },
    { "at": 1, "count": 1, "width": 20, "expect": 12.5 },
    { "at": 2, "count": 1, "width": Json::null(), "expect": 12.5 },
  ])
  assert_eq([0, 1, 2].map(c => z.column_width(c)), [
    Some(12.5),
    Some(12.5),
    Some(12.5),
  ])
  // 同じ大きさをもう一度送ると、版は上がらず、流さない
  let (status, _, changed) = parts_of(
    handle_size(
      s,
      e,
      Cols,
      "{\"sheet\":\"Zeta\",\"at\":0,\"count\":3,\"width\":12.5}",
    ),
    e,
  )
  assert_eq((status, changed, e.version.now), (200, false, 1))
  // 行の高さ。null で既定に戻す
  let (status, reply, changed) = parts_of(
    handle_size(s, e, Rows, "{\"sheet\":\"Zeta\",\"at\":4,\"height\":30}"),
    e,
  )
  assert_eq((status, changed, e.version.now), (200, true, 2))
  assert_eq(get(reply, "before"), [
    { "at": 4, "count": 1, "height": Json::null(), "expect": 30 },
  ])
  assert_eq(z.row_height(4), 30.0)
  let (_, _, changed) = parts_of(
    handle_size(s, e, Rows, "{\"sheet\":\"Zeta\",\"at\":4,\"height\":null}"),
    e,
  )
  assert_true(changed)
  assert_eq(z.row_info(4), None)
}

///|
test "POST /api/rows/height と /api/cols/width: 誤った要求は断り、何も変えない" {
  // (軸, 本文, 状態の番号)
  let cases : Array[(@core.Axis, String, Int32)] = [
    (Rows, "{", 400),
    (Rows, "{\"sheet\":\"Zeta\",\"at\":0}", 400),
    (Rows, "{\"sheet\":\"Zeta\",\"at\":0,\"width\":10}", 400),
    (Rows, "{\"sheet\":\"Zeta\",\"at\":0,\"height\":0}", 400),
    (Rows, "{\"sheet\":\"Zeta\",\"at\":0,\"height\":409.5}", 400),
    (Cols, "{\"sheet\":\"Zeta\",\"at\":0,\"width\":256}", 400),
    (Cols, "{\"sheet\":\"Zeta\",\"at\":0,\"width\":\"10\"}", 400),
    (Cols, "{\"sheet\":\"Zeta\",\"at\":-1,\"width\":10}", 400),
    (Cols, "{\"sheet\":\"Zeta\",\"at\":0,\"count\":0,\"width\":10}", 400),
    (Cols, "{\"sheet\":\"Zeta\",\"at\":16383,\"count\":2,\"width\":10}", 400),
    (Rows, "{\"sheet\":\"Zeta\",\"at\":1048575,\"count\":2,\"height\":10}", 400),
    (Rows, "{\"sheet\":\"Zeta\",\"at\":0,\"count\":65537,\"height\":10}", 400),
    (Cols, "{\"sheet\":\"Nope\",\"at\":0,\"width\":10}", 404),
    (Cols, "{\"sheet\":\"Zeta\",\"at\":0,\"width\":10,\"base\":5}", 400),
    // fit は行の高さの数だけに付ける
    (Cols, "{\"sheet\":\"Zeta\",\"at\":0,\"width\":10,\"fit\":true}", 400),
    (Rows, "{\"sheet\":\"Zeta\",\"at\":0,\"height\":10,\"fit\":\"yes\"}", 400),
    (Rows, "{\"sheet\":\"Zeta\",\"at\":0,\"height\":null,\"fit\":true}", 400),
    // 範囲の並び。空、重なる、1 つの範囲の欄と一緒、項目の誤り、合計が上限を超える
    (Cols, "{\"sheet\":\"Zeta\",\"widths\":[]}", 400),
    (
      Cols,
      "{\"sheet\":\"Zeta\",\"widths\":[{\"at\":2,\"count\":2,\"width\":10},{\"at\":3,\"width\":12}]}",
      400,
    ),
    (
      Cols,
      "{\"sheet\":\"Zeta\",\"width\":10,\"widths\":[{\"at\":0,\"width\":10}]}",
      400,
    ),
    (
      Cols,
      "{\"sheet\":\"Zeta\",\"at\":0,\"widths\":[{\"at\":0,\"width\":10}]}",
      400,
    ),
    (Cols, "{\"sheet\":\"Zeta\",\"widths\":[{\"at\":0}]}", 400),
    (Cols, "{\"sheet\":\"Zeta\",\"widths\":{\"at\":0,\"width\":10}}", 400),
    // 列の口の並びは heights を読まない（範囲が無いので断る）
    (Cols, "{\"sheet\":\"Zeta\",\"heights\":[{\"at\":0,\"height\":10}]}", 400),
    (
      Cols,
      "{\"sheet\":\"Zeta\",\"widths\":[{\"at\":0,\"width\":10},{\"at\":1,\"width\":10,\"fit\":true}]}",
      400,
    ),
    (
      Rows,
      "{\"sheet\":\"Zeta\",\"heights\":[{\"at\":0,\"count\":65536,\"height\":10},{\"at\":70000,\"height\":10}]}",
      400,
    ),
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    let (status, _, changed) = parts_of(handle_size(s, e, c.0, c.1), e)
    assert_eq((status, changed, e.version.now), (c.2, false, 0), msg=c.1)
    let z = s.book.sheet("Zeta").unwrap()
    assert_eq(z.columns(), [], msg=c.1)
    assert_eq(z.rows_with_info(), [], msg=c.1)
  }
  // 端の行と列、上限ちょうどの数は受ける
  let s = write_state()
  let e = Edits::new()
  assert_eq(
    parts_of(
      handle_size(s, e, Cols, "{\"sheet\":\"Zeta\",\"at\":16383,\"width\":255}"),
      e,
    ).0,
    200,
  )
  assert_eq(
    parts_of(
      handle_size(
        s,
        e,
        Rows,
        "{\"sheet\":\"Zeta\",\"at\":1048575,\"height\":409}",
      ),
      e,
    ).0,
    200,
  )
  assert_eq(
    parts_of(
      handle_size(
        s,
        e,
        Rows,
        "{\"sheet\":\"Zeta\",\"at\":0,\"count\":65536,\"height\":10}",
      ),
      e,
    ).0,
    200,
  )
}

///|
test "大きさを替えた後に保存でき、開き直すと同じ大きさに読める" {
  let (s, _) = file_state("<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>")
  let e = Edits::new()
  assert_eq(
    parts_of(
      handle_size(
        s,
        e,
        Cols,
        "{\"sheet\":\"S\",\"at\":1,\"count\":2,\"width\":18}",
      ),
      e,
    ).0,
    200,
  )
  assert_eq(
    parts_of(
      handle_size(s, e, Rows, "{\"sheet\":\"S\",\"at\":0,\"height\":24.75}"),
      e,
    ).0,
    200,
  )
  let reopened = @xlsx.Book::open(saved_bytes(s)) catch { e => abort("\{e}") }
  let sheet = reopened.workbook.sheet("S").unwrap()
  assert_eq([0, 1, 2, 3].map(c => sheet.column_width(c)), [
    None,
    Some(18.0),
    Some(18.0),
    None,
  ])
  assert_eq(sheet.row_height(0), 24.75)
  assert_eq(
    sheet.get(@core.CellRef::parse("A1").unwrap()).map(c => c.value),
    Some(Number(1.0)),
  )
}

///|
test "POST /api/cols/width: 元に戻すは、書いた後にほかで変えた列を飛ばし、skipped に今の大きさを返す" {
  let s = write_state()
  let e = Edits::new()
  let z = s.book.sheet("Zeta").unwrap()
  let (_, reply, _) = parts_of(
    handle_size(
      s,
      e,
      Cols,
      "{\"sheet\":\"Zeta\",\"at\":0,\"count\":3,\"width\":12.5}",
    ),
    e,
  )
  // 書いた後に、ほかの書き手が B 列の幅を変える
  z.set_column_width(1, 1, Some(30.0)).unwrap()
  guard get(reply, "before") is Array([Object(b)]) else { fail("before") }
  b["sheet"] = Json::string("Zeta")
  let (status, undo, changed) = parts_of(
    handle_size(s, e, Cols, Json::object(b).stringify()),
    e,
  )
  assert_eq((status, changed), (200, true))
  assert_eq([0, 1, 2].map(c => z.custom_column_width(c)), [
    None,
    Some(30.0),
    None,
  ])
  assert_eq(get(undo, "skipped"), [
    { "at": 1, "count": 1, "width": 30, "why": "changed" },
  ])
  // 元に戻した返事の before は、戻した列だけ（やり直しで B 列を書かない）
  assert_eq(get(undo, "before"), [
    { "at": 0, "count": 1, "width": 12.5, "expect": Json::null() },
    { "at": 2, "count": 1, "width": 12.5, "expect": Json::null() },
  ])
}

///|
/// 行 4 から 6 の高さを (種類, 高さ) で読む。種類は "custom"、"fitted"、既定は "none"。
fn kinds(z : @core.Sheet, rows : Array[Int32]) -> Array[(String, Double)] {
  rows.map(r => {
    match z.row_height_kind(r) {
      Some(Custom(h)) => ("custom", h)
      Some(Fitted(h)) => ("fitted", h)
      None => ("none", 0.0)
    }
  })
}

///|
test "POST /api/rows/height の fit: 中身に合わせた高さで書き、前が中身に合わせた高さの範囲だけ before に fit を付ける" {
  let s = write_state()
  let e = Edits::new()
  let z = s.book.sheet("Zeta").unwrap()
  z.set_row_height(5, 5, Some(Fitted(20.0))).unwrap()
  let (status, reply, changed) = parts_of(
    handle_size(
      s,
      e,
      Rows,
      "{\"sheet\":\"Zeta\",\"at\":4,\"count\":2,\"height\":30,\"fit\":true}",
    ),
    e,
  )
  assert_eq((status, changed, e.version.now), (200, true, 1))
  assert_eq(kinds(z, [4, 5]), [("fitted", 30.0), ("fitted", 30.0)])
  assert_eq(get(reply, "before"), [
    { "at": 4, "count": 1, "height": Json::null(), "expect": 30 },
    { "at": 5, "count": 1, "height": 20, "expect": 30, "fit": true },
  ])
  assert_eq(get(reply, "skipped"), [])
  // 同じ高さの送り直しは版を上げない
  let (_, _, changed) = parts_of(
    handle_size(
      s,
      e,
      Rows,
      "{\"sheet\":\"Zeta\",\"at\":4,\"count\":2,\"height\":30,\"fit\":true}",
    ),
    e,
  )
  assert_eq((changed, e.version.now), (false, 1))
  // fit の無い同じ数は、手で決めた高さに替わる（種類だけが替わっても変更）
  let (_, reply, changed) = parts_of(
    handle_size(s, e, Rows, "{\"sheet\":\"Zeta\",\"at\":4,\"height\":30}"),
    e,
  )
  assert_eq((changed, e.version.now), (true, 2))
  assert_eq(kinds(z, [4]), [("custom", 30.0)])
  assert_eq(get(reply, "before"), [
    { "at": 4, "count": 1, "height": 30, "expect": 30, "fit": true },
  ])
}

///|
test "POST /api/rows/height の fit: 手で決めた高さの行は書かず、skipped に why custom で返す" {
  // (説明, 範囲の最初, 数, (変えたか, 版), 書いた後の行 4〜6, before, skipped)
  let cases : Array[
    (String, Int32, Int32, (Bool, Int32), Array[(String, Double)], Json, Json),
  ] = [
    (
      "1 行",
      5,
      1,
      (false, 0),
      [("none", 0.0), ("custom", 20.0), ("none", 0.0)],
      [],
      [{ "at": 5, "count": 1, "height": 20, "why": "custom" }],
    ),
    (
      "範囲の真ん中だけ",
      4,
      3,
      (true, 1),
      [("fitted", 40.0), ("custom", 20.0), ("fitted", 40.0)],
      [
        { "at": 4, "count": 1, "height": Json::null(), "expect": 40 },
        { "at": 6, "count": 1, "height": Json::null(), "expect": 40 },
      ],
      [{ "at": 5, "count": 1, "height": 20, "why": "custom" }],
    ),
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    let z = s.book.sheet("Zeta").unwrap()
    z.set_row_height(5, 5, Some(Custom(20.0))).unwrap()
    let (status, reply, changed) = parts_of(
      handle_size(
        s,
        e,
        Rows,
        "{\"sheet\":\"Zeta\",\"at\":\{c.1},\"count\":\{c.2},\"height\":40,\"fit\":true}",
      ),
      e,
    )
    assert_eq(status, 200, msg=c.0)
    assert_eq((changed, e.version.now), c.3, msg=c.0)
    assert_eq(kinds(z, [4, 5, 6]), c.4, msg=c.0)
    assert_eq(get(reply, "before"), c.5, msg=c.0)
    assert_eq(get(reply, "skipped"), c.6, msg=c.0)
  }
}

///|
test "POST /api/rows/height: 元に戻すは高さの種類まで戻し、expect の付いた fit は手で決めた高さの行も書く" {
  let s = write_state()
  let e = Edits::new()
  let z = s.book.sheet("Zeta").unwrap()
  // 中身に合わせた 20 の行を手で 40 にして、元に戻す
  z.set_row_height(4, 4, Some(Fitted(20.0))).unwrap()
  let (_, reply, _) = parts_of(
    handle_size(s, e, Rows, "{\"sheet\":\"Zeta\",\"at\":4,\"height\":40}"),
    e,
  )
  guard get(reply, "before") is Array([Object(b)]) else { fail("before") }
  let undo = Json::object(b.copy()..set("sheet", Json::string("Zeta")))
  let (_, _, changed) = parts_of(handle_size(s, e, Rows, undo.stringify()), e)
  assert_true(changed)
  assert_eq(kinds(z, [4]), [("fitted", 20.0)])
  // 既定の行を fit で 40 にした後、ほかで手で 40 にしても、元に戻す（expect 付き）は既定に戻す
  let (_, reply, _) = parts_of(
    handle_size(
      s,
      e,
      Rows,
      "{\"sheet\":\"Zeta\",\"at\":6,\"height\":40,\"fit\":true}",
    ),
    e,
  )
  z.set_row_height(6, 6, Some(Custom(40.0))).unwrap()
  guard get(reply, "before") is Array([Object(b)]) else { fail("before") }
  let undo = Json::object(b.copy()..set("sheet", Json::string("Zeta")))
  let (_, reply, changed) = parts_of(
    handle_size(s, e, Rows, undo.stringify()),
    e,
  )
  assert_true(changed)
  assert_eq(kinds(z, [6]), [("none", 0.0)])
  assert_eq(get(reply, "skipped"), [])
}

///|
test "POST /api/cols/width の範囲の並び: 範囲ごとに書き、before をつなぎ、版は 1 つだけ上がる" {
  let s = write_state()
  let e = Edits::new()
  let z = s.book.sheet("Zeta").unwrap()
  z.set_column_width(4, 4, Some(20.0)).unwrap()
  let (status, reply, changed) = parts_of(
    handle_size(
      s,
      e,
      Cols,
      "{\"sheet\":\"Zeta\",\"widths\":[{\"at\":4,\"width\":8},{\"at\":0,\"count\":2,\"width\":15}]}",
    ),
    e,
  )
  assert_eq((status, changed, e.version.now), (200, true, 1))
  assert_eq([0, 1, 2, 4].map(c => z.custom_column_width(c)), [
    Some(15.0),
    Some(15.0),
    None,
    Some(8.0),
  ])
  assert_eq(get(reply, "before"), [
    { "at": 4, "count": 1, "width": 20, "expect": 8 },
    { "at": 0, "count": 2, "width": Json::null(), "expect": 15 },
  ])
  // 1 つの範囲の本文だけが持つ欄は付けない
  guard reply is Object(o) else { fail("reply") }
  assert_eq(["at", "count", "size"].map(k => o.contains(k)), [
    false, false, false,
  ])
  // 元に戻すは before を並びで 1 回送る。後からほかで変えた列は飛ばす
  z.set_column_width(1, 1, Some(30.0)).unwrap()
  let undo : Json = { "sheet": "Zeta", "widths": get(reply, "before") }
  let (status, back, changed) = parts_of(
    handle_size(s, e, Cols, undo.stringify()),
    e,
  )
  assert_eq((status, changed, e.version.now), (200, true, 2))
  assert_eq([0, 1, 4].map(c => z.custom_column_width(c)), [
    None,
    Some(30.0),
    Some(20.0),
  ])
  assert_eq(get(back, "skipped"), [
    { "at": 1, "count": 1, "width": 30, "why": "changed" },
  ])
  // 変わらない並びを送り直しても、版は上がらない
  let (_, _, changed) = parts_of(handle_size(s, e, Cols, undo.stringify()), e)
  assert_eq((changed, e.version.now), (false, 2))
}

///|
test "POST /api/rows/height: 中身に合わせた行と手で決めた行が混ざった範囲の高さを変え、元に戻すと種類まで戻る" {
  let s = write_state()
  let e = Edits::new()
  let z = s.book.sheet("Zeta").unwrap()
  z.set_row_height(4, 4, Some(Fitted(20.0))).unwrap()
  z.set_row_height(5, 5, Some(Custom(30.0))).unwrap()
  let (_, reply, _) = parts_of(
    handle_size(
      s,
      e,
      Rows,
      "{\"sheet\":\"Zeta\",\"at\":4,\"count\":3,\"height\":40}",
    ),
    e,
  )
  assert_eq(kinds(z, [4, 5, 6]), [
    ("custom", 40.0),
    ("custom", 40.0),
    ("custom", 40.0),
  ])
  let undo : Json = { "sheet": "Zeta", "heights": get(reply, "before") }
  let (status, _, changed) = parts_of(
    handle_size(s, e, Rows, undo.stringify()),
    e,
  )
  assert_eq((status, changed, e.version.now), (200, true, 2))
  assert_eq(kinds(z, [4, 5, 6]), [
    ("fitted", 20.0),
    ("custom", 30.0),
    ("none", 0.0),
  ])
}

///|
test "POST /api/rows/height: 今の高さを expect に付けた fit（画面の中身に合わせる）は、手で決めた高さの行を中身に合わせた高さに変える" {
  // (説明, 本文の高さ, 期待の種類と高さ)
  let cases : Array[(String, Int32, (String, Double))] = [
    ("高さが変わる", 40, ("fitted", 40.0)),
    ("高さは同じで、種類だけが変わる", 30, ("fitted", 30.0)),
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    let z = s.book.sheet("Zeta").unwrap()
    z.set_row_height(4, 4, Some(Custom(30.0))).unwrap()
    let (status, reply, changed) = parts_of(
      handle_size(
        s,
        e,
        Rows,
        "{\"sheet\":\"Zeta\",\"heights\":[{\"at\":4,\"height\":\{c.1},\"expect\":30,\"fit\":true}]}",
      ),
      e,
    )
    assert_eq((status, changed, e.version.now), (200, true, 1), msg=c.0)
    assert_eq(kinds(z, [4]), [c.2], msg=c.0)
    assert_eq(get(reply, "skipped"), [], msg=c.0)
  }
}

///|
/// 行 1〜6 に文字を置いた、行を中身に合わせるテストのシート Fit。書式 1 は折り返す。
fn fit_state() -> State {
  let wb = write_book()
  wb.styles.cell_formats.push(@core.CellFormat::new(wrap=true)) // 1
  let f = @core.SheetDraft::new("Fit")
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  let wrap = (t : String) => @core.Cell::new(Text(t), style=1)
  f.set(at("A1"), wrap("一\n二")).unwrap()
  f.set(at("B2"), wrap("一\n二\n三")).unwrap()
  f.set(at("A3"), @core.Cell::new(Text("折り返さない\n改行"))).unwrap()
  f.set(at("A5"), wrap("隠した\n行")).unwrap()
  f.set(at("A6"), wrap("a\nb")).unwrap()
  f.set_row_hidden(4, 4, true).unwrap()
  wb.add_sheet(f) |> ignore
  State::new("t.xlsx", Built(wb), 46024.0)
}

///|
test "POST /api/rows/fit: 行ごとに文字の行の数で、2 行からは中身に合わせた高さ、1 行までは既定の高さにし、手で決めた高さも変え、隠した行は変えない" {
  let s = fit_state()
  let e = Edits::new()
  let f = s.book.sheet("Fit").unwrap()
  f.set_row_height(1, 1, Some(Custom(60.0))).unwrap()
  f.set_row_height(2, 2, Some(Custom(45.0))).unwrap()
  f.set_row_height(3, 3, Some(Fitted(30.0))).unwrap()
  f.set_row_height(4, 4, Some(Custom(12.0))).unwrap()
  let (status, reply, changed) = parts_of(
    handle_fit(s, e, Rows, "{\"sheet\":\"Fit\",\"at\":0,\"count\":5}"),
    e,
  )
  assert_eq((status, changed, e.version.now), (200, true, 1))
  // 2 行は 34 ピクセルの 25.5 ポイント、3 行は 48 ピクセルの 36 ポイント
  assert_eq(kinds(f, [0, 1, 2, 3, 4]), [
    ("fitted", 25.5),
    ("fitted", 36.0),
    ("none", 0.0),
    ("none", 0.0),
    ("custom", 12.0),
  ])
  assert_eq(get(reply, "axis"), "rows")
  assert_eq(get(reply, "skipped"), [])
  // 同じ行をもう一度合わせても、版は上がらない
  let (_, _, changed) = parts_of(
    handle_fit(s, e, Rows, "{\"sheet\":\"Fit\",\"at\":0,\"count\":5}"),
    e,
  )
  assert_eq((changed, e.version.now), (false, 1))
  // 全部が隠した行の範囲は、何も変えずに 200 を返す
  let (status, reply_hidden, changed) = parts_of(
    handle_fit(s, e, Rows, "{\"sheet\":\"Fit\",\"at\":4}"),
    e,
  )
  assert_eq((status, changed, e.version.now), (200, false, 1))
  assert_eq(get(reply_hidden, "before"), [])
  // 返事の before を範囲の並びにして送ると、高さの種類まで元に戻る
  let undo = Json::object({
    "sheet": Json::string("Fit"),
    "heights": get(reply, "before"),
  })
  let (_, _, changed) = parts_of(handle_size(s, e, Rows, undo.stringify()), e)
  assert_true(changed)
  assert_eq(kinds(f, [0, 1, 2, 3, 4]), [
    ("none", 0.0),
    ("custom", 60.0),
    ("custom", 45.0),
    ("fitted", 30.0),
    ("custom", 12.0),
  ])
}

///|
test "POST /api/rows/fit: 誤った要求は断り、何も変えない" {
  // (説明, 本文, 状態)
  let cases : Array[(String, String, Int32)] = [
    ("JSON でない", "{", 400),
    ("at が無い", "{\"sheet\":\"Fit\"}", 400),
    ("count が 0", "{\"sheet\":\"Fit\",\"at\":0,\"count\":0}", 400),
    ("シートが無い", "{\"sheet\":\"無い\",\"at\":0}", 404),
    (
      "今の版より新しい base", "{\"sheet\":\"Fit\",\"at\":0,\"base\":5}",
      400,
    ),
  ]
  for c in cases {
    let s = fit_state()
    let e = Edits::new()
    let (status, _, changed) = parts_of(handle_fit(s, e, Rows, c.1), e)
    assert_eq((status, changed, e.version.now), (c.2, false, 0), msg=c.0)
    assert_eq(s.book.sheet("Fit").unwrap().row_info(0), None, msg=c.0)
  }
}

///|
test "POST /api/cols/fit: 列ごとに見積もった一番広い文字の幅にし、文字の無い列は変えず、before で元に戻る" {
  let s = fit_state()
  let e = Edits::new()
  let f = s.book.sheet("Fit").unwrap()
  f.set_column_width(2, 2, Some(30.0)).unwrap()
  let (status, reply, changed) = parts_of(
    handle_fit(s, e, Cols, "{\"sheet\":\"Fit\",\"at\":0,\"count\":3}"),
    e,
  )
  assert_eq((status, changed, e.version.now), (200, true, 1))
  // A 列の一番広い段は「折り返さない」（全角 6 字の 66 ピクセルに余白 5 と余り 7 で 78 ピクセル）、B 列は「一」（11 と 12 で 23 ピクセル）。
  // C 列は文字が無いので変えない
  assert_eq([0, 1, 2].map(c => f.column_width(c)), [
    Some(10.4296875),
    Some(2.57421875),
    Some(30.0),
  ])
  let undo = Json::object({
    "sheet": Json::string("Fit"),
    "widths": get(reply, "before"),
  })
  let (_, _, changed) = parts_of(handle_size(s, e, Cols, undo.stringify()), e)
  assert_true(changed)
  assert_eq([0, 1, 2].map(c => f.column_width(c)), [None, None, Some(30.0)])
}

///|
test "POST /api/cols/fit: 列の範囲を列の数で確かめ、シートの外の列は断る" {
  // (説明, 本文, 状態)。行の口なら通る 16,384 列めは、列の口では外
  let cases : Array[(String, String, Int32)] = [
    ("最後の列", "{\"sheet\":\"Fit\",\"at\":16383}", 200),
    ("最後の列の次", "{\"sheet\":\"Fit\",\"at\":16384}", 400),
  ]
  for c in cases {
    let s = fit_state()
    let e = Edits::new()
    let (status, _, _) = parts_of(handle_fit(s, e, Cols, c.1), e)
    assert_eq(status, c.2, msg=c.0)
  }
}
