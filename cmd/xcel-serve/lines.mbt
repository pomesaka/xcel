///|
/// 書き手が付けた読んだ版（base）を確かめ、断るなら理由。今の版より新しい base は 400、
/// 読んだ後に行か列の挿入か削除があった base は 409（stale_base）。base が無ければ確かめない。
fn check_base(edits : Edits, base : Int32?) -> Refused? {
  if base is Some(b) && b > edits.version {
    return Some({
      status: 400,
      message: "base（\{b}）が今の版（\{edits.version}）より新しい。読み直してから書く",
    })
  }
  stale_base(edits, base)
}

///|
/// 読んだ版（base）の後に行か列の挿入か削除があったら、断る理由。base が無ければ確かめない。
/// 409 にするのは、書き手が読み直せば通るため（版が新しすぎる 400 とは違う）。
/// WHY ブック全体の版で比べる: ほかのシートの式も、行を動かしたシートを指せば綴りが変わる。
/// WHY NOT シートごと: 式を書く書き込みは、書くシートと別のシートの番地を読んだ上で書くので、シートで分けても守れない
fn stale_base(edits : Edits, base : Int32?) -> Refused? {
  match base {
    Some(b) if b < edits.rows_version =>
      Some({
        status: 409,
        message: "base（\{b}）の後に行か列の挿入か削除、範囲の移動、シートの編集があり（版 \{edits.rows_version}）、番地がずれている。読み直してから書く",
      })
    _ => None
  }
}

///|
/// 人の変更の記録の番地を、シートの行か列の編集に合わせてずらす。消えたセルの記録は捨てる。
fn shift_pending(
  pending : Map[@calc.CellKey, @view.Entry],
  sheet : String,
  edit : @core.LineEdit,
) -> Unit {
  let moved : Array[(@calc.CellKey, @view.Entry)] = []
  for key, before in pending {
    if key.sheet != sheet {
      moved.push((key, before))
      continue
    }
    match edit.cell(key.at) {
      Some(at) => moved.push(({ ..key, at, }, before))
      None => ()
    }
  }
  pending.clear()
  for m in moved {
    pending[m.0] = m.1
  }
}

///|
/// POST /api/rows/insert、/api/rows/delete、/api/cols/insert、/api/cols/delete。
/// make は口で決まる編集の作り方（行か列と数から LineEdit）。
/// 返すのは（状態の番号, 返事, 流すか）。返事は event: rows の data と同じで、
/// `{"version", "sheet", "edit": line_edit_json, "changed": 値の変わったセルの数, "comments_removed": [id],
/// "circular": State::circular_json}`。
/// 断るとき（4xx）は何も変えない。
fn handle_rows(
  state : State,
  edits : Edits,
  hub : @comment.Comments,
  make : (Int32, Int32) -> @core.LineEdit,
  body : String,
) -> (Int32, Json, Bool) {
  let j = @json.parse(body) catch {
    _ => return (400, error_json("本文が JSON でない"), false)
  }
  let req = match @view.parse_rows_body(j, make) {
    Ok(r) => r
    Err(m) => return (400, error_json(m), false)
  }
  match apply_rows(state, edits, hub, req) {
    Ok(data) => (200, data, true)
    Err(r) => (r.status, error_json(r.message), false)
  }
}

///|
/// 行か列の編集を当てる。保存で書き戻せない編集は、モデルに当てる前に断る（当てると戻せないため）。
fn apply_rows(
  state : State,
  edits : Edits,
  comments : @comment.Comments,
  req : @view.RowsBody,
) -> Result[Json, Refused] {
  if check_base(edits, req.base) is Some(r) {
    return Err(r)
  }
  guard state.book.sheet(req.sheet) is Some(sheet) else {
    return Err({ status: 404, message: "シートが無い: " + req.sheet, })
  }
  let name = sheet.name()
  if state.opened is File(book~, ..) {
    book.check_line_edit(name, req.edit) catch {
      e =>
        return Err({
          status: 409,
          message: "保存で書き戻せない行か列の編集なので断る: \{e}",
        })
    }
  }
  let report = match state.calc.edit_lines(name, req.edit) {
    Ok(r) => r
    Err(Model(SplitsArray(_, range))) =>
      return Err({
        status: 409,
        message: "配列数式の範囲 \{range.to_a1()} の一部だけを動かす編集は断る",
      })
    Err(Model(UnreadableFormula(sheet, formula))) =>
      return Err({
        status: 409,
        message: "式を読めないので、参照をずらせない: \{sheet} の =\{formula}",
      })
    Err(Model(OutOfBounds(m))) =>
      return Err({
        status: 409,
        message: "値のあるセルがシートの端の外に出る: \{m}",
      })
    // シートは上で確かめ、編集の範囲は parse_rows_body が確かめた
    Err(NoSheet(s) | Model(NoSheet(s))) =>
      return Err({ status: 404, message: "シートが無い: " + s, })
    // 行と列の編集はこれらの誤りを出さない。出たらサーバーの誤り
    Err(
      PartOfArray(_)
      | KeptFilter(_)
      | Model(
        OverlappingMerge(_, _)
        | OverlappingColumns(_, _)
        | InvalidSheetName(_)
        | DuplicateSheetName(_)
        | DuplicateDefinedName(_)
        | EmptyRanges
        | LastVisibleSheet(_)
        | SplitsMerge(_, _)
        | OverlappingValidation(_, _)
        | NoRule(_),
      ),
    ) as e =>
      return Err({
        status: 500,
        message: "行か列の編集が想定しない誤りで断られた: \{@debug.to_string(e)}",
      })
  }
  if !report.stale.is_empty() {
    state.stale = true
  }
  // 条件付き書式の範囲と式が変わる。ほかのシートの式もこのシートを指しうるので、全部作り直す
  state.cf.clear()
  shift_pending(edits.pending, name, req.edit)
  let removed = comments.edit_lines(name, req.edit)
  edits.version += 1
  edits.rows_version = edits.version
  Ok({
    "version": Json::number(edits.version.to_double()),
    "sheet": Json::string(name),
    "edit": @view.line_edit_json(req.edit),
    "changed": Json::number(report.changed.length().to_double()),
    "comments_removed": Json::array(removed.map(id => Json::string(id))),
    "circular": state.circular_json(),
  })
}
