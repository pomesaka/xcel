///|
/// 1 枚のシートの、セルの外の並び。行か列の削除を元に戻すときに、削除の前の形を書き戻す単位。
#derive(Eq, Debug)
pub(all) struct SheetStructure {
  merges : Array[Range]
  freeze : Freeze?
  auto_filter : AutoFilter?
  tables : Array[Table]
  conditional_formats : Array[ConditionalFormat]
  validations : Array[DataValidation]
  columns : Array[ColumnInfo]
}

///|
fn Sheet::layout(self : Sheet) -> SheetStructure {
  {
    merges: self.merges.copy(),
    freeze: self.freeze,
    auto_filter: self.auto_filter,
    tables: self.tables.copy(),
    conditional_formats: self.conditional_formats.copy(),
    validations: self.validations.copy(),
    columns: self.columns.copy(),
  }
}

///|
/// 削除の控えの書き戻す単位。書き戻さなかった単位を返すのに使う。
#derive(Eq, Debug)
pub(all) enum LayoutPart {
  Merges
  Freeze
  AutoFilter
  Tables
  ConditionalFormats
  Validations
  Columns
}

///|
pub fn LayoutPart::name(self : LayoutPart) -> String {
  match self {
    Merges => "merges"
    Freeze => "freeze"
    AutoFilter => "auto_filter"
    Tables => "tables"
    ConditionalFormats => "conditional_formats"
    Validations => "validations"
    Columns => "columns"
  }
}

///|
/// before の part を、今が after と同じなら書き戻す。書き戻したら true。
fn Sheet::put_back_part(
  self : Sheet,
  part : LayoutPart,
  now : SheetStructure,
  before : SheetStructure,
  after : SheetStructure,
) -> Bool {
  match part {
    Merges if now.merges == after.merges => {
      self.merges.clear()
      self.merges.append(before.merges)
    }
    Freeze if now.freeze == after.freeze => self.freeze = before.freeze
    AutoFilter if now.auto_filter == after.auto_filter =>
      self.auto_filter = before.auto_filter
    Tables if now.tables == after.tables => {
      self.tables.clear()
      self.tables.append(before.tables)
    }
    ConditionalFormats if now.conditional_formats == after.conditional_formats => {
      self.conditional_formats.clear()
      self.conditional_formats.append(before.conditional_formats)
    }
    Validations if now.validations == after.validations => {
      self.validations.clear()
      self.validations.append(before.validations)
    }
    Columns if now.columns == after.columns => {
      self.columns.clear()
      self.columns.append(before.columns)
    }
    _ => return false
  }
  true
}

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
/// 行か列の削除で消えたものと、削除で変わったものの前と後。Workbook::delete_lines が作り、
/// Workbook::undo_delete が同じ位置に足し直して書き戻す。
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
  layouts : Array[(String, SheetStructure, SheetStructure)]
  /// 定義された名前の（前、後）。削除で変わったときだけ
  names : (Array[DefinedName], Array[DefinedName])?
  formulas : Array[RewrittenFormula]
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
pub fn Workbook::delete_lines(
  self : Workbook,
  sheet : String,
  edit : LineEdit,
  rewrite : FormulaRewrite,
  shift? : FormulaShift,
) -> Result[(LineEditReport, DeletedLines?), ModelError] {
  guard edit is Delete(axis~, at~, count~, ..) else {
    return self
      .apply_line_edit(sheet, edit, rewrite, shift?)
      .map(r => (r, None))
  }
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
  let names_before = self.defined_names.copy()
  let (report, plans) = match
    self.line_edit_with_plans(sheet, edit, rewrite, shift?) {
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
  let formulas = []
  for k, plan in plans {
    for p in plan.formulas {
      if p.1.text != p.2 {
        formulas.push({
          sheet: self.sheets[k].name,
          at: p.0,
          before: p.2,
          after: p.1.text,
        })
      }
    }
  }
  let names = if self.defined_names != names_before {
    Some((names_before, self.defined_names.copy()))
  } else {
    None
  }
  Ok(
    (
      report,
      Some({ sheet: target.name, edit, lines, layouts, names, formulas, }),
    ),
  )
}

///|
/// 削除を元に戻す。同じ位置に同じ数を足し、消えた行か列のセル（行の削除では行の情報も）を書き戻し、
/// 今も削除の後の形のままの並び、定義された名前、式を削除の前の形に戻す。戻さなかった部分を返す。
/// 返す report の rewritten には、書き戻した式のセルも入れる（計算し直す式を決めるのに使う）。
/// 断るのは、シートが無いか、足す編集を apply_line_edit が断るとき（ブックは変えない）。
pub fn Workbook::undo_delete(
  self : Workbook,
  d : DeletedLines,
  rewrite : FormulaRewrite,
  shift? : FormulaShift,
) -> Result[(LineEditReport, Array[NotRestored]), ModelError] {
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
  let report = match
    self.apply_line_edit(target.name, insert, rewrite, shift?) {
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
        target.rows.remove(row)
      }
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
    report.rewritten.push((s.name, at))
  }
  // 書き戻した行か列の式も、書き換わった式として計算し直させる
  for p in d.lines {
    for c in p.1.cells.content() {
      if c.1.formula is Some(_) {
        report.rewritten.push((target.name, { row: p.0, col: c.0, }))
      }
    }
  }
  Ok((report, skipped))
}
