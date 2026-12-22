///|
/// 範囲に対する罫線の操作。Excel の罫線のボタン（下罫線、上罫線、左罫線、右罫線、外枠、格子、罫線なし）の写し。
/// 「太い外枠」は Outside を BorderLine::Medium で引く。
/// FIXME: Excel の Thick Box Border が xlsx に medium で書くかは、実機で確かめていない
#derive(Eq, Debug)
pub(all) enum BorderOp {
  /// 範囲の下の縁
  Bottom
  /// 範囲の上の縁
  Top
  /// 範囲の左の縁
  Left
  /// 範囲の右の縁
  Right
  /// 範囲の 4 つの縁（内側の境は変えない）
  Outside
  /// 範囲の縁と内側の境の全部
  All
  /// 範囲の縁と内側の境の全部を消す
  NoBorder
}

///|
/// 操作で引く線の太さ。色は RangeBorder の color が持つ。
#derive(Eq, Debug)
pub(all) enum BorderLine {
  Thin
  Medium
}

///|
pub fn BorderLine::side(self : BorderLine) -> BorderSide {
  match self {
    Thin => { style: Thin, color: None, }
    Medium => { style: Medium, color: None, }
  }
}

///|
/// 範囲に引く罫線。操作、線、色の組。color が None なら自動の色（BorderSide.color の写し）。
/// NoBorder では線と色を使わない。
#derive(Eq, Debug)
pub(all) struct RangeBorder {
  op : BorderOp
  line : BorderLine
  color : Color?
}

///|
/// 罫線の 1 つの辺の替え方。
#derive(Eq, Debug)
pub(all) enum SidePatch {
  /// この線を引く
  Draw(BorderSide)
  /// 線を消す
  Erase
}

///|
/// セルの罫線の替え方。None の辺は変えない。
#derive(Eq, Debug)
pub(all) struct BorderPatch {
  left : SidePatch?
  right : SidePatch?
  top : SidePatch?
  bottom : SidePatch?
}

///|
/// 罫線 b に、書いた辺だけを当てる。
pub fn BorderPatch::apply(self : BorderPatch, b : Border) -> Border {
  let side = (p : SidePatch?, now : BorderSide?) => {
    match p {
      None => now
      Some(Draw(s)) => Some(s)
      Some(Erase) => None
    }
  }
  {
    left: side(self.left, b.left),
    right: side(self.right, b.right),
    top: side(self.top, b.top),
    bottom: side(self.bottom, b.bottom),
  }
}

///|
/// 範囲に対する操作を、セルごとの罫線の替え方に開く。範囲の操作をセルごとの辺にするのは、この関数だけ。
/// 返すのは、範囲の中のセルと、操作が触れる縁の外隣のセル（行、列の順。シートの外は除く）。
/// - 範囲の中: 操作の縁にあたる辺と、All と NoBorder では内側の境の辺（境の両側のセルに書く）
/// - 外隣: 操作が触れる縁に向き合う辺を消す。画面は境の両側の辺を描くので、外隣の辺が残ると、罫線なしの後も線が見え、
///   引いた後は 2 本の線が重なって見える。どの境の線も、範囲の側の 1 本だけにする
///
/// FIXME: Excel が、罫線を引くときと消すときに外隣のセルの辺を消すかは、実機で確かめていない
pub fn border_patches(
  border : RangeBorder,
  range : Range,
) -> Array[(CellRef, BorderPatch)] {
  let { op, line, color, } = border
  let edge = match op {
    NoBorder => Some(SidePatch::Erase)
    _ => Some(Draw({ ..line.side(), color, }))
  }
  let inner = match op {
    All => edge
    NoBorder => Some(SidePatch::Erase)
    _ => None
  }
  // 操作が触れる縁（上、下、左、右）
  let (top, bottom, left, right) = match op {
    Bottom => (false, true, false, false)
    Top => (true, false, false, false)
    Left => (false, false, true, false)
    Right => (false, false, false, true)
    Outside | All | NoBorder => (true, true, true, true)
  }
  let pick = (on_edge : Bool, touched : Bool) => {
    if on_edge {
      if touched {
        edge
      } else {
        None
      }
    } else {
      inner
    }
  }
  let none : BorderPatch = { left: None, right: None, top: None, bottom: None, }
  let (r0, r1, c0, c1) = (
    range.start.row,
    range.end.row,
    range.start.col,
    range.end.col,
  )
  let out : Array[(CellRef, BorderPatch)] = []
  let push = (row : Int32, col : Int32, p : BorderPatch) => {
    let at : CellRef = { row, col, }
    if in_bounds(at) && p != none {
      out.push((at, p))
    }
  }
  if top {
    for c in c0..<=c1 {
      push(r0 - 1, c, { ..none, bottom: Some(Erase), })
    }
  }
  for r in r0..<=r1 {
    if left {
      push(r, c0 - 1, { ..none, right: Some(Erase), })
    }
    for c in c0..<=c1 {
      push(r, c, {
        top: pick(r == r0, top),
        bottom: pick(r == r1, bottom),
        left: pick(c == c0, left),
        right: pick(c == c1, right),
      })
    }
    if right {
      push(r, c1 + 1, { ..none, left: Some(Erase), })
    }
  }
  if bottom {
    for c in c0..<=c1 {
      push(r1 + 1, c, { ..none, top: Some(Erase), })
    }
  }
  out
}
