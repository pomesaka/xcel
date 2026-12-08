///|
/// 書き手が付けた読んだ版（base）を確かめ、断るなら理由。今の版より新しい base は 400、
/// 読んだ後に番地のずれる編集があり、番地が読んだときと違う並びの base は 409（stale_base）。base が無ければ確かめない。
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
/// 読んだ版（base）の後に行か列の挿入か削除などがあり、番地が読んだときと違う並びなら、断る理由。base が無ければ確かめない。
/// 番地のずれる編集の後でも、それを元に戻して読んだときの並びに戻っていれば通す（Edits::same_layout）。
/// 409 にするのは、書き手が読み直せば通るため（版が新しすぎる 400 とは違う）。
/// WHY ブック全体の版で比べる: ほかのシートの式も、行を動かしたシートを指せば綴りが変わる。
/// WHY NOT シートごと: 式を書く書き込みは、書くシートと別のシートの番地を読んだ上で書くので、シートで分けても守れない
fn stale_base(edits : Edits, base : Int32?) -> Refused? {
  match base {
    Some(b) if !edits.same_layout(b) =>
      Some({
        status: 409,
        message: "base（\{b}）の後に行か列の挿入か削除、範囲の移動、シートの編集があり（版 \{edits.rows_version}）、番地がずれている。読み直してから書く",
      })
    _ => None
  }
}

///|
/// 記録の番地を、シートの行か列の編集に合わせてずらす。消えたセルの記録は捨てる。
fn ChangeLog::shift(
  self : ChangeLog,
  sheet : String,
  edit : @core.LineEdit,
) -> Unit {
  let moved : Array[(@calc.CellKey, Tracked)] = []
  for key, before in self.cells {
    if key.sheet != sheet {
      moved.push((key, before))
      continue
    }
    match edit.cell(key.at) {
      Some(at) => moved.push(({ ..key, at, }, before))
      None => ()
    }
  }
  self.cells.clear()
  for m in moved {
    self.cells[m.0] = m.1
  }
}

///|
/// POST /api/rows/insert、/api/rows/delete、/api/cols/insert、/api/cols/delete。
/// make は口で決まる編集の作り方（行か列と数から LineEdit）。
/// 返すのは（状態の番号, 返事, 流すか）。返事は event: rows の data と同じで、
/// `{"version", "sheet", "edit": line_edit_json, "changed": 値の変わったセルの数, "comments_removed": [id],
/// "circular": State::circular_json, "undo": 元に戻す本文か null, "undo_blocked"?, "restored"?}`。
/// undo_blocked は、戻せない削除（undo が null）の理由（delete_undo_blocker の文）。
/// undo は、削除なら挿入の口へ、挿入なら削除の口へ送る本文（@view.RowsBody::to_json。base は編集の後の版）。
/// 削除の undo は deleted に削除の版を持ち、サーバーが持つ控え（Deletion）で消えたものを書き戻す。
/// 元に戻した挿入の返事は restored（`{"comments": [書き戻したコメントの id], "skipped": [書き戻さなかった部分]}`）も持つ。
/// 断るとき（4xx）は何も変えない。
fn handle_rows(
  state : State,
  edits : Edits,
  hub : @comment.Comments,
  make : (Int32, Int32) -> @core.LineEdit,
  body : String,
  writer~ : Writer,
) -> (Int32, Json, Bool) {
  let j = @json.parse(body) catch {
    _ => return (400, error_json("本文が JSON でない"), false)
  }
  let req = match @view.parse_rows_body(j, make) {
    Ok(r) => r
    Err(m) => return (400, error_json(m), false)
  }
  match apply_rows(state, edits, hub, req, writer~) {
    Ok(data) => (200, data, true)
    Err(r) => (r.status, error_json(r.message), false)
  }
}

///|
/// POST /api/cells/insert と /api/cells/delete（@view.CellsBody）。セルの挿入と削除は、行か列の編集を範囲の帯に
/// 限ったもの（@core.LineEdit::cells）なので、行と列の口と同じ道（apply_rows）で当て、返事も同じ形にする。
/// 返事の edit と undo は across を持ち、undo は /api/rows/* か /api/cols/* へ送る。
fn handle_cells(
  state : State,
  edits : Edits,
  hub : @comment.Comments,
  op : @view.LineOp,
  body : String,
  writer~ : Writer,
) -> (Int32, Json, Bool) {
  let j = @json.parse(body) catch {
    _ => return (400, error_json("本文が JSON でない"), false)
  }
  let req = match @view.parse_cells_body(j, op) {
    Ok(r) => r
    Err(m) => return (400, error_json(m), false)
  }
  let rows : @view.RowsBody = {
    sheet: req.sheet,
    edit: req.edit(),
    base: req.base,
    deleted: None,
  }
  match apply_rows(state, edits, hub, rows, writer~) {
    Ok(data) => (200, data, true)
    Err(r) => (r.status, error_json(r.message), false)
  }
}

///|
/// 元に戻せる行か列の削除の控え。version は削除の後の版で、undo の本文の deleted と base に入れる。
priv struct Deletion {
  version : Int32
  lines : @core.DeletedLines
  comments : @comment.DeletedComments
  /// この削除が、ブックの行の編集（Workbook::line_edits）の何番目か。State.saved_line_edits がこれより大きければ、
  /// 削除はディスクの xlsx に入った
  line_index : Int32
  /// 消えた帯の両方の変更の記録（削除の前の番地）。元に戻すと、記録に書き戻す
  records : RecordSnapshot
}

///|
/// サーバーが持つ、削除と範囲の移動のそれぞれの控えの数。画面の元に戻すの深さより多くしておく。
/// WHY 限る: 列の削除の控えは、消えた列の全部の行のセルを持つ
const KEPT_FOR_UNDO : Int32 = 100

///|
/// 削除を元に戻せない理由。None なら戻せる。削除を当てる前に呼ぶ（位置を今の番地で比べる）。
/// 戻せないのは、core のモデルの外にあり、保存で部品に編集を当て直して書くもの（表、メモ、図など。一覧は
/// @xlsx.Book::line_delete_loses）が、消す行か列に掛かるとき。
/// FIXME: メモと図をモデルに入れて全部戻すように広げるときは、ここを直す
fn delete_undo_blocker(
  state : State,
  sheet : String,
  edit : @core.LineEdit,
) -> String? {
  match state.opened {
    File(book~, ..) => book.line_delete_loses(sheet, edit)
    _ => None
  }
}

///|
/// 行か列の編集を当てる。保存で書き戻せない編集は、モデルに当てる前に断る（当てると戻せないため）。
/// deleted のある挿入は、その削除を元に戻す。
/// 編集は書き手 writer の記録に入れる（record_lines）。
fn apply_rows(
  state : State,
  edits : Edits,
  comments : @comment.Comments,
  req : @view.RowsBody,
  writer~ : Writer,
) -> Result[Json, Refused] {
  if check_base(edits, req.base) is Some(r) {
    return Err(r)
  }
  guard state.book.sheet(req.sheet) is Some(sheet) else {
    return Err({ status: 404, message: "シートが無い: " + req.sheet, })
  }
  let name = sheet.name()
  let undoing = match req.deleted {
    None => None
    Some(v) => {
      guard edits.deletions.search_by(d => d.version == v) is Some(k) else {
        return Err({
          status: 409,
          message: "版 \{v} の削除の控えが無い（サーバーを起動し直したか、古い）ので元に戻せない",
        })
      }
      let d = edits.deletions[k]
      // base を省いた本文でも、削除の後の並びでなければ断る（移動の moved と同じ）
      if !edits.same_layout(d.version) {
        return Err({
          status: 409,
          message: "版 \{v} の削除の後に行か列の編集、範囲の移動、並べ替え、シートの編集があり、番地がずれたので元に戻せない",
        })
      }
      if d.lines.sheet().to_lower() != name.to_lower() ||
        d.lines.restoring_edit() != req.edit {
        return Err({
          status: 400,
          message: "deleted の削除と、本文のシートか位置か数が合わない",
        })
      }
      Some((k, d))
    }
  }
  if state.opened is File(book~, ..) {
    book.check_line_edit(name, req.edit) catch {
      e =>
        return Err({
          status: 409,
          message: "保存で書き戻せない行か列の編集なので断る: \{e}",
        })
    }
  }
  let blocker = delete_undo_blocker(state, name, req.edit)
  let (mine, theirs) = edits.logs(writer)
  // 挿入した行をそのまま消す削除（挿入の元に戻す）は、並びを挿入の前に戻す。消える帯に書き手が書いていない中身
  // （挿入の後に相手が書いたもの）が無ければ、書き手が消したものは無いので removed に入れない
  let reverting = edits.reverts(
    Shifting::of(Lines(name, req.edit), restoring=undoing is Some(_)),
  )
  let removing = if undoing is None {
    match removed_cells(state, mine.cells, sheet, req.edit) {
      Some(cells) if reverting && cells.is_empty() => None
      r => r
    }
  } else {
    None
  }
  let done = match undoing {
    Some((_, d)) => state.calc.undo_delete(d.lines).map(r => (r.0, None, r.1))
    None => state.calc.edit_lines(name, req.edit).map(r => (r.0, r.1, []))
  }
  let (report, deleted, skipped) = match done {
    Ok(r) => r
    Err(e) => return Err(line_edit_refused(e))
  }
  if !report.stale.is_empty() {
    state.stale = true
  }
  // 記録を変える前に、消える帯と、削除で綴りの変わった式のセル（削除の前の番地）の記録を控える。削除を元に戻すときに
  // 書き戻す（ChangeLog::shift が帯の記録を捨て、record_lines が式に削除の版を付けるため）
  let dropped = edits.snapshot(
    [(name, lines_range(req.edit))],
    keys=match deleted {
      Some(lines) =>
        lines
        .formulas()
        .filter_map(f => {
          let at = if f.sheet.to_lower() == name.to_lower() {
            req.edit.cell_before(f.at)
          } else {
            Some(f.at)
          }
          at.map(at => @calc.CellKey::{ sheet: f.sheet, at, })
        })
      None => []
    },
  )
  for log in edits.both_logs() {
    log.shift(name, req.edit)
  }
  let version = edits.bump()
  // 挿入を元に戻す削除で番地が戻っただけの式は、cut_by_delete が入れない
  if undoing is None {
    record_lines(state, mine, sheet, req.edit, deleted, version~)
    // 書き手の編集で変わった相手のセル（#REF! になった式）は、最後に書き換えたのが書き手なので相手の記録から外す
    for key, _ in mine.cells {
      theirs.cells.remove(key)
    }
  }
  match (undoing, removing) {
    (Some((_, d)), _) => {
      let v = d.version
      // 消える前の記録（最初の中身と版）をそのまま戻す
      edits.restore(d.records)
      for log in edits.both_logs() {
        log.removed.retain(r => r.version != v)
      }
    }
    (None, Some(cells)) =>
      mine.removed.push({ version, sheet: name, edit: req.edit, cells, })
    (None, None) => ()
  }
  let (removed, restored) = match (undoing, deleted) {
    (Some((k, d)), _) => {
      edits.deletions.remove(k) |> ignore
      let saved_since = state.saved_line_edits > d.line_index
      ([], Some(comments.undo_delete(d.comments, req.edit, saved_since~)))
    }
    (None, Some(lines)) => {
      let (removed, kept) = comments.delete_lines(name, req.edit)
      if blocker is None {
        edits.deletions.push({
          version,
          lines,
          comments: kept,
          line_index: state.book.line_edits().length() - 1,
          records: dropped,
        })
        if edits.deletions.length() > KEPT_FOR_UNDO {
          edits.deletions.remove(0) |> ignore
        }
      }
      (removed, None)
    }
    (None, None) => (comments.edit_lines(name, req.edit), None)
  }
  edits.shifted(
    version,
    Shifting::of(Lines(name, req.edit), restoring=undoing is Some(_)),
  )
  let undo : Json = match req.edit {
    Delete(axis~, at~, count~, across~) if blocker is None =>
      @view.RowsBody::{
        sheet: name,
        edit: Insert(axis~, at~, count~, across~),
        base: Some(version),
        deleted: Some(version),
      }.to_json()
    Delete(..) => Json::null()
    Insert(axis~, at~, count~, across~) =>
      @view.RowsBody::{
        sheet: name,
        edit: Delete(axis~, at~, count~, across~),
        base: Some(version),
        deleted: None,
      }.to_json()
  }
  let reply : Map[String, Json] = {
    "version": Json::number(version.to_double()),
    "sheet": Json::string(name),
    "edit": @view.line_edit_json(req.edit),
    "changed": Json::number(report.changed.length().to_double()),
    "comments_removed": Json::array(removed.map(id => Json::string(id))),
    "circular": state.circular_json(),
    "undo": undo,
    "same_rows": edits.same_rows_json(),
  }
  if blocker is Some(why) {
    reply["undo_blocked"] = Json::string(why)
  }
  if restored is Some(ids) {
    reply["restored"] = {
      "comments": Json::array(ids.map(id => Json::string(id))),
      "skipped": Json::array(skipped.map(not_restored_json)),
    }
  }
  Ok(Json::object(reply))
}

///|
/// 削除を元に戻して書き戻さなかった部分（削除の後にほかで変わったもの）の JSON。
/// `{"sheet", "part": "merges"|"freeze"|"auto_filter"|"conditional_formats"|"validations"|"columns"}`、
/// `{"part": "names"}`、`{"sheet", "at"}`（式のセル。削除の後の番地）。
fn not_restored_json(n : @core.NotRestored) -> Json {
  match n {
    Layout(sheet, part) =>
      { "sheet": Json::string(sheet), "part": Json::string(part.name()) }
    Names => { "part": "names" }
    Formula(sheet, at) =>
      { "sheet": Json::string(sheet), "at": Json::string(at.to_a1()) }
  }
}

///|
/// 行か列の編集を calc が断った理由。
fn line_edit_refused(e : @calc.CalcError) -> Refused {
  match e {
    // シートは呼ぶ側が確かめ、編集の範囲は parse_rows_body が確かめた
    NoSheet(s) | Model(NoSheet(s)) =>
      { status: 404, message: "シートが無い: " + s, }
    Model(m) if @view.line_edit_refusal(m) is Some(message) =>
      { status: 409, message, }
    // 行と列の編集はこれらの誤りを出さない。出たらサーバーの誤り
    PartOfArray(_) | KeptFilter(_) | Model(_) =>
      {
        status: 500,
        message: "行か列の編集が想定しない誤りで断られた: \{@debug.to_string(e)}",
      }
  }
}

///|
/// 書き手の削除 edit で消えるセルの、記録を消した後に書き手が書く前の中身（書き手の記録 pending にあれば記録の before、
/// 無ければ今の中身）。
/// 空だったセルは入れない。削除でなければ None。編集を当てる前に呼ぶ。
fn removed_cells(
  state : State,
  pending : Map[@calc.CellKey, Tracked],
  sheet : @core.Sheet,
  edit : @core.LineEdit,
) -> Array[(@core.CellRef, @view.Entry)]? {
  guard edit is Delete(..) else { return None }
  let name = sheet.name()
  let before : Map[@core.CellRef, @view.Entry] = Map([])
  for p in sheet.cells_within(lines_range(edit)) {
    before[p.0] = human_entry(state, sheet, p.0)
  }
  // 書き手が空にしたか動かしたセルは格納に無いので、記録からも拾う。記録の before が勝つ
  for p in pending_within(pending, name, edit) {
    before[p.0.at] = p.1.before.entry()
  }
  let out = before.iter().filter(p => p.1 != Value(Empty)).collect()
  out.sort_by((a, b) => Compare::compare(a.0, b.0))
  Some(out)
}

///|
/// 記録 pending のうち、sheet のシートで、行か列の編集 edit が足すか消す帯（lines_range）の中のもの。
fn pending_within(
  pending : Map[@calc.CellKey, Tracked],
  sheet : String,
  edit : @core.LineEdit,
) -> Array[(@calc.CellKey, Tracked)] {
  guard edit is Delete(..) else { return [] }
  let r = lines_range(edit)
  pending.iter().filter(p => p.0.sheet == sheet && r.contains(p.0.at)).collect()
}

///|
/// 行か列の編集で、書き手が書かずに変わったセルを書き手の記録 log に入れる。編集を当てて記録をずらした後に呼ぶ。
/// - 削除: 参照が消えて意味の変わった式（cut_by_delete）。番地が詰まっただけの式は入れない（changes の removed で分かる）
/// - 挿入: 足した列に入った表の見出し（Column1 など）。before は空。表に足した行の計算列の式は入れない（挿入 1 件の
///   一部で、見出しと違い、エージェントが式で名指す列の名前を変えない）
fn record_lines(
  state : State,
  log : ChangeLog,
  sheet : @core.Sheet,
  edit : @core.LineEdit,
  deleted : @core.DeletedLines?,
  version~ : Int32,
) -> Unit {
  match (edit, deleted) {
    (Delete(..), Some(lines)) =>
      for f in lines.formulas() {
        if cut_by_delete(f, sheet.name(), edit) {
          // 削除で変わるのは綴りだけで、式の種類は今のセルと同じ
          log.track(
            { sheet: f.sheet, at: f.at, },
            @view.RecordedEntry::respelled(
              f.before,
              state.book.sheet(f.sheet).bind(s => s.get(f.at)),
            ),
            op=Lines,
            version~,
          )
        }
      }
    (Insert(..), _) =>
      for p in sheet.cells_within(lines_range(edit)) {
        if header_column(sheet, p.0) is Some(_) &&
          human_entry(state, sheet, p.0) != Value(Empty) {
          log.track(
            { sheet: sheet.name(), at: p.0, },
            Value(Empty),
            op=Lines,
            version~,
          )
        }
      }
    _ => ()
  }
}

///|
/// 削除 edit で綴りの変わった式 f が、意味まで変わったか。消した行か列を同じ所に足し直す書き換えで、削除の前の式に
/// 戻らなければ変わった（#REF! になった参照、端が消えて縮んだ範囲）。戻るなら番地が詰まっただけ。
fn cut_by_delete(
  f : @core.RewrittenFormula,
  sheet : String,
  edit : @core.LineEdit,
) -> Bool {
  let back = match edit {
    Delete(axis~, at~, count~, across~) | Insert(axis~, at~, count~, across~) =>
      @formula.line_edit_rewrite(sheet, Insert(axis~, at~, count~, across~))
  }
  guard back(f.after, f.sheet, 0, 0) is Some(undone) else { return true }
  let a = @formula.parse(undone) catch { _ => return true }
  let b = @formula.parse(f.before) catch { _ => return true }
  a != b
}
