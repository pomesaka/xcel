///|
/// セルの番地につく控え（循環のセルと、計算したセルの印）を、編集の後の番地に移す。moved が None を返したセルは外す。
fn Calc::shift_marks(self : Calc, moved : (CellKey) -> CellKey?) -> Unit {
  for set in [self.circular, self.computed] {
    let next = set.iter().filter_map(moved).collect()
    set.clear()
    for k in next {
      set.insert(k)
    }
  }
}

///|
/// 行の挿入か削除（@core.LineEdit）を当て、依存を作り直し、要る式だけを計算し直す。
/// 計算し直すのは、参照がずれて綴りの変わった式、位置で値の変わる式（ROW() のような）が動いたもの、
/// 動いたか消えたセルの位置を読む式（`SUM(A:A)` のように綴りの変わらない式も）、綴りの変わった名前を使う式
/// （Calc::name_readers）と、それらの下流。
/// 依存を作り直すので、評価で決まる参照（OFFSET など）を持つ式と揮発性の関数は、読む先をまだ覚えていない式として
/// 編集のたびに全部計算し直す。ほかの式は今の値を残す。
/// 書き戻せない編集（表のあるシートなど）は通るので、受ける口（サーバー）は先に src/xlsx の Book::check_line_edit で確かめる。
/// 削除なら、元に戻すための控え（Calc::undo_delete に渡す）も返す。挿入では None。
pub fn Calc::edit_lines(
  self : Calc,
  sheet : String,
  edit : @core.LineEdit,
) -> Result[(Report, @core.DeletedLines?), CalcError] {
  self
  .apply(Lines(sheet, edit))
  .map(p => {
    let d = match p.1.restorable {
      Some(Deleted(d)) => Some(d)
      _ => None
    }
    (p.0, d)
  })
}

///|
/// 行か列の削除を元に戻す（CellWriter::undo_delete）。返すのは、計算し直した結果と、書き戻さなかった部分
/// （削除の後にほかで変わったもの）。削除の後に番地のずれる編集があったら呼ばない（呼ぶ側が版で止める）。
pub fn Calc::undo_delete(
  self : Calc,
  deleted : @core.DeletedLines,
) -> Result[(Report, Array[@core.NotRestored]), CalcError] {
  self.undo(Deleted(deleted)).map(p => (p.0, p.1.skipped))
}

///|
/// 番地を変える編集（Calc::apply）か、元に戻す（Calc::undo）の結果。
pub struct EditDone {
  /// ブックに当てた編集の報告（@core.CellWriter::apply）
  report : @core.EditReport
  /// 元に戻すための控え。行か列の削除と範囲の移動だけ。元に戻したときは None
  restorable : @core.Restorable?
  /// 元に戻したときに、書き戻さなかった部分（編集の後にほかで変わったもの）
  skipped : Array[@core.NotRestored]
}

///|
/// 計算し直す式。足した順に持ち、同じセルを 2 度持たない。
priv struct Seeds {
  seen : @hashset.HashSet[CellKey]
  order : Array[CellKey]
}

///|
fn Seeds::new() -> Seeds {
  { seen: @hashset.HashSet([]), order: [], }
}

///|
fn Seeds::add(self : Seeds, k : CellKey) -> Unit {
  if !self.seen.contains(k) {
    self.seen.insert(k)
    self.order.push(k)
  }
}

///|
/// 編集で変わる、こぼれる式の扱い。編集の前に決める（Calc::before）。
priv enum SpillFate {
  /// 持ち主が消えるこぼれる式の、こぼした範囲（編集の後の番地）。こぼした値が残るので空にする
  Orphaned(String, @core.Range)
  /// 範囲の移動で動くこぼれる式（持ち主と、こぼした範囲。移動の前の番地）。元に残るこぼした値と、一緒に動いた
  /// こぼした値を空にする。持ち主は動いた先で計算し直してこぼし直す
  Carried(CellKey, @core.Range)
  /// 範囲の移動の先の範囲に、こぼした範囲を塞がれる持ち主（動かない）。こぼした値を空にして範囲を持ち主だけにし
  /// （Calc::give_way）、計算し直す。範囲は先の範囲（置いたセル。持ち主と同じシート）で、give_way はそこを消さない
  Blocked(CellKey, @core.Range)
  /// セルが空いたか埋まった範囲。こぼしたい範囲が掛かる持ち主は塞がれ方が変わりうるので、依存を作り直した後に
  /// 引いて計算し直す（Calc::spills_over）
  Uncovered(String, @core.Range)
}

///|
/// 動いた式（EditReport.moved）のうち、計算し直すもの。
priv enum MovedSeeds {
  /// 全部（範囲の移動と並べ替え。動いた先で塞がれ方や読む値が変わりうる）
  AllMoved
  /// 位置で値の変わる式（ROW() のような）だけ（行の編集。平行に動いた式は同じセルを読む）
  ByPosition
}

///|
/// 編集の後に計算し直すか。
/// FIXME: INDIRECT のように文字でシートを指す式は、シートの追加（その名前を指していた #REF! が読めるようになる）、
/// 名前の変更、削除で値が変わりうるのに、ここでは計算し直さない（IfSeeds の削除も、参照で指す式だけを拾う）。
/// cmd/xcel-serve/sheets.mbt の今の手順も同じ。シートを消しても INDIRECT("Zeta!A1") は前の値のまま、足しても
/// INDIRECT("New!A1") は #REF! のままになる（全部を計算し直すと #REF! と 0 になる）。SHEET("名前") も同じく、名前の変更では
/// 計算し直さない（追加、削除、並べ替えでは SHEET を呼ぶ式を全部拾う）
priv enum Recalc {
  /// いつも（揮発性の関数と評価で決まる参照も計算し直す）
  Always
  /// 計算し直す式があるときだけ（シートの削除、並べ替え、追加。サーバーが読む式だけを書き直していた形と同じ）
  IfSeeds
  /// 計算しない（シートの名前の変更は、参照の先を変えない）
  Never
}

///|
/// 編集の前に控える、計算し直す式を決める材料。編集の種類ごとの違いはここで決め、Calc::finish はこれを読む。
priv struct Before {
  /// 編集の前に、編集で動くか上書きされるか消える所を読んでいた式（編集の前の番地）。名前を通して読む式は、名前が
  /// 書き換わっても綴りが変わらず、作り直した依存では上書きされたセルを読まないので、ここで拾う
  readers : Seeds
  spills : Array[SpillFate]
  /// こぼした値を空にするときに触らない範囲（範囲の移動で置いたセルと、空けたセル）
  kept : Array[(String, @core.Range)]
  moved : MovedSeeds
  /// 値の変わった範囲。None なら報告の EditReport.changed（並べ替えは、行が動かなくても範囲を読む式を計算し直す）
  ranges : Array[(String, @core.Range)]?
  recalc : Recalc
}

///|
/// 番地を変える編集（@core.BookEdit）を当てる唯一の入口。式の書き換えを作って（Calc::rewrites_for）ブックに当て、
/// 依存を作り直し、要る式だけを計算し直す（Calc::finish）。断るときはブックを変えない
/// （行の編集で、表の計算列を書くのを断ったときを除く）。
/// 書き戻せない編集も通るので、受ける口（サーバー）は先に src/xlsx の Book::check_* で確かめる。
pub fn Calc::apply(
  self : Calc,
  edit : @core.BookEdit,
) -> Result[(Report, EditDone), CalcError] {
  defer self.lent.clear()
  let edit = match self.canonical_edit(edit) {
    Ok(e) => e
    Err(e) => return Err(e)
  }
  // 表の列を消すなら、消える列を名指す式が無いかを先に確かめる
  if edit is Lines(name, line_edit) &&
    self.book.check_column_deletes(name, line_edit, (t, c) => {
      @formula.column_rewrite(t, c, None, read=self.reader())
    })
    is Err(refused) {
    return Err(Model(refused))
  }
  let before = self.before(edit)
  let rw = self.rewrites_for(edit)
  let (report, restorable) = match
    self.writer.apply_with_undo(edit, rw, reach=self.reach_of(edit)) {
    Ok(p) => p
    Err(e) => return Err(Model(e))
  }
  // 表に足したデータの行の計算列に式を書く。依存を作り直す前なので依存に入り、計算し直す。
  // 行の編集の書き換え（rewrites_for）は必ず shift を持つ。
  // 計算列を書く段は断らない（計画が同じ綴りを同じ読み方で先に読んで断る。tables_test で固めた）。
  // FIXME: 計算列を書く段を EditPlan に入れ、commit を断らない形にする（公開の薄い関数を消すときに一緒に）。
  // 下の Err には今は届かない。届けば、行の編集を当てて記録したまま、依存を作り直さずに返る
  let extra = []
  if edit is Lines(name, e) && rw.shift is Some(shift) {
    match self.writer.fill_calculated_rows(name, e, shift) {
      Ok(cells) =>
        for at in cells {
          extra.push({ sheet: name, at, })
        }
      Err(e) => return Err(Model(e))
    }
  }
  let recalc = self.finish(edit, report, before, extra)
  // 移動の直後に先か元の範囲を読む式を控える。逆向きの移動が綴りを変えうるのは、これらの式だけ
  if restorable is Some(Moved(moved)) {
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
  }
  Ok((recalc, { report, restorable, skipped: [], }))
}

///|
/// 行か列の削除か、範囲の移動を元に戻す（@core.CellWriter::undo）。削除の後に番地のずれる編集があったら呼ばない
/// （呼ぶ側が版で止める）。EditDone の skipped は書き戻さなかった部分。
pub fn Calc::undo(
  self : Calc,
  r : @core.Restorable,
) -> Result[(Report, EditDone), CalcError] {
  defer self.lent.clear()
  let edit = match r {
    Deleted(d) =>
      match self.canonical(d.sheet()) {
        Some(name) => @core.BookEdit::Lines(name, d.restoring_edit())
        None => return Err(NoSheet(d.sheet()))
      }
    Moved(m) =>
      match self.canonical_edit(Move(m.restoring_move())) {
        Ok(e) => e
        Err(e) => return Err(e)
      }
  }
  let before = self.before(edit)
  let rw = self.rewrites_for(edit)
  let (report, skipped) = match
    self.writer.undo(r, rw, reach=self.reach_of(edit)) {
    Ok(p) => p
    Err(e) => return Err(Model(e))
  }
  let recalc = self.finish(edit, report, before, [])
  Ok((recalc, { report, restorable: None, skipped, }))
}

///|
/// 編集のシートの名前をブックの綴りにそろえる。シートが無ければ断る。足すシートの名前は core が確かめる。
fn Calc::canonical_edit(
  self : Calc,
  edit : @core.BookEdit,
) -> Result[@core.BookEdit, CalcError] {
  match edit {
    Lines(sheet, e) =>
      match self.canonical(sheet) {
        Some(name) => Ok(Lines(name, e))
        None => Err(NoSheet(sheet))
      }
    Move(mv) => {
      guard self.canonical(mv.from_sheet) is Some(from_sheet) else {
        return Err(NoSheet(mv.from_sheet))
      }
      guard self.canonical(mv.to_sheet) is Some(to_sheet) else {
        return Err(NoSheet(mv.to_sheet))
      }
      Ok(Move({ ..mv, from_sheet, to_sheet, }))
    }
    Sort(order) =>
      match self.canonical(order.sheet) {
        Some(sheet) => Ok(Sort({ ..order, sheet, }))
        None => Err(NoSheet(order.sheet))
      }
    Sheet(Rename(from~, to~)) =>
      match self.canonical(from) {
        Some(from) => Ok(Sheet(Rename(from~, to~)))
        None => Err(NoSheet(from))
      }
    Sheet(Delete(name~)) =>
      match self.canonical(name) {
        Some(name) => Ok(Sheet(Delete(name~)))
        None => Err(NoSheet(name))
      }
    Sheet(Move(name~, from~, to~)) =>
      match self.canonical(name) {
        Some(name) => Ok(Sheet(Move(name~, from~, to~)))
        None => Err(NoSheet(name))
      }
    Sheet(Add(..)) => Ok(edit)
  }
}

///|
/// 編集の式の書き換え。src/formula の *_rewrite を編集に合わせて呼ぶのは、ここだけ。
fn Calc::rewrites_for(self : Calc, edit : @core.BookEdit) -> @core.Rewrites {
  match edit {
    Lines(name, e) => {
      let r = @formula.line_edit_rewrite(name, e, read=self.reader())
      {
        stay: r,
        moving: r,
        shift: Some(@formula.formula_shift(read=self.reader())),
      }
    }
    Sheet(e) => {
      let r = @formula.sheet_edit_rewrite(
        e,
        sheets=self.book.sheets().map(s => s.name()),
      )
      { stay: r, moving: r, shift: None, }
    }
    Move(mv) => @formula.move_rewrite(mv, read=self.reader()).rewrites()
    Sort(_) => {
      let r = @formula.sort_rewrite(read=self.reader())
      { stay: r, moving: r, shift: None, }
    }
  }
}

///|
/// 編集で、元と先の範囲の外に core が見るセル（範囲の移動だけ。ほかは全部）。
fn Calc::reach_of(self : Calc, edit : @core.BookEdit) -> @core.MoveReach {
  match edit {
    Move(mv) => self.move_reach(mv)
    _ => Everywhere
  }
}

///|
/// 編集の前に控えるもの（edit のシートの名前はブックの綴り）。
fn Calc::before(self : Calc, edit : @core.BookEdit) -> Before {
  let readers = Seeds::new()
  let spills = []
  let kept = []
  let mut moved = AllMoved
  let mut ranges = None
  let mut recalc = Always
  match edit {
    // 持ち主が消えるこぼれる式。範囲の中を編集したこぼれる式は、core が範囲をずらして式が書き換わるので、
    // 持ち主を計算し直して範囲を決め直す
    Lines(name, e) => {
      moved = ByPosition
      for a in self.arrays {
        if a.is_spill() &&
          a.sheet == name &&
          e.cell(a.owner.at) is None &&
          e.range(a.range) is Some(r) {
          spills.push(Orphaned(name, r))
        }
      }
    }
    Move(mv) => {
      let dest = mv.dest()
      kept.push((mv.to_sheet, dest))
      kept.push((mv.from_sheet, mv.from))
      for a in self.arrays {
        if a.is_spill() &&
          a.sheet == mv.from_sheet &&
          mv.from.contains(a.owner.at) {
          spills.push(Carried(a.owner, a.range))
        }
      }
      // 先の範囲で上書きされる持ち主。先の範囲の外へこぼした値を空にする
      for a in self.arrays {
        if a.is_spill() &&
          a.sheet == mv.to_sheet &&
          dest.contains(a.owner.at) &&
          !(mv.same_sheet() && mv.from.contains(a.owner.at)) {
          spills.push(Orphaned(mv.to_sheet, a.range))
        }
      }
      for a in self.arrays {
        if a.is_spill() &&
          a.sheet == mv.to_sheet &&
          a.range.overlaps(dest) &&
          !(mv.same_sheet() && mv.from.contains(a.owner.at)) &&
          !dest.contains(a.owner.at) {
          spills.push(Blocked(a.owner, dest))
        }
      }
      spills.push(Uncovered(mv.from_sheet, mv.from))
      // FIXME: 移動の readers の種は、外しても moves_test の結果が変わらない。値の変わった範囲（report.changed）を
      // 新しい依存でたどる recalc_from が、同じ式を拾うと考えられる。範囲を読む式を計算し直すテスト（moves_test の
      // 「値の変わらないまま中身が入れ替わったセル」）も、種が無くても通るので、種を守っていない。要らないと確かめたら消す
      for r in [(mv.from_sheet, mv.from), (mv.to_sheet, dest)] {
        dependents_in_range(self.index, r.0, r.1, k => readers.add(k))
        dependents_in_range(self.dynamic_index, r.0, r.1, k => readers.add(k))
      }
    }
    Sort(order) => {
      spills.push(Uncovered(order.sheet, order.range))
      ranges = Some([(order.sheet, order.range)])
    }
    // 消すシートを読む式（3D 参照の並びの間に消すシートを持つ式は、綴りが変わらないので報告に入らない）。
    // 作り直した依存は消した後のものなので、消す前に取る
    // 消すと後ろのシートの番号と数が変わるので、SHEET と SHEETS の式も計算し直す
    Sheet(Delete(name~)) => {
      recalc = IfSeeds
      for k in self.sheet_readers(name) {
        readers.add(k)
      }
      for k in self.sheet_order_readers() {
        readers.add(k)
      }
    }
    // 並びの位置で値の変わる式。元と先の位置の間（両端を含む）のシートを読む式は、3D 参照の並びが変わりうる
    // （3D 参照で並びが変わる式は、必ず端か間のシートを読む）。SHEET と SHEETS は参照を読まずに位置を返すことがあるので、
    // 呼ぶ式を全部拾う。依存は編集の後の並びで作り直す
    Sheet(Move(from~, to~, ..)) => {
      recalc = IfSeeds
      let names = self.book.sheets().map(s => s.name())
      let lo = @cmp.minimum(from, to)
      let hi = @cmp.maximum(from, to)
      // 範囲の外の位置は、この後の Workbook::plan が断る（ここでは読める位置だけを拾う）
      for i = lo; i <= hi; i = i + 1 {
        guard names.get(i) is Some(name) else { continue }
        for k in self.sheet_readers(name) {
          readers.add(k)
        }
      }
      for k in self.sheet_order_readers() {
        readers.add(k)
      }
    }
    // 足すのは末尾なので、ほかのシートの番号は変わらないが、数（SHEETS）と、足した名前を文字で指す SHEET("名前")（#N/A から
    // 番号へ）が変わる。SHEET を呼ぶ式も全部拾う
    Sheet(Add(..)) => {
      recalc = IfSeeds
      for k in self.sheet_order_readers() {
        readers.add(k)
      }
    }
    Sheet(Rename(..)) => recalc = Never
  }
  { readers, spills, kept, moved, ranges, recalc, }
}

///|
/// 編集を当てた後の、こぼれる式の片付け、依存の作り直し、計算し直し。extra は report のほかに計算し直す式。
/// 計算し直すのは、綴りの変わった式（report.formulas）、動いた式（行の編集では位置で値の変わる式だけ）、
/// 塞がれ方の変わりうるこぼれる式、編集の前に動くか消える所を読んでいた式、綴りの変わった名前を使う式
/// （Calc::name_readers）と、それらの下流。依存を作り直すので、評価で決まる参照を持つ式と揮発性の関数も全部計算し直す。
/// シートの追加と名前の変更は値を変えないので計算しない。シートの削除は、計算し直す式があるときだけ計算する。
// FIXME: 実際のブック（式 6040、1 行の挿入、計 約 110ms。2026-12-06 に測った内訳）で、build（依存の作り直し）が約 4 割、
// 書き換わった式を全部計算し直す recalc_from が約 3 割（式を読む回数は控え exprs で 1 回にした）。直すなら、
// build は依存を作り直さず、持っている Expr と逆引きのキーを編集に合わせてずらす。計算し直しは、書き換わった式のうち
// 範囲の大きさが変わった式、#REF! になった式、位置で値の変わる式（depends_on_position）だけにする（平行に動いただけの式は
// 同じセルを読むので値が変わらない）。calc の作りを変える危うさに見合わないので、PM と確認して今はやらない
fn Calc::finish(
  self : Calc,
  edit : @core.BookEdit,
  report : @core.EditReport,
  before : Before,
  extra : Array[CellKey],
) -> Report {
  let kept = (sheet : String, at : @core.CellRef) => {
    before.kept.iter().any(k => k.0 == sheet && k.1.contains(at))
  }
  let cleared : Array[(CellKey, @core.Value)] = []
  let clear = (sheet : String, at : @core.CellRef) => {
    if self.sheets.get(sheet) is Some(s) &&
      s.get(at) is Some({ formula: None, value: v, .. } as cell) &&
      v != Empty {
      self.writer.set(s, at, cell.with_value(Empty)) |> ignore
      cleared.push(({ sheet, at, }, v))
    }
  }
  let each_cell = (r : @core.Range, f : (@core.CellRef) -> Unit) => {
    for i = r.start.row; i <= r.end.row; i = i + 1 {
      for j = r.start.col; j <= r.end.col; j = j + 1 {
        f({ row: i, col: j, })
      }
    }
  }
  for fate in before.spills {
    match fate {
      Orphaned(sheet, r) | Carried({ sheet, .. }, r) =>
        each_cell(r, at => if !kept(sheet, at) { clear(sheet, at) })
      // 先の範囲に置いたセルが塞ぐ
      Blocked(k, placed) =>
        if self.span_of(k) is Some(a) && self.sheets.get(a.sheet) is Some(s) {
          self.give_way(s, a, at => placed.contains(at), cleared)
        }
      Uncovered(_, _) => ()
    }
  }
  // 動いたこぼれる式のこぼした値は、先の範囲へ一緒に動いた。持ち主を計算し直すときに塞ぐセルと見ないよう空にする。
  // 依存の作り直しと同じく、移動の向き（mv）が要るので、ここだけ編集で分ける
  if edit is Move(mv) {
    let (dr, dc) = mv.delta()
    for fate in before.spills {
      guard fate is Carried(owner, r) else { continue }
      let moved_owner : @core.CellRef = {
        row: owner.at.row + dr,
        col: owner.at.col + dc,
      }
      each_cell(r, at => {
        let to : @core.CellRef = { row: at.row + dr, col: at.col + dc, }
        if to != moved_owner && mv.from.contains(at) {
          clear(mv.to_sheet, to)
        }
      })
    }
  }
  // 依存を作り直す。範囲の移動は、名前が変わらなければ式の変わりうるセルだけを登録し直す
  // （名前が変わると、名前を通して読む式の依存も変わる）
  match edit {
    Move(mv) => {
      self.extents.clear()
      if report.names is Same {
        self.reregister_moved(mv, report.formulas)
      } else {
        self.build()
      }
    }
    _ => self.build()
  }
  // 循環のセルと計算したセルの控えを、編集の後の番地に移す。消えたセルは外す。式が変わったセルは下の計算が決め直す
  self.shift_marks(k => {
    match edit.locate(k.sheet, k.at) {
      Stays => Some(k)
      To(sheet, at) => Some({ sheet, at, })
      Gone => None
    }
  })
  if before.recalc is Never {
    return self.recalc_from([], [], with_volatile=false)
  }
  let seeds = Seeds::new()
  for f in report.formulas {
    seeds.add({ sheet: f.sheet, at: f.at, })
  }
  for k in extra {
    seeds.add(k)
  }
  for p in report.moved {
    let key = { sheet: p.0, at: p.1, }
    match (self.formulas.get(key), before.moved) {
      (Some(f), ByPosition) =>
        if expr_of(key, f).depends_on_position() {
          seeds.add(key)
        }
      (Some(_), AllMoved) => seeds.add(key)
      (None, _) => ()
    }
  }
  for fate in before.spills {
    if fate is Blocked(k, _) {
      seeds.add(k)
    }
  }
  for k in before.readers.order {
    let at = match edit.locate(k.sheet, k.at) {
      Stays => Some(k)
      To(sheet, at) => Some({ sheet, at, })
      Gone => None
    }
    if at is Some(k) && self.formulas.contains(k) {
      seeds.add(k)
    }
  }
  if report.names is Changed(before~, ..) {
    for k in self.name_readers(before) {
      seeds.add(k)
    }
  }
  for fate in before.spills {
    if fate is Uncovered(sheet, r) {
      for k in self.spills_over(sheet, r) {
        seeds.add(k)
      }
    }
  }
  if before.recalc is IfSeeds && seeds.order.is_empty() {
    return self.recalc_from([], [], with_volatile=false)
  }
  let changed_ranges = before.ranges.unwrap_or(report.changed)
  let recalc = self.recalc_from(
    seeds.order,
    cleared.map(c => c.0),
    changed_ranges~,
  )
  self.with_cleared(recalc, cleared)
}
