///|
test "SizeBody: 範囲が 1 つなら 1 つの範囲の形、2 つ以上なら並びの形で書き、読み戻すと同じ値" {
  let span = (at : Int32, size : Double?, expect : Double??, fit : Bool) => @view.SizeSpan::{
    at,
    count: 1,
    to: { size, expect, fit, },
  }
  // (説明, 本文, 書いた JSON)
  let cases : Array[(String, @view.SizeBody, Json)] = [
    (
      "1 つの範囲",
      @view.SizeBody::single("S", Cols, span(2, Some(12.0), None, false), None),
      { "sheet": "S", "at": 2, "count": 1, "width": 12 },
    ),
    (
      "行の並び。null、expect、fit を混ぜる",
      {
        sheet: "S",
        axis: Rows,
        spans: [
          span(5, Some(30.0), Some(None), true),
          span(0, None, Some(Some(20.0)), false),
        ],
        base: Some(3),
      },
      {
        "sheet": "S",
        "heights": [
          { "at": 5, "count": 1, "height": 30, "expect": null, "fit": true },
          { "at": 0, "count": 1, "height": null, "expect": 20 },
        ],
        "base": 3,
      },
    ),
  ]
  for c in cases {
    assert_eq(c.1.to_json(), c.2, msg=c.0)
    assert_eq(@view.parse_size_body(c.2, c.1.axis), Ok(c.1), msg=c.0)
  }
}

///|
test "parse_size_body: 並びの範囲は接してよく、順は問わない。合計は 65,536 本まで" {
  // (本文, 受けるか)
  let cases : Array[(String, Bool)] = [
    (
      "{\"sheet\":\"S\",\"heights\":[{\"at\":0,\"count\":2,\"height\":9},{\"at\":2,\"height\":9}]}",
      true,
    ),
    (
      "{\"sheet\":\"S\",\"heights\":[{\"at\":5,\"height\":9},{\"at\":3,\"count\":3,\"height\":9}]}",
      false,
    ),
    (
      "{\"sheet\":\"S\",\"heights\":[{\"at\":4,\"height\":9},{\"at\":4,\"height\":9}]}",
      false,
    ),
    (
      "{\"sheet\":\"S\",\"heights\":[{\"at\":0,\"count\":32768,\"height\":9},{\"at\":40000,\"count\":32768,\"height\":9}]}",
      true,
    ),
    (
      "{\"sheet\":\"S\",\"heights\":[{\"at\":0,\"count\":32768,\"height\":9},{\"at\":40000,\"count\":32769,\"height\":9}]}",
      false,
    ),
  ]
  for c in cases {
    let j = @json.parse(c.0) catch { _ => fail("JSON") }
    assert_eq(@view.parse_size_body(j, Rows) is Ok(_), c.1, msg=c.0)
  }
}
