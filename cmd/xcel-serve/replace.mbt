///|
/// POST /api/replace。本文の形は @view.parse_replace_body。受けた時点のブックで、範囲の文字の値のセルの置き換えを
/// @view.replace_plan で決め、POST /api/set と同じ apply_set（plan_write、書き手の記録、下流の再計算）で書く。
/// 書けたら版を 1 つだけ上げる。置き換えるセルが無いか dry_run なら、何も変えず版を上げない。
/// 返事は @view.ReplaceReply。replaced は書いたセル（dry_run なら書く予定）で、set が書けなかったセル（結合の中など）は
/// set の skipped に入る。断るとき（4xx）は何も変えない。
fn handle_replace(
  state : State,
  edits : Edits,
  body : String,
  writer~ : Writer,
) -> Result[Outcome, Refused] {
  let (req, fresh) = match
    admit_body(edits, body, @view.parse_replace_body, r => r.base) {
    Ok(p) => p
    Err(r) => return Err(r)
  }
  let sheet = match state.sheet_named(req.sheet) {
    Ok(s) => s
    Err(r) => return Err(r)
  }
  let plan = @view.replace_plan(
    state.book,
    sheet,
    req.range,
    req.find,
    req.replacement,
    at => state.calc.is_spilled(req.sheet, at),
  )
  // 1 回の set で書ける数を超えたら、半分だけ置き換えずに断る（dry_run も同じに断り、当てたときと答えを揃える）
  guard plan.edits.length() <= @view.cell_write_limit else {
    return Err(
      refused(
        400,
        "置き換えるセルが \{plan.edits.length()} あり、1 回に書ける \{@view.cell_write_limit} を超える。範囲を分けて置き換える",
      ),
    )
  }
  let empty_set : @view.SetReply = {
    version: edits.version.now,
    sheet: req.sheet,
    written: [],
    skipped: [],
    cells: [],
    circular: state.circular_json(),
    renamed: [],
    hints: [],
  }
  if req.dry_run || plan.edits.is_empty() {
    let reply : @view.ReplaceReply = {
      set: empty_set,
      dry_run: req.dry_run,
      replaced: plan.edits,
      kept: plan.kept,
    }
    return Ok(Unchanged(reply.to_json()))
  }
  let set_body : @view.SetBody = {
    sheet: req.sheet,
    cells: plan.edits.map(e => e.write()),
    base: None,
    undoes: None,
  }
  apply_set(state, edits, set_body, writer~, Admitted(fresh)).map(res => {
    let set = res.reply(
      version=edits.version.now,
      circular=state.circular_json(),
    )
    let written : @hashset.HashSet[@core.CellRef] = @hashset.HashSet::from_array(
      set.written.map(w => w.at),
    )
    let reply : @view.ReplaceReply = {
      set,
      dry_run: false,
      // 書いたセルだけ。書けなかったセルは set.skipped にある
      replaced: plan.edits.filter(e => written.contains(e.at)),
      kept: plan.kept,
    }
    Outcome::of(Replace(reply), res.bumped)
  })
}
