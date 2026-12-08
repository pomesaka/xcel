///|
/// POST /api/move。範囲を動かす（Excel の切り取りと貼り付け）。本文の形は @view.parse_move_body。
/// 変えたら Outcome::Changed を返し、event: move で流す。返事は
/// `{"version", "sheet", "from", "to_sheet", "to"（先の範囲）, "changed": 値の変わったセルの数,
/// "restored": {"written", "skipped"}（本文の restore を書いた結果。restore が無ければ空）, "comments_moved": [id],
/// "circular", "undo": 同じ口へ送ると元に戻る本文。逆向きの移動が上書きするセルの、当て終えた後の中身を expect に持つ}`。元と同じ所への移動は何も変えず、版を上げず、undo は null。
/// 移動の undo は moved に移動の後の版を持ち、サーバーが持つ控え（Moved）で、restore で書けないものも戻す。
/// そのとき restored.skipped には、戻さなかった控えの部分（not_restored_json）も入る。
/// undo の返事の undo を送ると、やり直しになる。移動と restore は 1 つの版で当てる。
/// 番地のずれる編集なので、行の編集と同じく番地の並びの版（Edits の layout）を上げ、移動の前の base の書き込みを 409 で断る
/// （移動を元に戻した後なら通る。Edits::admit）。
/// 断るとき（4xx）は何も変えない。
fn handle_move(
  state : State,
  edits : Edits,
  comments : @comment.Comments,
  body : String,
  writer~ : Writer,
) -> Result[Outcome, Refused] {
  let parse = j => @view.parse_move_body(j)
  let (req, fresh) = match admit_body(edits, body, parse, r => r.base) {
    Ok(p) => p
    Err(r) => return Err(r)
  }
  apply_move(state, edits, comments, req, writer~, fresh)
}

///|
/// 範囲の移動を当てる。保存で書き戻せない移動は、モデルに当てる前に断る（当てると戻せないため）。
fn apply_move(
  state : State,
  edits : Edits,
  comments : @comment.Comments,
  req : @view.MoveBody,
  fresh : @version.Fresh,
  writer~ : Writer,
) -> Result[Outcome, Refused] {
  let src = match state.sheet_named(req.mv.from_sheet) {
    Ok(s) => s
    Err(r) => return Err(r)
  }
  let dst = match state.sheet_named(req.mv.to_sheet) {
    Ok(s) => s
    Err(r) => return Err(r)
  }
  let mv = { ..req.mv, from_sheet: src.name(), to_sheet: dst.name(), }
  let dest = mv.dest()
  let undoing = match req.moved {
    None => None
    Some(v) => {
      guard edits.kept_move(v) is Some(m) else {
        return Err(
          refused(
            409,
            "版 \{v} の移動の控えが無い（サーバーを起動し直したか、古い）ので元に戻せない",
          ),
        )
      }
      // undo の本文は base も持つが、画面が base を外して送る本文（revert_request）もあるので、ここでも確かめる
      if !edits.same_layout(v) {
        return Err(
          refused(
            409,
            "版 \{v} の移動の後に行か列の編集、ほかの範囲の移動、並べ替え、シートの編集があり、番地がずれたので元に戻せない",
          ),
        )
      }
      if m.range.restoring_move() != mv {
        return Err(
          refused(
            400, "moved の移動を逆に動かす移動と、本文の移動が合わない",
          ),
        )
      }
      Some((v, m))
    }
  }
  // 元と同じ所への移動は何も変えない。set と同じく版を上げない（ほかの書き手の base を古くしない）
  if mv.same_sheet() &&
    mv.to == mv.from.start &&
    req.restore.is_empty() &&
    undoing is None {
    let reply : Json = {
      "version": Json::number(edits.version.now.to_double()),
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
    return Ok(Unchanged(reply))
  }
  let restore = match restore_on_book(state, req.restore) {
    Ok(r) => r
    Err(r) => return Err(r)
  }
  let writable = match check_writable(state, Move(mv)) {
    Ok(w) => w
    Err(r) => return Err(r)
  }
  // 移動の前の中身。上書きされるセル（元に戻す）と、人の変更の記録に使う
  let overwritten : Array[Overwritten] = []
  // 上書きされる配列数式の範囲。restore（POST /api/set の形）は配列数式を書けないので、restore に入れない
  // （元に戻すときは、控え（Moved）で戻す）
  // 上書きされるセルは先の範囲にだけあるので、先の範囲のセルだけを見る
  let in_dest = dst.cells_within(dest)
  let arrays = in_dest
    .iter()
    .filter_map(p => {
      match p.1.formula {
        Some({ kind: Array(r), .. }) if mv.overwritten(dst.name(), p.0) =>
          Some(r)
        _ => None
      }
    })
    .collect()
  for p in in_dest {
    if mv.overwritten(dst.name(), p.0) {
      overwritten.push({
        at: p.0,
        entry: human_entry(state, dst, p.0),
        style: p.1.style,
        kind: @view.kind_write_of_cell(Some(p.1)),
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
      return Err(
        refused(
          409,
          "移す先の \{mv.to_sheet}!\{at.to_a1()} が、この本文を作った後に変わった。読み直してから動かす",
        ),
      )
    }
  }
  let (mine, theirs) = edits.logs(writer)
  // （シート, 番地, 移動の前の中身）
  let touched : Array[(@core.Sheet, @core.CellRef, @view.RecordedEntry)] = []
  // 移動は、中身の変わるセル（元の範囲のセルと、先で置かれるか上書きされるセル）を書き手の記録に入れる
  {
    for p in src.cells_within(mv.from) {
      if mv.moved(src.name(), p.0) is Some(to) {
        touched.push((src, p.0, human_recorded(state, src, p.0)))
        touched.push((dst, to, human_recorded(state, dst, to)))
      }
    }
    for o in overwritten {
      touched.push((dst, o.at, human_recorded(state, dst, o.at)))
    }
  }
  // 相手の記録は、動いたセルの分を先の番地へ移す（相手が書いた中身は先にある）。先の before は移動の前の
  // 先の中身。動かさずに上書きしたセルの記録は、set と同じく外す
  let carried = carry_pending(theirs.cells, mv, key => {
    match state.book.sheet(key.sheet) {
      Some(s) => human_recorded(state, s, key.at)
      None => Value(Empty)
    }
  })
  let step : EditStep = match undoing {
    Some((_, m)) => Undo(Moved(m.range))
    None => Do(writable)
  }
  let (report, moved, kept, not_restored) = match apply_edit(state, step) {
    Ok((report, done)) => {
      let kept = match (step, done.restorable) {
        (Undo(_), _) => None
        (Do(_), Some(Moved(range))) => Some(range)
        // WHY 止める: 範囲の移動は、core の CellWriter::apply_with_undo が必ず控えを返す。本文の形に依らず、人の入力からは
        // 届かない（core の約束が破れたときだけ）
        (Do(_), _) => abort("範囲の移動に元に戻す控えが無い")
      }
      (report, done.report.move_report(), kept, done.skipped)
    }
    Err(r) => return Err(r)
  }
  // 配列数式は restore で書けないので、控え（Moved）で戻す
  let after = moved.rewritten.filter_map(r => {
    match state.book.sheet(r.sheet).bind(s => s.get(r.at)) {
      Some({ formula: Some({ kind: Array(_), .. }), .. }) => None
      Some({ formula: Some(f), .. } as c) =>
        Some((r, f.text, @view.kind_write_of_cell(Some(c))))
      _ => Some((r, r.before, None))
    }
  })
  let bumped = edits.version.bump(fresh)
  let version = bumped.version
  let undo = move_undo(mv, overwritten, after, version, kept is Some(_))
  // 元に戻すときの restore は、移動と同じ版で書く（apply_set に上げた版 within を渡し、版を上げさせない）
  // restore（エージェントの set と同じく記録を外す）より先に当てる
  // 記録を変える前に、触るセルの記録を控える（元に戻すときに書き戻す）
  let records = edits.snapshot(
    [(mv.from_sheet, mv.from), (mv.to_sheet, dest)],
    keys=moved.rewritten.map(r => @calc.CellKey::{ sheet: r.sheet, at: r.at, }) +
      restore.keys(),
  )
  theirs.cells.clear()
  for k, v in carried {
    theirs.cells[k] = v
  }
  let (written, skipped) = restored_lists(
    apply_restore(state, edits, restore, writer~, within=bumped),
  )
  // 元に戻す移動が上書きするセルの、この本文を当て終えた後の中身。元に戻すときの期待にする
  let expect = []
  for p in src.cells_within(undo.mv.dest()) {
    if undo.mv.overwritten(src.name(), p.0) {
      let e = human_entry(state, src, p.0)
      if e != Value(Empty) {
        expect.push((p.0, e))
      }
    }
  }
  let undo = { ..undo, expect: Some(expect), }
  for t in touched {
    mine.track({ sheet: t.0.name(), at: t.1, }, t.2, op=Move, version~)
  }
  // 相手のセルを動かした先は、中身が相手のものなので相手の記録に残し、書き手の記録からは外す（1 つのセルは片方の記録だけ）
  for key, _ in theirs.cells {
    mine.cells.remove(key)
  }
  // 動いたセルを指していたために綴りの変わった、動かない式も記録する（動いたセルの式は touched にある）
  for r in moved.rewritten {
    if r.sheet == r.before_sheet && r.at == r.before_at {
      // 綴りを変えたのは書き手なので、相手の記録から外す
      edits.wrote(
        writer,
        { sheet: r.sheet, at: r.at, },
        // 綴りだけが変わり、式の種類は今のセルと同じ
        @view.RecordedEntry::respelled(
          r.before,
          state.book.sheet(r.sheet).bind(s => s.get(r.at)),
        ),
        op=Move,
        changed=true,
        version~,
      )
    }
  }
  // 元に戻す移動なら、移動の前の記録（最初の中身と版）を書き戻す。元に戻した移動を新しい変更として残さない
  edits.keep_records(version, records, undoes=req.undoes, now=k => {
    human_entry_of(state, k)
  })
  // 元に戻すときは、控えで戻す（先の範囲に移動の前からあったコメントは動かさない。Comments::undo_move）
  let (comments_moved, moved_comments) = match undoing {
    Some((_, m)) => (comments.undo_move(m.comments), None)
    None => {
      // WHY 止める: Comments::apply_with_undo は範囲の移動に必ず控えを返す。人の入力からは届かない
      guard comments.apply_with_undo(Move(mv)) is (shift, Some(Moved(c))) else {
        abort("範囲の移動にコメントの控えが無い")
      }
      (shift.moved, Some(c))
    }
  }
  edits.shifted(version, Shifting::of(Move(mv), restoring=undoing is Some(_)))
  match (undoing, kept) {
    (Some((v, _)), _) => edits.forget(v, KeptMove)
    (None, Some(range)) => {
      // WHY 止める: kept が Some なのは元に戻すでない移動だけで、そのとき上で moved_comments を必ず Some にした
      guard moved_comments is Some(comments) else {
        abort("範囲の移動にコメントの控えが無い")
      }
      edits.keep(version, Moved({ range, comments, }))
    }
    (None, None) => ()
  }
  let reply : Map[String, Json] = {
    "version": Json::number(version.to_double()),
    "sheet": Json::string(mv.from_sheet),
    "from": Json::string(mv.from.to_a1()),
    "to_sheet": Json::string(mv.to_sheet),
    "to": Json::string(dest.to_a1()),
    "changed": Json::number(report.changed.length().to_double()),
    "restored": {
      "written": Json::array(written),
      "skipped": Json::array(skipped + not_restored.map(not_restored_json)),
    },
    "comments_moved": Json::array(comments_moved.map(id => Json::string(id))),
    "circular": state.circular_json(),
    "undo": undo.to_json(),
  }
  edits.layout.put_same(reply)
  Ok(Changed(bumped, Json::object(reply)))
}

///|
/// 元に戻せる範囲の移動の控え。控えの版（Kept.version）は移動の後の版で、undo の本文の moved に入れる。
priv struct Moved {
  range : @core.MovedRange
  /// コメントの控え。元に戻すときに、先の範囲に移動の前からあったコメントを動かさずに残す
  comments : @comment.MovedComments
}

///|
/// 移動で上書きされたセルの、移動の前の中身。
priv struct Overwritten {
  at : @core.CellRef
  entry : @view.Entry
  style : Int32
  /// 式のセルの式の種類。元に戻すときに、この種類で書き戻す
  kind : @view.FormulaKindWrite?
  /// 配列数式の範囲のセル
  in_array : Bool
}

///|
/// 移動を元に戻す本文。逆向きに動かし、上書きしたセルと、逆向きの移動では戻らない式（#REF! にした参照、
/// 別のシートへ移した式に付けたシート名）を restore で書き戻す。restore の expect は、逆向きの移動の後の中身にする
/// （その後にほかで変わったセルは、サーバーが書かずに skipped で返す）。
/// after は、綴りの変わった式（配列数式を除く）と、移動の後の式（ファイルの綴り）。
/// 範囲の参照の片方の端だけを動かして並べ直した参照（A1:A2 の A1 を E1 へ動かした A1:E2）は、逆向きの移動で
/// 戻らないので、セルの式は restore で戻す。restore で書けないもの（結合、条件付き書式と入力規則、定義された名前、
/// 配列数式）は、kept なら moved（version の控え）で戻す。
/// base は移動の後の版。その後に番地のずれる編集があれば断る。その編集を元に戻して並びが戻っていれば通る（Edits::admit）。
/// やり直しの本文（元に戻した返事の undo）は控えを指さないので、base だけで確かめる
fn move_undo(
  mv : @core.RangeMove,
  overwritten : Array[Overwritten],
  after : Array[(@core.MovedFormula, String, @view.FormulaKindWrite?)],
  version : Int32,
  kept : Bool,
) -> @view.MoveBody {
  let back = mv.reverse()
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
          kind: o.kind,
        },
      ),
    )
  }
  for p in after {
    let (r, text, kind) = p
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
          // 範囲の移動は式の種類を変えないので、今の種類が移動の前の種類
          kind,
        },
      ),
    )
  }
  {
    mv: back,
    restore,
    expect: None,
    moved: if kept {
      Some(version)
    } else {
      None
    },
    base: Some(version),
    undoes: Some(version),
  }
}

///|
/// エージェントの移動 mv の後の、人の変更の記録。動いたセルの記録は先の番地へ移し、before を移動の前の先の中身
/// （dest_before）にし、操作に移動を合わせる（set で書き戻しても移動は戻らない）。版は動く前の記録のまま（中身を書いたのは
/// 記録の書き手で、移動した書き手でない）。
/// 動かずに上書きされたセルの記録は外す。ほかの記録はそのまま。
fn carry_pending(
  pending : Map[@calc.CellKey, Tracked],
  mv : @core.RangeMove,
  dest_before : (@calc.CellKey) -> @view.RecordedEntry,
) -> Map[@calc.CellKey, Tracked] {
  let out : Map[@calc.CellKey, Tracked] = Map([])
  let carried : Array[(@calc.CellKey, Tracked)] = []
  for key, t in pending {
    match mv.moved(key.sheet, key.at) {
      Some(to) => carried.push(({ sheet: mv.to_sheet, at: to, }, t))
      None =>
        if !mv.overwritten(key.sheet, key.at) && !out.contains(key) {
          out[key] = t
        }
    }
  }
  for c in carried {
    out[c.0] = {
      before: dest_before(c.0),
      op: c.1.op.then(Move),
      version: c.1.version,
    }
  }
  out
}

///|
/// 範囲の移動とその元に戻すに決まる、calc の誤りの理由。ほかの誤りは移動では出ない（EditStep::refused が 500 にする）。
fn move_refusal(m : @core.ModelError) -> Refused? {
  match m {
    SplitsArray(at, range) =>
      Some(
        refused(
          409,
          "配列数式かこぼれた範囲 \{range.to_a1()}（\{at}）の一部だけを動かすか上書きする移動は断る",
        ),
      )
    SplitsMerge(sheet, range) =>
      Some(
        refused(
          409,
          "結合 \{sheet}!\{range.to_a1()} の一部だけを動かすか上書きする移動は断る",
        ),
      )
    UnreadableFormula(at, formula) =>
      Some(
        refused(
          409,
          "式を読めないので、参照を書き換えられない: \{at} の =\{formula}",
        ),
      )
    // シートは EditStep::refused が 404 にする。ほかは移動では出ない（出たらサーバーの誤りで 500）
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
