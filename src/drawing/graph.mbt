///|
/// 図を構成図として読む形（`xcel drawing --as graph`）。部品に書いてある事実（SheetDrawing）から、線分をつないだ経路、
/// 経路の端に近い図の候補、画像の見出しの候補を作る。どれも推測を含むので、1 つに決めず、候補を距離つきで並べる。
/// どれを選ぶかは読む側（エージェント）が決める。座標は EMU（シートの左上から）、距離も EMU で持つ（view が pt にする）。
///
/// 決める値は、下の名前のある定数だけにある。実物で足りなければ、ここを変える。

///|
/// 1 pt の EMU。
pub const EMU_PER_PT : Int64 = 12700L

///|
/// 線分の端どうしをつなぐ許し幅（EMU）。xcel の丸め（グループの変換と回転で 1 EMU ほど）と、手で引いた線のずれを見込む。
/// この距離以内の端を同じ点とみなす（境を含む）。
pub const JOIN_TOLERANCE : Int64 = 12700L

///|
/// 候補にする距離の上限（EMU、24 pt。境を含む）。経路の端の図と、画像の見出しの両方に使う。
pub const CANDIDATE_RADIUS : Int64 = 304800L

///|
/// 候補の数の上限。近い順に、印（marker）の無い候補がこれだけになるまで並べる。印の付いた候補は数えない
/// （番号の丸が枠を取り、本当の図が切り捨てられないように）。
pub const CANDIDATE_LIMIT : Int32 = 3

///|
/// シートの図を構成図として読んだもの。
#derive(Eq, Debug)
pub(all) struct Graph {
  /// つなぎ線でない図の全部（グループとその子も入る）。部品の順（グループは自分の後に子）
  nodes : Array[Node]
  /// 線分をつないだ経路。最初の線分の部品の順
  edges : Array[Edge]
  /// 3 本以上の線分の端が集まる点（T 字の分かれ）。経路はここで切る
  junctions : Array[Junction]
}

///|
/// つなぎ線でない図。部品の事実（item。グループの子の children も持つ）に、入っているグループと見出しの候補を添える。
#derive(Eq, Debug)
pub(all) struct Node {
  item : Item
  /// 入っているグループの id。外から内の順
  parents : Array[Int32?]
  /// 見出しの候補。近い順に、印の無いものが CANDIDATE_LIMIT 個まで。見出しを探すのは画像と文字の無い図形だけで、ほかは None
  labels : Array[Label]?
}

///|
/// 見出しの候補（文字のある図形）。
#derive(Eq, Debug)
pub(all) struct Label {
  id : Int32
  text : String
  /// 2 つの箱の間の距離（EMU）。重なれば 0
  distance : Int64
  /// 図から見て見出しがある向き
  side : Side
  /// 図と同じグループ（すぐ外のグループが同じ）に入っているか
  same_group : Bool
  /// 手順の番号らしい図か（is_marker）
  marker : Bool
}

///|
#derive(Eq, Debug)
pub(all) enum Side {
  Below
  Above
  Left
  Right
  /// 箱が重なる
  Over
}

///|
/// 線分をつないだ経路 1 本。
#derive(Eq, Debug)
pub(all) struct Edge {
  /// 通るつなぎ線の id。from から to の順
  segments : Array[Int32?]
  from : PathEnd
  to : PathEnd
  arrow : PathArrow
  /// 経路の途中の継ぎ目にある矢じりの数
  inner_arrows : Int32
  /// 継ぎ目ごとの、つないだ 2 つの端の間の距離（EMU）。from から順
  gaps : Array[Int64]
}

///|
/// 経路の矢じり。片方の端にだけあれば、そちらを to にして AtTo にする。
#derive(Eq, Debug)
pub(all) enum PathArrow {
  NoHead
  AtTo
  BothEnds
}

///|
/// 経路の端。
#derive(Eq, Debug)
pub(all) struct PathEnd {
  /// 端の点。つなぎ線の位置が決まらなければ None
  at : (Int64, Int64)?
  /// つなぎ線が結んだ図（stCxn か endCxn）の id
  glued : Int32?
  /// 近い図の候補。結んだ図があれば距離 0 で先頭。近い順に、印の無いものが CANDIDATE_LIMIT 個まで
  candidates : Array[Candidate]
  /// 端が junction に当たれば、その番号（Graph の junctions の位置）
  junction : Int32?
}

///|
/// 経路の端に近い図。
#derive(Eq, Debug)
pub(all) struct Candidate {
  id : Int32
  /// 点が箱の外なら箱までの距離、中なら一番近い辺までの距離（EMU）
  distance : Int64
  /// 点が箱の中（辺の上を含む）か
  inside : Bool
  /// 手順の番号らしい図か（is_marker）
  marker : Bool
}

///|
/// 3 本以上の線分の端が集まる点。
#derive(Eq, Debug)
pub(all) struct Junction {
  at : (Int64, Int64)
  segments : Array[Int32?]
}

///|
/// 平らに並べた図（グループの子も）。index は部品の順。
priv struct Flat {
  item : Item
  /// 入っているグループの、平らな並びの位置（外から内）
  parents : Array[Int32]
}

///|
fn flatten(
  items : Array[Item],
  parents : Array[Int32],
  out : Array[Flat],
) -> Unit {
  for item in items {
    let me = out.length()
    out.push({ item, parents, })
    if item.body is Group(children~) {
      flatten(children, [..parents, me], out)
    }
  }
}

///|
/// 回した箱を囲む、軸に沿った箱。回していなければ自分。端は一番近い整数に丸める。
pub fn Box::bounds(self : Box, rot~ : Int32) -> Box {
  if rot % 10800000 == 0 {
    return self
  }
  let t = rot.to_double() / 60000.0 * @math.PI / 180.0
  let c = @math.cos(t).abs()
  let s = @math.sin(t).abs()
  let w = self.w.to_double() * c + self.h.to_double() * s
  let h = self.w.to_double() * s + self.h.to_double() * c
  let cx = (self.x * 2L + self.w).to_double() / 2.0
  let cy = (self.y * 2L + self.h).to_double() / 2.0
  let x = (cx - w / 2.0).round().to_int64()
  let y = (cy - h / 2.0).round().to_int64()
  {
    x,
    y,
    w: (cx + w / 2.0).round().to_int64() - x,
    h: (cy + h / 2.0).round().to_int64() - y,
  }
}

///|
fn hypot(dx : Int64, dy : Int64) -> Int64 {
  let x = dx.to_double()
  let y = dy.to_double()
  (x * x + y * y).sqrt().round().to_int64()
}

///|
fn max64(a : Int64, b : Int64) -> Int64 {
  if a > b {
    a
  } else {
    b
  }
}

///|
fn min64(a : Int64, b : Int64) -> Int64 {
  if a < b {
    a
  } else {
    b
  }
}

///|
/// 点から箱への距離と、点が箱の中（辺の上を含む）か。中なら一番近い辺までの距離。
fn point_distance(p : (Int64, Int64), b : Box) -> (Int64, Bool) {
  let (px, py) = p
  let right = b.x + b.w
  let bottom = b.y + b.h
  if px >= b.x && px <= right && py >= b.y && py <= bottom {
    let d = min64(min64(px - b.x, right - px), min64(py - b.y, bottom - py))
    return (d, true)
  }
  let dx = max64(max64(b.x - px, px - right), 0L)
  let dy = max64(max64(b.y - py, py - bottom), 0L)
  (hypot(dx, dy), false)
}

///|
/// 見出しの候補の箱 l と図の箱 p の距離。l が p を囲むなら、p から l の一番近い辺までの距離（大きな枠の文字を近いと言わない）。
fn label_distance(p : Box, l : Box) -> Int64 {
  if l.x <= p.x &&
    l.y <= p.y &&
    l.x + l.w >= p.x + p.w &&
    l.y + l.h >= p.y + p.h {
    return min64(
      min64(p.x - l.x, l.x + l.w - (p.x + p.w)),
      min64(p.y - l.y, l.y + l.h - (p.y + p.h)),
    )
  }
  let dx = max64(max64(l.x - (p.x + p.w), p.x - (l.x + l.w)), 0L)
  let dy = max64(max64(l.y - (p.y + p.h), p.y - (l.y + l.h)), 0L)
  hypot(dx, dy)
}

///|
/// 図 p から見た見出し l の向き。
fn side_of(p : Box, l : Box) -> Side {
  let below = l.y - (p.y + p.h)
  let above = p.y - (l.y + l.h)
  let right = l.x - (p.x + p.w)
  let left = p.x - (l.x + l.w)
  let v = max64(below, above)
  let h = max64(right, left)
  if v < 0L && h < 0L {
    // 縦にも横にも離れていない（接するのは離れに入れる）
    return Over
  }
  if v >= h {
    if below >= above {
      Below
    } else {
      Above
    }
  } else if right >= left {
    Right
  } else {
    Left
  }
}

///|
fn text_of(body : Body) -> String {
  match body {
    Shape(text~, ..) => text
    _ => ""
  }
}

///|
/// 候補と見出しに使う図（平らな並びの位置、id、軸に沿った箱、手順の番号らしいか）。グループと、id か box の無い図は使わない。
priv struct Target {
  index : Int32
  id : Int32
  bounds : Box
  marker : Bool
}

///|
/// 手順の番号を書いた図形らしいか。文字（前後の空白を除く）が「開き括弧、番号、閉じ括弧、点」の順の形で、番号のほかは省ける。
/// 番号は数字（0〜9、全角の０〜９）1〜2 字か、丸の付いた数字（①〜⑳、㉑〜㊿、❶〜❿、➀〜➓）1 字。開き括弧を書いたら閉じ括弧も要る
/// （「2」「(3)」「3)」「10.」「（１）」「⑤」）。全部で 4 字まで。並びは変えず、印だけを付ける。
/// 番号でない短い文字（「A」「DB」）と、「1.2」のような点が中にある文字は、名前や値のことがあるので入れない
/// （名前を番号と見て飛ばさせるより、番号を残す方が害が小さい）。
fn is_marker(body : Body) -> Bool {
  guard body is Shape(text~, ..) else { return false }
  let cs : Array[Char] = text.trim().iter().collect()
  guard cs.length() <= 4 else { return false }
  let mut i = 0
  let opened = cs.get(i) is Some('(' | '（')
  if opened {
    i += 1
  }
  let mut digits = 0
  while cs.get(i) is Some('0'..<='9' | '０'..<='９') {
    digits += 1
    i += 1
  }
  if digits == 0 &&
    cs.get(i)
    is Some(
      '\u2460'..<='\u2473'
      | '\u3251'..<='\u325F'
      | '\u32B1'..<='\u32BF'
      | '\u2776'..<='\u277F'
      | '\u2780'..<='\u2793',
    ) {
    digits = 1
    i += 1
  } else if digits > 2 || digits == 0 {
    return false
  }
  if cs.get(i) is Some(')' | '）') {
    i += 1
  } else if opened {
    return false
  }
  if cs.get(i) is Some('.' | '．') {
    i += 1
  }
  i == cs.length()
}

///|
/// 近い順に並べた候補から取る数。印の無いものが CANDIDATE_LIMIT 個になった所まで取り、印の付いたものは数えない。
/// used は、先に入れた印の無い候補の数（結んだ図）。
fn take_count(marks : Array[Bool], used~ : Int32 = 0) -> Int32 {
  let mut unmarked = used
  for n, m in marks {
    if unmarked >= CANDIDATE_LIMIT {
      return n
    }
    if !m {
      unmarked += 1
    }
  }
  marks.length()
}

///|
/// 線分の端。segment は線分の並びの位置、at_end は終点か。
priv struct Tip {
  segment : Int32
  at_end : Bool
}

///|
priv struct Segment {
  id : Int32?
  start : End
  end : End
  /// 始点と終点の矢じり
  heads : (Bool, Bool)
}

///|
fn Segment::tip_end(self : Segment, at_end : Bool) -> End {
  if at_end {
    self.end
  } else {
    self.start
  }
}

///|
fn Segment::head(self : Segment, at_end : Bool) -> Bool {
  if at_end {
    self.heads.1
  } else {
    self.heads.0
  }
}

///|
/// 線分の端の行き先。
priv enum Link {
  /// 経路の端
  Open
  /// もう 1 つの線分の端とつなぐ（継ぎ目）。gap は 2 点の距離
  Joined(Tip, Int64)
  /// junction の番号
  AtJunction(Int32)
}

///|
/// 図を構成図として読む。決まりは docs/agent-guide.md の「図を構成図として読む」と、このファイルの定数にある。
/// 段は、図を平らに並べる、端をまとめる（join_tips）、経路をたどる（walk_paths）、経路の端と矢じり（edge_of）、
/// 見出し（labels_of）の順。
pub fn SheetDrawing::graph(self : SheetDrawing) -> Graph {
  let flat : Array[Flat] = []
  flatten(self.items, [], flat)
  let targets : Array[Target] = []
  let node_index : Array[Int32] = []
  let segments : Array[Segment] = []
  // 番号らしい図の id。box の無い図も入れる（結んだ図は位置が分からなくても印を引く）
  let marked : Array[Int32] = []
  for i, f in flat {
    match f.item.body {
      Connector(start~, end~, arrow~, ..) =>
        segments.push({
          id: f.item.id,
          start,
          end,
          heads: match arrow {
            NoArrow => (false, false)
            AtStart => (true, false)
            AtEnd => (false, true)
            Both => (true, true)
          },
        })
      Group(..) => node_index.push(i)
      _ => {
        node_index.push(i)
        if f.item.id is Some(id) && is_marker(f.item.body) {
          marked.push(id)
        }
        if f.item.id is Some(id) && f.item.box is Some(b) {
          targets.push({
            index: i,
            id,
            bounds: b.bounds(rot=f.item.rot),
            marker: is_marker(f.item.body),
          })
        }
      }
    }
  }
  let (links, junctions) = join_tips(segments)
  let edges = walk_paths(segments, links).map(p => {
    edge_of(p, segments, links, targets, marked)
  })
  let nodes = node_index.map(i => {
    item: flat[i].item,
    parents: flat[i].parents.map(p => flat[p].item.id),
    labels: labels_of(i, flat, targets),
  })
  { nodes, edges, junctions, }
}

///|
/// 端の点 p に近い図。結んだ図（glued）は先頭に置き、測れれば実際の距離と中か外を、測れなければ 0 と中を入れる
/// （図を動かした後に線が追いついていない部品で、離れているのに 0 と言わない）。
fn candidates_at(
  targets : Array[Target],
  marked : Array[Int32],
  p : (Int64, Int64)?,
  glued : Int32?,
) -> Array[Candidate] {
  let out : Array[Candidate] = []
  if glued is Some(id) {
    let marker = marked.contains(id)
    let measured = match (p, targets.search_by(t => t.id == id)) {
      (Some(p), Some(i)) => {
        let (d, inside) = point_distance(p, targets[i].bounds)
        { id, distance: d, inside, marker, }
      }
      _ => { id, distance: 0L, inside: true, marker, }
    }
    out.push(measured)
  }
  guard p is Some(p) else { return out }
  let found = targets
    .filter(t => glued != Some(t.id))
    .map(t => {
      let (d, inside) = point_distance(p, t.bounds)
      (t.index, { id: t.id, distance: d, inside, marker: t.marker, })
    })
    .filter(c => c.1.distance <= CANDIDATE_RADIUS)
  found.sort_by((a, b) => {
    let c = a.1.distance.compare(b.1.distance)
    if c != 0 {
      c
    } else {
      a.0.compare(b.0)
    }
  })
  let used = out.filter(c => !c.marker).length()
  for c in found[:take_count(found.map(c => c.1.marker), used~)] {
    out.push(c.1)
  }
  out
}

///|
/// 端の、links のキー。
fn Tip::key(self : Tip) -> Int32 {
  self.segment * 2 + (if self.at_end { 1 } else { 0 })
}

///|
/// 結んでいない端を、JOIN_TOLERANCE の中で推移的にまとめ（近い端をたどる）、端ごとの行き先と junction を決める。
/// まとまりが別の 2 本の線分の端なら継ぎ目、3 本以上の線分の端なら junction、ほか（端が 1 つ、同じ線分の両端だけ、
/// 短い線分の両端と別の 1 本の端）は、つながずに経路の端にする。
fn join_tips(segments : Array[Segment]) -> (Map[Int32, Link], Array[Junction]) {
  let tips : Array[Tip] = []
  for s, seg in segments {
    // 端の点の片方でも無い線分は、どちらの端もつながない（半端につないだ経路を作らない）
    if seg.start.at is None || seg.end.at is None {
      continue
    }
    for at_end in [false, true] {
      if seg.tip_end(at_end).shape is None {
        tips.push({ segment: s, at_end, })
      }
    }
  }
  let point = (t : Tip) => segments[t.segment].tip_end(t.at_end).at.unwrap()
  // union-find。根はまとまりの中で一番前の端
  let root = Array::makei(tips.length(), i => i)
  fn find(root : Array[Int32], i : Int32) -> Int32 {
    let mut i = i
    while root[i] != i {
      root[i] = root[root[i]]
      i = root[i]
    }
    i
  }

  for i in 0..<tips.length() {
    for j in (i + 1)..<tips.length() {
      let (a, b) = (point(tips[i]), point(tips[j]))
      if hypot(a.0 - b.0, a.1 - b.1) <= JOIN_TOLERANCE {
        let (ri, rj) = (find(root, i), find(root, j))
        if ri < rj {
          root[rj] = ri
        } else if rj < ri {
          root[ri] = rj
        }
      }
    }
  }
  let groups : Map[Int32, Array[Int32]] = Map([])
  for i in 0..<tips.length() {
    let r = find(root, i)
    match groups.get(r) {
      Some(g) => g.push(i)
      None => groups[r] = [i]
    }
  }
  let links : Map[Int32, Link] = Map([])
  let junctions : Array[Junction] = []
  // 根の順（まとまりの一番前の端の順）に見るので、junction は部品の順に並ぶ
  for r in 0..<tips.length() {
    guard groups.get(r) is Some(g) else { continue }
    let segs : Array[Int32] = []
    for i in g {
      if !segs.contains(tips[i].segment) {
        segs.push(tips[i].segment)
      }
    }
    match (g, segs.length()) {
      ([a, b], 2) => {
        let (pa, pb) = (point(tips[a]), point(tips[b]))
        let gap = hypot(pa.0 - pb.0, pa.1 - pb.1)
        links[tips[a].key()] = Joined(tips[b], gap)
        links[tips[b].key()] = Joined(tips[a], gap)
      }
      (_, n) if n >= 3 => {
        segs.sort()
        let at = junctions.length()
        // 点は、まとまりの中で一番前の端（どれかの線分の点そのもので、丸めを入れない）
        junctions.push({
          at: point(tips[g[0]]),
          segments: segs.map(s => segments[s].id),
        })
        for i in g {
          links[tips[i].key()] = AtJunction(at)
        }
      }
      _ => ()
    }
  }
  (links, junctions)
}

///|
/// 線分をつないだ経路 1 本。steps は（線分の位置, 終点から入ったか）を from から順に、gaps は継ぎ目の離れ。
priv struct Path {
  steps : Array[(Int32, Bool)]
  gaps : Array[Int64]
}

///|
/// 経路の中で部品の順が一番前の線分。
fn Path::first(self : Path) -> Int32 {
  self.steps.fold(init=self.steps[0].0, (m, st) => {
    if st.0 < m {
      st.0
    } else {
      m
    }
  })
}

///|
/// 線分を継ぎ目でつないだ経路を、最初の線分の部品の順に返す。向きは、経路の中で部品の順が一番前の線分を、
/// その線分の向き（始点から終点）でたどる向き（矢じりは edge_of が当てる）。輪は、部品の順で一番前の線分の
/// 始点で切る（閉じ目の離れは gaps に入らない）。
fn walk_paths(
  segments : Array[Segment],
  links : Map[Int32, Link],
) -> Array[Path] {
  let link_of = (t : Tip) => links.get(t.key()).unwrap_or(Open)
  let used = Array::make(segments.length(), false)
  let walk_from = (start : Tip) => {
    let steps : Array[(Int32, Bool)] = []
    let gaps : Array[Int64] = []
    let mut t = start
    while !used[t.segment] {
      used[t.segment] = true
      steps.push((t.segment, t.at_end))
      match link_of({ segment: t.segment, at_end: !t.at_end, }) {
        Joined(next, gap) if !used[next.segment] => {
          gaps.push(gap)
          t = next
        }
        // 端か junction か、輪が閉じた
        _ => break
      }
    }
    ({ steps, gaps, } : Path)
  }
  let paths : Array[Path] = []
  // 端（つながない端か junction）から入る
  for s in 0..<segments.length() {
    for at_end in [false, true] {
      let t : Tip = { segment: s, at_end, }
      if !used[s] && !(link_of(t) is Joined(_)) {
        paths.push(walk_from(t))
      }
    }
  }
  // 残りは輪
  for s in 0..<segments.length() {
    if !used[s] {
      paths.push(walk_from({ segment: s, at_end: false, }))
    }
  }
  let paths = paths.map(p => {
    guard p.steps.search_by(st => st.0 == p.first()) is Some(low) &&
      p.steps[low].1 else {
      return p
    }
    { steps: p.steps.rev().map(st => (st.0, !st.1)), gaps: p.gaps.rev(), }
  })
  paths.sort_by((a, b) => a.first().compare(b.first()))
  paths
}

///|
/// 経路の端、矢じり、継ぎ目の矢じりの数。矢じりが片方の端にだけあれば、そちらを to にする。
fn edge_of(
  p : Path,
  segments : Array[Segment],
  links : Map[Int32, Link],
  targets : Array[Target],
  marked : Array[Int32],
) -> Edge {
  let enter = (st : (Int32, Bool)) => ({ segment: st.0, at_end: st.1, } : Tip)
  let leave = (st : (Int32, Bool)) => ({ segment: st.0, at_end: !st.1, } : Tip)
  let head = (t : Tip) => segments[t.segment].head(t.at_end)
  let first = enter(p.steps[0])
  let last = leave(p.steps[p.steps.length() - 1])
  let mut inner = 0
  for i, st in p.steps {
    if i > 0 && head(enter(st)) {
      inner += 1
    }
    if i < p.steps.length() - 1 && head(leave(st)) {
      inner += 1
    }
  }
  let end_of = (t : Tip) => {
    let e = segments[t.segment].tip_end(t.at_end)
    {
      at: e.at,
      glued: e.shape,
      candidates: candidates_at(targets, marked, e.at, e.shape),
      junction: match links.get(t.key()) {
        Some(AtJunction(n)) => Some(n)
        _ => None
      },
    }
  }
  let ids = p.steps.map(st => segments[st.0].id)
  let (hf, ht) = (head(first), head(last))
  if hf && !ht {
    {
      segments: ids.rev(),
      from: end_of(last),
      to: end_of(first),
      arrow: AtTo,
      inner_arrows: inner,
      gaps: p.gaps.rev(),
    }
  } else {
    {
      segments: ids,
      from: end_of(first),
      to: end_of(last),
      arrow: if hf && ht {
        BothEnds
      } else if ht {
        AtTo
      } else {
        NoHead
      },
      inner_arrows: inner,
      gaps: p.gaps,
    }
  }
}

///|
/// flat の i 番の図の見出しの候補。見出しを探すのは画像と文字の無い図形だけで、ほかは None。
fn labels_of(
  i : Int32,
  flat : Array[Flat],
  targets : Array[Target],
) -> Array[Label]? {
  let f = flat[i]
  let wants = match f.item.body {
    Picture(..) => true
    Shape(text~, ..) => text.trim().is_empty()
    _ => false
  }
  guard wants else { return None }
  guard f.item.box is Some(b) else { return Some([]) }
  let me = b.bounds(rot=f.item.rot)
  let found = targets
    .filter(t => {
      t.index != i && !text_of(flat[t.index].item.body).trim().is_empty()
    })
    .map(t => (t, label_distance(me, t.bounds)))
    .filter(c => c.1 <= CANDIDATE_RADIUS)
  found.sort_by((a, b) => {
    let c = a.1.compare(b.1)
    if c != 0 {
      c
    } else {
      a.0.index.compare(b.0.index)
    }
  })
  let labels : Array[Label] = []
  for c in found[:take_count(found.map(c => c.0.marker))] {
    let (t, d) = c
    labels.push({
      id: t.id,
      text: text_of(flat[t.index].item.body),
      distance: d,
      side: side_of(me, t.bounds),
      marker: t.marker,
      same_group: !f.parents.is_empty() &&
      f.parents.last() == flat[t.index].parents.last(),
    })
  }
  Some(labels)
}
