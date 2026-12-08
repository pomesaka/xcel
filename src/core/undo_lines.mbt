///|
/// 削除で綴りの変わった式。at と after は削除の後の位置と綴り、before は削除の前の綴り。
#derive(Eq, Debug)
pub(all) struct RewrittenFormula {
  sheet : String
  at : CellRef
  before : String
  after : String
}

///|
/// 行か列の削除で消えたものと、削除で変わったものの前と後。CellWriter::delete_lines が作り、
/// CellWriter::undo_delete が同じ位置に足し直して書き戻す。
/// 書き戻すのは、今も削除の後の形のままの部分だけにする（削除の後にほかで変えたものを上書きしない）。
/// 削除の後に番地のずれる編集（行の編集、範囲の移動、並べ替え、シートの編集）があれば位置が合わないので、
/// 呼ぶ側が版で止める。
struct DeletedLines {
  sheet : String
  edit : LineEdit
  /// 行の削除: 消えた行（削除の前の行の番号と、行の情報とセル）。
  /// 列の削除とセルの削除（帯の編集）: 行ごとの、消えたセル（行の情報は持たない。帯の編集は行の情報を動かさない）
  lines : Array[(Int32, RowData)]
  /// 削除で並びの変わったシートの（名前、前、後）
  layouts : Array[(String, SheetLayout, SheetLayout)]
  /// 定義された名前の（前、後）。削除で変わったときだけ
  names : (Array[DefinedName], Array[DefinedName])?
  formulas : Array[RewrittenFormula]
  /// この削除を記録した位置（Workbook::line_edits の何番目か）。保存した後の削除か（サーバーの saved_line_edits と比べる）を
  /// 決めるのに読む
  line_index : Int32
}

///|
/// この削除を記録した位置（Workbook::line_edits の何番目か）。
pub fn DeletedLines::line_index(self : DeletedLines) -> Int32 {
  self.line_index
}

///|
/// 削除したシートの名前。
pub fn DeletedLines::sheet(self : DeletedLines) -> String {
  self.sheet
}

///|
/// 削除で綴りの変わった式（削除の後の位置と、前と後の綴り）。サーバーが人の変更の記録に入れるのに読む。
pub fn DeletedLines::formulas(self : DeletedLines) -> Array[RewrittenFormula] {
  self.formulas
}

///|
/// 削除を元に戻す挿入（同じ位置、同じ数）。
pub fn DeletedLines::restoring_edit(self : DeletedLines) -> LineEdit {
  match self.edit {
    Delete(axis~, at~, count~, across~) | Insert(axis~, at~, count~, across~) =>
      Insert(axis~, at~, count~, across~)
  }
}

///|
/// 削除の控えの、書き戻さなかった部分。削除の後にほかで変わったもの。
#derive(Eq, Debug)
pub(all) enum NotRestored {
  Layout(String, LayoutPart)
  Names
  /// 式のセル（削除の前の位置）
  Formula(String, CellRef)
}

///|
/// 行か列を消し、元に戻すための控えも返す。edit が削除でなければ apply_line_edit と同じで、控えは None。
pub fn CellWriter::delete_lines(
  self : CellWriter,
  sheet : String,
  edit : LineEdit,
  rewrite : FormulaRewrite,
  shift? : FormulaShift,
) -> Result[(LineEditReport, DeletedLines?), ModelError] {
  self
  .apply_with_undo(Lines(sheet, edit), {
    stay: rewrite,
    moving: rewrite,
    shift,
  })
  .map(p => {
    let d = match p.1 {
      Some(Deleted(d)) => Some(d)
      _ => None
    }
    (p.0.lines_report(), d)
  })
}

///|
/// 削除を当て、元に戻すための控えも返す（Workbook::apply_with_undo）。
fn Workbook::delete_with_undo(
  self : Workbook,
  sheet : String,
  axis : Axis,
  at : Int32,
  count : Int32,
  across : Across,
  rw : Rewrites,
) -> Result[(EditReport, DeletedLines), ModelError] {
  let edit = LineEdit::Delete(axis~, at~, count~, across~)
  guard self.find_index(sheet) is Some(i) else { return Err(NoSheet(sheet)) }
  let target = self.sheets[i]
  let lines : Array[(Int32, RowData)] = []
  // 消える所。行と列の座標で、帯の編集なら帯の中だけ
  let gone = (row : Int32, col : Int32) => {
    let c : CellRef = { row, col, }
    let p = edit.pos(c)
    p >= at && p < at + count && edit.in_band(c)
  }
  match axis {
    _ if edit.across() is Band(..) =>
      target.rows.each(fn(row, d) {
        let cells = RowCells::new()
        for p in d.cells.iter(target.blanks) {
          if gone(row, p.0) {
            cells.set(p.0, p.1)
          }
        }
        if !cells.is_empty() {
          lines.push((row, { info: None, cells, }))
        }
      })
    Rows =>
      for row = at; row < at + count; row = row + 1 {
        if target.rows.get(row) is Some(d) {
          lines.push((row, d))
        }
      }
    Cols =>
      target.rows.each(fn(row, d) {
        let cells = RowCells::new()
        for p in d.cells.iter_from(at, target.blanks) {
          if p.0 >= at + count {
            break
          }
          cells.set(p.0, p.1)
        }
        if !cells.is_empty() {
          lines.push((row, { info: None, cells, }))
        }
      })
  }
  let before = self.sheets.map(s => s.layout())
  // 行の編集の計画は Noop を返さない（plan_line_edit は Planned でなく EditPlan を返す）ので、当てると commit が記録に 1 件だけ足す。当てる前の数がこの削除の位置になる
  let line_index = self.line_edits().length()
  let report = match self.apply(Lines(sheet, edit), rw) {
    Ok(r) => r
    Err(e) => return Err(e)
  }
  let layouts = []
  for k, s in self.sheets {
    let after = s.layout()
    if after != before[k] {
      layouts.push((s.name, before[k], after))
    }
  }
  let formulas = report.formulas
    .filter(f => f.before != f.after)
    .map(f => { sheet: f.sheet, at: f.at, before: f.before, after: f.after, })
  let names = match report.names {
    Changed(before~, after~) => Some((before, after))
    Same => None
  }
  Ok(
    (
      report,
      { sheet: target.name, edit, lines, layouts, names, formulas, line_index, },
    ),
  )
}

///|
/// 削除を元に戻す（Workbook::undo の今の報告の形）。
pub fn CellWriter::undo_delete(
  self : CellWriter,
  d : DeletedLines,
  rewrite : FormulaRewrite,
  shift? : FormulaShift,
) -> Result[(LineEditReport, Array[NotRestored]), ModelError] {
  self
  .undo(Deleted(d), { stay: rewrite, moving: rewrite, shift, })
  .map(p => (p.0.lines_report(), p.1))
}

///|
/// 削除を元に戻す。同じ位置に同じ数を足し、消えた行か列のセル（行の削除では行の情報も）を書き戻し、
/// 今も削除の後の形のままの並び、定義された名前、式を削除の前の形に戻す。戻さなかった部分を返す。
/// 返す report の formulas には、書き戻した式と、書き戻した行か列の式も入れる（計算し直す式を決めるのに使う）。
/// names は、元に戻す前と、名前を書き戻した後の定義された名前。
/// 断るのは、シートが無いか、足す編集を断るとき（ブックは変えない）。
fn Workbook::undo_deleted(
  self : Workbook,
  d : DeletedLines,
  rw : Rewrites,
) -> Result[(EditReport, Array[NotRestored]), ModelError] {
  guard self.find_index(d.sheet) is Some(i) else {
    return Err(NoSheet(d.sheet))
  }
  let target = self.sheets[i]
  let skipped : Array[NotRestored] = []
  // 書き戻すかは、足す前の今の形（削除の後の位置のまま）と、削除の後の形を比べて決める
  let layouts = self.layouts_now(d.layouts, skipped)
  let names_kept = match d.names {
    Some((_, after)) => self.defined_names == after
    None => false
  }
  if d.names is Some(_) && !names_kept {
    skipped.push(Names)
  }
  let formulas = d.formulas.filter(f => {
    let same = match self.find_index(f.sheet) {
      Some(k) =>
        self.sheets[k].get(f.at) is Some({ formula: Some(now), .. }) &&
        now.text == f.after
      None => false
    }
    if !same {
      skipped.push(Formula(f.sheet, f.at))
    }
    same
  })
  let insert = d.restoring_edit()
  let names_start = self.defined_names.copy()
  let report = match self.apply(Lines(target.name, insert), rw) {
    Ok(r) => r
    Err(e) => return Err(e)
  }
  guard insert is Insert(axis~, at~, count~, ..) else { panic() }
  match axis {
    // 帯の編集は、足したセルに写した書式を帯の中だけ消してから、消えたセルを置く。帯の外のセルと行の情報は削除で
    // 動いていないので触らない（削除の後に書いたものを上書きしない）
    _ if insert.across() is Band(..) => {
      target.rows.each(fn(row, data) {
        let added = data.cells
          .iter(target.blanks)
          .map(p => p.0)
          .filter(col => {
            let c : CellRef = { row, col, }
            let p = insert.pos(c)
            p >= at && p < at + count && insert.in_band(c)
          })
          .collect()
        for c in added {
          data.cells.remove(c)
        }
      })
      for p in d.lines {
        match target.rows.get(p.0) {
          Some(data) =>
            for c in p.1.cells.iter(target.blanks) {
              data.cells.set(c.0, c.1)
            }
          None => target.rows.set(p.0, { info: None, cells: p.1.cells.copy(), })
        }
      }
    }
    Rows => {
      for row = at; row < at + count; row = row + 1 {
        target.drop_row(row)
      }
      // 上の drop_row で外した行に入れ直すので、今ある行を置き換えない
      for p in d.lines {
        target.rows.set(p.0, { info: p.1.info, cells: p.1.cells.copy(), })
      }
    }
    Cols => {
      // 足した列に写した書式を消してから、消えた列のセルを置く
      target.rows.each(fn(_, data) {
        let added = data.cells
          .iter_from(at, target.blanks)
          .map(p => p.0)
          .take_while(c => c < at + count)
          .collect()
        for c in added {
          data.cells.remove(c)
        }
      })
      for p in d.lines {
        match target.rows.get(p.0) {
          Some(data) =>
            for c in p.1.cells.iter(target.blanks) {
              data.cells.set(c.0, c.1)
            }
          None => target.rows.set(p.0, { info: None, cells: p.1.cells.copy(), })
        }
      }
    }
  }
  put_back_layouts(layouts, skipped)
  if names_kept && d.names is Some((before, _)) {
    self.defined_names.clear()
    self.defined_names.append(before)
  }
  let target_lower = target.name.to_lower()
  let added : Array[FormulaChange] = []
  for f in formulas {
    let at = if f.sheet.to_lower() == target_lower {
      insert.cell(f.at).unwrap_or(f.at)
    } else {
      f.at
    }
    guard self.sheet(f.sheet) is Some(s) &&
      s.get(at) is Some({ formula: Some(now), .. } as cell) else {
      continue
    }
    s.set(at, cell.with_formula(Some({ ..now, text: f.before, }))) |> ignore
    added.push({
      sheet: s.name,
      at,
      before_sheet: s.name,
      // 挿入の前（削除の後）の番地
      before_at: f.at,
      before: now.text,
      after: f.before,
    })
  }
  // 書き戻した行か列の式も、書き換わった式として計算し直させる
  for p in d.lines {
    for c in p.1.cells.content() {
      if c.1.formula is Some(f) {
        let at = { row: p.0, col: c.0, }
        added.push({
          sheet: target.name,
          at,
          before_sheet: target.name,
          before_at: at,
          before: f.text,
          after: f.text,
        })
      }
    }
  }
  report.add_formulas(added)
  Ok(
    (
      { ..report, names: names_change(names_start, self.defined_names), },
      skipped,
    ),
  )
}
