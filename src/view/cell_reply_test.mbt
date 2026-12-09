///|
test "FormatShown::of_json: /api/cell の format を読み、読めなければ失敗にする" {
  // (行, format, 読んだ書式。None は読めない)
  let cases : Array[(String, Json, @view.FormatShown?)] = [
    (
      "太字で塗りで中央",
      {
        "bold": true,
        "fill": "#FFFF00",
        "align": "center",
        "valign": "top",
        "num_fmt": "0.00",
      },
      Some({
        bold: true,
        fill: Some("#FFFF00"),
        align: Some(Center),
        valign: Some(Top),
        num_fmt: Some("0.00"),
      }),
    ),
    (
      "塗りなしで標準",
      { "bold": false, "fill": null, "align": "general", "num_fmt": null },
      Some({
        bold: false,
        fill: None,
        align: Some(General),
        valign: None,
        num_fmt: None,
      }),
    ),
    (
      "帯に無い揃え",
      { "bold": false, "fill": null, "align": null, "valign": null },
      Some({
        bold: false,
        fill: None,
        align: None,
        valign: None,
        num_fmt: None,
      }),
    ),
    ("bold が無い", { "fill": null }, None),
    ("知らない揃え", { "bold": false, "align": "diagonal" }, None),
    ("知らない縦の揃え", { "bold": false, "valign": "justify" }, None),
    ("塗りが文字でない", { "bold": false, "fill": 1 }, None),
  ]
  for c in cases {
    assert_eq(@view.FormatShown::of_json(c.1).to_option(), c.2, msg=c.0)
  }
}

///|
test "CellReply: サーバーが書いた /api/cell の返事を、画面が同じ値に読む" {
  let format : @view.FormatShown = {
    bold: true,
    fill: None,
    align: Some(Right),
    valign: Some(Center),
    num_fmt: Some("General"),
  }
  let base : @view.CellReply = {
    at: @core.CellRef::parse("B3").unwrap(),
    input: "=A1+1",
    format,
    version: 4,
    validation: None,
    note: None,
    link: None,
    google: None,
  }
  // (行, 返事)
  let cases : Array[(String, @view.CellReply)] = [
    ("欄の足りないセル", base),
    (
      "規則、メモ、リンク、Google の式がある",
      {
        ..base,
        validation: Some({ "type": "list" }),
        note: Some({ "text": "n" }),
        link: Some("https://example.com"),
        google: Some(Formula("FOO(A1)")),
      },
    ),
    ("配列の結果の一部", { ..base, google: Some(ArrayPart), }),
  ]
  for c in cases {
    assert_eq(@view.CellReply::of_json(c.1.to_json()), Ok(c.1), msg=c.0)
  }
}

///|
test "CellReply::of_json: 欄が足りない返事は空のセルでなく失敗にする" {
  // (行, 返事)
  let cases : Array[(String, Json)] = [
    ("返事でない", Json::null()),
    (
      "input が無い",
      { "at": "A1", "version": 1, "format": { "bold": false } },
    ),
    ("format が無い", { "at": "A1", "input": "", "version": 1 }),
    (
      "番地でない",
      { "at": "?", "input": "", "version": 1, "format": { "bold": false } },
    ),
  ]
  for c in cases {
    assert_true(@view.CellReply::of_json(c.1) is Err(_), msg=c.0)
  }
}
