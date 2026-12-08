///|
/// 罫線の 1 本の見た目。@view.border_json の辺の [太さ, 線の種類, 色]。
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Hash, Debug)
priv struct Line {
  /// 画面のピクセル（1〜3）
  weight : Int32
  /// 0 実線、1 点線、2 破線、3 一点鎖線、4 二点鎖線、5 二重線
  dash : Int32
  color : String
}

///|
/// セルの罫線の辺 [上, 右, 下, 左]。
priv struct Sides {
  top : Line?
  right : Line?
  bottom : Line?
  left : Line?
}

///|
/// @view.border_json の形を読む。形の合わない辺は線無しにし、4 辺とも無ければ None。
fn parse_sides(j : Json) -> Sides? {
  guard j is Array(a) && a.length() == 4 else { return None }
  let side = fn(x : Json) -> Line? {
    guard x is Array(s) && s is [Number(w, ..), Number(d, ..), String(color)] else {
      return None
    }
    Some({ weight: w.to_int(), dash: d.to_int(), color, })
  }
  let sides = {
    top: side(a[0]),
    right: side(a[1]),
    bottom: side(a[2]),
    left: side(a[3]),
  }
  if sides.top is None &&
    sides.right is None &&
    sides.bottom is None &&
    sides.left is None {
    None
  } else {
    Some(sides)
  }
}

///|
/// 行 [r0, r1) と列 [c0, c1) を描くときの罫線を、見た目ごとの線分（x0, y0, x1, y1 の並び）にまとめる。
/// 範囲の外隣（r0 - 1 行、r1 行、c0 - 1 列、c1 列）のセルの辺も、範囲の縁に重なるので入れる（はみ出す分は描く側が切る）。
/// 結合の中の辺は描かない（Excel と同じく、結合は外周の辺だけ）。大きさ 0 の行と列（非表示）は描かない。
fn border_segments(
  rows : Axis,
  cols : Axis,
  merges : Array[Merge],
  sides_at : (@core.CellRef) -> Sides?,
  r0 : Int32,
  r1 : Int32,
  c0 : Int32,
  c1 : Int32,
  ox : Double,
  oy : Double,
) -> Map[Line, Array[Double]] {
  let out : Map[Line, Array[Double]] = Map([])
  let add = fn(
    line : Line?,
    x0 : Double,
    y0 : Double,
    x1 : Double,
    y1 : Double,
  ) {
    guard line is Some(l) else { return }
    let segs = match out.get(l) {
      Some(s) => s
      None => {
        let s = []
        out.set(l, s)
        s
      }
    }
    segs.push(x0)
    segs.push(y0)
    segs.push(x1)
    segs.push(y1)
  }
  let rmax = @cmp.minimum(r1, rows.count() - 1)
  let cmax = @cmp.minimum(c1, cols.count() - 1)
  for r in @cmp.maximum(r0 - 1, 0)..<=rmax {
    if rows.size(r) <= 0.0 {
      continue
    }
    for c in @cmp.maximum(c0 - 1, 0)..<=cmax {
      if cols.size(c) <= 0.0 {
        continue
      }
      guard sides_at({ row: r, col: c, }) is Some(s) else { continue }
      let (in_top, in_right, in_bottom, in_left) = match
        (if merges.is_empty() { None } else { merge_at(merges, r, c) }) {
        Some(m) => (r > m.r0, c < m.c1, r < m.r1, c > m.c0)
        None => (false, false, false, false)
      }
      let x0 = ox + cols.start(c)
      let x1 = ox + cols.start(c + 1)
      let y0 = oy + rows.start(r)
      let y1 = oy + rows.start(r + 1)
      if !in_top {
        add(s.top, x0, y0, x1, y0)
      }
      if !in_bottom {
        add(s.bottom, x0, y1, x1, y1)
      }
      if !in_left {
        add(s.left, x0, y0, x0, y1)
      }
      if !in_right {
        add(s.right, x1, y0, x1, y1)
      }
    }
  }
  out
}
