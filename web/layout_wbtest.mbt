///|
test "位置を含む番号" {
  let ax = Axis::new([10.0, 20.0, 30.0])
  let cases = [
    (-5.0, 0),
    (0.0, 0),
    (9.9, 0),
    (10.0, 1),
    (29.9, 1),
    (30.0, 2),
    (59.0, 2),
    (60.0, 2),
    (999.0, 2),
  ]
  for c in cases {
    assert_eq((c.0, ax.index_at(c.0)), (c.0, c.1))
  }
  assert_eq(Axis::new([]).index_at(5.0), 0)
}

///|
test "描く範囲" {
  // 10 ピクセルの行が 100 本。先頭 2 本を固定。
  let ax = Axis::new(Array::make(100, 10.0))
  // (固定, スクロール, 見える長さ, 範囲)
  let cases = [
    // 見えるのは位置 20〜70（行 2〜7 の頭まで）
    (2, 0.0, 50.0, (2, 8)),
    (2, 15.0, 50.0, (3, 9)),
    (0, 0.0, 50.0, (0, 6)),
    (2, 975.0, 50.0, (99, 100)),
    (100, 0.0, 50.0, (100, 100)),
  ]
  for c in cases {
    let (frozen, scroll, view, want) = c
    assert_eq(
      (frozen, scroll, ax.visible(frozen, scroll, view)),
      (frozen, scroll, want),
    )
  }
}

///|
test "幅と高さ" {
  assert_eq(@view.col_px(8.43), 64.0)
  assert_eq(@view.row_px(15.0), 20.0)
}

///|
test "overflow_end: 左揃えの文字が右へ届く列" {
  // 列の幅: 0..4 は 10、5 は 0（非表示）、6.. は 10
  let cols = Axis::new([10.0, 10.0, 10.0, 10.0, 10.0, 0.0, 10.0, 10.0])
  let none = fn(_c : Int32) { false }
  let at = fn(xs : Array[Int32]) { fn(c : Int32) { xs.contains(c) } }
  // (列, 要る幅, 止める列, 上限, 期待)
  let cases : Array[(Int32, Double, (Int32) -> Bool, Int32, Int32)] = [
    (1, 8.0, none, 8, 1), // 収まる
    (1, 10.0, none, 8, 1), // 幅ちょうど
    (1, 15.0, none, 8, 2), // 1 列はみ出す
    (1, 20.0, none, 8, 2), // 次の列の右端ちょうど
    (1, 15.0, at([2]), 8, 1), // 次の列に文字
    (1, 35.0, at([3]), 8, 2), // 2 列先に文字
    (1, 99.0, none, 4, 3), // 上限の手前で止まる
    (3, 25.0, none, 8, 6), // 非表示の列 5 を越えて 6 まで
  ]
  for i, c in cases {
    assert_eq((i, overflow_end(c.0, c.1, cols, c.2, c.3)), (i, c.4))
  }
}

///|
test "overflow_end: 届く先は c 以上で上限の手前、途中に止める列が無い" {
  let rng = @random.Rand::chacha8(seed=b"xcel-overflow-end-seed-32-bytes!")
  for _ in 0..<500 {
    let n = rng.int(limit=12) + 1
    let cols = Axis::new(
      Array::makei(n, fn(_) { rng.int(limit=4).to_double() * 5.0 }),
    )
    let occ = Array::makei(n, fn(_) { rng.int(limit=4) == 0 })
    let c = rng.int(limit=n)
    let limit = c + 1 + rng.int(limit=n - c)
    let need = rng.int(limit=80).to_double()
    let end = overflow_end(c, need, cols, fn(k) { occ[k] }, limit)
    assert_true(end >= c && end < limit, msg="範囲の外 \{end}")
    for k in (c + 1)..<=end {
      assert_true(!occ[k], msg="文字のある列 \{k} を越えた")
    }
    // 止まった理由がある: 届いた、上限、次が埋まっている
    assert_true(
      cols.start(c) + need <= cols.start(end + 1) ||
      end + 1 == limit ||
      occ[end + 1],
      msg="理由なく止まった",
    )
  }
}

///|
test "chunks_in_view: 見える範囲に掛かる塊" {
  let cases : Array[(Int32, Int32, Int32, Int32, Array[(Int32, Int32)])] = [
    (0, 10, 0, 5, [(0, 0)]),
    (0, 64, 0, 5, [(0, 0)]),
    (0, 65, 0, 5, [(0, 0), (1, 0)]),
    (0, 10, 31, 34, [(0, 0), (0, 1)]),
    (5, 5, 0, 5, []),
    (60, 70, 30, 40, [(0, 0), (0, 1), (1, 0), (1, 1)]),
  ]
  for c in cases {
    assert_eq(
      (c.0, c.1, c.2, c.3, chunks_in_view(c.0, c.1, c.2, c.3, 64, 32)),
      (c.0, c.1, c.2, c.3, c.4),
    )
  }
}

///|
test "chunks_in_view: 見えるセルを含む塊がちょうど 1 回出て、余分な塊は出ない" {
  let rng = @random.Rand::chacha8(seed=b"xcel-chunks-in-view-seed-32-byte")
  for _ in 0..<300 {
    let (cr, cc) = (rng.int(limit=8) + 1, rng.int(limit=8) + 1)
    let r0 = rng.int(limit=40)
    let r1 = r0 + rng.int(limit=30)
    let c0 = rng.int(limit=40)
    let c1 = c0 + rng.int(limit=30)
    let got = chunks_in_view(r0, r1, c0, c1, cr, cc)
    for i, k in got {
      for j in 0..<i {
        assert_true(got[j] != k, msg="重なり")
      }
      // 塊が見える範囲に掛かる
      assert_true(
        k.0 * cr < r1 &&
        (k.0 + 1) * cr > r0 &&
        k.1 * cc < c1 &&
        (k.1 + 1) * cc > c0,
      )
    }
    for r in r0..<r1 {
      for c in c0..<c1 {
        assert_true(
          got.contains((r / cr, c / cc)),
          msg="セル \{r},\{c} の塊が無い",
        )
      }
    }
  }
}

///|
test "changed_cells: 見ているシートの cells の番地だけ" {
  guard set_change("S", []) is CellValues(r) else {
    abort("値の書き込みでない")
  }
  let r = { ..r, cells: [(sample_cell("B3"), "x"), (sample_cell("A1"), "")], }
  // (見ているシート, 期待する番地)
  let cases : Array[(String, Array[String])] = [("S", ["B3", "A1"]), ("T", [])]
  for c in cases {
    assert_eq(changed_cells(r, c.0).map(a => a.to_a1()), c.1, msg=c.0)
  }
}

///|
test "outgrows: 書いたセルが格子の先の余白に食い込んだら true" {
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  // (行の数, 列の数, 変わったセル, 期待)
  let cases : Array[(Int32, Int32, Array[String], Bool)] = [
    (300, 40, [], false),
    // 100 行目まで + 余白 200 = 300 行に収まる
    (300, 40, ["A100"], false),
    (300, 40, ["A101"], true),
    // N 列（14 列目）まで + 余白 26 = 40 列に収まる
    (300, 40, ["N1"], false),
    (300, 40, ["O1"], true),
    (300, 40, ["A1", "A500"], true),
  ]
  for c in cases {
    assert_eq(outgrows(c.0, c.1, c.2.map(at)), c.3, msg=@debug.to_string(c.2))
  }
}

///|
test "hidden_run_start: 隠れた並びの最初の番号だけが真" {
  let axis = Axis::new([0.0, 0.0, 10.0, 0.0, 10.0, 0.0])
  assert_eq(Array::makei(7, i => hidden_run_start(axis, i)), [
    true, false, false, true, false, true, false,
  ])
}

///|
test "edge_step: 端の外で、離れるほど速くスクロールする" {
  // (名前, pos, 期待) lo は 20、hi は 500
  let cases : Array[(String, Double, Double)] = [
    ("間", 200.0, 0.0),
    ("lo ちょうど", 20.0, 0.0),
    ("hi ちょうど", 500.0, 0.0),
    ("lo の少し前", 18.0, -5.0),
    ("hi の少し後ろ", 510.0, 9.0),
    ("遠く上", -400.0, -64.0),
    ("遠く下", 1000.0, 64.0),
  ]
  for c in cases {
    assert_eq(edge_step(c.1, 20.0, 500.0), c.2, msg=c.0)
  }
}

///|
/// テストのシートの形。空のシートで、既定の行の高さは 15 ポイント、既定の列の幅は 10 文字。欄を変えるときは
/// `{ ..blank_shape(), freeze: Some({ rows: 1, cols: 1 }) }` と書く。
fn blank_shape() -> @view.SheetShape {
  {
    name: "S",
    rows: 0,
    cols: 0,
    default_row_height: 15.0,
    default_col_width: Some(10.0),
    col_widths: [],
    row_heights: [],
    hidden_rows: [],
    hidden_cols: [],
    freeze: None,
    merges: [],
    filter: Json::null(),
    chunk: (64, 32),
  }
}
