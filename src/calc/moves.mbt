///|
/// 範囲の移動（@core.RangeMove。Excel の切り取りと貼り付け）を当て、変わった式の依存を登録し直し、要る式だけを計算し直す。
/// 計算し直すのは、参照が動いて綴りの変わった式、動いた式、先の範囲とこぼれた範囲が重なる式（塞がれて #SPILL! になる）、
/// 空いた元の範囲に塞がれていたこぼれる式、移動の前と後に元の範囲と先の範囲を読む式（名前を通して読む式と、評価で決まる参照で
/// 読む式も）、綴りの変わった名前を使う式と、揮発性の関数と、それらの下流。名前が変わったときは依存を全部作り直すので、
/// 評価で決まる参照を持つ式も全部計算し直す。
/// 書き戻せない移動（表やメモのあるシートなど）も通るので、受ける口（サーバー）は先に src/xlsx の Book::check_move で確かめる。
/// 元に戻すための控え（Calc::undo_move に渡す）も返す。
pub fn Calc::move_range(
  self : Calc,
  mv : @core.RangeMove,
) -> Result[(Report, @core.MoveReport, @core.MovedRange), CalcError] {
  self
  .apply(Move(mv))
  .map(p => {
    // 範囲の移動は、core の CellWriter::apply_with_undo が必ず控えを返す
    guard p.1.restorable is Some(Moved(moved)) else {
      abort("範囲の移動に元に戻す控えが無い")
    }
    (p.0, p.1.report.move_report(), moved)
  })
}

///|
/// 範囲の移動を元に戻す（CellWriter::undo_move）。返すのは、計算し直した結果と、逆向きの移動の結果と、書き戻さなかった部分
/// （移動の後にほかで変わったもの）。
pub fn Calc::undo_move(
  self : Calc,
  moved : @core.MovedRange,
) -> Result[(Report, @core.MoveReport, Array[@core.NotRestored]), CalcError] {
  self.undo(Moved(moved)).map(p => (p.0, p.1.report.move_report(), p.1.skipped))
}

///|
/// 範囲の移動の後に、式の変わりうるセルだけを登録し直す（Calc::build の代わり）。式が変わりうるのは、
/// 元と先の範囲のセル（動いたか、消えたか、置かれた）と、綴りの変わった式（rewritten）だけ。
/// 名前が変わったときは使わない（名前を通して読む式の依存が変わる）。
fn Calc::reregister_moved(
  self : Calc,
  mv : @core.RangeMove,
  rewritten : Array[@core.FormulaChange],
) -> Unit {
  let (from_sheet, from, to_sheet, dest) = (
    mv.from_sheet,
    mv.from,
    mv.to_sheet,
    mv.dest(),
  )
  let in_ranges = (k : CellKey) => {
    (k.sheet == from_sheet && from.contains(k.at)) ||
    (k.sheet == to_sheet && dest.contains(k.at))
  }
  let keys : @hashset.HashSet[CellKey] = @hashset.HashSet([])
  for k, _ in self.formulas {
    if in_ranges(k) {
      keys.insert(k)
    }
  }
  for k, _ in self.skipped {
    if in_ranges(k) {
      keys.insert(k)
    }
  }
  for r in [(from_sheet, from), (to_sheet, dest)] {
    if self.sheets.get(r.0) is Some(s) {
      for p in s.cells_within(r.1) {
        if p.1.formula is Some(_) {
          keys.insert({ sheet: r.0, at: p.0, })
        }
      }
    }
  }
  for f in rewritten {
    if self.canonical(f.sheet) is Some(sheet) {
      keys.insert({ sheet, at: f.at, })
    }
  }
  for k in keys {
    self.unindex(k)
    self.formulas.remove(k)
    self.skipped.remove(k)
    self.graph_cycles.touch(k)
  }
  self.arrays.retain(a => !keys.contains(a.owner))
  for k in keys {
    if self.sheets.get(k.sheet).bind(s => s.get(k.at))
      is Some({ formula: Some(f), .. }) {
      self.register(k, f)
    }
  }
}

///|
/// 範囲の移動（シート名はブックの綴り）で、元と先の範囲の外で apply_move が見るセル（@core.MoveReach）。
/// 綴りが変わりうるのは、元か先の範囲を参照する式だけなので、静的な参照の逆引きから引く（名前を通して読む式も入るが、
/// 余分なだけで害は無い）。読む先の分からない計算しない式と、配列数式とこぼれる式の持ち主は、全部入れる。
fn Calc::move_reach(self : Calc, mv : @core.RangeMove) -> @core.MoveReach {
  let out : Array[(String, @core.CellRef)] = []
  let add = (k : CellKey) => out.push((k.sheet, k.at))
  dependents_in_range(self.index, mv.from_sheet, mv.from, add)
  dependents_in_range(self.index, mv.to_sheet, mv.dest(), add)
  for k, _ in self.skipped {
    add(k)
  }
  for a in self.arrays {
    add(a.owner)
  }
  Cells(out)
}

///|
/// sheet の range のセルが空くか埋まったとき、塞がれ方の変わりうるこぼれる式の持ち主。こぼしたい範囲が range に
/// 掛かる式と、#SPILL! の持ち主で range が持ち主から右下に掛かる式（#SPILL! の持ち主は want を知らないことがある）。
/// 1 つのセルが変わったときの同じ決め方は Calc::downstream にある。範囲の移動と並べ替え、結合と解除が使う。
fn Calc::spills_over(
  self : Calc,
  sheet : String,
  range : @core.Range,
) -> Array[CellKey] {
  self.arrays
  .filter(a => {
    a.is_spill() &&
    a.sheet == sheet &&
    (
      a.want.overlaps(range) ||
      (
        self.stored(a.owner) is Error(Spill) &&
        a.owner.at.row <= range.end.row &&
        a.owner.at.col <= range.end.col
      )
    )
  })
  .map(a => a.owner)
}
