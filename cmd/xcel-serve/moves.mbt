///|
/// POST /api/move。範囲を動かす（Excel の切り取りと貼り付け）。本文の形は @view.parse_move_body。
/// 返すのは（状態の番号, 返事, event: move で流すか）。返事は
/// `{"version", "sheet", "from", "to_sheet", "to"（先の範囲）, "changed": 値の変わったセルの数,
/// "restored": {"written", "skipped"}（本文の restore を書いた結果。restore が無ければ空）, "comments_moved": [id],
/// "circular", "undo": 同じ口へ送ると元に戻る本文。逆向きの移動が上書きするセルの、当て終えた後の中身を expect に持つ}`。元と同じ所への移動は何も変えず、版を上げず、undo は null。
/// undo の返事の undo を送ると、やり直しになる。移動と restore は 1 つの版で当てる。
/// 番地のずれる編集なので、行の編集と同じく rows_version を上げ、移動の前の base の書き込みを 409 で断る。
/// 断るとき（4xx）は何も変えない。
fn handle_move(
  state : State,
  edits : Edits,
  comments : @comment.Comments,
  body : String,
) -> (Int32, Json, Bool) {
  let j = @json.parse(body) catch {
    _ => return (400, error_json("本文が JSON でない"), false)
  }
  let req = match @view.parse_move_body(j) {
    Ok(r) => r
    Err(m) => return (400, error_json(m), false)
  }
  match apply_move(state, edits, comments, req) {
    Ok((data, moved)) => (200, data, moved)
    Err(r) => (r.status, error_json(r.message), false)
  }
}

///|
/// 範囲の移動を当てる。保存で書き戻せない移動は、モデルに当てる前に断る（当てると戻せないため）。
fn apply_move(
  state : State,
  edits : Edits,
  comments : @comment.Comments,
  req : @view.MoveBody,
) -> Result[(Json, Bool), Refused] {
  if check_base(edits, req.base) is Some(r) {
    return Err(r)
  }
  guard state.book.sheet(req.mv.from_sheet) is Some(src) else {
    return Err({
      status: 404,
      message: "シートが無い: " + req.mv.from_sheet,
    })
  }
  guard state.book.sheet(req.mv.to_sheet) is Some(dst) else {
    return Err({
      status: 404,
      message: "シートが無い: " + req.mv.to_sheet,
    })
  }
  let mv = { ..req.mv, from_sheet: src.name(), to_sheet: dst.name(), }
  let dest = mv.dest()
  // 元と同じ所への移動は何も変えない。set と同じく版を上げない（ほかの書き手の base を古くしない）
  if mv.same_sheet() && mv.to == mv.from.start && req.restore.is_empty() {
    let reply : Json = {
      "version": Json::number(edits.version.to_double()),
      "sheet": Json::string(mv.from_sheet),
      "from": Json::string(mv.from.to_a1()),
      "to_sheet": Json::string(mv.to_sheet),
      "to": Json::string(dest.to_a1()),
      "changed": Json::number(0.0),
      "restored": { "written": [], "skipped": [] },
      "comments_moved": [],
      "circular": state.circular_json(),
      "undo": Json::null(),
    }
    return Ok((reply, false))
  }
  for p in req.restore {
    if state.book.sheet(p.0) is None {
      return Err({
        status: 404,
        message: "restore のシートが無い: " + p.0,
      })
    }
  }
  if state.opened is File(book~, ..) {
    book.check_move(mv) catch {
      e =>
        return Err({
          status: 409,
          message: "保存で書き戻せない移動なので断る: \{e}",
        })
    }
  }
  // 移動の前の中身。上書きされるセル（元に戻す）と、人の変更の記録に使う
  let overwritten : Array[Overwritten] = []
  // 上書きされる配列数式の範囲。restore（POST /api/set の形）は配列数式を書けないので、元に戻すときに戻さない
  let arrays = dst
    .cells()
    .filter_map(p => {
      match p.1.formula {
        Some({ kind: Array(r), .. }) if mv.overwritten(dst.name(), p.0) =>
          Some(r)
        _ => None
      }
    })
    .collect()
  for p in dst.cells() {
    if mv.overwritten(dst.name(), p.0) {
      overwritten.push({
        at: p.0,
        entry: human_entry(state, dst, p.0),
        style: p.1.style,
        in_array: arrays.iter().any(r => r.contains(p.0)),
      })
    }
  }
  if req.expect is Some(expect) {
    let now : Map[@core.CellRef, @view.Entry] = Map([])
    for o in overwritten {
      if o.entry != Value(Empty) {
        now[o.at] = o.entry
      }
    }
    let wanted : Map[@core.CellRef, @view.Entry] = Map([])
    for p in expect {
      if p.1 != Value(Empty) {
        wanted[p.0] = p.1
      }
    }
    let differs = match
      now.iter().find_first(p => wanted.get(p.0) != Some(p.1)) {
      Some(p) => Some(p)
      None => wanted.iter().find_first(p => now.get(p.0) != Some(p.1))
    }
    if differs is Some((at, _)) {
      return Err({
        status: 409,
        message: "移す先の \{mv.to_sheet}!\{at.to_a1()} が、この本文を作った後に変わった。読み直してから動かす",
      })
    }
  }
  let touched : Array[(@core.Sheet, @core.CellRef, @view.Entry)] = []
  // 人の移動は、中身の変わるセル（元の範囲のセルと、先で置かれるか上書きされるセル）を記録する
  if req.client != "" {
    for p in src.cells() {
      if mv.moved(src.name(), p.0) is Some(to) {
        touched.push((src, p.0, human_entry(state, src, p.0)))
        touched.push((dst, to, human_entry(state, dst, to)))
      }
    }
    for o in overwritten {
      touched.push((dst, o.at, o.entry))
    }
  }
  let (report, moved) = match state.calc.move_range(mv) {
    Ok(r) => r
    Err(Model(SplitsArray(at, range))) =>
      return Err({
        status: 409,
        message: "配列数式かこぼれた範囲 \{range.to_a1()}（\{at}）の一部だけを動かすか上書きする移動は断る",
      })
    Err(Model(SplitsMerge(sheet, range))) =>
      return Err({
        status: 409,
        message: "結合 \{sheet}!\{range.to_a1()} の一部だけを動かすか上書きする移動は断る",
      })
    Err(Model(UnreadableFormula(at, formula))) =>
      return Err({
        status: 409,
        message: "式を読めないので、参照を書き換えられない: \{at} の =\{formula}",
      })
    Err(NoSheet(s) | Model(NoSheet(s))) =>
      return Err({ status: 404, message: "シートが無い: " + s, })
    // 範囲は parse_move_body が確かめた。ほかの誤りは移動では出ない。出たらサーバーの誤り
    Err(e) =>
      return Err({
        status: 500,
        message: "範囲の移動が想定しない誤りで断られた: \{@debug.to_string(e)}",
      })
  }
  if !report.stale.is_empty() {
    state.stale = true
  }
  let after = moved.rewritten.map(r => {
    let text = match state.book.sheet(r.sheet).bind(s => s.get(r.at)) {
      Some({ formula: Some(f), .. }) => f.text
      _ => r.before
    }
    (r, text)
  })
  let undo = move_undo(mv, overwritten, after)
  let version = edits.version + 1
  // 元に戻すときの restore は、移動と同じ版で書く（apply_set が上げた版は下で戻す）
  let (written, skipped) = apply_restore(state, edits, req.restore, req.client)
  // 元に戻す移動が上書きするセルの、この本文を当て終えた後の中身。元に戻すときの期待にする
  let expect = []
  for p in src.cells() {
    if undo.mv.overwritten(src.name(), p.0) {
      let e = human_entry(state, src, p.0)
      if e != Value(Empty) {
        expect.push((p.0, e))
      }
    }
  }
  let undo = { ..undo, expect: Some(expect), }
  for t in touched {
    track_human(edits.pending, { sheet: t.0.name(), at: t.1, }, t.2)
  }
  // 条件付き書式の範囲と式が変わる。ほかのシートの式も動いたセルを指しうるので、全部作り直す
  state.cf.clear()
  let comments_moved = comments.move_range(mv)
  edits.version = version
  edits.rows_version = version
  let reply : Json = {
    "version": Json::number(version.to_double()),
    "sheet": Json::string(mv.from_sheet),
    "from": Json::string(mv.from.to_a1()),
    "to_sheet": Json::string(mv.to_sheet),
    "to": Json::string(dest.to_a1()),
    "changed": Json::number(report.changed.length().to_double()),
    "restored": {
      "written": Json::array(written),
      "skipped": Json::array(skipped),
    },
    "comments_moved": Json::array(comments_moved.map(id => Json::string(id))),
    "circular": state.circular_json(),
    "undo": undo.to_json(),
  }
  Ok((reply, true))
}

///|
/// 移動で上書きされたセルの、移動の前の中身。
priv struct Overwritten {
  at : @core.CellRef
  entry : @view.Entry
  style : Int32
  /// 配列数式の範囲のセル
  in_array : Bool
}

///|
/// 移動を元に戻す本文。逆向きに動かし、上書きしたセルと、逆向きの移動では戻らない式（#REF! にした参照、
/// 別のシートへ移した式に付けたシート名）を restore で書き戻す。restore の expect は、逆向きの移動の後の中身にする
/// （その後にほかで変わったセルは、サーバーが書かずに skipped で返す）。
/// after は、綴りの変わった式と、移動の後の式（ファイルの綴り）。
/// FIXME: 上書きで消えた結合、条件付き書式と入力規則の部分、#REF! にした定義された名前、上書きした配列数式
/// （restore の形の POST /api/set で書けない）は戻さない。範囲の参照の片方の端だけを動かして並べ直した参照
/// （A1:A2 の A1 を E1 へ動かした A1:E2）は、逆向きの移動で戻らず、セルの式は restore で戻すが、名前、規則、
/// 配列数式の式は戻さない。移動の後の行の編集は確かめない（逆向きの移動は古い番地で動かす）
fn move_undo(
  mv : @core.RangeMove,
  overwritten : Array[Overwritten],
  after : Array[(@core.MovedFormula, String)],
) -> @view.MoveBody {
  let back : @core.RangeMove = {
    from_sheet: mv.to_sheet,
    from: mv.dest(),
    to_sheet: mv.from_sheet,
    to: mv.from.start,
  }
  let rewrite = @formula.move_rewrite(back)
  let restore : Array[(String, @view.CellWrite)] = []
  for o in overwritten {
    if (o.entry == Value(Empty) && o.style == 0) || o.in_array {
      continue
    }
    restore.push(
      (
        mv.to_sheet,
        {
          at: o.at,
          entry: o.entry,
          expect: Some(Value(Empty)),
          style: if o.style != 0 {
            Some(Restore(to=o.style, expect=0))
          } else {
            None
          },
        },
      ),
    )
  }
  for p in after {
    let (r, text) = p
    // 逆向きの移動で、この式は動く前の番地へ戻る。戻った後の綴りを、逆向きの書き換えで求める
    let moving = back.from_sheet.to_lower() == r.sheet.to_lower() &&
      back.from.contains(r.at)
    let f = if moving { rewrite.moving } else { rewrite.stay }
    guard f(text, r.sheet, 0, 0) is Some(undone) else { continue }
    if undone == r.before {
      continue
    }
    restore.push(
      (
        r.before_sheet,
        {
          at: r.before_at,
          entry: Formula(@formula.display_formula(r.before)),
          expect: Some(Formula(@formula.display_formula(undone))),
          style: None,
        },
      ),
    )
  }
  { mv: back, restore, expect: None, client: "", base: None, }
}

///|
/// 本文の restore（POST /api/set の cells の形にシートを足したもの）を、シートごとに apply_set で書く。
/// 返すのは（書いたセル, 書かなかったセル）で、どちらも項目に sheet を足す。範囲の移動と並べ替えの元に戻すが使う。
/// apply_set は版を上げるので、呼ぶ側が後で 1 つの版に戻す。
fn apply_restore(
  state : State,
  edits : Edits,
  restore : Array[(String, @view.CellWrite)],
  client : String,
) -> (Array[Json], Array[Json]) {
  let written : Array[Json] = []
  let skipped : Array[Json] = []
  let sheets : Array[String] = []
  for p in restore {
    if !sheets.contains(p.0) {
      sheets.push(p.0)
    }
  }
  for name in sheets {
    let cells = restore.filter(p => p.0 == name).map(p => p.1)
    let set_req = match
      parse_set_request(
        @view.SetBody::{ sheet: name, cells, client, base: None, }.to_json(),
      ) {
      Ok(r) => r
      Err(m) => {
        skipped.push({
          "sheet": Json::string(name),
          "why": "invalid",
          "message": Json::string(m),
        })
        continue
      }
    }
    match apply_set(state, edits, set_req) {
      Ok((data, _)) => {
        let pick = (key : String, out : Array[Json]) => {
          if data is Object(o) && o.get(key) is Some(Array(list)) {
            for w in list {
              match w {
                Object(wo) => {
                  let x = wo.copy()
                  x["sheet"] = Json::string(name)
                  out.push(Json::object(x))
                }
                _ => ()
              }
            }
          }
        }
        pick("written", written)
        pick("skipped", skipped)
      }
      Err(r) =>
        skipped.push({
          "sheet": Json::string(name),
          "why": "invalid",
          "message": Json::string(r.message),
        })
    }
  }
  (written, skipped)
}
