///|
/// 番地と値の組から 1 枚のシートを組む。style は 0。
fn region_sheet(cells : Array[(String, @core.Value)]) -> @core.Sheet {
  let s = @core.Sheet::new("S")
  for c in cells {
    s.set(cref(c.0), { value: c.1, formula: None, style: 0, }).unwrap()
  }
  s
}

///|
test "current_region: 空の行と列で囲まれた範囲を、斜めのつながりも含めて広げる" {
  // A1:C3 の表、E5 に離れた値、D4 で斜めにつながる値は別の場合で置く
  let table : Array[(String, @core.Value)] = [
    ("A1", Text("名前")),
    ("B1", Text("数")),
    ("A2", Text("a")),
    ("B2", Number(1.0)),
    ("A3", Text("b")),
    ("C3", Number(2.0)),
    ("E5", Number(9.0)),
  ]
  // (名前, 足すセル, 始点, 期待)
  let cases : Array[(String, Array[(String, @core.Value)], String, String)] = [
    ("表の中から", [], "B2", "A1:C3"),
    ("表の空のセルから", [], "C1", "A1:C3"),
    ("離れた値は入れない", [], "E5", "E5"),
    ("周りに値の無い空のセル", [], "H10", "H10"),
    ("斜めでつながる", [("D4", Number(3.0))], "A1", "A1:E5"),
    ("表のすぐ外の空のセルから", [], "D2", "A1:D3"),
  ]
  for c in cases {
    let s = region_sheet([..table, ..c.1])
    assert_eq(@view.current_region(s, cref(c.2)).to_a1(), c.3, msg=c.0)
  }
}

///|
test "current_region: 式の結果が空でも、値のあるセルと数える" {
  let s = region_sheet([("A1", Number(1.0))])
  s
  .set(cref("A2"), {
    value: Text(""),
    formula: Some(@core.Formula::normal("\"\"")),
    style: 0,
  })
  .unwrap()
  s.set(cref("A3"), { value: Number(3.0), formula: None, style: 0, }).unwrap()
  assert_eq(@view.current_region(s, cref("A1")).to_a1(), "A1:A3")
}

///|
test "guess_header: 1 行目が文字だけで、2 行目に文字でない値か書式の違いがあれば見出し" {
  // (名前, セル (番地, 値, 書式), 期待)
  let cases : Array[(String, Array[(String, @core.Value, Int32)], Bool)] = [
    (
      "2 行目に数",
      [
        ("A1", Text("名前"), 0),
        ("B1", Text("数"), 0),
        ("A2", Text("a"), 0),
        ("B2", Number(1.0), 0),
      ],
      true,
    ),
    (
      "全部文字で書式も同じ",
      [
        ("A1", Text("x"), 0),
        ("B1", Text("y"), 0),
        ("A2", Text("a"), 0),
        ("B2", Text("b"), 0),
      ],
      false,
    ),
    (
      "全部文字で 1 行目だけ書式が違う",
      [
        ("A1", Text("x"), 1),
        ("B1", Text("y"), 1),
        ("A2", Text("a"), 0),
        ("B2", Text("b"), 0),
      ],
      true,
    ),
    (
      "1 行目に数がある",
      [
        ("A1", Text("名前"), 0),
        ("B1", Number(2026.0), 0),
        ("A2", Text("a"), 0),
        ("B2", Number(1.0), 0),
      ],
      false,
    ),
    (
      "1 行目に空のセルがある",
      [("A1", Text("名前"), 0), ("A2", Text("a"), 0), ("B2", Number(1.0), 0)],
      false,
    ),
    ("1 行だけ", [("A1", Text("名前"), 0), ("B1", Text("数"), 0)], false),
  ]
  for c in cases {
    let s = @core.Sheet::new("S")
    for x in c.1 {
      s.set(cref(x.0), { value: x.1, formula: None, style: x.2, }).unwrap()
    }
    let r = @view.current_region(s, cref("A1"))
    assert_eq(@view.guess_header(s, r), c.2, msg=c.0)
  }
}
