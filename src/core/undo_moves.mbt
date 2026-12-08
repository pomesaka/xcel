///|
/// 範囲の移動で消えたものと、移動で変わったものの前と後。DeletedLines の写しで、CellWriter::move_with_undo が作り、
/// CellWriter::undo_move が逆向きの移動の後に書き戻す。
/// 書き戻すのは、今も移動の直後の形のままの部分だけにする（移動の後にほかで変えたものを上書きしない）。
/// セルの値と普通の式のうち、移動が変えたものは、ここでは戻さない（サーバーが POST /api/move の restore で戻す）。
/// ここが戻すのは、restore の形で書けないもの（結合、条件付き書式、入力規則、定義された名前、配列数式）と、
/// 移動が変えず、逆向きの移動だけが変える式（上書きされただけの端を、逆向きの移動が動かして伸ばした範囲の参照など）。
/// 移動の後に番地のずれる編集（行の編集、範囲の移動、並べ替え、シートの編集）があれば位置が合わないので、
/// 呼ぶ側が止める（サーバーは cmd/xcel-serve/edit.mbt の Edits::same_layout で止める）。
struct MovedRange {
  /// 当てた移動（シート名はブックの綴り）
  mv : RangeMove
  /// 全部のシートの（名前、前、後）の並び。移動で変わらなかった単位も、逆向きの移動が変えるので持つ
  layouts : Array[(String, SheetLayout, SheetLayout)]
  /// 定義された名前の（前、後）。同じ理由で、移動で変わらなくても持つ
  names : (Array[DefinedName], Array[DefinedName])
  /// 移動で綴りの変わった式の、移動の前のシートと番地（逆向きの移動の後の番地）
  rewritten : Array[(String, CellRef)]
  /// 上書きで消えた配列数式。先のシートの範囲と、範囲のセル（持ち主の式と、ほかのセルの値）
  arrays : Array[(Range, Array[(CellRef, Cell)])]
  /// 移動で綴りの変わった配列数式
  formulas : Array[FormulaChange]
  /// 移動の直後にあった式のうち、逆向きの移動が綴りを変えうるもの（先か元の範囲を読む式）の、番地と綴り。
  /// 逆向きの移動だけが綴りを変えた式を打ち消すのは、今もこの綴りの式だけにする（移動の後に書かれた式は、
  /// 動いたセルを指したまま逆向きの移動についていく）。依存の逆引きを持つ calc が keep_formula で入れる
  kept : Map[(String, CellRef), String]
}

///|
/// 移動の直後にあった、先か元の範囲を読む式を控える（Calc::move_range が呼ぶ）。
pub fn MovedRange::keep_formula(
  self : MovedRange,
  sheet : String,
  at : CellRef,
  text : String,
) -> Unit {
  self.kept[(sheet, at)] = text
}

///|
/// 移動を元に戻す、逆向きの移動（先の範囲を元の左上へ）。
pub fn MovedRange::restoring_move(self : MovedRange) -> RangeMove {
  self.mv.reverse()
}

///|
/// 逆向きの移動（先の範囲を元の左上へ）。
pub fn RangeMove::reverse(self : RangeMove) -> RangeMove {
  {
    from_sheet: self.to_sheet,
    from: self.dest(),
    to_sheet: self.from_sheet,
    to: self.from.start,
  }
}

///|
/// 範囲を動かし（apply_move）、元に戻すための控えも返す。断るときは apply_move と同じで、ブックを変えない。
/// reach は apply_move に渡す。
pub fn CellWriter::move_with_undo(
  self : CellWriter,
  mv : RangeMove,
  rewrite : MoveRewrite,
  reach~ : MoveReach = Everywhere,
) -> Result[(MoveReport, MovedRange), ModelError] {
  self
  .live()
  .move_with_undo_report(mv, rewrite.rewrites(), reach)
  .map(p => (p.0.move_report(), p.1))
}

///|
/// move_with_undo の本体（Workbook::apply_with_undo）。
fn Workbook::move_with_undo_report(
  self : Workbook,
  mv : RangeMove,
  rw : Rewrites,
  reach : MoveReach,
) -> Result[(EditReport, MovedRange), ModelError] {
  guard self.find_index(mv.from_sheet) is Some(fi) else {
    return Err(NoSheet(mv.from_sheet))
  }
  guard self.find_index(mv.to_sheet) is Some(ti) else {
    return Err(NoSheet(mv.to_sheet))
  }
  let mv = {
    ..mv,
    from_sheet: self.sheets[fi].name,
    to_sheet: self.sheets[ti].name,
  }
  let dst = self.sheets[ti]
  let before = self.sheets.map(s => s.layout())
  // 上書きされる配列数式。一部だけを上書きする移動は apply_move が断るので、範囲の全部のセルを控える
  let arrays = []
  if mv.check() is Ok(_) {
    // 上書きされる持ち主は先の範囲にある
    for p in dst.cells_within(mv.dest()) {
      if p.1.formula is Some({ kind: Array(r), .. }) &&
        mv.overwritten(dst.name, p.0) {
        arrays.push((r, dst.cells_in(r).map(at => (at, dst.get(at).unwrap()))))
      }
    }
  }
  let report = match self.apply(Move(mv), rw, reach~) {
    Ok(r) => r
    Err(e) => return Err(e)
  }
  let layouts = self.sheets.mapi((k, s) => (s.name, before[k], s.layout()))
  let formulas = report.formulas.filter(f => {
    self.sheet(f.sheet).bind(s => s.get(f.at))
    is Some({ formula: Some({ kind: Array(_), .. }), .. })
  })
  let names = match report.names {
    Changed(before~, after~) => (before, after)
    Same => (self.defined_names.copy(), self.defined_names.copy())
  }
  Ok(
    (
      report,
      {
        mv,
        layouts,
        names,
        rewritten: report.formulas.map(f => (f.before_sheet, f.before_at)),
        arrays,
        formulas,
        kept: Map([]),
      },
    ),
  )
}

///|
/// 範囲の移動を元に戻す（Workbook::undo の今の報告の形）。rewrite は逆向きの移動の式の書き換え。
pub fn CellWriter::undo_move(
  self : CellWriter,
  m : MovedRange,
  rewrite : MoveRewrite,
  reach~ : MoveReach = Everywhere,
) -> Result[(MoveReport, Array[NotRestored]), ModelError] {
  self
  .undo(Moved(m), rewrite.rewrites(), reach~)
  .map(p => (p.0.move_report(), p.1))
}

///|
/// 範囲の移動を元に戻す。逆向きの移動（restoring_move）を当て、今も移動の直後の形のままの結合、条件付き書式、
/// 入力規則、定義された名前、配列数式を移動の前の形に戻す。逆向きの移動だけが綴りを変えた式は、逆向きの移動の前の
/// 綴りに戻す。移動が変えて、移動の後にほかで変わった部分は戻さずに返す。
/// rewrite は逆向きの移動の式の書き換え。
/// 返す report の formulas は、逆向きの移動と書き戻しで綴りの変わった式（計算し直す式を決めるのに使う）。names は、
/// 元に戻す前と、名前を書き戻した後の定義された名前。
/// 断るのは、逆向きの移動の計画が断るとき（ブックは変えない）。reach は逆向きの移動の計画に渡す。
fn Workbook::undo_moved(
  self : Workbook,
  m : MovedRange,
  rw : Rewrites,
  reach : MoveReach,
) -> Result[(EditReport, Array[NotRestored]), ModelError] {
  let skipped : Array[NotRestored] = []
  let layouts = self.layouts_now(m.layouts, skipped)
  let (names_before, names_after) = m.names
  let names_kept = self.defined_names == names_after
  if names_before != names_after && !names_kept {
    skipped.push(Names)
  }
  let formulas = m.formulas.filter(f => {
    let same = self.sheet(f.sheet).bind(s => s.get(f.at))
      is Some({ formula: Some({ kind: Array(_), text, }), .. }) &&
      text == f.after
    if !same {
      skipped.push(Formula(f.before_sheet, f.before_at))
    }
    same
  })
  let names_start = self.defined_names.copy()
  let report = match self.apply(Move(m.restoring_move()), rw, reach~) {
    Ok(r) => r
    Err(e) => return Err(e)
  }
  put_back_layouts(layouts, skipped)
  if names_kept {
    self.defined_names.clear()
    self.defined_names.append(names_before)
  }
  // 移動の直後からある式で、移動が綴りを変えず、逆向きの移動だけが変えたものは、逆向きの移動の前の綴りに戻す
  let by_move : Set[(String, CellRef)] = Set::from_array(m.rewritten)
  let undone = []
  let changed = []
  for r in report.formulas {
    // m.rewritten は移動の前の番地（逆向きの移動の後の番地）、m.kept は移動の直後の番地（逆向きの移動の前の番地）で持つ。
    // 動いた式では 2 つが違う（自分の番地を指す式を、移動が変えなかったと取り違えて、移動の後の綴りに戻していた）
    if !by_move.contains((r.sheet, r.at)) &&
      m.kept.get((r.before_sheet, r.before_at)) == Some(r.before) {
      undone.push(r)
    } else {
      changed.push(r)
    }
  }
  for r in undone {
    if self.sheet(r.sheet) is Some(s) &&
      s.get(r.at) is Some({ formula: Some(now), .. } as cell) {
      s.set(r.at, cell.with_formula(Some({ ..now, text: r.before, }))) |> ignore
    }
  }
  report.formulas.clear()
  report.formulas.append(changed)
  let added : Array[FormulaChange] = []
  for f in formulas {
    guard self.sheet(f.before_sheet) is Some(s) &&
      s.get(f.before_at) is Some({ formula: Some(now), .. } as cell) else {
      skipped.push(Formula(f.before_sheet, f.before_at))
      continue
    }
    s.set(f.before_at, cell.with_formula(Some({ ..now, text: f.before, })))
    |> ignore
    added.push({
      ..f,
      sheet: s.name,
      at: f.before_at,
      before: now.text,
      after: f.before,
    })
  }
  // 上書きで消えた配列数式は、逆向きの移動で空いた所に置き直す（配列数式は先の範囲の中で、逆向きの移動は先の範囲を
  // 空けるので、置く所は空いている）
  match self.sheet(m.mv.to_sheet) {
    Some(s) =>
      for a in m.arrays {
        let (_, cells) = a
        for c in cells {
          s.set(c.0, c.1) |> ignore
        }
        guard cells.search_by(c => c.1.formula is Some(_)) is Some(k) else {
          continue
        }
        let (at, cell) = cells[k]
        let text = cell.formula.unwrap().text
        added.push({
          sheet: s.name,
          at,
          before_sheet: s.name,
          before_at: at,
          before: text,
          after: text,
        })
      }
    None =>
      for a in m.arrays {
        skipped.push(Formula(m.mv.to_sheet, a.0.start))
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

///|
/// 控えた並び（名前、前、後）ごとの、今のシートと今の並び。シートが無ければ、変わっていた単位を skipped に足す。
/// 書き戻すかは、元に戻す編集を当てる前の今の並びと、控えた後の並びを比べて決めるので、当てる前に呼ぶ。
fn Workbook::layouts_now(
  self : Workbook,
  stored : Array[(String, SheetLayout, SheetLayout)],
  skipped : Array[NotRestored],
) -> Array[(Sheet, SheetLayout, SheetLayout, SheetLayout)] {
  let out = []
  for l in stored {
    let (name, before, after) = l
    match self.find_index(name) {
      Some(k) =>
        out.push((self.sheets[k], self.sheets[k].layout(), before, after))
      None =>
        for part in layout_parts {
          if !part.same(before, after) {
            skipped.push(Layout(name, part))
          }
        }
    }
  }
  out
}

///|
/// layouts_now の並びを、今も控えた後の形のままの単位だけ、前の形に書き戻す。控えた編集が変えた単位で、
/// 書き戻さなかったものを skipped に足す（編集が変えなかった単位は、書き戻さなくても失われたものが無い）。
fn put_back_layouts(
  layouts : Array[(Sheet, SheetLayout, SheetLayout, SheetLayout)],
  skipped : Array[NotRestored],
) -> Unit {
  for l in layouts {
    let (sheet, now, before, after) = l
    let mut put = sheet.layout()
    for part in layout_parts {
      if part.same(now, after) {
        put = part.take(before, put)
      } else if !part.same(before, after) {
        skipped.push(Layout(sheet.name, part))
      }
    }
    sheet.set_layout(put)
  }
}
