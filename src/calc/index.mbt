///|
/// 依存の逆引きの組。同じ範囲を読む式を 1 つにまとめる。range のセルが変わると targets の式を計算し直す。
/// 守る決まり: 1 つのシートの逆引きに、同じ範囲の組は 1 つだけ（SheetIndex::add が cells と ranges で引く）。
/// 式が無くなった組は外す。1 回のたどり（Walk）の中で組を開くのは 1 回だけ。
/// WHY: 列全体を読む約 1,600 の VLOOKUP があるブックで、揮発性の式（約 3,800）の 1 つ 1 つから下流を引くたびに、
/// 1,600 件をなめ直し、書き込み 1 回の 7 割が逆引きのたどりだった（2026-12-06）
priv struct ReaderGroup {
  range : @core.Range
  targets : Array[CellKey]
  /// 最後にこの組を開いたたどりの番号（Walk）。0 はまだ開いていない
  mut opened : Int64
}

///|
/// 1 回のたどり。番号は Calc::walk が配る。逆引きを引くときに渡すと、このたどりで開いた組を飛ばす。
/// 渡してよいのは、同じ式を何度知らせても結果の同じ f（下流に印を付ける）だけ。知らせるたびに辺を作る
/// たどり（topo_order）は、組を飛ばすと辺が落ちるので、組を節にして自分で印を見る。
/// 番号が組の opened と同じなら、このたどりで組を全部開いた後なので、飛ばしてよい。ほかのたどりが間で
/// 開いて opened を書き換えても、開き直して同じ式を知らせるだけで、飛ばしすぎない。
priv struct Walk {
  id : Int64
}

///|
/// 新しいたどりを始める。
fn Calc::walk(self : Calc) -> Walk {
  self.walks += 1
  { id: self.walks, }
}

///|
/// 組を、まだ walk の中で開いていなければ開く。
fn ReaderGroup::open(
  self : ReaderGroup,
  walk : Walk?,
  f : (CellKey) -> Unit,
) -> Unit {
  if walk is Some(w) {
    if self.opened == w.id {
      return
    }
    self.opened = w.id
  }
  for t in self.targets {
    f(t)
  }
}

///|
/// 範囲の列が多いもの（行全体の参照など）は、列ごとの索引に入れずに、まとめて持つ。
const WIDE_COLS : Int32 = 1024

///|
/// 逆引きの塊の行の数。列の中を、この行の数ごとの塊に分けて引く。
/// 列ごとの 1 本の並びで持つと、1 列に n 個の式が並ぶシート（上のセルを読む鎖）で、セルを 1 つ引くたびに
/// n 個をなめ、計算が n の 2 乗になった（2 万段の鎖のテストが 36 秒、2026-12-06）。
const BLOCK_ROWS : Int32 = 64

///|
/// 1 つの範囲を塊に分けて入れる、塊の数の上限。超える範囲（列の長い範囲）は、列ごとの並び（tall）に入れる。
/// 大きな範囲を読む式 1 つで、塊の項目が数万に増えないため。
const MAX_BLOCKS : Int32 = 1024

///|
/// シートごとの依存の逆引き。セルの列と行の塊から、そのセルを読む式を引く。
priv struct SheetIndex {
  /// 1 つのセルの番地（cell_key）から、そのセルだけを読む組。
  /// WHY 塊と分ける: 多くの式が同じ塊のセルを 1 つずつ読むシートで、塊の並びが千を超え、
  /// セルを 1 つ引くたびに、ほかのセルを読む項目をなめていた（実際のブックで、なめた項目の 97% が 1 セルの参照の外れ、2026-12-06）
  cells : Map[Int64, ReaderGroup]
  /// 2 セル以上の範囲の組を、範囲（range_key）で引く。組を足し引きするときに、同じ範囲の組を探すのに使う
  ranges : Map[(Int64, Int64), ReaderGroup]
  /// 列と行の塊（block_key）から、その塊に掛かる範囲の組
  blocks : Map[Int32, Array[ReaderGroup]]
  /// 列から、その列の長い範囲の組
  tall : Map[Int32, Array[ReaderGroup]]
  wide : Array[ReaderGroup]
}

///|
fn SheetIndex::new() -> SheetIndex {
  { cells: Map([]), ranges: Map([]), blocks: Map([]), tall: Map([]), wide: [], }
}

///|
/// 列と行の塊の番号を 1 つの数にする。行の塊は 1048576 / 64 = 16384 個（14 ビット）に収まる。
fn block_key(col : Int32, block : Int32) -> Int32 {
  (col << 14) | block
}

///|
/// セルの番地を 1 つの数にする。行は 1048576 行（20 ビット）に収まる。
fn cell_key(at : @core.CellRef) -> Int64 {
  (at.col.to_int64() << 20) | at.row.to_int64()
}

///|
fn range_key(r : @core.Range) -> (Int64, Int64) {
  (cell_key(r.start), cell_key(r.end))
}

///|
/// r を読む target を足す。同じ範囲の組があれば、その組に足す。
fn SheetIndex::add(
  self : SheetIndex,
  r : @core.Range,
  target : CellKey,
) -> Unit {
  if r.start == r.end {
    let k = cell_key(r.start)
    match self.cells.get(k) {
      Some(g) => g.targets.push(target)
      None => self.cells[k] = { range: r, targets: [target], opened: 0, }
    }
    return
  }
  let k = range_key(r)
  match self.ranges.get(k) {
    Some(g) => g.targets.push(target)
    None => {
      let g = { range: r, targets: [target], opened: 0, }
      self.ranges[k] = g
      self.each_list(r, true, list => list.push(g))
    }
  }
}

///|
/// r を読む target を外す。組が空になったら、組を外す。
fn SheetIndex::remove(
  self : SheetIndex,
  r : @core.Range,
  target : CellKey,
) -> Unit {
  if r.start == r.end {
    let k = cell_key(r.start)
    guard self.cells.get(k) is Some(g) else { return }
    g.targets.retain(t => t != target)
    if g.targets.is_empty() {
      self.cells.remove(k)
    }
    return
  }
  let k = range_key(r)
  guard self.ranges.get(k) is Some(g) else { return }
  g.targets.retain(t => t != target)
  if g.targets.is_empty() {
    self.ranges.remove(k)
    self.each_list(r, false, list => list.retain(x => !physical_equal(x, g)))
  }
}

///|
/// 2 セル以上の範囲の組を入れる先の並び。塊に分けるか、列ごとの並びか、まとめた並びか。
fn SheetIndex::each_list(
  self : SheetIndex,
  r : @core.Range,
  create : Bool,
  f : (Array[ReaderGroup]) -> Unit,
) -> Unit {
  let cols = r.end.col - r.start.col + 1
  if cols > WIDE_COLS {
    f(self.wide)
    return
  }
  let b0 = r.start.row / BLOCK_ROWS
  let b1 = r.end.row / BLOCK_ROWS
  let by_block = cols * (b1 - b0 + 1) <= MAX_BLOCKS
  for c = r.start.col; c <= r.end.col; c = c + 1 {
    if by_block {
      for b = b0; b <= b1; b = b + 1 {
        list_at(self.blocks, block_key(c, b), create, f)
      }
    } else {
      list_at(self.tall, c, create, f)
    }
  }
}

///|
fn[K : Hash + Eq] list_at(
  m : Map[K, Array[ReaderGroup]],
  k : K,
  create : Bool,
  f : (Array[ReaderGroup]) -> Unit,
) -> Unit {
  match m.get(k) {
    Some(list) => f(list)
    None =>
      if create {
        let list = []
        m[k] = list
        f(list)
      }
  }
}

///|
fn index_add(
  index : Map[String, SheetIndex],
  sheet : String,
  range : @core.Range,
  target : CellKey,
) -> Unit {
  guard index.get(sheet) is Some(ix) else { return }
  ix.add(range, target)
}

///|
/// ranges を読む key を、逆引きから外す。
fn index_remove(
  index : Map[String, SheetIndex],
  key : CellKey,
  ranges : Array[(String, @core.Range)],
) -> Unit {
  for p in ranges {
    guard index.get(p.0) is Some(ix) else { continue }
    ix.remove(p.1, key)
  }
}

///|
/// 式のセルを外す前に、key を読む項目を逆引きから外す。
fn Calc::unindex(self : Calc, key : CellKey) -> Unit {
  if self.skipped.get(key) is Some({ reads: Known(precedents), .. }) {
    index_remove(self.index, key, precedents)
  }
  guard self.formulas.get(key) is Some(fc) else { return }
  index_remove(self.index, key, fc.precedents)
  if fc.dynamic is Evaluated(found) {
    index_remove(self.dynamic_index, key, found)
  }
}

///|
/// key のセルを読む式。
fn Calc::dependents_of(
  self : Calc,
  key : CellKey,
  f : (CellKey) -> Unit,
  walk? : Walk,
) -> Unit {
  self.groups_of(key, g => g.open(walk, f))
}

///|
/// key のセルを含む範囲の組。静的な参照と評価で決まった参照の両方。
fn Calc::groups_of(
  self : Calc,
  key : CellKey,
  f : (ReaderGroup) -> Unit,
) -> Unit {
  groups_in(self.index, key, f)
  groups_in(self.dynamic_index, key, f)
}

///|
fn dependents_in(
  index : Map[String, SheetIndex],
  key : CellKey,
  f : (CellKey) -> Unit,
  walk? : Walk,
) -> Unit {
  groups_in(index, key, g => g.open(walk, f))
}

///|
/// key のセルを含む範囲の組。
fn groups_in(
  index : Map[String, SheetIndex],
  key : CellKey,
  f : (ReaderGroup) -> Unit,
) -> Unit {
  guard index.get(key.sheet) is Some(ix) else { return }
  if ix.cells.get(cell_key(key.at)) is Some(g) {
    f(g)
  }
  let lists = [
    ix.blocks.get(block_key(key.at.col, key.at.row / BLOCK_ROWS)),
    ix.tall.get(key.at.col),
  ]
  for list in lists {
    guard list is Some(list) else { continue }
    for g in list {
      if g.range.contains(key.at) {
        f(g)
      }
    }
  }
  for g in ix.wide {
    if g.range.contains(key.at) {
      f(g)
    }
  }
}

///|
/// 範囲と重なる範囲を読む式。dependents_in を範囲に広げたもの。
fn dependents_in_range(
  index : Map[String, SheetIndex],
  sheet : String,
  range : @core.Range,
  f : (CellKey) -> Unit,
  walk? : Walk,
) -> Unit {
  guard index.get(sheet) is Some(ix) else { return }
  // 範囲が小さければセルごとに引き、大きければ 1 セルの組を全部なめる
  let area = (range.end.row - range.start.row + 1).to_int64() *
    (range.end.col - range.start.col + 1).to_int64()
  if area <= ix.cells.length().to_int64() {
    for r = range.start.row; r <= range.end.row; r = r + 1 {
      for c = range.start.col; c <= range.end.col; c = c + 1 {
        if ix.cells.get(cell_key({ row: r, col: c, })) is Some(g) {
          g.open(walk, f)
        }
      }
    }
  } else {
    for _, g in ix.cells {
      if range.contains(g.range.start) {
        g.open(walk, f)
      }
    }
  }
  for _, g in ix.ranges {
    if g.range.overlaps(range) {
      g.open(walk, f)
    }
  }
}

///|
/// 式のセル key の値を読む式。配列数式は範囲の全部のセルに値を配るので、範囲のセルを読む式も入れる。
fn Calc::each_dependent(
  self : Calc,
  key : CellKey,
  f : (CellKey) -> Unit,
  walk? : Walk,
) -> Unit {
  self.each_group(key, g => g.open(walk, f))
}

///|
/// 式のセル key の値を読む式の組。配列数式は範囲の全部のセルの組。
fn Calc::each_group(
  self : Calc,
  key : CellKey,
  f : (ReaderGroup) -> Unit,
) -> Unit {
  match self.span_of(key) {
    Some(a) => {
      let r = a.range
      for i = r.start.row; i <= r.end.row; i = i + 1 {
        for j = r.start.col; j <= r.end.col; j = j + 1 {
          self.groups_of({ sheet: key.sheet, at: { row: i, col: j, }, }, f)
        }
      }
    }
    None => self.groups_of(key, f)
  }
}
