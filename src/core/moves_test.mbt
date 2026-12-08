///|
/// 式を書き換えない rewrite の組。
let keep_moves : @core.MoveRewrite = {
  stay: keep_formulas,
  moving: keep_formulas,
}

///|
fn mv(from : String, to_sheet : String, to : String) -> @core.RangeMove {
  let (fs, r) = match from.split("!").map(p => p.to_owned()).collect() {
    [s, r] => (s, r)
    _ => abort("from は シート!範囲")
  }
  { from_sheet: fs, from: rng(r), to_sheet, to: at(to), }
}

///|
fn two_sheets() -> @core.Workbook {
  let book = @core.Workbook::new()
  book.add_sheet(@core.SheetDraft::new("Src")).unwrap() |> ignore
  book.add_sheet(@core.SheetDraft::new("Dst")).unwrap() |> ignore
  book
}

///|
/// シートの値を「番地=値」の並びにする（数の値だけを使うテスト用）。
fn numbers(s : @core.Sheet) -> Array[String] {
  s
  .cells()
  .map(p => {
    let v = match p.1.value {
      Number(x) => x.to_int().to_string()
      Empty => "_"
      _ => "?"
    }
    "\{p.0.to_a1()}=\{v}/\{p.1.style}"
  })
  .collect()
}

///|
test "RangeMove: 先の範囲、動いた先、上書き、範囲の外" {
  let m = mv("Src!A1:B2", "Src", "B2")
  assert_eq(m.dest(), rng("B2:C3"))
  assert_eq(m.moved("Src", at("A1")), Some(at("B2")))
  assert_eq(m.moved("src", at("B2")), Some(at("C3")))
  assert_eq(m.moved("Src", at("C1")), None)
  assert_eq(m.moved("Dst", at("A1")), None)
  // 先と元が重なる B2 は動くので上書きでない
  assert_eq(m.overwritten("Src", at("B2")), false)
  assert_eq(m.overwritten("Src", at("C3")), true)
  assert_eq(m.overwritten("Dst", at("C3")), false)
  let o = mv("Src!A1", "Dst", "A1")
  assert_eq(o.overwritten("Dst", at("A1")), true)
  let last = @core.MAX_ROWS - 1
  let edge : @core.RangeMove = { ..o, to: { row: last, col: 0, }, }
  assert_true(edge.check() is Ok(_))
  let out : @core.RangeMove = {
    ..mv("Src!A1:A2", "Dst", "A1"),
    to: { row: last, col: 0, },
  }
  assert_true(out.check() is Err(OutOfBounds(_)))
}

///|
test "Range::subtract は残りを重ならない長方形で返し、セルの数が合う" {
  // (範囲, 除く範囲, 残り)
  let cases : Array[(String, String, Array[String])] = [
    ("A1:C3", "E5", ["A1:C3"]),
    ("A1:C3", "A1:C3", []),
    ("A1:C3", "A1:C1", ["A2:C3"]),
    ("A1:C3", "B2", ["A1:C1", "A3:C3", "A2", "C2"]),
    ("A1:C3", "C3:D4", ["A1:C2", "A3:B3"]),
  ]
  for c in cases {
    assert_eq(
      rng(c.0).subtract(rng(c.1)).map(r => r.to_a1()),
      c.2,
      msg="\{c.0} - \{c.1}",
    )
  }
  // 乱数: 残りの片は除く範囲とも互いとも重ならず、セルの数の和が合う
  let size = (r : @core.Range) => {
    (r.end.row - r.start.row + 1) * (r.end.col - r.start.col + 1)
  }
  let mut state = 7
  let next = (n : Int32) => {
    state = (state * 1103515245 + 12345) & 0x7fffffff
    state % n
  }
  for _ in 0..<500 {
    let pick = () => {
      let r0 = next(8)
      let c0 = next(8)
      @core.Range::{
        start: { row: r0, col: c0, },
        end: { row: r0 + next(5), col: c0 + next(5), },
      }
    }
    let a = pick()
    let b = pick()
    let rest = a.subtract(b)
    let cut = a.intersect(b).map(size).unwrap_or(0)
    assert_eq(rest.fold(init=0, (n, r) => n + size(r)) + cut, size(a))
    for i, r in rest {
      assert_false(r.overlaps(b))
      for j in (i + 1)..<rest.length() {
        assert_false(r.overlaps(rest[j]))
      }
    }
  }
}

///|
test "apply_move はセルを書式ごと先へ動かし、元を空にし、先のセルを上書きする" {
  // (移動, 移動の後の Src, 移動の後の Dst)
  let cases : Array[(@core.RangeMove, Array[String], Array[String])] = [
    (mv("Src!A1:B1", "Src", "A3"), ["A3=1/0", "B3=2/0", "C3=9/0", "A4=3/5"], []),
    (mv("Src!A1:B1", "Dst", "B1"), ["C3=9/0", "A4=3/5"], ["B1=1/0", "C1=2/0"]),
    // 重なる右下へ: A1 → B1、B1 → C1
    (mv("Src!A1:B1", "Src", "B1"), ["B1=1/0", "C1=2/0", "C3=9/0", "A4=3/5"], []),
    // 重なる左上へ: 書式だけのセル（A4）も動く
    (mv("Src!A3:C4", "Src", "A2"), ["A1=1/0", "B1=2/0", "C2=9/0", "A3=3/5"], []),
    // 動かない
    (mv("Src!A1:B1", "Src", "A1"), ["A1=1/0", "B1=2/0", "C3=9/0", "A4=3/5"], []),
  ]
  for c in cases {
    let book = two_sheets()
    let s = book.sheet("Src").unwrap()
    book.setup_writer().set(s, at("A1"), @core.Cell::new(Number(1.0))).unwrap()
    book.setup_writer().set(s, at("B1"), @core.Cell::new(Number(2.0))).unwrap()
    book.setup_writer().set(s, at("C3"), @core.Cell::new(Number(9.0))).unwrap()
    book
    .setup_writer()
    .set(s, at("A4"), @core.Cell::new(Number(3.0), style=5))
    .unwrap()
    book.setup_writer().apply_move(c.0, keep_moves).unwrap() |> ignore
    let label = "\{c.0.from.to_a1()} → \{c.0.to_sheet}!\{c.0.to.to_a1()}"
    assert_eq(numbers(s), c.1, msg=label)
    assert_eq(numbers(book.sheet("Dst").unwrap()), c.2, msg=label)
  }
}

///|
test "apply_move は動く式に moving、動かない式と名前に stay を渡し、綴りの変わった式を前の番地と返す" {
  let calls : Array[String] = []
  let mark = (tag : String) => {
    fn(text : String, home : String, drow : Int32, dcol : Int32) -> String? {
      calls.push("\{tag} \{text} \{home} \{drow} \{dcol}")
      Some(text + "+0")
    }
  }
  let book = two_sheets()
  let s = book.sheet("Src").unwrap()
  let f = (t : String) => {
    @core.Cell::new(Empty, formula=@core.Formula::normal(t))
  }
  book.setup_writer().set(s, at("A1"), f("X")).unwrap()
  book.setup_writer().set(s, at("C1"), f("Y")).unwrap()
  book.setup_writer().set(book.sheet("Dst").unwrap(), at("A1"), f("Z")).unwrap()
  book
  .add_defined_name({
    name: "n",
    local_sheet: Some(1),
    formula: "N",
    hidden: false,
  })
  .unwrap()
  let report = book
    .setup_writer()
    .apply_move(mv("Src!A1", "Dst", "B2"), {
      stay: mark("stay"),
      moving: mark("moving"),
    })
    .unwrap()
  calls.sort_by((a, b) => a.lexical_compare(b))
  assert_eq(calls, [
    "moving X Src 0 0", "stay N Dst 0 0", "stay Y Src 0 0", "stay Z Dst 0 0",
  ])
  let rewritten = report.rewritten.map(r => {
    "\{r.sheet}!\{r.at.to_a1()} ← \{r.before_sheet}!\{r.before_at.to_a1()} \{r.before}"
  })
  rewritten.sort_by((a, b) => a.lexical_compare(b))
  assert_eq(rewritten, [
    "Dst!A1 ← Dst!A1 Z", "Dst!B2 ← Src!A1 X", "Src!C1 ← Src!C1 Y",
  ])
  assert_eq(book.defined_names()[0].formula, "N+0")
  assert_eq(
    book.sheet("Dst").unwrap().get(at("B2")).unwrap().formula.unwrap().text,
    "X+0",
  )
  assert_eq(report.changed, [("Src", rng("A1")), ("Dst", rng("B2"))])
}

///|
test "apply_move は結合を動かし、先の結合を消し、一部だけ重なる結合は断る" {
  // (移動, 移動の後の結合。断るなら None)
  let cases : Array[(@core.RangeMove, Array[String]?)] = [
    (mv("Src!A1:C3", "Src", "E1"), Some(["E5:F6", "E1:F2"])),
    (mv("Src!C1:D1", "Src", "H1"), Some(["A1:B2", "E5:F6"])),
    (mv("Src!C1:D1", "Src", "E5"), None),
    (mv("Src!A1:A2", "Src", "H1"), None),
    (mv("Src!H1:H2", "Src", "F6"), None),
  ]
  for c in cases {
    let s = @core.SheetDraft::new("Src")
    s.sheet().add_merge(rng("A1:B2")).unwrap()
    s.sheet().add_merge(rng("E5:F6")).unwrap()
    let book = @core.Workbook::new()
    book.add_sheet(s).unwrap() |> ignore
    let r = book.setup_writer().apply_move(c.0, keep_moves)
    let label = "\{c.0.from.to_a1()} → \{c.0.to.to_a1()}"
    match c.1 {
      Some(want) => {
        assert_true(r is Ok(_), msg=label)
        assert_eq(s.sheet().merges().map(m => m.to_a1()), want, msg=label)
      }
      None => {
        assert_true(r is Err(SplitsMerge(_, _)), msg=label)
        assert_eq(
          s.sheet().merges().map(m => m.to_a1()),
          ["A1:B2", "E5:F6"],
          msg=label,
        )
      }
    }
  }
  // 先の結合を全部上書きすると消える
  let s = @core.SheetDraft::new("Src")
  s.sheet().add_merge(rng("E5:F6")).unwrap()
  let book = @core.Workbook::new()
  book.add_sheet(s).unwrap() |> ignore
  book
  .setup_writer()
  .apply_move(mv("Src!A1:C3", "Src", "E4"), keep_moves)
  .unwrap()
  |> ignore
  assert_eq(s.sheet().merges(), [])
}

///|
test "apply_move は条件付き書式と入力規則の、元と重なる部分を動いた規則にし、先と重なる部分を除く" {
  // (規則の範囲, 移動, 移動の後の Src の規則の範囲, Dst の規則の範囲)
  let cases : Array[(String, @core.RangeMove, Array[String], Array[String])] = [
    ("A1:A2", mv("Src!A1:A2", "Src", "C1"), ["C1:C2"], []),
    ("A1:A4", mv("Src!A1:A2", "Src", "C1"), ["A3:A4", "C1:C2"], []),
    ("A1:A4", mv("Src!A1:A2", "Dst", "C1"), ["A3:A4"], ["C1:C2"]),
    // 先と重なる部分を除く（A3 は上書き）
    ("A3:A4", mv("Src!C1:C2", "Src", "A2"), ["A4"], []),
    ("A3", mv("Src!C1", "Src", "A3"), [], []),
  ]
  for c in cases {
    let book = two_sheets()
    let s = book.sheet("Src").unwrap()
    let ranges = c.0.split(" ").map(p => rng(p.to_owned())).collect()
    s
    .add_conditional_format({
      ranges,
      rules: [
        {
          kind: Expression("TRUE"),
          priority: 1,
          stop_if_true: false,
          dxf: None,
        },
      ],
    })
    .unwrap()
    s
    .add_validation({
      ranges,
      kind: Custom("TRUE"),
      allow_blank: true,
      show_dropdown: false,
      error_style: Stop,
      show_prompt: false,
      show_error: false,
      prompt: None,
      error: None,
    })
    .unwrap()
    book.setup_writer().apply_move(c.1, keep_moves).unwrap() |> ignore
    let cf = (name : String) => {
      book
      .sheet(name)
      .unwrap()
      .conditional_formats()
      .iter()
      .flat_map(f => f.ranges.iter())
      .map(r => r.to_a1())
      .collect()
    }
    let dv = (name : String) => {
      book
      .sheet(name)
      .unwrap()
      .validations()
      .iter()
      .flat_map(f => f.ranges.iter())
      .map(r => r.to_a1())
      .collect()
    }
    let label = "\{c.0} \{c.1.from.to_a1()} → \{c.1.to_sheet}!\{c.1.to.to_a1()}"
    assert_eq(cf("Src"), c.2, msg=label)
    assert_eq(dv("Src"), c.2, msg=label)
    assert_eq(cf("Dst"), c.3, msg=label)
    assert_eq(dv("Dst"), c.3, msg=label)
  }
}

///|
test "動いた条件付き書式は別の規則になり、動いた片の左上から見た式に直してから moving で書き換える" {
  let calls : Array[String] = []
  let mark = (tag : String) => {
    fn(text : String, _home : String, drow : Int32, dcol : Int32) -> String? {
      calls.push("\{tag} \{drow} \{dcol}")
      Some(text)
    }
  }
  let s = @core.SheetDraft::new("Src")
  s
  .sheet()
  .add_conditional_format({
    ranges: [rng("A1:A4")],
    rules: [
      { kind: Expression("B1"), priority: 1, stop_if_true: false, dxf: None, },
    ],
  })
  .unwrap()
  let book = @core.Workbook::new()
  book.add_sheet(s).unwrap() |> ignore
  // A3:A4 を C1 へ: 残る A1:A2 は左上が変わらず、動いた片の左上 C1 は動く前の A3（2 行下）
  book
  .setup_writer()
  .apply_move(mv("Src!A3:A4", "Src", "C1"), {
    stay: mark("stay"),
    moving: mark("moving"),
  })
  .unwrap()
  |> ignore
  assert_eq(calls, ["stay 0 0", "moving 2 0"])
  let cfs = s.sheet().conditional_formats()
  assert_eq(cfs.map(c => c.ranges.map(r => r.to_a1())), [["A1:A2"], ["C1:C2"]])
  assert_eq(cfs.map(c => c.rules[0].priority), [1, 2])
}

///|
test "apply_move を断るときは、何も変えない" {
  let book = two_sheets()
  let s = book.sheet("Src").unwrap()
  book
  .setup_writer()
  .set(
    s,
    at("A1"),
    @core.Cell::new(Number(1.0), formula={
      text: "{1,2}",
      kind: Array(rng("A1:B1")),
    }),
  )
  .unwrap()
  book.setup_writer().set(s, at("B1"), @core.Cell::new(Number(2.0))).unwrap()
  book
  .setup_writer()
  .set(
    s,
    at("D1"),
    @core.Cell::new(Number(1.0), formula={
      text: "SEQUENCE(2)",
      kind: Spill(rng("D1:D2")),
    }),
  )
  .unwrap()
  book.setup_writer().set(s, at("D2"), @core.Cell::new(Number(2.0))).unwrap()
  book
  .setup_writer()
  .set(
    s,
    at("F1"),
    @core.Cell::new(Empty, formula=@core.Formula::normal("BAD")),
  )
  .unwrap()
  let bad = (text : String, _h : String, _r : Int32, _c : Int32) => {
    if text == "BAD" {
      None
    } else {
      Some(text)
    }
  }
  let before = numbers(s)
  // (移動, rewrite, 断る理由の印)
  let cases : Array[(@core.RangeMove, @core.MoveRewrite, String)] = [
    (mv("Nope!A1", "Src", "A1"), keep_moves, "NoSheet"),
    (mv("Src!A1", "Nope", "A1"), keep_moves, "NoSheet"),
    (mv("Src!B1", "Src", "H1"), keep_moves, "SplitsArray"),
    (mv("Src!H1", "Src", "B1"), keep_moves, "SplitsArray"),
    (mv("Src!D2", "Src", "H1"), keep_moves, "SplitsArray"),
    (
      mv("Src!H1", "Src", "H5"),
      { stay: bad, moving: bad, },
      "UnreadableFormula",
    ),
  ]
  for c in cases {
    let kind = match book.setup_writer().apply_move(c.0, c.1) {
      Err(NoSheet(_)) => "NoSheet"
      Err(SplitsArray(_)) => "SplitsArray"
      Err(UnreadableFormula(_)) => "UnreadableFormula"
      _ => "other"
    }
    assert_eq(
      kind,
      c.2,
      msg="\{c.0.from_sheet}!\{c.0.from.to_a1()} → \{c.0.to_sheet}!\{c.0.to.to_a1()}",
    )
    assert_eq(numbers(s), before)
  }
  // 配列数式を全部動かすのは通る
  book
  .setup_writer()
  .apply_move(mv("Src!A1:B1", "Src", "A5"), keep_moves)
  .unwrap()
  |> ignore
  assert_eq(
    s.get(at("A5")).unwrap().formula.map(f => f.kind),
    Some(Array(rng("A5:B5"))),
  )
}

///|
test "動いた条件付き書式の規則には、元の priority の順に新しい priority を付ける" {
  let s = @core.SheetDraft::new("Src")
  // 並びの先が priority 2、後が priority 1
  for p in [2, 1] {
    s
    .sheet()
    .add_conditional_format({
      ranges: [rng("A1:A2")],
      rules: [
        {
          kind: Expression("TRUE"),
          priority: p,
          stop_if_true: false,
          dxf: Some(p),
        },
      ],
    })
    .unwrap()
  }
  let book = @core.Workbook::new()
  book.add_sheet(s).unwrap() |> ignore
  book
  .setup_writer()
  .apply_move(mv("Src!A1:A2", "Src", "C1"), keep_moves)
  .unwrap()
  |> ignore
  // (dxf, priority)。priority 1 の規則が先に勝つ順のまま
  let got = []
  for cf in s.sheet().conditional_formats() {
    for r in cf.rules {
      got.push((r.dxf.unwrap(), r.priority))
    }
  }
  got.sort_by((a, b) => a.1.compare(b.1))
  assert_eq(got.map(g => g.0), [1, 2])
}

///|
test "移動で読めない規則の式が 2 つあれば、残る規則の式を先に断る" {
  // 規則の式は、全部のシートの残る規則を書き換えてから、動く規則を書き換える。動くだけの条件付き書式の BAD1 より、
  // 残る入力規則の BAD2 で断る
  let book = two_sheets()
  let s = book.sheet("Src").unwrap()
  s
  .add_conditional_format({
    ranges: [rng("A1")],
    rules: [
      { kind: Expression("BAD1"), priority: 1, stop_if_true: false, dxf: None, },
    ],
  })
  .unwrap()
  s
  .add_validation({
    ranges: [rng("C5")],
    kind: Custom("BAD2"),
    allow_blank: true,
    show_dropdown: false,
    error_style: Stop,
    show_prompt: false,
    show_error: false,
    prompt: None,
    error: None,
  })
  .unwrap()
  let bad = (text : String, _h : String, _r : Int32, _c : Int32) => {
    if text.has_prefix("BAD") {
      None
    } else {
      Some(text)
    }
  }
  let got = match
    book
    .setup_writer()
    .apply_move(mv("Src!A1", "Src", "E1"), { stay: bad, moving: bad, }) {
    Err(UnreadableFormula(place, formula)) => "\{place} \{formula}"
    _ => "other"
  }
  assert_eq(got, "Src の入力規則 BAD2")
}

///|
test "範囲の移動で、こぼれる式の範囲は先のセル 1 つになり、配列数式の範囲は一緒にずれる" {
  let wb = @core.Workbook::new()
  wb.add_sheet(@core.SheetDraft::new("A")).unwrap() |> ignore
  let a = wb.sheet("A").unwrap()
  wb
  .setup_writer()
  .set(
    a,
    at("A1"),
    @core.Cell::new(Number(1.0), formula={
      text: "SEQUENCE(2)",
      kind: Spill(rng("A1:A2")),
    }),
  )
  .unwrap()
  wb.setup_writer().set(a, at("A2"), @core.Cell::new(Number(2.0))).unwrap()
  wb
  .setup_writer()
  .set(
    a,
    at("B1"),
    @core.Cell::new(Number(1.0), formula={
      text: "{1;2}",
      kind: Array(rng("B1:B2")),
    }),
  )
  .unwrap()
  wb.setup_writer().set(a, at("B2"), @core.Cell::new(Number(2.0))).unwrap()
  wb
  .setup_writer()
  .apply(
    Move({ from_sheet: "A", from: rng("A1:B2"), to_sheet: "A", to: at("D5"), }),
    { stay: keep_formulas, moving: keep_formulas, shift: None, },
  )
  .unwrap()
  |> ignore
  assert_eq(
    a.get(at("D5")).unwrap().formula.map(f => f.kind),
    Some(Spill(rng("D5"))),
  )
  assert_eq(
    a.get(at("E5")).unwrap().formula.map(f => f.kind),
    Some(Array(rng("E5:E6"))),
  )
}
