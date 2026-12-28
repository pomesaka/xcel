///|
fn find_q(
  text : String,
  look_in~ : @view.FindIn = Values,
  match_case~ : Bool = false,
  whole_cell~ : Bool = false,
) -> @view.FindQuery {
  { text, look_in, match_case, whole_cell, }
}

///|
test "parse_find_query: 口の引数を読み、誤りを断る" {
  // (名前, 引数, 結果。None は断る)
  let cases : Array[(String, Array[(String, String)], @view.FindQuery?)] = [
    ("引数が無い", [], None),
    ("q が空", [("q", "")], None),
    ("空白だけは探す", [("q", " ")], Some(find_q(" "))),
    ("既定", [("q", "a")], Some(find_q("a"))),
    ("in=values", [("q", "a"), ("in", "values")], Some(find_q("a"))),
    (
      "in=formulas",
      [("q", "a"), ("in", "formulas")],
      Some(find_q("a", look_in=Formulas)),
    ),
    ("in の大文字", [("q", "a"), ("in", "Formulas")], None),
    ("in が空", [("q", "a"), ("in", "")], None),
    ("case=1", [("q", "a"), ("case", "1")], Some(find_q("a", match_case=true))),
    ("case=0", [("q", "a"), ("case", "0")], Some(find_q("a"))),
    ("case=true", [("q", "a"), ("case", "true")], None),
    (
      "whole=1",
      [("q", "a"), ("whole", "1")],
      Some(find_q("a", whole_cell=true)),
    ),
    ("whole=2", [("q", "a"), ("whole", "2")], None),
  ]
  for c in cases {
    let m = Map::from_array(c.1)
    let got = @view.parse_find_query(k => m.get(k))
    match c.2 {
      Some(want) => assert_eq(got, Ok(want), msg=c.0)
      None => assert_true(got is Err(_), msg=c.0)
    }
  }
}

///|
test "FindQuery::to_params: parse_find_query で読み戻すと同じ条件になる" {
  for text in ["a&b=c+%", "検索"] {
    for look_in in [@view.FindIn::Values, Formulas] {
      for match_case in [false, true] {
        for whole_cell in [false, true] {
          let q = find_q(text, look_in~, match_case~, whole_cell~)
          let m = Map::from_array(q.to_params())
          assert_eq(@view.parse_find_query(k => m.get(k)), Ok(q))
        }
      }
    }
  }
}

///|
test "FindQuery::matches: 大文字小文字は ASCII だけを同じに見て、ワイルドカードを使わない" {
  // (探す文字, case, whole, セルの文字, 合うか)
  let cases : Array[(String, Bool, Bool, String, Bool)] = [
    ("abc", false, false, "xABCx", true),
    ("abc", true, false, "xABCx", false),
    ("ABC", true, false, "xABCx", true),
    ("ä", false, false, "Ä", false),
    ("ａ", false, false, "Ａ", false),
    ("abc", false, true, "ABC", true),
    ("abc", false, true, "abcd", false),
    ("abc", false, true, "xabc", false),
    ("a*", false, false, "abc", false),
    ("a*", false, false, "xa*b", true),
    ("?", false, false, "a", false),
    ("abcd", false, false, "abc", false),
    ("a", false, false, "", false),
    ("𠮷", false, false, "x𠮷y", true),
  ]
  for c in cases {
    let q = find_q(c.0, match_case=c.1, whole_cell=c.2)
    assert_eq(q.matches(c.3), c.4, msg="\{c.0} in \{c.3}")
  }
}

///|
test "FindQuery::replace: 合う所を左から全部置き換え、先頭の ' を残す" {
  // (探す文字, case, whole, 数式バーの文字, 置き換える文字, 結果)
  let cases : Array[(String, Bool, Bool, String, String, String?)] = [
    ("a", false, false, "banana", "X", Some("bXnXnX")),
    ("an", false, false, "bAnana", "_", Some("b__a")),
    ("an", true, false, "bAnana", "_", Some("bAn_a")),
    ("aa", false, false, "aaa", "b", Some("ba")),
    ("a", false, false, "aa", "aa", Some("aaaa")),
    ("a", false, false, "abc", "", Some("bc")),
    ("1", false, false, "'123", "9", Some("'923")),
    ("'", false, false, "'abc", "", None),
    ("'", false, false, "a'b", "", Some("ab")),
    ("a1", false, false, "=SUM(A1:A2)", "C1", Some("=SUM(C1:A2)")),
    ("abc", false, true, "'ABC", "x", Some("'x")),
    ("abc", false, true, "'abcd", "x", None),
    ("z", false, false, "abc", "x", None),
  ]
  for c in cases {
    let q = find_q(c.0, match_case=c.1, whole_cell=c.2)
    assert_eq(q.replace(c.3, c.4), c.5, msg="\{c.0} in \{c.3}")
  }
}

///|
test "FindQuery::replace_text: 先頭の ' も文字として、合う所を左から全部置き換え、数を返す" {
  // (探す文字, case, 文字, 置き換える文字, 結果)
  let cases : Array[(String, Bool, String, String, (String, Int32)?)] = [
    ("a", true, "banana", "X", Some(("bXnXnX", 3))),
    ("aa", true, "aaa", "b", Some(("ba", 1))),
    ("a", true, "a", "aa", Some(("aa", 1))),
    ("a", true, "aa", "aa", Some(("aaaa", 2))),
    ("an", true, "bAnana", "_", Some(("bAn_a", 1))),
    ("a*", true, "xa*b", "", Some(("xb", 1))),
    ("?", true, "a", "x", None),
    ("𠮷", true, "x𠮷y", "z", Some(("xzy", 1))),
    ("'", true, "'abc", "", Some(("abc", 1))),
    ("ABC", true, "abc", "x", None),
    ("Ａ", true, "A", "x", None),
    ("z", true, "abc", "x", None),
    // 大文字と小文字を区別しなければ、どちらにも合い、合わなかった所の大小は元のまま
    ("an", false, "BAnanA", "_", Some(("B__A", 2))),
    ("ABC", false, "xabcY", "", Some(("xY", 1))),
    // 区別しなくても、全角と半角は別の文字
    ("Ａ", false, "a", "x", None),
  ]
  for c in cases {
    let q = find_q(c.0, match_case=c.1)
    assert_eq(q.replace_text(c.2, c.3), c.4, msg="\{c.0} in \{c.2}")
  }
}

///|
/// A1=1234.5（#,##0.00）、B1==A1*2（2469）、A3=文字 00123、E1==SEQUENCE(3)、E2:E3 はこぼれた 2 と 3。
fn find_book() -> (@core.Workbook, @core.Sheet) {
  let wb = @core.Workbook::new()
  wb.styles.cell_formats.push(
    @core.CellFormat::new(num_fmt_id=4, font_id=0, fill_id=0),
  )
  let s = @core.SheetDraft::new("S")
  let put = (a1 : String, cell : @core.Cell) => s.set(cref(a1), cell).unwrap()
  put("A1", @core.Cell::new(Number(1234.5), style=1))
  put(
    "B1",
    @core.Cell::new(Number(2469.0), formula=@core.Formula::normal("A1*2")),
  )
  put("A3", @core.Cell::new(Text("00123")))
  put(
    "E1",
    @core.Cell::new(Number(1.0), formula=@core.Formula::normal("SEQUENCE(3)")),
  )
  put("E2", @core.Cell::new(Number(2.0)))
  put("E3", @core.Cell::new(Number(3.0)))
  let _ = wb.add_sheet(s)
  (wb, s.sheet())
}

///|
test "find_cells: Values は表示の文字、Formulas は数式バーの文字で探す" {
  let (wb, s) = find_book()
  let spilled = (at : @core.CellRef) => at == cref("E2") || at == cref("E3")
  // (探す文字, 対象, whole, 合うセル)
  let cases : Array[(String, @view.FindIn, Bool, Array[String])] = [
    ("1,234", Values, false, ["A1"]),
    ("1,234", Formulas, false, []),
    ("1234.5", Formulas, false, ["A1"]),
    ("A1", Formulas, false, ["B1"]),
    ("A1", Values, false, []),
    ("00123", Formulas, true, ["A3"]),
    ("'", Formulas, false, []),
    ("3", Formulas, false, ["A1", "E1", "A3"]),
    ("3", Formulas, true, []),
    ("3", Values, true, ["E3"]),
  ]
  for c in cases {
    let (hits, more) = @view.find_cells(
      wb,
      s,
      find_q(c.0, look_in=c.1, whole_cell=c.2),
      spilled,
      100,
    )
    let name = "\{c.0} \{c.1 == Formulas} \{c.2}"
    assert_eq(hits.map(h => h.at.to_a1()), c.3, msg=name)
    assert_false(more, msg=name)
  }
  let hit = (q : @view.FindQuery) => @view.find_cells(wb, s, q, spilled, 100).0
  assert_eq(hit(find_q("2469", whole_cell=true)), [
    { at: cref("B1"), text: "2469", input: "=A1*2", },
  ])
  assert_eq(hit(find_q("3", whole_cell=true)), [
    { at: cref("E3"), text: "3", input: "", },
  ])
}

///|
test "find_cells: 行の順、行の中は列の順に limit 個まで返し、超えて合えば true" {
  let wb = @core.Workbook::new()
  let s = @core.SheetDraft::new("S")
  for a1 in ["B10", "A3", "AA1", "B2", "C1"] {
    s.set(cref(a1), @core.Cell::new(Text("x"))).unwrap()
  }
  s.set(cref("A1"), @core.Cell::new(Text("y"))).unwrap()
  let _ = wb.add_sheet(s)
  let all = ["C1", "AA1", "B2", "A3", "B10"]
  // (limit, 返るセル, 超えたか)
  let cases : Array[(Int32, Array[String], Bool)] = [
    (5, all, false),
    (4, all[:4].to_owned(), true),
    (1, ["C1"], true),
  ]
  for c in cases {
    let (hits, more) = @view.find_cells(
      wb,
      s.sheet(),
      find_q("x"),
      _ => false,
      c.0,
    )
    assert_eq(hits.map(h => h.at.to_a1()), c.1, msg="limit \{c.0}")
    assert_eq(more, c.2, msg="limit \{c.0}")
  }
}
