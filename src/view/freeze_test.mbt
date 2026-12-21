///|
test "parse_freeze_body: 本文を読み、to_json で同じ値に戻る" {
  let parse = (s : String) => @json.parse(s) catch { _ => Json::null() }
  // (本文, 読んだ値か断りの文)
  let cases : Array[(String, Result[@view.FreezeBody, String])] = [
    (
      "{\"sheet\":\"S\",\"freeze\":{\"rows\":2,\"cols\":1}}",
      Ok({
        sheet: "S",
        freeze: Some({ rows: 2, cols: 1, }),
        expect: None,
        base: None,
      }),
    ),
    (
      "{\"sheet\":\"S\",\"freeze\":null,\"expect\":{\"rows\":1,\"cols\":0},\"base\":3}",
      Ok({
        sheet: "S",
        freeze: None,
        expect: Some(Some({ rows: 1, cols: 0, })),
        base: Some(3),
      }),
    ),
    (
      "{\"sheet\":\"S\",\"freeze\":{\"rows\":0,\"cols\":3},\"expect\":null}",
      Ok({
        sheet: "S",
        freeze: Some({ rows: 0, cols: 3, }),
        expect: Some(None),
        base: None,
      }),
    ),
    (
      "{\"sheet\":\"S\",\"freeze\":{\"rows\":0,\"cols\":0}}",
      Err(
        "freeze: rows と cols が両方 0。固定を外すなら null を書く",
      ),
    ),
    (
      "{\"sheet\":\"S\",\"freeze\":{\"rows\":-1,\"cols\":0}}",
      Err("freeze: rows と cols に 0 以上の整数を書く"),
    ),
    (
      "{\"sheet\":\"S\"}",
      Err("freeze に {\"rows\", \"cols\"} か null（外す）を書く"),
    ),
    (
      "{\"sheet\":\"S\",\"freeze\":null,\"expect\":{\"rows\":0,\"cols\":0}}",
      Err(
        "expect: rows と cols が両方 0。固定を外すなら null を書く",
      ),
    ),
  ]
  for c in cases {
    let got = @view.parse_freeze_body(parse(c.0))
    assert_eq(got, c.1, msg=c.0)
    if got is Ok(b) {
      assert_eq(@view.parse_freeze_body(b.to_json()), Ok(b), msg=c.0)
    }
  }
}

///|
test "FreezeReply: undo は前の固定を、今の固定を expect にして送る本文で、JSON を読み戻せる" {
  let r : @view.FreezeReply = {
    version: 4,
    sheet: "S",
    freeze: Some({ rows: 1, cols: 2, }),
    before: Some({ rows: 3, cols: 0, }),
  }
  assert_eq(r.undo_body(), {
    sheet: "S",
    freeze: Some({ rows: 3, cols: 0, }),
    expect: Some(Some({ rows: 1, cols: 2, })),
    base: None,
  })
  assert_eq(@view.FreezeReply::of_json(r.to_json()), Ok(r))
  let cleared = { ..r, freeze: None, }
  assert_eq(@view.FreezeReply::of_json(cleared.to_json()), Ok(cleared))
  assert_eq(cleared.undo_body().expect, Some(None))
}
