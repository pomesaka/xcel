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

///|
test "parse_format_body: color と underline を読み、to_json で同じ本文に戻す" {
  // (本文の欄, 読んだ替え方)
  let cases : Array[(Map[String, Json], @core.FormatPatch)] = [
    (
      { "color": "#0563C1" },
      {
        ..@core.FormatPatch::none(),
        font_color: Some(SetColor(Rgb(0xFF0563C1))),
      },
    ),
    (
      { "color": "none" },
      { ..@core.FormatPatch::none(), font_color: Some(AutoColor), },
    ),
    (
      { "underline": true },
      { ..@core.FormatPatch::none(), underline: Some(true), },
    ),
    (
      { "underline": false },
      { ..@core.FormatPatch::none(), underline: Some(false), },
    ),
  ]
  for c in cases {
    let o : Map[String, Json] = { "sheet": "S", "range": "B2" }
    for k, v in c.0 {
      o[k] = v
    }
    let j = Json::object(o)
    let body = @view.parse_format_body(j).unwrap()
    guard body is Apply(patch~, ..) else { fail(j.stringify()) }
    assert_eq(patch, c.1, msg=j.stringify())
    assert_eq(body.to_json(), j, msg=j.stringify())
  }
}

///|
test "parse_format_body: 読めない color と underline、restore と一緒の color は断る" {
  let cases : Array[Json] = [
    { "sheet": "S", "range": "B2", "color": "red" },
    { "sheet": "S", "range": "B2", "color": "#FFF" },
    { "sheet": "S", "range": "B2", "color": null },
    { "sheet": "S", "range": "B2", "underline": "yes" },
    { "sheet": "S", "restore": [], "color": "#000000" },
    { "sheet": "S", "restore": [], "underline": true },
  ]
  for j in cases {
    assert_true(@view.parse_format_body(j) is Err(_), msg=j.stringify())
  }
}
