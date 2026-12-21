///|
/// roots からたどれる依存のグラフで、循環に入る計算する式。式を評価しない。
/// グラフの辺は、式が値を読む参照（FormulaCell::value_precedents。OFFSET の基準や ROW の引数のように位置だけを使う参照は入らない）と、
/// 覚えている評価で決まった参照（OFFSET などの前の評価の範囲）。IF の通らない枝の参照も辺にする
/// （評価で読んだセルで決めると、SUM が引数のエラーで止まるように、読む先が値と計算の順で変わり、
/// 同じブックでも開き方で循環が変わる）。
/// FIXME: INDEX が切り出したセルは評価で決まるが、依存として覚えない。INDEX だけでできた循環は、計算の中で
/// 自分に戻ってきたときだけ見つかり（Pass::compute）、開いたときの保存された値の循環は見つからない
fn Calc::cycles_from(
  self : Calc,
  roots : Array[CellKey],
) -> Array[Array[CellKey]] {
  cycles(roots, k => {
    // 1 つのセルを読む式は、表の列や列全体を読む式で数千になることがあるので、重なりを集合で除く
    let out : Array[CellKey] = []
    let seen : @hashset.HashSet[CellKey] = @hashset.HashSet([])
    self.value_dependents(k, d => {
      if !seen.contains(d) {
        seen.insert(d)
        out.push(d)
      }
    })
    out
  })
}

///|
/// 式のセル k の値を読む式。each_dependent から、位置だけを使う参照で k を指す式を除く。
fn Calc::value_dependents(
  self : Calc,
  k : CellKey,
  f : (CellKey) -> Unit,
) -> Unit {
  let r = match self.span_of(k) {
    Some(a) => a.range
    None => { start: k.at, end: k.at, }
  }
  for i = r.start.row; i <= r.end.row; i = i + 1 {
    for j = r.start.col; j <= r.end.col; j = j + 1 {
      let at : @core.CellRef = { row: i, col: j, }
      let key = { sheet: k.sheet, at, }
      dependents_in(self.index, key, d => {
        if self.formulas.get(d) is Some(fc) &&
          fc.value_precedents().any(p => p.0 == k.sheet && p.1.contains(at)) {
          f(d)
        }
      })
      dependents_in(self.dynamic_index, key, d => {
        if self.formulas.contains(d) {
          f(d)
        }
      })
    }
  }
}

///|
/// nodes から next でたどるグラフの、循環に入る強連結成分。Tarjan を明示のスタックで回し、
/// 2 つ以上の節の成分と、自分へ辺のある節を返す。たどれた節の成分は、たどり始めの節によらず全部正しい。
fn cycles(
  nodes : Array[CellKey],
  next : (CellKey) -> Array[CellKey],
) -> Array[Array[CellKey]] {
  let index : Map[CellKey, Int32] = Map([])
  let low : Map[CellKey, Int32] = Map([])
  let on_stack : @hashset.HashSet[CellKey] = @hashset.HashSet([])
  let stack : Array[CellKey] = []
  let out : Array[Array[CellKey]] = []
  let mut counter = 0
  for root in nodes {
    if index.contains(root) {
      continue
    }
    let work : Array[(CellKey, Array[CellKey], Int32)] = []
    let visit = (k : CellKey) => {
      index[k] = counter
      low[k] = counter
      counter += 1
      stack.push(k)
      on_stack.insert(k)
      work.push((k, next(k), 0))
    }
    visit(root)
    while work.last() is Some((k, succ, i)) {
      if i < succ.length() {
        work[work.length() - 1] = (k, succ, i + 1)
        let d = succ[i]
        if !index.contains(d) {
          visit(d)
        } else if on_stack.contains(d) {
          low[k] = @cmp.minimum(low[k], index[d])
        }
        continue
      }
      work.pop() |> ignore
      if work.last() is Some((parent, _, _)) {
        low[parent] = @cmp.minimum(low[parent], low[k])
      }
      if low[k] != index[k] {
        continue
      }
      let component = []
      while stack.pop() is Some(m) {
        on_stack.remove(m)
        component.push(m)
        if m == k {
          break
        }
      }
      if component.length() > 1 || succ.contains(k) {
        out.push(component)
      }
    }
  }
  out
}

///|
/// 評価で作った範囲を found に集める口。シート名はブックの綴りに直し、同じ範囲は 1 度だけ入れる。
fn Calc::dynamic_sink(
  self : Calc,
  found : Array[(String, @core.Range)],
) -> (String, @core.Range) -> Unit {
  (sheet, r) => {
    if self.canonical(sheet) is Some(name) && !found.contains((name, r)) {
      found.push((name, r))
    }
  }
}

///|
/// key のセルが依存のグラフ（Calc::cycles_from）に持つ辺を決めるもの。値を読む参照、こぼれる範囲、評価で決まった参照
/// （まだ評価していなければ None）。計算する式でなければ None。書き込みの前後で比べ、変わったときだけ GraphCycles に知らせる。
fn Calc::graph_edges(
  self : Calc,
  key : CellKey,
) -> (Array[(String, @core.Range)], @core.Range?, Array[(String, @core.Range)]?)? {
  guard self.formulas.get(key) is Some(fc) else { return None }
  let range = match fc.shape {
    Spans(a) => Some(a.range)
    Single => None
  }
  let dynamic = match fc.dynamic {
    NoDynamic => Some([])
    Unevaluated => None
    Evaluated(found) => Some(found)
  }
  Some((fc.value_precedents().collect(), range, dynamic))
}

///|
/// 計算の前に空にしたセル（cleared。前の値と組）を、知らせの changed に入れる。計算が前と同じ値に戻したセルは外す。
fn Calc::with_cleared(
  self : Calc,
  report : Report,
  cleared : Array[(CellKey, @core.Value)],
) -> Report {
  if cleared.length() == 0 {
    return report
  }
  let changed : @hashset.HashSet[CellKey] = @hashset.HashSet(report.changed)
  for c in cleared {
    if self.stored(c.0) == c.1 {
      changed.remove(c.0)
    } else {
      changed.insert(c.0)
    }
  }
  let out = changed.iter().collect()
  out.sort_by_key(self.rank())
  { ..report, changed: out, }
}

///|
/// seeds の式と、seeds と changed_values（式でなく値が変わったセル）の下流を計算し直す。
/// with_volatile なら、揮発性の関数と、評価で決まる参照をまだ覚えていない式も計算する。
/// only の式（計算できる式と、計算できない式）は、下流をたどらずにその式だけを計算する（stale に入れる）。
fn Calc::recalc_from(
  self : Calc,
  seeds : Array[CellKey],
  changed_values : Array[CellKey],
  changed_ranges~ : Array[(String, @core.Range)] = [],
  with_volatile~ : Bool = true,
  only~ : (Array[CellKey], Array[CellKey]) = ([], []),
) -> Report {
  let (dirty, stale) = self.downstream(
    seeds, changed_values, changed_ranges, with_volatile,
  )
  // 下流をたどった後に足す（先に dirty に入れると、mark がその先をたどらない）
  for k in only.0 {
    dirty.insert(k)
  }
  for k in only.1 {
    stale.insert(k)
  }
  self.run(dirty, stale.iter().collect())
}

///|
/// recalc_from の、計算し直す式（dirty）と、下流にある計算できない式（stale）。
fn Calc::downstream(
  self : Calc,
  seeds : Array[CellKey],
  changed_values : Array[CellKey],
  changed_ranges : Array[(String, @core.Range)],
  with_volatile : Bool,
) -> (@hashset.HashSet[CellKey], @hashset.HashSet[CellKey]) {
  let dirty : @hashset.HashSet[CellKey] = @hashset.HashSet([])
  // 下流にある計算できない式。値は変えないので、その先の計算できる式は計算し直さない（後でたどるだけ）
  let stale : @hashset.HashSet[CellKey] = @hashset.HashSet([])
  let queue : Array[CellKey] = []
  fn mark(k : CellKey) {
    if self.formulas.contains(k) {
      if !dirty.contains(k) {
        dirty.insert(k)
        queue.push(k)
      }
    } else if self.skipped.contains(k) {
      stale.insert(k)
    }
  }
  for k in seeds {
    mark(k)
  }
  if with_volatile {
    for entry in self.formulas {
      if entry.1.is_volatile || entry.1.dynamic is Unevaluated {
        mark(entry.0)
      }
    }
  }
  // 読む先の分からない計算できない式は、何かが変われば下流とみなす
  if with_volatile || seeds.length() > 0 || changed_values.length() > 0 {
    for entry in self.skipped {
      if entry.1.reads is Anything {
        mark(entry.0)
      }
    }
  }
  // 値を読む式は、書いたセルが式でなくても下流になる
  // mark は何度呼んでも同じなので、下流の印を付ける間は 1 つのたどりにする
  let walk = self.walk()
  for k in seeds {
    self.dependents_of(k, mark, walk~)
  }
  for k in changed_values {
    self.dependents_of(k, mark, walk~)
  }
  // こぼしたい範囲の、こぼした範囲の外のセルが変わった。塞いだか空けたかもしれないので、持ち主を計算し直す。
  // #SPILL! の持ち主は、want を知らないことがある（ブックから読んだか、行の編集で作り直した）。そのときは、
  // 持ち主から右下のセルが変われば計算し直す（範囲が変わったときの同じ決め方は Calc::spills_over）
  for k in [..seeds, ..changed_values] {
    for a in self.arrays {
      if a.is_spill() &&
        a.sheet == k.sheet &&
        k != a.owner &&
        !a.range.contains(k.at) &&
        (
          a.want.contains(k.at) ||
          (
            self.stored(a.owner) is Error(Spill) &&
            k.at.row >= a.owner.at.row &&
            k.at.col >= a.owner.at.col
          )
        ) {
        mark(a.owner)
      }
    }
  }
  for r in changed_ranges {
    dependents_in_range(self.index, r.0, r.1, mark, walk~)
    dependents_in_range(self.dynamic_index, r.0, r.1, mark, walk~)
  }
  while queue.pop() is Some(k) {
    self.each_dependent(k, mark, walk~)
  }
  // 計算できない式の先にある、計算できない式を探す。間の計算できる式は、値が変わらないので dirty に入れない
  let through : @hashset.HashSet[CellKey] = @hashset.HashSet([])
  let trail = stale.iter().collect()
  // 2 度目に開いた組の式は、どれも stale か through に入った後なので、何もしない
  let walk = self.walk()
  while trail.pop() is Some(k) {
    self.each_dependent(k, walk~, d => {
      if self.skipped.contains(d) {
        if !stale.contains(d) {
          stale.insert(d)
          trail.push(d)
        }
      } else if self.formulas.contains(d) &&
        !dirty.contains(d) &&
        !through.contains(d) {
        through.insert(d)
        trail.push(d)
      }
    })
  }
  (dirty, stale)
}

///|
priv enum Mark {
  Visiting
  Done
}

///|
/// 1 回の計算の状態。
priv struct Pass {
  calc : Calc
  dirty : @hashset.HashSet[CellKey]
  marks : Map[CellKey, Mark]
  stack : Array[CellKey]
  circular : @hashset.HashSet[CellKey]
  changed : Array[CellKey]
  /// こぼれる式の範囲が変わって、値が入ったか空になったセル。読む式は、この計算の後でもう一度計算する
  resized : @hashset.HashSet[CellKey]
  /// 完全一致の検索の索引（@formula.Env の column_index）。シート（ブックの綴り）ごとに、探す列か行の範囲と組で持つ。
  /// 範囲のセルの値が変わったら、Pass::write が捨てる。計算の外ではセルの値が変わるので、Pass の間だけ持つ
  indexes : Map[String, Array[(@core.Range, @formula.ColumnIndex)]]
}

///|
/// dirty の式を、シートの順と行の順に計算する。前のセルを読む式が多いので、この順にすると
/// 読む先がたいてい計算済みで、たどる深さが浅くなる。
fn Calc::run(
  self : Calc,
  dirty : @hashset.HashSet[CellKey],
  stale : Array[CellKey],
) -> Report {
  // 計算した式。循環のセルの控えを、この式の分だけ差し替える
  let computed = dirty.iter().collect()
  // 循環の式は、計算しても値を書かない。計算の前の依存のグラフ（評価で決まる参照は前の評価の範囲）で決める。
  // dirty は下流をたどって集めたので、dirty から依存のグラフでたどれる循環は dirty の中にある
  let in_cycles = (keys : Array[CellKey]) => {
    let g = self.graph_cycles()
    let out : @hashset.HashSet[CellKey] = @hashset.HashSet([])
    for k in keys {
      if g.contains(k) {
        out.insert(k)
      }
    }
    out
  }
  let mut known = in_cycles(computed)
  let mut report : Report? = None
  let mut dirty = dirty
  let mut stale = stale
  // 回数の限りに達しても範囲が決まらなかった、値が入ったか空になったセル
  let mut unsettled : Array[CellKey] = []
  let mut rounds = 0
  let mut owners : @hashset.HashSet[CellKey] = @hashset.HashSet([])
  while true {
    let (first, more) = self.run_once(dirty, stale, known)
    report = Some(
      match report {
        Some(r) => merge_reports(r, first)
        None => first
      },
    )
    let mut resized = more
    unsettled = []
    // こぼれる式の範囲が変わったら、値が入ったか空になったセルを読む式を計算し直す
    while resized.length() > 0 {
      let (d, s) = self.downstream([], resized, [], false)
      // 読む式が無ければ、範囲はもう決まっている（回数の限りの回でも、決まらなかったとは言わない）
      if d.length() == 0 && s.length() == 0 {
        break
      }
      // 範囲が互いに押し合う式が止まらないときのために、回数を限る
      if rounds >= spill_rounds {
        unsettled = resized
        break
      }
      computed.append(d.iter().collect())
      let (next, more) = self.run_once(d, s.iter().collect(), known)
      report = report.map(r => merge_reports(r, next))
      resized = more
      rounds += 1
    }
    // 評価で決まる参照が変わったので、循環を依存のグラフで決め直す。
    // 計算の前に循環と見て値を書かなかったが、もう循環でない式（OFFSET の範囲が外れた）は、下流ごと計算し直す。
    // 逆に計算の中で循環になった式は、値を書いた後なので、そのまま残す（Excel の「前回の計算値」）
    owners = in_cycles(computed)
    // 依存のグラフに載らない読み方（INDEX が切り出したセル）でできた循環は、計算の中で見つけたものを足す
    for k in report.unwrap().circular {
      owners.insert(k)
    }
    let released = known.iter().filter(k => !owners.contains(k)).collect()
    if released.is_empty() || rounds >= spill_rounds {
      break
    }
    let (d, s) = self.downstream(released, [], [], false)
    computed.append(d.iter().collect())
    dirty = d
    stale = s.iter().collect()
    known = owners
    rounds += 1
  }
  let mut report = report.unwrap()
  // 限りに達しても範囲が決まらない。その範囲のこぼれる式の持ち主を、循環参照として知らせる（値は最後の計算のまま）
  for k in unsettled {
    for a in self.arrays {
      if a.is_spill() && a.sheet == k.sheet && a.want.contains(k.at) {
        owners.insert(a.owner)
      }
    }
  }
  let rank = self.rank()
  report = { ..report, circular: owners.iter().collect(), }
  report.circular.sort_by_key(rank)
  if rounds > 0 {
    report.changed.sort_by_key(rank)
    report.stale.sort_by_key(e => rank(e.0))
  }
  for k in computed {
    self.circular.remove(k)
  }
  for k in report.circular {
    self.circular.insert(k)
  }
  report
}

///|
/// 知らせのセルの並べ方。シートの順、セルの順（CellRef の Compare。行、列の順）。
fn Calc::rank(self : Calc) -> (CellKey) -> (Int32, @core.CellRef) {
  let sheet_order = self.book.sheets().map(s => s.name())
  k => (sheet_order.search(k.sheet).unwrap_or(0), k.at)
}

///|
/// 続けて計算した 2 つの知らせを 1 つにする。skipped はブックの全部なので後の方を使う。
fn merge_reports(a : Report, b : Report) -> Report {
  let union = (x : Array[CellKey], y : Array[CellKey]) => {
    let seen : @hashset.HashSet[CellKey] = @hashset.HashSet(x)
    let out = x.copy()
    for k in y {
      if !seen.contains(k) {
        seen.insert(k)
        out.push(k)
      }
    }
    out
  }
  let seen : @hashset.HashSet[CellKey] = @hashset.HashSet(a.stale.map(e => e.0))
  let stale = a.stale.copy()
  for e in b.stale {
    if !seen.contains(e.0) {
      seen.insert(e.0)
      stale.push(e)
    }
  }
  {
    changed: union(a.changed, b.changed),
    circular: union(a.circular, b.circular),
    skipped: b.skipped,
    stale,
  }
}

///|
/// dirty の式を 1 回計算し、知らせと、こぼれる式の範囲が変わったセルを返す。
fn Calc::run_once(
  self : Calc,
  dirty : @hashset.HashSet[CellKey],
  stale : Array[CellKey],
  known : @hashset.HashSet[CellKey],
) -> (Report, Array[CellKey]) {
  let pass = {
    calc: self,
    dirty,
    marks: Map([]),
    stack: [],
    circular: @hashset.HashSet(known.iter().collect()),
    changed: [],
    resized: @hashset.HashSet([]),
    indexes: Map([]),
  }
  let rank = self.rank()
  let start = dirty.iter().collect()
  start.sort_by_key(rank)
  for k in self.topo_order(start, dirty) {
    pass.compute(k) |> ignore
  }
  pass.changed.sort_by_key(rank)
  // 計算の中で自分に戻ってきた式（Pass::compute が見つけたもの）。計算の前から循環と見ていた式は除く
  let circular = pass.circular.iter().filter(k => !known.contains(k)).collect()
  circular.sort_by_key(rank)
  let skipped = self.skipped.iter().map(e => (e.0, e.1.reason)).collect()
  skipped.sort_by_key(e => rank(e.0))
  let stale = stale.map(k => (k, self.skipped.get(k).unwrap().reason))
  stale.sort_by_key(e => rank(e.0))
  (
    { changed: pass.changed, circular, skipped, stale, },
    pass.resized.iter().collect(),
  )
}

///|
/// dirty の式を、静的な参照で読む先が先に来る順に並べる。compute は読む先を再帰で計算するので、
/// この順で呼ぶと再帰が浅くなる（ブラウザの js はスタックが浅く、上向きの数千段の鎖で溢れたため）。
/// 循環があっても止まり、循環の検出は compute に任せる。たどるのは明示のスタックで、再帰しない。
fn Calc::topo_order(
  self : Calc,
  start : Array[CellKey],
  dirty : @hashset.HashSet[CellKey],
) -> Array[CellKey] {
  // 下流へたどった帰りがけの順。逆にすると、読む先が先に来る
  let post : Array[CellKey] = []
  let seen : @hashset.HashSet[CellKey] = @hashset.HashSet([])
  // 組は、式と、その組を読む式の間の節にする。組を開くのは最初にたどり着いたときの 1 回で、ほかの式からの辺も
  // 同じ節を指すので落ちない（組を飛ばして辺を落とすと、範囲を読む式が鎖より先に並び、js のスタックが溢れた）
  let walk = self.walk()
  fn next_of(node : TopoNode) -> Array[TopoNode] {
    let out = []
    match node {
      Formula(k) =>
        self.each_group(k, g => if g.opened != walk.id { out.push(Readers(g)) })
      Readers(g) =>
        for t in g.targets {
          if dirty.contains(t) {
            out.push(Formula(t))
          }
        }
    }
    out
  }
  // まだ見ていない節なら、見たことにして真を返す
  fn visit(node : TopoNode) -> Bool {
    match node {
      Formula(k) => {
        if seen.contains(k) {
          return false
        }
        seen.insert(k)
      }
      Readers(g) => {
        if g.opened == walk.id {
          return false
        }
        g.opened = walk.id
      }
    }
    true
  }
  for root in start {
    if !visit(Formula(root)) {
      continue
    }
    let stack : Array[(TopoNode, Array[TopoNode], Int32)] = [
      (Formula(root), next_of(Formula(root)), 0),
    ]
    while stack.last() is Some((node, next, i)) {
      if i < next.length() {
        stack[stack.length() - 1] = (node, next, i + 1)
        let d = next[i]
        if visit(d) {
          stack.push((d, next_of(d), 0))
        }
      } else {
        if node is Formula(k) {
          post.push(k)
        }
        stack.pop() |> ignore
      }
    }
  }
  post.rev_in_place()
  post
}

///|
/// topo_order がたどる節。
priv enum TopoNode {
  Formula(CellKey)
  Readers(ReaderGroup)
}

///|
fn Calc::stored(self : Calc, key : CellKey) -> @core.Value {
  match self.sheets.get(key.sheet) {
    Some(s) =>
      match s.get(key.at) {
        Some(c) => c.value
        None => Empty
      }
    None => Empty
  }
}

///|
/// セルの値。計算し直す式なら、まだなら計算する。
fn Pass::value_of(self : Pass, key : CellKey) -> @core.Value {
  match self.calc.sheets.get(key.sheet) {
    Some(s) => self.value_in(s, key)
    None => Empty
  }
}

///|
/// key のセルの値。s は key のシート（引き直さないために呼ぶ側が渡す）。
fn Pass::value_in(self : Pass, s : @core.Sheet, key : CellKey) -> @core.Value {
  let cell = s.get(key.at)
  // 計算し直すのは式のセルだけなので、値のセルは dirty を引かずに返す（範囲を読む式で多く通る）
  if cell is Some({ formula: Some(_), .. }) && self.dirty.contains(key) {
    return self.compute(key)
  }
  for a in self.calc.arrays {
    if a.sheet == key.sheet &&
      a.range.contains(key.at) &&
      a.owner != key &&
      self.dirty.contains(a.owner) {
      self.compute(a.owner) |> ignore
      return self.calc.stored(key)
    }
  }
  match cell {
    Some(c) => c.value
    None => Empty
  }
}

///|
/// FIXME: 読む先のセルがまだ計算されていなければ、ここで再帰して計算する。依存のグラフの順（topo_order）で
/// 並べた式はたいてい済んでいるが、評価で決まる参照（OFFSET で下のセルを読む鎖を逆順に置く）は、初めの計算で
/// グラフに載らずにセルの数だけ再帰する。評価の深さの限り（@formula の max_eval_depth）は 1 つの式の中だけを
/// 数えるので効かない。5,000 セルの鎖は native で通り、50,000 セルは確かめていない（2026-12-06）。
fn Pass::compute(self : Pass, key : CellKey) -> @core.Value {
  match self.marks.get(key) {
    Some(Done) => return self.calc.stored(key)
    Some(Visiting) => {
      // 計算中のセルにもう一度来た。スタックの、そのセルから上が循環になっている
      match self.stack.search(key) {
        Some(i) =>
          for j = i; j < self.stack.length(); j = j + 1 {
            self.circular.insert(self.stack[j])
          }
        None => ()
      }
      return self.calc.stored(key)
    }
    None => ()
  }
  guard self.calc.formulas.get(key) is Some(fc) else {
    return self.calc.stored(key)
  }
  self.marks[key] = Visiting
  self.stack.push(key)
  let found : Array[(String, @core.Range)] = []
  let env = self.env(key, self.calc.dynamic_sink(found))
  let mut resize : (ArraySpan, SpillPlan)? = None
  // WHY 評価のたびに木を作る: 式ごとに木を持たないため（FormulaShape）。作るのは相対の参照から根までの節だけで、
  // 実際のブックの recalc_all と書き込みの時間は変わらなかった（2026-12-06、open-bench の calc の段）
  let expr = expr_of(key, fc)
  let results : Array[(CellKey, @core.Value)] = match fc.shape {
    Single => [(key, @formula.eval_value(expr, env))]
    Spans({ kind: Fixed, range, .. }) =>
      spread(key.sheet, range, @formula.evaluate(expr, env, array=true), env)
    Spans({ kind: Spill, .. } as a) => {
      let rows = spill_rows(@formula.evaluate(expr, env, array=true), env)
      let plan = spill_plan(
        a.owner.at,
        a.range,
        rows.length(),
        rows[0].length(),
        self.calc.occupied(a.sheet),
        fenced=self.calc.fenced(a.sheet),
      )
      resize = Some((a, plan))
      spill_values(a, plan, rows)
    }
  }
  self.stack.pop() |> ignore
  self.marks[key] = Done
  self.calc.remember_dynamic(key, fc, found)
  // 循環のセルは計算した値を書かない。Excel は反復計算が無効のとき「0 か前回の計算値」を出す
  // （Microsoft の "Remove or allow a circular reference"）。前の値の無いセル（打ったばかりの式）は 0 にする
  if self.circular.contains(key) {
    if self.calc.stored(key) is Empty {
      self.write(key, Number(0.0))
    }
    return self.calc.stored(key)
  }
  for e in results {
    self.write(e.0, e.1)
  }
  if resize is Some((a, plan)) {
    self.resize(a, plan)
  }
  results[0].1
}

///|
/// 値を書き、変わっていれば changed に載せる。配列数式の範囲のように、まだセルが無ければ作る。
fn Pass::write(self : Pass, key : CellKey, v : @core.Value) -> Unit {
  if self.calc.stored(key) == v {
    return
  }
  guard self.calc.sheets.get(key.sheet) is Some(s) else { return }
  let cell = match s.get(key.at) {
    Some(c) => c.with_value(v)
    None => {
      // 使っている範囲が広がるかもしれないので、控えた大きさを捨てる
      self.calc.extents.remove(key.sheet)
      @core.Cell::new(v)
    }
  }
  self.calc.writer.set(s, key.at, cell) |> ignore
  self.changed.push(key)
  self.calc.computed.insert(key)
  if self.indexes.get(key.sheet) is Some(list) {
    list.retain(e => !e.0.contains(key.at))
  }
}

///|
/// 完全一致の検索の索引を控えから返す。無ければ build で作って控える。
fn Pass::column_index(
  self : Pass,
  sheet : String,
  range : @core.Range,
  build : () -> @formula.ColumnIndex,
) -> @formula.ColumnIndex {
  guard self.calc.canonical(sheet) is Some(name) else { return build() }
  let list = match self.indexes.get(name) {
    Some(l) => l
    None => {
      let l = []
      self.indexes[name] = l
      l
    }
  }
  if list.search_by(e => e.0 == range) is Some(i) {
    return list[i].1
  }
  // 作る間に読んだセルの計算が Pass::write を通るので、控えに入れるのは作った後
  let ix = build()
  list.push((range, ix))
  ix
}

///|
/// 配列数式の結果を範囲のセルに配る。1 行か 1 列の結果は広げ、大きさの足りない所は #N/A にする。
fn spread(
  sheet : String,
  r : @core.Range,
  v : @formula.Val,
  env : @formula.Env,
) -> Array[(CellKey, @core.Value)] {
  let rows : Array[Array[@core.Value]] = match v {
    Arr(rows) => rows
    Scalar(x) => [[x]]
    Lambda(_) | Refs(_, _) | Ref3d(_, _) => [[Error(v.unvalued_error())]]
    Ref(s, rr) => {
      // 配る先の大きさの分だけ読む（`{=A:A}` で 1,048,576 行を読まない）
      let last_row = @cmp.minimum(
        rr.end.row,
        rr.start.row + r.end.row - r.start.row,
      )
      let last_col = @cmp.minimum(
        rr.end.col,
        rr.start.col + r.end.col - r.start.col,
      )
      let out = []
      for i = rr.start.row; i <= last_row; i = i + 1 {
        let row = []
        for j = rr.start.col; j <= last_col; j = j + 1 {
          row.push((env.get_cell)(s, { row: i, col: j, }))
        }
        out.push(row)
      }
      out
    }
  }
  let out = []
  for i = r.start.row; i <= r.end.row; i = i + 1 {
    for j = r.start.col; j <= r.end.col; j = j + 1 {
      let di = if rows.length() == 1 { 0 } else { i - r.start.row }
      let dj = if rows[0].length() == 1 { 0 } else { j - r.start.col }
      let x : @core.Value = if di < rows.length() && dj < rows[0].length() {
        match rows[di][dj] {
          Empty => Number(0.0)
          x => x
        }
      } else {
        Error(NA)
      }
      out.push(({ sheet, at: { row: i, col: j, }, }, x))
    }
  }
  out
}

///|
/// key のセルで式を評価する口。評価で作った参照は dynamic_ref に知らせる。
fn Pass::env(
  self : Pass,
  key : CellKey,
  dynamic_ref : (String, @core.Range) -> Unit,
) -> @formula.Env {
  let calc = self.calc
  let own = calc.sheets.get(key.sheet)
  {
    sheet: key.sheet,
    cell: key.at,
    today: calc.today,
    now: calc.now,
    date_system: calc.book.date_system(),
    get_cell: (sheet, at) => {
      // シートを書かない参照は、式のシートの名前（env の sheet）がそのまま来る
      if physical_equal(sheet, key.sheet) && own is Some(s) {
        return self.value_in(s, { sheet: key.sheet, at, })
      }
      match calc.canonical(sheet) {
        Some(name) => self.value_of({ sheet: name, at, })
        None => Empty
      }
    },
    sheet_extent: sheet => calc.extent(sheet),
    number_format: (sheet, at) => calc.number_format(sheet, at),
    external: n => calc.book.external(n),
    defined_name: (sheet, name) => {
      match sheet {
        None => calc.defined_name(key.sheet, name)
        Some(s) => calc.canonical(s).bind(s => calc.defined_name(s, name))
      }
    },
    dynamic_ref,
    spill_range: (sheet, at) => self.spill_range(sheet, at),
    row_visibility: (sheet, row) => calc.row_visibility(sheet, row),
    cell_formula: (sheet, at) => calc.formula_expr(sheet, at),
    cell_phonetic: (sheet, at) => {
      calc
      .canonical(sheet)
      .bind(name => calc.book.sheet(name))
      .bind(s => s.get(at))
      .bind(c => c.phonetic)
    },
    sheet_names: () => calc.book.sheets().map(s => s.name()),
    table: (name, at) => calc.book.table_for(name, key.sheet, at),
    column_index: if calc.column_indexes.val {
      Some((sheet, range, build) => self.column_index(sheet, range, build))
    } else {
      None
    },
  }
}

///|
/// at のセルを書いた後に、控えたシートの大きさを捨てるか決める。CellWriter::set はセルを消さないので、
/// 大きさは外に書いたときだけ広がり、縮まない。それ以外は、シートの全部のセルをなめ直さないように
/// 控えを残す（列全体の参照は大きさで切るので、控えは正確でなければならない）。
fn Calc::touch_extent(self : Calc, sheet : String, at : @core.CellRef) -> Unit {
  if self.extents.get(sheet) is Some(Some(e)) &&
    at.row < e.rows &&
    at.col < e.cols {
    return
  }
  self.extents.remove(sheet)
}

///|
fn Calc::extent(self : Calc, sheet : String) -> @formula.Extent? {
  guard self.canonical(sheet) is Some(name) else { return None }
  if self.extents.get(name) is Some(e) {
    return e
  }
  let e : @formula.Extent? = match self.sheets.get(name) {
    None => None
    Some(s) =>
      match s.used_range() {
        Some(r) => Some({ rows: r.end.row + 1, cols: r.end.col + 1, })
        None => Some({ rows: 0, cols: 0, })
      }
  }
  self.extents[name] = e
  e
}

///|
fn Calc::number_format(
  self : Calc,
  sheet : String,
  at : @core.CellRef,
) -> Result[@core.NumFmt, @core.NumFmtError] {
  self.book.styles.num_fmt_of(self.style_at(sheet, at))
}

///|
/// セルの表示の形式の番号（numFmtId）。0 は標準。
fn Calc::num_fmt_id_at(
  self : Calc,
  sheet : String,
  at : @core.CellRef,
) -> Int32 {
  match self.book.styles.cell_formats.get(self.style_at(sheet, at)) {
    Some(f) => f.num_fmt_id
    None => 0
  }
}

///|
/// セルの書式の番号（cellXfs の位置）。
fn Calc::style_at(self : Calc, sheet : String, at : @core.CellRef) -> Int32 {
  // セルが無ければ書式の番号 0（cellXfs の最初の xf）を使う
  match self.canonical(sheet) {
    Some(name) =>
      match self.sheets.get(name) {
        Some(s) =>
          match s.get(at) {
            Some(c) => c.style
            None => 0
          }
        None => 0
      }
    None => 0
  }
}
