///|
fn item(body : @drawing.Body) -> @drawing.Item {
  { id: None, name: "", descr: "", anchor: None, box: None, rot: 0, body, }
}

///|
fn shape(media? : String) -> @drawing.Body {
  Shape(geom=None, text="", fill=None, line=None, media~)
}

///|
test "counts: 種類ごとに数え、グループは自分も子も数える" {
  let end : @drawing.End = { shape: None, site: None, at: None, }
  let line : @drawing.Body = Connector(
    geom=None,
    start=end,
    end~,
    arrow=NoArrow,
    line=None,
  )
  let cases : Array[(String, Array[@drawing.Item], @drawing.Counts)] = [
    (
      "空",
      [],
      { shapes: 0, connectors: 0, pictures: 0, groups: 0, charts: 0, other: 0, },
    ),
    (
      "入れ子のグループ",
      [
        item(
          Group(children=[item(shape()), item(Group(children=[item(line)]))]),
        ),
      ],
      { shapes: 1, connectors: 1, pictures: 0, groups: 2, charts: 0, other: 0, },
    ),
    (
      "画像、グラフ、ほかの graphicFrame",
      [
        item(Picture(media=None)),
        item(Chart(title=None)),
        item(Graphic(uri="u")),
      ],
      { shapes: 0, connectors: 0, pictures: 1, groups: 0, charts: 1, other: 1, },
    ),
  ]
  for c in cases {
    assert_eq(({ items: c.1, } : @drawing.SheetDrawing).counts(), c.2, msg=c.0)
  }
}

///|
test "media: 使う画像の部品を、重ねずに出てきた順で並べる" {
  let d : @drawing.SheetDrawing = {
    items: [
      item(Picture(media=Some("xl/media/b.png"))),
      item(shape(media="xl/media/b.png")),
      item(Group(children=[item(Picture(media=Some("xl/media/a.png")))])),
      item(Picture(media=None)),
      item(shape()),
    ],
  }
  assert_eq(d.media(), ["xl/media/b.png", "xl/media/a.png"])
}

///|
test "in_group: 子の座標の位置と大きさを、グループの外の座標にする" {
  let b = (x : Int64, y : Int64, w : Int64, h : Int64) => {
    ({ x, y, w, h, } : @drawing.Box)
  }
  // (名前, 子, グループの off と ext, chOff と chExt, 答え)
  let cases : Array[
    (String, @drawing.Box, @drawing.Box, @drawing.Box, @drawing.Box?),
  ] = [
    (
      "恒等",
      b(5, 6, 7, 8),
      b(0, 0, 10, 10),
      b(0, 0, 10, 10),
      Some(b(5, 6, 7, 8)),
    ),
    (
      "ずらすだけ",
      b(5, 6, 7, 8),
      b(100, 200, 10, 10),
      b(0, 0, 10, 10),
      Some(b(105, 206, 7, 8)),
    ),
    (
      "2 倍に広げてずらす",
      b(15, 16, 7, 8),
      b(100, 200, 40, 40),
      b(10, 10, 20, 20),
      Some(b(110, 212, 14, 16)),
    ),
    // 1/3 の倍率: 1 * 10 / 3 = 3.33 は 3、2 * 10 / 3 = 6.67 は 7
    (
      "割り切れない座標は一番近い整数",
      b(1, 2, 1, 2),
      b(0, 0, 10, 10),
      b(0, 0, 3, 3),
      Some(b(3, 7, 3, 7)),
    ),
    (
      "子の座標の幅が 0",
      b(1, 1, 1, 1),
      b(0, 0, 10, 10),
      b(0, 0, 0, 10),
      None,
    ),
    (
      "子の座標の高さが 0",
      b(1, 1, 1, 1),
      b(0, 0, 10, 10),
      b(0, 0, 10, 0),
      None,
    ),
  ]
  for c in cases {
    assert_eq(c.1.in_group(group=c.2, space=c.3), c.4, msg=c.0)
  }
}

///|
test "in_group: 恒等の変換は子を変えず、2 段のグループは 1 段に合わせた変換と同じ" {
  let rand = @random.Rand()
  let n = (lo : Int32, hi : Int32) => (lo + rand.int(limit=hi - lo)).to_int64()
  for _ in 0..<200 {
    let child : @drawing.Box = {
      x: n(-1000, 1000),
      y: n(-1000, 1000),
      w: n(0, 1000),
      h: n(0, 1000),
    }
    let space : @drawing.Box = {
      x: n(-500, 500),
      y: n(-500, 500),
      w: n(1, 50),
      h: n(1, 50),
    }
    assert_eq(child.in_group(group=space, space~), Some(child))
    // 割り切れる倍率（整数倍）だけで作る。内は space を k 倍に広げて置き、外はそれを m 倍に広げて置く
    let (k, m) = (n(1, 5), n(1, 5))
    let inner : @drawing.Box = {
      x: n(-500, 500),
      y: n(-500, 500),
      w: space.w * k,
      h: space.h * k,
    }
    let outer_space : @drawing.Box = {
      x: n(-500, 500),
      y: n(-500, 500),
      w: inner.w,
      h: inner.h,
    }
    let outer : @drawing.Box = {
      x: n(-500, 500),
      y: n(-500, 500),
      w: inner.w * m,
      h: inner.h * m,
    }
    let twice = child
      .in_group(group=inner, space~)
      .bind(b => b.in_group(group=outer, space=outer_space))
    // 1 段に合わせた変換: 子の座標の space を、外の座標の (inner を外へ写した box) に写す
    let merged = inner.in_group(group=outer, space=outer_space).unwrap()
    assert_eq(twice, child.in_group(group=merged, space~))
  }
}

///|
test "ends: 線の始点と終点を、反転と回転から決める" {
  let box : @drawing.Box = { x: 100L, y: 200L, w: 300L, h: 400L, }
  // (名前, flipH, flipV, rot, 始点, 終点)
  let cases : Array[(String, Bool, Bool, Int32, (Int64, Int64), (Int64, Int64))] = [
    ("そのまま", false, false, 0, (100L, 200L), (400L, 600L)),
    ("左右の反転", true, false, 0, (400L, 200L), (100L, 600L)),
    ("上下の反転", false, true, 0, (100L, 600L), (400L, 200L)),
    ("両方", true, true, 0, (400L, 600L), (100L, 200L)),
    // 中心は (250, 400)。時計回りの 90 度で (dx, dy) は (-dy, dx) へ
    ("90 度", false, false, 5400000, (450L, 250L), (50L, 550L)),
    ("180 度", false, false, 10800000, (400L, 600L), (100L, 200L)),
    (
      "270 度と左右の反転",
      true,
      false,
      16200000,
      (50L, 250L),
      (450L, 550L),
    ),
    (
      "360 度は回さない",
      false,
      false,
      21600000,
      (100L, 200L),
      (400L, 600L),
    ),
  ]
  for c in cases {
    assert_eq(box.ends(flip_h=c.1, flip_v=c.2, rot=c.3), (c.4, c.5), msg=c.0)
  }
}
