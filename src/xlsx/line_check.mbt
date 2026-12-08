///|
/// 行と列の編集を当てる前の確かめ。保存で書き戻せない編集（ずらせない部品、外の部品からの参照、固定の窓）を、編集の前に断る。

///|
/// 行の編集を書き戻せないシートの部品を断る。moving は行を動かすシートか、edited は行を動かすシートの名前。
/// 保存（part_edits）と、編集の前の確かめ（Book::check_line_edit）が同じ決まりで断るよう、ここに寄せる。
/// - 行を動かすシートの、セルの位置を持つのにずらさない子（WorksheetChild::movable が偽）
/// - データテーブル（`<f t="dataTable">` の r1、r2 をずらさない）と、色のスケールなどの式の閾値（`<cfvo type="formula">`）
/// - 拡張（x14 の条件付き書式と入力規則、スパークライン）の範囲と式。ほかのシートの拡張も、編集したシートを指せば断る
/// ユーザー設定のビュー（`<customSheetViews>`）は、改ページと並べ替えの状態を持たないものだけを通す。
fn check_sheet_movable(
  part : String,
  src : Src,
  top : TopLevel,
  moving : Bool,
  cols : Bool,
  edited : Array[String],
) -> Unit raise XlsxError {
  // 写さずに探す。sheetData は部品のほとんど（実際のブックで約 19MB の String）で、写すと保存の山がその分高くなる
  let slice = (s : Span) => src.slice(s.start, s.end)
  for c in top.children {
    let kind = c.worksheet()
    // 列の改ページは列の位置を持ち、ずらさない。ユーザー設定のビューのオートフィルターの絞り込みは、列の番号（colId）を持つ
    if cols &&
      (
        kind == Some(ColBreaks) ||
        (
          kind == Some(CustomSheetViews) &&
          slice(c.span).contains("filterColumn")
        )
      ) {
      raise fail(
        part,
        "<\{c.name}> holds column positions that a column edit cannot move",
      )
    }
    // ユーザー設定のビューは通す。オートフィルターの範囲は part_edits がずらす。選んだセルと表示の左上
    // （selection、pane の topLeftCell）はずらさないが、ずれても表示の位置が変わるだけで、ブックの中身は食い違わない。
    // 改ページと並べ替えの状態を持てば断る
    if moving &&
      kind == Some(CustomSheetViews) &&
      !(slice(c.span).contains("Breaks") || slice(c.span).contains("sortState")) {
      continue
    }
    if moving && !(kind is Some(k) && k.movable()) {
      raise fail(
        part,
        "<\{c.name}> holds cell positions that a row or column edit cannot move",
      )
    }
    match kind {
      Some(SheetData) if moving && slice(c.span).contains("dataTable") =>
        raise fail(part, "a data table cannot be moved by a row or column edit")
      Some(ConditionalFormatting) if moving &&
        slice(c.span).contains("type=\"formula\"") =>
        raise fail(
          part, "a formula threshold of a color scale, data bar or icon set cannot be moved by a row or column edit",
        )
      Some(ExtLst) => {
        let text = slice(c.span)
        let refers = moving || edited.iter().any(n => mentions_sheet(text, n))
        if refers && (text.contains("sqref") || text.contains("xm:f")) {
          raise fail(
            part, "the extension list (x14 rules or sparklines) holds cell positions that a row or column edit cannot move",
          )
        }
      }
      _ => ()
    }
  }
}

///|
/// XML の文字が、式の参照の形（`名前!` か `'名前'!`）でシートを指すか。大文字小文字を区別しない。
/// 実体参照（`&apos;` など）を戻してから照らす。`Sheet1!` は `Sheet10!` に当たらず、前が名前の続きの文字なら当てない。
fn mentions_sheet(xml : String, name : String) -> Bool {
  let text = @xml.unescape_text(xml).to_lower()
  let lower = name.to_lower()
  let quoted = @formula.quoted_sheet_name(lower) + "!"
  if text.contains(quoted) {
    return true
  }
  let bare = (lower + "!").to_array()
  let chars = text.to_array()
  let name_char = (c : Char) => {
    (c >= 'a' && c <= 'z') ||
    (c >= '0' && c <= '9') ||
    c == '_' ||
    c == '.' ||
    c.to_int() > 0x7f
  }
  for at in 0..<(chars.length() - bare.length() + 1) {
    if at > 0 && name_char(chars[at - 1]) {
      continue
    }
    if (0).until(bare.length()).all(k => chars[at + k] == bare[k]) {
      return true
    }
  }
  false
}

///|
/// 行を動かすシートを指す、シートの外の部品（グラフ、ピボットのキャッシュ、表の計算列）を断る。
/// これらはシートの名前付きの参照を持つが、ずらさないので、書けば指す先が食い違う。
fn check_outside_refs(
  archive : Overlay,
  edits : Array[(String, @core.LineEdit)],
) -> Unit raise XlsxError {
  check_outside_names(archive, edits.map(e => e.0))
}

///|
/// シートの外の部品（グラフ、ピボットのキャッシュ、表の計算列）が、names のどれかのシートを指していれば断る。
fn check_outside_names(
  archive : Overlay,
  names : Array[String],
) -> Unit raise XlsxError {
  for name, _ in archive.base.index {
    guard name.has_prefix("xl/charts/") ||
      name.has_prefix("xl/pivotCache/") ||
      name.has_prefix("xl/tables/") else {
      continue
    }
    guard part_bytes(archive, name) is Some(bytes) else { continue }
    let text = @utf8.decode(@xml.strip_bom(bytes).1) catch { _ => continue }
    for n in names {
      if mentions_sheet(text, n) {
        raise fail(
          name, "a chart, pivot cache or table refers to a sheet whose rows were edited, or that was renamed or deleted",
        )
      }
    }
  }
}

///|
/// 行の編集を当てる前に、保存で断ることになる編集かを確かめる。断るなら XlsxError。
/// 編集はモデルに当てると元に戻せないので、編集を受ける口（サーバー）は、Calc::edit_lines の前にこれを呼ぶ。
/// 確かめるのは、編集するシートの部品（check_sheet_movable）、シートの外の部品（check_outside_refs）、
/// 固定した行を全部消す編集。ほかのシートの拡張が編集したシートを指すかは、保存のときに確かめる
/// （全部のシートの部品を読むことになるため）。
pub fn Book::check_line_edit(
  self : Book,
  sheet : String,
  edit : @core.LineEdit,
) -> Unit raise XlsxError {
  let wb = self.workbook
  guard wb.sheet_index(sheet) is Some(i) && wb.sheet_at(i) is Some(s) else {
    raise fail(self.parts.workbook, "no sheet \{sheet}")
  }
  // シートの編集の後は、今の位置と開いたときの部品の位置が違う。足したシートは部品が無く、保存で空の部品と比べるので
  // 部品の決まりを確かめない
  let history = sheet_history(self)
  guard history.origins[i] is Some(k) else {
    check_freeze(self.parts.workbook, s, edit)
    return
  }
  guard self.parts.sheets.get(k) is Some(Some(part)) else {
    raise fail(self.parts.workbook, "the sheet \{sheet} is a chart sheet")
  }
  // 部品と、部品の外の参照は、開いたときの名前で書かれている
  let name = self.parts.sheet_names[k].0
  let archive = Overlay::new(self.zip)
  let facts = self.part_facts(archive, part)
  let refused = match edit.axis() {
    Rows => facts.rows
    Cols => facts.cols
  }
  if refused is Some(e) {
    raise e
  }
  // 表、メモ、図は、開いたときからの編集を全部当てた位置で確かめる（見出しの行を消すかは、前の編集で動いた位置で決まる）
  let lines = moves_of(history.lines, name)
  if facts.placed is Ok(placed) {
    placed.check(part, name, [..lines, edit][:])
  }
  // シートの直下の並べ替えの状態はモデルに無いので、開いたときからの編集を当てた位置で、割る帯の編集を断る。
  // 全部が帯の中か、行か列の全体の編集なら、part_edits がずらす（オートフィルターの SplitsFilter は帯の中でも断る）。
  // FIXME: 割る帯の編集を保存（part_edits）でも断る。今はサーバーの全部の道がこの確かめを通るので起きないが、
  // 保存は割る編集を受けると sortState を元の位置のまま書く
  // 並べ替えの条件の範囲も見る（開いたときから sortState の範囲の外を指す条件もある）
  for opened in facts.sort_state_refs {
    if map_range(lines, opened) is Some(r) && !edit.covers(r) && edit.splits(r) {
      raise fail(part, "the edit splits the sort state \{r.to_a1()}")
    }
  }
  self.check_outside(archive, [name])
  check_freeze(part, s, edit)
  // 範囲の移動は当て直さない（比べで書く）ので、移動の後の行の編集は、保存で移動の前の位置に当て直す。
  // 移動の前の位置で断る編集（配列数式を割る、値を端の外へ押し出す）は、保存で初めて断ることになるので、ここで試す
  if wb.range_moves() > 0 {
    self.check_replayed(archive, part, name, history.lines, edit)
  }
}

///|
/// 開いたときの部品に、記録した行と列の編集（lines）を当て直したシート。lines は当てた編集で、ブックの記録の頭と同じ。
/// 断る理由になるセル（値か式のあるセル）だけを持つ。
priv struct ReplayedSheet {
  sheet : @core.Sheet
  lines : Array[(String, @core.LineEdit)]
}

///|
/// 範囲の移動の後の行か列の編集 edit を、開いたときの部品に記録した編集 history を当て直したシートで試す。
/// 当て直したシートは部品ごとに覚え、次は覚えた後に記録した編集だけを当てる。断らなければ edit も当てて覚える
/// （サーバーはこの後に編集を当てて記録する。当てなかったら、次の確かめで記録の頭が合わず、作り直す）。
/// WHY 覚える: 毎回作り直すと、部品の読み直し（実際のブックで約 65ms）と、開いてからの編集の全部の当て直しが
/// 編集のたびに要り、移動の後の列の削除が 100 回目で 5 秒を超えた。
/// WHY 値か式のあるセルだけ: Sheet::plan_lines が断るのは、配列数式かこぼれる式の範囲を割る、値か式のあるセルを
/// 挿入で端の外へ出す、セルの式が読めないか書き換えられない、条件付き書式か入力規則の式が書き換えられない、結合か
/// オートフィルターの範囲を割る、表の形が崩れるか表の式が読めない、ときだけ。セルで決まるのは前の 3 つで、どれも値か式の
/// あるセルだけを見る。値も式も無いセル（書式だけのセル。実際のブックで約 41 万）は断る理由にならない。
/// 結合とオートフィルターは写さない。保存は開いたときの位置を割っても断らず（replay_outside）、今の位置は今のモデルの
/// 確かめが見る。表は placed.check が確かめる。
fn Book::check_replayed(
  self : Book,
  archive : Overlay,
  part : String,
  name : String,
  history : Array[(String, @core.LineEdit)],
  edit : @core.LineEdit,
) -> Unit raise XlsxError {
  let kept = match self.facts.replayed.get(part) {
    Some(r) if r.lines.length() <= history.length() &&
      r.lines.iter().zip(history.iter()).all(p => p.0 == p.1) => r
    _ => {
      let orig = @core.Sheet::new(name)
      read_sheet(
        archive,
        part,
        orig,
        self.parts.strings,
        self.workbook.date_system(),
        self.parts.dynamic.cells,
        self.parts.value_errors,
        layout=SheetSource::new(),
      )
      |> ignore
      // 消すより写す方が速い（セルを 1 つずつ消すと、実際のブックで約 0.8 秒かかった）
      let sheet = @core.Sheet::new(name)
      for p in orig.content_cells() {
        if p.1.formula is Some(_) || p.1.value != Empty {
          sheet.set(p.0, p.1) |> ignore
        }
      }
      drop_cell_formulas(sheet)
      { sheet, lines: [], }
    }
  }
  let rest = history[kept.lines.length():].to_owned()
  replay(part, kept.sheet, { lines: rest, renames: [], })
  kept.lines.append(rest)
  self.facts.replayed[part] = kept
  replay(part, kept.sheet, { lines: [(name, edit)], renames: [], })
  kept.lines.push((name, edit))
}

///|
/// 行か列の削除が、元に戻す（同じ位置に足し直す）で戻せない形で、表、メモ、図、ハイパーリンク、シートの直下の並べ替えの
/// 状態を変えるなら、その理由。
/// これらは core のモデルに入れず、保存で開いたときの部品に記録した編集を当て直して書くので、消した行か列に
/// 掛かっていたもの（消えたメモとハイパーリンク、端に寄った図、縮んだ表）は、足し直しても元に戻らない。
/// 掛かるかで粗く決める（真ん中を消して足し直せば戻る図と表も、戻せないとする）。
/// 削除を受けるか（Book::check_line_edit）は別に確かめる。
pub fn Book::line_delete_loses(
  self : Book,
  sheet : String,
  edit : @core.LineEdit,
) -> String? {
  guard edit is Delete(axis~, at~, count~, ..) else { return None }
  let wb = self.workbook
  guard wb.sheet_index(sheet) is Some(i) else { return None }
  let history = sheet_history(self)
  // 足したシートは部品を持たない
  guard history.origins[i] is Some(k) &&
    self.parts.sheets.get(k) is Some(Some(part)) else {
    return None
  }
  let name = self.parts.sheet_names[k].0
  let lines_gone : @core.Range = match axis {
    Rows =>
      {
        start: { row: at, col: 0, },
        end: { row: at + count - 1, col: @core.MAX_COLS - 1, },
      }
    Cols =>
      {
        start: { row: 0, col: at, },
        end: { row: @core.MAX_ROWS - 1, col: at + count - 1, },
      }
  }
  // 帯の編集（セルの削除）は帯の中だけを消す
  let deleted = lines_gone.intersect(edit.below()).unwrap_or(lines_gone)
  // 画面の帯にそのまま出すので、日本語で書く
  let what = match axis {
    Rows => "消す行"
    Cols => "消す列"
  }
  let facts = self.part_facts(Overlay::new(self.zip), part) catch {
    e => return Some("シートの部品が読めない: \{e}")
  }
  let lines = moves_of(history.lines, name)
  if facts.placed is Ok(placed) &&
    placed.overlap(name, lines[:], deleted) is Some(m) {
    return Some(
      match m {
        Table(part~, ..) => "\{what}に表（\{part}）が掛かる"
        Note(at~, ..) => "\{what}に \{at.to_a1()} のメモがある"
        Drawing(at~, ..) => "\{what}に図（\{at.to_a1()}）が掛かる"
        StuckDrawing(..) =>
          "\{what}の近くに、位置を決められない図がある"
      },
    )
  }
  for r in facts.hyperlinks {
    // ハイパーリンクの ref は開いたときの番地。今の番地に動かしてから比べる
    let mut now : @core.Range? = Some(r)
    for e in lines {
      now = now.bind(x => e.range(x))
    }
    if now is Some(x) && x.overlaps(deleted) {
      return Some("\{what}に \{x.to_a1()} のハイパーリンクがある")
    }
  }
  // 並べ替えの状態は、消えた条件も、先頭の行を消して足し直したときの範囲も戻らない
  for r in facts.sort_state_refs {
    if map_range(lines, r) is Some(x) && x.overlaps(deleted) {
      return Some(
        "\{what}に並べ替えの状態（\{x.to_a1()}）が掛かる",
      )
    }
  }
  None
}

///|
/// 固定した行か列を全部消す編集を断る。
fn check_freeze(
  part : String,
  s : @core.Sheet,
  edit : @core.LineEdit,
) -> Unit raise XlsxError {
  // 帯の編集は固定を変えない
  if edit.across() is Whole && s.freeze() is Some(fz) {
    let frozen = match edit.axis() {
      Rows => fz.rows
      Cols => fz.cols
    }
    if frozen > 0 && edit.span(0, frozen - 1) is None {
      raise fail(
        part, "an edit that removes all frozen rows or columns is not supported",
      )
    }
  }
}
