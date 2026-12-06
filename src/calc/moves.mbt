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
  defer self.lent.clear()
  let (report, moved_report, moved) = match
    self.after_move(mv, (mv, reach) => {
      self.book.move_with_undo(
        mv,
        @formula.move_rewrite(mv, read=self.reader()),
        reach~,
      )
    }) {
    Ok(r) => r
    Err(e) => return Err(e)
  }
  // 移動の直後に先か元の範囲を読む式を控える。逆向きの移動が綴りを変えうるのは、これらの式だけ
  let back = moved.restoring_move()
  let keep = (k : CellKey) => {
    if self.book.sheet(k.sheet).bind(s => s.get(k.at))
      is Some({ formula: Some(f), .. }) {
      moved.keep_formula(k.sheet, k.at, f.text)
    }
  }
  for r in [(back.from_sheet, back.from), (back.to_sheet, back.dest())] {
    dependents_in_range(self.index, r.0, r.1, keep)
    dependents_in_range(self.dynamic_index, r.0, r.1, keep)
  }
  Ok((report, moved_report, moved))
}

///|
/// 範囲の移動を元に戻す（Workbook::undo_move）。返すのは、計算し直した結果と、逆向きの移動の結果と、書き戻さなかった部分
/// （移動の後にほかで変わったもの）。
pub fn Calc::undo_move(
  self : Calc,
  moved : @core.MovedRange,
) -> Result[(Report, @core.MoveReport, Array[@core.NotRestored]), CalcError] {
  defer self.lent.clear()
  self.after_move(moved.restoring_move(), (mv, reach) => {
    self.book.undo_move(
      moved,
      @formula.move_rewrite(mv, read=self.reader()),
      reach~,
    )
  })
}

///|
/// 範囲の移動（apply で当てる。受け取るのはシート名をブックの綴りにそろえた移動）の前後の、こぼれる式の片付け、
/// 依存の作り直し、計算し直し。apply の返す T（控えか、書き戻さなかった部分）はそのまま返す。
fn[T] Calc::after_move(
  self : Calc,
  mv : @core.RangeMove,
  apply : (@core.RangeMove, @core.MoveReach) -> Result[
    (@core.MoveReport, T),
    @core.ModelError,
  ],
) -> Result[(Report, @core.MoveReport, T), CalcError] {
  guard self.canonical(mv.from_sheet) is Some(from_sheet) else {
    return Err(NoSheet(mv.from_sheet))
  }
  guard self.canonical(mv.to_sheet) is Some(to_sheet) else {
    return Err(NoSheet(mv.to_sheet))
  }
  let mv = { ..mv, from_sheet, to_sheet, }
  let dest = mv.dest()
  // 元の範囲の中のこぼれる式は、前にこぼした値（持ち主の外）を先に空にする。動いた先で計算し直してこぼし直す。
  // 空にするのは、apply_move が断らないと分かってから（断るならブックを変えない）
  let spills = self.arrays.filter(a => {
    a.is_spill() && a.sheet == from_sheet && mv.from.contains(a.owner.at)
  })
  // 先の範囲で上書きされる、こぼれる式の持ち主。持ち主が消えるので、先の範囲の外へこぼした値を空にする
  let dead = self.arrays.filter(a => {
    a.is_spill() &&
    a.sheet == to_sheet &&
    dest.contains(a.owner.at) &&
    !(mv.same_sheet() && mv.from.contains(a.owner.at))
  })
  // 元と先の範囲を、移動の前に読んでいた式（移動の前の番地）。名前を通して読む式は、名前が書き換わっても綴りが
  // 変わらず、作り直した依存では上書きされたセルを読まないので、ここで拾う
  let readers : Array[CellKey] = []
  let add_reader = (k : CellKey) => if !readers.contains(k) { readers.push(k) }
  for r in [(from_sheet, mv.from), (to_sheet, dest)] {
    dependents_in_range(self.index, r.0, r.1, add_reader)
    dependents_in_range(self.dynamic_index, r.0, r.1, add_reader)
  }
  let names_before = self.book.defined_names()
  let (report, extra) = match apply(mv, self.move_reach(mv)) {
    Ok(r) => r
    Err(e) => return Err(Model(e))
  }
  let cleared : Array[(CellKey, @core.Value)] = []
  if self.sheets.get(from_sheet) is Some(s) {
    for a in spills {
      let r = a.range
      for i = r.start.row; i <= r.end.row; i = i + 1 {
        for j = r.start.col; j <= r.end.col; j = j + 1 {
          let at : @core.CellRef = { row: i, col: j, }
          // 元の範囲のセルは動き、同じシートの先の範囲のセルは置いたセルなので、どちらも触らない
          if at == a.owner.at ||
            mv.from.contains(at) ||
            (mv.same_sheet() && dest.contains(at)) {
            continue
          }
          if s.get(at) is Some({ formula: None, value: v, .. } as cell) &&
            v != Empty {
            s.set(at, cell.with_value(Empty)).unwrap()
            cleared.push(({ sheet: from_sheet, at, }, v))
          }
        }
      }
    }
  }
  if self.sheets.get(to_sheet) is Some(s) {
    for a in dead {
      let r = a.range
      for i = r.start.row; i <= r.end.row; i = i + 1 {
        for j = r.start.col; j <= r.end.col; j = j + 1 {
          let at : @core.CellRef = { row: i, col: j, }
          // 先の範囲のセルは置いたセル、同じシートの元の範囲のセルは動いたので、どちらも触らない
          if dest.contains(at) || (mv.same_sheet() && mv.from.contains(at)) {
            continue
          }
          if s.get(at) is Some({ formula: None, value: v, .. } as cell) &&
            v != Empty {
            s.set(at, cell.with_value(Empty)).unwrap()
            cleared.push(({ sheet: to_sheet, at, }, v))
          }
        }
      }
    }
  }
  // 動いたこぼれる式のこぼした値は、先の範囲へ一緒に動いた。持ち主を計算し直すときに塞ぐセルと見ないよう空にする
  if self.sheets.get(to_sheet) is Some(s) {
    let (dr, dc) = mv.delta()
    for a in spills {
      let owner : @core.CellRef = {
        row: a.owner.at.row + dr,
        col: a.owner.at.col + dc,
      }
      for i = a.range.start.row; i <= a.range.end.row; i = i + 1 {
        for j = a.range.start.col; j <= a.range.end.col; j = j + 1 {
          let at : @core.CellRef = { row: i + dr, col: j + dc, }
          if at == owner || !mv.from.contains({ row: i, col: j, }) {
            continue
          }
          if s.get(at) is Some({ formula: None, value: v, .. } as cell) &&
            v != Empty {
            s.set(at, cell.with_value(Empty)).unwrap()
            cleared.push(({ sheet: to_sheet, at, }, v))
          }
        }
      }
    }
  }
  // 先の範囲とこぼれた範囲が重なる、元の範囲の外の持ち主。先に置いたセルが塞ぐので計算し直す
  let blocked = self.arrays
    .filter(a => {
      a.is_spill() &&
      a.sheet == to_sheet &&
      a.range.overlaps(dest) &&
      !(mv.same_sheet() && mv.from.contains(a.owner.at)) &&
      !dest.contains(a.owner.at)
    })
    .map(a => a.owner)
  self.extents.clear()
  // 名前が変わると、名前を通して読む式の依存も変わるので、全部を作り直す
  if self.book.defined_names() == names_before {
    self.reregister_moved(from_sheet, mv.from, to_sheet, dest, report)
  } else {
    self.build()
  }
  // 循環のセルと計算したセルの控えを、移動の後の番地に移す。上書きされたセルは外す。式が変わったセルは下の計算が決め直す
  self.shift_marks(k => {
    match mv.moved(k.sheet, k.at) {
      Some(at) => Some({ sheet: to_sheet, at, })
      None => if mv.overwritten(k.sheet, k.at) { None } else { Some(k) }
    }
  })
  let seeds : Array[CellKey] = report.rewritten.map(p => {
    sheet: p.sheet,
    at: p.at,
  })
  for k, _ in self.formulas {
    if k.sheet == to_sheet && dest.contains(k.at) && !seeds.contains(k) {
      seeds.push(k)
    }
  }
  for k in blocked {
    if !seeds.contains(k) {
      seeds.push(k)
    }
  }
  for k in readers {
    let at = match mv.moved(k.sheet, k.at) {
      Some(at) => Some({ sheet: to_sheet, at, })
      None => if mv.overwritten(k.sheet, k.at) { None } else { Some(k) }
    }
    if at is Some(k) && self.formulas.contains(k) && !seeds.contains(k) {
      seeds.push(k)
    }
  }
  for k in self.name_readers(names_before) {
    if !seeds.contains(k) {
      seeds.push(k)
    }
  }
  // 空いた元の範囲が、こぼしたい範囲を塞いでいたかもしれない
  for k in self.spills_over(from_sheet, mv.from) {
    if !seeds.contains(k) {
      seeds.push(k)
    }
  }
  let changed_values : Array[CellKey] = cleared.map(c => c.0)
  let recalc = self.recalc_from(
    seeds,
    changed_values,
    changed_ranges=report.changed,
  )
  Ok((self.with_cleared(recalc, cleared), report, extra))
}

///|
/// 範囲の移動の後に、式の変わりうるセルだけを登録し直す（Calc::build の代わり）。式が変わりうるのは、
/// 元と先の範囲のセル（動いたか、消えたか、置かれた）と、綴りの変わった式（report.rewritten）だけ。
/// 名前が変わったときは使わない（名前を通して読む式の依存が変わる）。
fn Calc::reregister_moved(
  self : Calc,
  from_sheet : String,
  from : @core.Range,
  to_sheet : String,
  dest : @core.Range,
  report : @core.MoveReport,
) -> Unit {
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
  for f in report.rewritten {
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
/// 1 つのセルが変わったときの同じ決め方は Calc::downstream にある。範囲の移動と並べ替えが使う。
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
