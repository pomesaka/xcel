///|
fn g_item(
  id : Int32,
  box : @drawing.Box?,
  body : @drawing.Body,
  rot~ : Int32 = 0,
) -> @drawing.Item {
  { id: Some(id), name: "n\{id}", descr: "", anchor: None, box, rot, body, }
}

///|
fn g_box(x : Int64, y : Int64, w : Int64, h : Int64) -> @drawing.Box? {
  Some({ x, y, w, h, })
}

///|
fn g_shape(
  id : Int32,
  box : @drawing.Box?,
  text~ : String = "",
) -> @drawing.Item {
  g_item(
    id,
    box,
    Shape(geom=Some("rect"), text~, fill=None, line=None, media=None),
  )
}

///|
fn g_pic(id : Int32, box : @drawing.Box?) -> @drawing.Item {
  g_item(id, box, Picture(media=Some("xl/media/image\{id}.png")))
}

///|
/// (x0, y0) から (x1, y1) への線。結ばない。
fn g_line(
  id : Int32,
  from : (Int64, Int64),
  to : (Int64, Int64),
  arrow~ : @drawing.Arrow = NoArrow,
  glue~ : (Int32?, Int32?) = (None, None),
) -> @drawing.Item {
  g_item(
    id,
    None,
    Connector(
      geom=Some("line"),
      start={ shape: glue.0, site: glue.0.map(_ => 0), at: Some(from), },
      end={ shape: glue.1, site: glue.1.map(_ => 0), at: Some(to), },
      arrow~,
      line=None,
    ),
  )
}

///|
test "graph: 枠の中のアイコンから折れ線で別のアイコンへ。経路は 1 本、矢じりは to、端の候補はアイコンが先、見出しは下の文字" {
  let pt = @drawing.EMU_PER_PT
  let d : @drawing.SheetDrawing = {
    items: [
      // 枠（VPC）。中にアイコン 2 つ
      g_shape(1, g_box(0L, 0L, 1000L * pt, 600L * pt), text="VPC"),
      g_pic(2, g_box(100L * pt, 100L * pt, 40L * pt, 40L * pt)),
      g_shape(3, g_box(95L * pt, 145L * pt, 50L * pt, 15L * pt), text="Web"),
      g_pic(4, g_box(500L * pt, 300L * pt, 40L * pt, 40L * pt)),
      g_shape(5, g_box(495L * pt, 345L * pt, 50L * pt, 15L * pt), text="DB"),
      // アイコン 2 の右の辺から、右、下、右と折れて、アイコン 4 の左の辺へ。継ぎ目は少しずれる
      g_line(10, (140L * pt, 120L * pt), (300L * pt, 120L * pt)),
      g_line(11, (300L * pt, 120L * pt + 3000L), (300L * pt, 320L * pt)),
      g_line(12, (300L * pt, 320L * pt), (500L * pt, 320L * pt), arrow=AtEnd),
    ],
  }
  let g = d.graph()
  guard g.edges is [e] else {
    fail("経路が 1 本でない: \{g.edges.length()}")
  }
  assert_eq(e.segments, [Some(10), Some(11), Some(12)])
  assert_eq(e.arrow, AtTo)
  assert_eq(e.inner_arrows, 0)
  assert_eq(e.gaps, [3000L, 0L])
  // 枠の辺は 24 pt より遠いので候補に入らない
  assert_eq(e.from.candidates.map(c => c.id), [2])
  assert_eq(e.to.candidates.map(c => c.id), [4])
  assert_eq(e.from.candidates[0], {
    id: 2,
    distance: 0L,
    inside: true,
    marker: false,
  })
  assert_eq(g.junctions, [])
  guard g.nodes.search_by(n => n.item.id == Some(2)) is Some(i) else {
    fail("無い")
  }
  guard g.nodes[i].labels is Some(labels) else { fail("見出しが無い") }
  assert_eq(labels.map(l => (l.text, l.side)), [("Web", Below)])
  // 枠（VPC）の文字は、アイコンを囲むので近いと言わない
  assert_eq(g.nodes[0].labels, None)
}

///|
/// 遠く離して置くときの間隔。候補の半径より十分大きい。
let far : Int64 = @drawing.CANDIDATE_RADIUS * 10L

///|
fn g_edges(items : Array[@drawing.Item]) -> Array[@drawing.Edge] {
  ({ items, } : @drawing.SheetDrawing).graph().edges
}

///|
fn seg_ids(edges : Array[@drawing.Edge]) -> Array[Array[Int32?]] {
  edges.map(e => e.segments)
}

///|
test "graph: nodes はつなぎ線でない図を部品の順に、グループの後に子を並べ、parents は外から内" {
  let inner : @drawing.Item = {
    id: None,
    name: "inner",
    descr: "",
    anchor: None,
    box: None,
    rot: 0,
    body: Group(children=[
      g_shape(3, g_box(0L, 0L, 10L, 10L)),
      g_line(4, (0L, 0L), (1L, 1L)),
    ]),
  }
  let painted = g_item(
    5,
    g_box(0L, 0L, 1L, 1L),
    Shape(
      geom=None,
      text="",
      fill=None,
      line=None,
      media=Some("xl/media/p.png"),
    ),
  )
  let items = [
    g_item(10, None, Group(children=[inner])),
    g_pic(2, g_box(0L, 0L, 1L, 1L)),
    painted,
    g_item(6, None, Chart(title=None)),
    g_item(7, None, Graphic(uri="u")),
  ]
  let nodes = ({ items, } : @drawing.SheetDrawing).graph().nodes
  // 図は部品の値のまま（item）。グループの中のつなぎ線（4）は入らない
  assert_eq(nodes.map(n => (n.item.id, n.parents)), [
    (Some(10), []),
    (None, [Some(10)]),
    (Some(3), [Some(10), None]),
    (Some(2), []),
    (Some(5), []),
    (Some(6), []),
    (Some(7), []),
  ])
  assert_eq(nodes[3].item, items[1])
}

///|
test "graph: 結んでいない端どうしが JOIN_TOLERANCE 以内ならつなぎ、gaps に離れを入れる。結んだ端はつながない" {
  let t = @drawing.JOIN_TOLERANCE
  let cases : Array[
    (String, Array[@drawing.Item], Array[Array[Int32?]], Array[Array[Int64]]),
  ] = [
    (
      "離れ 0",
      [g_line(1, (0L, 0L), (far, 0L)), g_line(2, (far, 0L), (far, far))],
      [[Some(1), Some(2)]],
      [[0L]],
    ),
    (
      "離れが許し幅ちょうど",
      [g_line(1, (0L, 0L), (far, 0L)), g_line(2, (far, t), (far, far))],
      [[Some(1), Some(2)]],
      [[t]],
    ),
    (
      "許し幅を 1 超える",
      [g_line(1, (0L, 0L), (far, 0L)), g_line(2, (far, t + 1L), (far, far))],
      [[Some(1)], [Some(2)]],
      [[], []],
    ),
    // 3:4:5 の斜めの離れ。ユークリッドで測る
    (
      "斜めの離れ",
      [
        g_line(1, (0L, 0L), (far, 0L)),
        g_line(2, (far + t / 5L * 3L, t / 5L * 4L), (far, far)),
      ],
      [[Some(1), Some(2)]],
      [[t / 5L * 5L]],
    ),
    (
      "丸め",
      [g_line(1, (0L, 0L), (far, 0L)), g_line(2, (far + 1L, 1L), (far, far))],
      [[Some(1), Some(2)]],
      [[1L]],
    ),
    (
      "結んだ端と結んでいない端",
      [
        g_line(1, (0L, 0L), (far, 0L), glue=(None, Some(9))),
        g_line(2, (far, 0L), (far, far)),
      ],
      [[Some(1)], [Some(2)]],
      [[], []],
    ),
    (
      "結んだ端どうし",
      [
        g_line(1, (0L, 0L), (far, 0L), glue=(None, Some(9))),
        g_line(2, (far, 0L), (far, far), glue=(Some(9), None)),
      ],
      [[Some(1)], [Some(2)]],
      [[], []],
    ),
    // 許し幅より短い線分の両端と、別の 1 本の端が集まる: 線分は 2 本なので junction にせず、つながない
    (
      "短い線分",
      [g_line(1, (0L, 0L), (far, 0L)), g_line(2, (far, 0L), (far + t / 2L, 0L))],
      [[Some(1)], [Some(2)]],
      [[], []],
    ),
  ]
  for c in cases {
    let g = ({ items: c.1, } : @drawing.SheetDrawing).graph()
    assert_eq(seg_ids(g.edges), c.2, msg=c.0)
    assert_eq(g.edges.map(e => e.gaps), c.3, msg=c.0)
    assert_eq(g.junctions, [], msg=c.0)
  }
}

///|
test "graph: 3 本以上の線分の端が集まる点は junction で、経路はそこで切れ、端が junction の番号を持つ。まとまりは推移的" {
  let t = @drawing.JOIN_TOLERANCE
  // T 字
  let g = (
    {
      items: [
        g_line(1, (0L, 0L), (far, 0L)),
        g_line(2, (far, 0L), (far * 2L, 0L)),
        g_line(3, (far, 0L), (far, far)),
      ],
    } : @drawing.SheetDrawing).graph()
  assert_eq(seg_ids(g.edges), [[Some(1)], [Some(2)], [Some(3)]])
  assert_eq(g.junctions, [
    { at: (far, 0L), segments: [Some(1), Some(2), Some(3)], },
  ])
  assert_eq(g.edges.map(e => (e.from.junction, e.to.junction)), [
    (None, Some(0)),
    (Some(0), None),
    (Some(0), None),
  ])
  // 鎖: 1 と 2 は t、2 と 3 も t、1 と 3 は 2t 離れても、近い端をたどって 1 つのまとまり
  let g = (
    {
      items: [
        g_line(1, (0L, 0L), (far, 0L)),
        g_line(2, (far + t, 0L), (far * 2L, 0L)),
        g_line(3, (far + t * 2L, 0L), (far * 3L, far)),
      ],
    } : @drawing.SheetDrawing).graph()
  assert_eq(g.junctions.length(), 1)
  assert_eq(g.junctions[0].at, (far, 0L))
  // 2 つの junction を 1 本で結ぶ
  let g = (
    {
      items: [
        g_line(1, (0L, 0L), (0L, far)),
        g_line(2, (0L, 0L), (far, 0L)),
        g_line(3, (0L, 0L), (-far, 0L)),
        g_line(4, (0L, far), (far, far)),
        g_line(5, (0L, far), (-far, far)),
      ],
    } : @drawing.SheetDrawing).graph()
  assert_eq(g.junctions.length(), 2)
  guard g.edges.search_by(e => e.segments == [Some(1)]) is Some(i) else {
    fail("1 の経路が無い")
  }
  assert_eq(
    (g.edges[i].from.junction, g.edges[i].to.junction),
    (Some(0), Some(1)),
  )
}

///|
test "graph: 端の点の片方でも無い線分はつながず 1 本の経路にし、結んだ端は glued と距離 0 の候補を持つ" {
  let half = g_item(
    2,
    None,
    Connector(
      geom=None,
      start={ shape: None, site: None, at: Some((far, 0L)), },
      end={ shape: Some(7), site: Some(1), at: None, },
      arrow=NoArrow,
      line=None,
    ),
  )
  let edges = g_edges([g_line(1, (0L, 0L), (far, 0L)), half])
  assert_eq(seg_ids(edges), [[Some(1)], [Some(2)]])
  assert_eq(edges[1].to.at, None)
  assert_eq(edges[1].to.glued, Some(7))
  assert_eq(edges[1].to.candidates, [
    { id: 7, distance: 0L, inside: true, marker: false, },
  ])
}

///|
test "graph: 経路の向きと矢じり。片方の端だけなら to、両端は both、継ぎ目の矢じりは inner_arrows" {
  let t = @drawing.JOIN_TOLERANCE
  let path = (a1 : @drawing.Arrow, a2 : @drawing.Arrow, a3 : @drawing.Arrow) => {
    [
      g_line(1, (0L, 0L), (far, 0L), arrow=a1),
      g_line(2, (far, 0L), (far, far), arrow=a2),
      g_line(3, (far, far + t), (far * 2L, far), arrow=a3),
    ]
  }
  let cases : Array[
    (
      String,
      Array[@drawing.Item],
      Array[Int32?],
      @drawing.PathArrow,
      Int32,
      Array[Int64],
    ),
  ] = [
    (
      "最後の線分の終点",
      path(NoArrow, NoArrow, AtEnd),
      [Some(1), Some(2), Some(3)],
      AtTo,
      0,
      [0L, t],
    ),
    (
      "最初の線分の始点は向きを返す",
      path(AtStart, NoArrow, NoArrow),
      [Some(3), Some(2), Some(1)],
      AtTo,
      0,
      [t, 0L],
    ),
    (
      "両端",
      path(AtStart, NoArrow, AtEnd),
      [Some(1), Some(2), Some(3)],
      BothEnds,
      0,
      [0L, t],
    ),
    (
      "無し",
      path(NoArrow, NoArrow, NoArrow),
      [Some(1), Some(2), Some(3)],
      NoHead,
      0,
      [0L, t],
    ),
    (
      "継ぎ目にだけ",
      path(AtEnd, NoArrow, NoArrow),
      [Some(1), Some(2), Some(3)],
      NoHead,
      1,
      [0L, t],
    ),
    (
      "継ぎ目の両側の Both",
      path(NoArrow, Both, NoArrow),
      [Some(1), Some(2), Some(3)],
      NoHead,
      2,
      [0L, t],
    ),
    // 部品の順を入れ替えても、向きは部品の順で一番前の線分（1）の向き
    (
      "並びの入れ替え",
      [
        g_line(3, (far * 2L, far), (far, far + t)),
        g_line(1, (0L, 0L), (far, 0L)),
        g_line(2, (far, far), (far, 0L)),
      ],
      [Some(3), Some(2), Some(1)],
      NoHead,
      0,
      [t, 0L],
    ),
  ]
  for c in cases {
    guard g_edges(c.1) is [e] else { fail(c.0) }
    assert_eq(
      (e.segments, e.arrow, e.inner_arrows, e.gaps),
      (c.2, c.3, c.4, c.5),
      msg=c.0,
    )
  }
}

///|
test "graph: 輪は部品の順で最初の線分の始点で切り、from と to が同じ点。edges は最初の線分の部品の順" {
  let items = [
    g_line(7, (far, 0L), (far, far)),
    g_line(5, (0L, 0L), (far, 0L)),
    g_line(6, (far, far), (0L, 0L)),
    // 輪より部品の順が後ろの、離れた線分
    g_line(8, (far * 5L, 0L), (far * 6L, 0L)),
  ]
  let edges = g_edges(items)
  assert_eq(seg_ids(edges), [[Some(7), Some(6), Some(5)], [Some(8)]])
  assert_eq(edges[0].from.at, Some((far, 0L)))
  assert_eq(edges[0].to.at, Some((far, 0L)))
}

///|
test "graph: 端の候補は、外なら箱まで、中なら一番近い辺までの距離で、半径と数で絞り、結んだ図を先頭に置く" {
  let r = @drawing.CANDIDATE_RADIUS
  let limit = @drawing.CANDIDATE_LIMIT
  let line_to = (p : (Int64, Int64)) => g_line(99, (-far * 3L, -far * 3L), p)
  let cands = (items : Array[@drawing.Item], p : (Int64, Int64)) => {
    guard g_edges([..items, line_to(p)]) is [e] else {
      fail("経路が 1 本でない")
    }
    e.to.candidates
  }
  let unit = r / 4L
  let sq = g_shape(1, g_box(0L, 0L, unit * 2L, unit * 2L))
  let cases : Array[(String, (Int64, Int64), Array[@drawing.Candidate])] = [
    (
      "外の正面",
      (-unit, unit),
      [{ id: 1, distance: unit, inside: false, marker: false, }],
    ),
    (
      "外の角の斜め",
      (-unit / 5L * 3L, -unit / 5L * 4L),
      [{ id: 1, distance: unit / 5L * 5L, inside: false, marker: false, }],
    ),
    (
      "辺の上",
      (0L, unit),
      [{ id: 1, distance: 0L, inside: true, marker: false, }],
    ),
    (
      "中",
      (unit / 2L, unit),
      [{ id: 1, distance: unit / 2L, inside: true, marker: false, }],
    ),
    (
      "半径ちょうど",
      (-r, unit),
      [{ id: 1, distance: r, inside: false, marker: false, }],
    ),
    ("半径を 1 超える", (-r - 1L, unit), []),
  ]
  for c in cases {
    assert_eq(cands([sq], c.1), c.2, msg=c.0)
  }
  // グループ、id の無い図、box の無い図は入らない。画像とグラフは入る
  let others = [
    g_item(10, g_box(0L, 0L, 10L, 10L), Group(children=[])),
    { ..g_shape(0, g_box(0L, 0L, 10L, 10L)), id: None, },
    g_shape(11, None),
    g_pic(12, g_box(0L, 0L, 10L, 10L)),
    g_item(13, g_box(0L, 0L, 10L, 10L), Chart(title=None)),
  ]
  assert_eq(cands(others, (0L, 0L)).map(c => c.id), [12, 13])
  // 横長の箱を 90 度回すと縦長になる。回す前の箱の外で、回した箱の中
  let wide = g_item(
    1,
    g_box(0L, unit * 4L, unit * 10L, unit * 2L),
    Shape(geom=None, text="", fill=None, line=None, media=None),
    rot=5400000,
  )
  assert_eq(cands([wide], (unit * 5L, unit)), [
    { id: 1, distance: unit, inside: true, marker: false, },
  ])
  // 数: 違う距離で limit + 1 個なら近い順に limit 個。同じ距離なら部品の順
  let row = Array::makei(limit + 1, i => {
    g_shape(20 + i, g_box(unit * (i + 1).to_int64(), 0L, 1L, 1L))
  })
  assert_eq(
    cands(row.rev(), (0L, 0L)).map(c => c.id),
    Array::makei(limit, i => 20 + i),
  )
  let same = Array::makei(limit + 1, i => {
    g_shape(20 + i, g_box(unit, 0L, 1L, 1L))
  })
  assert_eq(
    cands(same, (0L, 0L)).map(c => c.id),
    Array::makei(limit, i => 20 + i),
  )
  // 結んだ図は、もっと近い図があっても先頭。幾何で範囲にあっても 2 回並ばない
  let glued = (items : Array[@drawing.Item]) => {
    guard g_edges(
        [
          ..items,
          g_line(
            99,
            (far * 3L, far * 3L),
            (0L, 0L),
            glue=(None, Some(20 + limit)),
          ),
        ],
      )
      is [e] else {
      fail("経路が 1 本でない")
    }
    e.to
  }
  let e = glued(row)
  assert_eq(e.glued, Some(20 + limit))
  assert_eq(
    e.candidates.map(c => c.id),
    [20 + limit, ..Array::makei(limit - 1, i => 20 + i)],
  )
  // 結んだ図も、測れれば実際の距離（図を動かして線が追いついていなくても 0 と言わない）
  assert_eq(e.candidates[0], {
    id: 20 + limit,
    distance: r,
    inside: false,
    marker: false,
  })
}

///|
test "graph: 見出しは画像と文字の無い図形に付き、文字のある図形を距離、向き、同じグループで並べる" {
  let r = @drawing.CANDIDATE_RADIUS
  let limit = @drawing.CANDIDATE_LIMIT
  let u = r / 4L
  let icon = (id : Int32) => g_pic(id, g_box(u * 10L, u * 10L, u * 2L, u * 2L))
  let labels_of = (items : Array[@drawing.Item], id : Int32) => {
    let nodes = ({ items, } : @drawing.SheetDrawing).graph().nodes
    guard nodes.search_by(n => n.item.id == Some(id)) is Some(i) else {
      fail("無い")
    }
    nodes[i].labels
  }
  let text = (
    id : Int32,
    x : Int64,
    y : Int64,
    w : Int64,
    h : Int64,
    s : String,
  ) => g_shape(id, g_box(x, y, w, h), text=s)
  // 付く図と付かない図
  let items = [
    icon(1),
    g_shape(2, g_box(0L, 0L, 1L, 1L), text=" \n"),
    g_shape(3, g_box(0L, 0L, 1L, 1L), text="A"),
    g_item(4, g_box(0L, 0L, 1L, 1L), Chart(title=None)),
  ]
  assert_true(labels_of(items, 1) is Some(_))
  assert_true(labels_of(items, 2) is Some(_))
  assert_eq(labels_of(items, 3), None)
  assert_eq(labels_of(items, 4), None)
  // 距離と向き。図の箱は (10u, 10u)-(12u, 12u)
  let cases : Array[(String, @drawing.Item, Int64, @drawing.Side)] = [
    ("下", text(5, u * 10L, u * 13L, u * 2L, u, "x"), u, Below),
    ("上", text(5, u * 10L, u * 8L, u * 2L, u, "x"), u, Above),
    ("左", text(5, u * 8L, u * 10L, u, u * 2L, "x"), u, Left),
    ("右", text(5, u * 13L, u * 10L, u, u * 2L, "x"), u, Right),
    ("重なる", text(5, u * 11L, u * 11L, u * 2L, u * 2L, "x"), 0L, Over),
    ("辺が接する", text(5, u * 10L, u * 12L, u * 2L, u, "x"), 0L, Below),
    (
      "斜めで縦と横の離れが同じ",
      text(5, u * 13L, u * 13L, u, u, "x"),
      (u.to_double() * 2.0.sqrt()).round().to_int64(),
      Below,
    ),
    (
      "図を囲む枠は一番近い辺まで",
      text(5, u * 9L, u * 7L, u * 10L, u * 10L, "VPC"),
      u,
      Over,
    ),
    (
      "半径ちょうど",
      text(5, u * 10L, u * 12L + r, u * 2L, u, "x"),
      r,
      Below,
    ),
  ]
  for c in cases {
    guard labels_of([icon(1), c.1], 1) is Some([l]) else { fail(c.0) }
    assert_eq((l.distance, l.side), (c.2, c.3), msg=c.0)
  }
  assert_eq(
    labels_of([icon(1), text(5, u * 10L, u * 12L + r + 1L, u * 2L, u, "x")], 1),
    Some([]),
  )
  // 文字の無い図形と画像は見出しにならない
  assert_eq(
    labels_of(
      [
        icon(1),
        g_shape(6, g_box(u * 10L, u * 13L, u, u)),
        g_pic(7, g_box(u * 10L, u * 13L, u, u)),
      ],
      1,
    ),
    Some([]),
  )
  // 数: limit + 1 個を違う距離で
  let many = Array::makei(limit + 1, i => {
    text(20 + i, u * 10L, u * 12L + u * i.to_int64(), u, 1L, "x")
  })
  guard labels_of([icon(1), ..many.rev()], 1) is Some(ls) else {
    fail("無い")
  }
  assert_eq(ls.map(l => l.id), Array::makei(limit, i => 20 + i))
  // same_group
  let group = (id : Int32?, children : Array[@drawing.Item]) => {
    (
      {
        id,
        name: "",
        descr: "",
        anchor: None,
        box: None,
        rot: 0,
        body: Group(children~),
      } : @drawing.Item)
  }
  let below = text(5, u * 10L, u * 13L, u * 2L, u, "x")
  let same = (items : Array[@drawing.Item]) => {
    guard labels_of(items, 1) is Some([l]) else { fail("1 つでない") }
    l.same_group
  }
  assert_eq(same([group(Some(30), [icon(1), below])]), true)
  assert_eq(same([group(Some(30), [icon(1)]), below]), false)
  assert_eq(same([icon(1), below]), false)
  assert_eq(
    same([
      group(Some(30), [group(Some(31), [icon(1)]), group(Some(32), [below])]),
    ]),
    false,
  )
}

///|
test "graph: 枠の辺に乗る線は、枠とアイコンの両方が候補に並び、inside と box で見分けられる" {
  let pt = @drawing.EMU_PER_PT
  let items = [
    g_shape(1, g_box(0L, 0L, 1000L * pt, 600L * pt), text="VPC"),
    // 枠の左の辺に半分かかるアイコン
    g_pic(2, g_box(-20L * pt, 100L * pt, 40L * pt, 40L * pt)),
    g_shape(3, g_box(-2000L * pt, 100L * pt, 40L * pt, 40L * pt), text="外"),
    g_line(10, (-1960L * pt, 120L * pt), (0L, 120L * pt), arrow=AtEnd),
  ]
  guard g_edges(items) is [e] else { fail("経路が 1 本でない") }
  assert_eq(e.to.candidates, [
    { id: 1, distance: 0L, inside: true, marker: false, },
    { id: 2, distance: 20L * pt, inside: true, marker: false, },
  ])
  assert_eq(e.from.candidates, [
    { id: 3, distance: 0L, inside: true, marker: false, },
  ])
}

///|
test "graph: 線分の並びと向きを入れ替えても、経路の線分の組、junction の線分の組、矢じりの数は変わらない" {
  let t = @drawing.JOIN_TOLERANCE
  let step = t * 4L
  let rand = @random.Rand()
  for _ in 0..<200 {
    // 4×4 の格子の点を端にした線分。端を許し幅の中でずらす
    let n = rand.int(limit=12) + 1
    let base : Array[
      (Int32, (Int64, Int64), (Int64, Int64), @drawing.Arrow, (Int32?, Int32?)),
    ] = []
    let jitter = () => (rand.int64(limit=t / 2L), rand.int64(limit=t / 2L))
    for i in 0..<n {
      let p = (rand.int64(limit=4L) * step, rand.int64(limit=4L) * step)
      let q = (rand.int64(limit=4L) * step, rand.int64(limit=4L) * step)
      let (j1, j2) = (jitter(), jitter())
      let arrow : @drawing.Arrow = match rand.int(limit=4) {
        0 => NoArrow
        1 => AtStart
        2 => AtEnd
        _ => Both
      }
      let glue = if rand.int(limit=8) == 0 {
        (Some(99), None)
      } else {
        (None, None)
      }
      base.push(
        (i + 1, (p.0 + j1.0, p.1 + j1.1), (q.0 + j2.0, q.1 + j2.1), arrow, glue),
      )
    }
    let build = (
      segs : Array[
        (
          Int32,
          (Int64, Int64),
          (Int64, Int64),
          @drawing.Arrow,
          (Int32?, Int32?),
        ),
      ],
    ) => {
      (
        { items: segs.map(s => g_line(s.0, s.1, s.2, arrow=s.3, glue=s.4)), } :
        @drawing.SheetDrawing).graph()
    }
    let shape_of = (g : @drawing.Graph) => {
      let sets = g.edges.map(e => {
        let ids = e.segments.map(i => i.unwrap())
        ids.sort()
        ids
      })
      sets.sort_by((a, b) => a.compare(b))
      let js = g.junctions.map(j => {
        let ids = j.segments.map(i => i.unwrap())
        ids.sort()
        ids
      })
      js.sort_by((a, b) => a.compare(b))
      let heads = g.edges.fold(init=0, (acc, e) => {
        acc +
        e.inner_arrows +
        (match e.arrow {
          NoHead => 0
          AtTo => 1
          BothEnds => 2
        })
      })
      (sets, js, heads)
    }
    let want = shape_of(build(base))
    // 並びを混ぜ、半分の線分の向きを返す（始点と終点、矢じり、結び目を入れ替える）
    let mixed = base.copy()
    rand.shuffle(mixed.length(), (i, j) => {
      let x = mixed[i]
      mixed[i] = mixed[j]
      mixed[j] = x
    })
    let mixed = mixed.map(s => {
      if rand.int(limit=2) == 0 {
        s
      } else {
        let arrow : @drawing.Arrow = match s.3 {
          AtStart => AtEnd
          AtEnd => AtStart
          a => a
        }
        (s.0, s.2, s.1, arrow, (s.4.1, s.4.0))
      }
    })
    let got = shape_of(build(mixed))
    assert_eq(got, want)
    // どの線分もちょうど 1 つの経路に入る
    let all = got.0.fold(init=[], (acc : Array[Int32], s) => [..acc, ..s])
    all.sort()
    assert_eq(all, Array::makei(n, i => i + 1))
  }
}

///|
test "graph: 手順の番号らしい図形は、並びを変えずに marker を付ける（端の候補と見出しの候補）" {
  let pt = @drawing.EMU_PER_PT
  let items = [
    // アイコンと、その左上に重なる番号の丸、下の見出し
    g_pic(1, g_box(100L * pt, 100L * pt, 40L * pt, 40L * pt)),
    g_shape(2, g_box(90L * pt, 90L * pt, 15L * pt, 15L * pt), text="2"),
    g_shape(3, g_box(95L * pt, 145L * pt, 50L * pt, 15L * pt), text="Web"),
    // 番号の丸の中で終わる線。アイコンは 10 pt 離れる
    g_line(10, (0L, 95L * pt), (95L * pt, 95L * pt)),
  ]
  let g = ({ items, } : @drawing.SheetDrawing).graph()
  guard g.edges is [e] else { fail("経路が 1 本でない") }
  assert_eq(e.to.candidates.map(c => (c.id, c.marker)), [(2, true), (1, false)])
  guard g.nodes[0].labels is Some(labels) else { fail("見出しが無い") }
  assert_eq(labels.map(l => (l.text, l.marker)), [("2", true), ("Web", false)])
}

///|
test "graph: 結んだ図の候補にも marker を引く。位置の分からない図も id で引く" {
  let pt = @drawing.EMU_PER_PT
  let cases : Array[(String, @drawing.Item, Bool)] = [
    (
      "位置のある番号",
      g_shape(5, g_box(100L * pt, 0L, 15L * pt, 15L * pt), text="1"),
      true,
    ),
    ("位置の無い番号", g_shape(5, None, text="1"), true),
    (
      "番号でない図形",
      g_shape(5, g_box(100L * pt, 0L, 15L * pt, 15L * pt), text="Web"),
      false,
    ),
  ]
  for c in cases {
    let items = [
      c.1,
      g_line(10, (0L, 0L), (100L * pt, 0L), glue=(None, Some(5))),
    ]
    guard g_edges(items) is [e] else {
      fail("経路が 1 本でない: \{c.0}")
    }
    assert_eq(e.to.glued, Some(5), msg=c.0)
    assert_eq(e.to.candidates[0].id, 5, msg=c.0)
    assert_eq(e.to.candidates[0].marker, c.2, msg=c.0)
  }
}

///|
test "graph: 候補の上限は印の無い候補だけを数え、印の付いた候補は上限の外に並ぶ（端の候補と見出しの候補）" {
  let pt = @drawing.EMU_PER_PT
  let limit = @drawing.CANDIDATE_LIMIT
  // 点 (0, 0) から右へ 2 pt ずつ離れて並ぶ図形。番号は近い方から 2 つおき（0, 2, …）に入れる
  let row = (marks : Array[Bool]) => {
    Array::makei(marks.length(), i => {
      let x = (i.to_int64() * 2L + 1L) * pt
      g_shape(
        i + 1,
        g_box(x, -pt, pt, pt * 2L),
        text=if marks[i] { "\{i + 1}" } else { "名\{i + 1}" },
      )
    })
  }
  // (図の印, 端の候補に並ぶ id)
  let cases : Array[(String, Array[Bool], Array[Int32])] = [
    (
      "印が無ければ上限まで",
      Array::make(limit + 1, false),
      Array::makei(limit, i => i + 1),
    ),
    (
      "先頭の印は数えず、印の無いものが上限になるまで",
      [true, ..Array::make(limit + 1, false)],
      Array::makei(limit + 1, i => i + 1),
    ),
    (
      "印の無いものが上限になった後の印は入れない",
      [..Array::make(limit, false), true, false],
      Array::makei(limit, i => i + 1),
    ),
  ]
  for c in cases {
    let items = [..row(c.1), g_line(99, (-far, 0L), (0L, 0L))]
    guard g_edges(items) is [e] else {
      fail("経路が 1 本でない: \{c.0}")
    }
    assert_eq(e.to.candidates.map(c => c.id), c.2, msg=c.0)
    // 見出しの候補も同じ。点の代わりに、左に置いた 1 pt 角の画像から測る
    let pic = g_pic(100, g_box(-pt, -pt / 2L, pt, pt))
    let nodes = ({ items: [..row(c.1), pic], } : @drawing.SheetDrawing).graph().nodes
    guard nodes.search_by(n => n.item.id == Some(100)) is Some(i) &&
      nodes[i].labels is Some(labels) else {
      fail("見出しが無い: \{c.0}")
    }
    assert_eq(labels.map(l => l.id), c.2, msg=c.0)
  }
}
