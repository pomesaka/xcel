///|
/// edge のテストに使うシート。cells は (番地, 種類)。種類は "v" 数、"f" 空の文字を返す式、"s" 書式だけのセル。
fn edge_sheet(
  cells : Array[(String, String)],
  hidden_rows~ : Array[Int32] = [],
  hidden_cols~ : Array[Int32] = [],
  merges~ : Array[String] = [],
) -> @core.Sheet {
  let s = @core.SheetDraft::new("S")
  for c in cells {
    let cell = match c.1 {
      "f" => @core.Cell::new(Text(""), formula=@core.Formula::normal("\"\""))
      "s" => @core.Cell::new(Empty, style=1)
      _ => @core.Cell::new(Number(1.0))
    }
    s.set(cref(c.0), cell).unwrap()
  }
  for r in hidden_rows {
    s.set_row_hidden(r, r, true).unwrap()
  }
  for c in hidden_cols {
    s.set_column_hidden(c, c, true).unwrap()
  }
  for m in merges {
    s.sheet().add_merge(@core.Range::parse(m).unwrap()).unwrap()
  }
  s.sheet()
}

///|
test "edge: 値の続く端、次の値、シートの端へ動く" {
  let v = fn(a : String) { (a, "v") }
  // (名前, セル, 始点, 向き, 期待)
  let cases : Array[
    (String, Array[(String, String)], String, @view.EdgeDir, String),
  ] = [
    ("続く値の最後へ", [v("A1"), v("A2"), v("A3")], "A1", Down, "A3"),
    ("並びの途中から", [v("A1"), v("A2"), v("A3")], "A2", Down, "A3"),
    ("上へ続く値の最後", [v("A1"), v("A2"), v("A3")], "A3", Up, "A1"),
    (
      "値から空を越えて次の値へ",
      [v("A1"), v("A5")],
      "A1",
      Down,
      "A5",
    ),
    ("空から次の値へ", [v("A5")], "A2", Down, "A5"),
    ("空の隣が値ならその隣", [v("A3")], "A2", Down, "A3"),
    (
      "下に値が無ければシートの端",
      [v("A1")],
      "A1",
      Down,
      "A1048576",
    ),
    ("空のシートで右へ", [], "C3", Right, "XFD3"),
    ("左へ次の値", [v("A2"), v("D2")], "D2", Left, "A2"),
    ("左に値が無ければ A 列", [v("D2")], "D2", Left, "A2"),
    ("1 行目から上へは動かない", [v("A1")], "A1", Up, "A1"),
    ("A 列から左へは動かない", [], "A4", Left, "A4"),
    (
      "空の文字を返す式は値として続く",
      [v("A1"), ("A2", "f"), v("A4")],
      "A1",
      Down,
      "A2",
    ),
    (
      "書式だけのセルは空",
      [v("A1"), ("A2", "s"), v("A4")],
      "A1",
      Down,
      "A4",
    ),
  ]
  for c in cases {
    let s = edge_sheet(c.1)
    assert_eq(@view.edge(s, cref(c.2), c.3).to_a1(), c.4, msg=c.0)
  }
}

///|
test "edge: 非表示の行と列は無いものとして飛ばす" {
  let v = fn(a : String) { (a, "v") }
  // (名前, セル, 非表示の行, 非表示の列, 始点, 向き, 期待)
  let cases : Array[
    (
      String,
      Array[(String, String)],
      Array[Int32],
      Array[Int32],
      String,
      @view.EdgeDir,
      String,
    ),
  ] = [
    (
      "値の間の空の非表示の行を越えて続く",
      [v("A1"), v("A3")],
      [1],
      [],
      "A1",
      Down,
      "A3",
    ),
    (
      "値のある非表示の行には止まらない",
      [v("A1"), v("A3"), v("A5")],
      [2],
      [],
      "A1",
      Down,
      "A5",
    ),
    (
      "値の間の空の非表示の列を越えて続く",
      [v("A1"), v("C1")],
      [],
      [1],
      "A1",
      Right,
      "C1",
    ),
    (
      "シートの最後の行が非表示なら、その手前",
      [v("A1")],
      [1048575],
      [],
      "A1",
      Down,
      "A1048575",
    ),
  ]
  for c in cases {
    let s = edge_sheet(c.1, hidden_rows=c.2, hidden_cols=c.3)
    assert_eq(@view.edge(s, cref(c.4), c.5).to_a1(), c.6, msg=c.0)
  }
}

///|
test "edge: 結合は左上の値を全部のセルの値とし、結合の向きの端から探す" {
  let v = fn(a : String) { (a, "v") }
  // (名前, セル, 結合, 始点, 向き, 期待)
  let cases : Array[
    (
      String,
      Array[(String, String)],
      Array[String],
      String,
      @view.EdgeDir,
      String,
    ),
  ] = [
    (
      "結合の左上から下の端を越えて続く",
      [v("A1"), v("A3"), v("A4")],
      ["A1:A2"],
      "A1",
      Down,
      "A4",
    ),
    (
      "結合の左上でないセルから",
      [v("A1"), v("A3"), v("A4")],
      ["A1:A2"],
      "A2",
      Down,
      "A4",
    ),
    (
      "結合の中から動けなければ、渡した番地",
      [v("A1")],
      ["A1:A2"],
      "A2",
      Up,
      "A2",
    ),
    (
      "行き先が結合の中なら、そのセルを返す",
      [v("B1"), v("A3")],
      ["A3:B4"],
      "B1",
      Down,
      "B3",
    ),
  ]
  for c in cases {
    let s = edge_sheet(c.1, merges=c.2)
    assert_eq(@view.edge(s, cref(c.3), c.4).to_a1(), c.5, msg=c.0)
  }
}

///|
test "edge: 始点と行き先の間の見えるセルは全部値か全部空で、行き先は値かシートの端" {
  let rand = @random.Rand::chacha8(seed=b"xcel-edge-property-0123456789abc")
  for round in 0..<300 {
    let n = 12
    let cells = []
    let hidden = []
    for r in 0..<n {
      if rand.int(limit=2) == 0 {
        cells.push(("A\{r + 1}", "v"))
      }
      if rand.int(limit=5) == 0 {
        hidden.push(r)
      }
    }
    let s = edge_sheet(cells, hidden_rows=hidden)
    let has = fn(r : Int32) { cells.iter().any(c => c.0 == "A\{r + 1}") }
    let at = rand.int(limit=n)
    let d = if rand.boolean() { 1 } else { -1 }
    let to = @view.edge(s, { row: at, col: 0, }, if d > 0 { Down } else { Up }).row
    let between = []
    let mut r = at + d
    while r != to && r >= 0 && r < n {
      if !hidden.contains(r) {
        between.push(has(r))
      }
      r += d
    }
    let msg = "round=\{round} cells=\{cells.map(c => c.0).join(",")} hidden=\{hidden.map(h => h.to_string()).join(",")} at=\{at} d=\{d} to=\{to}"
    assert_true(between.all(b => b) || between.all(b => !b), msg~)
    // 上へのシートの端は、見える最初の行
    let mut edge_row = if d > 0 { @core.MAX_ROWS - 1 } else { 0 }
    while d < 0 && hidden.contains(edge_row) {
      edge_row += 1
    }
    assert_true(has(to) || to == edge_row || to == at, msg~)
    assert_true(!hidden.contains(to) || to == at, msg~)
    // 始点と隣が両方とも値なら、値の続く最後で止まる（次の見える行は空か、シートの外）
    let mut first = at + d
    while hidden.contains(first) {
      first += d
    }
    if has(at) && first >= 0 && has(first) {
      let mut after = to + d
      while hidden.contains(after) {
        after += d
      }
      assert_true(!has(after), msg~)
    }
  }
}

///|
test "fill_down_target: 左の列、無ければ右の列の、すぐ下から値の続く所まで" {
  let v = fn(a : String) { (a, "v") }
  // (名前, セル, 元の範囲, 隠す行, 結合, 期待)
  let cases : Array[
    (
      String,
      Array[(String, String)],
      String,
      Array[Int32],
      Array[String],
      String?,
    ),
  ] = [
    (
      "左の列が続く所まで",
      [v("A1"), v("A2"), v("A3"), v("A4")],
      "B1",
      [],
      [],
      Some("B2:B4"),
    ),
    (
      "左が 1 行で切れれば 1 行",
      [v("A1"), v("A2"), v("A4")],
      "B1",
      [],
      [],
      Some("B2"),
    ),
    (
      "左が空なら右の列",
      [v("C2"), v("C3")],
      "B1",
      [],
      [],
      Some("B2:B3"),
    ),
    (
      "左を右より先に見る",
      [v("A2"), v("C2"), v("C3")],
      "B1",
      [],
      [],
      Some("B2"),
    ),
    (
      "左右とも空なら埋めない",
      [v("A1"), v("C1")],
      "B1",
      [],
      [],
      None,
    ),
    (
      "A 列には左が無いので右",
      [v("B2"), v("B3")],
      "A1",
      [],
      [],
      Some("A2:A3"),
    ),
    (
      "範囲の幅で埋め、範囲の下の端から見る",
      [v("A4"), v("A5")],
      "B1:C3",
      [],
      [],
      Some("B4:C5"),
    ),
    // 空の文字を返す式も値と数える（⌘↓ と同じ）
    (
      "式は値と数える",
      [v("A1"), ("A2", "f"), ("A3", "f")],
      "B1",
      [],
      [],
      Some("B2:B3"),
    ),
    (
      "書式だけのセルは数えない",
      [v("A1"), ("A2", "s")],
      "B1",
      [],
      [],
      None,
    ),
    (
      "隠れた行は飛ばす",
      [v("A3"), v("A4")],
      "B1",
      [1],
      [],
      Some("B3:B4"),
    ),
    (
      "結合は左上の値で見る",
      [v("A2"), v("A4")],
      "B1",
      [],
      ["A2:A3"],
      Some("B2:B4"),
    ),
  ]
  for c in cases {
    let s = edge_sheet(c.1, hidden_rows=c.3, merges=c.4)
    assert_eq(
      @view.fill_down_target(s, @core.Range::parse(c.2).unwrap()).map(r => {
        r.to_a1()
      }),
      c.5,
      msg=c.0,
    )
  }
}
