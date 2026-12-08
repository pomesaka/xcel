///|
fn sign(n : Int32) -> Int32 {
  if n < 0 {
    -1
  } else if n > 0 {
    1
  } else {
    0
  }
}

///|
test "sort_compare は 数 < 文字 < FALSE < TRUE < エラー < 空 で、降順でも空が最後" {
  let na : @core.Value = Error(NA)
  // (a, b, 降順, 期待の符号)
  let cases : Array[(@core.Value, @core.Value, Bool, Int32)] = [
    (Number(1.0), Text("a"), false, -1),
    (Text("a"), Bool(false), false, -1),
    (Bool(false), Bool(true), false, -1),
    (Bool(true), na, false, -1),
    (na, Empty, false, -1),
    (Number(1.0), Text("a"), true, 1),
    (Bool(false), Bool(true), true, 1),
    (Bool(true), na, true, 1),
    (Empty, Number(1.0), true, 1),
    (Empty, na, true, 1),
    (Empty, Empty, true, 0),
    (Error(Div0), na, false, 0),
    (Error(Div0), na, true, 0),
    (Number(45000.0), Number(45001.0), false, -1),
    (Number(2.0), Number(10.0), true, 1),
    // "" を返す式の値は文字なので、空より先
    (Text(""), Empty, false, -1),
    (Text(""), Text("a"), false, -1),
  ]
  for c in cases {
    let got = @formula.sort_compare(
      c.0,
      c.1,
      descending=c.2,
      case_sensitive=false,
    )
    assert_eq(sign(got), c.3, msg="case \{c.2}")
  }
}

///|
test "sort_text_compare: 大文字と小文字、アポストロフィとハイフン、記号と数字の順" {
  // (x, y, 大文字と小文字を区別するか, 期待の符号)
  let cases : Array[(String, String, Bool, Int32)] = [
    ("abc", "ABC", false, 0),
    ("abc", "ABC", true, -1),
    ("ABC", "abc", true, 1),
    ("aB", "Ab", true, -1),
    ("abd", "ABC", true, 1),
    ("coop", "co-op", false, -1),
    ("co-op", "cop", false, -1),
    ("cant", "can't", false, 0),
    ("123", "45", false, -1),
    ("A1", "A100", false, -1),
    ("A100", "A11", false, -1),
    ("9", " ", false, -1),
    (" ", "!", false, -1),
    ("~", "+", false, -1),
    (">", "A", false, -1),
    ("Z", "あ", false, -1),
  ]
  for c in cases {
    let got = @formula.sort_text_compare(c.0, c.1, case_sensitive=c.2)
    assert_eq(sign(got), c.3, msg="\{c.0} \{c.1} \{c.2}")
  }
  // 文字の数は数より後
  assert_eq(
    @formula.sort_compare(
      Number(45.0),
      Text("123"),
      descending=false,
      case_sensitive=false,
    ),
    -1,
  )
}

///|
/// rows を 1 から数えた行で返す。
fn sorted_rows(
  s : @core.Sheet,
  range : String,
  keys : Array[(Int32, Bool)],
  case_sensitive~ : Bool = false,
) -> Array[Int32] {
  let spec : @core.SortSpec = {
    sheet: s.name(),
    range: @core.Range::parse(range).unwrap(),
    keys: keys.map(k => { col: k.0, descending: k.1, }),
    case_sensitive,
  }
  @formula.sort_order(spec, s).rows.map(r => r + 1)
}

///|
fn put(s : @core.SheetDraft, a1 : String, v : @core.Value) -> Unit {
  s.set(@core.CellRef::parse(a1).unwrap(), @core.Cell::new(v)).unwrap()
}

///|
test "sort_order は鍵を順に比べ、同じなら元の順を保つ" {
  let s = @core.SheetDraft::new("S")
  // A は 1 鍵目、B は 2 鍵目
  let data : Array[(Double, String)] = [
    (2.0, "x"),
    (1.0, "b"),
    (2.0, "a"),
    (1.0, "b"),
    (3.0, "c"),
  ]
  for i, d in data {
    put(s, "A\{i + 1}", Number(d.0))
    put(s, "B\{i + 1}", Text(d.1))
  }
  // (鍵, 期待の rows)
  let cases : Array[(Array[(Int32, Bool)], Array[Int32])] = [
    ([(0, false)], [2, 4, 1, 3, 5]),
    ([(0, true)], [5, 1, 3, 2, 4]),
    ([(0, false), (1, true)], [2, 4, 1, 3, 5]),
    ([(0, true), (1, false)], [5, 3, 1, 2, 4]),
    ([(1, false)], [3, 2, 4, 5, 1]),
  ]
  for c in cases {
    assert_eq(sorted_rows(s.sheet(), "A1:B5", c.0), c.1, msg="\{c.0.length()}")
  }
  // 全部同じ鍵なら元のまま
  let t = @core.SheetDraft::new("T")
  for i in 1..<=3 {
    put(t, "A\{i}", Text("same"))
  }
  assert_eq(sorted_rows(t.sheet(), "A1:A3", [(0, false)]), [1, 2, 3])
}

///|
test "sort_order は式の値で並べ、空の行を最後にする" {
  let s = @core.SheetDraft::new("S")
  s
  .set(
    @core.CellRef::parse("A1").unwrap(),
    @core.Cell::new(Number(9.0), formula=@core.Formula::normal("4+5")),
  )
  .unwrap()
  // A2 は空
  put(s, "A3", Number(1.0))
  put(s, "B2", Text("row2"))
  assert_eq(sorted_rows(s.sheet(), "A1:B3", [(0, false)]), [3, 1, 2])
  assert_eq(sorted_rows(s.sheet(), "A1:B3", [(0, true)]), [1, 3, 2])
}

///|
test "sort_order は隠れた行を動かさず、見える行どうしを並べる" {
  let s = @core.SheetDraft::new("S")
  for i in 1..<=5 {
    put(s, "A\{i}", Number((6 - i).to_double()))
  }
  // 2 行目と 4 行目を隠す
  s.set_row_hidden(1, 1, true).unwrap()
  s.set_row_hidden(3, 3, true).unwrap()
  assert_eq(sorted_rows(s.sheet(), "A1:A5", [(0, false)]), [5, 2, 3, 4, 1])
  let all = @core.SheetDraft::new("H")
  put(all, "A1", Number(2.0))
  put(all, "A2", Number(1.0))
  all.set_row_hidden(0, 1, true).unwrap()
  assert_eq(sorted_rows(all.sheet(), "A1:A2", [(0, false)]), [1, 2])
}

///|
test "sort_order の結果は置換で、隠れた行は残り、見える行は鍵の順で、同じ鍵は元の順（乱数）" {
  let rand = @random.Rand::chacha8()
  let pick = (n : Int32) => rand.int(limit=n)
  for _ in 0..<200 {
    let s = @core.SheetDraft::new("S")
    let height = pick(9) + 1
    for i in 0..<height {
      let v : @core.Value = match pick(6) {
        0 => Number(pick(4).to_double())
        1 => Text(["a", "B", "b", "-a"][pick(4)])
        2 => Bool(pick(2) == 0)
        3 => Error(NA)
        4 => Empty
        _ => Number(pick(3).to_double())
      }
      if v != Empty {
        s.set({ row: i, col: 0, }, @core.Cell::new(v)).unwrap()
      }
      if pick(4) == 0 {
        s.set_row_hidden(i, i, true).unwrap()
      }
    }
    let desc = pick(2) == 0
    let spec : @core.SortSpec = {
      sheet: "S",
      range: { start: { row: 0, col: 0, }, end: { row: height - 1, col: 0, }, },
      keys: [{ col: 0, descending: desc, }],
      case_sensitive: false,
    }
    let o = @formula.sort_order(spec, s.sheet())
    assert_true(o.check() is Ok(_))
    let value = (row : Int32) => {
      match s.sheet().get({ row, col: 0, }) {
        Some(c) => c.value
        None => Empty
      }
    }
    let mut prev : Int32? = None
    for i, row in o.rows {
      if s.sheet().row_hidden(i) {
        assert_eq(row, i)
        continue
      }
      assert_false(s.sheet().row_hidden(row))
      if prev is Some(p) {
        let c = @formula.sort_compare(
          value(p),
          value(row),
          descending=desc,
          case_sensitive=false,
        )
        assert_true(c < 0 || (c == 0 && p < row))
      }
      prev = Some(row)
    }
  }
}

///|
test "sort_rewrite は相対の参照を行の差だけずらし、$ とシート名付きと端の外を決まりどおりにする" {
  let rewrite = @formula.sort_rewrite()
  // (式, 行の差, 期待)
  let cases : Array[(String, Int32, String)] = [
    ("A3*2", 2, "A5*2"),
    ("A2+1", 2, "A4+1"),
    ("$A$3", 2, "$A$3"),
    ("A$3", 2, "A$3"),
    ("$A3", 2, "$A5"),
    ("Zeta!A3", 2, "Zeta!A3"),
    ("SUM(Alpha:Zeta!A3)", 2, "SUM(Alpha:Zeta!A3)"),
    ("SUM(A1:A3)", 2, "SUM(A3:A5)"),
    ("A1", -2, "#REF!"),
    ("A1048576", 1, "#REF!"),
    ("1+  2", 3, "1+  2"),
    ("A1", 0, "A1"),
  ]
  for c in cases {
    assert_eq(rewrite(c.0, "S", c.1, 0), Some(c.2), msg="\{c.0} \{c.1}")
  }
  assert_eq(rewrite("SUM(", "S", 1, 0), None)
}
