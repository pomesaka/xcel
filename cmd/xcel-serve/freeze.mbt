///|
/// POST /api/freeze。本文の形は @view.parse_freeze_body、返事の形は @view.FreezeReply。変えたら Outcome::Changed を返し、
/// event: freeze で流す。元に戻すは、返事の undo を同じ口へ送る。
/// 固定は計算に響かないので、Calc を通さずにシートへ書く。本文の expect が今の固定と違えば 409
/// （読んだ後にほかで変わった固定を上書きしない）。人の変更の記録（changes）には入れない。断るとき（4xx）は何も変えない。
fn handle_freeze(
  state : State,
  edits : Edits,
  body : String,
) -> Result[Outcome, Refused] {
  let (req, fresh) = match
    admit_body(edits, body, @view.parse_freeze_body, r => r.base) {
    Ok(p) => p
    Err(r) => return Err(r)
  }
  let sheet = match state.sheet_named(req.sheet) {
    Ok(s) => s
    Err(r) => return Err(r)
  }
  let old = sheet.freeze()
  if req.expect is Some(e) && e != old {
    return Err(
      refused(
        409, "固定が読んだ後に変わった。今の固定を読み直して送る",
      ),
    )
  }
  // 0,0 と負の数は本文を読むときに断っているので、ここで断るのはシートの端を超える数だけ
  if sheet.set_freeze(req.freeze) is Err(_) {
    return Err(
      refused(
        400,
        "固定する行は \{@core.MAX_ROWS - 1} まで、列は \{@core.MAX_COLS - 1} までにする",
      ),
    )
  }
  let bumped = edits.version.bump_if(fresh, old != req.freeze)
  let reply : @view.FreezeReply = {
    version: edits.version.now,
    sheet: sheet.name(),
    freeze: req.freeze,
    before: old,
  }
  Ok(Outcome::of(Freeze(reply), bumped))
}
