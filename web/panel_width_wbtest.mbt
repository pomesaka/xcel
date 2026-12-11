///|
test "panel_bounds: 格子に 400px を残し、窓が狭くても下限の 320px は割らない" {
  let cases : Array[(Int32, (Int32, Int32))] = [
    (1280, (320, 880)),
    (721, (320, 321)),
    (720, (320, 320)),
    (640, (320, 320)),
  ]
  for c in cases {
    let (vw, want) = c
    let b = panel_bounds(vw)
    assert_eq((b.min, b.max), want, msg="窓 \{vw}")
  }
}

///|
test "PanelBounds::clamp: 下限と上限に収める" {
  let b : PanelBounds = { min: 320, max: 880, }
  let cases : Array[(Int32, Int32)] = [
    (100, 320),
    (320, 320),
    (500, 500),
    (880, 880),
    (2000, 880),
  ]
  for c in cases {
    let (w, want) = c
    assert_eq(b.clamp(w), want, msg="\{w}")
  }
}

///|
test "default_panel_width: 窓の 45% を、1024px 未満では 320px、それ以上では 384px で止める" {
  let cases : Array[(Int32, Int32)] = [
    (1280, 384),
    (1024, 384),
    (1023, 320),
    (640, 288),
  ]
  for c in cases {
    let (vw, want) = c
    assert_eq(default_panel_width(vw), want, msg="窓 \{vw}")
  }
}

///|
test "step_panel_width: ← で広げ、→ で狭め、Home は下限、End は上限。端で止まる" {
  let b : PanelBounds = { min: 320, max: 880, }
  // (キー, Shift, 今の幅, 期待)
  let cases : Array[(String, Bool, Int32, Int32?)] = [
    ("ArrowLeft", false, 400, Some(416)),
    ("ArrowLeft", true, 400, Some(464)),
    ("ArrowRight", false, 400, Some(384)),
    ("ArrowRight", true, 400, Some(336)),
    ("Home", false, 400, Some(320)),
    ("End", false, 400, Some(880)),
    ("ArrowLeft", false, 870, Some(880)),
    ("ArrowRight", true, 340, Some(320)),
    // 窓を狭めて今の幅が上限を超えていても、上限に収める
    ("ArrowLeft", false, 1000, Some(880)),
    ("ArrowUp", false, 400, None),
    ("a", false, 400, None),
    ("Enter", false, 400, None),
  ]
  for c in cases {
    let (key, shift, now, want) = c
    assert_eq(
      step_panel_width(key, shift, now, b),
      want,
      msg="\{key} shift=\{shift} \{now}",
    )
  }
}

///|
test "parse_panel_pref: 正の整数の文字列だけを好みとして読む" {
  let cases : Array[(String, Int32?)] = [
    ("", None),
    ("320", Some(320)),
    ("abc", None),
    ("320px", None),
    ("12.5", None),
    ("-5", None),
    ("0", None),
    ("99999999", None),
  ]
  for c in cases {
    let (s, want) = c
    assert_eq(parse_panel_pref(s), want, msg=s)
  }
}

///|
test "PanelWidth: 窓を狭めても好みは変えず、広げ直すと好みの幅に戻る" {
  let p : PanelWidth = { pref: None, }
  assert_eq(p.width(1280), 384)
  p.choose(800, 1280)
  assert_eq(p.width(1280), 800)
  assert_eq(p.width(1000), 600)
  assert_eq(p.pref, Some(800))
  assert_eq(p.width(1280), 800)
}

///|
test "PanelWidth::choose: 選んだ幅は、そのときの窓の上限と下限に収めて覚える" {
  let p : PanelWidth = { pref: None, }
  p.choose(2000, 1280)
  assert_eq(p.pref, Some(880))
  p.choose(10, 1280)
  assert_eq(p.pref, Some(320))
}

///|
test "PanelWidth::key: 扱うキーは今の幅から変えて覚え、扱わないキーは好みを変えない" {
  let p : PanelWidth = { pref: None, }
  assert_eq(p.key("Tab", false, 1280), false)
  assert_eq(p.pref, None)
  assert_eq(p.key("ArrowLeft", false, 1280), true)
  assert_eq(p.pref, Some(400))
}

///|
test "width_text: 何の幅かを添える" {
  assert_eq(width_text(384), "パネルの幅 384px")
}

///|
test "PanelWidth::reset: 好みを消すと、窓の幅で決まる既定の幅に戻る" {
  let p : PanelWidth = { pref: Some(800), }
  p.reset()
  assert_eq(p.pref, None)
  assert_eq(p.width(1280), 384)
}

///|
test "PanelWidth::key: 端で押して幅が変わらないときは、好みを覚え直さない" {
  let p : PanelWidth = { pref: Some(880), }
  // 窓 720 では上限が 320 で、使う幅も 320。← を押しても変わらない
  assert_eq(p.key("ArrowLeft", false, 720), true)
  assert_eq(p.pref, Some(880))
  assert_eq(p.width(1280), 880)
}
