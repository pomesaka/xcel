///|
test "FixReply: 値と書式の直し、書けなかったものを同じ値に読み、読めない項目は失敗にする" {
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  let value : @view.Fixed = {
    rules: [@view.CheckRule::parse("number-as-text").unwrap()],
    sheet: "S",
    at: Cell(at("A3")),
    change: Value(
      before=Some(Value(Text("1,234"))),
      after=Value(Number(1234.0)),
    ),
  }
  let format : @view.Fixed = {
    rules: [@view.CheckRule::parse("heavy-borders").unwrap()],
    sheet: "T",
    at: Cell(at("B2")),
    change: Format(
      num_fmt=Some(Builtin(3)),
      italic=Some(false),
      border=Some({
        left: Some(Line(Thin)),
        right: Some(Erase),
        top: None,
        bottom: None,
      }),
      wrap=None,
      horizontal=None,
      vertical=None,
      styles=Some((4, 7)),
    ),
  }
  // 段 C の直し。列の幅、行の高さ（既定から中身に合わせた高さ、手で決めた高さから既定）、折り返しと縦の揃え
  let width : @view.Fixed = {
    rules: [@view.CheckRule::parse("column-too-wide").unwrap()],
    sheet: "S",
    at: Col(4),
    change: Width(before=None, after=47.25),
  }
  let height : @view.Fixed = {
    rules: [@view.CheckRule::parse("row-height-off").unwrap()],
    sheet: "S",
    at: Row(4),
    change: Height(before=None, after=Some(Fitted(36.0))),
  }
  let lowered : @view.Fixed = {
    ..height,
    change: Height(before=Some(Custom(60.0)), after=None),
  }
  let wrapped : @view.Fixed = {
    rules: [@view.CheckRule::parse("text-clipped").unwrap()],
    sheet: "S",
    at: Cell(at("C7")),
    change: Format(
      num_fmt=None,
      italic=None,
      border=None,
      wrap=Some(true),
      horizontal=None,
      vertical=Some(Top),
      styles=Some((1, 2)),
    ),
  }
  let skip : @view.CellSkip = {
    at: at("A4"),
    now: Value(Text("x")),
    why: Changed,
  }
  let cases : Array[@view.FixReply] = [
    {
      version: 3,
      sheet: Some("S"),
      dry_run: false,
      fixed: [value, format, width, height, lowered, wrapped],
      skipped: [],
      failed: [Cell(sheet="S", skip~), Sheet(sheet="T", message="断った")],
      renamed: [],
    },
    // dry_run は書式の番号を持たず、直す前の中身の無い値の直しもある
    {
      version: 2,
      sheet: None,
      dry_run: true,
      fixed: [
        { ..value, change: Value(before=None, after=Value(Number(1.0))), },
        {
          ..format,
          change: Format(
            num_fmt=Some(Code("#,##0")),
            italic=None,
            border=None,
            wrap=None,
            horizontal=None,
            vertical=None,
            styles=None,
          ),
        },
      ],
      skipped: [],
      failed: [],
      renamed: [],
    },
  ]
  for c in cases {
    assert_eq(@view.FixReply::of_json(c.to_json()), Ok(c))
  }
  // (行, fixed の 1 件)
  let bad : Array[(String, Json)] = [
    (
      "知らない規則",
      { "rules": ["no-such-rule"], "sheet": "S", "at": "A1", "italic": false },
    ),
    (
      "番地が読めない",
      { "rules": [], "sheet": "S", "at": "?", "italic": false },
    ),
    (
      "値の直しに before が無い",
      { "rules": [], "sheet": "S", "at": "A1", "after": { "value": 1 } },
    ),
    (
      "罫線の線の名前を読めない",
      { "rules": [], "sheet": "S", "at": "A1", "border": { "left": "wavy" } },
    ),
    (
      "書式の番号が片方だけ",
      { "rules": [], "sheet": "S", "at": "A1", "style_before": 1 },
    ),
  ]
  for c in bad {
    let reply : Json = {
      "version": 1,
      "dry_run": false,
      "fixed": [c.1],
      "skipped": [],
      "failed": [],
    }
    assert_true(@view.FixReply::of_json(reply) is Err(_), msg=c.0)
  }
  // failed の why が理由の文でも CellSkip の形でもない
  let reply : Json = {
    "version": 1,
    "dry_run": false,
    "fixed": [],
    "skipped": [],
    "failed": [{ "sheet": "S", "why": 1 }],
  }
  assert_true(@view.FixReply::of_json(reply) is Err(_))
}
