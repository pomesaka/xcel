///|
/// POST /api/merge と /api/unmerge。本文の形は @view.parse_merge_body。変えたら Outcome::Changed を返し、event: merge で流す。
/// 結合の返事は `{"version", "sheet", "merged": "B2:D4", "changed"}`、解除の返事は `{"version", "sheet", "removed": ["B2:D4", ...], "changed"}`。
/// changed は計算し直して値の変わったセルの数。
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
  let reply : Map[String, Json] = { "sheet": Json::string(sheet.name()) }
  let changed = match op {
    Merge => {
      // 重なりと塞ぐものは Calc::merge が確かめる（@core.Sheet::merge_blocker）
      let report = match state.calc.merge(sheet.name(), range) {
        Ok(r) => r
        Err(e) => return Err(refused_of_calc(e))
      }
      reply["merged"] = Json::string(range.to_a1())
      note_report(state, reply, report)
      true
    }
    Unmerge => {
      let (report, removed) = match state.calc.unmerge(sheet.name(), range) {
        Ok(p) => p
        Err(e) => return Err(refused_of_calc(e))
      }
      reply["removed"] = Json::array(removed.map(m => Json::string(m.to_a1())))
      note_report(state, reply, report)
      !removed.is_empty()
    }
  }
  let bumped = edits.version.bump_if(fresh, changed)
  reply["version"] = Json::number(edits.version.now.to_double())
  Ok(Outcome::of(Json::object(reply), bumped))
}

///|
/// 結合か解除で計算し直した結果を、返事の changed とサーバーの古さの印に写す。
fn note_report(
  state : State,
  reply : Map[String, Json],
  report : @calc.Report,
) -> Unit {
  state.note_stale(report)
  reply["changed"] = Json::number(report.changed.length().to_double())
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
