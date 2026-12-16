///|
/// 既定の行（15 ポイント = 20px）と列（8.43 = 64px）のシートの形。rows と cols は描く範囲の行と列の数。
fn shot_shape(
  rows~ : Int32 = 3,
  cols~ : Int32 = 3,
  col_widths~ : Array[(Int32, Int32, Double)] = [],
  row_heights~ : Array[(Int32, Double)] = [],
  hidden_rows~ : Array[Int32] = [],
  hidden_cols~ : Array[(Int32, Int32)] = [],
) -> @view.SheetShape {
  {
    name: "S",
    rows,
    cols,
    default_row_height: 15.0,
    default_col_width: None,
    col_widths,
    row_heights,
    hidden_rows,
    hidden_cols,
    freeze: (0, 0),
    merges: [],
    filter: Json::null(),
    chunk: (64, 32),
  }
}

///|
fn plan_text(
  shape : @view.SheetShape,
  range : String?,
  scale : Int32,
) -> String {
  let r = range.map(s => @core.Range::parse(s).unwrap())
  match @view.shot_plan(shape, r, scale) {
    Ok((r, w, h)) => "\{r.to_a1()} \{w}x\{h}"
    Err(m) => "Err " + m
  }
}

///|
test "shot_plan: 範囲とピクセルの大きさ" {
  let cases : Array[(String, @view.SheetShape, String?, Int32, String)] = [
    (
      "指定した範囲、倍率 1",
      shot_shape(),
      Some("B2:C3"),
      1,
      "B2:C3 131x43",
    ),
    ("倍率 2 で倍", shot_shape(), Some("B2:C3"), 2, "B2:C3 262x86"),
    ("1 セル", shot_shape(), Some("A1"), 1, "A1 67x23"),
    (
      "省くと描く範囲（A1 から）",
      shot_shape(rows=5, cols=2),
      None,
      1,
      "A1:B5 131x103",
    ),
    ("空のシートは A1", shot_shape(rows=0, cols=0), None, 1, "A1 67x23"),
    (
      "列の幅と行の高さ",
      shot_shape(col_widths=[(1, 1, 10.0)], row_heights=[(0, 30.0)]),
      Some("A1:B2"),
      1,
      "A1:B2 142x63",
    ),
    (
      "隠した行と列は 0",
      shot_shape(hidden_rows=[1], hidden_cols=[(1, 1)]),
      Some("A1:C3"),
      1,
      "A1:C3 131x43",
    ),
    (
      "範囲より下の行と右の列の高さ、幅、隠れは見ない",
      shot_shape(
        row_heights=[(9, 30.0)],
        hidden_rows=[8],
        col_widths=[(5, 9, 20.0)],
        hidden_cols=[(7, 7)],
      ),
      Some("A1:B2"),
      1,
      "A1:B2 131x43",
    ),
    (
      "シートの既定の列の幅",
      { ..shot_shape(), default_col_width: Some(10.0), },
      Some("A1:B1"),
      1,
      "A1:B1 153x23",
    ),
    (
      "描く範囲の外も描ける",
      shot_shape(),
      Some("E10:F11"),
      1,
      "E10:F11 131x43",
    ),
  ]
  for c in cases {
    let (name, shape, range, scale, want) = c
    assert_eq(plan_text(shape, range, scale), want, msg=name)
  }
}

///|
test "shot_plan: 断る" {
  // 余白（上と左に 1、右と下に 2）を足した 1 辺が、倍率 4 で 16384 は通り、超えると断る。
  // 列の幅 584 は 4093px（7 × 584 + 5）、584.2 は 4094px
  let cases : Array[(String, @view.SheetShape, String?, Int32, String)] = [
    (
      "1 辺 16384 は通る",
      shot_shape(col_widths=[(0, 0, 584.0)]),
      Some("A1"),
      4,
      "A1 16384x92",
    ),
    (
      "幅が 16384 を超える",
      shot_shape(col_widths=[(0, 0, 584.2)]),
      Some("A1"),
      4,
      "Err 範囲 A1 は 16388×92 ピクセル（上限は 1 辺 16384）になり、大きすぎる。狭い --range か小さい --scale で撮る",
    ),
    (
      "高さも同じ",
      shot_shape(),
      Some("A1:A205"),
      4,
      "Err 範囲 A1:A205 は 268×16412 ピクセル（上限は 1 辺 16384）になり、大きすぎる。狭い --range か小さい --scale で撮る",
    ),
    (
      "省いたときは描く範囲の番地を入れる",
      shot_shape(rows=5000, cols=52),
      None,
      2,
      "Err シートの描く範囲 A1:AZ5000 は 6662×200006 ピクセル（上限は 1 辺 16384）になり、大きすぎる。--range でその一部を撮るか、小さい --scale で撮る",
    ),
    (
      "行がすべて隠れている",
      shot_shape(hidden_rows=[0, 1]),
      Some("A1:B2"),
      1,
      "Err 範囲 A1:B2 の行か列がすべて隠れていて、描くものが無い",
    ),
    (
      "倍率 0",
      shot_shape(),
      Some("A1"),
      0,
      "Err --scale は 1 から 4 の整数で書く（0）",
    ),
    (
      "倍率 5",
      shot_shape(),
      Some("A1"),
      5,
      "Err --scale は 1 から 4 の整数で書く（5）",
    ),
  ]
  for c in cases {
    let (name, shape, range, scale, want) = c
    assert_eq(plan_text(shape, range, scale), want, msg=name)
  }
}

///|
test "shot_plan: 範囲を列で 2 つに分けた幅の和は、分けない幅に等しい" {
  let rand = @random.Rand()
  for _ in 0..<200 {
    let n = 2 + rand.int(limit=30)
    let hidden = rand.int(limit=n)
    let shape = shot_shape(
      cols=n,
      col_widths=[(rand.int(limit=n), rand.int(limit=n), 3.0)],
      hidden_cols=[(hidden, hidden)],
    )
    let split = rand.int(limit=n - 1)
    let width = fn(c0 : Int32, c1 : Int32) {
      let r : @core.Range = {
        start: { row: 0, col: c0, },
        end: { row: 0, col: c1, },
      }
      // 余白を除いた範囲の幅
      match @view.shot_plan(shape, Some(r), 1) {
        Ok((_, w, _)) => w - @view.shot_pad_before - @view.shot_pad_after
        // 隠れて幅 0 の範囲は断られる
        Err(_) => 0
      }
    }
    assert_eq(width(0, split) + width(split + 1, n - 1), width(0, n - 1))
  }
}

///|
test "shot の口の本文と返事: JSON の往復" {
  let reqs : Array[@view.ShotRequest] = [
    { sheet: Some("S"), range: Some("A1:B2"), scale: 2, },
    { sheet: None, range: None, scale: 1, },
  ]
  for r in reqs {
    assert_eq(@view.ShotRequest::of_json(r.to_json()), Ok(r))
  }
  // null は省いたのと同じ
  assert_eq(
    @view.ShotRequest::of_json({ "scale": 1, "sheet": null, "range": null }),
    Ok({ sheet: None, range: None, scale: 1, }),
  )
  let spec : @view.ShotSpec = {
    id: "ab",
    sheet: "シート",
    range: "A1:C3",
    width: 10,
    height: 20,
    scale: 2,
  }
  assert_eq(@view.ShotSpec::of_json(spec.to_json()), Ok(spec))
  for o in [@view.ShotOutcome::Png("iVBO"), Failed("理由")] {
    assert_eq(@view.ShotOutcome::of_json(o.to_json()), Ok(o))
  }
  for
    p in [
      @view.ShotPoll::Pending,
      Gone,
      Finished(Png("iVBO")),
      Finished(Failed("理由")),
    ] {
    assert_eq(@view.ShotPoll::of_json(p.to_json()), Ok(p))
  }
}

///|
test "shot の口の本文と返事: 読めない JSON は Err" {
  let bad : Array[(String, Result[Unit, String])] = [
    (
      "scale が文字",
      @view.ShotRequest::of_json({ "scale": "2" }).map(_ => ()),
    ),
    (
      "sheet が数",
      @view.ShotRequest::of_json({ "scale": 2, "sheet": 1 }).map(_ => ()),
    ),
    (
      "spec の欄が欠ける",
      @view.ShotSpec::of_json({ "id": "a" }).map(_ => ()),
    ),
    (
      "png と error の両方",
      @view.ShotOutcome::of_json({ "png": "a", "error": "b" }).map(_ => ()),
    ),
    ("どちらも無い", @view.ShotOutcome::of_json({}).map(_ => ())),
    (
      "知らない state",
      @view.ShotPoll::of_json({ "state": "done" }).map(_ => ()),
    ),
  ]
  for c in bad {
    assert_true(c.1 is Err(_), msg=c.0)
  }
}
