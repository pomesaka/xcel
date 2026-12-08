///|
test "format_patch: 操作を書式の差分にし、太字と揃えは打つ先の今の書式から決める" {
  let none : @core.FormatPatch = {
    num_fmt: None,
    bold: None,
    fill: None,
    horizontal: None,
    wrap: None,
  }
  let plain : FormatState = {
    bold: false,
    fill: None,
    align: Some(General),
    num_fmt: Some("General"),
  }
  let cases : Array[(String, FormatAction, FormatState?, @core.FormatPatch)] = [
    (
      "太字でないセルで切り替えると付ける",
      ToggleBold,
      Some(plain),
      { ..none, bold: Some(true), },
    ),
    (
      "太字のセルで切り替えると外す",
      ToggleBold,
      Some({ ..plain, bold: true, }),
      { ..none, bold: Some(false), },
    ),
    (
      "書式が届く前の切り替えは付ける",
      ToggleBold,
      None,
      { ..none, bold: Some(true), },
    ),
    (
      "塗りを外す",
      Fill(ClearFill),
      Some(plain),
      { ..none, fill: Some(ClearFill), },
    ),
    (
      "標準のセルを中央に揃える",
      Align(Center),
      Some(plain),
      { ..none, horizontal: Some(Center), },
    ),
    (
      "左のセルを中央に揃える",
      Align(Center),
      Some({ ..plain, align: Some(Left), }),
      { ..none, horizontal: Some(Center), },
    ),
    (
      "中央のセルでもう一度中央を押すと標準に戻す",
      Align(Center),
      Some({ ..plain, align: Some(Center), }),
      { ..none, horizontal: Some(General), },
    ),
    (
      "帯に無い揃えのセルは押した揃えにする",
      Align(Left),
      Some({ ..plain, align: None, }),
      { ..none, horizontal: Some(Left), },
    ),
    (
      "書式が届く前の揃えは押した揃えにする",
      Align(Right),
      None,
      { ..none, horizontal: Some(Right), },
    ),
    (
      "表示の形式",
      NumFmt("0.00"),
      Some(plain),
      { ..none, num_fmt: Some(@core.NumFmtSpec::Code("0.00")), },
    ),
    (
      "罫線は差分に入れない（本文の border で送る）",
      Border({ op: All, line: Thin, }),
      Some(plain),
      none,
    ),
  ]
  for c in cases {
    assert_eq(format_patch(c.1, c.2), c.3, msg=c.0)
  }
}

///|
test "FormatAction::parse: 帯のボタンの綴りを読み、読めないものは None" {
  let cases : Array[(String, String, FormatAction?)] = [
    ("bold", "", Some(ToggleBold)),
    ("fill", "#fff2cc", Some(Fill(SolidFill(Rgb(0xFFFFF2CC))))),
    ("fill", "none", Some(Fill(ClearFill))),
    ("fill", "red", None),
    ("align", "center", Some(Align(Center))),
    ("align", "justify", None),
    ("num", "0.00", Some(NumFmt("0.00"))),
    ("num", "", None),
    ("italic", "", None),
    ("border", "bottom thin", Some(Border({ op: Bottom, line: Thin, }))),
    ("border", "outside medium", Some(Border({ op: Outside, line: Medium, }))),
    ("border", "none thin", Some(Border({ op: NoBorder, line: Thin, }))),
    ("border", "diagonal thin", None),
    ("border", "bottom thick", None),
    ("border", "bottom", None),
    ("border", "", None),
  ]
  for c in cases {
    assert_eq(FormatAction::parse(c.0, c.1), c.2, msg="\{c.0} \{c.1}")
  }
}

///|
test "border_items: 罫線のメニューの項目の arg は、同じ罫線として読み戻せる" {
  assert_eq(border_items.map(b => border_arg(b.1)), [
    "bottom thin", "top thin", "left thin", "right thin", "outside thin", "all thin",
    "outside medium", "none thin",
  ])
  for b in border_items {
    assert_eq(
      FormatAction::parse("border", border_arg(b.1)),
      Some(Border(b.1)),
      msg=b.0,
    )
  }
}

///|
test "FormatState::of_reply: /api/cell の format を読む" {
  let parse = (s : String) => @json.parse(s) catch { _ => Json::null() }
  let cases : Array[(String, String, FormatState?)] = [
    (
      "太字で塗りで中央",
      "{\"input\":\"x\",\"format\":{\"bold\":true,\"fill\":\"#FFFF00\",\"align\":\"center\",\"num_fmt\":\"0.00\"}}",
      Some({
        bold: true,
        fill: Some("#FFFF00"),
        align: Some(Center),
        num_fmt: Some("0.00"),
      }),
    ),
    (
      "塗りなしで標準",
      "{\"format\":{\"bold\":false,\"fill\":null,\"align\":\"general\",\"num_fmt\":null}}",
      Some({ bold: false, fill: None, align: Some(General), num_fmt: None, }),
    ),
    (
      "帯に無い揃え",
      "{\"format\":{\"bold\":false,\"fill\":null,\"align\":null}}",
      Some({ bold: false, fill: None, align: None, num_fmt: None, }),
    ),
    ("format が無い（古いサーバー）", "{\"input\":\"x\"}", None),
    ("bold が無い", "{\"format\":{\"fill\":null}}", None),
  ]
  for c in cases {
    assert_eq(FormatState::of_reply(parse(c.1)), c.2, msg=c.0)
  }
}

///|
test "decimals_step: 打つ先の形式から次の形式を決め、変えられないときと分からないときを分ける" {
  let plain : FormatState = {
    bold: false,
    fill: None,
    align: Some(General),
    num_fmt: Some("General"),
  }
  let fmt_of = (code : String) => Some({ ..plain, num_fmt: Some(code), })
  // (名前, 打つ先の書式, 増やすか, 見えている文字, 期待)
  let cases : Array[(String, FormatState?, Bool, String, DecimalsStep)] = [
    ("小数の桁を増やす", fmt_of("0.00"), true, "1.50", Next("0.000")),
    (
      "標準のセルは見えている文字から",
      Some(plain),
      true,
      "12",
      Next("0.0"),
    ),
    ("小数の無い形式は減らさない", fmt_of("0"), false, "3", Fixed),
    ("日付は変えない", fmt_of("yyyy/mm/dd"), true, "2026/12/06", Fixed),
    ("書式が届く前", None, true, "1.5", Unknown),
    (
      "形式の文字が分からない",
      Some({ ..plain, num_fmt: None, }),
      true,
      "1.5",
      Unknown,
    ),
  ]
  for c in cases {
    assert_eq(decimals_step(c.1, c.2, c.3), c.4, msg=c.0)
  }
}

///|
test "num_fmt_name: メニューの項目と同じ形式はその名前、ほかは None" {
  let cases : Array[(String?, String?)] = [
    (Some("\"¥\"#,##0"), Some("通貨")),
    (Some("h:mm"), Some("時刻")),
    (Some("#,##0.00"), Some("小数2桁")),
    (Some("General"), Some("標準")),
    (Some("0.000"), None),
    (None, None),
  ]
  for c in cases {
    assert_eq(num_fmt_name(c.0), c.1, msg=c.0.unwrap_or("None"))
  }
  // メニューの書式はどれも読める
  for n in num_fmt_items {
    assert_true(@core.NumFmt::parse(n.1) is Ok(_), msg=n.0)
  }
}

///|
test "fill_label: 見本の色は名前で、ほかの色は番号で言う" {
  assert_eq(fill_label(None), "塗りの色、今は塗りなし")
  assert_eq(fill_label(Some("#fff2cc")), "塗りの色、今は薄い黄")
  assert_eq(fill_label(Some("#123456")), "塗りの色、今は #123456")
}

///|
test "group_digits: 3 桁ごとに区切る" {
  let cases : Array[(Int32, String)] = [
    (0, "0"),
    (999, "999"),
    (1000, "1,000"),
    (65536, "65,536"),
    (1234567, "1,234,567"),
  ]
  for c in cases {
    assert_eq(group_digits(c.0), c.1)
  }
}

///|
test "format_refusal: styles.xml の無いブックだけ断る" {
  assert_eq(format_refusal(true), None)
  assert_true(format_refusal(false) is Some(_))
}
