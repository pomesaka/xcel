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

///|
test "parse_format_body: border_color を読み、引く辺の色にし、to_json で同じ本文に戻す" {
  // (本文の欄, 読んだ罫線, to_json の本文の欄)
  let gray : @core.Color = Rgb(0xFFD9D9D9)
  let cases : Array[(Map[String, Json], @core.RangeBorder, Map[String, Json])] = [
    (
      { "border": "all", "border_color": "#D9D9D9" },
      { op: All, line: Thin, color: Some(gray), },
      { "border": "all", "line": "thin", "border_color": "#D9D9D9" },
    ),
    // 小文字も受け、大文字で書く
    (
      { "border": "outside", "line": "medium", "border_color": "#d9d9d9" },
      { op: Outside, line: Medium, color: Some(gray), },
      { "border": "outside", "line": "medium", "border_color": "#D9D9D9" },
    ),
    // none は自動の色で、省いたときと同じ
    (
      { "border": "bottom", "border_color": "none" },
      { op: Bottom, line: Thin, color: None, },
      { "border": "bottom", "line": "thin" },
    ),
    (
      { "border": "bottom" },
      { op: Bottom, line: Thin, color: None, },
      { "border": "bottom", "line": "thin" },
    ),
  ]
  for c in cases {
    let o : Map[String, Json] = { "sheet": "S", "range": "B2" }
    for k, v in c.0 {
      o[k] = v
    }
    let j = Json::object(o)
    let body = @view.parse_format_body(j).unwrap()
    guard body is Apply(border~, ..) else { fail(j.stringify()) }
    assert_eq(border, Some(c.1), msg=j.stringify())
    let back : Map[String, Json] = { "sheet": "S", "range": "B2" }
    for k, v in c.2 {
      back[k] = v
    }
    assert_eq(body.to_json(), Json::object(back), msg=j.stringify())
    // to_json の本文を読み直すと同じ罫線
    assert_eq(
      @view.parse_format_body(body.to_json()).unwrap(),
      body,
      msg=j.stringify(),
    )
  }
}

///|
test "parse_format_body: border の無い border_color、border none との組、読めない色、restore と一緒の border_color は断る" {
  // (本文, 断りの文)
  let cases : Array[(Json, String)] = [
    (
      { "sheet": "S", "range": "B2", "border_color": "#D9D9D9" },
      "border_color は border と一緒に書く",
    ),
    (
      { "sheet": "S", "range": "B2", "bold": true, "border_color": "none" },
      "border_color は border と一緒に書く",
    ),
    (
      {
        "sheet": "S",
        "range": "B2",
        "border": "none",
        "border_color": "#D9D9D9",
      },
      "border が none のときは線を引かないので、border_color を書けない",
    ),
    (
      { "sheet": "S", "range": "B2", "border": "all", "border_color": "#D9D9D" },
      "border_color は #RRGGBB か none: #D9D9D",
    ),
    (
      { "sheet": "S", "range": "B2", "border": "all", "border_color": "D9D9D9" },
      "border_color は #RRGGBB か none: D9D9D9",
    ),
    (
      { "sheet": "S", "range": "B2", "border": "all", "border_color": 1 },
      "border_color は文字で書く",
    ),
    (
      { "sheet": "S", "restore": [], "border_color": "#D9D9D9" },
      "restore には num_fmt、bold、fill、color、underline、align、valign、wrap、border、line、border_color を書けない",
    ),
  ]
  for c in cases {
    assert_eq(@view.parse_format_body(c.0), Err(c.1), msg=c.0.stringify())
  }
}
