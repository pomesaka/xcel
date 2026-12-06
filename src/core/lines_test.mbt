///|
fn ins(at : Int32, count : Int32) -> @core.LineEdit {
  Insert(axis=Rows, at~, count~)
}

///|
fn del(at : Int32, count : Int32) -> @core.LineEdit {
  Delete(axis=Rows, at~, count~)
}

///|
fn label(e : @core.LineEdit) -> String {
  match e {
    Insert(at~, count~, ..) => "Insert(\{at}, \{count})"
    Delete(at~, count~, ..) => "Delete(\{at}, \{count})"
  }
}

///|
/// 式を書き換えない rewrite。
fn keep_formulas(
  text : String,
  _home : String,
  _drow : Int32,
  _dcol : Int32,
) -> String? {
  Some(text)
}

///|
test "LineEdit::row は行の移る先を返し、消える行と端の外へ出る行は None" {
  let last = @core.MAX_ROWS - 1
  let cases : Array[(@core.LineEdit, Int32, Int32?)] = [
    (ins(5, 2), 4, Some(4)),
    (ins(5, 2), 5, Some(7)),
    (ins(0, 1), last, None),
    (ins(0, 1), last - 1, Some(last)),
    (del(3, 2), 2, Some(2)),
    (del(3, 2), 3, None),
    (del(3, 2), 4, None),
    (del(3, 2), 5, Some(3)),
  ]
  for c in cases {
    assert_eq(c.0.index(c.1), c.2, msg="\{label(c.0)} row \{c.1.to_string()}")
  }
}

///|
test "LineEdit::span は範囲を伸ばし、動かし、縮め、全部消えたら None" {
  let last = @core.MAX_ROWS - 1
  let cases : Array[(@core.LineEdit, (Int32, Int32), (Int32, Int32)?)] = [
    // 始まり < at <= 終わりなら伸びる
    (ins(5, 2), (2, 5), Some((2, 7))),
    (ins(5, 2), (2, 4), Some((2, 4))),
    // 始まりがちょうど at なら動く
    (ins(5, 2), (5, 8), Some((7, 10))),
    // 端で止める
    (ins(0, 1), (0, last), Some((1, last))),
    (ins(1, 1), (0, last), Some((0, last))),
    (ins(0, 1), (last, last), None),
    (del(3, 2), (1, 6), Some((1, 4))),
    (del(3, 2), (3, 4), None),
    (del(3, 2), (4, 7), Some((3, 5))),
    (del(3, 2), (0, 3), Some((0, 2))),
    (del(3, 2), (0, 2), Some((0, 2))),
    (del(3, 2), (5, 6), Some((3, 4))),
  ]
  for c in cases {
    assert_eq(
      c.0.span(c.1.0, c.1.1),
      c.2,
      msg="\{label(c.0)} span (\{c.1.0}, \{c.1.1})",
    )
  }
  assert_eq(del(1, 1).range(rng("B2:C5")), Some(rng("B2:C4")))
}

///|
test "LineEdit::splits は配列数式の範囲の一部だけを動かす編集を見分ける" {
  // 範囲は行 2..4（A3:A5）
  let r = rng("A3:A5")
  let cases : Array[(@core.LineEdit, Bool)] = [
    (ins(3, 1), true),
    (ins(4, 1), true),
    (ins(2, 1), false),
    (ins(5, 1), false),
    (del(3, 1), true),
    (del(2, 3), false),
    (del(1, 2), true),
    (del(0, 2), false),
  ]
  for c in cases {
    assert_eq(c.0.splits(r), c.1, msg="\{label(c.0)}")
  }
}

///|
test "LineEdit::check は範囲の外の編集を断る" {
  let last = @core.MAX_ROWS - 1
  let cases : Array[(@core.LineEdit, Bool)] = [
    (ins(0, 1), true),
    (ins(last, 1), true),
    (del(last, 1), true),
    (ins(0, 0), false),
    (del(0, 0), false),
    (del(last, 2), false),
    (ins(-1, 1), false),
    (ins(@core.MAX_ROWS, 1), false),
  ]
  for c in cases {
    assert_eq(c.0.check() is Ok(_), c.1, msg="\{label(c.0)}")
  }
}

///|
test "挿入して同じ所を消すと、端に触れない範囲は元に戻る" {
  let mut state = 12345UL
  let next = (n : Int32) => {
    state = state * 6364136223846793005UL + 1442695040888963407UL
    ((state >> 33).to_int() & 0x7fffffff) % n
  }
  for _ in 0..<500 {
    let at_row = next(100)
    let count = 1 + next(5)
    let first = next(100)
    let last = first + next(20)
    let back = ins(at_row, count)
      .span(first, last)
      .bind(s => del(at_row, count).span(s.0, s.1))
    assert_eq(back, Some((first, last)), msg="at=\{at_row} count=\{count}")
  }
}

///|
/// 行の編集を試すシート。
/// - A1 は値、B3 は書式 2 だけ、C5 は値、行 4（0 から数えて 3）は高さ 30 と書式 1
/// - 結合 A3:B5 と D3:D4、条件付き書式 A1:A3 と C5、入力規則 C5:C8、オートフィルター A1:D10、固定 3 行
fn edit_sheet() -> @core.Sheet {
  let s = @core.Sheet::new("S")
  s.set(at("A1"), @core.Cell::of_value(Number(1.0))).unwrap()
  s.set(at("B3"), { value: Empty, formula: None, style: 2, }).unwrap()
  s.set(at("C5"), @core.Cell::of_value(Number(5.0))).unwrap()
  s
  .set_row_info(
    3,
    Some({
      height: Some(30.0),
      hidden: false,
      style: Some(1),
      outline_level: 0,
      collapsed: false,
    }),
  )
  .unwrap()
  s.add_merge(rng("A3:B5")).unwrap()
  s.add_merge(rng("D3:D4")).unwrap()
  s
  .add_conditional_format({
    ranges: [rng("A1:A3"), rng("C5")],
    rules: [
      { kind: Expression("A1>0"), priority: 1, stop_if_true: false, dxf: None, },
    ],
  })
  .unwrap()
  s
  .add_validation({
    ranges: [rng("C5:C8")],
    kind: List("\"a,b\""),
    allow_blank: true,
    show_dropdown: true,
    error_style: Stop,
    show_prompt: false,
    show_error: false,
    prompt: None,
    error: None,
  })
  .unwrap()
  s.set_auto_filter(Some({ range: rng("A1:D10"), columns: [], })).unwrap()
  s.set_freeze(Some({ rows: 3, cols: 0, })).unwrap()
  s
}

///|
test "シートの行の編集で、セル、行の情報、結合、規則の範囲、オートフィルター、固定が動く" {
  // (編集, セルの番地, 結合, 条件付き書式の範囲, 入力規則の範囲, オートフィルター, 固定の行の数)
  let cases : Array[
    (
      @core.LineEdit,
      Array[String],
      Array[String],
      Array[String],
      Array[String],
      String?,
      Int32?,
    ),
  ] = [
    (
      del(3, 2),
      ["A1", "B3"],
      ["A3:B3"],
      ["A1:A3"],
      ["C4:C6"],
      Some("A1:D8"),
      Some(3),
    ),
    (
      ins(0, 1),
      ["A2", "B4", "C6"],
      ["A4:B6", "D4:D5"],
      ["A2:A4", "C6"],
      ["C6:C9"],
      Some("A2:D11"),
      Some(4),
    ),
    (del(0, 10), [], [], [], [], None, None),
    (
      ins(3, 1),
      ["A1", "B3", "C6"],
      ["A3:B6", "D3:D5"],
      ["A1:A3", "C6"],
      ["C6:C9"],
      Some("A1:D11"),
      Some(3),
    ),
  ]
  for c in cases {
    let s = edit_sheet()
    s.apply_line_edit("s", c.0, keep_formulas).unwrap()
    let cells = s
      .cells()
      .filter(p => p.1.value != Empty)
      .map(p => p.0.to_a1())
      .collect()
    let styled = s
      .cells()
      .filter(p => p.1.value == Empty)
      .map(p => p.0.to_a1())
      .collect()
    let all = cells + styled
    all.sort()
    let want = c.1.copy()
    want.sort()
    // 挿入した行の写した書式のセルは、want に入れていないので除く
    let all = all.filter(a => want.contains(a))
    assert_eq(all, want, msg="\{label(c.0)} cells")
    assert_eq(s.merges().map(r => r.to_a1()), c.2, msg="\{label(c.0)} merges")
    let cf = s.conditional_formats().map(f => f.ranges.map(r => r.to_a1()))
    assert_eq(
      cf,
      if c.3.is_empty() {
        []
      } else {
        [c.3]
      },
      msg="\{label(c.0)} cf",
    )
    let dv = s.validations().map(v => v.ranges.map(r => r.to_a1()))
    assert_eq(
      dv,
      if c.4.is_empty() {
        []
      } else {
        [c.4]
      },
      msg="\{label(c.0)} dv",
    )
    assert_eq(
      s.auto_filter().map(f => f.range.to_a1()),
      c.5,
      msg="\{label(c.0)} af",
    )
    assert_eq(s.freeze().map(f => f.rows), c.6, msg="\{label(c.0)} freeze")
  }
}

///|
test "挿入した行は、上の行の情報とセルの書式の番号を写し、値と式は写さない" {
  let s = edit_sheet()
  // 行 4（0 から数えて 3）の前に 2 行。上の行 3（B3 の書式 2 だけ）を写す
  s.apply_line_edit("S", ins(3, 2), keep_formulas).unwrap()
  assert_eq(s.get(at("B4")), Some({ value: Empty, formula: None, style: 2, }))
  assert_eq(s.get(at("B5")), Some({ value: Empty, formula: None, style: 2, }))
  assert_eq(s.row_info(3), None)
  // 行 4 の情報（高さ 30）の行を写す: 行 5 の前に入れる
  let s = edit_sheet()
  s.apply_line_edit("S", ins(4, 1), keep_formulas).unwrap()
  assert_eq(s.row_info(3).bind(i => i.height), Some(30.0))
  assert_eq(s.row_info(4).bind(i => i.height), Some(30.0))
  assert_eq(s.row_info(5), None)
  // 値は写さない: C5 の行（4）の下に入れても C6 は空
  let s = edit_sheet()
  s.apply_line_edit("S", ins(5, 1), keep_formulas).unwrap()
  assert_eq(s.get(at("C6")), None)
  assert_eq(s.get(at("C5")).map(c => c.value), Some(Number(5.0)))
  // at が 0 なら、動いた後の下の行（元の行 0）を写す。A1 は書式 0 の値なので、何も写さない
  let s = edit_sheet()
  s.apply_line_edit("S", ins(0, 1), keep_formulas).unwrap()
  assert_eq(s.get(at("A1")), None)
  assert_eq(s.row_info(0), None)
}

///|
test "挿入で端の外へ出るセルは、値か式があれば断り、書式だけなら消える" {
  let last : @core.CellRef = { row: @core.MAX_ROWS - 1, col: 0, }
  let s = @core.Sheet::new("S")
  s.set(last, @core.Cell::of_value(Number(1.0))).unwrap()
  assert_true(
    s.apply_line_edit("S", ins(0, 1), keep_formulas) is Err(OutOfBounds(_)),
  )
  assert_eq(s.get(last).map(c => c.value), Some(Number(1.0)))
  let s = @core.Sheet::new("S")
  s.set(last, { value: Empty, formula: None, style: 3, }).unwrap()
  s.apply_line_edit("S", ins(0, 1), keep_formulas).unwrap()
  assert_eq(s.cells().count(), 0)
}

///|
test "条件付き書式の式は、範囲の左上が変わると新しい左上から見た行と列の数を添えて書き換える" {
  // (範囲, 編集, rewrite に渡る相対の行の数)
  let cases : Array[(String, @core.LineEdit, Int32, Int32)] = [
    ("A3:A10", del(2, 1), 1, 0),
    // 新しい左上 A2 は、編集の前の A5（元の左上の 2 行下）
    ("A3:A10", del(1, 3), 2, 0),
    ("A3:A10", del(5, 1), 0, 0),
    ("A3:A10", del(0, 1), 0, 0),
    ("A3:A10", ins(0, 1), 0, 0),
    ("A3:A10", ins(4, 1), 0, 0),
    // 左上の範囲が全部消え、別の列の範囲が左上になる: 新しい左上 A3 は、編集の前の A5（B1 から 4 行下、1 列左）
    ("B1:B2 A5:A6", del(0, 2), 4, -1),
  ]
  for c in cases {
    let s = @core.Sheet::new("S")
    s
    .add_conditional_format({
      ranges: c.0.split(" ").map(p => rng(p.to_owned())).collect(),
      rules: [
        { kind: Expression("B1"), priority: 1, stop_if_true: false, dxf: None, },
      ],
    })
    .unwrap()
    let seen = []
    s
    .apply_line_edit("S", c.1, (t, home, drow, dcol) => {
      seen.push((t, home, drow, dcol))
      Some(t)
    })
    .unwrap()
    assert_eq(seen, [("B1", "S", c.2, c.3)], msg="\{c.0} \{label(c.1)}")
  }
}

///|
/// Sheet1 と Sheet2 のブック。Sheet1 の A3:A5 は配列数式、Sheet2 の A1 は Sheet1 を指す式。
fn edit_book() -> @core.Workbook {
  let book = @core.Workbook::new()
  book.add_sheet(@core.Sheet::new("Sheet1")).unwrap() |> ignore
  book.add_sheet(@core.Sheet::new("Sheet2")).unwrap() |> ignore
  let s1 = book.sheet("Sheet1").unwrap()
  s1.set(at("A1"), @core.Cell::of_value(Number(1.0))).unwrap()
  s1
  .set(at("A3"), {
    value: Number(1.0),
    formula: Some({ text: "B1:B3", kind: Array(rng("A3:A5")), }),
    style: 0,
  })
  .unwrap()
  s1
  .set(at("C7"), {
    value: Empty,
    formula: Some(@core.Formula::normal("A1")),
    style: 0,
  })
  .unwrap()
  let s2 = book.sheet("Sheet2").unwrap()
  s2
  .set(at("A1"), {
    value: Empty,
    formula: Some(@core.Formula::normal("Sheet1!C7")),
    style: 0,
  })
  .unwrap()
  book
  .add_defined_name({
    name: "top",
    local_sheet: None,
    formula: "Sheet1!$A$1",
    hidden: false,
  })
  .unwrap()
  book
}

///|
/// 式の頭に印を付ける rewrite（どの式に呼ばれたかを見る）。BAD を含む式は読めないものとする。
fn mark(text : String, _home : String, _drow : Int32, _dcol : Int32) -> String? {
  if text.contains("BAD") {
    None
  } else {
    Some("#" + text)
  }
}

///|
test "ブックの行の編集は、全部のシートの式と名前を書き換え、報告と記録を残す" {
  let book = edit_book()
  let report = book.apply_line_edit("sheet1", ins(5, 1), mark).unwrap()
  let s1 = book.sheet("Sheet1").unwrap()
  // C7 は C8 に動き、式は書き換わる
  assert_eq(s1.get(at("C8")).bind(c => c.formula).map(f => f.text), Some("#A1"))
  let s2 = book.sheet("Sheet2").unwrap()
  assert_eq(
    s2.get(at("A1")).bind(c => c.formula).map(f => f.text),
    Some("#Sheet1!C7"),
  )
  assert_eq(book.defined_names()[0].formula, "#Sheet1!$A$1")
  assert_true(report.rewritten.contains(("Sheet1", at("C8"))))
  assert_true(report.rewritten.contains(("Sheet2", at("A1"))))
  assert_eq(report.moved, [("Sheet1", at("C8"))])
  assert_eq(report.shifted, [
    ("Sheet1", @core.Range::parse("A6:XFD1048576").unwrap()),
  ])
  assert_eq(book.line_edits(), [("Sheet1", ins(5, 1))])
}

///|
test "ブックの行の編集を断るときは、何も変えず記録もしない" {
  // (シート, 編集, 断る理由の印)
  let cases : Array[(String, @core.LineEdit, String)] = [
    ("Nope", ins(0, 1), "NoSheet"),
    ("Sheet1", ins(3, 1), "SplitsArray"),
    // 配列数式の式のある先頭の行だけを消す
    ("Sheet1", del(2, 1), "SplitsArray"),
    ("Sheet1", ins(0, 0), "OutOfBounds"),
    ("Sheet1", ins(0, 1), "UnreadableFormula"),
  ]
  for c in cases {
    let book = edit_book()
    if c.2 == "UnreadableFormula" {
      book
      .sheet("Sheet2")
      .unwrap()
      .set(at("B1"), {
        value: Empty,
        formula: Some(@core.Formula::normal("BAD")),
        style: 0,
      })
      .unwrap()
    }
    let r = book.apply_line_edit(c.0, c.1, mark)
    let kind = match r {
      Err(NoSheet(_)) => "NoSheet"
      Err(SplitsArray(_)) => "SplitsArray"
      Err(OutOfBounds(_)) => "OutOfBounds"
      Err(UnreadableFormula(_)) => "UnreadableFormula"
      _ => "other"
    }
    assert_eq(kind, c.2)
    assert_eq(
      book
      .sheet("Sheet1")
      .unwrap()
      .get(at("C7"))
      .bind(c => c.formula)
      .map(f => f.text),
      Some("A1"),
    )
    assert_eq(book.defined_names()[0].formula, "Sheet1!$A$1")
    assert_eq(book.line_edits(), [])
  }
}

///|
test "rewrite_defined_names はシートに限った名前に、そのシートの名前を渡す" {
  let names : Array[@core.DefinedName] = [
    { name: "a", local_sheet: None, formula: "X", hidden: false, },
    { name: "b", local_sheet: Some(1), formula: "Y", hidden: true, },
  ]
  let seen = []
  let out = @core.rewrite_defined_names(names, ["S1", "S2"], (t, home, _, _) => {
    seen.push((t, home))
    Some(t + "!")
  }).unwrap()
  assert_eq(seen, [("X", ""), ("Y", "S2")])
  assert_eq(out.map(d => d.formula), ["X!", "Y!"])
  assert_eq(out[1].hidden, true)
  assert_true(
    @core.rewrite_defined_names(names, ["S1", "S2"], (_, _, _, _) => None)
    is Err(UnreadableFormula(_)),
  )
}

///|
test "range_before は編集の後の範囲を前の番地に戻し、足した行の中だけの範囲は直前の行に寄せる" {
  let r = (a1 : String) => @core.Range::parse(a1).unwrap()
  // (編集, 後の範囲, 前の範囲, 寄せたか)。ins と del は 0 から数えた行
  let cases : Array[(@core.LineEdit, String, String, Bool)] = [
    (ins(4, 2), "B2:C3", "B2:C3", false),
    (ins(4, 2), "B7:C8", "B5:C6", false),
    (ins(4, 2), "B3:C9", "B3:C7", false),
    // 足した行 5:6 にかかる範囲は、足した行を除く
    (ins(4, 2), "B5:C8", "B5:C6", false),
    (ins(4, 2), "B3:C6", "B3:C4", false),
    // 足した行の中だけ
    (ins(4, 2), "B5:C6", "B4:C4", true),
    (ins(0, 1), "A1", "A1", true),
    (del(4, 2), "B2:C3", "B2:C3", false),
    (del(4, 2), "B5:C6", "B7:C8", false),
    (del(4, 2), "B3:C6", "B3:C8", false),
  ]
  for i, c in cases {
    let (back, snapped) = c.0.range_before(r(c.1))
    assert_eq((back.to_a1(), snapped), (c.2, c.3), msg="case \{i}")
  }
  // 当てた順の逆に戻す。1 行目の前に 2 行足してから 3 行目を消した後の A5 は、元の A4
  let edits : Array[@core.LineEdit] = [ins(0, 2), del(2, 1)]
  assert_eq(@core.range_before(edits[:], r("A5")), (r("A4"), false))
  assert_eq(@core.range_before(edits[:], r("A1")), (r("A1"), true))
}

///|
test "range_before は挿入の range の逆になる" {
  for at in 0..<8 {
    for count in 1..<=3 {
      for s in 0..<8 {
        for e in s..<10 {
          let before : @core.Range = {
            start: { row: s, col: 1, },
            end: { row: e, col: 2, },
          }
          let edit : @core.LineEdit = Insert(axis=Rows, at~, count~)
          guard edit.range(before) is Some(after) else { continue }
          assert_eq(
            edit.range_before(after),
            (before, false),
            msg="\{at} \{count} \{s}:\{e}",
          )
        }
      }
    }
  }
}
