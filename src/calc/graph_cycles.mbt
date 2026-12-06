///|
/// 依存のグラフ（Calc::cycles_from がたどる辺）の循環の控え。Calc::cycles_from(全部の式) の答えを、強連結成分ごとに持つ。
/// 書き込みのたびに全部の式をたどり直さないために置く。
/// 守る決まり: グラフの辺を変える操作は、辺の変わったセルを touch で知らせる。辺は、式のセルの有無と値を読む参照
/// （FormulaCell::value_precedents）、評価で決まった参照、配列数式とこぼれる式の範囲で決まる。知らせるのは、式のセルを置き換える
/// Calc::set_cell と Calc::reregister_moved、評価で決まった参照を覚え直す Calc::remember_dynamic、こぼれる式の範囲を
/// 変える Calc::set_spill_range の 4 か所。依存を全部作り直す Calc::build は reset で全部を決め直させる。
/// 控えは計算の中で見つける循環（INDEX が切り出したセル。Pass::compute）を持たない。
priv struct GraphCycles {
  /// 循環に入るセルから、その成分の番号
  comp_of : Map[CellKey, Int32]
  comps : Map[Int32, Array[CellKey]]
  mut next_id : Int32
  /// 辺の変わったセル。次に読むときに、このセルと、このセルを含んでいた成分の分だけ決め直す
  touched : @hashset.HashSet[CellKey]
  /// 全部の式で決め直す（build の後）
  mut all : Bool
}

///|
fn GraphCycles::new() -> GraphCycles {
  {
    comp_of: Map([]),
    comps: Map([]),
    next_id: 0,
    touched: @hashset.HashSet([]),
    all: true,
  }
}

///|
fn GraphCycles::touch(self : GraphCycles, key : CellKey) -> Unit {
  if !self.all {
    self.touched.insert(key)
  }
}

///|
fn GraphCycles::reset(self : GraphCycles) -> Unit {
  self.all = true
  self.touched.clear()
}

///|
fn GraphCycles::remove_comp(self : GraphCycles, id : Int32) -> Array[CellKey] {
  guard self.comps.get(id) is Some(members) else { return [] }
  self.comps.remove(id)
  for m in members {
    self.comp_of.remove(m)
  }
  members
}

///|
fn GraphCycles::add_comp(self : GraphCycles, members : Array[CellKey]) -> Unit {
  // 前の成分が新しい成分に呑まれた（新しい辺で 2 つの成分がつながった）。強連結成分は丸ごと呑まれるので、前の成分を外す
  for m in members {
    if self.comp_of.get(m) is Some(old) {
      self.remove_comp(old) |> ignore
    }
  }
  let id = self.next_id
  self.next_id += 1
  self.comps[id] = members
  for m in members {
    self.comp_of[m] = id
  }
}

///|
/// 依存のグラフで循環に入るセルの控えを、知らされた分だけ決め直して返す。
/// 新しい循環は辺の変わったセルを通るので、そのセルから下流へたどれば見つかる。壊れたかもしれない循環は、
/// 辺の変わったセルを含んでいた成分なので、その成分の全部のセルからたどり直す。ほかの成分は変わらない。
fn Calc::graph_cycles(self : Calc) -> GraphCycles {
  let g = self.graph_cycles
  if g.all {
    g.comp_of.clear()
    g.comps.clear()
    g.all = false
    for comp in self.cycles_from(self.formulas.keys().collect()) {
      g.add_comp(comp)
    }
    return g
  }
  if g.touched.is_empty() {
    return g
  }
  let roots : @hashset.HashSet[CellKey] = @hashset.HashSet([])
  for k in g.touched {
    roots.insert(k)
    if g.comp_of.get(k) is Some(id) {
      for m in g.remove_comp(id) {
        roots.insert(m)
      }
    }
  }
  g.touched.clear()
  let start = roots.iter().filter(k => self.formulas.contains(k)).collect()
  for comp in self.cycles_from(start) {
    g.add_comp(comp)
  }
  g
}

///|
fn GraphCycles::contains(self : GraphCycles, key : CellKey) -> Bool {
  self.comp_of.contains(key)
}
