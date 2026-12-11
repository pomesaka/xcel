///|
/// 番地を変えるブックの編集。どの編集も、計画（Workbook::plan。ブックを変えずに断る）、当てる（Workbook::commit。
/// 断らない）の順に通り、EditReport を返す。ブックは当てた編集を当てた順に記録する（Workbook::history）。
/// 列の名前の変更（Workbook::rename_table_column）は番地を変えないので入れない。
#derive(Eq, Debug)
pub(all) enum BookEdit {
  /// シートの行か列の挿入と削除、セルの挿入と削除
  Lines(String, LineEdit)
  /// シートを足す、名前を変える、消す
  Sheet(SheetEdit)
  /// 範囲の移動（切り取りと貼り付け）
  Move(RangeMove)
  /// 行の並べ替え
  Sort(RowOrder)
}

///|
/// 編集の前のセルが、編集の後にどこにあるか。
#derive(Eq, Debug)
pub(all) enum Located {
  /// 同じシートの同じ番地のまま
  Stays
  /// シートか番地が変わった（シートの名前は編集の後）
  To(String, CellRef)
  /// 消えた（消した行、上書きされたセル、消したシート）
  Gone
}

///|
/// 編集で綴りか範囲が変わった式のセル。sheet と at は編集の後、before_sheet と before_at は編集の前の場所。
/// before と after が同じものもある（綴りは変わらず配列数式の範囲だけが動いた式と、元に戻すで置き直した式）。
#derive(Eq, Debug)
pub(all) struct FormulaChange {
  sheet : String
  at : CellRef
  before_sheet : String
  before_at : CellRef
  before : String
  after : String
}

///|
/// 編集で定義された名前の並びが変わったか。
#derive(Eq, Debug)
pub(all) enum NamesChange {
  Same
  Changed(before~ : Array[DefinedName], after~ : Array[DefinedName])
}

///|
/// 編集を当てた結果。計算し直す式を決めるのと、元に戻す控えを作るのに使う。
#derive(Eq, Debug)
pub(all) struct EditReport {
  edit : BookEdit
  /// 綴りか範囲が変わった式
  formulas : Array[FormulaChange]
  /// 位置が変わった式のセル（編集の後のシートと番地）。綴りは変わらないこともある（ROW() のように位置で値の変わる式がある）
  moved : Array[(String, CellRef)]
  /// 中身が動いたか消えたかもしれない範囲（編集の後のシート）。綴りの変わらない式も、ここを読むなら値が変わりうる。
  /// WHY セルごとに並べない: 書式だけのセルも含めると実際のブックで 84 万件になり、下流を探すのに 200ms かかった
  changed : Array[(String, Range)]
  names : NamesChange
  /// 式、規則の式、名前の定義の式のどれかの綴りを書き換えたか。シートの並べ替えは、書き換えたなら逆の並べ替えで元に戻らない
  /// （3D 参照の端を替えた綴りは、並べ戻しても替えたまま）
  rewrote : Bool
}

///|
/// 綴りの変わった式を、並びの順に足す。同じセルが既にあれば、前の場所と綴りは先のもの（操作の前）を残し、後の綴りだけを
/// 替える。セルから位置への索引を 1 回作って引くので、件数に比例する。
/// WHY: 1 件ずつ並びを探すと、多くの行を消して元に戻すときに、挿入の報告と書き戻す式の件数の積になる
fn EditReport::add_formulas(
  self : EditReport,
  fs : Array[FormulaChange],
) -> Unit {
  let index : Map[(String, CellRef), Int32] = Map([])
  for i, f in self.formulas {
    if !index.contains((f.sheet, f.at)) {
      index[(f.sheet, f.at)] = i
    }
  }
  for f in fs {
    match index.get((f.sheet, f.at)) {
      Some(i) => self.formulas[i] = { ..self.formulas[i], after: f.after, }
      None => {
        index[(f.sheet, f.at)] = self.formulas.length()
        self.formulas.push(f)
      }
    }
  }
}

///|
/// 編集の式の書き換え（参照をずらす決まりは src/formula が持つので、呼ぶ側が作って渡す）。
/// Lines と Sheet は stay と shift を、Move は stay と moving を、Sort は moving を使う。
pub(all) struct Rewrites {
  /// 動かないセルの式、定義された名前、条件付き書式と入力規則（行の編集とシートの編集では全部の式）
  stay : FormulaRewrite
  /// 動くセルの式（範囲の移動の元の範囲の中、並べ替えで動く行）
  moving : FormulaRewrite
  /// 表の最初のデータの行への挿入で、計算列の式を足した行へ写す。無ければその挿入を断る
  shift : FormulaShift?
}

///|
/// 元に戻せる編集の控え。行か列かセルの削除と、範囲の移動。
pub(all) enum Restorable {
  Deleted(DeletedLines)
  Moved(MovedRange)
}

///|
/// セルが動くシートの、セルの変え方。
priv enum CellsChange {
  /// 全部の行を、動かした後の行（行の番号から、行の情報とセル）で置き換える（行の編集）
  Rows(Array[(Int32, RowData)])
  /// removed の範囲のセルを消してから、placed のセルを置く（範囲の移動と並べ替え）
  Patch(removed~ : Array[Range], placed~ : Array[(CellRef, Cell)])
}

///|
/// 番地を変える編集の、1 枚のシートへの変更。計画がシートを変えずに作り、Sheet::commit_change が当てる。
/// formulas は書き換える式のセルの（編集の後の位置、新しい式、前の綴り）。
priv enum SheetChange {
  /// 何も変わらない
  Untouched
  /// 式だけが変わる。セルの位置と、並びの範囲（結合、規則の範囲など）は変えない。layout は表と規則の式だけが変わった並びで、
  /// CellsMoved と同じく丸ごと持ち、当てるのも元に戻す控えと比べるのも SheetLayout の単位にそろえる
  RefsOnly(formulas~ : Array[(CellRef, Formula, String)], layout~ : SheetLayout)
  /// セルが動く。moved は位置が変わった式のセル（編集の後の位置）で、行の編集だけが使う。行の編集の計画は、ブックに
  /// 属さないシートへの当て直し（xlsx）からも呼ぶので、シートの計画が自分で集める。移動と並べ替えは EditPlan に直に集める
  /// FIXME: 今の公開の薄い関数（apply_line_edit など）を消すときに、moved と式の前の綴りを外し、EditPlan に集める形にそろえる
  CellsMoved(
    cells~ : CellsChange,
    layout~ : SheetLayout,
    formulas~ : Array[(CellRef, Formula, String)],
    moved~ : Array[CellRef],
  )
}

///|
fn SheetChange::formulas(
  self : SheetChange,
) -> Array[(CellRef, Formula, String)] {
  match self {
    Untouched => []
    RefsOnly(formulas~, ..) | CellsMoved(formulas~, ..) => formulas
  }
}

///|
/// FIXME: 行の編集は動く行のセルを 1 つずつ写すので、実際のブック（437k セルの大半が書式だけのセル、1 行の挿入）で
/// セルと行の移動に約 58ms かかる（2026-12-06 に測った。PM と確認して今はやらない）。行の番号をキーにせず、
/// 行を動かすときにセルを写さない持ち方にすれば、40〜50ms 減る見込み
fn Sheet::commit_change(self : Sheet, change : SheetChange) -> Unit {
  match change {
    Untouched => ()
    RefsOnly(formulas~, layout~) => {
      self.put_formulas(formulas)
      self.set_layout(layout)
    }
    CellsMoved(cells~, layout~, formulas~, ..) => {
      match cells {
        Rows(rows) => self.replace_rows(rows)
        Patch(removed~, placed~) => {
          for r in removed {
            for at in self.cells_in(r) {
              self.remove(at)
            }
          }
          for p in placed {
            self.set(p.0, p.1).unwrap()
          }
        }
      }
      self.put_formulas(formulas)
      self.write_added_headers(self.tables, layout.tables)
      self.set_layout(layout)
    }
  }
}

///|
/// 計画の式をセルに書く。
fn Sheet::put_formulas(
  self : Sheet,
  formulas : Array[(CellRef, Formula, String)],
) -> Unit {
  for p in formulas {
    let (at, f, _) = p
    if self.get(at) is Some(c) {
      self.set(at, c.with_formula(Some(f))) |> ignore
    }
  }
}

///|
/// シートの編集の、シートの並びの変え方。
priv enum SheetListChange {
  Keep
  Add(String)
  /// 位置のシートの名前を変える
  Rename(Int32, String)
  /// 位置のシートを消す
  Remove(Int32)
  /// 位置 from のシートを to へ移す
  Move(Int32, Int32)
}

///|
/// ブックに当てる変更の全部。計画がブックを変えずに作り、Workbook::commit が当てる。
priv struct EditPlan {
  /// 当てる編集。Lines、Move、Sort のシートの名前はブックの綴りにそろえ、Sheet は渡された綴りのまま
  edit : BookEdit
  /// シートの並びの順の、シートごとの変更
  sheets : Array[SheetChange]
  /// 編集の後の定義された名前。None は変えない
  names : Array[DefinedName]?
  list : SheetListChange
  formulas : Array[FormulaChange]
  moved : Array[(String, CellRef)]
  changed : Array[(String, Range)]
}

///|
/// 計画の結果。
priv enum Planned {
  /// ブックを何も変えず、記録もしない編集（同じ綴りへの名前の変更、行の動かない並べ替え）
  Noop
  Apply(EditPlan)
}

///|
/// 編集を当てる計画を作る。ブックは変えない。断るのは、それぞれの編集の決まりに合わないとき。
/// reach は範囲の移動が元と先の範囲の外で見るセル（MoveReach）。
fn Workbook::plan(
  self : Workbook,
  edit : BookEdit,
  rw : Rewrites,
  reach : MoveReach,
) -> Result[Planned, ModelError] {
  match edit {
    // 行の編集は、セルが無くても記録する（保存で、モデルの外の部品（図、VML、ハイパーリンク）に当て直す）。
    // 範囲の移動も、今の決まりどおり当てたら必ず数える（xlsx の入口の確かめが数を見る）。それで plan_line_edit と
    // plan_move は Planned でなく EditPlan を返し、Noop を返す道を持たない
    Lines(sheet, e) => self.plan_line_edit(sheet, e, rw).map(p => Apply(p))
    Sheet(e) => self.plan_sheet_edit(e, rw)
    Move(mv) => self.plan_move(mv, rw, reach).map(p => Apply(p))
    Sort(order) => self.plan_sort(order, rw)
  }
}

///|
/// 定義された名前の、before から after への変化。報告の名前の変化はここだけで作る。after は写して持つ
/// （ブックの名前の配列を渡しても、後の編集で報告が変わらない）。
fn names_change(
  before : Array[DefinedName],
  after : Array[DefinedName],
) -> NamesChange {
  if before == after {
    Same
  } else {
    Changed(before~, after=after.copy())
  }
}

///|
/// 計画を当て、記録する。断らない。
fn Workbook::commit(self : Workbook, plan : EditPlan) -> EditReport {
  for k, s in self.sheets {
    s.commit_change(plan.sheets[k])
  }
  let rewrote = plan.sheets.iter().any(c => !(c is Untouched)) ||
    (
      plan.names is Some(after) &&
      after.map(n => n.formula) != self.defined_names.map(n => n.formula)
    )
  let names = match plan.names {
    Some(after) if after != self.defined_names => {
      let before = self.defined_names.copy()
      self.defined_names.clear()
      self.defined_names.append(after)
      names_change(before, after)
    }
    _ => Same
  }
  match plan.list {
    Keep => ()
    Add(name) => self.sheets.push(Sheet::new(name))
    Rename(i, name) => self.sheets[i].name = name
    Remove(i) => self.sheets.remove(i) |> ignore
    Move(from, to) => {
      let s = self.sheets.remove(from)
      self.sheets.insert(to, s)
    }
  }
  self.history.push(plan.edit)
  {
    edit: plan.edit,
    formulas: plan.formulas,
    moved: plan.moved,
    changed: plan.changed,
    names,
    rewrote,
  }
}

///|
/// 番地を変える編集を当てる。確かめてから一度に変えるので、断るときはブックを変えない。
/// 当てた編集は記録し（history）、xlsx の書き戻しが、行の編集とシートの編集を開いたときの部品に当て直すのに使う。
fn Workbook::apply(
  self : Workbook,
  edit : BookEdit,
  rw : Rewrites,
  reach~ : MoveReach = Everywhere,
) -> Result[EditReport, ModelError] {
  match self.plan(edit, rw, reach) {
    Err(e) => Err(e)
    Ok(Noop) =>
      Ok({
        edit,
        formulas: [],
        moved: [],
        changed: [],
        names: Same,
        rewrote: false,
      })
    Ok(Apply(plan)) => Ok(self.commit(plan))
  }
}

///|
/// 編集を当て、元に戻せる編集（行か列かセルの削除と、範囲の移動）なら控えも返す。断るときは apply と同じ。
fn Workbook::apply_with_undo(
  self : Workbook,
  edit : BookEdit,
  rw : Rewrites,
  reach~ : MoveReach = Everywhere,
) -> Result[(EditReport, Restorable?), ModelError] {
  match edit {
    Lines(sheet, Delete(axis~, at~, count~, across~)) =>
      self
      .delete_with_undo(sheet, axis, at, count, across, rw)
      .map(p => (p.0, Some(Deleted(p.1))))
    Move(mv) =>
      self
      .move_with_undo_report(mv, rw, reach)
      .map(p => (p.0, Some(Moved(p.1))))
    _ => self.apply(edit, rw, reach~).map(r => (r, None))
  }
}

///|
/// 控えの編集を元に戻す。今も編集の直後の形のままの部分だけを書き戻し、戻さなかった部分を返す。
/// 返す report の edit は元に戻すのに当てた編集（削除なら同じ位置への挿入、移動なら逆向きの移動）。
fn Workbook::undo(
  self : Workbook,
  r : Restorable,
  rw : Rewrites,
  reach~ : MoveReach = Everywhere,
) -> Result[(EditReport, Array[NotRestored]), ModelError] {
  match r {
    Deleted(d) => self.undo_deleted(d, rw)
    Moved(m) => self.undo_moved(m, rw, reach)
  }
}

///|
/// 当てた編集を当てた順に。
pub fn Workbook::history(self : Workbook) -> Array[BookEdit] {
  self.history.copy()
}

///|
/// これまでに当てた行の編集（シートの名前と編集）を当てた順に。
pub fn Workbook::line_edits(self : Workbook) -> Array[(String, LineEdit)] {
  self.history.filter_map(e => {
    if e is Lines(s, l) {
      Some((s, l))
    } else {
      None
    }
  })
}

///|
/// これまでに当てたシートの編集と、その時点で当ててあった行の編集の数（line_edits の先頭から）。当てた順。
pub fn Workbook::sheet_edits(self : Workbook) -> Array[(Int32, SheetEdit)] {
  let out = []
  let mut lines = 0
  for e in self.history {
    match e {
      Lines(_, _) => lines += 1
      Sheet(s) => out.push((lines, s))
      Move(_) | Sort(_) => ()
    }
  }
  out
}

///|
/// これまでに当てた範囲の移動と、行の並べ替えの数。どちらも保存で当て直さず、開いたときの部品と比べて書く。
pub fn Workbook::range_moves(self : Workbook) -> Int32 {
  self.history.iter().filter(e => e is (Move(_) | Sort(_))).count()
}

///|
/// 番地の写し（locate）を逆にする編集。当てると、動いたセルが元の番地に戻る。中身は戻らない（削除の逆の挿入で
/// 消えたセルは戻らず、シートを足す逆の削除は足した後に書いた中身ごと消す）ので、元に戻すには Workbook::undo を使う。
/// シートの削除は、消したシートを指す式を #REF! にするので、番地を戻せず None。
pub fn BookEdit::inverse(self : BookEdit) -> BookEdit? {
  match self {
    Lines(s, Insert(axis~, at~, count~, across~)) =>
      Some(Lines(s, Delete(axis~, at~, count~, across~)))
    Lines(s, Delete(axis~, at~, count~, across~)) =>
      Some(Lines(s, Insert(axis~, at~, count~, across~)))
    Sheet(Add(name~)) => Some(Sheet(Delete(name~)))
    Sheet(Rename(from~, to~)) => Some(Sheet(Rename(from=to, to=from)))
    Sheet(Delete(..)) => None
    Sheet(Move(name~, from~, to~)) => Some(Sheet(Move(name~, from=to, to=from)))
    Move(mv) => Some(Move(mv.reverse()))
    Sort(order) => Some(Sort(order.inverse()))
  }
}

///|
/// 編集の前に sheet の at にあったセルが、編集の後にどこにあるか。シートの名前は大文字と小文字を区別せず、
/// To のシートの名前は編集の綴り（行の編集と並べ替えはそのシート、名前の変更は新しい名前、移動は先のシート）。
pub fn BookEdit::locate(
  self : BookEdit,
  sheet : String,
  at : CellRef,
) -> Located {
  // 綴りだけが違う名前（大文字と小文字だけを変えた名前の変更）も To にする。呼ぶ側がシートの綴りを取り直せるように
  let to = (s : String, c : CellRef) => {
    if c == at && s == sheet {
      Stays
    } else {
      To(s, c)
    }
  }
  match self {
    Lines(s, e) if same_name(s, sheet) =>
      match e.cell(at) {
        Some(c) => to(s, c)
        None => Gone
      }
    Lines(_, _) => Stays
    Sheet(Rename(from~, to=name)) if same_name(from, sheet) => to(name, at)
    Sheet(Delete(name~)) if same_name(name, sheet) => Gone
    Sheet(_) => Stays
    Move(mv) =>
      match mv.moved(sheet, at) {
        Some(c) => to(mv.to_sheet, c)
        None => if mv.overwritten(sheet, at) { Gone } else { Stays }
      }
    Sort(order) =>
      match order.moved(sheet, at) {
        Some(c) => to(order.sheet, c)
        None => Stays
      }
  }
}
