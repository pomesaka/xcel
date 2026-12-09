///|
test "parse_format_body: valign を読み、to_json で同じ本文に戻す" {
  // (valign の綴り, 読んだ縦の揃え)
  let cases : Array[(String, @core.VAlign)] = [
    ("top", Top),
    ("center", Center),
    ("bottom", Bottom),
  ]
  for c in cases {
    let j : Json = { "sheet": "S", "range": "B2:C3", "valign": c.0 }
    let body = @view.parse_format_body(j).unwrap()
    guard body is Apply(patch~, ..) else { fail(c.0) }
    assert_eq(patch, { ..@core.FormatPatch::none(), vertical: Some(c.1), })
    assert_eq(body.to_json(), j, msg=c.0)
  }
}

///|
test "parse_format_body: 書けない縦の揃えは断る" {
  // 両端揃えと均等割り付けは読むだけで、書けない
  let cases : Array[Json] = ["justify", "distributed", "middle", 1, null]
  for v in cases {
    let j : Json = { "sheet": "S", "range": "B2", "valign": v }
    assert_true(@view.parse_format_body(j) is Err(_), msg=v.stringify())
  }
}
