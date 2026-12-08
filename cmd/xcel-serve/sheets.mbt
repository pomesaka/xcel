///|
/// POST /api/sheets/add、/api/sheets/rename、/api/sheets/delete。本文の形は @view.parse_sheet_body。
/// 変えたら Outcome::Changed を返し、event: sheets で流す。
/// 返事は `{"version", "op": "add"|"rename"|"delete", "sheet": 足したか名前を変えた後か消したシートの名前, "from"?: 変える前の名前,
/// "sheets": [今のシートの名前], "changed": 値の変わったセルの数, "comments_removed": [消したシートにあった解決済みのコメントの id]}`。
/// 編集は Calc::apply で当て、計算した値と循環の印は名前の変更に合わせて残す。計算し直すのは、削除で #REF! になった式と、
/// 消したシートを読んでいた式（3D 参照と名前の定義を通すものも）と、その下流だけ。名前の変更と追加は計算しない。
/// INDIRECT のように文字でシートを指す式を計算し直さないことは、src/calc/edits.mbt の Recalc の FIXME にある。
/// 保存で書き戻せない編集（書き換えない部品が指す、消すシートに図などがある）と、未解決のコメントのあるシートの
/// 削除は、モデルに当てる前に断る（当てると戻せないため）。名前を変えたシートのコメントは新しい名前に付け替える。
fn handle_sheet(
  state : State,
  edits : Edits,
  comments : @comment.Comments,
  op : @view.SheetOp,
  body : String,
) -> Outcome {
  let j = @json.parse(body) catch {
    _ => return Unchanged(400, error_json("本文が JSON でない"))
  }
  let req = match @view.parse_sheet_body(j, op) {
    Ok(r) => r
    Err(m) => return Unchanged(400, error_json(m))
  }
  match apply_sheet(state, edits, comments, req) {
    Ok(o) => o
    Err(r) => Unchanged(r.status, error_json(r.message))
  }
}

///|
fn apply_sheet(
  state : State,
  edits : Edits,
  comments : @comment.Comments,
  req : @view.SheetBody,
) -> Result[Outcome, Refused] {
  let base = match req {
    Add(base~, ..) | Rename(base~, ..) | Delete(base~, ..) => base
  }
  if check_base(edits, base) is Some(r) {
    return Err(r)
  }
  let book = state.book
  // 名前の変更と削除のシートは、ブックの綴りに直す
  let canonical = (name : String) => {
    match book.sheet(name) {
      Some(s) => Ok(s.name())
      None => Err({ status: 404, message: "シートが無い: " + name, })
    }
  }
  let edit : @core.SheetEdit = match req {
    Add(name~, ..) => Add(name~)
    Rename(sheet~, name~, ..) =>
      match canonical(sheet) {
        Ok(from) => Rename(from~, to=name)
        Err(r) => return Err(r)
      }
    Delete(sheet~, ..) =>
      match canonical(sheet) {
        Ok(name) => Delete(name~)
        Err(r) => return Err(r)
      }
  }
  if edit is Rename(from~, to~) && from == to {
    return Ok(Unchanged(200, unchanged_reply(edits, book, from)))
  }
  if edit is Delete(name~) && comments.open_on_sheet(name) {
    return Err({
      status: 409,
      message: "未解決のコメントのあるシート \{name} は消せない。コメントを解決にしてから消す",
    })
  }
  let writable = match check_writable(state, Sheet(edit)) {
    Ok(w) => w
    Err(r) => return Err(r)
  }
  let changed = match apply_edit(state, Do(writable)) {
    Ok((report, _)) => report.changed.length()
    Err(r) => return Err(r)
  }
  for log in edits.both_logs() {
    rename_pending(log.cells, edit)
    rename_removed(log.removed, edit)
  }
  let removed = comments.edit_sheet(edit)
  let bumped = edits.version.bump()
  let version = bumped.version
  edits.shifted(version, Shifting::of(Sheet(edit), restoring=false))
  // op、sheet、from は画面が @view.sheet_edit_of_reply で読み戻すので、同じ所で組む
  let reply = @view.sheet_edit_fields(edit)
  reply["version"] = Json::number(version.to_double())
  reply["sheets"] = Json::array(book.sheets().map(s => Json::string(s.name())))
  reply["changed"] = Json::number(changed.to_double())
  reply["comments_removed"] = Json::array(removed.map(id => Json::string(id)))
  reply["same_rows"] = edits.same_rows_json()
  Ok(Changed(bumped, Json::object(reply)))
}

///|
/// 同じ綴りへの名前の変更の返事。版を上げず、流さない。
fn unchanged_reply(edits : Edits, book : @core.Workbook, name : String) -> Json {
  {
    "version": Json::number(edits.version.now.to_double()),
    "op": Json::string(@view.sheet_op_name(RenameSheet)),
    "sheet": Json::string(name),
    "from": Json::string(name),
    "sheets": Json::array(book.sheets().map(s => Json::string(s.name()))),
    "changed": Json::number(0),
    "comments_removed": Json::array([]),
  }
}

///|
/// 記録のセルを、シートの編集に合わせて付け替える。名前を変えたシートの記録は新しい名前に、消したシートの記録は消す。
fn rename_pending(
  pending : Map[@calc.CellKey, Tracked],
  edit : @core.SheetEdit,
) -> Unit {
  let (from, to) = match edit {
    Add(..) => return
    Rename(from~, to~) => (from, Some(to))
    Delete(name~) => (name, None)
  }
  let lower = from.to_lower()
  let kept : Array[(@calc.CellKey, Tracked)] = []
  for key, before in pending {
    if key.sheet.to_lower() != lower {
      kept.push((key, before))
    } else if to is Some(t) {
      kept.push(({ ..key, sheet: t, }, before))
    }
  }
  pending.clear()
  for k in kept {
    pending[k.0] = k.1
  }
}

///|
/// 消した行と列の記録（ChangeLog::removed）を、シートの編集に合わせて付け替える。rename_pending と同じ決まり。
/// cells の before の式は、rename_pending の before と同じく書き換えない（人かエージェントが見た、そのときの綴り）。
fn rename_removed(removed : Array[Removal], edit : @core.SheetEdit) -> Unit {
  let (from, to) = match edit {
    Add(..) => return
    Rename(from~, to~) => (from, Some(to))
    Delete(name~) => (name, None)
  }
  let lower = from.to_lower()
  let kept = []
  for r in removed {
    if r.sheet.to_lower() != lower {
      kept.push(r)
    } else if to is Some(t) {
      kept.push({ ..r, sheet: t, })
    }
  }
  removed.clear()
  removed.append(kept)
}

///|
/// シートの編集に決まる、calc の誤りの理由。ほかの誤りはシートの編集では出ない（EditStep::refused が 500 にする）。
fn sheet_edit_refusal(m : @core.ModelError) -> Refused? {
  match m {
    InvalidSheetName(n) =>
      Some({
        status: 400,
        message: "シートの名前が決まりに合わない（1〜31 文字、\\ / ? * [ ] : を含まない、' で始まらず終わらない、History でない）: \{n}",
      })
    DuplicateSheetName(n) =>
      Some({ status: 409, message: "同じ名前のシートがある: \{n}", })
    LastVisibleSheet(n) =>
      Some({
        status: 409,
        message: "\{n} を消すと見えるシートが無くなる",
      })
    UnreadableFormula(at, f) =>
      Some({
        status: 409,
        message: "式を読めないので、シートの名前を書き換えられない: \{at} の =\{f}",
      })
    // シートは EditStep::refused が 404 にする。ほかはシートの編集では出ない（出たらサーバーの誤りで 500）
    OutOfBounds(_)
    | OverlappingMerge(_, _)
    | OverlappingColumns(_, _)
    | DuplicateDefinedName(_)
    | EmptyRanges
    | NoSheet(_)
    | SplitsArray(_, _)
    | SplitsMerge(_, _)
    | SplitsSpill(_, _)
    | SplitsFilter(_, _)
    | OverlappingValidation(_, _)
    | NoRule(_)
    | InvalidTable(_, _) => None
  }
}
