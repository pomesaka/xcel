///|
/// POST /api/autofilter。本文の形は @view.parse_autofilter_body。返すのは（状態の番号, 返事, event: autofilter で流すか）。
/// 返事は `{"version", "sheet", "filter": filter | null, "rows": [{"at", "count", "hidden"}], "before": {"filter", "rows"},
/// "changed": 値の変わったセルの数, "circular"}`。rows は隠れを変えた行の今の隠れ、before.rows はその行の前の隠れ。
/// 元に戻すは、before を本文（sheet と一緒に）にして送る。条件を当てて行の隠れを作り直す（Calc::set_auto_filter）。
/// 本文の expect が今のフィルターと違えば 409（読んだ後にほかで変わった条件を上書きしない）。
/// 人の変更の記録（changes）には入れない。断るとき（4xx）は何も変えない。
fn handle_autofilter(
  state : State,
  edits : Edits,
  body : String,
) -> (Int32, Json, Bool) {
  let j = @json.parse(body) catch {
    _ => return (400, error_json("本文が JSON でない"), false)
  }
  let current = (name : String) => {
    state.book.sheet(name).bind(s => s.auto_filter())
  }
  let req = match @view.parse_autofilter_body(j, current) {
    Ok(r) => r
    Err(m) => return (400, error_json(m), false)
  }
  if check_base(edits, req.base) is Some(r) {
    return (r.status, error_json(r.message), false)
  }
  guard state.book.sheet(req.sheet) is Some(sheet) else {
    return (404, error_json("シートが無い: " + req.sheet), false)
  }
  let old = sheet.auto_filter()
  if req.expect is Some(e) && e != old {
    return (
      409,
      error_json(
        "フィルターが読んだ後に変わった。今のフィルターを読み直して送る",
      ),
      false,
    )
  }
  let (report, rows) = match
    state.calc.set_auto_filter(sheet.name(), req.filter, rows?=req.rows) {
    Ok(r) => r
    Err(KeptFilter(_)) =>
      return (
        409,
        error_json(
          "このフィルターは xcel が解釈しない条件（上位 10、日付のまとまり、色など）を持つので、条件を当て直せない。外す（filter: null）ことはできる",
        ),
        false,
      )
    Err(e) => return (400, error_json(@debug.to_string(e)), false)
  }
  if !report.stale.is_empty() {
    state.stale = true
  }
  let changed = old != req.filter || !rows.is_empty()
  if changed {
    edits.bump() |> ignore
  }
  let filter_json = (f : @core.AutoFilter?, with_xml : Bool) => {
    match f {
      Some(f) => @view.filter_to_json(f, with_xml~)
      None => Json::null()
    }
  }
  let reply : Json = {
    "version": Json::number(edits.version.to_double()),
    "sheet": Json::string(sheet.name()),
    "filter": filter_json(req.filter, false),
    "rows": @view.rows_json(row_runs(rows.map(p => (p.0, !p.1)))),
    "before": {
      // 解釈しない条件の XML も運び、外した後にも送り直して戻せるようにする
      "filter": filter_json(old, true),
      "rows": @view.rows_json(row_runs(rows)),
    },
    "changed": Json::number(report.changed.length().to_double()),
    "circular": state.circular_json(),
  }
  (200, reply, changed)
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
