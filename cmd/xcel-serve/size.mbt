///|
/// POST /api/rows/height と /api/cols/width。本文の形は @view.parse_size_body。返すのは（状態の番号, 返事, event: size で流すか）。
/// 返事は `{"version", "sheet", "axis": "rows"|"cols", "at", "count", "size", "before": [{"at", "count", "height" か "width", "expect"}],
/// "skipped": [{"at", "count", "height" か "width"}]}`。before は替える前の大きさを、同じ大きさが続く行か列ごとにまとめたもの
/// （null は既定）。項目の expect は書いた後の大きさ。元に戻すは、これに sheet を足して 1 つずつ送る（欄は本文と同じ）。本文の expect と今の大きさが違う
/// 行か列は書かず、skipped に今の大きさを返す（元に戻すが、後からほかで変えた大きさを上書きしない）。
/// 大きさは値と式を変えないので、再計算せず、人の変更の記録（changes）にも入れない。断るとき（4xx）は何も変えない。
fn handle_size(
  state : State,
  edits : Edits,
  axis : @core.Axis,
  body : String,
) -> (Int32, Json, Bool) {
  let j = @json.parse(body) catch {
    _ => return (400, error_json("本文が JSON でない"), false)
  }
  let req = match @view.parse_size_body(j, axis) {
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
  let size_of = (i : Int32) => {
    match axis {
      Rows => sheet.custom_row_height(i)
      Cols => sheet.custom_column_width(i)
    }
  }
  // 替える前の大きさを、同じ大きさが続く範囲にまとめる
  let (targets, skipped) = expected_runs(req.at, last, size_of, req.expect)
  let before = targets
    .iter()
    .flat_map(t => runs_of(t.0, t.1, size_of).iter())
    .collect()
  let changed = before.iter().any(b => b.2 != req.size)
  if changed {
    for t in targets {
      // 範囲は parse_size_body がシートの中と確かめたので、断られたらサーバーの誤り
      let r = match axis {
        Rows => sheet.set_row_height(t.0, t.1, req.size)
        Cols => sheet.set_column_width(t.0, t.1, req.size)
      }
      guard r is Ok(_) else {
        abort("大きさの範囲が断られた: \{t.0}..\{t.1}")
      }
    }
    edits.version += 1
  }
  let size_json = @view.size_json
  let reply : Json = {
    "version": Json::number(edits.version.to_double()),
    "sheet": Json::string(sheet.name()),
    "axis": Json::string(@view.axis_name(axis)),
    "at": Json::number(req.at.to_double()),
    "count": Json::number(req.count.to_double()),
    "size": size_json(req.size),
    "before": Json::array(
      before.map(b => {
        let j : Map[String, Json] = {
          "at": Json::number(b.0.to_double()),
          "count": Json::number(b.1.to_double()),
          "expect": size_json(req.size),
        }
        j[@view.size_key(axis)] = size_json(b.2)
        Json::object(j)
      }),
    ),
    "skipped": Json::array(
      skipped.map(b => {
        let j : Map[String, Json] = {
          "at": Json::number(b.0.to_double()),
          "count": Json::number(b.1.to_double()),
        }
        j[@view.size_key(axis)] = size_json(b.2)
        Json::object(j)
      }),
    ),
  }
  (200, reply, changed)
}
