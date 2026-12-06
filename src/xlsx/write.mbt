///|
/// xlsx のバイト列に書く。開いたときの部品を元にし、モデルで変わったセルの `<c>` だけを書き換える。
///
/// - 変わったかどうかは、元のシートの部品を読み直したセルと、今のモデルのセルを比べて決める
/// - 変わっていない `<c>`、行、部品は、元の文字（圧縮したバイト列）のまま写す。何も変えていなければ元と同じバイト列
/// - 式の文字が変わっていないセルは、元の `<f>` をそのまま写す（共有の式の si と ref も残る）
/// - 共有の式の基準のセルの式が変わったら、その組のほかのセルを、それぞれのセルの式に展開して書く
/// - 新しい文字は sharedStrings.xml の後ろに足し、新しい書式（cellXfs、fonts、fills、borders、numFmts、dxfs）は styles.xml の後ろに足す（足す先の要素が無ければ CT_Stylesheet の順の位置に作る）
/// - セルを変えたら、calcChain.xml（と関係、[Content_Types].xml の項目）を消す。Excel は開いたときに作り直す
/// - 行の情報は `<row>` の ht、customHeight、hidden、s、customFormat、outlineLevel、collapsed を、列の情報は `<cols>` の `<col>` の範囲、width、customWidth、hidden、style、outlineLevel、collapsed を、変わったものだけ書き直す（ほかの属性は元のまま）
/// - 結合が変われば `<mergeCells>` を書き直す（無ければ CT_Worksheet の順の位置に足す）
/// - シートの足し、名前の変更、削除は sheets.mbt が書く
/// - セルと足した書式、行の高さ、列の幅、結合、シートの編集のほか（シートの表示、行と列のほかの情報、条件付き書式、定義された名前、
///   元の書式とフォントと塗りの書き換え）は書けないので、モデルで変わっていれば断る
///
/// 元のセルを Book に写して持たず、保存のたびに全部のシートの部品を読み直す。写しはセルの数だけメモリを食い
/// （能力の確かめのブックで約 42 万セル）、保存は開くより少ないので、時間の方を払う。
///
/// 値は、呼ぶ側が計算した値を書く（src/calc の Calc::set_cell で、変えたセルと下流だけを計算する）。
/// full_calc_on_load を true にすると、workbook.xml の calcPr に fullCalcOnLoad="1" を立て、Excel が開いたときに
/// 全部を計算し直させる。下流に計算できなかった式が残ったときだけ立てる。保存された値を作った道具と
/// Excel の計算が違うブックで、変えていない式の値まで変わるため。
pub fn Book::save(
  self : Book,
  full_calc_on_load~ : Bool = false,
) -> Bytes raise XlsxError {
  let history = sheet_history(self)
  let edits = history.lines
  let names = check_unwritable(self, history)
  let archive = Overlay::new(self.zip)
  if !edits.is_empty() {
    check_outside_refs(archive, edits)
  }
  check_renamed_refs(archive, self, history)
  let strings = StringTable::new(self.parts)
  let dynamic = DynamicPlan::new(self.parts.dynamic)
  let mut changed = false
  // 当て直した名前の定義が開いたときと違えば書く
  if names.map(p => p.1) != self.parts.defined_names {
    save_defined_names(
      archive,
      self.parts.workbook,
      self.parts.defined_names,
      names,
    )
    changed = true
  }
  // シートの部品の足し外しは、シートごとの保存より先にする（足したシートの部品を save_sheet が読む）
  let parts = if history.edited {
    changed = true
    save_sheet_list(archive, self, history)
  } else {
    self.parts.sheets
  }
  let replay : Replay = { lines: edits, renames: history.renames, }
  for i, cur in self.workbook.sheets() {
    guard parts.get(i) is Some(Some(part)) else { continue }
    // 足したシートは空の部品と比べる。元のシートの行の編集とシートの編集を当てない（同じ名前の元のシートを消したか
    // 名前を変えた後に足しても、その編集を拾わないため）
    let (origin_name, replay) = match history.origins[i] {
      Some(k) => (self.parts.sheet_names[k].0, replay)
      None => (cur.name(), { lines: [], renames: [], })
    }
    if save_sheet(
        archive, part, cur, origin_name, self, strings, dynamic, replay,
      ) {
      changed = true
    }
  }
  save_styles(archive, self.parts, self.workbook.styles)
  // セルを書き換えると共有文字列を指すセルの数（count）が変わるので、保存した後のシートの部品で数え直す
  if changed || strings.added.length() > 0 {
    save_shared_strings(archive, self.parts, strings, parts.filter_map(p => p))
  }
  save_dynamic_meta(archive, self.parts.workbook, self.parts.dynamic, dynamic)
  if changed {
    remove_calc_chain(archive, self.parts.workbook)
  }
  if full_calc_on_load {
    set_full_calc_on_load(archive, self.parts.workbook)
  }
  archive.to_bytes()
}

///|
/// ブックの、シートの部品の外で書けない変更を断る。書くべき定義された名前（開いたときの名前に行の編集を当て直したもの）を返す。
fn check_unwritable(
  book : Book,
  history : SheetHistory,
) -> Array[(Int32, @core.DefinedName)] raise XlsxError {
  let wb = book.workbook
  let part = book.parts.workbook
  // 名前はシートの編集で書くので、表示の状態だけを比べる（足したシートは見える）
  let visibility = history.origins.map(o => {
    match o {
      Some(k) => book.parts.sheet_names[k].1
      None => @core.SheetVisibility::Visible
    }
  })
  // シートの名前は Workbook::apply_sheet_edit で変えたものだけを書ける
  guard wb.sheets().map(s => s.name()) == history.names else {
    raise fail(
      part, "adding, removing or renaming sheets without Workbook::apply_sheet_edit is not supported",
    )
  }
  guard wb.sheets().map(s => s.visibility()) == visibility else {
    raise fail(part, "hiding or showing sheets is not supported")
  }
  let replayed = names_after(book, history)
  // 名前の足し外しと付け替えは書けない。式は、記録しない編集（範囲の移動）でも書き換わるので、今のモデルの式を書く
  let model_names = wb.defined_names()
  let same_names = model_names.length() == replayed.length() &&
    (0)
    .until(model_names.length())
    .all(k => {
      let (d, r) = (model_names[k], replayed[k].1)
      d.name == r.name && d.local_sheet == r.local_sheet && d.hidden == r.hidden
    })
  guard same_names else {
    raise fail(part, "changing defined names is not supported")
  }
  let names = replayed.mapi((k, p) => (p.0, model_names[k]))
  let styles = wb.styles
  let n = book.parts.cell_formats.length()
  guard styles.cell_formats.length() >= n &&
    styles.cell_formats[:n] == book.parts.cell_formats[:] else {
    raise fail("", "changing existing cell formats is not supported")
  }
  let fonts = book.parts.fonts
  guard styles.fonts.length() >= fonts.length() &&
    styles.fonts[:fonts.length()] == fonts[:] else {
    raise fail("", "changing existing fonts is not supported")
  }
  let fills = book.parts.fills
  guard styles.fills.length() >= fills.length() &&
    styles.fills[:fills.length()] == fills[:] else {
    raise fail("", "changing existing fills is not supported")
  }
  let borders = book.parts.borders
  guard styles.borders.length() >= borders.length() &&
    styles.borders[:borders.length()] == borders[:] else {
    raise fail("", "changing existing borders is not supported")
  }
  let dxfs = book.parts.dxfs
  guard styles.dxfs.length() >= dxfs.length() &&
    styles.dxfs[:dxfs.length()] == dxfs[:] else {
    raise fail(
      "", "changing existing conditional formats (dxf) is not supported",
    )
  }
  let fmts = styles.custom_num_fmts()
  for f in book.parts.num_fmts {
    guard fmts.contains(f) else {
      raise fail("", "changing existing number formats is not supported")
    }
  }
  names
}

///|
/// シートの、セルの外のモデルが元と同じかを確かめる。違えば断る。
fn check_sheet_unchanged(
  part : String,
  orig : @core.Sheet,
  cur : @core.Sheet,
) -> Unit raise XlsxError {
  // 行と列の情報、結合、オートフィルター、規則は書ける（sheet_data_edits、cols_rewrite、merges_rewrite、filter.mbt、rules_write.mbt）ので、ここでは比べない
  let same = orig.freeze() == cur.freeze() &&
    orig.default_row_height() == cur.default_row_height() &&
    orig.default_col_width() == cur.default_col_width()
  guard same else {
    raise fail(
      part, "only cells, row and column information, merges and rules can be saved; views and default sizes are not written",
    )
  }
}

///|
/// シートの表のどれかの列の名前が、開いたときと違うか（見出しのセルを書き換えた）。
/// 開いたときに無かった表は、列の名前を書く部品が無いので違うとする。
fn Book::tables_renamed(self : Book, sheet : @core.Sheet) -> Bool {
  sheet
  .tables()
  .iter()
  .any(t => {
    let names = t.columns.map(c => c.name)
    !self.parts.tables
    .values()
    .any(o => o.name == t.name && o.columns.map(c => c.name) == names)
  })
}

///|
/// 1 枚のシートを書き戻す。書き換えるものが無ければ部品に触れず false。
/// 行の編集かシートの名前の変更か削除があれば、開いたときの部品に同じ編集を当て直してから比べる（lines.mbt）。
/// origin_name は開いたときのシートの名前（足したシートは今の名前）。
/// FIXME: 保存の peak の残り約 18MB は B1（書く側を流す）と B2（読む側を流す）で減らせる。案は PM と相談済み、保留。
/// 実際のブック（シートの部品 9.6MB）でセルを 1 つ変えた保存は、開いた後の 32.1MB に、元の部品の展開 9.1MB と書き換えた部品
/// 9.2MB が乗って 50.7MB（2026-12-06、open-bench の save の段）。B1 は、書き換えた部品を「元の部品 + 編集の列」のまま持ち、
/// 塊で zip に流す。B2 は、元の部品も塊で読み、書き戻しに要る範囲（sheetData の外の子、書き換える行）だけを残す。
/// 行がずれると全部の行の r を書き直す文字（約 17MB、2026-12-06 に scripts/edit-bench.sh で測った）も乗る。これは書き出しながら直せる
fn save_sheet(
  archive : Overlay,
  part : String,
  cur : @core.Sheet,
  origin_name : String,
  book : Book,
  strings : StringTable,
  dynamic : DynamicPlan,
  edits : Replay,
) -> Bool raise XlsxError {
  let layout = SheetLayout::new()
  // 元の部品の式は開いたときのシートの名前で書かれているので、当て直しは開いたときの名前で行う
  let orig = @core.Sheet::new(origin_name)
  let shared = read_sheet(
    archive,
    part,
    orig,
    book.parts.strings,
    book.workbook.date_system(),
    book.parts.dynamic.cells,
    layout~,
  )
  let moves = moves_of(edits.lines, origin_name)
  // 列を動かすか（どれかのセルの列が変わるか）は、編集を当て直す前のセルで決める
  let col_moves = cols_moving(orig, moves)
  // セルの差分の元。行の編集があれば、行だけを動かした写し（orig は下で編集を当て直すので、同じものを使わない）
  let base = if edits.is_empty() { orig } else { moved_copy(orig, moves) }
  let all : Array[(Int32, Int32, String)] = []
  if !edits.is_empty() {
    let before : SheetBefore = {
      merges: orig.merges(),
      freeze: orig.freeze(),
      auto_filter: orig.auto_filter(),
    }
    // orig を、当て直した後のシートにする（セルの外の比べと書き直しに使う）。セルの比べは base で済んでいる
    // 表、メモ、図の部品は、シートの部品より先に書く（断るなら何も書かない保存の途中でも、Overlay は捨てられる）
    match book.part_facts(archive, part).placed {
      Ok(placed) =>
        save_placed(archive, part, origin_name, placed, moves, cur.tables())
      Err(e) => if !moves.is_empty() || book.tables_renamed(cur) { raise e }
    }
    drop_cell_formulas(orig)
    replay(part, orig, edits)
    all.append(
      part_edits(
        archive,
        part,
        layout.src,
        orig,
        before,
        edits,
        moves,
        layout.prefix,
      ),
    )
  }
  // 行と列の編集が無くても、見出しのセルを書き換えた表は列の名前（tableColumn@name）を書き直す。
  // 名前が部品と同じなら save_table は部品に触れない
  if edits.is_empty() && !cur.tables().is_empty() {
    match book.part_facts(archive, part).placed {
      Ok(placed) =>
        save_placed(archive, part, origin_name, placed, [], cur.tables())
      // 部品が読めなくても、列の名前が変わっていなければ書くものが無い
      Err(e) => if book.tables_renamed(cur) { raise e }
    }
  }
  check_sheet_unchanged(part, orig, cur)
  if orig.columns() != cur.columns() {
    cols_rewrite(part, layout, all, cur.columns())
  }
  if orig.merges() != cur.merges() {
    merges_rewrite(part, layout, all, cur.merges())
  }
  if orig.auto_filter() != cur.auto_filter() {
    auto_filter_rewrite(part, layout, all, cur.auto_filter())
  }
  if orig.conditional_formats() != cur.conditional_formats() {
    cf_rewrite(
      part,
      layout,
      all,
      orig.conditional_formats(),
      cur.conditional_formats(),
    )
  }
  if orig.validations() != cur.validations() {
    validations_rewrite(
      part,
      layout,
      all,
      orig.validations(),
      cur.validations(),
    )
  }
  let removed = if moves.is_empty() { [] } else { move_layout(layout, moves) }
  layout.col_moves.append(col_moves)
  let plan = shared_plan(part, layout, shared, base, cur, moves)
  let cells = changed_cells(base, cur, plan)
  // 行の情報が変わった行（挿入した行に上の行の書式を写したもの、高さを替えた行）。情報が無くなった行も入れる
  let info_rows = cur
    .rows_with_info()
    .filter(p => base.row_info(p.0) != Some(p.1))
    .map(p => p.0)
  for p in base.rows_with_info() {
    if cur.row_info(p.0) is None {
      info_rows.push(p.0)
    }
  }
  // 部品の中の行かセルの列が実際に動いたか（編集が全部の行と列より外なら動かない）
  let shifted = !removed.is_empty() ||
    layout.rows.iter().any(rs => rs.row != rs.from) ||
    !layout.col_moves.is_empty()
  if !cells.is_empty() || !info_rows.is_empty() || shifted {
    all.append(
      sheet_data_edits(
        part,
        layout,
        base,
        cur,
        cells,
        plan,
        strings,
        dynamic,
        removed~,
        info_rows~,
        moved=shifted,
      ),
    )
  }
  if all.is_empty() {
    return false
  }
  // 始まりが同じ編集（行を足す (始まり, 始まり) と、その行の書き直し (始まり, 終わり)）の順を決めるため、
  // 終わりも比べる。sort_by_key は安定でない
  all.sort_by((x, y) => {
    if x.0 != y.0 {
      x.0.compare(y.0)
    } else {
      x.1.compare(y.1)
    }
  })
  // 書き換えが元と同じ文字なら、部品に触れない
  let src = layout.src
  if all.iter().all(e => src.slice(e.0, e.1) == e.2) {
    return false
  }
  archive.replace(part, edited_utf8(src, all, layout.bom))
  true
}

///|
/// 元の部品の式と今の式が、ファイルに書いて同じ意味か。種類が同じで、綴りが同じか、`_xlfn.` などの接頭辞を外した綴り
/// （@formula.display_formula）が同じなら同じと見る。
/// WHY: 元に戻すは式を画面の綴りで送り、サーバーはファイルの綴りに直すときに接頭辞を付け直す。接頭辞を付けずに書かれた
/// ファイルの式（`TEXTJOIN(`）は、戻すと `_xlfn.TEXTJOIN(` になり、綴りで比べると変わったセルになって、共有の式の組ごと
/// 書き直していた。同じと見たセルは元の `<f>` を写すので、元の書き方より悪くはならない。
fn same_formula(a : @core.Formula?, b : @core.Formula?) -> Bool {
  match (a, b) {
    (Some(x), Some(y)) =>
      x == y ||
      (
        x.kind == y.kind &&
        @formula.display_formula(x.text) == @formula.display_formula(y.text)
      )
    (None, None) => true
    _ => false
  }
}

///|
/// 元のセルと今のセルが、ファイルに書いて同じか。式は same_formula で比べる。
fn same_cell(a : @core.Cell?, b : @core.Cell) -> Bool {
  match a {
    Some(x) =>
      x == b ||
      (
        x.value == b.value &&
        x.style == b.style &&
        x.phonetic == b.phonetic &&
        same_formula(x.formula, b.formula)
      )
    None => false
  }
}

///|
/// 元と今で違うセル（行、列の順）。共有の式の組を展開するセル（plan.forced）と、
/// 組の `<f>` を書き直すセル（plan.fixed）も、書き直すセルに入れる。
fn changed_cells(
  orig : @core.Sheet,
  cur : @core.Sheet,
  plan : SharedPlan,
) -> Array[@core.CellRef] {
  let set : Map[@core.CellRef, Bool] = Map([])
  for p in cur.cells() {
    if !same_cell(orig.get(p.0), p.1) {
      set.set(p.0, true)
    }
  }
  for p in orig.cells() {
    if cur.get(p.0) is None {
      set.set(p.0, true)
    }
  }
  for at, _ in plan.forced {
    set.set(at, true)
  }
  for at, _ in plan.fixed {
    set.set(at, true)
  }
  let cells = set.keys().collect()
  cells.sort_by((a, b) => {
    if a.row != b.row {
      a.row.compare(b.row)
    } else {
      a.col.compare(b.col)
    }
  })
  cells
}

///|
/// sheetData の中の、変わったセルを持つ行を書き換え、無かった行を行の番号の順の位置に足す編集。
/// セルが `<dimension>` の範囲の外に出たら、範囲を広げる。
/// 行を動かしたとき（moved）は、消えた行（removed）を除き、動いた行の r を書き直し、行の情報だけを持つ
/// 新しい行（info_rows）を足し、`<dimension>` を今の範囲に書き直す。
fn sheet_data_edits(
  part : String,
  layout : SheetLayout,
  orig : @core.Sheet,
  cur : @core.Sheet,
  cells : Array[@core.CellRef],
  plan : SharedPlan,
  strings : StringTable,
  dynamic : DynamicPlan,
  removed~ : Array[Span],
  info_rows~ : Array[Int32],
  moved~ : Bool,
) -> Array[(Int32, Int32, String)] raise XlsxError {
  guard layout.data is Some(data) else { raise fail(part, "no sheetData") }
  // 行ごとの、変わったセルの列（小さい順）。行の情報だけが変わった行は、列が空
  let by_row : Map[Int32, Array[Int32]] = Map([])
  for at in cells {
    match by_row.get(at.row) {
      Some(cols) => cols.push(at.col)
      None => by_row[at.row] = [at.col]
    }
  }
  for r in info_rows {
    if !by_row.contains(r) {
      by_row[r] = []
    }
  }
  let rows : Array[(Int32, Array[Int32])] = by_row
    .iter()
    .map(p => (p.0, p.1))
    .collect()
  rows.sort_by_key(p => p.0)
  let w : CellWriter = { part, layout, orig, cur, plan, strings, dynamic, }
  let edits : Array[(Int32, Int32, String)] = []
  let dim = if moved {
    dimension_reset(part, layout, cur)
  } else {
    dimension_edit(part, layout, cur)
  }
  if dim is Some(e) {
    edits.push(e)
  }
  for s in removed {
    edits.push((s.start, s.end, ""))
  }
  let mut k = 0
  for rs in layout.rows {
    let before = StringBuilder()
    while k < rows.length() && rows[k].0 < rs.row {
      before.write_string(w.new_row(rows[k].0, rows[k].1))
      k += 1
    }
    if before.to_string() != "" {
      edits.push((rs.span.start, rs.span.start, before.to_string()))
    }
    if k < rows.length() && rows[k].0 == rs.row {
      edits.push((rs.span.start, rs.span.end, w.row(rs, rows[k].1)))
      k += 1
    } else if rs.row != rs.from || !layout.col_moves.is_empty() {
      edits.push((rs.span.start, rs.span.end, w.row(rs, [])))
    }
  }
  let tail = StringBuilder()
  while k < rows.length() {
    tail.write_string(w.new_row(rows[k].0, rows[k].1))
    k += 1
  }
  if tail.to_string() != "" {
    match data.close {
      Some(close) => edits.push((close, close, tail.to_string()))
      None => {
        // `<sheetData/>` を開いて閉じる形にする
        let (open, close) = open_close(layout.slice(data.start, data.tag_end))
        edits.push((data.start, data.end, open + tail.to_string() + close))
      }
    }
  }
  edits
}

///|
/// `<dimension ref>` の範囲の外にセルがあれば、範囲を広げる編集。範囲の中なら None（元の文字のまま）。
fn dimension_edit(
  part : String,
  layout : SheetLayout,
  cur : @core.Sheet,
) -> (Int32, Int32, String)? raise XlsxError {
  guard layout.dimension is Some(d) && cur.used_range() is Some(used) else {
    return None
  }
  let tag = layout.slice(d.start, d.tag_end)
  let r = layout.src.sub(d.start, d.tag_end).reader()
  guard (r.next() catch { _ => None }) is Some(StartTag(t)) else { return None }
  let old = raw_attr(t, b"ref").bind(v => @core.Range::parse(v))
  guard old is Some(old) else { return None }
  if old.contains(used.start) && old.contains(used.end) {
    return None
  }
  let min = (a : Int32, b : Int32) => if a < b { a } else { b }
  let max = (a : Int32, b : Int32) => if a > b { a } else { b }
  let grown : @core.Range = {
    start: {
      row: min(old.start.row, used.start.row),
      col: min(old.start.col, used.start.col),
    },
    end: {
      row: max(old.end.row, used.end.row),
      col: max(old.end.col, used.end.col),
    },
  }
  Some(
    (d.start, d.tag_end, start_tag(part, tag, [("ref", Some(grown.to_a1()))])),
  )
}

///|
/// 開始タグの属性を書き換える（@xml.edit_start_tag）。
fn start_tag(
  part : String,
  tag : String,
  edits : Array[(String, String?)],
) -> String raise XlsxError {
  @xml.edit_start_tag(tag, edits) catch {
    e => raise fail(part, "cannot edit a start tag: \{e}")
  }
}

///|
/// 空の要素のタグ（`<x a="1"/>`）を、開始タグと終了タグ（`<x a="1">` と `</x>`）にする。
/// 開始タグ（`<x>`）を渡すと、そのまま返す。
fn open_close(tag : String) -> (String, String) {
  let chars = tag.to_array()
  let mut end = 1
  while end < chars.length() && !" \t\r\n/>".contains_char(chars[end]) {
    end += 1
  }
  let name = String::from_array(chars[1:end])
  let open = if tag.has_suffix("/>") {
    String::from_array(chars[:chars.length() - 2]).trim_end().to_owned() + ">"
  } else {
    tag
  }
  (open, "</" + name + ">")
}

///|
/// 開始タグ（`<x a="1">`）を、空の要素のタグ（`<x a="1"/>`）にする。空の要素のタグはそのまま返す。
fn as_empty(tag : String) -> String {
  if tag.has_suffix("/>") {
    tag
  } else {
    tag.unsafe_substring(start=0, end=tag.length() - 1) + "/>"
  }
}

///|
/// 元の文字に、(始まり, 終わり, 置く文字) の編集を当てる。編集は文書の順に並び、重ならない。
fn apply_edits(src : Src, edits : Array[(Int32, Int32, String)]) -> String {
  let buf = StringBuilder(capacity=src.length())
  let mut pos = 0
  for e in edits {
    let (start, end, text) = e
    buf.write_string(src.slice(pos, start))
    buf.write_string(text)
    pos = end
  }
  buf.write_string(src.slice(pos, src.length()))
  buf.to_string()
}

///|
/// apply_edits を当てた文字を、UTF-8 のバイト列で作る（bom なら頭に BOM を付ける）。
/// WHY: シートの部品は大きい（実際のブックで 9.6MB）。当てた文字を String（UTF-16 で 2 倍）に組んでから UTF-8 に
/// 直すと、組む途中と写しと直した後が同時に残り、保存の RSS の山を押し上げる。元のバイト列は写さずに範囲で読む
fn edited_utf8(
  src : Src,
  edits : Array[(Int32, Int32, String)],
  bom : Bool,
) -> Bytes {
  // WHY 大きさを先に数えて配列を 1 つだけ取る: Buffer に書いて to_bytes すると、伸ばす途中の配列と写しが
  // 部品の大きさだけ並ぶ。実際のブック（9.6MB の部品）で保存の footprint の山が約 9MB 高かった（2026-12-06）
  let texts = edits.map(e => @utf8.encode(e.2))
  let mut size = src.length() + (if bom { 3 } else { 0 })
  for i, e in edits {
    size += texts[i].length() - (e.1 - e.0)
  }
  let out = FixedArray::make(size, b'\x00')
  let mut at = 0
  if bom {
    out.blit_from_bytesview(0, b"\xEF\xBB\xBF")
    at = 3
  }
  let mut pos = 0
  for i, e in edits {
    let (start, end, _) = e
    out.blit_from_bytesview(at, src.bytes[pos:start])
    at += start - pos
    out.blit_from_bytesview(at, texts[i])
    at += texts[i].length()
    pos = end
  }
  out.blit_from_bytesview(at, src.bytes[pos:])
  out.unsafe_reinterpret_as_bytes()
}

///|
/// 行と `<c>` を書くのに要るもの。
priv struct CellWriter {
  part : String
  layout : SheetLayout
  orig : @core.Sheet
  cur : @core.Sheet
  plan : SharedPlan
  strings : StringTable
  dynamic : DynamicPlan
}

///|
/// 元に無かった行。
fn CellWriter::new_row(
  self : CellWriter,
  row : Int32,
  cols : Array[Int32],
) -> String raise XlsxError {
  let buf = StringBuilder()
  for col in cols {
    buf.write_string(self.cell({ row, col, }, None))
  }
  let p = self.layout.prefix
  let attrs = row_attrs(row, self.cur.row_info(row))
  if buf.to_string() == "" {
    return if self.cur.row_info(row) is Some(_) {
      "<\{p}row\{attrs}/>"
    } else {
      ""
    }
  }
  "<\{p}row\{attrs}>" + buf.to_string() + "</\{p}row>"
}

///|
/// 元にあった行。変わったセルだけを書き換え、無かったセルを列の順の位置に足す。ほかの文字は元のまま。
/// r の無い `<c>` は、前のセルを消すか足すと列がずれるので、r を付けて写す。
/// セルを足した行は、行の spans（セルのある列の範囲の手がかり）が合わなくなるので外す。
fn CellWriter::row(
  self : CellWriter,
  rs : RowSpan,
  cols : Array[Int32],
) -> String raise XlsxError {
  let l = self.layout
  let cells = l.row_cells(self.part, rs)
  let added = cols
    .iter()
    .any(col => !cells.iter().any(c => c.to.map(t => t.col) == Some(col)))
  // 列を動かしたシートでは、どのセルの r も書き直す（列が変わったか、前のセルが消えて r の無いセルの列がずれる）
  let cols_moved = !l.col_moves.is_empty()
  let moved = rs.row != rs.from || cols_moved
  let tag = l.slice(rs.span.start, rs.span.tag_end)
  let line_edits : Array[(String, String?)] = []
  if added || cols_moved {
    line_edits.push(("spans", None))
  }
  if rs.row != rs.from {
    line_edits.push(("r", Some((rs.row + 1).to_string())))
  }
  let h = self.cur.row_height_kind(rs.row)
  if h != self.orig.row_height_kind(rs.row) {
    line_edits.push(("ht", h.map(h => number_text_plain(h.points()))))
    line_edits.push(
      (
        "customHeight",
        match h {
          Some(Custom(_)) => Some("1")
          _ => None
        },
      ),
    )
  }
  let hidden = self.cur.row_hidden(rs.row)
  if hidden != self.orig.row_hidden(rs.row) {
    line_edits.push(("hidden", if hidden { Some("1") } else { None }))
  }
  // 書式とグループ。行の削除を元に戻すと、足し直した行が上の行から写した書式とグループを、消した行のものに戻す
  let info = (i : @core.RowInfo?) => {
    match i {
      Some(i) => (i.style, i.outline_level, i.collapsed)
      None => (None, 0, false)
    }
  }
  let (style, level, collapsed) = info(self.cur.row_info(rs.row))
  let (orig_style, orig_level, orig_collapsed) = info(
    self.orig.row_info(rs.row),
  )
  if style != orig_style {
    line_edits.push(("s", style.map(n => n.to_string())))
    line_edits.push(("customFormat", style.map(_ => "1")))
  }
  if level != orig_level {
    line_edits.push(
      ("outlineLevel", if level > 0 { Some(level.to_string()) } else { None }),
    )
  }
  if collapsed != orig_collapsed {
    line_edits.push(("collapsed", if collapsed { Some("1") } else { None }))
  }
  let tag = if line_edits.is_empty() {
    tag
  } else {
    start_tag(self.part, tag, line_edits)
  }
  let (open, close) = match rs.span.close {
    Some(c) => (tag, l.slice(c, rs.span.end))
    None => open_close(tag)
  }
  let inner_end = rs.span.close.unwrap_or(rs.span.tag_end)
  let buf = StringBuilder()
  buf.write_string(open)
  let mut pos = rs.span.tag_end
  let mut j = 0
  for c in cells {
    guard c.to is Some(at) else {
      // 列の編集で消えたセル
      buf.write_string(l.slice(pos, c.span.start))
      pos = c.span.end
      continue
    }
    while j < cols.length() && cols[j] < at.col {
      buf.write_string(self.cell({ row: rs.row, col: cols[j], }, None))
      j += 1
    }
    buf.write_string(l.slice(pos, c.span.start))
    if j < cols.length() && cols[j] == at.col {
      buf.write_string(self.cell(at, Some(c)))
      j += 1
    } else if c.has_ref && !moved {
      buf.write_string(l.slice(c.span.start, c.span.end))
    } else {
      let tag = l.slice(c.span.start, c.span.tag_end)
      buf.write_string(start_tag(self.part, tag, [("r", Some(at.to_a1()))]))
      buf.write_string(l.slice(c.span.tag_end, c.span.end))
    }
    pos = c.span.end
  }
  buf.write_string(l.slice(pos, inner_end))
  while j < cols.length() {
    buf.write_string(self.cell({ row: rs.row, col: cols[j], }, None))
    j += 1
  }
  buf.write_string(close)
  buf.to_string()
}

///|
/// セルに書く式の決め方。
priv enum FormulaPlan {
  /// 元の `<f>` の文字を写す
  KeepRaw(String)
  /// モデルの式を書く
  Write(@core.Formula)
  /// 式を書かない
  NoFormula
}

///|
/// セルに書く式を決める。
/// モデルが式を持たないのに元に `<f>` があるセル（データテーブル、組の式をずらせなかった共有の式のセル）は、
/// 値を変えると `<f>` と値が食い違うので断る。書式だけを変えたなら元の `<f>` を写す。
fn CellWriter::plan_formula(
  self : CellWriter,
  at : @core.CellRef,
  cell : @core.Cell,
  span : CellSpan?,
) -> FormulaPlan raise XlsxError {
  let raw = match span {
    Some({ formula: Some(f), .. }) => Some(self.layout.slice(f.start, f.end))
    _ => None
  }
  if self.plan.fixed.get(at) is Some(f) {
    return KeepRaw(f)
  }
  let orig = self.orig.get(at)
  let same_formula = match orig {
    Some(o) => same_formula(o.formula, cell.formula)
    None => false
  }
  let forced = self.plan.forced
  match (raw, cell.formula) {
    // 元のモデルも式を持たないなら、読めなかった式で、展開できない。元が式を持っていれば、人が値で上書きしたセルで、
    // 下の (_, None) で値だけを書く
    (Some(_), None) if forced.contains(at) && same_formula =>
      raise fail(self.part, "cannot expand the shared formula at \{at.to_a1()}")
    (Some(raw), None) if same_formula =>
      if orig.map(o => o.value) == Some(cell.value) {
        KeepRaw(raw)
      } else {
        raise fail(
          self.part,
          "the formula at \{at.to_a1()} (data table or shared formula) is not read, so a value cannot be written over it",
        )
      }
    (Some(raw), Some(_)) if same_formula && !forced.contains(at) => KeepRaw(raw)
    (_, Some(f)) => Write(f)
    (_, None) => NoFormula
  }
}

///|
/// 1 つのセルの `<c>`。消えたセルと、値も式も書式も無いセルは空の文字。
/// 元の `<c>` があれば、開始タグの r、s、t を書き直し、ほかの属性は残す。ただし、cm（動的配列の印）は
/// 元の `<f>` を写すときだけ、vm（値の付加情報）は値が変わらないときだけ残す。`<c>` の子は作り直すので、
/// 子の extLst は落ちる。
/// 元が t="d"（ISO の日付）のセルも、値は数（シリアル値）で書く。core の値は日付を数で持ち、表示は書式で決まる。
fn CellWriter::cell(
  self : CellWriter,
  at : @core.CellRef,
  span : CellSpan?,
) -> String raise XlsxError {
  guard self.cur.get(at) is Some(cell) else { return "" }
  let p = self.layout.prefix
  let plan = self.plan_formula(at, cell, span)
  let orig = self.orig.get(at)
  // 読みが変われば、元の項目（元の読み）を指したままにできない
  let same_value = orig.map(o => (o.value, o.phonetic)) ==
    Some((cell.value, cell.phonetic))
  let form = match plan {
    Write(formula) => Some(formula_form(formula, cell.value, self.dynamic.cm))
    KeepRaw(_) | NoFormula => None
  }
  let cm = match form {
    Some(DynamicArray(_, n)) => {
      self.dynamic.used = true
      Some(n)
    }
    _ => None
  }
  let f = match (plan, form) {
    (KeepRaw(raw), _) => Some(raw)
    (Write(formula), Some(form)) =>
      Some(formula_xml(self.part, p, formula.text, form))
    _ => None
  }
  let orig_tag = span.map(c => self.layout.slice(c.span.start, c.span.tag_end))
  let (kind, value) : (String?, String?) = match cell.value {
    Empty => (None, None)
    Number(x) => (None, Some(number_text(self.part, at, x)))
    Bool(b) => (Some("b"), Some(if b { "1" } else { "0" }))
    // Office は <v> のエラーの文字を 7 種に限り（[MS-OI29500] 2.1 の v）、#SPILL! と #CALC! はリッチな値
    // （vm と xl/richData/、[MS-XLSX] 2.3.6.1.3 の errorType 8 と 13）で持つ。リッチな値を書かないので、古いエラーの #VALUE! だけを書く
    // FIXME: Excel が書く vm とリッチな値の部品の形を実物で確かめてから書けば、Excel でも #SPILL! と #CALC! に見える
    Error(Spill | Calc) => (Some("e"), Some(@core.ErrorValue::Value.to_excel()))
    Error(e) => (Some("e"), Some(e.to_excel()))
    Text(s) =>
      if f is Some(_) {
        (Some("str"), Some(xml_text(self.part, encode_xstring(s))))
      } else if same_value &&
        span.bind(c => {
          shared_index(self.layout.src.sub(c.span.start, c.span.end))
        })
        is Some(i) {
        // 値が変わらないセルは、元の項目（書式付きの文字かもしれない）を指したままにする
        (Some("s"), Some(i.to_string()))
      } else if self.strings.has_part {
        (Some("s"), Some(self.strings.index(s, cell.phonetic).to_string()))
      } else {
        (Some("inlineStr"), None)
      }
  }
  let attrs : Array[(String, String?)] = [
    ("r", Some(at.to_a1())),
    ("s", if cell.style != 0 { Some(cell.style.to_string()) } else { None }),
    ("t", kind),
  ]
  if !(plan is KeepRaw(_)) {
    attrs.push(("cm", cm.map(n => n.to_string())))
  }
  if !same_value {
    attrs.push(("vm", None))
  }
  let tag = start_tag(self.part, orig_tag.unwrap_or("<\{p}c>"), attrs)
  let buf = StringBuilder()
  if f is Some(f) {
    buf.write_string(f)
  }
  match (kind, cell.value) {
    (Some("inlineStr"), Text(s)) =>
      buf.write_string(
        "<\{p}is>" + rst_xml(self.part, p, s, cell.phonetic) + "</\{p}is>",
      )
    _ => if value is Some(v) { buf.write_string("<\{p}v>\{v}</\{p}v>") }
  }
  if buf.to_string() == "" {
    return if cell.style != 0 { as_empty(tag) } else { "" }
  }
  let (open, close) = open_close(tag)
  open + buf.to_string() + close
}

///|
/// 式を書く形。`<f>` と、セルの cm の両方をこの値から作る。
priv enum FormulaForm {
  Plain
  /// 古い配列数式（範囲の大きさが固定）
  LegacyArray(@core.Range)
  /// こぼれる式。cm は metadata.xml の動的配列の印を指す番号
  DynamicArray(@core.Range, Int32)
}

///|
/// 式の書き方。こぼれる式は、範囲が 2 つ以上のセルか、持ち主が #SPILL!（範囲を塞がれた）なら、動的配列の印を付ける。
/// 結果が 1 つのセルなら普通の式にする（打った式は全部こぼれる式なので、全部に印を付けると、動的配列を知らない
/// Excel が {=A1+1} と見せる）。印を付けられない（cm が None）ときは古い配列数式にする。
fn formula_form(
  f : @core.Formula,
  value : @core.Value,
  cm : Int32?,
) -> FormulaForm {
  match f.kind {
    Normal => Plain
    Array(r) => LegacyArray(r)
    Spill(r) =>
      match cm {
        Some(n) if r.start != r.end || value is Error(Spill) =>
          DynamicArray(r, n)
        _ => if r.start == r.end { Plain } else { LegacyArray(r) }
      }
  }
}

///|
fn formula_xml(
  part : String,
  p : String,
  text : String,
  form : FormulaForm,
) -> String raise XlsxError {
  let text = xml_text(part, text)
  match form {
    Plain => "<\{p}f>" + text + "</\{p}f>"
    LegacyArray(r) | DynamicArray(r, _) =>
      "<\{p}f t=\"array\" ref=\"\{r.to_a1()}\">" + text + "</\{p}f>"
  }
}

///|
/// 元の `<c>` の文字から、共有の文字を指すセル（t="s"）の番号を読む。違えば None。
fn shared_index(src : Src) -> Int32? {
  let r = src.reader()
  let mut in_v = false
  let mut first = true
  while true {
    let ev = r.next() catch { _ => None }
    guard ev is Some(ev) else { break }
    match ev {
      StartTag(tag) if first => {
        first = false
        guard raw_attr(tag, b"t") == Some("s") else { return None }
      }
      StartTag(tag) => in_v = tag_local(tag.name) == b"v"
      Text(t) if in_v =>
        return Some(@string.parse_int(@xml.utf8_string(t), radix=10)) catch {
          _ => None
        }
      _ => ()
    }
  }
  None
}

///|
/// 数の `<v>`。整数は小数点を付けず、ほかは往復で同じ値に戻る最短の綴り。
fn number_text(
  part : String,
  at : @core.CellRef,
  x : Double,
) -> String raise XlsxError {
  guard !x.is_nan() && !x.is_inf() else {
    raise fail(part, "the value at \{at.to_a1()} is not a finite number")
  }
  if x == x.floor() && x.abs() < 1.0e15 {
    x.to_int64().to_string()
  } else {
    x.to_string()
  }
}

///|
fn xml_text(part : String, s : String) -> String raise XlsxError {
  @xml.escape_text(s) catch {
    e => raise fail(part, "cannot write text: \{e}")
  }
}

///|
/// 文字を ST_Xstring に逃がす（decode_xstring の逆）。XML 1.0 で書けない文字は `_xHHHH_` にし、
/// 文字そのものとしての `_xHHHH_` は、頭の `_` を `_x005F_` にして、読んだときに文字に戻らないようにする。
fn encode_xstring(s : String) -> String {
  let chars = s.to_array()
  let n = chars.length()
  let is_hex = (c : Char) => {
    (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')
  }
  let needs = chars.iter().any(c => c == '_' || c.to_int() < 0x20)
  guard needs else { return s }
  let buf = StringBuilder(capacity=n + 8)
  for i, c in chars {
    let code = c.to_int()
    if code < 0x20 && code != 0x9 && code != 0xA && code != 0xD {
      buf.write_string("_x")
      buf.write_string(hex4(code))
      buf.write_string("_")
    } else if c == '_' &&
      i + 6 < n &&
      chars[i + 1] == 'x' &&
      is_hex(chars[i + 2]) &&
      is_hex(chars[i + 3]) &&
      is_hex(chars[i + 4]) &&
      is_hex(chars[i + 5]) &&
      chars[i + 6] == '_' {
      buf.write_string("_x005F_")
    } else {
      buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
fn hex4(n : Int32) -> String {
  let digits = "0123456789ABCDEF".to_array()
  let buf = StringBuilder()
  for shift in [12, 8, 4, 0] {
    buf.write_char(digits[(n >> shift) & 0xF])
  }
  buf.to_string()
}

///|
/// 共有の文字の表。元の文字と、保存で足した文字。
priv struct StringTable {
  has_part : Bool
  base : SharedStrings
  /// 足した項目の文字と読み
  added : Array[(String, String?)]
  /// 文字と読みの組から番号。初めて引くときに作る
  mut lookup : Map[(String, String?), Int32]?
}

///|
fn StringTable::new(parts : BookParts) -> StringTable {
  {
    has_part: parts.shared_strings is Some(_),
    base: parts.strings,
    added: [],
    lookup: None,
  }
}

///|
/// 文字と読みの組の番号。表に無ければ後ろに足す。
fn StringTable::index(
  self : StringTable,
  s : String,
  phonetic : String?,
) -> Int32 {
  let lookup = match self.lookup {
    Some(m) => m
    None => {
      let m : Map[(String, String?), Int32] = Map([])
      // 書式付きの項目は、同じ文字の新しいセルに書式が付くので使い回さない
      for i, t in self.base.texts {
        let key = (t, self.base.phonetics[i])
        if self.base.plain[i] && !m.contains(key) {
          m.set(key, i)
        }
      }
      self.lookup = Some(m)
      m
    }
  }
  let key = (s, phonetic)
  match lookup.get(key) {
    Some(i) => i
    None => {
      let i = self.base.texts.length() + self.added.length()
      self.added.push(key)
      lookup.set(key, i)
      i
    }
  }
}

///|
/// 部品の文字（BOM の有無と、BOM を外した文字）。UTF-8 として読めないか、XML で書けない文字があれば断る。
fn part_text(archive : Overlay, part : String) -> (Bool, Src) raise XlsxError {
  guard part_bytes(archive, part) is Some(bytes) else {
    raise fail(part, "part not found")
  }
  let (bom, body) = @xml.strip_bom(bytes)
  @xml.check_chars(body) catch {
    e => raise fail(part, "\{e}")
  }
  (bom, { bytes: body, })
}

///|
fn put_text(
  archive : Overlay,
  part : String,
  bom : Bool,
  text : String,
) -> Unit {
  let body = @utf8.encode(text)
  archive.replace(part, if bom { b"\xEF\xBB\xBF" + body } else { body })
}

///|
/// 部品の根の要素の直下の子。(局所名, 位置, 属性)。
priv struct TopChild {
  name : String
  span : Span
  attrs : Map[String, String]
}

///|
/// 部品の根の開始タグの位置、根の直下の子、根の終了タグの始まり。
priv struct TopLevel {
  root : Span
  root_name : String
  children : Array[TopChild]
}

///|
/// 根の直下の子 c の後ろに items を足し、count の属性を count にする編集。空の要素（`<x/>`）は開いて閉じ直す。
fn append_to_child(
  part : String,
  src : Src,
  c : TopChild,
  items : String,
  count : Int32,
) -> Array[(Int32, Int32, String)] raise XlsxError {
  let tag = start_tag(part, src.slice(c.span.start, c.span.tag_end), [
    ("count", Some(count.to_string())),
  ])
  match c.span.close {
    Some(close) => [(c.span.start, c.span.tag_end, tag), (close, close, items)]
    None => {
      let (open, end_tag) = open_close(tag)
      [(c.span.start, c.span.end, open + items + end_tag)]
    }
  }
}

///|
fn top_level(part : String, src : Src) -> TopLevel raise XlsxError {
  let r = src.reader()
  let mut root : Span? = None
  let mut root_name = ""
  let children : Array[TopChild] = []
  let open : Array[TopChild] = []
  while true {
    let ev = r.next() catch { e => raise fail(part, "\{e}") }
    guard ev is Some(ev) else { break }
    match ev {
      StartTag(tag) => {
        let depth = parent_depth(tag, r.depth())
        if depth == 0 {
          root = Some({
            start: r.event_start(),
            tag_end: r.event_end(),
            close: None,
            end: r.event_end(),
          })
          root_name = @xml.utf8_string(tag.name)
        } else if depth == 1 {
          let attrs : Map[String, String] = Map([])
          for a in tag.attrs() {
            attrs.set(@xml.utf8_string(a.name), a.value())
          }
          let c : TopChild = {
            name: @xml.utf8_string(tag_local(tag.name)),
            span: {
              start: r.event_start(),
              tag_end: r.event_end(),
              close: None,
              end: r.event_end(),
            },
            attrs,
          }
          children.push(c)
          if !tag.self_closing {
            open.push(c)
          }
        }
      }
      EndTag(..) =>
        if r.depth() == 1 && open.pop() is Some(c) {
          c.span.close = Some(r.event_start())
          c.span.end = r.event_end()
        } else if r.depth() == 0 && root is Some(s) {
          s.close = Some(r.event_start())
          s.end = r.event_end()
        }
      _ => ()
    }
  }
  guard root is Some(root) else { raise fail(part, "no root element") }
  { root, root_name, children, }
}

///|
/// 根の要素の名前の接頭辞（`x:workbook` なら `x:`）。
fn prefix_of(name : String) -> String {
  match name.split_once(":") {
    Some((p, _)) => p.to_owned() + ":"
    None => ""
  }
}

///|
/// 足した文字を sharedStrings.xml の後ろに足し、uniqueCount を直す。count（t="s" のセルの数）は、
/// 元にあれば、保存した後のシートの部品（sheets）で数え直す。元に無ければ足さない（ECMA-376 Part 1 の CT_Sst で省ける属性）。
/// 足した文字が無く、count も変わらなければ、部品を元のバイト列のまま残す。
fn save_shared_strings(
  archive : Overlay,
  parts : BookParts,
  strings : StringTable,
  sheets : Array[String],
) -> Unit raise XlsxError {
  guard parts.shared_strings is Some(part) else { return }
  let (bom, src) = part_text(archive, part)
  let top = top_level(part, src)
  let old_count = root_attr(
    part,
    src.slice(top.root.start, top.root.tag_end),
    "count",
  )
  let count = match old_count {
    None => None
    Some(_) => {
      let mut n = 0
      for sheet in sheets {
        n += shared_refs(sheet, part_text(archive, sheet).1)
      }
      Some(n.to_string())
    }
  }
  if strings.added.is_empty() && count == old_count {
    return
  }
  let p = prefix_of(top.root_name)
  let added = StringBuilder()
  for item in strings.added {
    added.write_string(
      "<\{p}si>" + rst_xml(part, p, item.0, item.1) + "</\{p}si>",
    )
  }
  let total = (strings.base.texts.length() + strings.added.length()).to_string()
  let root_tag = start_tag(
    part,
    src.slice(top.root.start, top.root.tag_end),
    if strings.added.is_empty() {
      [("count", count)]
    } else {
      [("uniqueCount", Some(total)), ("count", count)]
    },
  )
  let (open, close) = match top.root.close {
    Some(c) => (root_tag, src.slice(c, top.root.end))
    None => open_close(root_tag)
  }
  let inner_end = top.root.close.unwrap_or(top.root.tag_end)
  let text = src.slice(0, top.root.start) +
    open +
    src.slice(top.root.tag_end, inner_end) +
    added.to_string() +
    close +
    src.slice(top.root.end, src.length())
  put_text(archive, part, bom, text)
}

///|
/// 開始タグ（tag）の属性 name の値。
fn root_attr(
  part : String,
  tag : String,
  name : StringView,
) -> String? raise XlsxError {
  let r = @xml.Reader(@utf8.encode(tag))
  match (r.next() catch { e => raise fail(part, "\{e}") }) {
    Some(StartTag(t)) => raw_attr(t, @utf8.encode(name))
    _ => None
  }
}

///|
/// シートの部品の、共有文字列を指すセル（sheetData の行の t="s" の `<c>`）の数。
fn shared_refs(part : String, src : Src) -> Int32 raise XlsxError {
  let r = src.reader()
  let mut n = 0
  while true {
    let ev = r.next() catch { e => raise fail(part, "\{e}") }
    guard ev is Some(ev) else { break }
    if ev is StartTag(tag) &&
      parent_depth(tag, r.depth()) == 3 &&
      tag_local(tag.name) == b"c" &&
      raw_attr(tag, b"t") == Some("s") {
      n += 1
    }
  }
  n
}

///|
/// モデルに足した書式（cellXfs の xf、フォント、塗り、罫線、組み込みでない表示の形式、条件付き書式の dxf）を styles.xml の後ろに足す。
/// 足すものが無ければ何もしない（部品は元のバイト列のまま）。元の項目は書き換えない（check_unwritable が確かめる）。
/// 足す先の要素（`<fills>` など）が無ければ、CT_Stylesheet の順の位置に作り、モデルの項目を先頭から全部書く。
/// 要素が無いとき、読んだモデルは StyleTable::new の既定の項目を持つので、それも書かないと番号がずれる。
fn save_styles(
  archive : Overlay,
  parts : BookParts,
  styles : @core.StyleTable,
) -> Unit raise XlsxError {
  let n_old = parts.cell_formats.length()
  let new_xfs = styles.cell_formats.length() - n_old
  let new_fonts = styles.fonts.length() - parts.fonts.length()
  let new_fills = styles.fills.length() - parts.fills.length()
  let new_borders = styles.borders.length() - parts.borders.length()
  let new_fmts = styles
    .custom_num_fmts()
    .filter(p => !parts.num_fmts.contains(p))
  let new_dxfs = styles.dxfs.length() - parts.dxfs.length()
  if new_xfs <= 0 &&
    new_fonts <= 0 &&
    new_fills <= 0 &&
    new_borders <= 0 &&
    new_fmts.is_empty() &&
    new_dxfs <= 0 {
    return
  }
  guard parts.styles is Some(part) else {
    raise fail("", "the workbook has no styles part to add formats to")
  }
  let (bom, src) = part_text(archive, part)
  let top = top_level(part, src)
  let p = prefix_of(top.root_name)
  let edits : Array[(Int32, Int32, String)] = []
  // 足す先の要素 name の、書き始める項目の番号。要素が無ければ 0（モデルの項目を全部書く）、あれば元の数 n
  let first = (name : String, n : Int32) => {
    match top.children.search_by(c => c.name == name) {
      Some(_) => n
      None => 0
    }
  }
  // 要素 name の後ろに items を足し、数を count にする。要素が無ければ、CT_Stylesheet の順の位置に作る
  let add = (name : String, items : String, count : Int32) => {
    match top.children.search_by(c => c.name == name) {
      Some(i) =>
        edits.append(append_to_child(part, src, top.children[i], items, count))
      None => {
        let at = stylesheet_insert_at(part, top, name)
        edits.push(
          (at, at, "<\{p}\{name} count=\"\{count}\">\{items}</\{p}\{name}>"),
        )
      }
    }
  }
  if !new_fmts.is_empty() {
    // numFmts が無ければ parts.num_fmts は空なので、new_fmts がモデルの全部
    let items = StringBuilder()
    for f in new_fmts {
      let code = @xml.escape_attr(f.1, Double) catch {
        e => raise fail(part, "cannot write numFmt: \{e}")
      }
      items.write_string(
        "<\{p}numFmt numFmtId=\"\{f.0}\" formatCode=\"\{code}\"/>",
      )
    }
    add(
      "numFmts",
      items.to_string(),
      parts.num_fmts.length() + new_fmts.length(),
    )
  }
  if new_fonts > 0 {
    let old_fonts = child_texts(part, src, top, "fonts")
    let items = StringBuilder()
    let n = first("fonts", parts.fonts.length())
    for i, f in styles.fonts[n:] {
      match styles.font_derived_from(n + i).bind(base => old_fonts.get(base)) {
        // フォントの大きさと名前をモデルが持たないので、元の <font> を写して太字だけを替える
        Some(text) =>
          items.write_string(
            set_child(
              part,
              text,
              "b",
              if f.bold {
                Some("<\{p}b/>")
              } else {
                None
              },
            ),
          )
        None if n == 0 => items.write_string(font_xml(p, f))
        None =>
          raise fail(
            part, "adding a font that is not based on an existing font is not supported",
          )
      }
    }
    add("fonts", items.to_string(), styles.fonts.length())
  }
  if new_fills > 0 {
    let items = StringBuilder()
    for f in styles.fills[first("fills", parts.fills.length()):] {
      items.write_string(fill_xml(part, p, f))
    }
    add("fills", items.to_string(), styles.fills.length())
  }
  if new_borders > 0 {
    let old_borders = child_texts(part, src, top, "borders")
    let items = StringBuilder()
    let n = first("borders", parts.borders.length())
    for i, b in styles.borders[n:] {
      // 斜線などをモデルが持たないので、元の <border> があれば写して 4 辺だけを替える
      match
        styles.border_derived_from(n + i).bind(base => old_borders.get(base)) {
        Some(text) => items.write_string(border_from(part, p, text, b))
        None => items.write_string(border_xml(p, b))
      }
    }
    add("borders", items.to_string(), styles.borders.length())
  }
  if new_xfs > 0 {
    let items = StringBuilder()
    // 元の cellXfs の xf の文字。with_num_fmt と with_format で足した書式が写す
    let old_xfs = child_texts(part, src, top, "cellXfs")
    let n = first("cellXfs", n_old)
    for i, f in styles.cell_formats[n:] {
      if styles.derived_from(n + i) is Some(base) &&
        old_xfs.get(base) is Some(text) &&
        parts.cell_formats.get(base) is Some(orig) {
        // 元の xf を写すので、モデルが持たない配置（縦の揃え、折り返し）と保護も元と同じになる
        items.write_string(derived_xf(part, p, text, orig, f))
        continue
      }
      items.write_string(xf_xml(p, f))
    }
    add("cellXfs", items.to_string(), styles.cell_formats.length())
  }
  if new_dxfs > 0 {
    let items = StringBuilder()
    for d in styles.dxfs[first("dxfs", parts.dxfs.length()):] {
      items.write_string(dxf_xml(part, p, d))
    }
    add("dxfs", items.to_string(), styles.dxfs.length())
  }
  edits.sort_by_key(e => e.0)
  put_text(archive, part, bom, apply_edits(src, edits))
}

///|
/// styleSheet の子の順（ECMA-376 Part 1 の CT_Stylesheet）。
let stylesheet_order : Array[String] = [
  "numFmts", "fonts", "fills", "borders", "cellStyleXfs", "cellXfs", "cellStyles",
  "dxfs", "tableStyles", "colors", "extLst",
]

///|
/// 根の直下に無い子 name を作る位置。CT_Stylesheet の順で name より後ろに来る最初の子の前、無ければ根の終了タグの前。
fn stylesheet_insert_at(
  part : String,
  top : TopLevel,
  name : String,
) -> Int32 raise XlsxError {
  guard stylesheet_order.search(name) is Some(rank) else {
    raise fail(part, "\{name} is not a styleSheet child")
  }
  match
    top.children.search_by(c => {
      stylesheet_order.search(c.name) is Some(r) && r > rank
    }) {
    Some(i) => top.children[i].span.start
    None =>
      match top.root.close {
        Some(at) => at
        None => raise fail(part, "cannot add \{name} to an empty styleSheet")
      }
  }
}

///|
/// 元の `<font>` の無いフォントを書く `<font>`。モデルが持つ太字、斜体、色だけを書き、大きさと名前は書かない（CT_Font の子はどれも省ける）。
fn font_xml(p : String, f : @core.Font) -> String {
  let out = StringBuilder()
  if f.bold {
    out.write_string("<\{p}b/>")
  }
  if f.italic {
    out.write_string("<\{p}i/>")
  }
  if f.color is Some(c) {
    out.write_string("<\{p}color \{color_attrs(c)}/>")
  }
  match out.to_string() {
    "" => "<\{p}font/>"
    inner => "<\{p}font>\{inner}</\{p}font>"
  }
}

///|
/// 元の xf を写さずに書く `<xf>`。
/// FIXME: core の CellFormat は横の揃えと折り返しのほかの配置（縦の揃え）と保護を持たないので書かない
fn xf_xml(p : String, f : @core.CellFormat) -> String {
  "<\{p}xf numFmtId=\"\{f.num_fmt_id}\" fontId=\"\{f.font_id}\" fillId=\"\{f.fill_id}\" borderId=\"\{f.border_id}\" xfId=\"0\"" +
  (if f.num_fmt_id != 0 { " applyNumberFormat=\"1\"" } else { "" }) +
  (if f.font_id != 0 { " applyFont=\"1\"" } else { "" }) +
  (if f.fill_id != 0 { " applyFill=\"1\"" } else { "" }) +
  (if f.border_id != 0 { " applyBorder=\"1\"" } else { "" }) +
  (match alignment_attrs(f) {
    "" => "/>"
    a => " applyAlignment=\"1\"><\{p}alignment\{a}/></\{p}xf>"
  })
}

///|
/// 根の直下の子 name（fonts、cellXfs など）の、子の要素の文字を順に。name が無ければ空。
fn child_texts(
  part : String,
  src : Src,
  top : TopLevel,
  name : String,
) -> Array[String] raise XlsxError {
  guard top.children.search_by(c => c.name == name) is Some(i) else {
    return []
  }
  let span = top.children[i].span
  let sub = src.sub(span.start, span.end)
  top_level(part, sub).children.map(c => sub.slice(c.span.start, c.span.end))
}

///|
/// 要素の文字 elem の、直下の子 name を child に替える。child が None なら消す。
/// name が無く child があれば、最初の子として足す（CT_Xf の alignment と、Excel が書く <font> の <b> の位置）。
fn set_child(
  part : String,
  elem : String,
  name : String,
  child : String?,
) -> String raise XlsxError {
  let src = Src::of_string(elem)
  let top = top_level(part, src)
  match top.children.search_by(c => c.name == name) {
    Some(i) => {
      let c = top.children[i]
      apply_edits(src, [(c.span.start, c.span.end, child.unwrap_or(""))])
    }
    None =>
      match child {
        None => elem
        Some(text) =>
          match top.root.close {
            Some(_) =>
              apply_edits(src, [(top.root.tag_end, top.root.tag_end, text)])
            None => {
              let (open, end_tag) = open_close(src.slice(0, top.root.tag_end))
              open + text + end_tag
            }
          }
      }
  }
}

///|
/// 元の xf の文字 text を写し、元の書式 orig から変わった項目（表示の形式、フォント、塗り、横の揃え、折り返し）だけを替える。
fn derived_xf(
  part : String,
  p : String,
  text : String,
  orig : @core.CellFormat,
  f : @core.CellFormat,
) -> String raise XlsxError {
  let attrs : Array[(String, String?)] = []
  if f.num_fmt_id != orig.num_fmt_id {
    attrs.push(("numFmtId", Some(f.num_fmt_id.to_string())))
    attrs.push(("applyNumberFormat", Some("1")))
  }
  if f.font_id != orig.font_id {
    attrs.push(("fontId", Some(f.font_id.to_string())))
    attrs.push(("applyFont", Some("1")))
  }
  if f.fill_id != orig.fill_id {
    attrs.push(("fillId", Some(f.fill_id.to_string())))
    attrs.push(("applyFill", Some("1")))
  }
  if f.border_id != orig.border_id {
    attrs.push(("borderId", Some(f.border_id.to_string())))
    attrs.push(("applyBorder", Some("1")))
  }
  let align_changed = f.horizontal != orig.horizontal || f.wrap != orig.wrap
  if align_changed {
    attrs.push(("applyAlignment", Some("1")))
  }
  let src = Src::of_string(text)
  let top = top_level(part, src)
  let tag_end = top.root.tag_end
  let out = start_tag(part, src.slice(0, tag_end), attrs) +
    src.slice(tag_end, src.length())
  if align_changed {
    // 変わった属性だけを替え、縦の揃えなどほかの属性は残す
    let edits : Array[(String, String?)] = []
    if f.horizontal != orig.horizontal {
      edits.push(("horizontal", horizontal_attr(f.horizontal)))
    }
    if f.wrap != orig.wrap {
      edits.push(("wrapText", if f.wrap { Some("1") } else { None }))
    }
    let align = match top.children.search_by(c => c.name == "alignment") {
      Some(i) => {
        let c = top.children[i]
        as_empty(
          start_tag(part, src.slice(c.span.start, c.span.tag_end), edits),
        )
      }
      None => "<\{p}alignment\{alignment_attrs(f)}/>"
    }
    return set_child(part, out, "alignment", Some(align))
  }
  out
}

///|
/// 足した塗りの `<fill>`。Excel が単色の塗りに書く形（前景色と、indexed 64 の背景色）。
fn fill_xml(
  part : String,
  p : String,
  f : @core.Fill,
) -> String raise XlsxError {
  match f {
    NoFill => "<\{p}fill><\{p}patternFill patternType=\"none\"/></\{p}fill>"
    Solid(c) =>
      "<\{p}fill><\{p}patternFill patternType=\"solid\"><\{p}fgColor \{color_attrs(c)}/><\{p}bgColor indexed=\"64\"/></\{p}patternFill></\{p}fill>"
    Other("gradient") =>
      raise fail(part, "adding a gradient fill is not supported")
    // gray125 などの模様。<fills> の無い styles.xml で、StyleTable::new の既定の塗りを書くときに通る
    Other(pattern) =>
      "<\{p}fill><\{p}patternFill patternType=\"\{pattern}\"/></\{p}fill>"
  }
}

///|
/// 元の `<border>` の文字 text を写し、4 辺（left、right、top、bottom。start と end の綴りも）だけを b に替える。
/// 開始タグの属性（diagonalUp、diagonalDown、outline）と、ほかの子（diagonal、vertical、horizontal）は残す。
/// 4 辺を先に書き、残す子はその後ろに元の順で書く（CT_Border の順で、4 辺は diagonal より前）。
fn border_from(
  part : String,
  p : String,
  text : String,
  b : @core.Border,
) -> String raise XlsxError {
  let src = Src::of_string(text)
  let top = top_level(part, src)
  let (open, end_tag) = open_close(src.slice(0, top.root.tag_end))
  let kept = StringBuilder()
  for c in top.children {
    guard !(local_name(c.name)
      is ("left" | "right" | "top" | "bottom" | "start" | "end")) else {
      continue
    }
    kept.write_string(src.slice(c.span.start, c.span.end))
  }
  open + border_sides(p, b) + kept.to_string() + end_tag
}

///|
/// 罫線の 4 辺の子（left、right、top、bottom の順）。線の無い辺は空の要素、色の無い辺は `<color>` を書かない（自動の色）。
fn border_sides(p : String, b : @core.Border) -> String {
  let side = (name : String, s : @core.BorderSide?) => {
    match s {
      None => "<\{p}\{name}/>"
      Some({ style, color: None, }) =>
        "<\{p}\{name} style=\"\{style.to_attr()}\"/>"
      Some({ style, color: Some(c), }) =>
        "<\{p}\{name} style=\"\{style.to_attr()}\"><\{p}color \{color_attrs(c)}/></\{p}\{name}>"
    }
  }
  side("left", b.left) +
  side("right", b.right) +
  side("top", b.top) +
  side("bottom", b.bottom)
}

///|
/// 足す `<border>`。辺は CT_Border の順（left、right、top、bottom、diagonal）に書き、線の無い辺は空の要素にする
/// （Excel が書く形）。色の無い辺は `<color>` を書かない（自動の色）。
fn border_xml(p : String, b : @core.Border) -> String {
  "<\{p}border>" + border_sides(p, b) + "<\{p}diagonal/></\{p}border>"
}

///|
/// 色の要素の属性（`rgb="FFRRGGBB"` など）。
fn color_attrs(c : @core.Color) -> String {
  match c {
    Auto => "auto=\"1\""
    Rgb(v) => "rgb=\"\{@core.argb_hex(v)}\""
    Indexed(n) => "indexed=\"\{n}\""
    Theme(t, tint) =>
      if tint == 0.0 {
        "theme=\"\{t}\""
      } else {
        "theme=\"\{t}\" tint=\"\{tint}\""
      }
  }
}

///|
/// 足す `<alignment>` の属性（先頭に空白を付ける）。横の揃えが標準で折り返さなければ空。
fn alignment_attrs(f : @core.CellFormat) -> String {
  (match horizontal_attr(f.horizontal) {
    Some(h) => " horizontal=\"\{h}\""
    None => ""
  }) +
  (if f.wrap { " wrapText=\"1\"" } else { "" })
}

///|
/// 横の揃えの属性の値。General は書かないので None。
fn horizontal_attr(h : @core.HAlign) -> String? {
  match h {
    General => None
    Left => Some("left")
    Center => Some("center")
    Right => Some("right")
    Fill => Some("fill")
    Justify => Some("justify")
    CenterContinuous => Some("centerContinuous")
    Distributed => Some("distributed")
  }
}

///|
/// calcChain.xml と、それを指す関係と [Content_Types].xml の項目を消す。無ければ何もしない。
fn remove_calc_chain(
  archive : Overlay,
  workbook_part : String,
) -> Unit raise XlsxError {
  let rels = read_rels(archive, workbook_part)
  guard rels.search_by(r => rel_kind(r) == "calcChain") is Some(i) else {
    return
  }
  let rel = rels[i]
  archive.remove(rel.target)
  let rels_part = rels_name(workbook_part)
  remove_children(archive, rels_part, c => {
    c.name == "Relationship" && c.attrs.get("Id") == Some(rel.id)
  })
  remove_children(archive, "[Content_Types].xml", c => {
    c.name == "Override" && c.attrs.get("PartName") == Some("/" + rel.target)
  })
}

///|
/// 部品の根の直下の子のうち、pick に当たるものを消す。
fn remove_children(
  archive : Overlay,
  part : String,
  pick : (TopChild) -> Bool,
) -> Unit raise XlsxError {
  let (bom, src) = part_text(archive, part)
  let top = top_level(part, src)
  let edits = top.children.filter(pick).map(c => (c.span.start, c.span.end, ""))
  if !edits.is_empty() {
    put_text(archive, part, bom, apply_edits(src, edits))
  }
}

///|
/// workbook.xml の calcPr に fullCalcOnLoad="1" を立てる。calcPr が無ければ、スキーマの順の位置に足す。
fn set_full_calc_on_load(
  archive : Overlay,
  part : String,
) -> Unit raise XlsxError {
  let (bom, src) = part_text(archive, part)
  let top = top_level(part, src)
  let edit = match top.children.search_by(c => c.name == "calcPr") {
    Some(i) => {
      let c = top.children[i]
      (
        c.span.start,
        c.span.tag_end,
        start_tag(part, src.slice(c.span.start, c.span.tag_end), [
          ("fullCalcOnLoad", Some("1")),
        ]),
      )
    }
    None => {
      // CT_Workbook で calcPr より後に来る子
      let after = [
        "oleSize", "customWorkbookViews", "pivotCaches", "smartTagPr", "smartTagTypes",
        "webPublishing", "fileRecoveryPr", "webPublishObjects", "extLst",
      ]
      let at = match top.children.search_by(c => after.contains(c.name)) {
        Some(i) => top.children[i].span.start
        None => top.root.close.unwrap_or(top.root.tag_end)
      }
      (at, at, "<\{prefix_of(top.root_name)}calcPr fullCalcOnLoad=\"1\"/>")
    }
  }
  put_text(archive, part, bom, apply_edits(src, [edit]))
}

///|
/// CT_Worksheet で mergeCells より後に来る子。mergeCells が無いシートでは、この最初の子の前に足す。
let after_merge_cells : Array[String] = [
  "phoneticPr", "conditionalFormatting", "dataValidations", "hyperlinks", "printOptions",
  "pageMargins", "pageSetup", "headerFooter", "rowBreaks", "colBreaks", "customProperties",
  "cellWatches", "ignoredErrors", "smartTags", "drawing", "legacyDrawing", "legacyDrawingHF",
  "drawingHF", "picture", "oleObjects", "controls", "webPublishItems", "tableParts",
  "extLst",
]

///|
/// `<mergeCells>` を今の結合の一覧で書き直す編集を all に入れる。行と列の編集で part_edits が書き直していれば、
/// その編集を置き換える。元の開始タグの属性は残し、count だけを直す。結合が無くなれば要素を消す。
fn merges_rewrite(
  part : String,
  layout : SheetLayout,
  all : Array[(Int32, Int32, String)],
  merges : Array[@core.Range],
) -> Unit raise XlsxError {
  let src = layout.src
  let top = top_level(part, src)
  let p = layout.prefix
  match top.children.search_by(c => c.name == "mergeCells") {
    Some(i) => {
      let span = top.children[i].span
      if all.search_by(e => e.0 == span.start && e.1 == span.end) is Some(j) {
        all.remove(j) |> ignore
      }
      let tag = src.slice(span.start, span.tag_end)
      all.push((span.start, span.end, merge_cells_text(part, tag, merges, p)))
    }
    None => {
      if merges.is_empty() {
        return
      }
      let at = match
        top.children.search_by(c => after_merge_cells.contains(c.name)) {
        Some(k) => top.children[k].span.start
        None =>
          match top.children.last() {
            Some(c) => c.span.end
            None => raise fail(part, "no sheetData")
          }
      }
      all.push((at, at, merge_cells_text(part, "<\{p}mergeCells>", merges, p)))
    }
  }
}

///|
/// `<cols>` を、今の列の情報 cols に書き直す編集を all に入れる。行と列の編集で part_edits が `<cols>` を書き直していれば、
/// その文字を元にする（all のその編集を置き換える）。
/// 各 `<col>` は、元の `<col>` のうちその範囲の始まりを含むものを写し、範囲と幅と隠れだけを替える。元の `<col>` と幅と隠れのほか
/// （書式、グループ）が違う範囲と、元の `<col>` の無い列で幅と隠れのほかを持つ範囲は書けないので断る。
fn cols_rewrite(
  part : String,
  layout : SheetLayout,
  all : Array[(Int32, Int32, String)],
  cols : Array[@core.ColumnInfo],
) -> Unit raise XlsxError {
  let src = layout.src
  let top = top_level(part, src)
  let p = layout.prefix
  // 元にする <cols> の文字と、置き換える位置
  let (start, end, base) = match top.children.search_by(c => c.name == "cols") {
    Some(i) => {
      let span = top.children[i].span
      let text = match
        all.search_by(e => e.0 == span.start && e.1 == span.end) {
        Some(j) => all.remove(j).2
        None => src.slice(span.start, span.end)
      }
      (span.start, span.end, text)
    }
    None => {
      // CT_Worksheet で cols は sheetData の直前
      guard top.children.search_by(c => c.name == "sheetData") is Some(i) else {
        raise fail(part, "no sheetData")
      }
      let at = top.children[i].span.start
      (at, at, "")
    }
  }
  let sources = if base == "" {
    []
  } else {
    element_of(part, base)
    .elements()
    .filter(c => local_name(c.name) == "col")
    .collect()
  }
  let infos = sources.map(c => read_col(part, c))
  let out = StringBuilder()
  for c in cols {
    match infos.search_by(i => i.min <= c.min && c.min <= i.max) {
      Some(k) => {
        let src_info = infos[k]
        let e = element_of(part, sources[k].to_string())
        // 書式とグループ。列の削除を元に戻すと、足し直した列が左の列から写した書式とグループを、消した列のものに戻す
        if c.style != src_info.style {
          match c.style {
            Some(n) => set_attr(part, e, "style", n.to_string())
            None => e.remove_attr("style") |> ignore
          }
        }
        if c.outline_level != src_info.outline_level {
          if c.outline_level > 0 {
            set_attr(part, e, "outlineLevel", c.outline_level.to_string())
          } else {
            e.remove_attr("outlineLevel") |> ignore
          }
        }
        if c.collapsed != src_info.collapsed {
          if c.collapsed {
            set_attr(part, e, "collapsed", "1")
          } else {
            e.remove_attr("collapsed") |> ignore
          }
        }
        set_attr(part, e, "min", (c.min + 1).to_string())
        set_attr(part, e, "max", (c.max + 1).to_string())
        if c.width != src_info.width {
          match c.width {
            Some(w) => {
              set_attr(part, e, "width", number_text_plain(w))
              set_attr(part, e, "customWidth", "1")
            }
            // 書式のある列を既定の幅に戻すと、width の無い <col> になる。ECMA-376 の CT_Col で width は省ける属性。
            // FIXME: Excel がこの <col> をシートの既定の幅で描くかは、実機で確かめていない
            None => {
              e.remove_attr("width") |> ignore
              e.remove_attr("customWidth") |> ignore
            }
          }
        }
        if c.hidden != src_info.hidden {
          if c.hidden {
            set_attr(part, e, "hidden", "1")
          } else {
            e.remove_attr("hidden") |> ignore
          }
        }
        out.write_string(e.to_string())
      }
      None => {
        // 幅の無い隠れた列は width を省く（省ける属性）
        let width = match c.width {
          Some(w) => " width=\"\{number_text_plain(w)}\" customWidth=\"1\""
          None => ""
        }
        let style = match c.style {
          Some(n) => " style=\"\{n}\""
          None => ""
        }
        let hidden = if c.hidden { " hidden=\"1\"" } else { "" }
        let level = if c.outline_level > 0 {
          " outlineLevel=\"\{c.outline_level}\""
        } else {
          ""
        }
        let collapsed = if c.collapsed { " collapsed=\"1\"" } else { "" }
        out.write_string(
          "<\{p}col min=\"\{c.min + 1}\" max=\"\{c.max + 1}\"\{width}\{style}\{hidden}\{level}\{collapsed}/>",
        )
      }
    }
  }
  let text = if cols.is_empty() {
    ""
  } else {
    "<\{p}cols>" + out.to_string() + "</\{p}cols>"
  }
  all.push((start, end, text))
}

///|
/// 足した条件付き書式の書式 `<dxf>`。子の順は font、numFmt、fill（CT_Dxf）。塗りは dxf の書き方に合わせて色を bgColor に書く。
/// 表示の形式は番号を割り当てる要るので、足す dxf には書かない（呼ぶ側が断る）。
fn dxf_xml(
  part : String,
  p : String,
  d : @core.DiffFormat,
) -> String raise XlsxError {
  let out = StringBuilder()
  out.write_string("<\{p}dxf>")
  if d.bold is Some(_) || d.italic is Some(_) || d.font_color is Some(_) {
    out.write_string("<\{p}font>")
    match d.bold {
      Some(true) => out.write_string("<\{p}b/>")
      Some(false) => out.write_string("<\{p}b val=\"0\"/>")
      None => ()
    }
    match d.italic {
      Some(true) => out.write_string("<\{p}i/>")
      Some(false) => out.write_string("<\{p}i val=\"0\"/>")
      None => ()
    }
    if d.font_color is Some(c) {
      out.write_string("<\{p}color \{color_attrs(c)}/>")
    }
    out.write_string("</\{p}font>")
  }
  if d.num_fmt is Some(_) {
    raise fail(
      part, "adding a conditional format with a number format is not supported",
    )
  }
  match d.fill {
    Some(Solid(c)) =>
      out.write_string(
        "<\{p}fill><\{p}patternFill><\{p}bgColor \{color_attrs(c)}/></\{p}patternFill></\{p}fill>",
      )
    Some(NoFill) =>
      out.write_string(
        "<\{p}fill><\{p}patternFill patternType=\"none\"/></\{p}fill>",
      )
    Some(Other(kind)) =>
      raise fail(
        part,
        "adding a \{kind} fill to a conditional format is not supported",
      )
    None => ()
  }
  out.write_string("</\{p}dxf>")
  out.to_string()
}

///|
/// 共有文字列の項目か inlineStr の中身（CT_Rst）。読みがあれば、文字の全体に掛かる `<rPh>` を 1 つ付ける。
/// sb と eb は、読みを付ける文字の始めと終わり（ECMA-376 Part 1 の 18.4.6 rPh）。
/// FIXME: 文字の一部ごとの読み（rPh を何個も持つ項目）は、読んだときにつないで 1 つにしたので、書き戻すと全体に掛かる 1 つになる
fn rst_xml(
  part : String,
  p : String,
  s : String,
  phonetic : String?,
) -> String raise XlsxError {
  let t = "<\{p}t xml:space=\"preserve\">" +
    xml_text(part, encode_xstring(s)) +
    "</\{p}t>"
  match phonetic {
    None => t
    Some(ph) =>
      t +
      "<\{p}rPh sb=\"0\" eb=\"\{s.length()}\"><\{p}t>" +
      xml_text(part, encode_xstring(ph)) +
      "</\{p}t></\{p}rPh>"
  }
}
