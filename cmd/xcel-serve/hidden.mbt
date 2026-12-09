///|
/// POST /api/rows/hidden と /api/cols/hidden。本文の形は @view.parse_hidden_body。変えたら Outcome::Changed を返し、event: hidden で流す。
/// 返事の形は @view.HiddenReply。
/// 本文の expect と今の隠れが違う行か列は書かず、skipped に今の隠れを返す（元に戻すが、後からほかで変えた隠れを上書きしない）。行を隠すか見せると、SUBTOTAL と AGGREGATE を計算し直す（Calc::set_hidden_spans。範囲がいくつあっても 1 回だけ計算し、changed は値の変わったセルを 1 度だけ数える）。
/// 人の変更の記録（changes）には入れない（大きさと同じ）。断るとき（4xx）は何も変えない。
fn handle_hidden(
  state : State,
  edits : Edits,
  axis : @core.Axis,
  body : String,
) -> Result[Outcome, Refused] {
  let (req, fresh) = match
    admit_body(edits, body, j => @view.parse_hidden_body(j, axis), r => r.base) {
    Ok(p) => p
    Err(r) => return Err(r)
  }
  let sheet = match state.sheet_named(req.sheet) {
    Ok(s) => s
    Err(r) => return Err(r)
  }
  let last = req.at + req.count - 1
  let hidden_of = (i : Int32) => {
    match axis {
      Rows => sheet.row_hidden(i)
      Cols => sheet.column_hidden(i)
    }
  }
  let (targets, skipped) = expected_runs(req.at, last, hidden_of, req.expect)
  let before = targets
    .iter()
    .flat_map(t => runs_of(t.0, t.1, hidden_of).iter())
    .collect()
  // 隠れの変わる範囲だけを、まとめて当てる。1 つでもシートの外なら、何も変えずに断る
  let spans = targets.filter(t => {
    !runs_of(t.0, t.1, hidden_of).iter().all(b => b.2 == req.hidden)
  })
  let changed = !spans.is_empty()
  let values_changed = if changed {
    match state.calc.set_hidden_spans(sheet.name(), axis, spans, req.hidden) {
      Ok(report) => {
        state.note_stale(report)
        report.changed.length()
      }
      Err(e) => return Err(refused_of_calc(e))
    }
  } else {
    0
  }
  let bumped = edits.version.bump_if(fresh, changed)
  let span = (r : (Int32, Int32, Bool)) => @view.HiddenSpan::{
    at: r.0,
    count: r.1,
    hidden: r.2,
  }
  let reply : @view.HiddenReply = {
    version: edits.version.now,
    sheet: sheet.name(),
    axis,
    at: req.at,
    count: req.count,
    hidden: req.hidden,
    before: before.map(span),
    skipped: skipped.map(span),
    changed: values_changed,
    circular: state.circular_json(),
  }
  Ok(Outcome::of(reply.to_json(), bumped))
}

///|
/// 行か列 first から last の値 of を、同じ値が続く範囲 (最初, 数, 値) にまとめる。
fn[T : Eq] runs_of(
  first : Int32,
  last : Int32,
  of : (Int32) -> T,
) -> Array[(Int32, Int32, T)] {
  let out : Array[(Int32, Int32, T)] = []
  for i = first; i <= last; i = i + 1 {
    let v = of(i)
    match out.last() {
      Some((from, n, prev)) if prev == v =>
        out[out.length() - 1] = (from, n + 1, v)
      _ => out.push((i, 1, v))
    }
  }
  out
}

///|
/// 行か列 first から last のうち、値 of が expect と同じもの（書くもの）を続く範囲 (最初, 最後) に、違うもの（飛ばすもの）を
/// (最初, 数, 今の値) にまとめる。expect が None なら全部を書く。大きさと隠れの元に戻すが使う。
fn[T : Eq] expected_runs(
  first : Int32,
  last : Int32,
  of : (Int32) -> T,
  expect : T?,
) -> (Array[(Int32, Int32)], Array[(Int32, Int32, T)]) {
  guard expect is Some(want) else { return ([(first, last)], []) }
  let targets : Array[(Int32, Int32)] = []
  let skipped : Array[(Int32, Int32, T)] = []
  for r in runs_of(first, last, of) {
    if r.2 == want {
      match targets.last() {
        Some((a, b)) if b + 1 == r.0 =>
          targets[targets.length() - 1] = (a, r.0 + r.1 - 1)
        _ => targets.push((r.0, r.0 + r.1 - 1))
      }
    } else {
      skipped.push(r)
    }
  }
  (targets, skipped)
}
