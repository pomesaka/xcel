///|
/// 書き込みの記録。ブックの版と、人の変更の記録。
/// - version: 書き込みか行の編集が通るたびに 1 増える。起動したときは 0。読んだ側は、書くときに読んだ版（base）を付ける。
/// - rows_version: 最後に番地のずれる編集をした後の版。起動したときは 0。base がこれより前の書き込みは、
///   読んだときと番地の並びが同じ（same_rows）でなければ断る（docs/requirements.md の「アドレスがずれる問題」）
/// - same_rows: 番地が今と同じ並びだった、番地のずれる編集の版（起動したときの並びは 0）。番地のずれる編集で [その版] になり、
///   その編集が今の並びを作った編集の逆なら、逆にした編集の前の same_rows も足す（Edits::shifted）。base を受けるかを決める
///   （Edits::admit）
/// - shifts: 番地のずれる編集の控え。古いものから並び、KEPT_FOR_UNDO 件まで持つ。forgotten は捨てた控えの最後の版（無ければ 0）
/// - pending: 人（x-xcel-client を名乗る画面）が書いたセルごとに、記録を消してから初めて書く直前の中身。xwb の pending と同じ考え方。
///   再計算で変わった下流のセルは記録しない（人が変えたのは書いたセルだけ）
priv struct Edits {
  /// ブックの版と、最後に保存が通ったときの版。上げるのは Version::bump だけ
  version : @version.Version
  mut rows_version : Int32
  mut same_rows : Array[Int32]
  shifts : Array[Shift]
  mut forgotten : Int32
  /// 人の変更の記録（GET /api/changes）
  human : ChangeLog
  /// エージェントの変更の記録（GET /api/agent-changes）
  agent : ChangeLog
  /// 元に戻すための控え（行か列の削除、範囲の移動、人の値の書き込みと範囲の移動と並べ替えの前の記録）。古いものから
  /// 並び、種類ごとに KEPT_FOR_UNDO 件まで持つ（Edits::keep）
  kept : Array[Kept]
}

///|
/// 人が消した行、列、セルの帯。changes の removed の 1 件。番地は消した時点のもので、その後の編集でずらさない。
/// 挿入をそのまま消す削除（Edits::reverts）は、消える帯に人が書いていない中身があるときだけ作る（挿入で入った見出しと、
/// 人が書いたセルは、記録の before が空なので cells に入らない）。
priv struct Removal {
  /// 削除の後の版。元に戻す本文の deleted と同じで、その削除を元に戻すとこの件を消す
  version : Int32
  sheet : String
  /// 消した編集（Delete）
  edit : @core.LineEdit
  /// 消えたセルの、記録を消した後に人が書く前の中身。空のセルは入れない。行、列の順
  cells : Array[(@core.CellRef, @view.Entry)]
}

///|
/// changes の removed の 1 件の JSON。
/// `{"sheet", "range": "3:5" | "B:C" | "B2:C4", "version", "shift": "up" | "left", "cells": [{"at", "before"}], "more"?}`。
/// cells は先頭の REMOVED_CELLS_SHOWN 件までで、残りの件数を more に書く。
fn Removal::to_json(self : Removal) -> Json {
  let r = lines_range(self.edit)
  let range = match (self.edit.across(), self.edit.axis()) {
    (Whole, Rows) => "\{r.start.row + 1}:\{r.end.row + 1}"
    (Whole, Cols) =>
      @core.col_to_letters(r.start.col) + ":" + @core.col_to_letters(r.end.col)
    (Band(..), _) => r.to_a1()
  }
  let cells : Array[Json] = []
  for c in self.cells {
    if cells.length() >= REMOVED_CELLS_SHOWN {
      break
    }
    cells.push({ "at": Json::string(c.0.to_a1()), "before": c.1.to_json() })
  }
  let o : Map[String, Json] = {
    "sheet": Json::string(self.sheet),
    "range": Json::string(range),
    // 削除した書き込みが上げた後の版。changes の version と同じ数え方で、同じ版は 1 回の書き込み
    "version": Json::number(self.version.to_double()),
    "shift": Json::string(
      match self.edit.axis() {
        Rows => "up"
        Cols => "left"
      },
    ),
    "cells": Json::array(cells),
  }
  if self.cells.length() > cells.length() {
    o["more"] = Json::number((self.cells.length() - cells.length()).to_double())
  }
  Json::object(o)
}

///|
/// changes の removed の 1 件に出す、消えたセルの数の上限。列を 1 つ消すと行の数だけ並び、エージェントの文脈を埋めるため
const REMOVED_CELLS_SHOWN : Int32 = 50

///|
/// 行か列の編集が足すか消す行か列の範囲（行全体か列全体なら端から端まで、帯の編集なら帯の中だけ）。挿入なら編集の後の番地、
/// 削除なら編集の前の番地。
fn lines_range(edit : @core.LineEdit) -> @core.Range {
  let (axis, at, count, across) = match edit {
    Insert(axis~, at~, count~, across~) | Delete(axis~, at~, count~, across~) =>
      (axis, at, count, across)
  }
  let (lo, hi) = match (across, axis) {
    (Band(first~, last~), _) => (first, last)
    (Whole, Rows) => (0, @core.MAX_COLS - 1)
    (Whole, Cols) => (0, @core.MAX_ROWS - 1)
  }
  match axis {
    Rows =>
      { start: { row: at, col: lo, }, end: { row: at + count - 1, col: hi, }, }
    Cols =>
      { start: { row: lo, col: at, }, end: { row: hi, col: at + count - 1, }, }
  }
}

///|
fn Edits::new() -> Edits {
  {
    version: @version.Version::new(),
    rows_version: 0,
    same_rows: [0],
    shifts: [],
    forgotten: 0,
    human: ChangeLog::new(),
    agent: ChangeLog::new(),
    kept: [],
  }
}

///|
/// POST /api/set の本文を読む（形は @view.parse_set_body）。式が読めるかもここで確かめ、読めなければ断る。
/// 式はファイルの綴りに直す。
fn parse_set_request(j : Json) -> Result[@view.SetBody, String] {
  match @view.parse_set_body(j) {
    Ok(b) => normalize_formulas(b)
    Err(m) => Err(m)
  }
}

///|
/// 本文の式の綴りを、ブックのモデルの綴りに直す。読めない式は、その番地を添えて断る。
fn normalize_formulas(body : @view.SetBody) -> Result[@view.SetBody, String] {
  // 打った式は、ブックのモデルにファイルの綴り（`_xlfn.` の接頭辞、`A1#` は `_xlfn.ANCHORARRAY(A1)`）で持つ。
  // 綴りを直すのはこの 1 点だけで、保存は持っている綴りのまま書く。見せるときは @formula.display_formula で外す
  let cells = []
  for w in body.cells {
    match w.entry {
      Formula(f) => {
        let e = @formula.parse(f) catch {
          @formula.ParseError(message~, ..) =>
            return Err(
              w.at.to_a1() + ": 式を読めない（" + message + "）: =" + f,
            )
        }
        cells.push({ ..w, entry: Formula(e.to_formula()), })
      }
      _ => cells.push(w)
    }
  }
  Ok({ ..body, cells, })
}

///|
/// 人から見たセル。こぼれる式がこぼした値のセルは無い（None）とする（人が書いた中身でなく、元に戻すで値を書き戻すと
/// 範囲を塞ぐため）。人から見た中身（human_entry）と、その記録の形（human_recorded）は、どちらもこれで決める。
fn human_cell(
  state : State,
  sheet : @core.Sheet,
  at : @core.CellRef,
) -> @core.Cell? {
  if state.calc.is_spilled(sheet.name(), at) {
    None
  } else {
    sheet.get(at)
  }
}

///|
/// 人から見たセルの中身（human_cell）。書き込みの before と、人の変更の一覧の今の中身は、どちらもこれで決める。
fn human_entry(
  state : State,
  sheet : @core.Sheet,
  at : @core.CellRef,
) -> @view.Entry {
  @view.entry_of_cell(human_cell(state, sheet, at))
}

///|
/// セル key の、人から見た今の中身（human_entry）。シートが無くなったセルは None（一覧に出さない）。
fn human_entry_of(state : State, key : @calc.CellKey) -> @view.Entry? {
  state.book.sheet(key.sheet).map(s => human_entry(state, s, key.at))
}

///|
/// 書いたセルを記録する。記録にまだ無いときだけ、書く直前の中身を残す（2 回目からは最初の中身のまま）。
/// 操作の種類は前の操作に op を合わせ（WriteOp::then）、版は書くたびに、書いている書き込みが上げる版 version にする。
fn ChangeLog::track(
  self : ChangeLog,
  key : @calc.CellKey,
  before : @view.RecordedEntry,
  op~ : @view.WriteOp,
  version~ : Int32,
) -> Unit {
  match self.cells.get(key) {
    Some(t) => self.cells[key] = { ..t, op: t.op.then(op), version, }
    None => self.cells[key] = { before, op, version, }
  }
}

///|
/// 人から見たセル（human_cell）の中身を、記録の形（式の種類つき）にする。こぼれた先のセルは空。
fn human_recorded(
  state : State,
  sheet : @core.Sheet,
  at : @core.CellRef,
) -> @view.RecordedEntry {
  @view.RecordedEntry::of_cell(human_cell(state, sheet, at))
}

///|
/// 人の変更の一覧（セル, 記録, 今の中身）。記録した中身と今の中身が同じセル（書いてから元に戻した）は入れない。
/// order はセルの並べ順（シートの並び、行、列）。シートが無くなったセルは None を返し、一覧に入れない。
fn pending_changes(
  pending : Map[@calc.CellKey, Tracked],
  order : (@calc.CellKey) -> Int32?,
  now : (@calc.CellKey) -> @view.Entry,
) -> Array[(@calc.CellKey, Tracked, @view.Entry)] {
  let out : Array[(Int32, @calc.CellKey, Tracked, @view.Entry)] = []
  for key, t in pending {
    guard order(key) is Some(i) else { continue }
    let after = now(key)
    if after != t.before.entry() {
      out.push((i, key, t, after))
    }
  }
  out.sort_by((a, b) => {
    let c = a.0.compare(b.0)
    if c != 0 {
      return c
    }
    Compare::compare(a.1.at, b.1.at)
  })
  out.map(x => (x.1, x.2, x.3))
}

///|
/// POST /api/set の本文を読んで書く。変えたら Outcome::Changed を返し、event: change で流す。
/// 流すときの data は返事と同じ。断るとき（4xx）は 1 つも書かない。
fn handle_set(
  state : State,
  edits : Edits,
  body : String,
  writer~ : Writer,
) -> Result[Outcome, Refused] {
  // キーで指したセルは、書く直前に番地に直す（読んだ後に行がずれても、今の行に当たる）
  let parse = j => {
    @view.resolve_keyed_cells(state.book, j).bind(parse_set_request)
  }
  let (req, fresh) = match admit_body(edits, body, parse, r => r.base) {
    Ok(p) => p
    Err(r) => return Err(r)
  }
  apply_set(state, edits, req, writer~, Admitted(fresh)).map(res => {
    Outcome::of(
      res.to_json(version=edits.version.now, circular=state.circular_json()),
      res.bumped,
    )
  })
}

///|
/// set が版をどう扱うか。
priv enum SetVersion {
  /// 本文の base を確かめた（admit_body）。書けたら版を上げる
  Admitted(@version.Fresh)
  /// 版を先に上げた編集（並べ替えと移動の元に戻す）の一部として restore を書く。その版で記録し、版を上げない
  Within(@version.Bumped)
}

///|
/// set で書かなかったセルの理由。now はそのセルの、人から見た今の中身（human_entry）。
priv enum Skip {
  /// 本文の expect と今の中身が違う（読んだ後にほかが書いた）。返事の why は changed
  NotExpected(now~ : @view.Entry)
  /// 元に戻す書式の style_expect と今の書式が違う（書いた後にほかが書式を替えた）。style_now は今の書式の番号
  StyleChanged(now~ : @view.Entry, style_now~ : Int32)
  /// 結合の左上でないセルに、空でない値か式を書こうとした
  Merged(now~ : @view.Entry, merge~ : @core.Range)
  /// 配列数式の範囲のセル。owner は配列数式を持つ左上のセル
  InArray(now~ : @view.Entry, owner~ : @core.CellRef)
  /// 書式の番号か表示の形式が使えない、か、モデルが断った。message はその理由
  Rejected(now~ : @view.Entry, message~ : String)
}

///|
/// skipped の 1 件の欄。`{"at", "why": "changed" | "merged" | "array" | "invalid", "now", "style_now"?, "merge"?, "owner"?, "message"?}`。
/// 書式が違った StyleChanged も、値が違った NotExpected と同じ "changed" で、style_now の有る無しで分かれる。
fn Skip::fields(self : Skip, at : @core.CellRef) -> Map[String, Json] {
  let (why, now) = match self {
    NotExpected(now~) | StyleChanged(now~, ..) => ("changed", now)
    Merged(now~, ..) => ("merged", now)
    InArray(now~, ..) => ("array", now)
    Rejected(now~, ..) => ("invalid", now)
  }
  let o : Map[String, Json] = {
    "at": Json::string(at.to_a1()),
    "why": Json::string(why),
    "now": now.to_json(),
  }
  match self {
    NotExpected(..) => ()
    StyleChanged(style_now~, ..) =>
      o["style_now"] = Json::number(style_now.to_double())
    Merged(merge~, ..) => o["merge"] = Json::string(merge.to_a1())
    InArray(owner~, ..) => o["owner"] = Json::string(owner.to_a1())
    Rejected(message~, ..) => o["message"] = Json::string(message)
  }
  o
}

///|
/// 表の見出しを書いて変わった列の名前。返事と event: change の renamed の 1 件。
priv struct Renamed {
  sheet : String
  table : String
  /// 表の範囲
  range : @core.Range
  from : String
  to : String
}

///|
fn Renamed::to_json(self : Renamed) -> Json {
  {
    "sheet": Json::string(self.sheet),
    "table": Json::string(self.table),
    "range": Json::string(self.range.to_a1()),
    "from": Json::string(self.from),
    "to": Json::string(self.to),
  }
}

///|
/// 1 つのシートへの set の結果。
priv struct SetResult {
  sheet : String
  written : Array[@view.Written]
  skipped : Array[(@core.CellRef, Skip)]
  /// 書いて値の変わったセル（書いたセルと再計算で変わった下流）と、その表示の文字。行、列の順
  cells : Array[(@core.CellRef, String)]
  renamed : Array[Renamed]
  /// この書き込みで上げた版。1 つも書かなかったか、版を先に上げた編集の中で書いた（apply_set の within）なら None
  bumped : @version.Bumped?
}

///|
/// POST /api/set の返事。`{"version", "sheet", "written", "skipped", "cells": [{"at", "text"}], "circular", "renamed"?}`。
fn SetResult::to_json(
  self : SetResult,
  version~ : Int32,
  circular~ : Json,
) -> Json {
  let o : Map[String, Json] = {
    "version": Json::number(version.to_double()),
    "sheet": Json::string(self.sheet),
    "written": Json::array(self.written.map(w => w.to_json())),
    "skipped": Json::array(self.skipped.map(p => Json::object(p.1.fields(p.0)))),
    "cells": Json::array(
      self.cells.map(c => {
        "at": Json::string(c.0.to_a1()),
        "text": Json::string(c.1),
      }),
    ),
    "circular": circular,
  }
  if !self.renamed.is_empty() {
    o["renamed"] = Json::array(self.renamed.map(r => r.to_json()))
  }
  Json::object(o)
}

///|
fn error_json(message : String) -> Json {
  { "error": Json::string(message) }
}

///|
/// 書き込みを適用して再計算し、結果を返す。
/// 1 つも書かなければ版は増えない。書き手は writer（x-xcel-client のヘッダー）で決める。
/// by は版の扱い（SetVersion）。Admitted なら、req.base は呼ぶ側（admit_body）が確かめてある。
fn apply_set(
  state : State,
  edits : Edits,
  req : @view.SetBody,
  writer~ : Writer,
  by : SetVersion,
) -> Result[SetResult, Refused] {
  let version = match by {
    Within(b) => b.version
    Admitted(_) => edits.version.next()
  }
  let sheet = match state.sheet_named(req.sheet) {
    Ok(s) => s
    Err(r) => return Err(r)
  }
  let name = sheet.name()
  let (mine, theirs) = edits.logs(writer)
  // 記録を変える前に、書くセルの記録を控える（人が元に戻すときに書き戻す）。元に戻すのは画面（人）だけなので、
  // エージェントの書き込みでは控えない（xcel set --cells の大きな書き込みのたびに、使わない控えを作らない）
  let records = match writer {
    Human(..) =>
      Some(
        edits.snapshot(
          [],
          keys=req.cells.map(w => @calc.CellKey::{ sheet: name, at: w.at, }),
        ),
      )
    Agent => None
  }
  // 書き戻したセル。元に戻す書き込みは、このセルの記録だけを書き込みの前に戻す
  let wrote_keys : Array[@calc.CellKey] = []
  let written : Array[@view.Written] = []
  let skipped : Array[(@core.CellRef, Skip)] = []
  // 表の見出しを書いて変わった列の名前。返事と event: change の renamed
  let renamed : Array[Renamed] = []
  let touched : @hashset.HashSet[@core.CellRef] = @hashset.HashSet([])
  for w in req.cells {
    let current = sheet.get(w.at)
    let before = human_entry(state, sheet, w.at)
    let recorded = human_recorded(state, sheet, w.at)
    if w.expect is Some(e) && e != before {
      skipped.push((w.at, NotExpected(now=before)))
      continue
    }
    // 中身の変わらない書き込み（空のセルを消す、F2 の後に Enter だけ）は、書かず、版も上げない。
    // 書式の番号を当てる書き込み（貼り付けの style_set と、範囲の移動の元に戻すが書式だけのセルを戻す style）は、
    // 値が同じでも書式が違えば書く
    let style_now = match current {
      Some(c) => c.style
      None => 0
    }
    let restyles = match w.style {
      Some(Set(n)) | Some(Restore(to=n, ..)) => n != style_now
      _ => false
    }
    // 元に戻すが種類だけの違う式を書き戻すときも書く（綴りが同じでも、ファイルに書く式が変わる）
    let rekinds = w.kind is Some(k) &&
      @view.kind_write_of_cell(current) != Some(k)
    if w.entry == before && !restyles && !rekinds {
      // 書かなくても、エージェントが同じ中身を書いたセルは人の変更の記録から外す（下の書くときと同じ決まり）。
      // WHY 人の同じ中身の書き込みではエージェントの記録を外さない: 人のそれは F2 の後の Enter のような、
      // 直すつもりの無い操作で、エージェントの変更を見たことにはならない
      if writer is Agent {
        theirs.cells.remove({ sheet: name, at: w.at, })
      }
      continue
    }
    // 結合の中の左上のほかのセルには、値も式も書かない（人に見えない値になる）。空にするのは受ける
    if sheet.merge_at(w.at) is Some(m) &&
      m.start != w.at &&
      w.entry != Value(Empty) {
      skipped.push((w.at, Merged(now=before, merge=m)))
      continue
    }
    // 配列数式の持ち主（左上）も書かない。Entry は配列の範囲を持てず、書くと普通の式に変わる（範囲の一部は calc が断る）
    if current is Some({ formula: Some({ kind: Array(_), .. }), .. }) {
      skipped.push((w.at, InArray(now=before, owner=w.at)))
      continue
    }
    let old_style = style_now
    let styles = state.book.styles
    let style = match w.style {
      // 組み込みにも numFmts にも無い番号は、書くと Excel が修復を求めうるので断る
      Some(Typed(spec)) if styles.check_num_fmt(spec)
        is Err(Unsupported(m) | Invalid(m)) => {
        skipped.push((w.at, Rejected(now=before, message="num_fmt: \{m}")))
        continue
      }
      // 書式を足せないブック（styles.xml が無い）では、形式を当てずに値だけを書く
      Some(Typed(_)) if !state.opened.can_add_formats() => old_style
      // Excel と同じく、形式が標準のセルにだけ、打った形の形式を当てる
      Some(Typed(spec)) =>
        match (styles.cell_formats.get(old_style), styles.num_fmt_id_of(spec)) {
          // 書式の文字は、numFmts に無ければここで足す（上で読めることを確かめた）
          (Some({ num_fmt_id: 0, .. }) | None, Ok(id)) =>
            styles.with_num_fmt(old_style, id)
          _ => old_style
        }
      // 後の書き込みが勝つ: 書いた後に書式が替わっていれば（POST /api/format など）、値も書式も戻さない
      Some(Restore(expect~, ..)) if expect != old_style => {
        skipped.push((w.at, StyleChanged(now=before, style_now=old_style)))
        continue
      }
      Some(Restore(to=n, ..)) =>
        if n >= 0 && n < styles.cell_formats.length() {
          n
        } else {
          skipped.push(
            (
              w.at,
              Rejected(
                now=before,
                message="style \{n} が書式の表に無い",
              ),
            ),
          )
          continue
        }
      Some(Set(n)) =>
        if n >= 0 && n < styles.cell_formats.length() {
          n
        } else {
          skipped.push(
            (
              w.at,
              Rejected(
                now=before,
                message="style_set \{n} が書式の表に無い",
              ),
            ),
          )
          continue
        }
      None => old_style
    }
    // 改行のある文字を打ったら、折り返しを当てる（⌥Enter で入れた改行が格子に見えるように）。打った形の書式（Typed）と同じく、
    // 書式を戻す書き込み（Restore、Set）では当てず、書式を足せないブック（styles.xml が無い）では値だけを書く
    // FIXME: Excel が Alt+Enter のセルに折り返しを当てることは、Microsoft の文書で確かめていない
    let style = match (w.entry, w.style) {
      (Value(Text(t)), None | Some(Typed(_))) if t.contains("\n") &&
        state.opened.can_add_formats() =>
        match styles.cell_formats.get(style) {
          Some({ wrap: true, .. }) => style
          _ =>
            styles
            .with_format(style, {
              num_fmt: None,
              bold: None,
              fill: None,
              horizontal: None,
              wrap: Some(true),
            })
            .unwrap_or(style)
        }
      _ => style
    }
    let cell : @core.Cell = match w.entry {
      // 元に戻すは、書く前の種類（kind）で書き戻す
      Formula(f) if w.kind is Some(Normal) =>
        @core.Cell::new(Empty, formula=@core.Formula::normal(f), style~)
      Formula(f) =>
        // Excel 365 と同じく、打った式は結果が配列なら範囲へこぼす
        @core.Cell::new(Empty, formula=@core.Formula::spill(f, w.at), style~)
      Value(v) => @core.Cell::new(v, style~)
    }
    // xlsx のメモは値と一緒に消さない（Excel は内容のクリアでもメモを残す）
    let cell = cell.with_note(sheet.get(w.at).bind(c => c.note))
    // 人が表の見出しを書くと、列の名前が変わり、名指す式の綴りがブック中で変わる。変わった式を記録するため、前の綴りを控える
    let header = header_column(sheet, w.at)
    let renaming = if header is Some(_) {
      Some(formula_texts(state.book))
    } else {
      None
    }
    match state.calc.set_cell(name, w.at, cell) {
      // 表の見出しのセルは、書いた値を列の名前にそろえて書く（空は Column1 など）。そろえた結果が今と同じなら、
      // 上の中身の変わらない書き込みと同じく、書かなかったことにする
      Ok(_) if human_entry(state, sheet, w.at) == before &&
        style == old_style &&
        !rekinds => ()
      Ok(report) => {
        state.note_stale(report)
        for k in report.changed {
          if k.sheet == name {
            touched.insert(k.at)
          }
        }
        touched.insert(w.at)
        wrote_keys.push({ sheet: name, at: w.at, })
        // 相手の記録から外す。値が同じでも外す（相手の書いた中身が残っているかでなく、最後に書いたのが誰かで決める）。
        // 書式だけを変えた貼り付け（style_set）は、書式の口と同じく自分の記録に入れない
        edits.wrote(
          writer,
          { sheet: name, at: w.at, },
          recorded,
          op=SetCells(styled=style != old_style),
          changed=human_entry(state, sheet, w.at) != before,
          version~,
        )
        // FIXME: 綴りが変わった式のセルは、書く前に分からないので控え（records）に入らない。元に戻しても、その記録は
        // 書き込みの前に戻らず、元に戻した書き込みの版になる（agent-guide に書いた）
        if renaming is Some(texts) {
          track_renamed(state.book, mine, texts, version~)
        }
        match (header, header_column(sheet, w.at)) {
          (Some(h), Some(now)) if h.name != now.name =>
            renamed.push({
              sheet: name,
              table: h.table,
              range: h.range,
              from: h.name,
              to: now.name,
            })
          _ => ()
        }
        written.push(@view.Written::{
          at: w.at,
          before,
          after: @view.entry_of_cell(sheet.get(w.at)),
          style_before: if style != old_style {
            Some(old_style)
          } else {
            None
          },
          style_after: if style != old_style {
            Some(style)
          } else {
            None
          },
          before_kind: recorded.kind().bind(k => k.to_write().to_option()),
        })
      }
      Err(PartOfArray(owner)) =>
        skipped.push((w.at, InArray(now=before, owner=owner.at)))
      // 番地とシートは確かめてあるので、ここに来るのはモデルが断ったときだけ（message はその理由）
      Err(e) =>
        skipped.push(
          (w.at, Rejected(now=before, message=calc_refusal_message(e))),
        )
    }
  }
  if !written.is_empty() {
    // 元に戻すのは画面（人）だけなので、人の書き込みだけを控える。
    // WHY エージェントの書き込みを控えない: 控えは KEPT_FOR_UNDO 件までで、エージェントが続けて書くと人の控えが押し出される
    if records is Some(records) {
      edits.keep_records(
        version,
        records,
        undoes=req.undoes,
        only=Some(wrote_keys),
        now=k => human_entry_of(state, k),
      )
    }
  }
  let bumped = match by {
    Admitted(fresh) => edits.version.bump_if(fresh, !written.is_empty())
    Within(_) => None
  }
  let touched : Array[@core.CellRef] = touched.iter().collect()
  touched.sort()
  let cells = touched.map(at => {
    let text = match @view.cell_view(state.book, sheet, at) {
      Some(v) => v.text
      None => ""
    }
    (at, text)
  })
  Ok({ sheet: name, written, skipped, cells, renamed, bumped, })
}

///|
/// 記録 log の、今の一覧に出すセル（pending_changes。シートの並び、行、列の順）。
fn pending_of(
  state : State,
  log : ChangeLog,
) -> Array[(@calc.CellKey, Tracked, @view.Entry)] {
  let sheets = state.book.sheets()
  let order = fn(key : @calc.CellKey) -> Int32? {
    sheets.search_by(s => s.name() == key.sheet)
  }
  pending_changes(log.cells, order, key => {
    human_entry_of(state, key).unwrap_or(Value(Empty))
  })
}

///|
/// エージェントの変更の一覧に出る書き込みの数（画面の帯のボタンの件数）。一覧に出るセル（pending_changes と同じ
/// 決まり。シートがあり、今の中身が before と違う）の版と、消した帯の版を、重ねずに数える（削除で意味の変わった式は、
/// 削除と同じ版で記録する）。書き込みの event のたびに数えるので、pending_of と違って並べない。
fn agent_writes(state : State, edits : Edits) -> Int32 {
  let versions : @hashset.HashSet[Int32] = HashSet([])
  for key, t in edits.agent.cells {
    if human_entry_of(state, key) is Some(now) && now != t.before.entry() {
      versions.insert(t.version)
    }
  }
  for r in edits.agent.removed {
    versions.insert(r.version)
  }
  versions.length()
}

///|
/// GET /api/changes（人の記録）と GET /api/agent-changes（エージェントの記録）の中身。clear なら返した後に記録を消す。
fn changes_json(
  state : State,
  edits : Edits,
  log : ChangeLog,
  clear : Bool,
) -> Json {
  let list = pending_of(state, log).map(c => {
    let (key, t, after) = c
    let sheet = state.book.sheet(key.sheet)
    let text = match sheet {
      Some(s) =>
        match @view.cell_view(state.book, s, key.at) {
          Some(v) => v.text
          None => ""
        }
      None => ""
    }
    // before と after を、セルの今の表示の形式で（日付のセルの数を日付で）見せる文字
    let shown = (e : @view.Entry) => {
      match sheet {
        Some(s) => @view.entry_shown(state.book, s, key.at, e)
        None => ""
      }
    }
    let j : Map[String, Json] = {
      "sheet": Json::string(key.sheet),
      "at": Json::string(key.at.to_a1()),
      "after": after.to_json(),
      "text": Json::string(text),
      "before_text": Json::string(shown(t.before.entry())),
      "after_text": Json::string(shown(after)),
      // 同じ版のセルは 1 回の書き込みで変わった
      "version": Json::number(t.version.to_double()),
    }
    // before と、式ならその種類（一覧から元に戻す人が、元の種類で書き戻す）。op と styled は、一覧から元に戻せるかを決める
    t.before.write_json(j)
    t.op.write_json(j)
    Json::object(j)
  })
  let removed = log.removed.map(r => r.to_json())
  if clear {
    log.clear()
  }
  {
    "version": Json::number(edits.version.now.to_double()),
    // 保存の要否をエージェントが判断できるよう、最後に保存した版も返す
    "saved_version": Json::number(edits.version.saved.to_double()),
    "changes": Json::array(list),
    "removed": Json::array(removed),
  }
}

///|
/// GET /api/cell の中身。数式バーに出す文字、書式の帯に出すセルの書式（@view.cell_format）、
/// セルに入力規則が掛かっていれば validation（@view.validation_json の形。選択肢の ▼ と、打った値を確かめるかに使う）、
/// HYPERLINK の式のセルなら link（評価した行き先の文字。開いてよいかは画面が @view.link_target で決める）、
/// Google の書き出しの包みの式なら google（@view.GoogleOriginal::to_json の形。数式バーに元の式を添える）。
fn cell_input_json(
  state : State,
  edits : Edits,
  sheet : @core.Sheet,
  at : @core.CellRef,
) -> Json {
  let o : Map[String, Json] = {
    "at": Json::string(at.to_a1()),
    "input": Json::string(@view.input_text(state.book, sheet.get(at))),
    // 画面の書式の帯が、打つ先のセルの今の書式として出す
    "format": @view.cell_format(state.book, sheet.get(at), state.colors).to_json(),
    "version": Json::number(edits.version.now.to_double()),
  }
  if validation_at_json(state, sheet, at) is Some(v) {
    o["validation"] = v
  }
  // xlsx のメモ。画面がセルの横に札で出す（読むだけ）
  if sheet.get(at) is Some({ note: Some(n), .. }) {
    o["note"] = @view.note_json(n)
  }
  // 画面が ⌘-クリックで開く行き先。HYPERLINK の式のセルにだけ付ける
  if state.calc.hyperlink_target(sheet.name(), at) is Some(link) {
    o["link"] = Json::string(link)
  }
  if sheet.get(at) is Some({ formula: Some(f), .. }) &&
    @view.google_original(f.text) is Some(g) {
    o["google"] = g.to_json()
  }
  Json::object(o)
}

///|
/// GET /api/range。範囲のセルの、人が打った形（Entry の JSON の欄）、表示の文字（text）、書式の番号（style）を行ごとに返す。
/// 画面のコピーが、クリップボードのタブ区切りの文字と、貼り付けで写す式と書式に使い、フィルが伸ばす元に使う。
/// 返事は `{"rows": [[{Entry の欄, "text", "style", "date"?}]]}`。date は表示の形式が日付のセルだけに true で付く。
/// セルの数は @view.cell_write_limit まで。
fn range_input_json(
  state : State,
  sheet : @core.Sheet,
  range : String,
) -> (Int32, Json) {
  guard @core.Range::parse(range.to_upper()) is Some(r) else {
    return (400, error_json("range に範囲（A1:C3 など）を渡す"))
  }
  let rows = r.end.row - r.start.row + 1
  let cols = r.end.col - r.start.col + 1
  guard rows.to_int64() * cols.to_int64() <= @view.cell_write_limit.to_int64() else {
    return (400, error_json("range は \{@view.cell_write_limit} セルまで"))
  }
  let out : Array[Json] = []
  for row in r.start.row..<=r.end.row {
    let line : Array[Json] = []
    for col in r.start.col..<=r.end.col {
      let at : @core.CellRef = { row, col, }
      let o = match human_entry(state, sheet, at).to_json() {
        Object(o) => o
        _ => Map([])
      }
      o["text"] = Json::string(
        @view.cell_view(state.book, sheet, at).map(v => v.text).unwrap_or(""),
      )
      let style = sheet.get(at).map(c => c.style).unwrap_or(0)
      o["style"] = Json::number(style.to_double())
      // 画面のフィルが、日付の数を 1 日ずつ伸ばすのに使う
      if state.book.styles.num_fmt_of(style) is Ok(nf) &&
        nf.temporal() is Some(DateValue) {
        o["date"] = true
      }
      line.push(Json::object(o))
    }
    out.push(Json::array(line))
  }
  (200, { "rows": Json::array(out) })
}

///|
/// GET /api/book の中身に、開いたファイルの絶対パス（--demo は null）と版を足す。
/// CLI は path を見て、渡されたブックを開いているサーバーかを確かめる。
fn book_reply(state : State, edits : Edits) -> Json {
  let o = state.book_fields()
  o["path"] = match state.opened.path() {
    Some(path) => Json::string(path)
    None => Json::null()
  }
  o["version"] = Json::number(edits.version.now.to_double())
  o["saved_version"] = Json::number(edits.version.saved.to_double())
  // 画面の帯の「エージェントの変更」の件数。後は版を上げる event の data で受ける
  o["agent_writes"] = Json::number(agent_writes(state, edits).to_double())
  // 画面と CLI は、打った日付をこの基準のシリアル値にする（@view.parse_entry の date_system）
  o["date1904"] = Json::boolean(state.book.date_system() is Date1904)
  // サーバーの今日（XCEL_TODAY が効く。1900 年基準の整数のシリアル値）。画面と CLI は、打った `1/5` のような
  // 年を省いた日付をこの年にする（@view.parse_input の today）
  o["today"] = Json::number(state.now.floor())
  // 書式の口（handle_format）が styles.xml の無さで断るかと同じ条件。画面は false なら書式の帯を押せなくする
  o["can_format"] = Json::boolean(state.opened.can_add_formats())
  Json::object(o)
}

///|
/// POST /api/save で書くもの（書く先の絶対パス, バイト列）。
/// --demo と、Book::save が書けない変更（シートの名前など）は 409 で断る。
fn save_bytes(state : State) -> Result[(String, Bytes), Refused] {
  match state.opened {
    Built(_) =>
      Err(
        refused(
          409, "--demo のブックはファイルが無いので保存できない",
        ),
      )
    File(path~, book~) => {
      let bytes = book.save(full_calc_on_load=state.stale) catch {
        e => return Err(refused(409, "保存できない: \{e}"))
      }
      Ok((path, bytes))
    }
  }
}

///|
/// POST /api/save の返事（状態の番号, 本文）。開いたファイルに上書きする。版と人の変更の記録は変えない。
/// 行と列の編集とシートの編集が xlsx に入ったので、コメントのディスクの名前と番地を今の名前と範囲に揃え、ファイルを書き直す。
async fn save_reply(
  state : State,
  edits : Edits,
  hub : CommentHub,
) -> (Int32, Json) {
  let (path, bytes) = match save_bytes(state) {
    Ok(p) => p
    Err(r) => return (r.status, error_json(r.message))
  }
  // 書くバイト列に入れた行の編集の数。書けたときだけ、ディスクの xlsx に入ったとみなす
  let saving = state.book.line_edits().length()
  let saving_sheets = state.book.sheet_edits().length()
  // 書くバイト列に入れた版。書くのを待つ間に別の書き込みが通っても、それはファイルに入っていないので、ここで控える
  let saving_version = edits.version.saving()
  match write_atomic(path, bytes) {
    Ok(_) => {
      state.saved_through(saving, saving_sheets, hub.comments)
      edits.version.saved_at(saving_version)
      hub.save(state.unsaved_edits()) catch {
        e =>
          return (
            500,
            error_json(
              "ブックは保存したが、コメントのファイルを書き直せない（\{e}）。コメントの番地がブックとずれている",
            ),
          )
      }
      (200, saved_json(path, saving_version.version, state.stale))
    }
    Err(ReadOnly) => (409, error_json(write_failure_text(path, ReadOnly)))
    Err(failure) => {
      let j = error_json(write_failure_text(path, failure))
      // エージェントが原因を追えるよう、OS の言い方は detail に残す（画面は error だけを出す）
      if (j, failure) is (Object(o), Denied(m) | Other(m)) {
        o["detail"] = Json::string(m)
      }
      (500, j)
    }
  }
}

///|
/// ファイルに書けなかったときの、人が読む断り。分けられた訳には直し方を書き、分けられなかった訳は OS の言い方をそのまま見せる。
fn write_failure_text(path : String, failure : WriteFailure) -> String {
  match failure {
    // 書いた中身はサーバーの中にだけあるので、開き直しは勧めない（保存していない変更が消える）
    ReadOnly =>
      "\{path} は読み取り専用。上書きしてよければ、ファイルの書き込みを許して（chmod u+w）から、もう一度保存する"
    Denied(_) =>
      "\{path} のフォルダに書く権限が無い。フォルダの書き込みを許してから、もう一度保存する"
    Other(m) => "\{path} に書けなかった（\{m}）"
  }
}

///|
/// ファイルに書けなかった訳。Denied と Other は OS の誤りの文を持つ。
enum WriteFailure {
  /// ファイル自体に書く権限が無い。フォルダが書ければ置き換えは通ってしまうので、書く前に見て断る
  ReadOnly
  /// 一時ファイルを書くか置き換えるかで、OS が権限で断った（EACCES、EPERM、EROFS）。ファイルは書けるので、フォルダの権限
  Denied(String)
  /// ほかの訳で OS が断った
  Other(String)
}

///|
/// OS の誤りを WriteFailure に分ける。EPERM と EROFS は Kind に無く Unknown に入るので、番号で見る。
fn write_failure_of(e : Error) -> WriteFailure {
  match e {
    @os_error.OsError(kind, raw_code~, ..) if kind == AccessDenied ||
      raw_code == EPERM ||
      raw_code == EROFS => Denied("\{e}")
    _ => Other("\{e}")
  }
}

///|
/// EPERM と EROFS の番号。macOS と Linux で同じ。
const EPERM : Int32 = 1

///|
const EROFS : Int32 = 30

///|
/// 同じフォルダの一時ファイルに書いてから置き換える。途中で失敗しても元のファイルは壊れず、一時ファイルも残さない。
/// 置き換えたファイルは、元のファイルの mode を引き継ぐ。
async fn write_atomic(
  path : String,
  bytes : Bytes,
) -> Result[Unit, WriteFailure] {
  if @fs.exists(path) && !@fs.can_write(path) {
    return Err(ReadOnly)
  }
  let mode = file_mode(path)
  let tmp = path + ".xcel-saving"
  try {
    @fs.write_binary(tmp, bytes)
    if mode is Some(m) {
      @fs.chmod(tmp, m)
    }
    @fs.rename(tmp, path)
  } catch {
    e => {
      @fs.remove(tmp, allow_missing=true) catch {
        _ => ()
      }
      return Err(write_failure_of(e))
    }
  }
  Ok(())
}

///|
/// path の権限の 12 bit（chmod に渡す形）。ファイルが無いか読めなければ None。
fn file_mode(path : String) -> Int32? {
  let utf8 = @utf8.encode(path)
  let c = Bytes::makei(utf8.length() + 1, i => {
    if i < utf8.length() {
      utf8[i]
    } else {
      b'\x00'
    }
  })
  let m = stat_mode(c)
  if m < 0 {
    None
  } else {
    Some(m)
  }
}

///|
#borrow(path)
extern "C" fn stat_mode(path : Bytes) -> Int32 = "xcel_file_mode"

///|
fn saved_json(path : String, version : Int32, full_calc_on_load : Bool) -> Json {
  {
    "saved": Json::string(path),
    "version": Json::number(version.to_double()),
    // 保存した版。画面は event: saved のこれで「保存していない」の印を消す
    "saved_version": Json::number(version.to_double()),
    "full_calc_on_load": Json::boolean(full_calc_on_load),
  }
}

///|
/// シートの名前をブックのシートの名前（大文字と小文字もブックの綴り）に揃えた restore。作るのは restore_on_book に限る（priv なので、型ではパッケージの中で作るのを止めていない）。
/// apply_restore はこの名前でシートごとにまとめ、keys は記録の控えの鍵を作る（apply_set が記録を書く鍵と同じ綴り）。
priv struct BookRestore(Array[(String, @view.CellWrite)])

///|
/// 記録の控えの鍵（シートはブックの綴り）。
fn BookRestore::keys(self : BookRestore) -> Array[@calc.CellKey] {
  self.0.map(p => @calc.CellKey::{ sheet: p.0, at: p.1.at, })
}

///|
/// 本文の restore の各項目のシートを、ブックのシートの名前に揃える。無いシートがあれば 404。
fn restore_on_book(
  state : State,
  restore : Array[(String, @view.CellWrite)],
) -> Result[BookRestore, Refused] {
  let out = []
  for p in restore {
    guard state.book.sheet(p.0) is Some(sheet) else {
      return Err(refused(404, "restore のシートが無い: " + p.0))
    }
    out.push((sheet.name(), p.1))
  }
  Ok(BookRestore(out))
}

///|
/// 本文の restore（POST /api/set の cells の形にシートを足したもの）を、シートごとに apply_set で書く。
/// 返すのはシートごとの結果で、Err はそのシートを丸ごと書けなかった理由（式が読めない、apply_set が断った）。
/// 範囲の移動と並べ替えの元に戻すが使う。within は、先に上げた元に戻す編集の版で、restore はこの版で記録し、
/// apply_set は版を上げない。
fn apply_restore(
  state : State,
  edits : Edits,
  restore : BookRestore,
  writer~ : Writer,
  within~ : @version.Bumped,
) -> Array[(String, Result[SetResult, String])] {
  let BookRestore(restore) = restore
  let sheets : Array[String] = []
  for p in restore {
    if !sheets.contains(p.0) {
      sheets.push(p.0)
    }
  }
  sheets.map(name => {
    let cells = restore.filter(p => p.0 == name).map(p => p.1)
    let body = @view.SetBody::{ sheet: name, cells, base: None, undoes: None, }
    // 項目をまたぐ検査（同じセルの重なり）は、本文を読むとき（@view.parse_restore）に済んでいる。件数の上限は見ない（理由は
    // parse_restore の WHY）
    let result = match normalize_formulas(body) {
      Err(m) => Err(m)
      Ok(req) =>
        apply_set(state, edits, req, writer~, Within(within)).map_err(r => {
          r.message
        })
    }
    (name, result)
  })
}

///|
/// 移動と並べ替えの返事の restored の（written, skipped）。どの項目にも sheet を足す。丸ごと書けなかったシートは
/// skipped に `{"sheet", "why": "invalid", "message"}` で入れる（セルの無い理由はこの 1 つだけなので、Skip に入れずここで組む）。
fn restored_lists(
  results : Array[(String, Result[SetResult, String])],
) -> (Array[Json], Array[Json]) {
  let written : Array[Json] = []
  let skipped : Array[Json] = []
  for p in results {
    let (name, result) = p
    match result {
      Ok(res) => {
        for w in res.written {
          let x = w.fields()
          x["sheet"] = Json::string(name)
          written.push(Json::object(x))
        }
        for k in res.skipped {
          let x = k.1.fields(k.0)
          x["sheet"] = Json::string(name)
          skipped.push(Json::object(x))
        }
      }
      Err(m) =>
        skipped.push({
          "sheet": Json::string(name),
          "why": "invalid",
          "message": Json::string(m),
        })
    }
  }
  (written, skipped)
}

///|
/// 番地のずれる編集。逆の編集（inverse）を当てると、番地が編集の前の並びに戻る。
/// restoring は、サーバーの控え（削除の deleted、移動の moved）で消えたものを書き戻す、元に戻す編集か。
/// 消えるものがある編集（削除と移動）の逆は、restoring のときだけ逆と見る。控えなしに同じ形の挿入や移動を打っても、
/// 消えた行や上書きされたセルは戻らず、前の版の base で書く本文が中身の違うセルに当たるため。
/// シートの編集は逆を持たない（名前を戻しても、#REF! にした式は戻らない）。並べ替えは何も消さないので restoring を
/// 見ない（いつも偽で持つ）。
#derive(Eq)
priv struct Shifting {
  edit : @core.BookEdit
  restoring : Bool
}

///|
/// 番地のずれる編集。restoring は、行の編集と範囲の移動でだけ持ち、並べ替えとシートの編集では偽に決める（逆を == で
/// 比べるので、意味の無い真で組むと、逆と見られなくなる）。
fn Shifting::of(edit : @core.BookEdit, restoring~ : Bool) -> Shifting {
  match edit {
    Lines(_, _) | Move(_) => { edit, restoring, }
    Sort(_) | Sheet(_) => { edit, restoring: false, }
  }
}

///|
/// 当てると番地がこの編集の前の並びに戻る編集。番地の逆は @core.BookEdit::inverse で、restoring だけをここで決める。
/// シートの名前は、サーバーが合わせた綴り（Sheet::name）で持つ。
fn Shifting::inverse(self : Shifting) -> Shifting? {
  let restoring = match self.edit {
    // シートの編集は、core が逆を持つもの（追加、名前の変更）も、サーバーでは逆と見ない
    Sheet(_) => return None
    // 挿入の逆（挿入した行を消す）は、控えなしの削除。挿入した行の中身は、元に戻せば消えるもの
    Lines(_, Insert(..)) => false
    Lines(_, Delete(..)) => true
    // 元に戻した移動の逆（やり直し）は、控えなしの移動
    Move(_) => !self.restoring
    Sort(_) => false
  }
  self.edit.inverse().map(edit => Shifting::of(edit, restoring~))
}

///|
/// 番地のずれる編集の控え。
priv struct Shift {
  version : Int32
  /// 編集の前の same_rows。この編集の逆を当てたら、same_rows に足し直す
  rows_before : Array[Int32]
  inverse : Shifting?
}

///|
/// 番地のずれる編集（行と列の編集、範囲の移動、並べ替え、シートの編集）を version で当てた。rows_version を上げ、
/// same_rows を [version] にする。今の並びを作った編集（same_rows の版）の逆なら、番地がその編集の前の並びに戻ったので、
/// その編集の前の same_rows も足す。元に戻した後に、その前の編集の元に戻す本文（base が前の版）を受けるための決まりで、
/// 編集の種類（削除、挿入、移動、並べ替え）を問わずここだけで決める。
fn Edits::shifted(self : Edits, version : Int32, edit : Shifting) -> Unit {
  let same = [version]
  for s in self.reverted(edit) {
    for v in s.rows_before {
      if !same.contains(v) {
        same.push(v)
      }
    }
  }
  self.shifts.push({
    version,
    rows_before: self.same_rows,
    inverse: edit.inverse(),
  })
  if self.shifts.length() > KEPT_FOR_UNDO {
    self.forgotten = self.shifts.remove(0).version
  }
  self.rows_version = version
  // same_layout は forgotten より前の版を引かない。残すと、挿入と元に戻すの往復のたびに伸び続ける
  self.same_rows = same.filter(v => v >= self.forgotten)
}

///|
/// edit が逆にする控え。今の並びを作った編集（same_rows の版）のうち、edit がその逆のもの。
fn Edits::reverted(self : Edits, edit : Shifting) -> Array[Shift] {
  self.shifts.filter(s => {
    s.inverse == Some(edit) && self.same_rows.contains(s.version)
  })
}

///|
/// edit を当てると、今の並びを作った編集の前の並びに戻るか（挿入した行をそのまま消す削除など）。
fn Edits::reverts(self : Edits, edit : Shifting) -> Bool {
  !self.reverted(edit).is_empty()
}

///|
/// 番地のずれる編集の返事（と event）に載せる same_rows。画面は、元に戻すの歩のうち、本文の並びの版がここにあるものを残す
/// （web の History::drop_stale_rows。Edits::admit と同じ決まり）。
fn Edits::same_rows_json(self : Edits) -> Json {
  Json::array(self.same_rows.map(v => Json::number(v.to_double())))
}

///|
/// 書き手が付けた読んだ版（base）を確かめ、受けるなら確かめた証（版を上げるのに要る）。今の版より新しい base は 400、
/// 読んだ後に番地のずれる編集があり、番地が読んだときと違う並びの base は 409。base が無ければ確かめることが無いので受ける。
/// 番地のずれる編集の後でも、それを元に戻して読んだときの並びに戻っていれば通す（Edits::same_layout）。
/// 409 にするのは、書き手が読み直せば通るため（版が新しすぎる 400 とは違う）。
/// WHY ブック全体の版で比べる: ほかのシートの式も、行を動かしたシートを指せば綴りが変わる。
/// WHY NOT シートごと: 式を書く書き込みは、書くシートと別のシートの番地を読んだ上で書くので、シートで分けても守れない
/// Version::admit を呼ぶのはここだけ（scripts/lint.sh の rule_admit）。
fn Edits::admit(self : Edits, base : Int32?) -> Result[@version.Fresh, Refused] {
  self.version
  .admit(base, same_layout=b => self.same_layout(b))
  .map_err(e => {
    match e {
      TooNew(base~, now~) =>
        refused(
          400,
          "base（\{base}）が今の版（\{now}）より新しい。読み直してから書く",
        )
      Shifted(base~) =>
        refused(
          409,
          "base（\{base}）の後に行か列の挿入か削除、範囲の移動、シートの編集があり（版 \{self.rows_version}）、番地がずれている。読み直してから書く",
        )
    }
  })
}

///|
/// 版 b のときの番地の並びが、今と同じか。b の並びは、b 以下で最後の番地のずれる編集の版（無ければ 0）で決まる。
/// 捨てた控えより前の版は、並びの版が分からないので偽（同じと言えない）。
fn Edits::same_layout(self : Edits, b : Int32) -> Bool {
  if b >= self.rows_version {
    return true
  }
  if b < self.forgotten {
    return false
  }
  let mut at = self.forgotten
  for s in self.shifts {
    if s.version > b {
      break
    }
    at = s.version
  }
  self.same_rows.contains(at)
}

///|
/// 版を上げた変更を開いている画面へ流す SSE の 1 つ（`event: <name>`）。data は返事に、書き手の client（Writer::client。CLI は ""）と、
/// 書いた後のエージェントの変更の書き込みの数（agent_writes。帯のボタンの件数で、一覧を読み直さずに済ませる）を
/// 足したもの。版を上げる event はどれもここで組む（画面がほかの書き手の変更を光らせるのに client を読むので、種類ごとに
/// 組むと足し漏れた種類だけ光らない）。
fn change_event(
  kind : @view.ChangeKind,
  reply : Json,
  writer : Writer,
  agent_writes~ : Int32,
) -> String {
  let data = match reply {
    Object(o) => o.copy()
    _ => Map([])
  }
  data["client"] = Json::string(writer.client())
  data["agent_writes"] = Json::number(agent_writes.to_double())
  @view.SseEvent::Changed(kind).frame(Json::object(data))
}

///|
/// 口が返した版の証 bumped が、今の版かを確かめる。画面は流れた版で読み直すので、流す前に版がさらに上がっていたら
/// （1 つの書き込みで 2 回上げた）、サーバーの誤りとして止める。broadcast_change と、口のテストの Outcome::parts が通す。
/// WHY 記録して流し続けずに止める: 版の数え違いを抱えたまま書き込みを受けると、base の比べと人の変更の記録が版を取り違え、
/// 後の書き込みを知らないうちに断るか通す。ほかのサーバーの誤り（set_style が断った、大きさの範囲が断られた）と同じく abort にする。
fn Edits::check_bumped(self : Edits, bumped : @version.Bumped) -> Unit {
  guard bumped.version == self.version.now else {
    abort(
      "口が返した版（\{bumped.version}）が今の版（\{self.version.now}）と違う",
    )
  }
}

///|
/// 版を上げた変更を開いている画面へ流す。版を上げる口はどれもここを通す（change_event の data に、今の
/// エージェントの書き込みの数を足すのはここだけ。口ごとに足すと、足し漏れた口の後だけ帯の件数が古いまま残る）。
/// bumped は、この変更で上げた版（Edits::check_bumped で確かめる）。
async fn State::broadcast_change(
  self : State,
  edits : Edits,
  bumped : @version.Bumped,
  kind : @view.ChangeKind,
  reply : Json,
  writer : Writer,
) -> Unit {
  edits.check_bumped(bumped)
  self.broadcast(
    change_event(kind, reply, writer, agent_writes=agent_writes(self, edits)),
  )
}

///|
/// 表の見出しのセルが名乗る列。
priv struct HeaderColumn {
  table : String
  /// 表の範囲
  range : @core.Range
  /// 列の名前
  name : String
}

///|
/// at が sheet の表の見出しの行のセルなら、その列。
fn header_column(sheet : @core.Sheet, at : @core.CellRef) -> HeaderColumn? {
  for t in sheet.tables() {
    if t.header_rows > 0 &&
      at.row == t.range.start.row &&
      at.col >= t.range.start.col &&
      at.col <= t.range.end.col {
      return t.columns
        .get(at.col - t.range.start.col)
        .map(c => { table: t.name, range: t.range, name: c.name, })
    }
  }
  None
}

///|
/// ブックの式のセルの綴り（ファイルの綴り）。表の見出しを書く前に控え、track_renamed で比べる。
/// WHY 全部を控える: 列の名前の変更で綴りの変わるセルを calc が返さない。見出しを書くのはまれなので、控える手間は問わない
fn formula_texts(book : @core.Workbook) -> Map[@calc.CellKey, String] {
  let out : Map[@calc.CellKey, String] = Map([])
  for s in book.sheets() {
    for p in s.content_cells() {
      if p.1.formula is Some(f) {
        out[{ sheet: s.name(), at: p.0, }] = f.text
      }
    }
  }
  out
}

///|
/// 表の見出しを書いて列の名前が変わり、綴りの変わった式を、書き手の記録 log に入れる。before は書く前の式。
/// WHY 削除で番地が詰まっただけの式（record_human_lines）と違って入れる: 名前の変更で変わるのはその列を名指す式だけで
/// 数が限られ、エージェントが覚えている綴り（Sales[売上]）は使えなくなる。詰まりは削除の下の式の全部に及び、
/// 番地の差は removed から求まる
fn track_renamed(
  book : @core.Workbook,
  log : ChangeLog,
  before : Map[@calc.CellKey, String],
  version~ : Int32,
) -> Unit {
  for key, text in before {
    match book.sheet(key.sheet).bind(s => s.get(key.at)) {
      Some({ formula: Some(f), .. } as cell) if f.text != text =>
        // 綴りだけが変わり、式の種類は書く前と同じ
        log.track(
          key,
          @view.RecordedEntry::respelled(text, Some(cell)),
          op=Rename,
          version~,
        )
      _ => ()
    }
  }
}
