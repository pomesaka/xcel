///|
/// 人の見方で読むときに、指定が合わないエラー。
#derive(Eq, Debug)
pub(all) enum ViewError {
  /// (シート名, どちらのブックか。比べないときは "")
  SheetNotFound(String, String)
  /// 見出しの行に、キーに指定した見出しが無い。(見出し, どちらのブックか "a" か "b"。比べないときは "")
  KeyNotFound(String, String)
  /// キーに指定した文字が、複数の欄の最下段の見出しに当たる。(キー, どちらのブックか, 当たった見出し)
  AmbiguousKey(String, String, Array[String])
  /// 見出しの行を決められない（範囲にセルが無い）。
  NoHeaderRow
  /// 見出しの段の指定が逆か、負の行。
  BadHeaderRows(HeaderRows)
}

///|
/// 見出しの段。0 から数えた行の番号で、first から last まで（両端を含む）。
#derive(Eq, Debug)
pub(all) struct HeaderRows {
  first : Int32
  last : Int32
}

///|
/// 表の欄。ふつうは 1 列で、見出しの最下段のセルが横に結合されていれば、結合の幅の列を 1 つの欄にする。
/// 実物の WBS では、階層を表す 4 列に 1 つの見出しが結合され、どの列に名前があるかが階層を表す。
#derive(Eq, Debug)
pub(all) struct Column {
  /// 0 から数えた列の番号。1 列の欄は from_col == to_col。
  from_col : Int32
  to_col : Int32
  /// キーにする見出しの文字。上の段に、横に結合して列をまたぐ見出しがあれば、それを親として "/" でつなぐ。
  header : String
  /// 最下段の見出しの文字（親を付けない）。最下段が空なら ""。
  leaf : String
}

///|
pub fn Column::spans(self : Column) -> Bool {
  self.to_col > self.from_col
}

///|
/// 欄の中の 1 つのセル。level は値を取った列の、欄の中での位置（0 から）。1 列の欄では 0。
#derive(Eq, Debug)
pub(all) struct FieldCell {
  view : CellView
  level : Int32
  /// 値を取ったセルの位置。差分で、式をこのセルからの相対の位置に直して比べるのに使う。
  at : @core.CellRef
}

///|
/// 見出しを除いた表の 1 行。cells は欄の順で、空のセルは入れない。
#derive(Eq, Debug)
pub(all) struct TableRow {
  /// 0 から数えた行の番号。CLI は 1 を足して Excel の行の番号にする。
  row_index : Int32
  cells : Array[(String, FlatValue)]
  /// 複数の列にまたがる欄の、値を取った列の位置。
  levels : Array[(String, Int32)]
}

///|
#derive(Eq, Debug)
pub(all) struct Table {
  header : HeaderRows
  columns : Array[Column]
  rows : Array[TableRow]
  /// キーの欄が続けて空になり、表を終えた行（0 から数える。この行から下は読まない）。終えなければ None。
  end : Int32?
  /// --key を解決した見出し（子の名前で渡しても、cells のキーと同じ見出しの全体）。キーを渡さなければ None。
  key : String?
}

///|
/// 見出しと、見出しより下の行のセル。table と diff_keyed が共有する。
priv struct Grid {
  header : HeaderRows
  columns : Array[Column]
  /// (行の番号, 欄ごとのセル（columns と同じ位置。空のセルは None）)。すべて空の行は入れない。
  rows : Array[(Int32, Array[FieldCell?])]
  end : Int32?
  /// キーの欄が、計算の結果を持たない式の行。
  uncomputed_keys : Array[Int32]
}

///|
/// 表で値として数えるセル。値の無いセル、式の結果の無いセル（保存された計算の結果が無い式）、
/// 空の文字列のセルは数えない。空の文字列は画面では空に見え、補助の列の式が並ぶと中身が埋もれるため。
/// 表の行、欄の値、見出しの行の探し方、キーの空の判定は、どれもこの関数を通す。
fn value_cell(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  at : @core.CellRef,
) -> CellView? {
  match cell_view(wb, sheet, at) {
    Some({ value: Empty | Text(""), .. }) => None
    other => other
  }
}

///|
/// 見出しの 1 つの段の文字。日付は `yyyy-mm-dd`。
fn header_text(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  src : @core.CellRef,
) -> String {
  match value_cell(wb, sheet, src) {
    Some(v) =>
      match v.flat() {
        Some(FlatDate(d)) => d
        _ => v.text
      }
    None => ""
  }
}

///|
/// 範囲の中で、最初に値のあるセルを持つ行。見出しの行を省いたときに使う。
pub fn first_row_with_value(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  area : @core.Range,
) -> Int32? {
  for row in area.start.row..<=area.end.row {
    for col in area.start.col..<=area.end.col {
      if value_cell(wb, sheet, { row, col, }) is Some(_) {
        return Some(row)
      }
    }
  }
  None
}

///|
/// 見出しのセルの文字。結合の中のセルは結合の左上の文字、日付は `yyyy-mm-dd`。空なら None。
/// 表の見出しと、cf の from_header と to_header が使う。
pub fn header_value(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  at : @core.CellRef,
) -> String? {
  let src = match sheet.merge_at(at) {
    Some(m) => m.start
    None => at
  }
  match header_text(wb, sheet, src) {
    "" => None
    t => Some(t)
  }
}

///|
/// 欄と見出しの文字を決める。
/// - 見出しの最下段のセルを含む結合が横に 2 列以上あれば、その列を 1 つの欄にする。欄は limit_col の列で切る
/// - 最下段の文字（縦に結合していれば結合の左上の文字）を leaf にする
/// - 上の段のセルは、横に結合して 2 列以上をまたぐときだけ親として前に "/" でつなぐ。結合していない文字や、
///   1 列だけの縦の結合は、上にあっても親にしない（表のタイトルや注記が名前に混ざらないように）
/// - 見出しが空の欄は、最初の列の綴りを括弧に入れたもの（`(F)`）
/// - ほかの欄と同じ見出しになれば、最初の列の綴りを足す（`開始 (G)`）。それでも重なれば番号も足す
fn header_columns(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  header : HeaderRows,
  from_col : Int32,
  to_col : Int32,
  limit_col : Int32,
) -> Array[Column] {
  let taken : Map[String, Bool] = Map([])
  let out = []
  let mut col = from_col
  while col <= to_col {
    let bottom : @core.CellRef = { row: header.last, col, }
    let bottom_merge = sheet.merge_at(bottom)
    let end = match bottom_merge {
      Some(m) if m.end.col > col =>
        if m.end.col < limit_col {
          m.end.col
        } else {
          limit_col
        }
      _ => col
    }
    // 親: 上の段の、横に結合して子の列をまたぐ見出し。同じ結合が縦に続く段は 1 回だけ数える
    let parts = []
    let mut last_parent : @core.CellRef? = None
    let is_parent = (m : @core.Range) => {
      m.end.col > m.start.col && m.end.row < header.last
    }
    for row in header.first..<header.last {
      match sheet.merge_at({ row, col, }) {
        Some(m) if is_parent(m) && last_parent != Some(m.start) => {
          last_parent = Some(m.start)
          let t = header_text(wb, sheet, m.start)
          if t != "" {
            parts.push(t)
          }
        }
        _ => ()
      }
    }
    // 子: 最下段の文字。最下段が空なら、親でない上の段の文字のうち最も下のもの（2 段の見出しで、
    // 縦に結合せずに上の段にだけ書いた `ID` など）。親の段より上は見ない
    let mut leaf = header_text(
      wb,
      sheet,
      match bottom_merge {
        Some(m) => m.start
        None => bottom
      },
    )
    let mut row = header.last - 1
    while leaf == "" && row >= header.first {
      let at : @core.CellRef = { row, col, }
      match sheet.merge_at(at) {
        Some(m) if is_parent(m) => break
        Some(m) => leaf = header_text(wb, sheet, m.start)
        None => leaf = header_text(wb, sheet, at)
      }
      row -= 1
    }
    if leaf != "" {
      parts.push(leaf)
    }
    let letters = @core.col_to_letters(col)
    let base = if parts.is_empty() {
      "(" + letters + ")"
    } else {
      parts.join("/")
    }
    let mut name = base
    if taken.contains(name) {
      name = base + " (" + letters + ")"
    }
    let mut n = 2
    while taken.contains(name) {
      name = base + " (" + letters + " " + n.to_string() + ")"
      n += 1
    }
    taken.set(name, true)
    out.push({ from_col: col, to_col: end, header: name, leaf, })
    col = end + 1
  }
  out
}

///|
/// キーの欄の位置。見出しの全体が同じ欄を先に探し、無ければ最下段の見出し（leaf）が同じ欄が 1 つだけなら、それを使う。
fn key_index(
  columns : Array[Column],
  key : String,
  side : String,
) -> Result[Int32, ViewError] {
  for i, c in columns {
    if c.header == key {
      return Ok(i)
    }
  }
  let hits = []
  for i, c in columns {
    if c.leaf == key {
      hits.push(i)
    }
  }
  match hits {
    [i] => Ok(i)
    [] => Err(KeyNotFound(key, side))
    _ => Err(AmbiguousKey(key, side, hits.map(i => columns[i].header)))
  }
}

///|
/// 欄の値。欄の列を左から見て、最初に値のある列から取る。
fn field_cell(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  row : Int32,
  c : Column,
) -> FieldCell? {
  for col in c.from_col..<=c.to_col {
    if value_cell(wb, sheet, { row, col, }) is Some(view) {
      return Some({ view, level: col - c.from_col, at: { row, col, }, })
    }
  }
  None
}

///|
/// 欄の列に、計算の結果を持たない式のセル（保存されたファイルに値が無い式）があるか。
/// その欄の値は空でなく「分からない」ので、キーが空とは数えない。
fn uncomputed(sheet : @core.Sheet, row : Int32, c : Column) -> Bool {
  for col in c.from_col..<=c.to_col {
    if sheet.get({ row, col, }) is Some({ formula: Some(_), value: Empty, .. }) {
      return true
    }
  }
  false
}

///|
/// 欄ごとのセルを、(見出し, セル) の並びと、複数の列にまたがる欄の level の並びにする。表とキーの差分が共有する。
fn field_values(
  columns : Array[Column],
  cells : Array[FieldCell?],
) -> (Array[(String, CellView)], Array[(String, Int32)]) {
  let values = []
  let levels = []
  for i, c in cells {
    guard c is Some(fc) else { continue }
    let col = columns[i]
    values.push((col.header, fc.view))
    if col.spans() {
      levels.push((col.header, fc.level))
    }
  }
  (values, levels)
}

///|
/// キーの欄が、この行数だけ続けて空になったら表の終わりとする。1 行だけ空の行（工程の見出しの行など）は表に残す。
let key_empty_run_to_end : Int32 = 2

///|
/// 見出しの段と欄と、読む範囲。table と diff_keyed が、キーの位置を決める前に呼ぶ。
fn grid_columns(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  header : HeaderRows?,
  range : @core.Range?,
) -> Result[(HeaderRows, Array[Column], @core.Range), ViewError] {
  let area = match range {
    Some(r) => r
    None =>
      match sheet.used_range() {
        Some(r) => r
        None => return Err(NoHeaderRow)
      }
  }
  let header = match header {
    Some(h) => {
      guard h.first >= 0 && h.first <= h.last else {
        return Err(BadHeaderRows(h))
      }
      h
    }
    None =>
      match first_row_with_value(wb, sheet, area) {
        Some(r) => { first: r, last: r, }
        None => return Err(NoHeaderRow)
      }
  }
  // 範囲を省いたときは、見出しの結合が値のある列より右へ伸びても欄を切らない
  // （値の無い右の列を持つ版と持たない版で、欄の幅が変わらないように）。
  let limit_col = if range is Some(_) {
    area.end.col
  } else {
    @core.MAX_COLS - 1
  }
  let columns = header_columns(
    wb,
    sheet,
    header,
    area.start.col,
    area.end.col,
    limit_col,
  )
  Ok((header, columns, area))
}

///|
/// 見出しより下の行のセルを欄ごとに読む。key（欄の位置）を渡すと、キーの欄が続けて空になった所で終える。
fn grid_rows(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  header : HeaderRows,
  columns : Array[Column],
  area : @core.Range,
  key : Int32?,
) -> Grid {
  let rows = []
  // キーの欄が空の行が続いている間、表に入れるかを決めずに置いておく。
  let pending = []
  let mut end = None
  let first_row = if area.start.row > header.last {
    area.start.row
  } else {
    header.last + 1
  }
  for row in first_row..<=area.end.row {
    let cells = columns.map(c => field_cell(wb, sheet, row, c))
    match key {
      Some(k) if cells[k] is None && !uncomputed(sheet, row, columns[k]) => {
        pending.push((row, cells))
        if pending.length() >= key_empty_run_to_end {
          end = Some(pending[0].0)
          pending.clear()
          break
        }
        continue
      }
      _ => ()
    }
    for p in pending {
      if p.1.iter().any(c => c is Some(_)) {
        rows.push(p)
      }
    }
    pending.clear()
    if cells.iter().any(c => c is Some(_)) {
      rows.push((row, cells))
    }
  }
  for p in pending {
    if p.1.iter().any(c => c is Some(_)) {
      rows.push(p)
    }
  }
  let uncomputed_keys = match key {
    Some(k) =>
      rows
      .filter(r => r.1[k] is None && uncomputed(sheet, r.0, columns[k]))
      .map(r => r.0)
    None => []
  }
  { header, columns, rows, end, uncomputed_keys, }
}

///|
/// 1 つのブックの表の見出しと行。key を渡せば、その欄の位置も返す。table と text_table が通し、断る場合をそろえる。
fn keyed_grid(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  header : HeaderRows?,
  range : @core.Range?,
  key : String?,
) -> Result[(Grid, Int32?), ViewError] {
  let (header, columns, area) = match grid_columns(wb, sheet, header, range) {
    Ok(c) => c
    Err(e) => return Err(e)
  }
  let key_i = match key {
    None => None
    Some(k) =>
      match key_index(columns, k, "") {
        Ok(i) => Some(i)
        Err(e) => return Err(e)
      }
  }
  Ok((grid_rows(wb, sheet, header, columns, area, key_i), key_i))
}

///|
/// シートを見出し付きの表として読む。header（0 から数える）を省くと、範囲の中で最初に
/// 値のあるセルがある行を 1 段の見出しにする。range を省くと、シートのセルを含む最小の範囲。
/// key（見出しの全体か、一意な最下段の見出し）を渡すと、キーの欄が 2 行続けて空になった所で表を終える。
/// すべて空の行は返さない。縦に結合したセルは、左上のセルだけが値を持つ。
/// 値として数えないセル（value_cell）は入れない。
pub fn table(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  header? : HeaderRows,
  range? : @core.Range,
  key? : String,
) -> Result[Table, ViewError] {
  let (g, key_i) = match keyed_grid(wb, sheet, header, range, key) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let rows = g.rows.map(r => {
    let (row_index, cells) = r
    let (values, levels) = field_values(g.columns, cells)
    let flat = []
    for v in values {
      if v.1.flat() is Some(f) {
        flat.push((v.0, f))
      }
    }
    { row_index, cells: flat, levels, }
  })
  Ok({
    header: g.header,
    columns: g.columns,
    rows,
    end: g.end,
    key: key_i.map(i => g.columns[i].header),
  })
}

///|
/// 見出しの段の綴りが読めない理由。
#derive(Eq, Debug)
pub(all) enum HeaderRowsError {
  /// 1 から数える 10 進の行の番号でない（parse_row_number）。読めなかった綴りを持つ。
  BadRow(String)
  /// 始まりの行が終わりの行より後。
  Reversed
}

///|
/// 見出しの段の綴り `N` か `N:M`（Excel と同じく 1 から数える。N <= M）を、0 から数える HeaderRows にする。
/// CLI の `--header-rows` と、サーバーの `header_rows` が通す。
pub fn HeaderRows::parse(s : String) -> Result[HeaderRows, HeaderRowsError] {
  let row = (t : StringView) => {
    match parse_row_number(t) {
      Some(n) => Ok(n)
      None => Err(BadRow(t.to_string()))
    }
  }
  let (a, b) = match s.split_once(":") {
    Some((a, b)) => (a, b)
    None => (s[:], s[:])
  }
  let first = match row(a) {
    Ok(n) => n
    Err(e) => return Err(e)
  }
  let last = match row(b) {
    Ok(n) => n
    Err(e) => return Err(e)
  }
  guard first <= last else { return Err(Reversed) }
  Ok({ first, last, })
}

///|
/// Excel と同じく 1 から数える行の番号を、0 からの番号にする。10 進の数字だけを受け（`+3`、`0x3`、空を断る）、
/// 1 から Excel の行の上限（MAX_ROWS）まで。CLI の行の引数と、見出しの段（HeaderRows::parse）が通す。
pub fn parse_row_number(t : StringView) -> Int32? {
  guard t.length() > 0 &&
    t.length() <= 9 &&
    t.iter().all(c => c >= '0' && c <= '9') else {
    return None
  }
  let n = @string.parse_int(t, radix=10) catch { _ => return None }
  guard n >= 1 && n <= @core.MAX_ROWS else { return None }
  Some(n - 1)
}
