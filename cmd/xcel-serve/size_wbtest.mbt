///|
test "POST /api/cols/width と /api/rows/height: 大きさを替え、版を 1 上げ、替える前の大きさをまとめて返す" {
  let s = write_state()
  let e = Edits::new()
  let z = s.book.sheet("Zeta").unwrap()
  z.set_column_width(1, 1, Some(20.0)).unwrap()
  let (status, reply, changed) = handle_size(
    s,
    e,
    Cols,
    "{\"sheet\":\"Zeta\",\"at\":0,\"count\":3,\"width\":12.5}",
  )
  assert_eq((status, changed, e.version), (200, true, 1))
  assert_eq(get(reply, "axis"), "cols")
  assert_eq(get(reply, "size"), 12.5)
  assert_eq(get(reply, "before"), [
    { "at": 0, "count": 1, "size": Json::null(), "expect": 12.5 },
    { "at": 1, "count": 1, "size": 20, "expect": 12.5 },
    { "at": 2, "count": 1, "size": Json::null(), "expect": 12.5 },
  ])
  assert_eq([0, 1, 2].map(c => z.column_width(c)), [
    Some(12.5),
    Some(12.5),
    Some(12.5),
  ])
  // 同じ大きさをもう一度送ると、版は上がらず、流さない
  let (status, _, changed) = handle_size(
    s,
    e,
    Cols,
    "{\"sheet\":\"Zeta\",\"at\":0,\"count\":3,\"width\":12.5}",
  )
  assert_eq((status, changed, e.version), (200, false, 1))
  // 行の高さ。null で既定に戻す
  let (status, reply, changed) = handle_size(
    s,
    e,
    Rows,
    "{\"sheet\":\"Zeta\",\"at\":4,\"height\":30}",
  )
  assert_eq((status, changed, e.version), (200, true, 2))
  assert_eq(get(reply, "before"), [
    { "at": 4, "count": 1, "size": Json::null(), "expect": 30 },
  ])
  assert_eq(z.row_height(4), 30.0)
  let (_, _, changed) = handle_size(
    s,
    e,
    Rows,
    "{\"sheet\":\"Zeta\",\"at\":4,\"height\":null}",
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
  ]
  for c in cases {
    let s = write_state()
    let e = Edits::new()
    let (status, _, changed) = handle_size(s, e, c.0, c.1)
    assert_eq((status, changed, e.version), (c.2, false, 0), msg=c.1)
    let z = s.book.sheet("Zeta").unwrap()
    assert_eq(z.columns(), [], msg=c.1)
    assert_eq(z.rows_with_info(), [], msg=c.1)
  }
  // 端の行と列、上限ちょうどの数は受ける
  let s = write_state()
  let e = Edits::new()
  assert_eq(
    handle_size(s, e, Cols, "{\"sheet\":\"Zeta\",\"at\":16383,\"width\":255}").0,
    200,
  )
  assert_eq(
    handle_size(
      s,
      e,
      Rows,
      "{\"sheet\":\"Zeta\",\"at\":1048575,\"height\":409}",
    ).0,
    200,
  )
  assert_eq(
    handle_size(
      s,
      e,
      Rows,
      "{\"sheet\":\"Zeta\",\"at\":0,\"count\":65536,\"height\":10}",
    ).0,
    200,
  )
}

///|
test "大きさを替えた後に保存でき、開き直すと同じ大きさに読める" {
  let (s, _) = file_state("<row r=\"1\"><c r=\"A1\"><v>1</v></c></row>")
  let e = Edits::new()
  assert_eq(
    handle_size(
      s,
      e,
      Cols,
      "{\"sheet\":\"S\",\"at\":1,\"count\":2,\"width\":18}",
    ).0,
    200,
  )
  assert_eq(
    handle_size(s, e, Rows, "{\"sheet\":\"S\",\"at\":0,\"height\":24.75}").0,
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
  let (_, reply, _) = handle_size(
    s,
    e,
    Cols,
    "{\"sheet\":\"Zeta\",\"at\":0,\"count\":3,\"width\":12.5}",
  )
  // 書いた後に、ほかの書き手が B 列の幅を変える
  z.set_column_width(1, 1, Some(30.0)).unwrap()
  guard get(reply, "before") is Array([Object(b)]) else { fail("before") }
  b["sheet"] = Json::string("Zeta")
  b["width"] = b["size"]
  b.remove("size")
  let (status, undo, changed) = handle_size(
    s,
    e,
    Cols,
    Json::object(b).stringify(),
  )
  assert_eq((status, changed), (200, true))
  assert_eq([0, 1, 2].map(c => z.custom_column_width(c)), [
    None,
    Some(30.0),
    None,
  ])
  assert_eq(get(undo, "skipped"), [{ "at": 1, "count": 1, "size": 30 }])
  // 元に戻した返事の before は、戻した列だけ（やり直しで B 列を書かない）
  assert_eq(get(undo, "before"), [
    { "at": 0, "count": 1, "size": 12.5, "expect": Json::null() },
    { "at": 2, "count": 1, "size": 12.5, "expect": Json::null() },
  ])
}
