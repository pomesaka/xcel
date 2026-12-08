///|
/// POST /api/sort。範囲の行を並べ替える（Excel のデータの並べ替え）。本文の形は @view.parse_sort_body。
/// 変えたら Outcome::Changed を返し、event: sort で流す。返事は
/// `{"version", "sheet", "range"（並べた行。見出しの行を除く）, "moved": 位置の変わった行の数,
/// "changed": 値の変わったセルの数, "restored": {"written", "skipped"}, "comments_moved": [id], "circular",
/// "undo": 同じ口へ送ると元に戻る本文}`。位置の変わる行が無ければ何も変えず、版を上げず、undo は null。
/// undo は逆の並び（rows）と、逆の並びで戻らない式（シートの端の外へ出て #REF! にした参照）の restore を持ち、
/// base に並べた後の版を入れる。その後に行の編集か移動か並べ替えがあれば、それを元に戻すまで 409 で断る（番地がずれた後に逆の並びを当てない）。
/// undo の返事の undo を送ると、やり直しになる。並べ替えと restore は 1 つの版で当てる。
/// 番地のずれる編集なので、行の編集と同じく rows_version を上げ、並べ替えの前の base の書き込みを 409 で断る
/// （並べ替えを元に戻した後なら通る。stale_base）。
/// 断るとき（4xx）は何も変えない。
fn handle_sort(
  state : State,
  edits : Edits,
  comments : @comment.Comments,
  body : String,
  writer~ : Writer,
) -> Outcome {
  let j = @json.parse(body) catch {
    _ => return Unchanged(400, error_json("本文が JSON でない"))
  }
  let req = match @view.parse_sort_body(j) {
    Ok(r) => r
    Err(m) => return Unchanged(400, error_json(m))
  }
  match apply_sort(state, edits, comments, req, writer~) {
    Ok(o) => o
    Err(r) => Unchanged(r.status, error_json(r.message))
  }
}

///|
/// 並べ替えを当てる。保存で書き戻せない並べ替えは、モデルに当てる前に断る（当てると戻せないため）。
fn apply_sort(
  state : State,
  edits : Edits,
  comments : @comment.Comments,
  req : @view.SortBody,
  writer~ : Writer,
) -> Result[Outcome, Refused] {
  if check_base(edits, req.base) is Some(r) {
    return Err(r)
  }
  guard state.book.sheet(req.sheet) is Some(sheet) else {
    return Err({ status: 404, message: "シートが無い: " + req.sheet, })
  }
  let restore = match restore_on_book(state, req.restore) {
    Ok(r) => r
    Err(r) => return Err(r)
  }
  let name = sheet.name()
  let order : @core.RowOrder = match req.how {
    Rows(rows) => { sheet: name, range: req.range, rows, }
    Keys(keys~, header~, case_sensitive~) => {
      let r = req.range
      match (header, r.start.row < r.end.row) {
        // 見出しの行だけの範囲は、並べる行が無い（恒等の並びにする）
        (true, false) => { sheet: name, range: r, rows: [r.start.row], }
        (true, true) => {
          let range = { ..r, start: { ..r.start, row: r.start.row + 1, }, }
          @formula.sort_order(
            { sheet: name, range, keys, case_sensitive, },
            sheet,
          )
        }
        (false, _) =>
          @formula.sort_order(
            { sheet: name, range: r, keys, case_sensitive, },
            sheet,
          )
      }
    }
  }
  let range = order.range
  let unchanged = () => {
    let reply : Json = {
      "version": Json::number(edits.version.now.to_double()),
      "sheet": Json::string(name),
      "range": Json::string(range.to_a1()),
      "moved": Json::number(0.0),
      "changed": Json::number(0.0),
      "restored": { "written": [], "skipped": [] },
      "comments_moved": [],
      "circular": state.circular_json(),
      "undo": Json::null(),
    }
    Ok(Unchanged(200, reply))
  }
  // 位置の変わる行が無ければ何も変えない。set と同じく版を上げない（ほかの書き手の base を古くしない）
  if order.is_identity() && req.restore.is_empty() {
    return unchanged()
  }
  let writable = match check_writable(state, Sort(order)) {
    Ok(w) => w
    Err(r) => return Err(r)
  }
  // 並べ替えは、中身の変わるセルを書き手の記録に入れる。前の中身を控え、並べた後に比べる
  // （番地, 並べる前の中身）
  let before : Array[(@core.CellRef, @view.RecordedEntry)] = []
  {
    let start = range.start.row
    for i, row in order.rows {
      if row == start + i {
        continue
      }
      for col = range.start.col; col <= range.end.col; col = col + 1 {
        let at : @core.CellRef = { row: start + i, col, }
        before.push((at, human_recorded(state, sheet, at)))
      }
    }
  }
  let (report, sorted) = match apply_edit(state, Do(writable)) {
    // 報告の式の形は移動と同じ（MovedFormula）なので、移動の報告の形から取る
    Ok((report, done)) =>
      (
        report,
        @core.RowOrderReport::{
          rewritten: done.report.move_report().rewritten,
          changed: order.range,
        },
      )
    Err(r) => return Err(r)
  }
  let undo = sort_undo(state, order, sorted)
  let bumped = edits.version.bump()
  let version = bumped.version
  // 記録を変える前に、並べる範囲と書き換えた式のセルの記録を控える（元に戻すときに書き戻す）
  let records = edits.snapshot(
    [(name, range)],
    keys=sorted.rewritten.map(r => @calc.CellKey::{ sheet: r.sheet, at: r.at, }) +
      restore.keys(),
  )
  // 元に戻すときの restore は、並べ替えと同じ版で書く（apply_set に上げた版 within を渡し、版を上げさせない）
  let (written, skipped) = restored_lists(
    apply_restore(state, edits, restore, writer~, within=bumped),
  )
  for p in before {
    if human_entry(state, sheet, p.0) != p.1.entry() {
      edits.wrote(
        writer,
        { sheet: name, at: p.0, },
        p.1,
        op=Sort,
        changed=true,
        version~,
      )
    }
  }
  // 元に戻す並べ替えなら、元の並べ替えの前の記録を書き戻す
  edits.keep_records(version, records, undoes=req.undoes, now=k => {
    human_entry_of(state, k)
  })
  let comments_moved = comments.sort_rows(order)
  edits.shifted(version, Shifting::of(Sort(order), restoring=false))
  let reply : Json = {
    "version": Json::number(version.to_double()),
    "sheet": Json::string(name),
    "range": Json::string(range.to_a1()),
    "moved": Json::number(order.moved_rows().to_double()),
    "changed": Json::number(report.changed.length().to_double()),
    "restored": {
      "written": Json::array(written),
      "skipped": Json::array(skipped),
    },
    "comments_moved": Json::array(comments_moved.map(id => Json::string(id))),
    "circular": state.circular_json(),
    "undo": { ..undo, base: Some(version), undoes: Some(version), }.to_json(),
    "same_rows": edits.same_rows_json(),
  }
  Ok(Changed(bumped, reply))
}

///|
/// 並べ替えを元に戻す本文。逆の並びを当て、逆の並びで綴りの戻らない式（シートの端の外へ出て #REF! にした参照）を
/// restore で書き戻す。restore の expect は、逆の並びを当てた後の綴りにする（その後にほかで変わったセルは書かない）。
/// base は呼ぶ側が入れる。
fn sort_undo(
  state : State,
  order : @core.RowOrder,
  sorted : @core.RowOrderReport,
) -> @view.SortBody {
  let back = order.inverse()
  let rewrite = @formula.sort_rewrite()
  let restore : Array[(String, @view.CellWrite)] = []
  let sheet = state.book.sheet(order.sheet)
  for r in sorted.rewritten {
    let (text, kind) = match sheet.bind(s => s.get(r.at)) {
      Some({ formula: Some(f), .. } as c) =>
        (f.text, @view.kind_write_of_cell(Some(c)))
      _ => continue
    }
    // 逆の並びで、この式は前の番地へ戻る。戻った後の綴りを、逆の行の差で求める
    guard rewrite(text, r.sheet, r.before_at.row - r.at.row, 0) is Some(undone) else {
      continue
    }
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
          // 並べ替えは式の種類を変えないので、今の種類が並べ替えの前の種類
          kind,
        },
      ),
    )
  }
  {
    sheet: order.sheet,
    range: order.range,
    how: Rows(back.rows),
    restore,
    base: None,
    undoes: None,
  }
}

///|
/// 並べ替えに決まる、calc の誤りの理由。ほかの誤りは並べ替えでは出ない（EditStep::refused が 500 にする）。
fn sort_refusal(m : @core.ModelError) -> Refused? {
  match m {
    SplitsArray(at, r) =>
      Some({
        status: 409,
        message: "配列数式かこぼれた範囲 \{r.to_a1()}（\{at}）が並べる範囲に掛かるので断る",
      })
    SplitsMerge(s, r) =>
      Some({
        status: 409,
        message: "結合 \{s}!\{r.to_a1()} が並べる範囲に掛かるので断る",
      })
    UnreadableFormula(at, f) =>
      Some({
        status: 409,
        message: "式を読めないので、参照を書き換えられない: \{at} の =\{f}",
      })
    // シートは EditStep::refused が 404 にする。ほかは並べ替えでは出ない（出たらサーバーの誤りで 500）
    OutOfBounds(_)
    | OverlappingMerge(_, _)
    | OverlappingColumns(_, _)
    | InvalidSheetName(_)
    | DuplicateSheetName(_)
    | DuplicateDefinedName(_)
    | EmptyRanges
    | NoSheet(_)
    | SplitsSpill(_, _)
    | SplitsFilter(_, _)
    | LastVisibleSheet(_)
    | OverlappingValidation(_, _)
    | NoRule(_)
    | InvalidTable(_, _) => None
  }
}
