///|
/// POST /api/autofilter。本文の形は @view.parse_autofilter_body。変えたら Outcome::Changed を返し、event: autofilter で流す。
/// 返事の形は @view.FilterReply。元に戻すは、before を本文（sheet と一緒に）にして送る。
/// 条件を当てて行の隠れを作り直す（Calc::set_auto_filter）。
/// 本文の expect が今のフィルターと違えば 409（読んだ後にほかで変わった条件を上書きしない）。
/// 人の変更の記録（changes）には入れない。断るとき（4xx）は何も変えない。
fn handle_autofilter(
  state : State,
  edits : Edits,
  body : String,
) -> Result[Outcome, Refused] {
  let current = (name : String) => {
    state.book.sheet(name).bind(s => s.auto_filter())
  }
  let parse = j => @view.parse_autofilter_body(j, current)
  let (req, fresh) = match admit_body(edits, body, parse, r => r.base) {
    Ok(p) => p
    Err(r) => return Err(r)
  }
  let sheet = match state.sheet_named(req.sheet) {
    Ok(s) => s
    Err(r) => return Err(r)
  }
  let old = sheet.auto_filter()
  if req.expect is Some(e) && e != old {
    return Err(
      refused(
        409, "フィルターが読んだ後に変わった。今のフィルターを読み直して送る",
      ),
    )
  }
  let (report, rows) = match
    state.calc.set_auto_filter(sheet.name(), req.filter, rows?=req.rows) {
    Ok(r) => r
    Err(KeptFilter(_)) =>
      return Err(
        refused(
          409, "このフィルターは xcel が解釈しない条件（上位 10、日付のまとまり、色など）を持つので、条件を当て直せない。外す（filter: null）ことはできる",
        ),
      )
    Err(e) => return Err(refused(400, @debug.to_string(e)))
  }
  state.note_stale(report)
  let changed = old != req.filter || !rows.is_empty()
  let bumped = edits.version.bump_if(fresh, changed)
  let filter_json = (f : @core.AutoFilter?, with_xml : Bool) => {
    match f {
      Some(f) => @view.filter_to_json(f, with_xml~)
      None => Json::null()
    }
  }
  let reply : @view.FilterReply = {
    version: edits.version.now,
    sheet: sheet.name(),
    filter: filter_json(req.filter, false),
    rows: row_runs(rows.map(p => (p.0, !p.1))),
    // 解釈しない条件の XML も運び、外した後にも送り直して戻せるようにする
    before_filter: filter_json(old, true),
    before_rows: row_runs(rows),
    changed: report.changed.length(),
    circular: state.circular_json(),
  }
  Ok(Outcome::of(AutoFilter(reply), bumped))
}

///|
/// (行, 隠すか) の並び（行の順）を、続く行で同じ値の範囲 (最初, 最後, 隠すか) にまとめる。
fn row_runs(rows : Array[(Int32, Bool)]) -> Array[(Int32, Int32, Bool)] {
  let out : Array[(Int32, Int32, Bool)] = []
  for p in rows {
    match out.last() {
      Some((first, last, h)) if h == p.1 && last + 1 == p.0 =>
        out[out.length() - 1] = (first, p.0, h)
      _ => out.push((p.0, p.0, p.1))
    }
  }
  out
}
