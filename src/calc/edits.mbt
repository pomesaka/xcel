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
  defer self.lent.clear()
  guard self.canonical(sheet) is Some(name) else { return Err(NoSheet(sheet)) }
  // 表の列を消すなら、消える列を名指す式が無いかを先に確かめる
  if self.book.check_column_deletes(name, edit, (t, c) => {
      @formula.column_rewrite(t, c, None, read=self.reader())
    })
    is Err(e) {
    return Err(Model(e))
  }
  let mut deleted = None
  self
  .after_line_edit(name, edit, () => {
    let shift = @formula.formula_shift(read=self.reader())
    let (report, d) = match
      self.book.delete_lines(
        name,
        edit,
        @formula.line_edit_rewrite(name, edit, read=self.reader()),
        shift~,
      ) {
      Ok(r) => r
      Err(e) => return Err(e)
    }
    deleted = d
    // 表に足したデータの行の計算列に式を書く。build の前なので依存に入り、書き換わった式として計算し直す
    match self.book.fill_calculated_rows(name, edit, shift) {
      Ok(cells) => {
        for at in cells {
          report.rewritten.push((name, at))
        }
        Ok(report)
      }
      Err(e) => Err(e)
    }
  })
  .map(r => (r, deleted))
}

///|
/// 行か列の削除を元に戻す（Workbook::undo_delete）。返すのは、計算し直した結果と、書き戻さなかった部分
/// （削除の後にほかで変わったもの）。削除の後に番地のずれる編集があったら呼ばない（呼ぶ側が版で止める）。
pub fn Calc::undo_delete(
  self : Calc,
  deleted : @core.DeletedLines,
) -> Result[(Report, Array[@core.NotRestored]), CalcError] {
  defer self.lent.clear()
  guard self.canonical(deleted.sheet()) is Some(name) else {
    return Err(NoSheet(deleted.sheet()))
  }
  let edit = deleted.restoring_edit()
  let mut skipped = []
  self
  .after_line_edit(name, edit, () => {
    self.book
    .undo_delete(
      deleted,
      @formula.line_edit_rewrite(name, edit, read=self.reader()),
      shift=@formula.formula_shift(read=self.reader()),
    )
    .map(r => {
      skipped = r.1
      r.0
    })
  })
  .map(r => (r, skipped))
}

///|
/// 行か列の編集（apply で当てる）の前後の、こぼれる式の片付け、依存の作り直し、計算し直し。
fn Calc::after_line_edit(
  self : Calc,
  name : String,
  edit : @core.LineEdit,
  apply : () -> Result[@core.LineEditReport, @core.ModelError],
) -> Result[Report, CalcError] {
  // 持ち主が消えるこぼれる式。こぼした値が残るので、編集の後に空にする（編集の後の番地で控える）。
  // 範囲の中を編集したこぼれる式は、core が範囲をずらして式が書き換わる（rewritten）ので、持ち主を計算し直して範囲を決め直す
  let orphaned : Array[@core.Range] = []
  for a in self.arrays {
    if a.is_spill() &&
      a.sheet == name &&
      edit.cell(a.owner.at) is None &&
      edit.range(a.range) is Some(r) {
      orphaned.push(r)
    }
  }
  let names_before = self.book.defined_names()
  let edited = match apply() {
    Ok(r) => r
    Err(e) => return Err(Model(e))
  }
  // FIXME: 実際のブック（式 6040、1 行の挿入、計 約 110ms。2026-12-06 に測った内訳）で、build（依存の作り直し）が約 4 割、
  // 書き換わった式を全部計算し直す recalc_from が約 3 割（式を読む回数は控え exprs で 1 回にした）。直すなら、
  // build は依存を作り直さず、持っている Expr と逆引きのキーを編集に合わせてずらす。計算し直しは、書き換わった式のうち
  // 範囲の大きさが変わった式、#REF! になった式、位置で値の変わる式（depends_on_position）だけにする（平行に動いただけの式は
  // 同じセルを読むので値が変わらない）。calc の作りを変える危うさに見合わないので、PM と確認して今はやらない
  let cleared : Array[(CellKey, @core.Value)] = []
  if self.sheets.get(name) is Some(s) {
    for r in orphaned {
      for i = r.start.row; i <= r.end.row; i = i + 1 {
        for j = r.start.col; j <= r.end.col; j = j + 1 {
          let at : @core.CellRef = { row: i, col: j, }
          if s.get(at) is Some({ formula: None, value: v, .. } as cell) &&
            v != Empty {
            s.set(at, cell.with_value(Empty)) |> ignore
            cleared.push(({ sheet: name, at, }, v))
          }
        }
      }
    }
  }
  self.build()
  // 循環のセルと計算したセルの控えを、編集の後の番地に移す。消えたセルは外す。式が変わったセルは下の計算が決め直す
  self.shift_marks(k => {
    if k.sheet != name {
      return Some(k)
    }
    edit.cell(k.at).map(at => { sheet: name, at, })
  })
  let seeds : Array[CellKey] = edited.rewritten.map(p => {
    sheet: p.0,
    at: p.1,
  })
  for p in edited.moved {
    let key = { sheet: p.0, at: p.1, }
    if self.formulas.get(key) is Some(f) &&
      expr_of(key, f).depends_on_position() {
      seeds.push(key)
    }
  }
  for key in self.name_readers(names_before) {
    if !seeds.contains(key) {
      seeds.push(key)
    }
  }
  let report = self.recalc_from(
    seeds,
    cleared.map(c => c.0),
    changed_ranges=edited.shifted,
  )
  Ok(self.with_cleared(report, cleared))
}
