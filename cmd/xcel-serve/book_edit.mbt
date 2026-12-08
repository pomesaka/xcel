///|
/// 番地のずれる編集の、calc に当てる 1 歩。Do は書き戻せると確かめた編集を当て、Undo は控えで元に戻す。
priv enum EditStep {
  Do(Writable)
  Undo(@core.Restorable)
}

///|
/// 保存で書き戻せると確かめた（check_writable）、番地のずれる編集。EditStep::Do はこれだけを受ける。
priv struct Writable {
  edit : @core.BookEdit
}

///|
/// 番地のずれる編集 edit を保存で書き戻せるかを確かめる。書き戻せなければ、断る理由（409）。開いたファイルの無いブック
/// （--demo）は確かめない。calc に当てる前に呼ぶ（当てた後に断ると、ブックを変えたまま 409 を返すことになるため）。
fn check_writable(
  state : State,
  edit : @core.BookEdit,
) -> Result[Writable, Refused] {
  guard state.opened is File(book~, ..) else { return Ok({ edit, }) }
  try {
    match edit {
      Lines(sheet, e) => book.check_line_edit(sheet, e)
      Move(mv) => book.check_move(mv)
      Sort(order) => book.check_sort(order)
      Sheet(e) => book.check_sheet_edit(e)
    }
  } catch {
    e =>
      return Err({
        status: 409,
        message: "保存で書き戻せない\{edit_noun(edit)}なので断る: \{e}",
      })
  }
  Ok({ edit, })
}

///|
/// 断る文に入れる、編集の呼び名。
fn edit_noun(edit : @core.BookEdit) -> String {
  match edit {
    Lines(_, _) => "行か列の編集"
    Move(_) => "移動"
    Sort(_) => "並べ替え"
    Sheet(_) => "シートの編集"
  }
}

///|
/// step を calc に当てる（Calc::apply か Calc::undo）。断られたら、口に返す理由。当てて古くなった値（Report.stale）が
/// あれば、State.stale を立てる。
fn apply_edit(
  state : State,
  step : EditStep,
) -> Result[(@calc.Report, @calc.EditDone), Refused] {
  let done = match step {
    Do(w) => state.calc.apply(w.edit)
    Undo(r) => state.calc.undo(r)
  }
  match done {
    Ok((report, _) as r) => {
      if !report.stale.is_empty() {
        state.stale = true
      }
      Ok(r)
    }
    Err(e) => Err(step.refused(e))
  }
}

///|
/// calc が step を断った理由。シートが無ければ 404。編集ごとに決まる理由（refusal）が無い誤りは、その編集では出ない
/// はずの誤りなので、サーバーの誤りとして 500 にする（シートと範囲は、口が本文を読むときに確かめた）。
fn EditStep::refused(self : EditStep, e : @calc.CalcError) -> Refused {
  let edit = match self {
    Do(w) => w.edit
    Undo(Deleted(d)) => Lines(d.sheet(), d.restoring_edit())
    Undo(Moved(m)) => Move(m.restoring_move())
  }
  let refusal : (@core.ModelError) -> Refused? = match edit {
    Lines(_, _) => line_refusal
    Move(_) => move_refusal
    Sort(_) => sort_refusal
    Sheet(_) => sheet_edit_refusal
  }
  match e {
    NoSheet(s) | Model(NoSheet(s)) =>
      { status: 404, message: "シートが無い: " + s, }
    Model(m) if refusal(m) is Some(r) => r
    _ =>
      {
        status: 500,
        message: "\{edit_noun(edit)}が想定しない誤りで断られた: \{@debug.to_string(e)}",
      }
  }
}
