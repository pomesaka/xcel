///|
/// POST /api/rows/hidden と /api/cols/hidden。本文の形は @view.parse_hidden_body。変えたら Outcome::Changed を返し、event: hidden で流す。
/// 返事は `{"version", "sheet", "axis": "rows"|"cols", "at", "count", "hidden", "before": [{"at", "count", "hidden"}],
/// "skipped": [{"at", "count", "hidden"}], "changed": 値の変わったセルの数, "circular"}`。before は替える前の隠れを、
/// 同じ値が続く行か列ごとにまとめたもの。項目の expect は書いた後の隠れ。元に戻すは、これを 1 つずつ送る。
/// 本文の expect と今の隠れが違う行か列は書かず、skipped に今の隠れを返す（元に戻すが、後からほかで変えた隠れを上書きしない）。行を隠すか見せると、SUBTOTAL と AGGREGATE を計算し直す（Calc::set_hidden）。
/// 人の変更の記録（changes）には入れない（大きさと同じ）。断るとき（4xx）は何も変えない。
fn handle_hidden(
  state : State,
  edits : Edits,
  axis : @core.Axis,
  body : String,
) -> Outcome {
  let j = @json.parse(body) catch {
    _ => return Unchanged(400, error_json("本文が JSON でない"))
  }
  let req = match @view.parse_hidden_body(j, axis) {
    Ok(r) => r
    Err(m) => return Unchanged(400, error_json(m))
  }
  if check_base(edits, req.base) is Some(r) {
    return Unchanged(r.status, error_json(r.message))
  }
  guard state.book.sheet(req.sheet) is Some(sheet) else {
    return Unchanged(404, error_json("シートが無い: " + req.sheet))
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
  let mut values_changed = 0
  let mut changed = false
  for t in targets {
    if runs_of(t.0, t.1, hidden_of).iter().all(b => b.2 == req.hidden) {
      continue
    }
    // 範囲は parse_hidden_body がシートの中と確かめたので、断られたらサーバーの誤り
    let report = match
      state.calc.set_hidden(sheet.name(), axis, t.0, t.1, req.hidden) {
      Ok(r) => r
      Err(e) =>
        abort(
          "隠れの範囲が断られた: \{t.0}..\{t.1}: \{@debug.to_string(e)}",
        )
    }
    if !report.stale.is_empty() {
      state.stale = true
    }
    values_changed += report.changed.length()
    changed = true
  }
  let bumped = edits.version.bump_if(changed)
  let reply : Json = {
    "version": Json::number(edits.version.now.to_double()),
    "sheet": Json::string(sheet.name()),
    "axis": Json::string(@view.axis_name(axis)),
    "at": Json::number(req.at.to_double()),
    "count": Json::number(req.count.to_double()),
    "hidden": Json::boolean(req.hidden),
    "before": Json::array(
      before.map(r => {
        "at": Json::number(r.0.to_double()),
        "count": Json::number(r.1.to_double()),
        "hidden": Json::boolean(r.2),
        "expect": Json::boolean(req.hidden),
      }),
    ),
    "skipped": Json::array(
      skipped.map(r => {
        "at": Json::number(r.0.to_double()),
        "count": Json::number(r.1.to_double()),
        "hidden": Json::boolean(r.2),
      }),
    ),
    "changed": Json::number(values_changed.to_double()),
    "circular": state.circular_json(),
  }
  Outcome::of(reply, bumped)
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
