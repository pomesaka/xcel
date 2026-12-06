///|
/// シートの編集。Workbook::apply_sheet_edit で当て、ブックが当てた順に記録する（xlsx の書き戻しが使う）。
#derive(Eq, Debug)
pub(all) enum SheetEdit {
  /// 空のシートを末尾に足す
  Add(name~ : String)
  /// 名前を変える。ブック中の式、条件付き書式と入力規則の式、定義された名前のシートの名前も書き換える
  Rename(from~ : String, to~ : String)
  /// シートを消す。ほかの式でこのシートを指す参照は #REF! にし、このシートだけの名前の定義は消す
  Delete(name~ : String)
}

///|
/// シートの編集で綴りの変わった式のセル（シートの名前は編集の後）。計算し直す式を決めるのに使う。
#derive(Eq, Debug)
pub(all) struct SheetEditReport {
  rewritten : Array[(String, CellRef)]
}

///|
/// 1 枚のシートの式（セル、条件付き書式、入力規則）を rewrite で書き換える。行は動かさない。
/// 綴りの変わったセルを返す。読めない式があれば、シートを変えずに断る。
/// 行の編集の計画（plan_line_edit）を、動かすシートの無い編集として使う。シートの名前は 1 文字以上なので、
/// edited の "" はどのシートにも当たらず、edit は使われない。
pub fn Sheet::rewrite_formulas(
  self : Sheet,
  rewrite : FormulaRewrite,
) -> Result[Array[CellRef], ModelError] {
  let plan = self.plan_line_edit(
    "",
    Insert(axis=Rows, at=0, count=1, across=Whole),
    rewrite,
  ) catch {
    EditRefused(e) => return Err(e)
  }
  let report = { rewritten: [], moved: [], shifted: [], }
  self.commit_line_edit(plan, report)
  Ok(report.rewritten.map(p => p.1))
}

///|
/// シートを消した後の、定義された名前の並び。消したシートだけの名前は除き、後ろのシートの localSheetId を詰める。
/// 式の書き換えは rewrite_defined_names でする。xlsx の書き戻しも同じ決まりで当て直す。
pub fn names_after_sheet_delete(
  names : Array[DefinedName],
  index : Int32,
) -> Array[DefinedName] {
  names.filter_map(d => {
    match d.local_sheet {
      Some(k) if k == index => None
      Some(k) if k > index => Some({ ..d, local_sheet: Some(k - 1), })
      _ => Some(d)
    }
  })
}

///|
/// シートの編集を当てる。確かめてから一度に変えるので、断るときはブックを変えない。
/// rewrite は名前の変更か削除で式の綴りを書き換える関数（@formula.sheet_edit_rewrite）。Add では使わない。
/// 断るのは、名前が決まりに合わないか重なる、シートが無い、消すと見えるシートが無くなる、読めない式がある、のとき。
pub fn Workbook::apply_sheet_edit(
  self : Workbook,
  edit : SheetEdit,
  rewrite : FormulaRewrite,
) -> Result[SheetEditReport, ModelError] {
  let report = { rewritten: [], }
  match edit {
    Add(name~) if is_reserved_sheet_name(name) =>
      return Err(InvalidSheetName(name))
    Add(name~) =>
      match self.add_sheet(Sheet::new(name)) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
    Rename(from~, to~) => {
      guard self.find_index(from) is Some(i) else { return Err(NoSheet(from)) }
      guard is_valid_sheet_name(to) && !is_reserved_sheet_name(to) else {
        return Err(InvalidSheetName(to))
      }
      // 同じ綴りへの変更は何もしない（記録もしない）
      if self.sheets[i].name == to {
        return Ok(report)
      }
      match self.find_index(to) {
        Some(k) if k != i => return Err(DuplicateSheetName(to))
        _ => ()
      }
      match self.rewrite_all(rewrite, None, report) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      self.sheets[i].name = to
      // 書き換えたセルの名前は、変える前の名前で記録したので直す
      let old = from.to_lower()
      for k, p in report.rewritten {
        if p.0.to_lower() == old {
          report.rewritten[k] = (to, p.1)
        }
      }
    }
    Delete(name~) => {
      guard self.find_index(name) is Some(i) else { return Err(NoSheet(name)) }
      guard self.sheets
        .iter()
        .any(s => s.name != self.sheets[i].name && s.visibility() is Visible) else {
        return Err(LastVisibleSheet(name))
      }
      match self.rewrite_all(rewrite, Some(i), report) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      self.sheets.remove(i) |> ignore
      let names = names_after_sheet_delete(self.defined_names, i)
      self.defined_names.clear()
      self.defined_names.append(names)
    }
  }
  self.sheet_edits.push((self.line_edits.length(), edit))
  Ok(report)
}

///|
/// skip のほかの全部のシートの式と、定義された名前の式を rewrite で書き換える。どれかが読めなければ何も変えない。
/// placed があれば、セルの式と表の式はそれで書く（plan_line_edit）。
fn Workbook::rewrite_all(
  self : Workbook,
  rewrite : FormulaRewrite,
  skip : Int32?,
  report : SheetEditReport,
  placed? : PlacedRewrite,
) -> Result[Unit, ModelError] {
  let (names, plans) = match self.plan_rewrite_all(rewrite, skip, placed?) {
    Ok(p) => p
    Err(e) => return Err(e)
  }
  let lines = { rewritten: [], moved: [], shifted: [], }
  for p in plans {
    p.0.commit_line_edit(p.1, lines)
  }
  report.rewritten.append(lines.rewritten)
  self.defined_names.clear()
  self.defined_names.append(names)
  Ok(())
}

///|
/// rewrite_all の、ブックを変えずに書き換えた結果を作る所。名前の定義と、シートごとの計画。
fn Workbook::plan_rewrite_all(
  self : Workbook,
  rewrite : FormulaRewrite,
  skip : Int32?,
  placed? : PlacedRewrite,
) -> Result[(Array[DefinedName], Array[(Sheet, SheetPlan)]), ModelError] {
  let names = match
    rewrite_defined_names(
      self.defined_names,
      self.sheets.map(s => s.name()),
      rewrite,
    ) {
    Ok(n) => n
    Err(e) => return Err(e)
  }
  let plans = []
  for k, s in self.sheets {
    if skip == Some(k) {
      continue
    }
    match
      (Ok(
        s.plan_line_edit(
          "",
          Insert(axis=Rows, at=0, count=1, across=Whole),
          rewrite,
          placed?,
        ),
      ) catch {
        EditRefused(e) => Err(e)
      }) {
      Ok(p) => plans.push((s, p))
      Err(e) => return Err(e)
    }
  }
  Ok((names, plans))
}

///|
/// これまでに当てたシートの編集と、その時点で当ててあった行の編集の数（line_edits の先頭から）。当てた順。
pub fn Workbook::sheet_edits(self : Workbook) -> Array[(Int32, SheetEdit)] {
  self.sheet_edits.copy()
}

///|
/// Excel が自分のために取っておく名前（変更の履歴のシート）。読んだブックにはありえないので、足すときと
/// 名前を変えるときだけ断る。大文字小文字を区別しない。
pub fn is_reserved_sheet_name(name : String) -> Bool {
  name.to_lower() == "history"
}
