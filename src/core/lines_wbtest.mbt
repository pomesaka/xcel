///|
test "coalesce: 隣り合う範囲は、並びの順によらず両方を囲む 1 つにまとめる" {
  let r = (s : String) => Range::parse(s).unwrap()
  // (名前, 並び, 期待)。後の範囲が前の範囲より左か上にある並びも入れる
  let cases : Array[(String, Array[Range], Array[Range])] = [
    ("左右、後が右", [r("A1:B2"), r("C1:D2")], [r("A1:D2")]),
    ("左右、後が左", [r("C1:D2"), r("A1:B2")], [r("A1:D2")]),
    ("上下、後が上", [r("A3:B4"), r("A1:B2")], [r("A1:B4")]),
    (
      "離れていればまとめない",
      [r("A1:B2"), r("D1:E2")],
      [r("A1:B2"), r("D1:E2")],
    ),
  ]
  for c in cases {
    assert_eq(coalesce(c.1), c.2, msg=c.0)
  }
}
