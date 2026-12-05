///|
/// xlsx のバイト列に書く。開いたときの部品を元にし、モデルで変わったセルの `<c>` だけを書き換える。
///
/// - 変わったかどうかは、元のシートの部品を読み直したセルと、今のモデルのセルを比べて決める
/// - 変わっていない `<c>`、行、部品は、元の文字（圧縮したバイト列）のまま写す。何も変えていなければ元と同じバイト列
/// - 式の文字が変わっていないセルは、元の `<f>` をそのまま写す（共有の式の si と ref も残る）
/// - 共有の式の基準のセルの式が変わったら、その組のほかのセルを、それぞれのセルの式に展開して書く
/// - 新しい文字は sharedStrings.xml の後ろに足し、新しい書式（cellXfs と numFmts）は styles.xml の後ろに足す
/// - セルを変えたら、calcChain.xml（と関係、[Content_Types].xml の項目）を消す。Excel は開いたときに作り直す
///
/// 値は、呼ぶ側が計算した値を書く（src/calc の Calc::set_cell で、変えたセルと下流だけを計算する）。
/// full_calc_on_load を true にすると、workbook.xml の calcPr に fullCalcOnLoad="1" を立て、Excel が開いたときに
/// 全部を計算し直させる。下流に計算できない式（Report.skipped）が残ったときだけ立てる。保存された値を作った
/// 道具と Excel の計算が違うブックで、変えていない式の値まで変わるため。
pub fn Book::save(
  self : Book,
  full_calc_on_load~ : Bool = false,
) -> Bytes raise XlsxError {
  let archive = self.archive.copy()
  let strings = StringTable::new(self.parts)
  let mut changed = false
  for i, p in self.parts.sheets {
    guard p is Some(part) && self.workbook.sheet_at(i) is Some(cur) else {
      continue
    }
    if save_sheet(archive, part, cur, self, strings) {
      changed = true
    }
  }
  if self.workbook.sheets().length() != self.parts.sheets.length() {
    raise fail(
      self.parts.workbook,
      "adding or removing sheets is not supported",
    )
  }
  let styles_changed = save_styles(archive, self.parts, self.workbook.styles)
  if strings.added.length() > 0 {
    save_shared_strings(archive, self.parts, strings)
  }
  if changed {
    remove_calc_chain(archive, self.parts.workbook)
  }
  if full_calc_on_load {
    set_full_calc_on_load(archive, self.parts.workbook)
  }
  if !changed && !styles_changed && !full_calc_on_load {
    // 何も変えていなければ、開いたときの zip をそのまま書く
    return @zip.write(self.archive, preserve=true) catch {
      e => raise fail("", "zip: \{e}")
    }
  }
  @zip.write(archive, preserve=true) catch {
    e => raise fail("", "zip: \{e}")
  }
}

///|
/// 1 枚のシートを書き戻す。変わったセルが無ければ部品に触れず false。
fn save_sheet(
  archive : @zip.Archive,
  part : String,
  cur : @core.Sheet,
  book : Book,
  strings : StringTable,
) -> Bool raise XlsxError {
  let layout = SheetLayout::new()
  let orig = @core.Sheet::new(cur.name())
  let shared = read_sheet(
    archive,
    part,
    orig,
    book.parts.strings,
    book.workbook.date_system(),
    layout~,
  )
  let (cells, forced) = changed_cells(orig, cur, shared)
  if cells.is_empty() {
    return false
  }
  let text = rewrite_sheet(part, layout, orig, cur, cells, forced, strings)
  let body = @utf8.encode(text)
  let bytes = if layout.bom { b"\xEF\xBB\xBF" + body } else { body }
  archive.replace(part, bytes) |> ignore
  true
}

///|
/// 元と今で違うセル（行、列の順）と、共有の式の組を展開して書くセル。
/// 基準のセルの式が変わった組は、組のほかのセルの `<f t="shared" si>` が指す式が無くなるので、
/// 組のセルを全部、それぞれの式で書き直す。
fn changed_cells(
  orig : @core.Sheet,
  cur : @core.Sheet,
  shared : SharedFormulas,
) -> (Array[@core.CellRef], Map[@core.CellRef, Bool]) {
  let set : Map[@core.CellRef, Bool] = Map([])
  for p in cur.cells() {
    if orig.get(p.0) != Some(p.1) {
      set.set(p.0, true)
    }
  }
  for p in orig.cells() {
    if cur.get(p.0) is None {
      set.set(p.0, true)
    }
  }
  let broken : Map[Int32, Bool] = Map([])
  for g in shared.groups {
    let (si, group) = g
    let before = orig.get(group.anchor).bind(c => c.formula)
    let after = cur.get(group.anchor).bind(c => c.formula)
    if before != after {
      broken.set(si, true)
    }
  }
  let forced : Map[@core.CellRef, Bool] = Map([])
  for m in shared.members {
    if broken.contains(m.1) {
      forced.set(m.0, true)
      set.set(m.0, true)
    }
  }
  let cells = set.keys().collect()
  cells.sort_by((a, b) => {
    if a.row != b.row {
      a.row.compare(b.row)
    } else {
      a.col.compare(b.col)
    }
  })
  (cells, forced)
}

///|
/// sheetData の中の、変わったセルを持つ行を書き換え、無かった行を行の番号の順の位置に足す。
fn rewrite_sheet(
  part : String,
  layout : SheetLayout,
  orig : @core.Sheet,
  cur : @core.Sheet,
  cells : Array[@core.CellRef],
  forced : Map[@core.CellRef, Bool],
  strings : StringTable,
) -> String raise XlsxError {
  guard layout.data is Some(data) else { raise fail(part, "no sheetData") }
  // 行ごとの、変わったセルの列（小さい順）
  let rows : Array[(Int32, Array[Int32])] = []
  for at in cells {
    match rows.last() {
      Some((r, cols)) if r == at.row => cols.push(at.col)
      _ => rows.push((at.row, [at.col]))
    }
  }
  let w : CellWriter = { part, layout, orig, cur, forced, strings, }
  let edits : Array[(Int32, Int32, String)] = []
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
  apply_edits(layout.src, edits)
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
/// 元の文字に、(始まり, 終わり, 置く文字) の編集を当てる。編集は文書の順に並び、重ならない。
fn apply_edits(src : String, edits : Array[(Int32, Int32, String)]) -> String {
  let buf = StringBuilder(capacity=src.length())
  let mut pos = 0
  for e in edits {
    let (start, end, text) = e
    buf.write_string(src.unsafe_substring(start=pos, end=start))
    buf.write_string(text)
    pos = end
  }
  buf.write_string(src.unsafe_substring(start=pos, end=src.length()))
  buf.to_string()
}

///|
/// 行と `<c>` を書くのに要るもの。
priv struct CellWriter {
  part : String
  layout : SheetLayout
  orig : @core.Sheet
  cur : @core.Sheet
  forced : Map[@core.CellRef, Bool]
  strings : StringTable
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
  if buf.to_string() == "" {
    return ""
  }
  "<row r=\"\{row + 1}\">" + buf.to_string() + "</row>"
}

///|
/// 元にあった行。変わったセルだけを書き換え、無かったセルを列の順の位置に足す。ほかの文字は元のまま。
fn CellWriter::row(
  self : CellWriter,
  rs : RowSpan,
  cols : Array[Int32],
) -> String raise XlsxError {
  let l = self.layout
  let (open, close) = match rs.span.close {
    Some(c) =>
      (l.slice(rs.span.start, rs.span.tag_end), l.slice(c, rs.span.end))
    None => open_close(l.slice(rs.span.start, rs.span.tag_end))
  }
  let inner_end = rs.span.close.unwrap_or(rs.span.tag_end)
  let buf = StringBuilder()
  buf.write_string(open)
  let mut pos = rs.span.tag_end
  let mut j = 0
  for c in rs.cells {
    while j < cols.length() && cols[j] < c.at.col {
      buf.write_string(self.cell({ row: rs.row, col: cols[j], }, None))
      j += 1
    }
    buf.write_string(l.slice(pos, c.span.start))
    if j < cols.length() && cols[j] == c.at.col {
      buf.write_string(self.cell(c.at, Some(c)))
      j += 1
    } else {
      buf.write_string(l.slice(c.span.start, c.span.end))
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
/// 1 つのセルの `<c>`。消えたセルと、値も式も書式も無いセルは空の文字。
/// 元の `<c>` の属性は r、s、t だけを書き直し、ほかの属性（cm、vm、ph）は書かない。
fn CellWriter::cell(
  self : CellWriter,
  at : @core.CellRef,
  span : CellSpan?,
) -> String raise XlsxError {
  guard self.cur.get(at) is Some(cell) else { return "" }
  let orig = self.orig.get(at)
  let raw_f = match span {
    Some({ formula: Some(f), .. }) => Some(self.layout.slice(f.start, f.end))
    _ => None
  }
  let same_formula = orig.map(o => o.formula) == Some(cell.formula)
  let f = match raw_f {
    Some(raw) if same_formula && !self.forced.contains(at) => Some(raw)
    _ =>
      match cell.formula {
        Some(formula) => Some(formula_xml(self.part, formula))
        None if raw_f is Some(_) && same_formula =>
          // 共有の式の組を展開するセルで、組の式をずらせなかったもの。書く式が無い
          raise fail(
            self.part,
            "cannot expand the shared formula at \{at.to_a1()}",
          )
        None => None
      }
  }
  let ref_attr = "<c r=\"\{at.to_a1()}\"" +
    (if cell.style != 0 { " s=\"\{cell.style}\"" } else { "" })
  let (kind, value) : (String?, String?) = match cell.value {
    Empty => (None, None)
    Number(x) => (None, Some(number_text(self.part, at, x)))
    Bool(b) => (Some("b"), Some(if b { "1" } else { "0" }))
    Error(e) => (Some("e"), Some(e.to_excel()))
    Text(s) =>
      if f is Some(_) {
        (Some("str"), Some(xml_text(self.part, encode_xstring(s))))
      } else if self.strings.has_part {
        (Some("s"), Some(self.strings.index(s).to_string()))
      } else {
        return ref_attr +
          " t=\"inlineStr\"><is><t xml:space=\"preserve\">" +
          xml_text(self.part, encode_xstring(s)) +
          "</t></is></c>"
      }
  }
  if f is None && value is None {
    return if cell.style != 0 { ref_attr + "/>" } else { "" }
  }
  let buf = StringBuilder()
  buf.write_string(ref_attr)
  if kind is Some(t) {
    buf.write_string(" t=\"\{t}\"")
  }
  buf.write_string(">")
  if f is Some(f) {
    buf.write_string(f)
  }
  if value is Some(v) {
    buf.write_string("<v>\{v}</v>")
  }
  buf.write_string("</c>")
  buf.to_string()
}

///|
fn formula_xml(part : String, f : @core.Formula) -> String raise XlsxError {
  let text = xml_text(part, f.text)
  match f.kind {
    Normal => "<f>" + text + "</f>"
    Array(r) => "<f t=\"array\" ref=\"\{r.to_a1()}\">" + text + "</f>"
  }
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
  base : Array[String]
  added : Array[String]
  /// 文字から番号。初めて引くときに作る
  mut lookup : Map[String, Int32]?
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
/// 文字の番号。表に無ければ後ろに足す。
fn StringTable::index(self : StringTable, s : String) -> Int32 {
  let lookup = match self.lookup {
    Some(m) => m
    None => {
      let m : Map[String, Int32] = Map([])
      for i, t in self.base {
        if !m.contains(t) {
          m.set(t, i)
        }
      }
      self.lookup = Some(m)
      m
    }
  }
  match lookup.get(s) {
    Some(i) => i
    None => {
      let i = self.base.length() + self.added.length()
      self.added.push(s)
      lookup.set(s, i)
      i
    }
  }
}

///|
/// 部品の文字（BOM の有無と、BOM を外した文字）。
fn part_text(
  archive : @zip.Archive,
  part : String,
) -> (Bool, String) raise XlsxError {
  guard part_bytes(archive, part) is Some(bytes) else {
    raise fail(part, "part not found")
  }
  @xml.decode_utf8(bytes) catch {
    e => raise fail(part, "\{e}")
  }
}

///|
fn put_text(
  archive : @zip.Archive,
  part : String,
  bom : Bool,
  text : String,
) -> Unit {
  let body = @utf8.encode(text)
  archive.replace(part, if bom { b"\xEF\xBB\xBF" + body } else { body })
  |> ignore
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
fn top_level(part : String, src : String) -> TopLevel raise XlsxError {
  let r = @xml.Reader(src)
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
          root_name = tag.name.to_owned()
        } else if depth == 1 {
          let attrs : Map[String, String] = Map([])
          for a in tag.attrs {
            attrs.set(a.name.to_owned(), a.value())
          }
          let c : TopChild = {
            name: local_name(tag.name).to_owned(),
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
/// 開始タグの文字の属性を、value に置き換えるか足す。属性の名前は前に空白のあるものだけを探す。
fn set_attr(tag : String, name : String, value : String) -> String {
  for q in ["\"", "'"] {
    let key = name + "=" + q
    for sp in [" ", "\n", "\t", "\r"] {
      match tag.find(sp + key) {
        Some(i) => {
          let start = i + sp.length() + key.length()
          let rest = tag.unsafe_substring(start~, end=tag.length())
          guard rest.find(q) is Some(len) else { return tag }
          return tag.unsafe_substring(start=0, end=start) +
            value +
            rest.unsafe_substring(start=len, end=rest.length())
        }
        None => ()
      }
    }
  }
  let close = if tag.has_suffix("/>") { 2 } else { 1 }
  let head = tag.unsafe_substring(start=0, end=tag.length() - close)
  head.trim_end().to_owned() +
  " " +
  name +
  "=\"" +
  value +
  "\"" +
  tag.unsafe_substring(start=tag.length() - close, end=tag.length())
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
/// 足した文字を sharedStrings.xml の後ろに足し、uniqueCount を直す。count（参照の数）は数え直せないので外す。
fn save_shared_strings(
  archive : @zip.Archive,
  parts : BookParts,
  strings : StringTable,
) -> Unit raise XlsxError {
  guard parts.shared_strings is Some(part) else { return }
  let (bom, src) = part_text(archive, part)
  let top = top_level(part, src)
  let p = prefix_of(top.root_name)
  let added = StringBuilder()
  for s in strings.added {
    added.write_string(
      "<\{p}si><\{p}t xml:space=\"preserve\">" +
      xml_text(part, encode_xstring(s)) +
      "</\{p}t></\{p}si>",
    )
  }
  let total = (strings.base.length() + strings.added.length()).to_string()
  let root_tag = remove_attr(
    set_attr(
      src.unsafe_substring(start=top.root.start, end=top.root.tag_end),
      "uniqueCount",
      total,
    ),
    "count",
  )
  let (open, close) = match top.root.close {
    Some(c) => (root_tag, src.unsafe_substring(start=c, end=top.root.end))
    None => open_close(root_tag)
  }
  let inner_end = top.root.close.unwrap_or(top.root.tag_end)
  let text = src.unsafe_substring(start=0, end=top.root.start) +
    open +
    src.unsafe_substring(start=top.root.tag_end, end=inner_end) +
    added.to_string() +
    close +
    src.unsafe_substring(start=top.root.end, end=src.length())
  put_text(archive, part, bom, text)
}

///|
/// 開始タグの文字から属性を外す。無ければそのまま。
fn remove_attr(tag : String, name : String) -> String {
  for q in ["\"", "'"] {
    for sp in [" ", "\n", "\t", "\r"] {
      let key = sp + name + "=" + q
      match tag.find(key) {
        Some(i) => {
          let rest_start = i + key.length()
          let rest = tag.unsafe_substring(start=rest_start, end=tag.length())
          guard rest.find(q) is Some(len) else { return tag }
          return tag.unsafe_substring(start=0, end=i) +
            rest.unsafe_substring(start=len + 1, end=rest.length())
        }
        None => ()
      }
    }
  }
  tag
}

///|
/// モデルに足した書式（cellXfs の xf と、組み込みでない表示の形式）を styles.xml の後ろに足す。
/// 足すものが無ければ false。フォントと塗りを足したモデルは書けないので断る。
fn save_styles(
  archive : @zip.Archive,
  parts : BookParts,
  styles : @core.StyleTable,
) -> Bool raise XlsxError {
  let new_xfs = styles.cell_formats.length() - parts.cell_formats
  let new_fmts = styles
    .custom_num_fmts()
    .filter(p => !parts.num_fmts.contains(p.0))
  if new_xfs <= 0 && new_fmts.is_empty() {
    return false
  }
  guard parts.styles is Some(part) else {
    raise fail("", "the workbook has no styles part to add formats to")
  }
  guard styles.fonts.length() == parts.fonts &&
    styles.fills.length() == parts.fills else {
    raise fail(part, "adding fonts or fills is not supported")
  }
  let (bom, src) = part_text(archive, part)
  let top = top_level(part, src)
  let p = prefix_of(top.root_name)
  let edits : Array[(Int32, Int32, String)] = []
  // (要素, 足す子の文字, 足した後の数)
  let append = (name : String, items : String, count : Int32) => {
    match top.children.search_by(c => c.name == name) {
      Some(i) => {
        let c = top.children[i]
        let tag = set_attr(
          src.unsafe_substring(start=c.span.start, end=c.span.tag_end),
          "count",
          count.to_string(),
        )
        match c.span.close {
          Some(close) => {
            edits.push((c.span.start, c.span.tag_end, tag))
            edits.push((close, close, items))
          }
          None => {
            let (open, end_tag) = open_close(tag)
            edits.push((c.span.start, c.span.end, open + items + end_tag))
          }
        }
        true
      }
      None => false
    }
  }
  if !new_fmts.is_empty() {
    let items = StringBuilder()
    for f in new_fmts {
      let code = @xml.escape_attr(f.1, Double) catch {
        e => raise fail(part, "cannot write numFmt: \{e}")
      }
      items.write_string(
        "<\{p}numFmt numFmtId=\"\{f.0}\" formatCode=\"\{code}\"/>",
      )
    }
    let count = parts.num_fmts.length() + new_fmts.length()
    if !append("numFmts", items.to_string(), count) {
      // numFmts は styleSheet の最初の子
      let at = match top.children {
        [c, ..] => c.span.start
        [] => top.root.close.unwrap_or(top.root.tag_end)
      }
      edits.push(
        (
          at,
          at,
          "<\{p}numFmts count=\"\{count}\">\{items.to_string()}</\{p}numFmts>",
        ),
      )
    }
  }
  if new_xfs > 0 {
    let items = StringBuilder()
    for f in styles.cell_formats[parts.cell_formats:] {
      // FIXME: core の CellFormat は罫線と配置を持たないので、足した xf は罫線 0 になる
      items.write_string(
        "<\{p}xf numFmtId=\"\{f.num_fmt_id}\" fontId=\"\{f.font_id}\" fillId=\"\{f.fill_id}\" borderId=\"0\" xfId=\"0\"" +
        (if f.num_fmt_id != 0 { " applyNumberFormat=\"1\"" } else { "" }) +
        (if f.font_id != 0 { " applyFont=\"1\"" } else { "" }) +
        (if f.fill_id != 0 { " applyFill=\"1\"" } else { "" }) +
        "/>",
      )
    }
    if !append("cellXfs", items.to_string(), styles.cell_formats.length()) {
      raise fail(part, "no cellXfs")
    }
  }
  edits.sort_by_key(e => e.0)
  put_text(archive, part, bom, apply_edits(src, edits))
  true
}

///|
/// calcChain.xml と、それを指す関係と [Content_Types].xml の項目を消す。無ければ何もしない。
fn remove_calc_chain(
  archive : @zip.Archive,
  workbook_part : String,
) -> Unit raise XlsxError {
  let rels = read_rels(archive, workbook_part)
  guard rels.search_by(r => rel_kind(r) == "calcChain") is Some(i) else {
    return
  }
  let rel = rels[i]
  archive.remove(rel.target) |> ignore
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
  archive : @zip.Archive,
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
  archive : @zip.Archive,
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
        set_attr(
          src.unsafe_substring(start=c.span.start, end=c.span.tag_end),
          "fullCalcOnLoad",
          "1",
        ),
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
