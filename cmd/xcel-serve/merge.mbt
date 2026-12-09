///|
/// POST /api/merge と /api/unmerge。本文の形は @view.parse_merge_body。変えたら Outcome::Changed を返し、event: merge で流す。
/// 返事の形は @view.MergeReply。
/// 結合は、既にある結合と重なる、左上のほかのセルに値か式がある、配列数式かこぼれる式の範囲に掛かる、のどれかなら 409 で断る。
/// Excel は左上のほかの値を消して結合するが、ここでは値を黙って消さないよう断り、消すかは書き手に任せる。
/// こぼれる式は結合へこぼせないので、結合と解除は Calc::merge と Calc::unmerge を通し、こぼれる式を計算し直す。
/// 人が書いたセルは変えないので、人の変更の記録（changes）には入れない。断るとき（4xx）は何も変えない。
/// こぼれる式の範囲に掛かる結合は先に断るので、計算し直しで値が変わるのは、今は解除だけ。
fn handle_merge(
  state : State,
  edits : Edits,
  op : @view.MergeOp,
  body : String,
) -> Result[Outcome, Refused] {
  let (req, fresh) = match
    admit_body(edits, body, j => @view.parse_merge_body(j, op), r => r.base) {
    Ok(p) => p
    Err(r) => return Err(r)
  }
  let sheet = match state.sheet_named(req.sheet) {
    Ok(s) => s
    Err(r) => return Err(r)
  }
  let range = req.range
  let (change, report) : (@view.MergeChange, @calc.Report) = match op {
    Merge =>
      // 重なりと塞ぐものは Calc::merge が確かめる（@core.Sheet::merge_blocker）
      match state.calc.merge(sheet.name(), range) {
        Ok(r) => (Merged(range), r)
        Err(e) => return Err(refused_of_calc(e))
      }
    Unmerge =>
      match state.calc.unmerge(sheet.name(), range) {
        Ok((r, removed)) => (Removed(removed), r)
        Err(e) => return Err(refused_of_calc(e))
      }
  }
  state.note_stale(report)
  let changed = match change {
    Merged(_) => true
    Removed(list) => !list.is_empty()
  }
  let bumped = edits.version.bump_if(fresh, changed)
  let reply : @view.MergeReply = {
    version: edits.version.now,
    sheet: sheet.name(),
    change,
    changed: report.changed.length(),
  }
  Ok(Outcome::of(reply.to_json(), bumped))
}

///|
/// SSE の event: merge の返事に足す data。返事に op（"merge" か "unmerge"）を足したもの。
fn merge_data(reply : Json, op : @view.MergeOp) -> Json {
  let data = match reply {
    Object(o) => o.copy()
    _ => {}
  }
  data["op"] = Json::string(@view.merge_op_name(op))
  Json::object(data)
}
