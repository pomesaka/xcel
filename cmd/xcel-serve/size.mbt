///|
/// POST /api/rows/height と /api/cols/width。本文の形は @view.parse_size_body。返すのは（状態の番号, 返事, event: size で流すか）。
/// 返事は `{"version", "sheet", "axis": "rows"|"cols", "at", "count", "size", "before": [{"at", "count", "height" か "width", "expect",
/// "fit"?}], "skipped": [{"at", "count", "height" か "width", "why"}]}`。before は替える前の大きさを、同じ大きさ（と種類）が続く行か列
/// ごとにまとめたもの（null は既定）。項目の expect は書いた後の大きさで、fit は前の高さが中身に合わせた高さ（Fitted）だったときだけ
/// true。元に戻すは、これに sheet を足して 1 つずつ送る（欄は本文と同じ）。
/// 書かずに skipped に今の大きさを返す行か列は 2 つ。why が changed は、本文の expect と今の大きさが違う（元に戻すが、後から
/// ほかで変えた大きさを上書きしない）。why が custom は、expect の無い fit の本文で、今の高さが手で決めた高さ（Custom）の行
/// （中身に合わせる書き込みが、人の決めた高さを変えない）。expect の付いた fit（元に戻す）は、送り手が今の大きさを知っているので
/// Custom の行も書く。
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
  // 書かれた大きさと、それが中身に合わせた高さか。列はいつも false
  let written = (i : Int32) => {
    match axis {
      Rows =>
        match sheet.row_height_kind(i) {
          Some(Custom(h)) => (Some(h), false)
          Some(Fitted(h)) => (Some(h), true)
          None => (None, false)
        }
      Cols => (sheet.custom_column_width(i), false)
    }
  }
  let size_of = (i : Int32) => written(i).0
  let (expected, changed_runs) = expected_runs(
    req.at,
    last,
    size_of,
    req.expect,
  )
  let skipped = changed_runs.map(r => (r.0, r.1, r.2, "changed"))
  // expect の無い fit は、手で決めた高さの行を書かず、その範囲を今の高さごとに skipped へ入れる（expect が無いので
  // expected は範囲の全部）
  let targets = if req.fit && req.expect is None {
    let custom = (i : Int32) => size_of(i) is Some(_) && !written(i).1
    let keep = []
    for r in runs_of(req.at, last, custom) {
      if r.2 {
        for c in runs_of(r.0, r.0 + r.1 - 1, size_of) {
          skipped.push((c.0, c.1, c.2, "custom"))
        }
      } else {
        keep.push((r.0, r.0 + r.1 - 1))
      }
    }
    keep
  } else {
    expected
  }
  // 替える前の大きさを、同じ大きさと種類が続く範囲にまとめる
  let before = targets
    .iter()
    .flat_map(t => runs_of(t.0, t.1, written).iter())
    .collect()
  // fit の本文は高さの数を持つ（null との組は parse_size_body が断る）
  let want = (req.size, req.fit)
  let changed = before.iter().any(b => b.2 != want)
  if changed {
    let height : @core.RowHeight? = match want {
      (Some(h), true) => Some(Fitted(h))
      (Some(h), false) => Some(Custom(h))
      (None, _) => None
    }
    for t in targets {
      // 範囲は parse_size_body がシートの中と確かめたので、断られたらサーバーの誤り
      let r = match axis {
        Rows => sheet.set_row_height(t.0, t.1, height)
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
        j[@view.size_key(axis)] = size_json(b.2.0)
        if b.2.1 {
          j["fit"] = Json::boolean(true)
        }
        Json::object(j)
      }),
    ),
    "skipped": Json::array(
      skipped.map(b => {
        let j : Map[String, Json] = {
          "at": Json::number(b.0.to_double()),
          "count": Json::number(b.1.to_double()),
          "why": Json::string(b.3),
        }
        j[@view.size_key(axis)] = size_json(b.2)
        Json::object(j)
      }),
    ),
  }
  (200, reply, changed)
}
