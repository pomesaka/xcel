///|
/// POST /api/sheets/add、/api/sheets/rename、/api/sheets/delete、/api/sheets/move。本文の形は @view.parse_sheet_body。
/// 変えたら Outcome::Changed を返し、event: sheets で流す。
/// 返事の形は @view.SheetReply（comments_removed は消したシートにあった解決済みのコメントの id）。
/// 編集は Calc::apply で当て、計算した値と循環の印は名前の変更に合わせて残す。計算し直すのは、削除で #REF! になった式と、
/// 消したシートを読んでいた式（3D 参照と名前の定義を通すものも）と、その下流だけ。並べ替えでは、並びの変わる 3D 参照の式と、
/// SHEET と SHEETS の式と、その下流だけ。名前の変更と追加は計算しない。並べ替えは版を上げるが、セルの番地を変えないので
/// 番地の並びの版（Edits の layout）を変えない。
/// INDIRECT のように文字でシートを指す式を計算し直さないことは、src/calc/edits.mbt の Recalc の FIXME にある。
/// 保存で書き戻せない編集（書き換えない部品が指す、消すシートに図などがある）と、未解決のコメントのあるシートの
/// 削除は、モデルに当てる前に断る（当てると戻せないため）。名前を変えたシートのコメントは新しい名前に付け替える。
fn handle_sheet(
  state : State,
  edits : Edits,
  comments : @comment.Comments,
  op : @view.SheetOp,
  body : String,
) -> Result[Outcome, Refused] {
  let parse = j => @view.parse_sheet_body(j, op)
  let (req, fresh) = match
    admit_body(edits, body, parse, r => {
      match r {
        Add(base~, ..)
        | Rename(base~, ..)
        | Delete(base~, ..)
        | Move(base~, ..) => base
      }
    }) {
    Ok(p) => p
    Err(r) => return Err(r)
  }
  apply_sheet(state, edits, comments, req, fresh)
}

///|
fn apply_sheet(
  state : State,
  edits : Edits,
  comments : @comment.Comments,
  req : @view.SheetBody,
  fresh : @version.Fresh,
) -> Result[Outcome, Refused] {
  let book = state.book
  // 名前の変更と削除のシートは、ブックの綴りに直す
  let canonical = (name : String) => {
    match book.sheet(name) {
      Some(s) => Ok(s.name())
      None => Err(refused(404, no_sheet_message(name)))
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
    // 元の位置は今の並びで決める（base を確かめた後なので、本文を書いた側が見た並びと同じ）
    Move(sheet~, to~, ..) =>
      match canonical(sheet) {
        Ok(name) => {
          let from = book.sheets().search_by(s => s.name() == name).unwrap()
          Move(name~, from~, to~)
        }
        Err(r) => return Err(r)
      }
  }
  if edit is Rename(from~, to~) && from == to {
    return Ok(Unchanged(unchanged_reply(edits, book, edit)))
  }
  if edit is Move(from~, to~, ..) && from == to {
    return Ok(Unchanged(unchanged_reply(edits, book, edit)))
  }
  if edit is Delete(name~) && comments.open_on_sheet(name) {
    return Err(
      refused(
        409,
        "未解決のコメントのあるシート \{name} は消せない。コメントを解決にしてから消す",
      ),
    )
  }
  let writable = match check_writable(state, Sheet(edit)) {
    Ok(w) => w
    Err(r) => return Err(r)
  }
  let (changed, undoable) = match apply_edit(state, Do(writable)) {
    // 並べ替えは、綴りを書き換えなければ逆の並べ替えで元に戻る（書き換えた 3D 参照の端は、並べ戻しても戻らない）
    Ok((report, done)) =>
      (report.changed.length(), edit is Move(..) && !done.report.rewrote)
    Err(r) => return Err(r)
  }
  for log in edits.both_logs() {
    rename_pending(log.cells, edit)
    rename_removed(log.removed, edit)
  }
  let removed = comments.edit_sheet(edit)
  let bumped = edits.version.bump(fresh)
  let version = bumped.version
  // 並べ替えはセルの番地を変えないので、番地の並びの版を変えない（画面の行と列の元に戻すの歩も送れるまま）
  if !(edit is Move(..)) {
    edits.shifted(version, Shifting::of(Sheet(edit), restoring=false))
  }
  let reply : @view.SheetReply = {
    version,
    edit,
    sheets: book.sheets().map(s => s.name()),
    changed,
    comments_removed: removed,
    // 並べ替えは番地をずらさないので、番地の並びを載せない（@view.Change::shifts_addresses）
    layout: if edit is Move(..) {
      None
    } else {
      Some(edits.layout)
    },
    undoable,
  }
  Ok(Changed(bumped, Sheets(reply)))
}

///|
/// 同じ綴りへの名前の変更と、同じ位置への並べ替えの返事。版を上げず、流さない。
fn unchanged_reply(
  edits : Edits,
  book : @core.Workbook,
  edit : @core.SheetEdit,
) -> Json {
  @view.SheetReply::{
    version: edits.version.now,
    edit,
    sheets: book.sheets().map(s => s.name()),
    changed: 0,
    comments_removed: [],
    layout: None,
    undoable: false,
  }.to_json()
}

///|
/// 記録のセルを、シートの編集に合わせて付け替える。名前を変えたシートの記録は新しい名前に、消したシートの記録は消す。
fn rename_pending(
  pending : Map[@calc.CellKey, Tracked],
  edit : @core.SheetEdit,
) -> Unit {
  let (from, to) = match edit {
    // 並べ替えは名前を変えないので、記録のセルは同じまま
    Add(..) | Move(..) => return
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
    Add(..) | Move(..) => return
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
      Some(
        refused(
          400,
          "シートの名前が決まりに合わない（1〜31 文字、\\ / ? * [ ] : を含まない、' で始まらず終わらない、History でない）: \{n}",
        ),
      )
    DuplicateSheetName(n) =>
      Some(refused(409, "同じ名前のシートがある: \{n}"))
    LastVisibleSheet(n) =>
      Some(refused(409, "\{n} を消すと見えるシートが無くなる"))
    SheetPositionOutOfRange(at) =>
      Some(
        refused(
          400,
          "移す先の位置 \{at} がシートの並びの外（0 からシートの数 - 1 まで）",
        ),
      )
    // サーバーは今の並びで元の位置を決めるので出ない（出たらサーバーの誤りで 500）
    StaleSheetPosition(_, _) => None
    UnreadableFormula(at, f) =>
      Some(
        refused(
          409,
          "式を読めないので、シートの名前を書き換えられない: \{at} の =\{f}",
        ),
      )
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
