///|
/// POST /api/sheets/add、/api/sheets/rename、/api/sheets/delete。本文の形は @view.parse_sheet_body。
/// 返すのは（状態の番号, 返事, event: sheets で流すか）。
/// 返事は `{"version", "op": "add"|"rename"|"delete", "sheet": 足したか名前を変えた後か消したシートの名前, "from"?: 変える前の名前,
/// "sheets": [今のシートの名前], "changed": 値の変わったセルの数, "comments_removed": [消したシートにあった解決済みのコメントの id]}`。
/// 値は保存された値（今の値）を使い、ブックを計算し直さない。Calc はシートの名前で式を引くので作り直すが、計算はしない。
/// 計算し直すのは、削除で #REF! になった式とその下流だけ。名前の変更は参照の先が変わらないので計算しない。
/// INDIRECT のように文字でシートを指す式を計算し直さないことは、src/calc/edits.mbt の Recalc の FIXME にある。
/// 保存で書き戻せない編集（書き換えない部品が指す、消すシートに図などがある）と、未解決のコメントのあるシートの
/// 削除は、モデルに当てる前に断る（当てると戻せないため）。名前を変えたシートのコメントは新しい名前に付け替える。
fn handle_sheet(
  state : State,
  edits : Edits,
  comments : @comment.Comments,
  op : @view.SheetOp,
  body : String,
) -> (Int32, Json, Bool) {
  let j = @json.parse(body) catch {
    _ => return (400, error_json("本文が JSON でない"), false)
  }
  let req = match @view.parse_sheet_body(j, op) {
    Ok(r) => r
    Err(m) => return (400, error_json(m), false)
  }
  match apply_sheet(state, edits, comments, req) {
    Ok((data, changed)) => (200, data, changed)
    Err(r) => (r.status, error_json(r.message), false)
  }
}

///|
fn apply_sheet(
  state : State,
  edits : Edits,
  comments : @comment.Comments,
  req : @view.SheetBody,
) -> Result[(Json, Bool), Refused] {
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
    return Ok((unchanged_reply(edits, book, from), false))
  }
  if edit is Delete(name~) && comments.open_on_sheet(name) {
    return Err({
      status: 409,
      message: "未解決のコメントのあるシート \{name} は消せない。コメントを解決にしてから消す",
    })
  }
  if state.opened is File(book~, ..) {
    book.check_sheet_edit(edit) catch {
      e =>
        return Err({
          status: 409,
          message: "保存で書き戻せないシートの編集なので断る: \{e}",
        })
    }
  }
  let names_before = book.defined_names()
  // 計算した値の印。作り直す Calc に、編集の後の名前で引き継ぐ（消したシートの印は keep_computed が捨てる）
  let computed_before = state.calc.computed_cells()
  // 消すシートを読む式（3D 参照の並びの間に消すシートを持つ式は、綴りが変わらないので report に入らない）。
  // 作り直した Calc は消した後の依存しか持たないので、消す前の Calc から取る
  let sheet_readers = match edit {
    Delete(name~) => state.calc.sheet_readers(name)
    Add(..) | Rename(..) => []
  }
  let report = match
    book.apply_sheet_edit(
      edit,
      @formula.sheet_edit_rewrite(edit, sheets=book.sheets().map(s => s.name())),
    ) {
    Ok(r) => r
    Err(InvalidSheetName(n)) =>
      return Err({
        status: 400,
        message: "シートの名前が決まりに合わない（1〜31 文字、\\ / ? * [ ] : を含まない、' で始まらず終わらない、History でない）: \{n}",
      })
    Err(DuplicateSheetName(n)) =>
      return Err({
        status: 409,
        message: "同じ名前のシートがある: \{n}",
      })
    Err(LastVisibleSheet(n)) =>
      return Err({
        status: 409,
        message: "\{n} を消すと見えるシートが無くなる",
      })
    Err(UnreadableFormula(at, f)) =>
      return Err({
        status: 409,
        message: "式を読めないので、シートの名前を書き換えられない: \{at} の =\{f}",
      })
    Err(NoSheet(s)) =>
      return Err({ status: 404, message: "シートが無い: " + s, })
    // シートの編集はこれらの誤りを出さない。出たらサーバーの誤り
    Err(e) =>
      return Err({
        status: 500,
        message: "シートの編集が想定しない誤りで断られた: \{@debug.to_string(e)}",
      })
  }
  state.calc = @calc.Calc::new(
    book,
    today=state.now.floor().to_int(),
    now=state.now,
  )
  state.calc.keep_computed(
    computed_before.map(k => {
      match edit {
        Rename(from~, to~) if k.sheet == from => { sheet: to, at: k.at, }
        _ => k
      }
    }),
  )
  // 削除で #REF! になった式（名前の定義を通して読む式を含む）と、消したシートを読んでいた式と、その下流だけを計算し直す
  let mut changed = 0
  if edit is Delete(..) {
    let readers = report.rewritten.copy()
    for k in sheet_readers {
      if !readers.contains((k.sheet, k.at)) {
        readers.push((k.sheet, k.at))
      }
    }
    for k in state.calc.name_readers(names_before) {
      if !readers.contains((k.sheet, k.at)) {
        readers.push((k.sheet, k.at))
      }
    }
    for p in readers {
      guard book.sheet(p.0).bind(s => s.get(p.1)) is Some(cell) else {
        continue
      }
      match state.calc.set_cell(p.0, p.1, cell) {
        Ok(r) => {
          changed += r.changed.length()
          if !r.stale.is_empty() {
            state.stale = true
          }
        }
        Err(e) =>
          return Err({
            status: 500,
            message: "#REF! にした式を計算できなかった: \{@debug.to_string(e)}",
          })
      }
    }
  }
  for log in edits.both_logs() {
    rename_pending(log.cells, edit)
    rename_removed(log.removed, edit)
  }
  let removed = comments.edit_sheet(edit)
  let version = edits.bump()
  edits.shifted(version, Shifting::of(Sheet(edit), restoring=false))
  // op、sheet、from は画面が @view.sheet_edit_of_reply で読み戻すので、同じ所で組む
  let reply = @view.sheet_edit_fields(edit)
  reply["version"] = Json::number(version.to_double())
  reply["sheets"] = Json::array(book.sheets().map(s => Json::string(s.name())))
  reply["changed"] = Json::number(changed.to_double())
  reply["comments_removed"] = Json::array(removed.map(id => Json::string(id)))
  reply["same_rows"] = edits.same_rows_json()
  Ok((Json::object(reply), true))
}

///|
/// 同じ綴りへの名前の変更の返事。版を上げず、流さない。
fn unchanged_reply(edits : Edits, book : @core.Workbook, name : String) -> Json {
  {
    "version": Json::number(edits.version.to_double()),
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
