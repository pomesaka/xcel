///|
/// POST /api/rows/hidden と /api/cols/hidden。本文の形は @view.parse_hidden_body。返すのは（状態の番号, 返事, event: hidden で流すか）。
/// 返事は `{"version", "sheet", "axis": "rows"|"cols", "at", "count", "hidden", "before": [{"at", "count", "hidden"}],
/// "changed": 値の変わったセルの数, "circular"}`。before は替える前の隠れを、同じ値が続く行か列ごとにまとめたもの。
/// 元に戻すは、これを 1 つずつ送る。行を隠すか見せると、SUBTOTAL と AGGREGATE を計算し直す（Calc::set_hidden）。
/// 人の変更の記録（changes）には入れない（大きさと同じ）。断るとき（4xx）は何も変えない。
fn handle_hidden(
  state : State,
  edits : Edits,
  axis : @core.Axis,
  body : String,
) -> (Int32, Json, Bool) {
  let j = @json.parse(body) catch {
    _ => return (400, error_json("本文が JSON でない"), false)
  }
  let req = match @view.parse_hidden_body(j, axis) {
    Ok(r) => r
    Err(m) => return (400, error_json(m), false)
  }
  if check_base(edits, req.base) is Some(r) {
    return (r.status, error_json(r.message), false)
  }
  guard state.book.sheet(req.sheet) is Some(sheet) else {
    return (404, error_json("シートが無い: " + req.sheet), false)
  }
  let last = req.at + req.count - 1
  let hidden_of = (i : Int32) => {
    match axis {
      Rows => sheet.row_hidden(i)
      Cols => sheet.column_hidden(i)
    }
  }
  let before = runs_of(req.at, last, hidden_of)
  let changed = before.iter().any(b => b.2 != req.hidden)
  let mut values_changed = 0
  if changed {
    // 範囲は parse_hidden_body がシートの中と確かめたので、断られたらサーバーの誤り
    let report = match
      state.calc.set_hidden(sheet.name(), axis, req.at, last, req.hidden) {
      Ok(r) => r
      Err(e) =>
        abort(
          "隠れの範囲が断られた: \{req.at}..\{last}: \{@debug.to_string(e)}",
        )
    }
    if !report.stale.is_empty() {
      state.stale = true
    }
    values_changed = report.changed.length()
    edits.version += 1
  }
  let reply : Json = {
    "version": Json::number(edits.version.to_double()),
    "sheet": Json::string(sheet.name()),
    "axis": Json::string(@view.axis_name(axis)),
    "at": Json::number(req.at.to_double()),
    "count": Json::number(req.count.to_double()),
    "hidden": Json::boolean(req.hidden),
    "before": runs_json(before),
    "changed": Json::number(values_changed.to_double()),
    "circular": state.circular_json(),
  }
  (200, reply, changed)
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
/// 隠れの範囲を `[{"at", "count", "hidden"}]` にする。
fn runs_json(runs : Array[(Int32, Int32, Bool)]) -> Json {
  Json::array(
    runs.map(r => {
      let j : Json = {
        "at": Json::number(r.0.to_double()),
        "count": Json::number(r.1.to_double()),
        "hidden": Json::boolean(r.2),
      }
      j
    }),
  )
}
