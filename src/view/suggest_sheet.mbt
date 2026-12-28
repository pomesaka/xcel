///|
/// xcel check の段 B の規則（セルとシートの属性だけで決まる 12 個）。式の規則（1 と 2）は suggest.mbt。
/// 設計は docs/design/book-lint-and-fit.md の「規則の登録と表の形」。列の規則は、表の形（段 D）の前なのでシートの列で数える。

///|
/// シート sheet の、段 B の規則の提案。rules に無い規則は探さない。並べ替えは呼ぶ側（suggestions）がする。
fn sheet_suggestions(
  book : @core.Workbook,
  sheet : @core.Sheet,
  rules : Array[CheckRule],
  hyperlinks : Array[(@core.Range, String)],
) -> Array[Suggestion] {
  let name = sheet.name()
  let out : Array[Suggestion] = []
  let on = (r : CheckRule) => rules.contains(r)
  let merges = sheet.merges()
  if on(MergedCells) &&
    sheet_hits_counted(name, merges, merges.length()) is Some(h) {
    out.push(MergedCells(h))
  }
  if on(HiddenLines) && hidden_line_hits(sheet) is Some(h) {
    out.push(h)
  }
  if on(DefaultSheetName) && default_sheet_name(name) {
    out.push(DefaultSheetName(sheet=name))
  }
  if on(EmptySheet) && empty_sheet(book, sheet) {
    out.push(EmptySheet(sheet=name))
  }
  if on(NumberAsText) || on(PaddingSpaces) {
    let (numbers, padded) = text_cells(book, sheet)
    if on(NumberAsText) {
      out.append(column_hits(name, numbers).map(h => NumberAsText(h)))
    }
    if on(PaddingSpaces) {
      out.append(column_hits(name, padded).map(h => PaddingSpaces(h)))
    }
  }
  if on(LeadingDecimalPoint) {
    out.append(
      column_hits(name, leading_decimal_cells(book, sheet)).map(h => {
        LeadingDecimalPoint(h)
      }),
    )
  }
  if on(MissingThousandsSeparator) {
    out.append(
      column_hits(name, missing_separator_cells(book, sheet)).map(h => {
        MissingThousandsSeparator(h)
      }),
    )
  }
  if on(UnitInCell) {
    out.append(unit_columns(sheet))
  }
  if on(NumberInTextColumn) {
    out.append(
      column_hits(name, number_in_text_cells(book, sheet)).map(h => {
        NumberInTextColumn(h)
      }),
    )
  }
  if on(ItalicOrUnderline) &&
    sheet_hits(name, runs(italic_cells(book, sheet))) is Some(h) {
    out.push(ItalicOrUnderline(h))
  }
  if on(UnstyledLink) &&
    sheet_hits(name, runs(unstyled_link_cells(book, sheet, hyperlinks)))
    is Some(h) {
    out.push(UnstyledLink(h))
  }
  if on(HeavyBorders) &&
    sheet_hits(name, runs(heavy_border_cells(book, sheet))) is Some(h) {
    out.push(HeavyBorders(h))
  }
  if on(LowContrast) &&
    sheet_hits(name, runs(low_contrast_cells(book, sheet))) is Some(h) {
    out.push(LowContrast(h))
  }
  if on(DoubledBottomBorder) {
    let hits = doubled_bottom_cells(book, sheet).map(d => d.at)
    let mut i = 0
    while i < hits.length() {
      let row = hits[i].row
      let mut j = i
      while j < hits.length() && hits[j].row == row {
        j += 1
      }
      let in_row = hits[i:j].to_owned()
      out.push(
        DoubledBottomBorder(
          sheet=name,
          row~,
          count=in_row.length(),
          samples=runs(in_row).iter().take(5).collect(),
        ),
      )
      i = j
    }
  }
  out
}

///|
/// doubled-bottom-border の当たるセル。inner は直した後の下の辺（1 つ上の行の同じ列の下の辺。無ければ None で、消す）。
priv struct DoubledBottom {
  at : @core.CellRef
  inner : @core.BorderSide?
}

///|
/// doubled-bottom-border の当たるセルを、行、列の順に。セル (r, c) は、次の全部がそろうと当たる。1 行目は当たらない。
/// - (r, c) の下の辺に線がある
/// - (r + 1, c) が (r, c) と、表示の形式のほかは同じ見た目（insert-rows は上の行の書式を写すので、写した行はこうなる。
///   写した後に set が打った形の表示の形式（`1,234`、日付）を足すと書式の番号は変わるので、番号では比べない）
/// - (r - 1, c) が (r, c) と、下の辺のほかは同じ見た目で、下の辺だけが違う。(r - 1, c) の下の辺が表の内側の線で、
///   (r, c) の下の辺が閉じの線とみなせる
/// 見出しの行の下の最初のデータの行は、見出しと見た目が違うので当たらない。全部の行に同じ下線がある表も当たらない。
/// データの行が 1 行だけの表に足した 2 行は、内側の線を決められないので当たらない（FIXME: 拾い方を決める）。
/// WHY insert-rows で線を移さない: 行の挿入は Excel の挿入の写しで、人の画面も同じ口を使う。どの線を閉じの線と見るかを
/// 挿入に入れると、見出しの下の線も動かしうる。挿入は Excel のままにし、後から check と fix で直す。
fn doubled_bottom_cells(
  book : @core.Workbook,
  sheet : @core.Sheet,
) -> Array[DoubledBottom] {
  let st = book.styles
  let style_at = (at : @core.CellRef) => {
    match sheet.get(at) {
      Some(c) => c.style
      None => 0
    }
  }
  let out : Array[DoubledBottom] = []
  for pair in sheet.cells() {
    let (at, cell) = pair
    guard at.row >= 1 && at.row + 1 < @core.MAX_ROWS && cell.style != 0 else {
      continue
    }
    let look = look_of(st, cell.style)
    guard look.border.bottom is Some(_) else { continue }
    let below = look_of(st, style_at({ ..at, row: at.row + 1, }))
    guard { ..below, num_fmt_id: 0, } == { ..look, num_fmt_id: 0, } else {
      continue
    }
    let above = look_of(st, style_at({ ..at, row: at.row - 1, }))
    guard above.border.bottom != look.border.bottom else { continue }
    let without_bottom = (l : Look) => {
      ..l,
      border: { ..l.border, bottom: None, },
      num_fmt_id: 0,
    }
    guard without_bottom(above) == without_bottom(look) else { continue }
    out.push({ at, inner: above.border.bottom, })
    // insert-rows で 2 行以上を足すと、同じ見た目の行が 3 行以上続く。続きの最後の行のほかを全部当て、1 回の fix で
    // 閉じの線を 1 本にする（続きの 2 行目からは上の行の下の辺が同じなので、上の条件では当たらない）
    let mut k = at.row + 1
    while k + 1 < @core.MAX_ROWS {
      let next = look_of(st, style_at({ ..at, row: k + 1, }))
      guard { ..next, num_fmt_id: 0, } == { ..look, num_fmt_id: 0, } else {
        break
      }
      out.push({ at: { ..at, row: k, }, inner: above.border.bottom, })
      k += 1
    }
  }
  // 続きの行を足したので、行、列の順に並べ直す
  out.sort_by_key(d => d.at)
  out
}

///|
/// 範囲の並びからシートの単位の件。count は範囲の中のセルの数。空なら None。
fn sheet_hits(name : String, ranges : Array[@core.Range]) -> SheetHits? {
  sheet_hits_counted(
    name,
    ranges,
    ranges.iter().map(cells_in).fold(init=0, (a, b) => a + b),
  )
}

///|
fn sheet_hits_counted(
  name : String,
  ranges : Array[@core.Range],
  count : Int32,
) -> SheetHits? {
  guard !ranges.is_empty() else { return None }
  Some({ sheet: name, count, samples: ranges.iter().take(5).collect(), })
}

///|
/// 範囲のセルの数。
fn cells_in(r : @core.Range) -> Int32 {
  (r.end.row - r.start.row + 1) * (r.end.col - r.start.col + 1)
}

///|
/// シートの単位の件の、返事の欄。
fn SheetHits::put_json(self : SheetHits, o : Map[String, Json]) -> Unit {
  o["sheet"] = Json::string(self.sheet)
  o["count"] = Json::number(self.count.to_double())
  o["samples"] = Json::array(self.samples.map(r => Json::string(r.to_a1())))
}

///|
/// 列の単位の件の、返事の欄。at は `C:C`。
fn ColumnHits::put_json(self : ColumnHits, o : Map[String, Json]) -> Unit {
  o["sheet"] = Json::string(self.sheet)
  o["at"] = Json::string(FixAt::Col(self.col).to_a1())
  o["count"] = Json::number(self.count.to_double())
  o["samples"] = Json::array(self.samples.map(r => Json::string(r.to_a1())))
}

///|
/// 番地の並び（行、列の順）を、同じ行で続いたセルの範囲にまとめる。帳票では全セルに当たる規則があり、セル 5 つの
/// samples では場所が分からないため。
fn runs(cells : Array[@core.CellRef]) -> Array[@core.Range] {
  let out : Array[@core.Range] = []
  for c in cells {
    match out.last() {
      Some(r) if r.end.row == c.row && r.end.col + 1 == c.col =>
        out[out.length() - 1] = { start: r.start, end: c, }
      _ => out.push({ start: c, end: c, })
    }
  }
  out
}

///|
/// 列ごとに、番地の並び（行、列の順）を縦に続いたセルの範囲にまとめ、列の単位の件にする。列の順。
fn column_hits(
  name : String,
  cells : Array[@core.CellRef],
) -> Array[ColumnHits] {
  let by_col : Map[Int32, Array[@core.CellRef]] = Map([])
  for c in cells {
    match by_col.get(c.col) {
      Some(a) => a.push(c)
      None => by_col[c.col] = [c]
    }
  }
  let cols = by_col.keys().collect()
  cols.sort()
  cols.map(col => {
    let cs = by_col[col]
    let ranges : Array[@core.Range] = []
    for c in cs {
      match ranges.last() {
        Some(r) if r.end.row + 1 == c.row =>
          ranges[ranges.length() - 1] = { start: r.start, end: c, }
        _ => ranges.push({ start: c, end: c, })
      }
    }
    {
      sheet: name,
      col,
      count: cs.length(),
      samples: ranges.iter().take(5).collect(),
    }
  })
}

///|
/// hidden-lines。手で隠した行と列。条件のあるオートフィルターで隠れた行は、絞り込みの結果なので数えない。
fn hidden_line_hits(sheet : @core.Sheet) -> Suggestion? {
  let rows = hidden_spans(sheet, Rows, by_hand=true)
  let cols = hidden_spans(sheet, Cols, by_hand=true)
  let count = [..rows, ..cols].fold(init=0, (n, s) => n + s.1 - s.0 + 1)
  guard count > 0 else { return None }
  let lines = span_names(rows, Rows)
  lines.append(span_names(cols, Cols))
  Some(
    HiddenLines(
      sheet=sheet.name(),
      count~,
      lines=lines.iter().take(5).collect(),
    ),
  )
}

///|
/// default-sheet-name。`Sheet` と ASCII の数字だけの名前（大文字と小文字は区別しない）。Excel と LibreOffice が新しい
/// シートに付ける名前で、中身を表さない。
fn default_sheet_name(name : String) -> Bool {
  let lower = @core.name_key(name)
  guard lower.has_prefix("sheet") else { return false }
  let rest = lower.clamped_view(start=5)
  rest.length() > 0 && rest.iter().all(c => c >= '0' && c <= '9')
}

///|
/// empty-sheet。値も式も無く、図（グラフ、画像、図形、フォームのコントロール。Sheet::has_drawings）も無いワークシート。
/// ブックのシートが 1 つだけなら出さない（消すとブックが開けない）。グラフ、ダイアログ、マクロのシートはセルを持たないので見ない。
fn empty_sheet(book : @core.Workbook, sheet : @core.Sheet) -> Bool {
  book.sheet_count() > 1 &&
  sheet.kind() is Worksheet &&
  !sheet.has_drawings() &&
  sheet.content_cells().take(1).count() == 0
}

///|
/// 列の見出しに番号やコードを表す語があれば、その列の数に読める文字は、文字で持つのが正しい（社員番号、郵便番号）。
/// 見出しは、同じ列で上にある最も近い、数に読めない文字（表の形を推すのは段 D）。
let code_words : Array[String] = [
  "番号", "コード", "ＩＤ", "ｉｄ", "郵便", "〒", "電話", "品番",
  "型番", "口座",
]

///|
/// 英字の語は、語の境（前後が英字でない）で比べる。部分一致だと "Width" の id、"Notes" の no、"Hotel" の tel に当たる。
let code_ascii_words : Array[String] = ["id", "no", "tel", "fax", "code"]

///|
fn code_label(label : String) -> Bool {
  let l = label.to_lower()
  if code_words.iter().any(k => l.contains(k)) {
    return true
  }
  // 英字の語に切る（英字でない文字で区切る）
  let words = []
  let buf = StringBuilder()
  for c in l {
    if c is ('a'..<='z') {
      buf.write_char(c)
    } else {
      words.push(buf.to_string())
      buf.reset()
    }
  }
  words.push(buf.to_string())
  words.iter().any(w => code_ascii_words.contains(w))
}

///|
/// 前後の半角と全角の空白を除いた文字。
fn trim_spaces(s : String) -> String {
  s.trim(chars=" \u{3000}").to_owned()
}

///|
/// number-as-text が当てない、文字で持つのが正しい数の綴り。先頭が 0 の 2 桁以上の整数（`007`、符号）と、有効桁が
/// 15 桁を超える数（数にすると 15 桁目より後が 0 になる。Microsoft の "Keeping leading zeros and large numbers"）。
/// FIXME: Excel のエラーチェック（数値が文字列として保存されている）が先頭の 0 を分けて扱うかは、文書を読めていない
fn keeps_digits(entry : String) -> Bool {
  let digits = entry.iter().filter(c => c >= '0' && c <= '9').collect()
  let int_part = entry.trim_start(chars="+-($").split(".").collect()[0].to_owned()
  let leading_zero = int_part.length() >= 2 && int_part.has_prefix("0")
  // 有効桁は、先頭と末尾の 0 を除いた数字の数（`1000000000000000000` も `1.0000000000000000` も数にして値が変わらない）
  let core_digits = String::from_iter(digits.iter().drop_while(c => c == '0')).trim_end(
    chars="0",
  )
  let significant = core_digits.length()
  leading_zero || significant > 15
}

///|
/// number-as-text と padding-spaces に当たるセル（行、列の順）。式の無い文字のセルを見る。表示の形式が文字（`@`）の
/// セルは、文字で持つと決めて書いたものなので、number-as-text に当てない。
fn text_cells(
  book : @core.Workbook,
  sheet : @core.Sheet,
) -> (Array[@core.CellRef], Array[@core.CellRef]) {
  let numbers = []
  let padded = []
  // 列ごとの、上にある最も近い数に読めない文字（見出しの代わり）
  let labels : Map[Int32, String] = Map([])
  for p in sheet.content_cells() {
    let (at, cell) = p
    guard cell.formula is None && cell.value is Text(t) else { continue }
    let trimmed = trim_spaces(t)
    let typed = parse_typed_number(trimmed)
    if typed is Some(_) &&
      !keeps_digits(trimmed) &&
      !labels.get(at.col).map(code_label).unwrap_or(false) &&
      !(format_summary(book, cell.style) is Some({ kind: TextKind, .. })) {
      numbers.push(at)
    }
    if typed is None && trimmed != "" {
      labels[at.col] = trimmed
    }
    if trimmed != "" && trimmed != t {
      padded.push(at)
    }
  }
  (numbers, padded)
}

///|
/// 書式 style の表示の形式の要約。読めない形式は None。
fn format_summary(book : @core.Workbook, style : Int32) -> @core.NumFmtSummary? {
  match book.styles.num_fmt_of(style) {
    Ok(f) => Some(f.summary())
    Err(_) => None
  }
}

///|
/// 数の値で、日付と時刻の表示でないセル（式の結果も含む）。
fn number_cells(
  book : @core.Workbook,
  sheet : @core.Sheet,
) -> Array[(@core.CellRef, Double, @core.NumFmtSummary)] {
  let out = []
  for p in sheet.content_cells() {
    let (at, cell) = p
    guard cell.value is Number(v) &&
      format_summary(book, cell.style) is Some(sum) &&
      sum.kind is (GeneralKind | NumberKind) else {
      continue
    }
    out.push((at, v, sum))
  }
  out
}

///|
/// number-in-text-column。列を、空のセル（値も式も無いセル）で区切った連なりに分け、文字のセルが数のセルより多い連なり
/// にある、横の揃えが標準（General。数は右に寄る）の数のセル。行、列の順。
/// - 文字は Text の値のセル（式の結果も。`=""` も、値があるので空でなく文字）
/// - 数は Number の値のセル（式の結果、日付も）と、number-as-text が拾う数に読める文字。後者は number-as-text の直しで
///   数になるので、直す前から数に数える（直す前と後で、当たるかを変えない）
/// - 真偽とエラーは Excel が中央に描くので、どちらにも数えない
/// - 隠した行と列のセルと、結合の中の左上以外のセルは見ない。数えず、区切りにもしない
/// converted が真なら（fix で number-as-text も直すとき）、当たる連なりの数に読める文字のうち揃えが標準のものも返す。
/// その直しで数になり、右に寄るため。
/// WHY 連なり: 1 つのシートに表を縦に積んだブックで、文字の表の下の数の表が、上の表の文字に負けて当たらないように。
/// 代わりに、空の行を挟まずに積んだ表は 1 つの連なりとして数える。
/// FIXME: 表の形（段 D）が入ったら、連なりでなく表の列で数える
fn number_in_text_cells(
  book : @core.Workbook,
  sheet : @core.Sheet,
  converted~ : Bool = false,
) -> Array[@core.CellRef] {
  let numeric_text : Set[@core.CellRef] = Set::from_array(
    text_cells(book, sheet).0,
  )
  let unseen = (at : @core.CellRef) => {
    sheet.row_hidden(at.row) ||
    sheet.column_hidden(at.col) ||
    (sheet.merge_at(at) is Some(m) && m.start != at)
  }
  // 列ごとの、見るセル（空でないもの）の行の順の並び
  let by_col : Map[Int32, Array[(@core.CellRef, @core.Cell)]] = Map([])
  for p in sheet.content_cells() {
    let (at, cell) = p
    guard !(cell.value is Empty && cell.formula is None) && !unseen(at) else {
      continue
    }
    by_col.get_or_init(at.col, () => []).push(p)
  }
  let out : Array[@core.CellRef] = []
  // 1 つの連なりの、文字が多ければ標準の揃えの数を out に積む
  let flush = (run : Array[(@core.CellRef, @core.Cell)]) => {
    let mut texts = 0
    let mut numbers = 0
    for p in run {
      match p.1.value {
        Text(_) if numeric_text.contains(p.0) => numbers += 1
        Text(_) => texts += 1
        Number(_) => numbers += 1
        _ => ()
      }
    }
    guard texts > numbers else { return }
    for p in run {
      let number = p.1.value is Number(_) ||
        (converted && numeric_text.contains(p.0))
      if number && look_of(book.styles, p.1.style).horizontal is General {
        out.push(p.0)
      }
    }
  }
  // 列 col の行 from から to の手前までに、見る空のセルがあるか
  let gap = (col : Int32, from : Int32, to : Int32) => {
    for r in from..<to {
      if !unseen({ row: r, col, }) {
        return true
      }
    }
    false
  }
  for col, cells in by_col {
    let run : Array[(@core.CellRef, @core.Cell)] = []
    for p in cells {
      // 前のセルとの間に、見る空のセルがあれば区切る
      if run.last() is Some((prev, _)) && gap(col, prev.row + 1, p.0.row) {
        flush(run)
        run.clear()
      }
      run.push(p)
    }
    flush(run)
  }
  out.sort()
  out
}

///|
/// leading-decimal-point。0 より大きく 1 より小さい絶対値を、整数の部分に 0 を出さずに見せるセル（`#.00` の `.50`）。
/// 形式の字句でなく、見せた文字で決める（`#.00`、`.00`、`#,###.##`、`?.00` のどれも同じに当たる）。
fn leading_decimal_cells(
  book : @core.Workbook,
  sheet : @core.Sheet,
) -> Array[@core.CellRef] {
  number_cells(book, sheet)
  .filter(p => {
    let (at, v, _) = p
    v.abs() > 0.0 &&
    v.abs() < 1.0 &&
    cell_view(book, sheet, at) is Some(view) &&
    bare_point(view.text)
  })
  .map(p => p.0)
}

///|
/// 見せた文字に、前に数字の無い小数点があるか（`.50`、`-.5`、`$.50`）。
fn bare_point(text : String) -> Bool {
  let cs = text.to_array()
  for i, c in cs {
    if c == '.' && i + 1 < cs.length() && cs[i + 1] is ('0'..<='9') {
      return i == 0 || !(cs[i - 1] is ('0'..<='9'))
    }
  }
  false
}

///|
/// missing-thousands-separator。絶対値 1000 以上の数で、形式が General か桁区切りの無い数の形式（百分率と指数は除く）。
/// 列の 1000 以上の数がどれも 1900〜2100 の整数なら、年の列とみて外す（年に桁区切りを付けると 2,024 になる）。
fn missing_separator_cells(
  book : @core.Workbook,
  sheet : @core.Sheet,
) -> Array[@core.CellRef] {
  let large = number_cells(book, sheet).filter(p => p.1.abs() >= 1000.0)
  let year_cols : Map[Int32, Bool] = Map([])
  for p in large {
    let (at, v, _) = p
    let year = v == v.floor() && v >= 1900.0 && v <= 2100.0
    year_cols[at.col] = year_cols.get(at.col).unwrap_or(true) && year
  }
  large
  .filter(p => {
    let (at, _, sum) = p
    !sum.thousands &&
    !sum.percent &&
    !sum.scientific &&
    !year_cols.get(at.col).unwrap_or(false)
  })
  .map(p => p.0)
}

///|
/// unit-in-cell が単位と見る語。数のすぐ後ろに書く単位（金額、重さ、長さ、数え方、時間）。`%` は数の後ろに空白を
/// 挟んだときだけ（`30%` は Excel が百分率の数として受けるので number-as-text が当てる）。
let units : Array[String] = [
  "円", "千円", "万円", "百万円", "億円", "ドル", "kg", "g", "t", "km",
  "m", "cm", "mm", "個", "件", "人", "名", "台", "本", "枚", "回", "歳",
  "時間", "分", "秒", "日", "ヶ月", "か月", "年", "%",
]

///|
/// 文字が「数＋単位」なら単位。数は set と同じ読み方で読める綴り。
fn unit_of(text : String) -> String? {
  let t = trim_spaces(text)
  for u in units {
    guard t.has_suffix(u) else { continue }
    let head = t.clamped_view(end=t.length() - u.length()).to_owned()
    let spaced = head != trim_spaces(head)
    if u == "%" && !spaced {
      continue
    }
    let num = trim_spaces(head)
    if num != "" && parse_typed_number(num) is Some(_) {
      return Some(u)
    }
  }
  None
}

///|
/// unit-in-cell。列ごとに、同じ単位の「数＋単位」の文字が 2 つ以上あれば 1 件。単位が混ざれば一番多い単位で数える
/// （同じ数なら units の先の単位）。
fn unit_columns(sheet : @core.Sheet) -> Array[Suggestion] {
  let name = sheet.name()
  let by_col : Map[Int32, Map[String, Array[@core.CellRef]]] = Map([])
  for p in sheet.content_cells() {
    let (at, cell) = p
    guard cell.formula is None && cell.value is Text(t) && unit_of(t) is Some(u) else {
      continue
    }
    let m = match by_col.get(at.col) {
      Some(m) => m
      None => {
        let m = Map([])
        by_col[at.col] = m
        m
      }
    }
    match m.get(u) {
      Some(a) => a.push(at)
      None => m[u] = [at]
    }
  }
  let out : Array[Suggestion] = []
  let cols = by_col.keys().collect()
  cols.sort()
  for col in cols {
    let m = by_col[col]
    let mut best : (String, Array[@core.CellRef])? = None
    for u in units {
      guard m.get(u) is Some(cs) else { continue }
      match best {
        Some((_, b)) if b.length() >= cs.length() => ()
        _ => best = Some((u, cs))
      }
    }
    guard best is Some((u, cs)) && cs.length() >= 2 else { continue }
    for h in column_hits(name, cs) {
      out.push(UnitInCell(h, unit=u))
    }
  }
  out
}

///|
/// unstyled-link。値か式のあるリンクのセル（いちばん外が HYPERLINK の式か、ハイパーリンクの部品の範囲の中）で、
/// フォントに下線が無いもの。色でなく下線で見るのは、テーマの色や独自の青をリンクの色と見分けられないため。
/// 値の文字が URL のセル（画面は ⌘-クリックで開く）は見ない。文字が URL に見えるので、書式が無くても分かる。
/// FIXME: italic-or-underline が下線も見るようにするときは、リンクのセルを外す。unstyled-link が付けた下線を消し合う
fn unstyled_link_cells(
  book : @core.Workbook,
  sheet : @core.Sheet,
  hyperlinks : Array[(@core.Range, String)],
) -> Array[@core.CellRef] {
  let cells = sheet.content_cells().collect()
  // 部品の範囲が覆う値のセル。範囲がセルの数より小さければ範囲のセルを引き、大きければ値のセルを範囲と比べる。
  // セルごとに部品の全部と比べると、セルごとにリンクを付けたシートで、セルの数の 2 乗になる
  let linked : Map[@core.CellRef, Bool] = Map([])
  for h in hyperlinks {
    let r = h.0
    let area = (r.end.row - r.start.row + 1).to_int64() *
      (r.end.col - r.start.col + 1).to_int64()
    if area <= cells.length().to_int64() {
      for row in r.start.row..<=r.end.row {
        for col in r.start.col..<=r.end.col {
          linked[{ row, col, }] = true
        }
      }
    } else {
      for p in cells {
        if r.contains(p.0) {
          linked[p.0] = true
        }
      }
    }
  }
  cells
  .filter(p => {
    let (at, cell) = p
    look_of(book.styles, cell.style).font.underline is None &&
    (linked.contains(at) || hyperlink_formula(cell))
  })
  .map(p => p.0)
}

///|
/// セルの式のいちばん外が HYPERLINK か。読めない式は違うと見る。
fn hyperlink_formula(cell : @core.Cell) -> Bool {
  guard cell.formula is Some(f) else { return false }
  let e = @formula.parse(f.text) catch { _ => return false }
  @formula.is_hyperlink(e)
}

///|
/// italic-or-underline。値か式のあるセルで、フォントが斜体。書式だけのセルは見ない（見えない）。
fn italic_cells(
  book : @core.Workbook,
  sheet : @core.Sheet,
) -> Array[@core.CellRef] {
  sheet
  .content_cells()
  .filter(p => look_of(book.styles, p.1.style).font.italic)
  .map(p => p.0)
  .collect()
}

///|
/// 太い線。Excel の線の太さで Thin より太いもの（中、太、二重と、中の太さの破線、斜めの破線）。
fn heavy(s : @core.LineStyle) -> Bool {
  s
  is (Medium
  | Thick
  | Double
  | MediumDashed
  | MediumDashDot
  | MediumDashDotDot
  | SlantDashDot)
}

///|
/// 格子と見るのに要る、値のあるセルの数と、4 辺とも線のあるセルの割合。小さい表は罫線で囲むのが普通なので数えない。
/// 公開のテスト用のブック 341 冊で、heavy-borders は 32 冊に当たり、見本は帳票の全セルの格子と見出しの太線だった
/// （2026-12-09）。小さい表を外す 20 と、ところどころ線の欠けた格子も拾う 0.9 は、それより細かく決める材料が無い
let grid_min_cells : Int32 = 20

///|
let grid_ratio : Double = 0.9

///|
/// heavy-borders。太い線の辺のあるセル（書式だけのセルも）と、値のあるセルの多くが 4 辺とも線の格子なら、その値の
/// あるセル。辺は、隣のセルの向かいの辺も数える（Excel は境の線を片方のセルにだけ書くことがある）。
priv struct BorderHits {
  /// 太い辺を持つセル（値の有無を問わない）
  heavy : Array[@core.CellRef]
  /// 格子と見たときの、4 辺とも線のある値のセル。格子でなければ空
  grid : Array[@core.CellRef]
}

///|
fn border_hits(book : @core.Workbook, sheet : @core.Sheet) -> BorderHits {
  let border_at = (at : @core.CellRef) => {
    match sheet.get(at) {
      Some(c) => look_of(book.styles, c.style).border
      None => @core.Border::none()
    }
  }
  let hits : Array[@core.CellRef] = []
  for p in sheet.cells() {
    let (at, _) = p
    let b = border_at(at)
    if [b.left, b.right, b.top, b.bottom]
      .iter()
      .any(s => s is Some(side) && heavy(side.style)) {
      hits.push(at)
    }
  }
  let content = sheet.content_cells().map(p => p.0).collect()
  let boxed = content.filter(at => {
    let b = border_at(at)
    let side = (
      mine : @core.BorderSide?,
      other : @core.CellRef,
      theirs : (@core.Border) -> @core.BorderSide?,
    ) => {
      mine is Some(_) ||
      (other.row >= 0 && other.col >= 0 && theirs(border_at(other)) is Some(_))
    }
    side(b.left, { row: at.row, col: at.col - 1, }, o => o.right) &&
    side(b.right, { row: at.row, col: at.col + 1, }, o => o.left) &&
    side(b.top, { row: at.row - 1, col: at.col, }, o => o.bottom) &&
    side(b.bottom, { row: at.row + 1, col: at.col, }, o => o.top)
  })
  let grid = if content.length() >= grid_min_cells &&
    boxed.length().to_double() >= grid_ratio * content.length().to_double() {
    boxed
  } else {
    []
  }
  { heavy: hits, grid, }
}

///|
/// heavy-borders の当たるセル（太い辺のセルと格子のセル。重なりは 1 つ）を番地の順に。
fn heavy_border_cells(
  book : @core.Workbook,
  sheet : @core.Sheet,
) -> Array[@core.CellRef] {
  let { heavy, grid, } = border_hits(book, sheet)
  let seen = @hashset.HashSet::from_array(heavy)
  let hits = heavy.copy()
  for at in grid {
    if !seen.contains(at) {
      hits.push(at)
    }
  }
  hits.sort()
  hits
}

///|
/// `#RRGGBB` の相対輝度（WCAG 2.x）。
fn luminance(hex : String) -> Double? {
  let h = hex.trim_start(chars="#").to_owned()
  guard h.length() == 6 else { return None }
  let channel = (i : Int32) => {
    let v = (@string.parse_int(h.clamped_view(start=i, end=i + 2), radix=16) catch {
        _ => return None
      }).to_double() /
      255.0
    Some(
      if v <= 0.03928 {
        v / 12.92
      } else {
        @math.pow((v + 0.055) / 1.055, 2.4)
      },
    )
  }
  guard channel(0) is Some(r) && channel(2) is Some(g) && channel(4) is Some(b) else {
    return None
  }
  Some(0.2126 * r + 0.7152 * g + 0.0722 * b)
}

///|
/// 2 色のコントラスト比（WCAG 2.x、1〜21）。読めない色は None。
fn contrast_ratio(fg : String, bg : String) -> Double? {
  guard luminance(fg) is Some(a) && luminance(bg) is Some(b) else {
    return None
  }
  let (hi, lo) = if a > b { (a, b) } else { (b, a) }
  Some((hi + 0.05) / (lo + 0.05))
}

///|
/// low-contrast の閾値。WCAG の大きな文字と UI の部品の 3:1。本文の 4.5:1 にすると、白地に灰（`#808080`、3.95:1）で
/// 書いた補足の文字まで当たる。灰の補足はわざと目立たなくした書き方で、直す相手でない。3:1 より下は、白地に薄い黄や
/// 薄い灰のような、読めない色（公開のテスト用のブック 341 冊で 18 冊）
let min_contrast : Double = 3.0

///|
/// low-contrast。値か式のあるセルで、文字の色と塗りの色のコントラスト比が min_contrast より小さい。自動の文字は黒、
/// 塗りの無いセルは白。テーマや番号の色を解けないセルと、模様の塗りのセルは見ない。
fn low_contrast_cells(
  book : @core.Workbook,
  sheet : @core.Sheet,
) -> Array[@core.CellRef] {
  let ctx = book.styles.colors()
  let out = []
  for p in sheet.content_cells() {
    let (at, cell) = p
    let look = look_of(book.styles, cell.style)
    let fg = match look.font.color {
      None | Some(Auto) => Some("#000000")
      Some(c) => c.to_hex(ctx)
    }
    let bg = match look.fill {
      NoFill => Some("#FFFFFF")
      Solid(c) => c.to_hex(ctx)
      Other(_) => None
    }
    guard fg is Some(fg) && bg is Some(bg) else { continue }
    if contrast_ratio(fg, bg) is Some(r) && r < min_contrast {
      out.push(at)
    }
  }
  out
}
