///|
/// シートの編集。CellWriter::apply_sheet_edit で当て、ブックが当てた順に記録する（xlsx の書き戻しが使う）。
#derive(Eq, Debug)
pub(all) enum SheetEdit {
  /// 空のシートを末尾に足す
  Add(name~ : String)
  /// 名前を変える。ブック中の式、条件付き書式と入力規則の式、定義された名前のシートの名前も書き換える
  Rename(from~ : String, to~ : String)
  /// シートを消す。ほかの式でこのシートを指す参照は #REF! にし、このシートだけの名前の定義は消す
  Delete(name~ : String)
  /// シートを並びの from から to へ移す（どちらも 0 から数えた、隠したシートとグラフのシートを含む全部の並びの位置。
  /// to は移した後の位置）。from は呼ぶ側が今の位置を入れる（元に戻すの逆の編集を、ブックを見ずに作れるように）。
  /// 式の綴りは変えない（3D 参照の範囲は、今の並びで両端の間のシートになる）。定義された名前の localSheetId は、
  /// 同じシートを指すように付け替える（names_after_sheet_move）
  Move(name~ : String, from~ : Int32, to~ : Int32)
}

///|
/// シートの編集で綴りの変わった式のセル（シートの名前は編集の後）。計算し直す式を決めるのに使う。
#derive(Eq, Debug)
pub(all) struct SheetEditReport {
  rewritten : Array[(String, CellRef)]
}

///|
/// 1 枚のシートの式（セル、条件付き書式、入力規則、表）を rewrite で書き換える。行は動かさない。
/// 綴りの変わったセルを返す。読めない式があれば、シートを変えずに断る。
fn Sheet::rewrite_formulas(
  self : Sheet,
  rewrite : FormulaRewrite,
) -> Result[Array[CellRef], ModelError] {
  let plan = self.plan_refs(rewrite) catch { EditRefused(e) => return Err(e) }
  self.commit_change(plan)
  Ok(plan.formulas().map(p => p.0))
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
/// シートを from から to へ移した後の、定義された名前の並び。localSheetId を、同じシートの新しい位置に付け替える。
/// xlsx の書き戻しも同じ決まりで当て直す。
pub fn names_after_sheet_move(
  names : Array[DefinedName],
  from : Int32,
  to : Int32,
) -> Array[DefinedName] {
  names.map(d => {
    match d.local_sheet {
      Some(k) =>
        { ..d, local_sheet: Some(sheet_index_after_move(k, from, to)), }
      None => d
    }
  })
}

///|
/// シートを from から to へ移した後に、元の位置 k のシートがある位置。
pub fn sheet_index_after_move(k : Int32, from : Int32, to : Int32) -> Int32 {
  if k == from {
    to
  } else if from < to && k > from && k <= to {
    k - 1
  } else if to < from && k >= to && k < from {
    k + 1
  } else {
    k
  }
}

///|
/// シートの編集を当てる（Workbook::apply の Sheet）。確かめてから一度に変えるので、断るときはブックを変えない。
/// rewrite は名前の変更か削除で式の綴りを書き換える関数（@formula.sheet_edit_rewrite）。Add では使わない。
/// 断るのは、名前が決まりに合わないか重なる、シートが無い、消すと見えるシートが無くなる、読めない式がある、のとき。
pub fn CellWriter::apply_sheet_edit(
  self : CellWriter,
  edit : SheetEdit,
  rewrite : FormulaRewrite,
) -> Result[SheetEditReport, ModelError] {
  self
  .apply(Sheet(edit), { stay: rewrite, moving: rewrite, shift: None, })
  .map(r => { rewritten: r.formulas.map(f => (f.sheet, f.at)), })
}

///|
/// シートの編集の計画。同じ綴りへの名前の変更は何もしない（記録もしない）。
fn Workbook::plan_sheet_edit(
  self : Workbook,
  edit : SheetEdit,
  rw : Rewrites,
) -> Result[Planned, ModelError] {
  let untouched = self.sheets.map(_ => Untouched)
  let plan = (
    sheets : Array[SheetChange],
    names : Array[DefinedName]?,
    list : SheetListChange,
    formulas : Array[FormulaChange],
  ) => {
    Apply({
      edit: Sheet(edit),
      sheets,
      names,
      list,
      formulas,
      moved: [],
      changed: [],
    })
  }
  match edit {
    Add(name~) => {
      if is_reserved_sheet_name(name) {
        return Err(InvalidSheetName(name))
      }
      self
      .check_sheet_name(name, None)
      .map(_ => plan(untouched, None, Add(name), []))
    }
    Rename(from~, to~) => {
      guard self.find_index(from) is Some(i) else { return Err(NoSheet(from)) }
      if is_reserved_sheet_name(to) {
        return Err(InvalidSheetName(to))
      }
      if self.check_sheet_name(to, Some(i)) is Err(e) {
        return Err(e)
      }
      if self.sheets[i].name == to {
        return Ok(Noop)
      }
      match self.plan_rewrite_all(rw.stay, None) {
        Err(e) => Err(e)
        Ok((names, sheets)) => {
          // 名前を変えたシートの式は、変えた後の名前で報告する
          let formulas = self
            .changes_of(sheets, (_, at) => at)
            .map(f => {
              if f.sheet == self.sheets[i].name {
                { ..f, sheet: to, }
              } else {
                f
              }
            })
          Ok(plan(sheets, Some(names), Rename(i, to), formulas))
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
      match self.plan_rewrite_all(rw.stay, Some(i)) {
        Err(e) => Err(e)
        Ok((names, sheets)) =>
          Ok(
            plan(
              sheets,
              Some(names_after_sheet_delete(names, i)),
              Remove(i),
              self.changes_of(sheets, (_, at) => at),
            ),
          )
      }
    }
    Move(name~, from~, to~) => {
      guard self.find_index(name) is Some(i) else { return Err(NoSheet(name)) }
      // from は呼ぶ側が見た位置。違えば、見た後にほかの編集で並びが変わったので断る
      guard i == from else { return Err(StaleSheetPosition(name, from)) }
      guard to >= 0 && to < self.sheets.length() else {
        return Err(SheetPositionOutOfRange(to))
      }
      if from == to {
        return Ok(Noop)
      }
      // 3D 参照の端を入れ替えたときだけ式が書き換わる（@formula.sheet_edit_rewrite）
      match self.plan_rewrite_all(rw.stay, None) {
        Err(e) => Err(e)
        Ok((names, sheets)) =>
          Ok(
            plan(
              sheets,
              Some(names_after_sheet_move(names, from, to)),
              Move(from, to),
              self.changes_of(sheets, (_, at) => at),
            ),
          )
      }
    }
  }
}

///|
/// シートの計画（シートの並びの順）の、書き換える式。シートの名前は今の名前、編集の前の番地は
/// before_at（シートの位置と編集の後の番地から）で決める。
fn Workbook::changes_of(
  self : Workbook,
  sheets : Array[SheetChange],
  before_at : (Int32, CellRef) -> CellRef,
) -> Array[FormulaChange] {
  let out = []
  for k, c in sheets {
    let home = self.sheets[k].name
    for p in c.formulas() {
      let (at, f, before) = p
      out.push({
        sheet: home,
        at,
        before_sheet: home,
        before_at: before_at(k, at),
        before,
        after: f.text,
      })
    }
  }
  out
}

///|
/// skip のほかの全部のシートの式と、定義された名前の式を rewrite で書き換える。どれかが読めなければ何も変えない。
/// placed があれば、セルの式と表の式はそれで書く（plan_refs）。綴りの変わった式のセルを返す。
fn Workbook::rewrite_all(
  self : Workbook,
  rewrite : FormulaRewrite,
  skip : Int32?,
  placed? : PlacedRewrite,
) -> Result[Array[(String, CellRef)], ModelError] {
  let (names, sheets) = match self.plan_rewrite_all(rewrite, skip, placed?) {
    Ok(p) => p
    Err(e) => return Err(e)
  }
  let out = self.changes_of(sheets, (_, at) => at).map(f => (f.sheet, f.at))
  for k, s in self.sheets {
    s.commit_change(sheets[k])
  }
  self.defined_names.clear()
  self.defined_names.append(names)
  Ok(out)
}

///|
/// rewrite_all の、ブックを変えずに書き換えた結果を作る所。名前の定義と、シートごとの計画（シートの並びの順。
/// skip のシートは Untouched）。
fn Workbook::plan_rewrite_all(
  self : Workbook,
  rewrite : FormulaRewrite,
  skip : Int32?,
  placed? : PlacedRewrite,
) -> Result[(Array[DefinedName], Array[SheetChange]), ModelError] {
  let names = match
    rewrite_defined_names(
      self.defined_names,
      self.sheets.map(s => s.name()),
      rewrite,
    ) {
    Ok(n) => n
    Err(e) => return Err(e)
  }
  let sheets = []
  for k, s in self.sheets {
    if skip == Some(k) {
      sheets.push(Untouched)
      continue
    }
    let c = s.plan_refs(rewrite, placed?) catch {
      EditRefused(e) => return Err(e)
    }
    sheets.push(c)
  }
  Ok((names, sheets))
}

///|
/// Excel が自分のために取っておく名前（変更の履歴のシート）。読んだブックにはありえないので、足すときと
/// 名前を変えるときだけ断る。大文字小文字を区別しない。
pub fn is_reserved_sheet_name(name : String) -> Bool {
  name.to_lower() == "history"
}
