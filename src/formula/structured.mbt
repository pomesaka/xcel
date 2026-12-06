///|
/// 構造化参照（Excel の表の名前と列の名前で範囲を指す参照）の構文解析、印字、評価。
///
/// 根拠: [MS-XLSX] 2.2.2 Formulas の structure-reference
/// （https://learn.microsoft.com/en-us/openspecs/office_standards/ms-xlsx/3d025add-118d-4413-9856-ab65712ec1b0 ）と、
/// "Using structured references with Excel tables"
/// （https://support.microsoft.com/en-us/office/using-structured-references-with-excel-tables-f5ed2452-2337-4f71-bed3-c8ae6d2b276e ）。
/// 列の名前の中の `'`、`[`、`]`、`#`、`@` は `'` で逃がす。キーワードは大文字小文字を区別しない。
/// 画面で打つ `@` の綴り（`T1[@a]`、`[@[a]:[b]]`）は [#This Row] の組として読み、ファイルの綴りで書く。

///|
/// `[` の位置から構造化参照を読む。table は `[` の前の表の名前（省いた形は None）。
fn Parser::structured(self : Parser, table : String?) -> Expr raise ParseError {
  let start = self.pos
  self.pos += 1
  let r = if self.eat_raw("]") {
    { table, items: Data, cols: None, }
  } else {
    match self.peek() {
      Some('[') | Some(' ') => {
        let (items, cols) = self.inner_reference(start)
        { table, items, cols, }
      }
      Some('#') => {
        let k = self.keyword(start)
        self.expect_raw("]", start)
        { table, items: k, cols: None, }
      }
      Some('@') => {
        self.pos += 1
        let cols = if self.eat_raw("]") {
          None
        } else if self.peek() == Some('[') {
          let c = self.column_spec(start)
          self.expect_raw("]", start)
          Some(c)
        } else {
          let c = self.column_name(start, simple=true)
          self.expect_raw("]", start)
          Some((c, c))
        }
        { table, items: ThisRow, cols, }
      }
      _ => {
        let c = self.column_name(start, simple=true)
        self.expect_raw("]", start)
        { table, items: Data, cols: Some((c, c)), }
      }
    }
  }
  Structured(r)
}

///|
/// 空白を読み飛ばさずに s を読む。
fn Parser::eat_raw(self : Parser, s : String) -> Bool {
  if self.at(s) {
    self.pos += s.length()
    true
  } else {
    false
  }
}

///|
fn Parser::expect_raw(
  self : Parser,
  s : String,
  start : Int32,
) -> Unit raise ParseError {
  if !self.eat_raw(s) {
    self.pos = start
    self.fail("構造化参照が読めない（'\{s}' が要る）")
  }
}

///|
/// `[[#Headers],[#Data],[a]:[b]]` の外側の `[` の後ろから、閉じる `]` までを読む。
/// キーワードを先に、列を後に書く。括弧とコンマの前後の空白は読み飛ばす。
fn Parser::inner_reference(
  self : Parser,
  start : Int32,
) -> (TableItems, (String, String)?) raise ParseError {
  let keywords : Array[TableItems] = []
  let mut cols : (String, String)? = None
  while true {
    self.skip_ws()
    if cols is Some(_) || self.peek() != Some('[') {
      self.pos = start
      self.fail("構造化参照が読めない")
    }
    if self.peek_at(self.pos + 1) == Some('#') {
      self.pos += 1
      keywords.push(self.keyword(start))
      self.expect_raw("]", start)
    } else {
      cols = Some(self.column_spec(start))
    }
    self.skip_ws()
    if self.eat_raw(",") {
      continue
    }
    self.expect_raw("]", start)
    break
  }
  let items : TableItems = match keywords {
    [] => Data
    [k] => k
    [Headers, Data] => HeadersData
    [Data, Totals] => DataTotals
    _ => {
      self.pos = start
      self.fail("構造化参照のキーワードの組が許されない")
      Data
    }
  }
  (items, cols)
}

///|
/// `[a]` か `[a]:[b]` を読む。`[` の位置から。
fn Parser::column_spec(
  self : Parser,
  start : Int32,
) -> (String, String) raise ParseError {
  self.expect_raw("[", start)
  let a = self.column_name(start, simple=false)
  self.expect_raw("]", start)
  if !self.eat_raw(":") {
    return (a, a)
  }
  self.expect_raw("[", start)
  let b = self.column_name(start, simple=false)
  self.expect_raw("]", start)
  (a, b)
}

///|
/// `#All` などのキーワードを、閉じる `]` の手前まで読む。
fn Parser::keyword(self : Parser, start : Int32) -> TableItems raise ParseError {
  let from = self.pos
  while self.pos < self.src.length() && self.src[self.pos] != ']' {
    self.pos += 1
  }
  match String::from_array(self.src[from:self.pos]).to_lower() {
    "#all" => All
    "#data" => Data
    "#headers" => Headers
    "#totals" => Totals
    "#this row" => ThisRow
    _ => {
      self.pos = start
      self.fail("構造化参照のキーワードが読めない")
      Data
    }
  }
}

///|
/// 列の名前を、逃がしていない `]` の手前まで読む。`'` は次の 1 文字をそのまま名前に入れる。
/// simple は `T1[a]` の形で、逃がしていない `[`、`:`、`,` を断る（列の範囲は `T1[[a]:[b]]` と書く）。
fn Parser::column_name(
  self : Parser,
  start : Int32,
  simple~ : Bool,
) -> String raise ParseError {
  let buf = StringBuilder()
  while self.pos < self.src.length() {
    let c = self.src[self.pos]
    if c == '\'' && self.pos + 1 < self.src.length() {
      buf.write_char(self.src[self.pos + 1])
      self.pos += 2
      continue
    }
    if c == ']' {
      break
    }
    if c == '[' || (simple && breaks_simple_column(c)) {
      self.pos = start
      self.fail("構造化参照の列の名前が読めない")
    }
    buf.write_char(c)
    self.pos += 1
  }
  let name = buf.to_string()
  if name.is_empty() {
    self.pos = start
    self.fail("構造化参照の列の名前が空")
  }
  name
}

///|
/// ファイルの綴りで書く。キーワードの無い 1 列は `T1[a]`、全部の列のデータは `T1[]`。
fn write_structured(buf : StringBuilder, r : StructuredRef) -> Unit {
  if r.table is Some(t) {
    buf.write_string(t)
  }
  let keywords = match r.items {
    Data => []
    All => ["#All"]
    Headers => ["#Headers"]
    Totals => ["#Totals"]
    ThisRow => ["#This Row"]
    HeadersData => ["#Headers", "#Data"]
    DataTotals => ["#Data", "#Totals"]
  }
  match (keywords, r.cols) {
    ([], None) => buf.write_string("[]")
    ([], Some((a, b))) if a == b && fits_simple_column(a) => {
      buf.write_char('[')
      write_column_name(buf, a)
      buf.write_char(']')
    }
    ([k], None) => buf.write_string("[\{k}]")
    _ => {
      buf.write_char('[')
      for i, k in keywords {
        if i > 0 {
          buf.write_char(',')
        }
        buf.write_string("[\{k}]")
      }
      if r.cols is Some((a, b)) {
        if keywords.length() > 0 {
          buf.write_char(',')
        }
        buf.write_char('[')
        write_column_name(buf, a)
        buf.write_char(']')
        if a != b {
          buf.write_string(":[")
          write_column_name(buf, b)
          buf.write_char(']')
        }
      }
      buf.write_char(']')
    }
  }
}

///|
/// `T1[a]` の形の列の名前に、逃がさずには書けない文字（列の範囲とコンマの区切りに読める）。`'` で逃がす文字
/// （`'`、`[`、`]`、`#`、`@`）とは別に、この形を読む側（column_name）が断り、書く側は `T1[[a]]` の形にする。
fn breaks_simple_column(c : Char) -> Bool {
  c == ':' || c == ','
}

///|
/// 列の名前を `T1[a]` の形で書けるか。先頭の空白は、`T1[ [a]]` の括弧の前の空白に読めるので書けない。
fn fits_simple_column(name : String) -> Bool {
  !name.has_prefix(" ") && !name.iter().any(breaks_simple_column)
}

///|
fn write_column_name(buf : StringBuilder, name : String) -> Unit {
  for c in name {
    if c is ('\'' | '[' | ']' | '#' | '@') {
      buf.write_char('\'')
    }
    buf.write_char(c)
  }
}

///|
/// 構造化参照が指せない理由。評価では ThisRowOutside だけが #VALUE!、ほかは #REF!。
/// xcel check は、置き場所によらず指せないもの（ThisRowOutside 以外）を出す。
#derive(Eq, Debug)
pub(all) enum StructuredFault {
  /// 表の名前の表が無い。名前を省いた形では、式のセルが表の中に無い
  NoTable
  /// 表に、その名前の列が無い
  NoColumn(String)
  /// 表に見出しの行が無いのに #Headers を指す
  NoHeaders
  /// 表に集計の行が無いのに #Totals を指す
  NoTotals
  /// 表にデータの行が無い
  NoData
  /// #This Row を、表のデータの行の外の式で使った
  ThisRowOutside
}

///|
/// 構造化参照が指す範囲を、表の今の形で決める。table は r の表（名前を省いた形では式のセルの表）、
/// at は式のセル。評価（eval_structured）と xcel check の両方がこれを通す（check は ThisRowOutside 以外を「直さないと
/// 壊れたまま」として出すので、下の確かめていない決まりがそのまま check の判定になる）。
/// 列を行より先に見るので、データの行の外の `Sales[@zz]` は ThisRowOutside（#VALUE!）でなく NoColumn（#REF!）。
/// FIXME: 見出しと集計の無い表の #REF!、表の外の行の #This Row の #VALUE!、集計の無い表の [#Data],[#Totals] を
/// データの行だけにすること、別のシートの式の #This Row を行の番号だけで引くこと、知らない列と #This Row の外の
/// どちらを先に見るかは、実機で確かめていない
pub fn StructuredRef::resolve(
  self : StructuredRef,
  table : @core.Table?,
  at : @core.CellRef,
) -> Result[@core.Range, StructuredFault] {
  guard table is Some(t) else { return Err(NoTable) }
  // 列を先に見る: 知らない列は、行の決まりによらず直さないと壊れたまま
  let cols = match self.cols {
    None => (t.range.start.col, t.range.end.col)
    Some((a, b)) =>
      match (t.column_index(a), t.column_index(b)) {
        (Some(i), Some(j)) =>
          (
            t.range.start.col + @cmp.minimum(i, j),
            t.range.start.col + @cmp.maximum(i, j),
          )
        (None, _) => return Err(NoColumn(a))
        (_, None) => return Err(NoColumn(b))
      }
  }
  guard t.data_rows() is Some((first, last)) else { return Err(NoData) }
  let top = t.range.start.row
  let bottom = t.range.end.row
  let (r0, r1) = match self.items {
    All => (top, bottom)
    Data => (first, last)
    Headers => {
      guard t.header_rows > 0 else { return Err(NoHeaders) }
      (top, top)
    }
    Totals => {
      guard t.totals_rows > 0 else { return Err(NoTotals) }
      (bottom, bottom)
    }
    HeadersData => (top, last)
    DataTotals => (first, bottom)
    ThisRow => {
      guard at.row >= first && at.row <= last else {
        return Err(ThisRowOutside)
      }
      (at.row, at.row)
    }
  }
  Ok({ start: { row: r0, col: cols.0, }, end: { row: r1, col: cols.1, }, })
}

///|
fn eval_structured(r : StructuredRef, ctx : Ctx) -> Val {
  let st = (ctx.env.table)(r.table, ctx.cell)
  match (st, r.resolve(st.map(s => s.table), ctx.cell)) {
    (Some(s), Ok(out)) => {
      (ctx.env.dynamic_ref)(s.sheet, out)
      Ref(s.sheet, out)
    }
    (_, Err(ThisRowOutside)) => Scalar(Error(Value))
    _ => Scalar(Error(Ref))
  }
}

///|
/// 式の中の構造化参照を、出た順に渡す。表の名前だけの式（Name）は入らない（名前を引く側が構造化参照に直す）。
pub fn Expr::each_structured(self : Expr, f : (StructuredRef) -> Unit) -> Unit {
  self.each_node(e => if e is Structured(r) { f(r) })
}

///|
/// 式が名指す（表の名前, 列の名前）。表の名前を省いた形は None で、呼ぶ側が式のセルの表に直す。
/// 列の範囲は両端の 2 つを返す（間の列は名指していない）。同じ組は 1 つにまとめ、出た順に並べる。列を書かない構造化参照と、表の名前だけの式は入らない。
/// 表の列を消すとき、消す列を名指す式があるかを見るのに使う。
/// FIXME: 列の範囲の間の列を消したときに Excel が範囲を縮めるかは確かめていない
pub fn Expr::structured_refs(self : Expr) -> Array[(String?, String)] {
  let out : Array[(String?, String)] = []
  let add = (p : (String?, String)) => if !out.contains(p) { out.push(p) }
  self.each_structured(r => {
    if r.cols is Some((a, b)) {
      add((r.table, a))
      add((r.table, b))
    }
  })
  out
}
