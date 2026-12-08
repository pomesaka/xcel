///|
/// Office の既定のテーマ（clrScheme の順: dk1, lt1, dk2, lt2, accent1〜6, hlink, folHlink）。
let office_theme : Array[UInt32] = [
  0x000000, 0xFFFFFF, 0x44546A, 0xE7E6E6, 0x4472C4, 0xED7D31, 0xA5A5A5, 0xFFC000,
  0x5B9BD5, 0x70AD47, 0x0563C1, 0x954F72,
]

///|
let ctx : @core.ColorContext = { theme: office_theme, indexed: None, }

///|
test "色を #RRGGBB にする" {
  let cases : Array[(@core.Color, String?)] = [
    (Rgb(0xFF4472C4), Some("#4472C4")),
    (Rgb(0x00123456), Some("#123456")),
    (Indexed(10), Some("#FF0000")),
    (Indexed(64), Some("#000000")),
    (Indexed(99), None),
    (Auto, None),
    (Theme(0, 0.0), Some("#FFFFFF")), // theme 0 は lt1
    (Theme(1, 0.0), Some("#000000")), // theme 1 は dk1
    (Theme(2, 0.0), Some("#E7E6E6")), // theme 2 は lt2
    (Theme(3, 0.0), Some("#44546A")), // theme 3 は dk2
    (Theme(4, 0.0), Some("#4472C4")),
    (Theme(0, -4.9989318521683403e-2), Some("#F2F2F2")),
    (Theme(12, 0.0), None),
  ]
  for case in cases {
    let (c, want) = case
    assert_eq((c, c.to_hex(ctx)), (c, want))
  }
  // Excel の画面のテーマの色の一覧に出る値とは、チャンネルごとに 1 までのずれを許す。
  let near : Array[(@core.Color, UInt32)] = [
    (Theme(4, 0.39997558519241921), 0x8EA9DB), // アクセント 1、白 + 基本色 40%
    (Theme(4, -0.249977111117893), 0x2F5597), // アクセント 1、黒 + 基本色 25%
    (Theme(5, 0.79998168889431442), 0xFBE5D6), // アクセント 2、白 + 基本色 80%
    (Theme(5, -0.499984740745262), 0x843C0C), // アクセント 2、黒 + 基本色 50%
  ]
  for case in near {
    let (c, want) = case
    let got = @string.parse_int(c.to_hex(ctx).unwrap()[1:], radix=16) catch {
      _ => -1
    }
    let w = want.reinterpret_as_int()
    for shift in [16, 8, 0] {
      let d = ((got >> shift) & 0xFF) - ((w >> shift) & 0xFF)
      assert_true(
        d.abs() <= 1,
        msg="\{got} と \{w} が 1 より離れている",
      )
    }
  }
  let custom : @core.ColorContext = { theme: [], indexed: Some([0x112233]), }
  assert_eq(@core.Color::Indexed(0).to_hex(custom), Some("#112233"))
}

///|
/// 試しの評価器。式の綴りで結果を決め、呼ばれた (式, 基準, セル) を控える。
/// - TRUE、FALSE、NA、数
/// - X は評価できない
/// - dx<n、dx>=n は、基準からの列のずれ（at.col - origin.col）を比べる
fn fake(calls : Array[(String, String, String)]) -> @core.CfEvaluator {
  {
    eval: fn(f, origin, at) {
      calls.push((f, origin.to_a1(), at.to_a1()))
      let dx = at.col - origin.col
      match f {
        "TRUE" => Ok(Bool(true))
        "FALSE" => Ok(Bool(false))
        "NA" => Ok(Error(NA))
        "X" => Err("未実装の関数")
        _ =>
          if f.has_prefix("dx<") {
            Ok(Bool(dx < (@string.parse_int(f[3:]) catch { _ => 0 })))
          } else if f.has_prefix("dx>=") {
            Ok(Bool(dx >= (@string.parse_int(f[4:]) catch { _ => 0 })))
          } else if f.has_prefix("\"") {
            Ok(Text(f[1:f.length() - 1].to_owned()))
          } else {
            Ok(Number(@string.parse_double(f) catch { _ => 0.0 }))
          }
      }
    },
  }
}

///|
fn cref(a1 : String) -> @core.CellRef {
  @core.CellRef::parse(a1).unwrap()
}

///|
fn rule(
  kind : @core.CfKind,
  priority : Int32,
  dxf : Int32?,
  stop~ : Bool = false,
) -> @core.CfRule {
  { kind, priority, stop_if_true: stop, dxf, }
}

///|
fn fill_dxf(rgb : UInt32) -> @core.DiffFormat {
  {
    num_fmt: None,
    bold: None,
    italic: None,
    font_color: None,
    fill: Some(Solid(Rgb(rgb))),
  }
}

///|
let dxfs : Array[@core.DiffFormat] = [
  fill_dxf(0xFF0000), // 0
  fill_dxf(0x00FF00), // 1
  {
    num_fmt: None,
    bold: Some(true),
    italic: None,
    font_color: None,
    fill: None,
  }, // 2
]

///|
test "規則を priority の順に当て、書式を重ねる" {
  // (規則, 当たった priority, 塗り, 太字)
  let cases : Array[
    (Array[@core.ConditionalFormat], Array[Int32], UInt32?, Bool?),
  ] = [
    // priority の小さい規則の塗りが勝つ。書かれた順ではない。
    (
      [
        {
          ranges: [rng("A1:C3")],
          rules: [rule(Expression("TRUE"), 2, Some(1))],
        },
        { ranges: [rng("B2")], rules: [rule(Expression("TRUE"), 1, Some(0))], },
      ],
      [1, 2],
      Some(0xFF0000),
      None,
    ),
    // 違う項目は重なる。
    (
      [
        {
          ranges: [rng("A1:C3")],
          rules: [
            rule(Expression("TRUE"), 1, Some(2)),
            rule(Expression("TRUE"), 2, Some(1)),
          ],
        },
      ],
      [1, 2],
      Some(0x00FF00),
      Some(true),
    ),
    // stop_if_true が当たれば、後の規則は評価しない。
    (
      [
        {
          ranges: [rng("A1:C3")],
          rules: [
            rule(Expression("TRUE"), 1, Some(2), stop=true),
            rule(Expression("TRUE"), 2, Some(1)),
          ],
        },
      ],
      [1],
      None,
      Some(true),
    ),
    // stop_if_true でも、当たらなければ次へ進む。
    (
      [
        {
          ranges: [rng("A1:C3")],
          rules: [
            rule(Expression("FALSE"), 1, Some(2), stop=true),
            rule(Expression("1"), 2, Some(1)),
          ],
        },
      ],
      [2],
      Some(0x00FF00),
      None,
    ),
    // 範囲の外の規則は当てない。エラー値、0、文字は偽。
    (
      [
        { ranges: [rng("D4")], rules: [rule(Expression("TRUE"), 1, Some(0))], },
        {
          ranges: [rng("B2")],
          rules: [
            rule(Expression("NA"), 2, Some(0)),
            rule(Expression("0"), 3, Some(0)),
            rule(Expression("\"x\""), 4, Some(0)),
          ],
        },
      ],
      [],
      None,
      None,
    ),
  ]
  for case in cases {
    let (cfs, want_matched, want_fill, want_bold) = case
    let s = @core.SheetDraft::new("S")
    for cf in cfs {
      add_cf(s.sheet(), cf)
    }
    let out = @core.CfPlan::new(s.sheet()).evaluate(
      s.sheet(),
      dxfs,
      cref("B2"),
      fake([]),
    )
    assert_eq(out.matched, want_matched)
    assert_eq(out.format.fill, want_fill.map(fn(c) { Solid(Rgb(c)) }))
    assert_eq(out.format.bold, want_bold)
    assert_eq(out.failures, [])
  }
}

///|
test "評価できなかった規則を当たらなかった規則と分ける" {
  let s = @core.SheetDraft::new("S")
  add_cf(s.sheet(), {
    ranges: [rng("A1:C3")],
    rules: [
      rule(Expression("X"), 1, Some(0)),
      rule(Unsupported("dataBar"), 2, None),
      rule(Expression("TRUE"), 3, Some(9)),
      rule(CellIs(Op(Eq, "X")), 4, Some(0)),
    ],
  })
  let out = @core.CfPlan::new(s.sheet()).evaluate(
    s.sheet(),
    dxfs,
    cref("A1"),
    fake([]),
  )
  assert_eq(out.matched, [3])
  assert_eq(out.failures, [
    { priority: 1, reason: "未実装の関数", },
    { priority: 2, reason: "未対応の規則の種類 dataBar", },
    { priority: 3, reason: "dxf 9 が dxfs に無い", },
    { priority: 4, reason: "未実装の関数", },
  ])
}

///|
/// 基準は範囲の並びの左上（行が最も上の範囲。ここでは 2 つ目の F1）。sqref に書いた順の最初の範囲ではない
test "式は規則の範囲の並びの左上を基準にして評価する" {
  let s = @core.SheetDraft::new("S")
  add_cf(s.sheet(), {
    ranges: [rng("C3:D4"), rng("F1")],
    rules: [rule(Expression("TRUE"), 1, Some(0))],
  })
  let calls = []
  let plan = @core.CfPlan::new(s.sheet())
  for a1 in ["C3", "D4", "F1", "E1"] {
    let _ = plan.evaluate(s.sheet(), dxfs, cref(a1), fake(calls))
  }
  assert_eq(calls, [
    ("TRUE", "F1", "C3"),
    ("TRUE", "F1", "D4"),
    ("TRUE", "F1", "F1"),
  ])
}

///|
test "cellIs でセルの値を比べる" {
  let cases : Array[(@core.Value, @core.Comparison, Bool)] = [
    (Number(5.0), Op(Eq, "5"), true),
    (Number(5.0), Op(Ne, "5"), false),
    (Number(5.0), Op(Gt, "4"), true),
    (Number(5.0), Op(Ge, "5"), true),
    (Number(5.0), Op(Lt, "5"), false),
    (Number(5.0), Op(Le, "5"), true),
    (Number(5.0), Between("1", "10"), true),
    (Number(5.0), Between("10", "1"), true),
    (Number(5.0), NotBetween("1", "10"), false),
    (Number(11.0), NotBetween("1", "10"), true),
    (Empty, Op(Lt, "1"), true), // 空は 0
    (Text("ABC"), Op(Eq, "\"abc\""), true), // 文字は大文字小文字を区別しない
    (Text("abc"), Op(Eq, "5"), false), // 種類が違えば当たらない
    (Number(5.0), Op(Eq, "NA"), false), // エラー値とは比べない
  ]
  for case in cases {
    let (v, cmp, want) = case
    let s = @core.SheetDraft::new("S")
    let _ = s.set(cref("A1"), @core.Cell::new(v))
    add_cf(s.sheet(), {
      ranges: [rng("A1")],
      rules: [rule(CellIs(cmp), 1, Some(0))],
    })
    let out = @core.CfPlan::new(s.sheet()).evaluate(
      s.sheet(),
      dxfs,
      cref("A1"),
      fake([]),
    )
    assert_eq((v, cmp, out.matched.length() == 1), (v, cmp, want))
  }
}

///|
test "棒は、問いの範囲と規則の範囲の重なりだけから作る" {
  let s = @core.SheetDraft::new("S")
  add_cf(s.sheet(), {
    ranges: [rng("B1:F1"), rng("B3:F3")],
    rules: [rule(Expression("dx<3"), 1, Some(0))],
  })
  // 規則の範囲の右の端まで塗る棒
  add_cf(s.sheet(), {
    ranges: [rng("H5:I5")],
    rules: [rule(Expression("TRUE"), 2, Some(0))],
  })
  // (問いの範囲, 棒（行, 始まり, 終わり）)
  let cases : Array[(String, Array[(Int32, String, String)])] = [
    ("A1:H3", [(0, "B1", "D1"), (2, "B3", "D3")]),
    // 規則の範囲よりずっと広い範囲（シートの使っている範囲が遠くまで広がったとき）
    ("A1:ZZ5000", [(0, "B1", "D1"), (2, "B3", "D3"), (4, "H5", "I5")]),
    // 問いの範囲が棒の途中で切る
    ("C1:C3", [(0, "C1", "C1"), (2, "C3", "C3")]),
    ("A2:H2", []),
    ("J1:K9", []),
  ]
  for c in cases {
    let report = @core.cf_bars(
      s.sheet(),
      styles_with_dxfs(),
      rng(c.0),
      fake([]),
      ctx,
      _ => None,
    )
    assert_eq(
      report.bars.map(b => (b.row, b.from.to_a1(), b.to.to_a1())),
      c.1,
      msg=c.0,
    )
  }
}

///|
test "棒を作る範囲は、規則の範囲の並びの順によらず全部を囲む" {
  let s = @core.SheetDraft::new("S")
  // 後に書いた範囲が前の範囲より上で左にある
  add_cf(s.sheet(), {
    ranges: [rng("D5:E5"), rng("B2:C2")],
    rules: [rule(Expression("TRUE"), 1, Some(0))],
  })
  let report = @core.cf_bars(
    s.sheet(),
    styles_with_dxfs(),
    rng("A1:F6"),
    fake([]),
    ctx,
    _ => None,
  )
  assert_eq(report.bars.map(b => (b.row, b.from.to_a1(), b.to.to_a1())), [
    (1, "B2", "C2"),
    (4, "D5", "E5"),
  ])
}

///|
test "塗りを行ごとの棒にまとめる" {
  let s = @core.SheetDraft::new("S")
  // B〜D 列（基準 B からのずれ 0〜2）は赤、E〜F 列は緑、G 列は塗らない。行 2 は規則の外。
  add_cf(s.sheet(), {
    ranges: [rng("B1:F1"), rng("B3:F3")],
    rules: [
      rule(Expression("dx<3"), 1, Some(0), stop=true),
      rule(Expression("dx>=3"), 2, Some(1)),
    ],
  })
  add_cf(s.sheet(), {
    ranges: [rng("H1")],
    rules: [rule(Unsupported("iconSet"), 3, None)],
  })
  let header = fn(col : Int32) -> String? {
    if col == 0 {
      None
    } else {
      Some("d" + col.to_string())
    }
  }
  let report = @core.cf_bars(
    s.sheet(),
    styles_with_dxfs(),
    rng("A1:H3"),
    fake([]),
    ctx,
    header,
  )
  let got = report.bars.map(fn(b) {
    (b.row, b.from.to_a1(), b.to.to_a1(), b.from_header, b.to_header, b.fill)
  })
  assert_eq(got, [
    (0, "B1", "D1", Some("d1"), Some("d3"), "#FF0000"),
    (0, "E1", "F1", Some("d4"), Some("d5"), "#00FF00"),
    (2, "B3", "D3", Some("d1"), Some("d3"), "#FF0000"),
    (2, "E3", "F3", Some("d4"), Some("d5"), "#00FF00"),
  ])
  assert_eq(report.failures, [
    (3, cref("H1"), "未対応の規則の種類 iconSet"),
  ])
  // 棒は塗りを決めた規則を持つ。行 1 と行 3 で同じ並びなので、規則ごとに帯にまとまる
  assert_eq(report.bars.map(b => b.priority), [1, 2, 1, 2])
  assert_eq(report.rule_rows.get(1), Some(2))
  let (rest, bands) = @core.fold_bands(report.bars, report.rule_rows)
  assert_eq(rest, [])
  assert_eq(
    bands.map(b => (b.priority, b.from_col, b.to_col, b.fill, b.rows)),
    [(1, 1, 3, "#FF0000", [0, 2]), (2, 4, 5, "#00FF00", [0, 2])],
  )
}

///|
test "帯にまとめるのは、規則の掛かる全部の行で同じ並びの規則だけ" {
  let bar = (row : Int32, from : Int32, to : Int32, priority : Int32) => {
    let b : @core.CfBar = {
      row,
      from: { row, col: from, },
      to: { row, col: to, },
      from_header: None,
      to_header: None,
      fill: "#CCCCCC",
      priority,
    }
    b
  }
  // 規則 1 と 2 は、範囲の中で 2 行に掛かる。規則 3 は 3 行に掛かる
  let rule_rows : Map[Int32, Int32] = { 1: 2, 2: 2, 3: 3 }
  let cases : Array[(String, Array[@core.CfBar], Array[Int32], Array[Int32])] = [
    // (説明, 棒, 帯になった規則, 棒のまま残った棒の行)
    ("1 行だけの規則は棒のまま", [bar(0, 1, 2, 1)], [], [0]),
    (
      "掛かる行のうち 1 行でも棒が無ければ棒のまま（期限切れの印など）",
      [bar(0, 1, 2, 3), bar(1, 1, 2, 3)],
      [],
      [0, 1],
    ),
    (
      "行で並びが違えば棒のまま",
      [bar(0, 1, 2, 1), bar(1, 1, 3, 1)],
      [],
      [0, 1],
    ),
    (
      "同じ並びの規則だけを帯にし、ほかの規則の棒は残す",
      [bar(0, 1, 2, 1), bar(0, 5, 6, 2), bar(1, 1, 2, 1), bar(1, 7, 7, 2)],
      [1],
      [0, 1],
    ),
    (
      "列が同じでも塗りが違えば棒のまま",
      [bar(0, 1, 2, 1), { ..bar(1, 1, 2, 1), fill: "#FF0000", }],
      [],
      [0, 1],
    ),
    (
      "1 行に 2 本の棒の規則も、全行で同じなら帯",
      [bar(0, 1, 1, 1), bar(0, 3, 3, 1), bar(4, 1, 1, 1), bar(4, 3, 3, 1)],
      [1, 1],
      [],
    ),
  ]
  for c in cases {
    let (rest, bands) = @core.fold_bands(c.1, rule_rows)
    assert_eq(bands.map(b => b.priority), c.2, msg=c.0)
    assert_eq(rest.map(b => b.row), c.3, msg=c.0)
  }
}

///|
test "棒が範囲の右端まで続く" {
  let s = @core.SheetDraft::new("S")
  add_cf(s.sheet(), {
    ranges: [rng("A1:C1")],
    rules: [rule(Expression("TRUE"), 1, Some(0))],
  })
  let report = @core.cf_bars(
    s.sheet(),
    styles_with_dxfs(),
    rng("B1:C1"),
    fake([]),
    ctx,
    fn(_) { None },
  )
  assert_eq(report.bars.map(fn(b) { (b.from.to_a1(), b.to.to_a1()) }), [
    ("B1", "C1"),
  ])
}

///|
fn styles_with_dxfs() -> @core.StyleTable {
  let st = @core.StyleTable::new()
  st.dxfs.append(dxfs)
  st
}

///|
fn add_cf(s : @core.Sheet, cf : @core.ConditionalFormat) -> Unit {
  s.add_conditional_format(cf).unwrap()
}

///|
test "duplicateValues と uniqueValues" {
  let s = @core.SheetDraft::new("S")
  let cells : Array[(String, @core.Value)] = [
    ("A1", Text("a")),
    ("A2", Text("A")), // 大文字と小文字は区別しない
    ("A3", Number(1.0)),
    ("A4", Text("1")), // 数と文字は別の値
    ("A5", Text("")), // 空の文字列は数えない
    ("A6", Text("")),
    ("B1", Text("b")), // 範囲の外の B1 とは比べない
    ("B2", Text("b")),
    ("C1", Number(1.0)), // 2 つめの範囲
  ]
  for c in cells {
    s.set(cref(c.0), @core.Cell::new(c.1)).unwrap()
  }
  // 範囲が重なっても、A1 は 1 回だけ数える
  let ranges = [
    @core.Range::parse("A1:A7").unwrap(),
    @core.Range::parse("A1:A1").unwrap(),
    @core.Range::parse("C1").unwrap(),
  ]
  s
  .sheet()
  .add_conditional_format({
    ranges,
    rules: [rule(DuplicateValues, 1, Some(0))],
  })
  .unwrap()
  s
  .sheet()
  .add_conditional_format({ ranges, rules: [rule(UniqueValues, 2, Some(1))], })
  .unwrap()
  let plan = @core.CfPlan::new(s.sheet())
  // (セル, 当たった priority)
  let want : Array[(String, Array[Int32])] = [
    ("A1", [1]),
    ("A2", [1]),
    ("A3", [1]),
    ("A4", [2]),
    ("A5", []),
    ("A7", []), // 空のセル
    ("C1", [1]),
  ]
  for w in want {
    let out = plan.evaluate(s.sheet(), dxfs, cref(w.0), fake([]))
    assert_eq((w.0, out.matched), w)
  }
}
