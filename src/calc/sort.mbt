///|
/// 行の並べ替え（@core.RowOrder）を当てる唯一の入口。Workbook::apply_row_order を直に呼ぶと依存の逆引きが古くなる。
/// 動いた式の相対の参照を行の差だけずらし（@formula.sort_rewrite）、依存を作り直し、動いた式と、範囲を読む式と、
/// 空いたか埋まったセルに塞がれうるこぼれる式と、それらの下流を計算し直す。依存を作り直すので、評価で決まる参照と
/// 揮発性の関数は全部計算し直す。
/// 書き戻せない並べ替え（表やメモのあるシートなど）も通るので、受ける口（サーバー）は先に src/xlsx の Book::check_sort で確かめる。
pub fn Calc::sort_rows(
  self : Calc,
  order : @core.RowOrder,
) -> Result[(Report, @core.RowOrderReport), CalcError] {
  guard self.canonical(order.sheet) is Some(sheet) else {
    return Err(NoSheet(order.sheet))
  }
  let order = { ..order, sheet, }
  let range = order.range
  let done = self.book.apply_row_order(
    order,
    @formula.sort_rewrite(read=self.reader()),
  )
  let report = match done {
    Ok(r) => r
    Err(e) => return Err(Model(e))
  }
  self.extents.clear()
  self.build()
  // 循環のセルの控えを、並べ替えの後の番地に移す。式が変わったセルは下の計算が決め直す
  let circular = self.circular
    .iter()
    .map(k => {
      match order.moved(k.sheet, k.at) {
        Some(at) => { sheet: k.sheet, at, }
        None => k
      }
    })
    .collect()
  self.circular.clear()
  for k in circular {
    self.circular.insert(k)
  }
  // 動いた式（行の変わったセルの式）
  let seeds : Array[CellKey] = []
  for k, _ in self.formulas {
    if k.sheet == sheet &&
      range.contains(k.at) &&
      order.rows[k.at.row - range.start.row] != k.at.row {
      seeds.push(k)
    }
  }
  let seen : @hashset.HashSet[CellKey] = @hashset.HashSet(seeds)
  // 範囲のセルが空いたか埋まった。こぼしたい範囲が掛かるこぼれる式は、塞がれ方が変わりうる
  // （範囲の移動と同じ決め方。#SPILL! の持ち主は want を知らないことがある）
  for a in self.arrays {
    if a.is_spill() &&
      a.sheet == sheet &&
      !seen.contains(a.owner) &&
      (
        a.want.overlaps(range) ||
        (
          self.stored(a.owner) is Error(Spill) &&
          a.owner.at.row <= range.end.row &&
          a.owner.at.col <= range.end.col
        )
      ) {
      seeds.push(a.owner)
    }
  }
  let recalc = self.recalc_from(seeds, [], changed_ranges=[(sheet, range)])
  Ok((recalc, report))
}
