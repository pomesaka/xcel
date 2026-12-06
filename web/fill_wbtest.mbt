///|
fn fc(e : @view.Entry) -> FillCell {
  { entry: e, style: 0, date: false, }
}

///|
fn n(x : Double) -> FillCell {
  fc(Value(Number(x)))
}

///|
fn t(s : String) -> FillCell {
  fc(Value(Text(s)))
}

///|
fn mg(r0 : Int32, c0 : Int32, r1 : Int32, c1 : Int32) -> Merge {
  { r0, c0, r1, c1, }
}

///|
test "fill_target: 動いた数の大きい軸の向きと、元を含まない引いた先" {
  let src = mg(1, 1, 2, 2) // B2:C3
  let cases : Array[(Int32, Int32, (FillDir, Merge)?)] = [
    (5, 2, Some((Down, mg(3, 1, 5, 2)))),
    (0, 2, Some((Up, mg(0, 1, 0, 2)))),
    (2, 4, Some((Right, mg(1, 3, 2, 4)))),
    (2, 0, Some((Left, mg(1, 0, 2, 0)))),
    (2, 2, None),
    (6, 4, Some((Down, mg(3, 1, 6, 2)))),
    (4, 6, Some((Right, mg(1, 3, 2, 6)))),
    // 行と列の差が同じなら縦
    (4, 4, Some((Down, mg(3, 1, 4, 2)))),
  ]
  for c in cases {
    assert_eq(fill_target(src, c.0, c.1), c.2, msg="\{c.0},\{c.1}")
  }
  assert_eq(fill_target(mg(0, 0, 0, 0), 0, 0), None)
}

///|
test "series_of と entry_at: 数、表の文字、末尾が数の文字の伸び方" {
  let date = { ..n(45000.0), date: true, }
  let a1 : @core.CellRef = { row: 0, col: 0, }
  let cases : Array[(Array[FillCell], Int32, @view.Entry)] = [
    // 数を 1 つは写す。日付は 1 日ずつ
    ([n(5.0)], 1, Value(Number(5.0))),
    ([n(5.0)], 2, Value(Number(5.0))),
    ([date], 1, Value(Number(45001.0))),
    ([date], -1, Value(Number(44999.0))),
    // 2 つ以上は最小二乗の直線
    ([n(1.0), n(3.0)], 2, Value(Number(5.0))),
    ([n(1.0), n(3.0)], -1, Value(Number(-1.0))),
    ([n(0.0), n(1.0), n(5.0)], 3, Value(Number(7.0))),
    ([n(0.0), n(1.0), n(5.0)], 4, Value(Number(9.5))),
    ([n(0.0), n(1.0), n(5.0)], -1, Value(Number(-3.0))),
    ([n(0.1), n(0.2)], 2, Value(Number(0.3))),
    ([n(3.0), n(3.0)], 2, Value(Number(3.0))),
    // 表の文字。端で回り、頭の 2 つの差で進む
    ([t("Sat")], 1, Value(Text("Sun"))),
    ([t("Mon"), t("Wed")], 2, Value(Text("Fri"))),
    ([t("Mon"), t("Wed")], -1, Value(Text("Sat"))),
    ([t("Mon"), t("Wed"), t("Thu")], 3, Value(Text("Mon"))),
    ([t("MON")], 1, Value(Text("TUE"))),
    ([t("mon")], 1, Value(Text("tue"))),
    ([t("mOn")], 1, Value(Text("Tue"))),
    ([t("Dec")], 1, Value(Text("Jan"))),
    ([t("December")], 1, Value(Text("January"))),
    ([t("May")], 1, Value(Text("Jun"))),
    ([t("May"), t("June")], 2, Value(Text("July"))),
    ([t("月")], 1, Value(Text("火"))),
    ([t("日曜日")], 1, Value(Text("月曜日"))),
    ([t("12月")], 1, Value(Text("1月"))),
    ([t("一月")], 1, Value(Text("二月"))),
    ([t("第4四半期")], 1, Value(Text("第1四半期"))),
    ([t("睦月")], 1, Value(Text("如月"))),
    ([t("亥")], 1, Value(Text("子"))),
    ([t("癸")], 1, Value(Text("甲"))),
    ([t("Mon"), t("Tuesday")], 2, Value(Text("Mon"))),
    // 末尾が数の文字。桁を 0 で埋め、負にしない
    ([t("Item1")], 1, Value(Text("Item2"))),
    ([t("Item09")], 1, Value(Text("Item10"))),
    ([t("Item99")], 1, Value(Text("Item100"))),
    ([t("Item1"), t("Item3")], 2, Value(Text("Item5"))),
    ([t("Item1")], -1, Value(Text("Item0"))),
    ([t("Item1")], -2, Value(Text("Item1"))),
    // 直線が整数にならなければ四捨五入（1, 2, 4 の続きは 5.17 → 5）
    ([t("Item1"), t("Item2"), t("Item4")], 3, Value(Text("Item5"))),
    ([t("Item1"), t("Task2")], 2, Value(Text("Item1"))),
    ([t("007")], 1, Value(Text("008"))),
    // 15 桁を超える番号は桁が崩れるので写す
    ([t("ID1234567890123456")], 1, Value(Text("ID1234567890123456"))),
    ([t("ID123456789012345")], 1, Value(Text("ID123456789012346"))),
    // ほかは繰り返す
    ([t("a"), t("b")], 2, Value(Text("a"))),
    ([t("a"), t("b")], 3, Value(Text("b"))),
    ([t("a"), t("b")], -1, Value(Text("b"))),
    ([fc(Value(Bool(true)))], 1, Value(Bool(true))),
    ([fc(Value(Error(NA)))], 1, Value(Error(NA))),
    ([fc(Value(Empty))], 1, Value(Empty)),
    ([n(1.0), t("a")], 2, Value(Number(1.0))),
    ([n(1.0), fc(Value(Empty))], 3, Value(Empty)),
  ]
  for c in cases {
    let (line, k, want) = c
    let len = line.length()
    let i = (k % len + len) % len
    let got = series_of(line).entry_at(k, line[i], a1, a1)
    assert_eq(
      got,
      Ok(want),
      msg="\{@debug.to_string(line.map(x => x.entry))} k=\{k}",
    )
  }
}

///|
test "entry_at: 繰り返す式は書く位置へ相対参照をずらす" {
  let f = fc(Formula("A1"))
  let s = series_of([f])
  assert_eq(s, Repeat)
  assert_eq(
    s.entry_at(1, f, { row: 1, col: 1, }, { row: 2, col: 1, }),
    Ok(Formula("A2")),
  )
  assert_eq(
    s.entry_at(-1, f, { row: 1, col: 1, }, { row: 0, col: 1, }),
    Ok(Formula("#REF!")),
  )
  // 読めない式はずらさずに写さず、断る
  let bad = fc(Formula("SUM(("))
  assert_eq(
    series_of([bad]).entry_at(1, bad, { row: 0, col: 0, }, { row: 1, col: 0, }),
    Err(
      "フィルできない。A1 の式を読めないので、ずらせない",
    ),
  )
  assert_eq(
    fill_writes([[bad]], mg(0, 0, 0, 0), Down, mg(1, 0, 2, 0)),
    Err(
      "フィルできない。A1 の式を読めないので、ずらせない",
    ),
  )
}

///|
test "fill_writes: 列ごとに伸ばし、写す元の書式を当て、上から左から並べる" {
  let cells = [
    [{ ..n(1.0), style: 5, }, t("Mon")],
    [{ ..n(2.0), style: 7, }, t("Tue")],
  ]
  let at = (w : @view.CellWrite) => (w.at.row, w.at.col, w.entry, w.style)
  assert_eq(
    fill_writes(cells, mg(0, 0, 1, 1), Down, mg(2, 0, 3, 1)).unwrap().map(at),
    [
      (2, 0, Value(Number(3.0)), Some(Set(5))),
      (2, 1, Value(Text("Wed")), Some(Set(0))),
      (3, 0, Value(Number(4.0)), Some(Set(7))),
      (3, 1, Value(Text("Thu")), Some(Set(0))),
    ],
  )
  // 上へは末尾から回るので、1 つ上の書式は元の末尾のセルのもの
  assert_eq(
    fill_writes(cells, mg(1, 0, 2, 1), Up, mg(0, 0, 0, 1)).unwrap().map(at),
    [
      (0, 0, Value(Number(0.0)), Some(Set(7))),
      (0, 1, Value(Text("Sun")), Some(Set(0))),
    ],
  )
  // 右へは行ごと。行 1 は 1, Mon（型の混ざり）を繰り返し、行 2 も同じ
  assert_eq(
    fill_writes(cells, mg(0, 0, 1, 1), Right, mg(0, 2, 1, 2)).unwrap().map(at),
    [
      (0, 2, Value(Number(1.0)), Some(Set(5))),
      (1, 2, Value(Number(2.0)), Some(Set(7))),
    ],
  )
  // 3 つを繰り返す元を下へ 4 行。4 行目は頭の書式に戻る
  let three = [
    [{ ..t("a"), style: 1, }],
    [{ ..t("b"), style: 2, }],
    [{ ..t("c"), style: 3, }],
  ]
  assert_eq(
    fill_writes(three, mg(0, 0, 2, 0), Down, mg(3, 0, 6, 0))
    .unwrap()
    .map(w => w.style),
    [Some(Set(1)), Some(Set(2)), Some(Set(3)), Some(Set(1))],
  )
}

///|
test "fill_writes: どう引いても、引いた先のセルを 1 回ずつ、上から左から書き、元には書かない" {
  let rand = @random.Rand()
  let kinds = [
    n(1.0),
    t("Mon"),
    t("Item3"),
    fc(Formula("A1")),
    fc(Value(Empty)),
  ]
  for _ in 0..<200 {
    let rows = rand.int(limit=4) + 1
    let cols = rand.int(limit=4) + 1
    let r0 = 20
    let c0 = 20
    let src = mg(r0, c0, r0 + rows - 1, c0 + cols - 1)
    let cells = Array::makei(rows, _ => {
      Array::makei(cols, _ => kinds[rand.int(limit=kinds.length())])
    })
    let len = rand.int(limit=10) + 1
    let (r, c) = match rand.int(limit=4) {
      0 => (src.r1 + len, src.c0)
      1 => (src.r0 - len, src.c0)
      2 => (src.r0, src.c1 + len)
      _ => (src.r0, src.c0 - len)
    }
    guard fill_target(src, r, c) is Some((dir, target)) else {
      fail("引いた先が無い")
    }
    let got = fill_writes(cells, src, dir, target)
      .unwrap()
      .map(w => (w.at.row, w.at.col))
    let want = []
    for i in target.r0..<=target.r1 {
      for j in target.c0..<=target.c1 {
        want.push((i, j))
      }
    }
    assert_eq(got, want)
  }
}

///|
test "fill_refusal: 結合が掛かるか、書くセルが多すぎると断る" {
  let src = mg(0, 0, 1, 0)
  let cases : Array[(Array[Merge], Merge, Bool)] = [
    ([mg(1, 0, 1, 1)], mg(2, 0, 4, 0), true),
    ([mg(3, 0, 4, 1)], mg(2, 0, 4, 0), true),
    ([mg(2, 0, 3, 0)], mg(2, 0, 4, 0), true),
    ([mg(0, 1, 4, 2)], mg(2, 0, 4, 0), false),
    ([], mg(2, 0, 2 + @view.cell_write_limit - 1, 0), false),
    ([], mg(2, 0, 2 + @view.cell_write_limit, 0), true),
  ]
  for c in cases {
    assert_eq(fill_refusal(c.0, src, c.1) is Some(_), c.2, msg="\{c.1.r1}")
  }
}

///|
test "fill_cells: 範囲の返事を、中身、書式、日付の印に読む" {
  let j = @json.parse(
    "{\"rows\":[[{\"value\":45000,\"text\":\"2023/3/15\",\"style\":3,\"date\":true},{\"formula\":\"A1+1\",\"text\":\"2\",\"style\":0}]]}",
  )
  assert_eq(
    fill_cells(j),
    Some([
      [
        { entry: Value(Number(45000.0)), style: 3, date: true, },
        { entry: Formula("A1+1"), style: 0, date: false, },
      ],
    ]),
  )
  assert_eq(fill_cells(@json.parse("{}")), None)
}

///|
test "handle_shown: 角が描ける所の左上より右下にあるときだけハンドルを出す" {
  let cases : Array[(Double, Double, Bool)] = [
    (100.0, 50.0, true),
    // 固定した列の下にスクロールした
    (40.0, 50.0, false),
    // 見出しの帯の上にスクロールした
    (100.0, 22.0, false),
    (46.0, 50.0, false),
  ]
  for c in cases {
    assert_eq(handle_shown(c.0, c.1, 46.0, 22.0), c.2, msg="\{c.0},\{c.1}")
  }
}

///|
test "autofill_plan: 左の列、無ければ右の列のすぐ下の 2 行で埋める先を決める" {
  // 値のあるセルの一覧と、読み込んだ行の上限（その行から先は None）
  let lookup = fn(filled : Array[(Int32, Int32)], loaded_to : Int32) {
    fn(r : Int32, c : Int32) -> Bool? {
      if r > loaded_to {
        None
      } else {
        Some(filled.contains((r, c)))
      }
    }
  }
  let b1 = mg(0, 1, 0, 1)
  let cases : Array[(String, Merge, Array[(Int32, Int32)], Int32, AutofillPlan)] = [
    (
      "左の列が続けば左の端まで",
      b1,
      [(1, 0), (2, 0)],
      99,
      ToEdgeOf(0),
    ),
    ("左の列が 1 行で切れれば 1 行", b1, [(1, 0)], 99, OneRow),
    ("左が空なら右の列", b1, [(1, 2), (2, 2)], 99, ToEdgeOf(2)),
    ("左を右より先に見る", b1, [(1, 0), (1, 2), (2, 2)], 99, OneRow),
    ("両側とも空なら何もしない", b1, [(0, 0), (0, 2)], 99, Nothing),
    (
      "A 列には左が無いので右",
      mg(0, 0, 0, 0),
      [(1, 1), (2, 1)],
      99,
      ToEdgeOf(1),
    ),
    ("最後の列には右が無い", mg(0, 3, 0, 3), [(1, 4)], 99, Nothing),
    (
      "範囲は下の端と、左右の外の列で見る",
      mg(0, 1, 2, 2),
      [(3, 3), (4, 3)],
      99,
      ToEdgeOf(3),
    ),
    (
      "すぐ下を読み込んでいなければ決めない",
      b1,
      [(1, 0)],
      0,
      NotLoaded,
    ),
    (
      "2 行目を読み込んでいなければ決めない",
      b1,
      [(1, 0)],
      1,
      NotLoaded,
    ),
  ]
  for c in cases {
    assert_eq(autofill_plan(c.1, 4, lookup(c.2, c.3)), c.4, msg=c.0)
  }
}
