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
    book.parts.value_errors,
    layout~,
  )
  let moves = moves_of(edits.lines, origin_name)
  // 列を動かすか（どれかのセルの列が変わるか）は、編集を当て直す前のセルで決める
  let col_moves = cols_moving(orig, moves)
  // セルの差分の元。行の編集があれば、行だけを動かした写し（orig は下で編集を当て直すので、同じものを使わない）
  let base = if edits.is_empty() { orig } else { moved_copy(orig, moves) }
  let all : Array[TextEdit] = []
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
  // 始まりが同じ編集は、行を足す (始まり, 始まり) を、その行の書き直し (始まり, 終わり) より先に
  sort_edits(all)
  // 書き換えが元と同じ文字なら、部品に触れない
  let src = layout.src
  if all.iter().all(e => src.slice(e.start, e.end) == e.text) {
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
fn same_cell(x : @core.Cell, b : @core.Cell) -> Bool {
  x == b ||
  (
    x.value == b.value &&
    x.style == b.style &&
    x.phonetic == b.phonetic &&
    same_formula(x.formula, b.formula)
  )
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
  for at in orig.changed_cells(cur, same_cell) {
    set.set(at, true)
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
) -> Array[TextEdit] raise XlsxError {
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
  let edits : Array[TextEdit] = []
  let dim = if moved {
    dimension_reset(part, layout, cur)
  } else {
    dimension_edit(part, layout, cur)
  }
  if dim is Some(e) {
    edits.push(e)
  }
  for s in removed {
    edits.push({ start: s.start, end: s.end, text: "", })
  }
  let mut k = 0
  for rs in layout.rows {
    let before = StringBuilder()
    while k < rows.length() && rows[k].0 < rs.row {
      before.write_string(w.new_row(rows[k].0, rows[k].1))
      k += 1
    }
    if before.to_string() != "" {
      edits.push({
        start: rs.span.start,
        end: rs.span.start,
        text: before.to_string(),
      })
    }
    if k < rows.length() && rows[k].0 == rs.row {
      edits.push({
        start: rs.span.start,
        end: rs.span.end,
        text: w.row(rs, rows[k].1),
      })
      k += 1
    } else if rs.row != rs.from || !layout.col_moves.is_empty() {
      edits.push({
        start: rs.span.start,
        end: rs.span.end,
        text: w.row(rs, []),
      })
    }
  }
  let tail = StringBuilder()
  while k < rows.length() {
    tail.write_string(w.new_row(rows[k].0, rows[k].1))
    k += 1
  }
  if tail.to_string() != "" {
    match data.close {
      Some(close) =>
        edits.push({ start: close, end: close, text: tail.to_string(), })
      None => {
        // `<sheetData/>` を開いて閉じる形にする
        let (open, close) = open_close(layout.slice(data.start, data.tag_end))
        edits.push({
          start: data.start,
          end: data.end,
          text: open + tail.to_string() + close,
        })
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
) -> TextEdit? raise XlsxError {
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
  Some({
    start: d.start,
    end: d.tag_end,
    text: start_tag(part, tag, [("ref", Some(grown.to_a1()))]),
  })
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
    // <v> に書けないエラーはリッチな値で持つ（rich_error.mbt）。リッチな値を書かないので、古いエラーの #VALUE! だけを書く。
    // 値が変わらないセルは元の vm を残すので、開いたブックのリッチな値のエラーはそのまま残る
    // FIXME: 新しく書くエラーにも、rich_error_types の errorType でリッチな値を足せば、Excel でも #SPILL! と #CALC! に見える
    Error(e) if needs_rich_value(e) =>
      (Some("e"), Some(@core.ErrorValue::Value.to_excel()))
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
/// workbook.xml の calcPr に fullCalcOnLoad="1" を立てる。calcPr が無ければ、スキーマの順の位置に足す。
fn set_full_calc_on_load(
  archive : Overlay,
  part : String,
) -> Unit raise XlsxError {
  let (bom, src) = part_text(archive, part)
  let top = top_level(part, src)
  let edit : TextEdit = match top.children.search_by(c => c.name == "calcPr") {
    Some(i) => {
      let c = top.children[i]
      {
        start: c.span.start,
        end: c.span.tag_end,
        text: start_tag(part, src.slice(c.span.start, c.span.tag_end), [
          ("fullCalcOnLoad", Some("1")),
        ]),
      }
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
      {
        start: at,
        end: at,
        text: "<\{prefix_of(top.root_name)}calcPr fullCalcOnLoad=\"1\"/>",
      }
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
  all : Array[TextEdit],
  merges : Array[@core.Range],
) -> Unit raise XlsxError {
  let src = layout.src
  let top = top_level(part, src)
  let p = layout.prefix
  match top.children.search_by(c => c.name == "mergeCells") {
    Some(i) => {
      let span = top.children[i].span
      if all.search_by(e => e.start == span.start && e.end == span.end)
        is Some(j) {
        all.remove(j) |> ignore
      }
      let tag = src.slice(span.start, span.tag_end)
      all.push({
        start: span.start,
        end: span.end,
        text: merge_cells_text(part, tag, merges, p),
      })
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
      all.push({
        start: at,
        end: at,
        text: merge_cells_text(part, "<\{p}mergeCells>", merges, p),
      })
    }
  }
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
