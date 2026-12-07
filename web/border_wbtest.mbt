///|
test "parse_sides: 辺ごとに読み、形の合わない辺は線無し、4 辺とも無ければ None" {
  let thin : Line = { weight: 1, dash: 0, color: "#000000", }
  let s = parse_sides(
    @json.parse(
      "[[1,0,\"#000000\"],null,[3,5,\"#ff0000\"],[1,\"x\",\"#000000\"]]",
    ),
  ).unwrap()
  assert_eq(s.top, Some(thin))
  assert_eq(s.right, None)
  assert_eq(s.bottom, Some({ weight: 3, dash: 5, color: "#ff0000", }))
  assert_eq(s.left, None)
  // (本文, 読めるか)
  let cases : Array[(String, Bool)] = [
    ("[null,null,null,null]", false),
    ("[[1,0,\"#000000\"]]", false),
    ("null", false),
  ]
  for c in cases {
    assert_eq(parse_sides(@json.parse(c.0)) is Some(_), c.1, msg=c.0)
  }
}

///|
test "border_segments: 辺の位置、外隣のセル、結合の中と非表示の行列は描かない" {
  let thin : Line = { weight: 1, dash: 0, color: "#000000", }
  let red : Line = { weight: 2, dash: 0, color: "#ff0000", }
  let all = {
    top: Some(thin),
    right: Some(thin),
    bottom: Some(thin),
    left: Some(thin),
  }
  // 10 ピクセルの行と列が 4 本ずつ。列 3 は非表示
  let rows = Axis::new([10.0, 10.0, 10.0, 10.0])
  let cols = Axis::new([10.0, 10.0, 10.0, 0.0])
  // (名前, 罫線のあるセル, 結合, 描く範囲 r0 r1 c0 c1, 期待する線分（見た目ごと）)
  let cases : Array[
    (
      String,
      Array[(Int32, Int32, Sides)],
      Array[Merge],
      (Int32, Int32, Int32, Int32),
      Array[(Line, Array[Double])],
    ),
  ] = [
    (
      "1 つのセルの 4 辺（上、下、左、右の順）",
      [(1, 1, all)],
      [],
      (0, 4, 0, 4),
      [
        (
          thin,
          [
            10.0, 10.0, 20.0, 10.0, 10.0, 20.0, 20.0, 20.0, 10.0, 10.0, 10.0, 20.0,
            20.0, 10.0, 20.0, 20.0,
          ],
        ),
      ],
    ),
    (
      "見た目ごとに分ける",
      [
        (0, 0, { ..all, right: None, bottom: None, left: None, }),
        (0, 1, { top: Some(red), right: None, bottom: None, left: None, }),
      ],
      [],
      (0, 4, 0, 4),
      [(thin, [0.0, 0.0, 10.0, 0.0]), (red, [10.0, 0.0, 20.0, 0.0])],
    ),
    (
      "範囲の左の外隣のセルの右の辺は、範囲の縁に描く",
      [(0, 0, { ..all, top: None, bottom: None, left: None, })],
      [],
      (0, 4, 1, 4),
      [(thin, [10.0, 0.0, 10.0, 10.0])],
    ),
    (
      "範囲から 2 つ離れたセルは描かない",
      [(0, 0, all)],
      [],
      (0, 4, 2, 4),
      [],
    ),
    (
      "結合の中の辺は描かない",
      [(0, 0, all), (0, 1, all)],
      [{ r0: 0, c0: 0, r1: 0, c1: 1, }],
      (0, 4, 0, 4),
      [
        (
          thin,
          [
            0.0, 0.0, 10.0, 0.0, 0.0, 10.0, 10.0, 10.0, 0.0, 0.0, 0.0, 10.0, 10.0,
            0.0, 20.0, 0.0, 10.0, 10.0, 20.0, 10.0, 20.0, 0.0, 20.0, 10.0,
          ],
        ),
      ],
    ),
    (
      "非表示の列のセルは描かない",
      [(0, 3, all)],
      [],
      (0, 4, 0, 4),
      [],
    ),
  ]
  for c in cases {
    let cells = c.1
    let (r0, r1, c0, c1) = c.3
    let got = border_segments(
      rows,
      cols,
      c.2,
      p => {
        for x in cells {
          if x.0 == p.row && x.1 == p.col {
            return Some(x.2)
          }
        }
        None
      },
      r0,
      r1,
      c0,
      c1,
      0.0,
      0.0,
    )
    let want : Map[Line, Array[Double]] = Map([])
    for w in c.4 {
      want.set(w.0, w.1)
    }
    assert_eq(got, want, msg=c.0)
  }
}

///|
test "SheetView::put_chunk: xf の罫線の位置は borders の表の位置で、無いか表の外なら罫線無し" {
  let sv = SheetView::from_json(
    @json.parse("{\"rows\":1,\"cols\":4,\"chunk\":[64,32]}"),
  )
  sv.put_chunk(
    0,
    0,
    @json.parse(
      (
        #|{"xfs":{"1":[null,null,0,1],"2":[null,null,0,0],"3":[null,null,0,null],"4":[null,null,0,9]},
        #| "cells":[[0,2,"x",3,0]],"runs":[[0,0,0,1],[0,1,1,2],[0,3,3,4]],
        #| "borders":[[[1,0,"#000000"],null,null,null],[null,null,[3,5,"#ff0000"],null]]}
      ),
    ),
  )
  let thin : Line = { weight: 1, dash: 0, color: "#000000", }
  let double : Line = { weight: 3, dash: 5, color: "#ff0000", }
  let sides = fn(c : Int32) -> (Line?, Line?)? {
    sv.cell(0, c).bind(d => d.borders).map(s => (s.top, s.bottom))
  }
  assert_eq(sides(0), Some((None, Some(double))))
  assert_eq(sides(1), Some((Some(thin), None)))
  assert_eq(sides(2), None)
  assert_eq(sides(3), None)
}
