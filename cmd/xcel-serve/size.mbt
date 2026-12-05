///|
/// POST /api/rows/height と /api/cols/width。本文の形は @view.parse_size_body。返すのは（状態の番号, 返事, event: size で流すか）。
/// 返事は `{"version", "sheet", "axis": "rows"|"cols", "at", "count", "size", "before": [{"at", "count", "size"}]}`。
/// before は替える前の大きさを、同じ大きさが続く行か列ごとにまとめたもの（null は既定）。元に戻すは、これを 1 つずつ送る。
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
  let before : Array[(Int32, Int32, Double?)] = []
  for i = req.at; i <= last; i = i + 1 {
    let s = size_of(i)
    match before.last() {
      Some((from, n, prev)) if prev == s =>
        before[before.length() - 1] = (from, n + 1, s)
      _ => before.push((i, 1, s))
    }
  }
  let changed = before.iter().any(b => b.2 != req.size)
  if changed {
    // 範囲は parse_size_body がシートの中と確かめたので、断られたらサーバーの誤り
    let r = match axis {
      Rows => sheet.set_row_height(req.at, last, req.size)
      Cols => sheet.set_column_width(req.at, last, req.size)
    }
    guard r is Ok(_) else {
      abort("大きさの範囲が断られた: \{req.at}..\{last}")
    }
    edits.version += 1
  }
  let size_json = (s : Double?) => {
    match s {
      Some(n) => Json::number(n)
      None => Json::null()
    }
  }
  let reply : Json = {
    "version": Json::number(edits.version.to_double()),
    "sheet": Json::string(sheet.name()),
    "axis": Json::string(@view.axis_name(axis)),
    "at": Json::number(req.at.to_double()),
    "count": Json::number(req.count.to_double()),
    "size": size_json(req.size),
    "before": Json::array(
      before.map(b => {
        let j : Json = {
          "at": Json::number(b.0.to_double()),
          "count": Json::number(b.1.to_double()),
          "size": size_json(b.2),
        }
        j
      }),
    ),
  }
  (200, reply, changed)
}
