///|
/// 数式を読めなかったときのエラー。pos は文字の位置（0 から）。
#derive(Eq, Debug)
pub(all) suberror ParseError {
  ParseError(pos~ : Int32, message~ : String)
}

///|
/// xlsx が `_xlfn.` を付けて保存する関数（新しい版の Excel で足された関数）。構文木では接頭辞を外して持ち、
/// 文字列に戻すときに付け直す。根拠: [MS-XLSX] 2.2.2 Formulas の future-function-list と、2.2.3 Functions の表
/// （https://learn.microsoft.com/en-us/openspecs/office_standards/ms-xlsx/3d025add-118d-4413-9856-ab65712ec1b0 、
/// https://learn.microsoft.com/en-us/openspecs/office_standards/ms-xlsx/5d1b6d44-6fc1-4ecd-8fef-0b27406cc2bf 、
/// 2026-12-06 に読んだ）。文法と表の両方の名前を入れた。
/// ANCHORARRAY（`A1#`）と SINGLE（`@`）は文書の一覧に無いが、`_xlfn.` を付けて書くとほかの道具（Telerik）の文書にある
/// （検索の要約で見ただけ。FIXME: Excel の保存したファイルで確かめる）。
/// TRIMRANGE も文書の一覧に無いが、2024 年に足された関数で、対応しない版の Excel で開いた式が `_xlfn._TRO_TRIMRANGE`
/// に見えるとほかの記事にある（検索の要約で見ただけ）。FIXME: Excel の保存したファイルで、`_xlfn.TRIMRANGE` と書くかを確かめる。
/// NETWORKDAYS.INTL と WORKDAY.INTL は文法では接頭辞の外に並ぶが、前から付けて書いているので残す。
/// FIXME: この 2 つを Excel が `_xlfn.` を付けて書くかを、Excel の保存したファイルで確かめる。
/// FIXME: 実装した関数のうち ARRAYTOTEXT、VALUETOTEXT、REGEXTEST、REGEXEXTRACT、REGEXREPLACE、PERCENTOF、ENCODEURL は、
/// 上の [MS-XLSX] の表（2024-04-16 の版）に無いので付けずに書いている。Excel の保存したファイルで確かめる。
let xlfn_functions : Array[String] = [
  "AGGREGATE", "ACOT", "ACOTH", "ARABIC", "BASE", "BETA.DIST", "BETA.INV", "BINOM.DIST",
  "BINOM.DIST.RANGE", "BINOM.INV", "BITAND", "BITLSHIFT", "BITOR", "BITRSHIFT", "BITXOR",
  "BYCOL", "BYROW", "CEILING.MATH", "CEILING.PRECISE", "CHISQ.DIST", "CHISQ.DIST.RT",
  "CHISQ.INV", "CHISQ.INV.RT", "CHISQ.TEST", "CHOOSECOLS", "CHOOSEROWS", "COMBINA",
  "CONFIDENCE.NORM", "CONFIDENCE.T", "COPILOT", "COT", "COTH", "COVARIANCE.P", "COVARIANCE.S",
  "CSC", "CSCH", "DAYS", "DECIMAL", "DROP", "ERF.PRECISE", "ERFC.PRECISE", "EXPAND",
  "EXPON.DIST", "F.DIST", "F.DIST.RT", "F.INV", "F.INV.RT", "F.TEST", "FIELDVALUE",
  "FILTERXML", "FLOOR.MATH", "FLOOR.PRECISE", "FORMULATEXT", "GAMMA", "GAMMA.DIST",
  "GAMMA.INV", "GAMMALN.PRECISE", "GAUSS", "HSTACK", "HYPGEOM.DIST", "IFNA", "IMCOSH",
  "IMCOT", "IMCSC", "IMCSCH", "IMSEC", "IMSECH", "IMSINH", "IMTAN", "ISFORMULA",
  "ISOMITTED", "ISOWEEKNUM", "LAMBDA", "LET", "LOGNORM.DIST", "LOGNORM.INV", "LONGTEXT",
  "MAKEARRAY", "MAP", "MODE.MULT", "MODE.SNGL", "MUNIT", "NEGBINOM.DIST", "NORM.DIST",
  "NORM.INV", "NORM.S.DIST", "NORM.S.INV", "NUMBERVALUE", "PDURATION", "PERCENTILE.EXC",
  "PERCENTILE.INC", "PERCENTRANK.EXC", "PERCENTRANK.INC", "PERMUTATIONA", "PHI",
  "POISSON.DIST", "PQSOURCE", "PYTHON_STR", "PYTHON_TYPE", "PYTHON_TYPENAME", "QUARTILE.EXC",
  "QUARTILE.INC", "QUERYSTRING", "RANDARRAY", "RANK.AVG", "RANK.EQ", "REDUCE", "RRI",
  "SCAN", "SEC", "SECH", "SEQUENCE", "SHEET", "SHEETS", "SKEW.P", "SORTBY", "STDEV.P",
  "STDEV.S", "T.DIST", "T.DIST.2T", "T.DIST.RT", "T.INV", "T.INV.2T", "T.TEST", "TAKE",
  "TEXTAFTER", "TEXTBEFORE", "TEXTSPLIT", "TOCOL", "TOROW", "UNICHAR", "UNICODE",
  "UNIQUE", "VAR.P", "VAR.S", "VSTACK", "WEBSERVICE", "WEIBULL.DIST", "WRAPCOLS",
  "WRAPROWS", "XLOOKUP", "XOR", "Z.TEST", "FORECAST.ETS", "FORECAST.ETS.CONFINT",
  "FORECAST.ETS.SEASONALITY", "FORECAST.ETS.STAT", "FORECAST.LINEAR", "CONCAT", "IFS",
  "MAXIFS", "MINIFS", "SWITCH", "TEXTJOIN", "XMATCH", "NETWORKDAYS.INTL", "WORKDAY.INTL",
  "ANCHORARRAY", "SINGLE", "TRIMRANGE",
]

///|
/// xlsx が `_xlfn._xlws.` を付けて保存する関数（シートの式だけで使える関数）。根拠は xlfn_functions と同じ
/// [MS-XLSX] の worksheet-only-function-list。
let xlws_functions : Array[String] = ["FILTER", "PY", "SORT"]

///|
/// xlfn_functions と xlws_functions を引く集合。
/// WHY: 配列を頭から探すと、式を綴りに直す時間の約 4 割を占めた（実際のブックの Book::open の共有の式の展開、2026-12-06）
let xlfn_function_set : @hashset.HashSet[String] = @hashset.HashSet::from_array(
  xlfn_functions,
)

///|
let xlws_function_set : @hashset.HashSet[String] = @hashset.HashSet::from_array(
  xlws_functions,
)

///|
/// 関数の名前の、xlsx に書くときの接頭辞。付けない関数は空。
/// `__xludf.` は Google スプレッドシートの書き出しが、Excel に無い関数の式を包む DUMMYFUNCTION に付ける。
fn function_prefix(name : String) -> String {
  if name == "DUMMYFUNCTION" {
    "__xludf."
  } else if xlws_function_set.contains(name) {
    "_xlfn._xlws."
  } else if xlfn_function_set.contains(name) {
    "_xlfn."
  } else {
    ""
  }
}

///|
priv struct Parser {
  src : Array[Char]
  mut pos : Int32
  /// 読んでいる途中の式の入れ子（expr と単項の演算子の再帰の深さ）。式の木の深さより大きくならない
  mut nesting : Int32
  /// 読んでいる途中の関数の入れ子
  mut functions : Int32
}

///|
/// 数式を読む。先頭の `=` はあってもなくてもよい（xlsx の `<f>` には `=` が無い）。
/// 空白は、参照になりうる項（Parser::intersect）の間では交差の演算子として読む。`,` の和の演算子は、括弧の中（`(A1,B1)`）だけで読む。括弧の無い和は、
/// 定義された名前の式にだけ書け、parse_name で読む。
/// 式の限り（limits.mbt）を超える式も断る。
pub fn parse(formula : String) -> Expr raise ParseError {
  read_items(formula, list=false)[0]
}

///|
/// 定義された名前の式。items は括弧の外の `,` で並んだ式で、1 つ以上ある。
/// Excel は、範囲の和の名前（印刷範囲など）を括弧の無い和 `Sheet1!$A$1:$B$2,Sheet1!$D$1` で書く。
/// 書き換えた後も同じ綴りに戻すため、括弧の付いた和（Union）と分けて持つ。
#derive(Eq, Debug)
pub(all) struct NameFormula {
  items : Array[Expr]
}

///|
/// 定義された名前の式を読む。parse の読む式に加えて、括弧の無い和を読む。parse の読める綴りは、items が 1 つになる。
pub fn parse_name(formula : String) -> NameFormula raise ParseError {
  { items: read_items(formula, list=true), }
}

///|
/// 名前の式の値を計算するときの式。1 つならその式、2 つ以上なら範囲の和。
pub fn NameFormula::expr(self : NameFormula) -> Expr {
  match self.items {
    [e] => e
    items => Union(items)
  }
}

///|
/// 名前の式を xlsx に書く綴りにする。items を `,` でつなぐ（括弧は付けない）。
pub fn NameFormula::to_formula(self : NameFormula) -> String {
  self.items.map(e => e.to_formula()).join(",")
}

///|
/// 名前の式の items のどれにも f を当てる。
pub fn NameFormula::map(self : NameFormula, f : (Expr) -> Expr) -> NameFormula {
  { items: self.items.map(f), }
}

///|
/// parse と parse_name の本体。list なら、括弧の外の `,` で式を並べて読む。限りは並び全体で測る。
fn read_items(formula : String, list~ : Bool) -> Array[Expr] raise ParseError {
  let p = Parser::{ src: formula.to_array(), pos: 0, nesting: 0, functions: 0, }
  p.skip_ws()
  if p.peek() == Some('=') {
    p.pos += 1
  }
  if formula_length(p.src, p.pos) > max_formula_length {
    p.fail("式が長すぎる（\{max_formula_length} 文字まで）")
  }
  let items = [p.expr()]
  while list && p.eat(",") {
    items.push(p.expr())
  }
  p.skip_ws()
  if p.pos < p.src.length() {
    p.fail("読めない文字 '\{p.src[p.pos]}'")
  }
  // 左から結合する演算子の並び（`1+1+…`）は、読むときに再帰しないが木を深くするので、読み終えてから測る
  for e in items {
    if e.depth() > max_expr_depth {
      p.pos = 0
      p.fail(
        "式が深すぎる（入れ子と演算子の並びで \{max_expr_depth} 段まで）",
      )
    }
  }
  items
}

///|
fn is_ws(c : Char) -> Bool {
  c == ' ' || c == '\n' || c == '\r' || c == '\t'
}

///|
fn Parser::fail(self : Parser, message : String) -> Unit raise ParseError {
  raise ParseError(pos=self.pos, message~)
}

///|
fn Parser::peek(self : Parser) -> Char? {
  if self.pos < self.src.length() {
    Some(self.src[self.pos])
  } else {
    None
  }
}

///|
fn Parser::peek_at(self : Parser, i : Int32) -> Char? {
  if i < self.src.length() {
    Some(self.src[i])
  } else {
    None
  }
}

///|
fn Parser::skip_ws(self : Parser) -> Unit {
  while self.pos < self.src.length() && is_ws(self.src[self.pos]) {
    self.pos += 1
  }
}

///|
/// 空白を飛ばし、s が続いていれば読み進めて true。
fn Parser::eat(self : Parser, s : String) -> Bool {
  self.skip_ws()
  guard self.match_len(s) is Some(n) else { return false }
  self.pos += n
  true
}

///|
fn Parser::expect(self : Parser, s : String) -> Unit raise ParseError {
  if !self.eat(s) {
    self.fail("'\{s}' が要る")
  }
}

///|
fn Parser::expr(self : Parser) -> Expr raise ParseError {
  self.enter()
  let e = self.comparison()
  self.nesting -= 1
  e
}

///|
/// 入れ子を 1 段深くする。限りを超えれば、スタックを使い切る前に断る。
fn Parser::enter(self : Parser) -> Unit raise ParseError {
  self.nesting += 1
  if self.nesting > max_expr_depth {
    self.fail(
      "式が深すぎる（入れ子と演算子の並びで \{max_expr_depth} 段まで）",
    )
  }
}

///|
/// 関数の引数の並びを読む。関数の入れ子を 1 段深くする。lambda_params なら、LAMBDA の省ける引数（`[y]`）も読む。
fn Parser::call_args(
  self : Parser,
  lambda_params~ : Bool = false,
) -> Array[Expr] raise ParseError {
  self.functions += 1
  if self.functions > max_function_nesting {
    self.fail(
      "関数の入れ子が深すぎる（\{max_function_nesting} 段まで）",
    )
  }
  let args = self.args(lambda_params~)
  self.functions -= 1
  args
}

///|
fn Parser::comparison(self : Parser) -> Expr raise ParseError {
  let mut left = self.concat()
  while true {
    // 2 文字の演算子を先に見る
    let op = if self.eat("<>") {
      Ne
    } else if self.eat("<=") {
      Le
    } else if self.eat(">=") {
      Ge
    } else if self.eat("=") {
      Eq
    } else if self.eat("<") {
      Lt
    } else if self.eat(">") {
      Gt
    } else {
      break
    }
    left = Binary(op, left, self.concat())
  }
  left
}

///|
fn Parser::concat(self : Parser) -> Expr raise ParseError {
  let mut left = self.additive()
  while self.eat("&") {
    left = Binary(Concat, left, self.additive())
  }
  left
}

///|
fn Parser::additive(self : Parser) -> Expr raise ParseError {
  let mut left = self.multiplicative()
  while true {
    if self.eat("+") {
      left = Binary(Add, left, self.multiplicative())
    } else if self.eat("-") {
      left = Binary(Sub, left, self.multiplicative())
    } else {
      break
    }
  }
  left
}

///|
fn Parser::multiplicative(self : Parser) -> Expr raise ParseError {
  let mut left = self.power()
  while true {
    if self.eat("*") {
      left = Binary(Mul, left, self.power())
    } else if self.eat("/") {
      left = Binary(Div, left, self.power())
    } else {
      break
    }
  }
  left
}

///|
/// `^` は左から結合する（Excel では 2^3^2 は 64）。単項の `-` は `^` より強く、-2^2 は 4。
fn Parser::power(self : Parser) -> Expr raise ParseError {
  let mut left = self.unary()
  while self.eat("^") {
    left = Binary(Pow, left, self.unary())
  }
  left
}

///|
fn Parser::unary(self : Parser) -> Expr raise ParseError {
  let op : UnaryOp = if self.eat("-") {
    Neg
  } else if self.eat("+") {
    Plus
  } else {
    return self.postfix()
  }
  self.enter()
  let x = self.unary()
  self.nesting -= 1
  Unary(op, x)
}

///|
fn Parser::postfix(self : Parser) -> Expr raise ParseError {
  let mut e = self.intersect()
  while self.eat("%") {
    e = Percent(e)
  }
  e
}

///|
/// 空白の交差の演算子。項の後に空白があり、その後に項の始まりの文字（演算子、`,`、`)` などでない）が続けば交差にする。
/// 項の後の空白は、`:` を探した eat が読み進めているので、1 つ前の文字で見る。
/// 文字列と配列の定数で始まる項は参照にならないので、交差にせず、今までどおり読めない式にする。
fn Parser::intersect(self : Parser) -> Expr raise ParseError {
  let mut left = self.range()
  while true {
    self.skip_ws()
    guard self.pos > 0 &&
      is_ws(self.src[self.pos - 1]) &&
      !(left is (Text(_) | ArrayConst(_))) else {
      break
    }
    match self.peek() {
      Some(c) if is_word_char(c) ||
        c == '$' ||
        c == '\'' ||
        c == '(' ||
        c == '#' ||
        c == '.' => left = Binary(Intersect, left, self.range())
      _ => break
    }
  }
  left
}

///|
/// `:` の演算子。`A1:B2` の形はセルどうしを Area にまとめ、それ以外（`A1:OFFSET(…)`）は Binary にする。
fn Parser::range(self : Parser) -> Expr raise ParseError {
  let mut left = self.primary()
  while self.eat(":") {
    let right = self.primary()
    left = match (left, right) {
      (Cell(sheet, a), Cell(None, b)) => Area(sheet, Cells(a, b))
      (Ref3d(span, Cells(a, a2)), Cell(None, b)) if a == a2 =>
        Ref3d(span, Cells(a, b))
      _ => Binary(Range, left, right)
    }
  }
  left
}

///|
fn Parser::primary(self : Parser) -> Expr raise ParseError {
  self.skip_ws()
  match self.peek() {
    None => {
      self.fail("式が途中で終わっている")
      Missing
    }
    Some('(') => {
      self.pos += 1
      let e = self.expr()
      if !self.eat(",") {
        self.expect(")")
        return Paren(e)
      }
      // 括弧の中の `,` は範囲の和。関数の引数の並びは call_args が読み、ここへは来ない
      let items = [e, self.expr()]
      while self.eat(",") {
        items.push(self.expr())
      }
      self.expect(")")
      Union(items)
    }
    Some(c) if is_word_char(c) && self.try_trim_area(None) is Some(e) => e
    Some('"') => Text(self.string_lit())
    Some('#') => Error(self.error_lit())
    Some('{') => self.array_const()
    // 外部のブックの参照 `[1]Sheet1!A1`、`[1]!名前`（book_reference）
    Some('[') if self.book_prefix_end() is Some(_) => self.book_reference()
    // 表の名前を省いた構造化参照 `[列]`（式のセルを含む表）
    Some('[') => self.structured(None)
    Some('\'') => {
      let start = self.pos
      let sheet = self.quoted_sheet()
      // `'[1]My Sheet'!A1` は外部のブックの参照
      if split_book_prefix(sheet) is Some((book, inner)) {
        // 外部のブックの 3D 参照 `'[1]S1:S3'!A1` は読まない（シート名に ':' は入らない）
        if inner.contains(":") {
          self.pos = start
          self.fail("外部のブックの 3D 参照は読めない")
        }
        return self.external_after_sheet(book, inner, start)
      }
      // シートの名前に ':' は入らないので、引用の中の ':' は 3D 参照の両端の区切り
      match sheet.split(":").map(v => v.to_owned()).to_array() {
        [_] => self.reference_after_sheet(sheet)
        [first, last] if first != "" && last != "" =>
          self.span_reference({ first, last, }, start)
        _ => {
          self.pos = start
          self.fail("シートの並びが読めない")
          Missing
        }
      }
    }
    Some(c) if (c >= '0' && c <= '9') || c == '.' =>
      match self.try_row_area(None) {
        Some(e) => e
        None => Number(self.number_lit())
      }
    Some('$') if self.try_row_area(None) is Some(e) => e
    Some(c) if is_word_char(c) => self.word()
    Some(c) => {
      self.fail("読めない文字 '\{c}'")
      Missing
    }
  }
}

///|
fn is_word_char(c : Char) -> Bool {
  (c >= 'A' && c <= 'Z') ||
  (c >= 'a' && c <= 'z') ||
  (c >= '0' && c <= '9') ||
  c == '_' ||
  c == '.' ||
  c == '$' ||
  c == '\\' ||
  c.to_int() >= 0x80
}

///|
fn Parser::read_word(self : Parser) -> String {
  let start = self.pos
  while self.pos < self.src.length() && is_word_char(self.src[self.pos]) {
    self.pos += 1
  }
  String::from_array(self.src[start:self.pos])
}

///|
fn Parser::string_lit(self : Parser) -> String raise ParseError {
  self.pos += 1
  let buf = StringBuilder()
  while true {
    match self.peek() {
      None => {
        self.fail("文字列が閉じていない")
        break
      }
      Some('"') =>
        if self.peek_at(self.pos + 1) == Some('"') {
          buf.write_char('"')
          self.pos += 2
        } else {
          self.pos += 1
          break
        }
      Some(c) => {
        buf.write_char(c)
        self.pos += 1
      }
    }
  }
  buf.to_string()
}

///|
let error_spellings : Array[@core.ErrorValue] = [
  Null,
  Div0,
  Value,
  Ref,
  Name,
  Num,
  NA,
]

///|
fn Parser::error_lit(self : Parser) -> @core.ErrorValue raise ParseError {
  for e in error_spellings {
    let s = e.to_excel()
    let cs = s.to_array()
    let mut ok = true
    for i, c in cs {
      match self.peek_at(self.pos + i) {
        Some(d) if upper(d) == c => ()
        _ => {
          ok = false
          break
        }
      }
    }
    if ok {
      self.pos += cs.length()
      return e
    }
  }
  self.fail("知らないエラー値")
  Null
}

///|
fn upper(c : Char) -> Char {
  if c >= 'a' && c <= 'z' {
    Int32::unsafe_to_char(c.to_int() - 32)
  } else {
    c
  }
}

///|
fn Parser::number_lit(self : Parser) -> Double raise ParseError {
  let start = self.pos
  while self.peek() is Some(c) && ((c >= '0' && c <= '9') || c == '.') {
    self.pos += 1
  }
  if self.peek() is Some('e' | 'E') {
    let save = self.pos
    self.pos += 1
    if self.peek() is Some('+' | '-') {
      self.pos += 1
    }
    let digits_start = self.pos
    while self.peek() is Some(c) && c >= '0' && c <= '9' {
      self.pos += 1
    }
    if self.pos == digits_start {
      self.pos = save
    }
  }
  let s = String::from_array(self.src[start:self.pos])
  let dots = s.to_array().filter(fn(c) { c == '.' }).length()
  if dots > 1 || s == "." {
    self.pos = start
    self.fail("数値が読めない")
  }
  @string.parse_double(s) catch {
    _ => {
      self.pos = start
      self.fail("数値が読めない")
      0.0
    }
  }
}

///|
fn Parser::quoted_sheet(self : Parser) -> String raise ParseError {
  self.pos += 1
  let buf = StringBuilder()
  while true {
    match self.peek() {
      None => {
        self.fail("シート名の引用が閉じていない")
        break
      }
      Some('\'') =>
        if self.peek_at(self.pos + 1) == Some('\'') {
          buf.write_char('\'')
          self.pos += 2
        } else {
          self.pos += 1
          break
        }
      Some(c) => {
        buf.write_char(c)
        self.pos += 1
      }
    }
  }
  if self.peek() != Some('!') {
    self.fail("シート名の後に '!' が要る")
  }
  self.pos += 1
  buf.to_string()
}

///|
/// `Sheet1!` の後の参照。`#REF!` も受け（参照先を消した参照）、シートを書かない #REF! として持つ。ほかのエラー値は断る。
/// 根拠: [MS-XLSX] 2.2.2 Formulas の `single-sheet-reference = single-sheet-prefix (A1-reference / "#REF!")`
/// （https://learn.microsoft.com/en-us/openspecs/office_standards/ms-xlsx/3d025add-118d-4413-9856-ab65712ec1b0 、2026-12-06 に読んだ）。
/// FIXME: Excel が名前の指すシートを消すと `#REF!$A$1` と書くと言われるが、一次の情報源で確かめていない。今は読めない式
/// （読めない名前として、使う式を計算しない）。[MS-XLSX] の文法では `#REF` という名前のシートの参照としてしか読めない
fn Parser::reference_after_sheet(
  self : Parser,
  sheet : String,
) -> Expr raise ParseError {
  if self.try_trim_area(Some(sheet)) is Some(e) {
    return e
  }
  match self.peek() {
    Some('#') => {
      let start = self.pos
      let e = self.error_lit()
      if e != Ref {
        self.pos = start
        self.fail("シート名の後に書けるエラー値は #REF! だけ")
      }
      Error(Ref)
    }
    Some(c) if (c >= '0' && c <= '9') || c == '$' => {
      if self.try_row_area(Some(sheet)) is Some(e) {
        return e
      }
      self.sheet_ref_word(sheet)
    }
    _ => self.sheet_ref_word(sheet)
  }
}

///|
/// 3D 参照の `Sheet1:Sheet3!` の後の参照。セル、範囲、列、行だけを受け、`#REF!`、こぼれた範囲の `#`、端を切る参照は断る
/// （[MS-XLSX] の sheet-range-reference は A1-reference だけを受ける）。start は並びの綴りの先頭で、断るときの位置。
fn Parser::span_reference(
  self : Parser,
  span : SheetSpan,
  start : Int32,
) -> Expr raise ParseError {
  let at = self.pos
  match self.reference_after_sheet(span.first) {
    Cell(_, a) => Ref3d(span, Cells(a, a))
    Area(_, r) => Ref3d(span, r)
    _ => {
      self.pos = if self.pos == at { start } else { at }
      self.fail(
        "3D 参照の後に書けるのはセル、範囲、列、行だけ",
      )
      Missing
    }
  }
}

///|
fn Parser::sheet_ref_word(
  self : Parser,
  sheet : String,
) -> Expr raise ParseError {
  let start = self.pos
  let w = self.read_word()
  if self.try_col_area(Some(sheet), w) is Some(e) {
    return e
  }
  match parse_cell_addr(w) {
    Some(a) => self.spill_suffix(Cell(Some(sheet), a))
    None if is_name_spelling(w) => SheetName(sheet, w)
    None => {
      self.pos = start
      self.fail("シート名の後に参照が要る")
      Missing
    }
  }
}

///|
/// セルの参照の後の `#`（こぼれた範囲の参照 `A1#`）を読む。xlsx は `_xlfn.ANCHORARRAY(A1)` と書くので、
/// 構文木も同じ関数の呼び出しで持つ（ずらす、行の編集、シート名の変更が引数のセルの参照のまま効く）。
fn Parser::spill_suffix(self : Parser, cell : Expr) -> Expr {
  if self.peek() == Some('#') {
    self.pos += 1
    Call("ANCHORARRAY", [cell])
  } else {
    cell
  }
}

///|
/// 端を切る参照（Trim Refs）の、範囲の `:` の替わりの綴りと、TRIMRANGE の trim_rows と trim_cols の値。
/// `.:` は先頭（1）、`:.` は末尾（2）、`.:.` は両方（3）。`.:.` を `.:` より先に見るよう、長い綴りから並べる。
/// 根拠: TRIMRANGE の文書の Trim Refs の表（https://support.microsoft.com/en-us/office/trimrange-function-d7812248-3bc5-4c6b-901c-1afa9564f999）。
let trim_spellings : Array[(String, Double)] = [
  (".:.", 3.0),
  (".:", 1.0),
  (":.", 2.0),
]

///|
/// 端を切る参照（`A1.:.E10`、`A1:.E10`、`A1.:E10`、`A:.A`、`1.:.3`）なら、同じ値の `TRIMRANGE(範囲, n, n)` の呼び出しに
/// して読む。違えば位置を戻して None。両端はセル、列、行のどれかで、両方が同じ種類のときだけ読む。片側が関数
/// （`A1.:.OFFSET(…)`）なら読まない。
/// 打った綴りは残さず、xlsx にも `_xlfn.TRIMRANGE(…)` で書く。Excel が端を切る参照を xlsx にどう書くかは文書に無く、
/// 文書にある関数の形なら Excel が開けるため。xlsx から読んだ式の書き換えの要らないものは、元の綴りのまま書き戻す。
fn Parser::try_trim_area(self : Parser, sheet : String?) -> Expr? {
  let start = self.pos
  let end_text = () => {
    let s = self.pos
    while self.peek() is Some(c) &&
          (
            (c >= 'A' && c <= 'Z') ||
            (c >= 'a' && c <= 'z') ||
            (c >= '0' && c <= '9') ||
            c == '$'
          ) {
      self.pos += 1
    }
    s
  }
  let a_start = end_text()
  let a_end = self.pos
  // 文字列にするのは端を切る綴りが続くときだけ。ほとんどの参照はここで戻る
  guard trim_spellings.search_by(t => self.at(t.0)) is Some(k) else {
    self.pos = start
    return None
  }
  let a = String::from_array(self.src[a_start:a_end])
  let (symbol, mode) = trim_spellings[k]
  self.pos += symbol.length()
  let b_start = end_text()
  let b = String::from_array(self.src[b_start:self.pos])
  let area : AreaRef? = if self.peek() is Some(c) &&
    (is_word_char(c) || c == '(') {
    None
  } else if (parse_cell_addr(a), parse_cell_addr(b)) is (Some(x), Some(y)) {
    Some(Cells(x, y))
  } else if (parse_col_part(a), parse_col_part(b)) is (Some(x), Some(y)) {
    Some(Cols({ index: x.0, abs: x.1, }, { index: y.0, abs: y.1, }))
  } else if (parse_row_part(a), parse_row_part(b)) is (Some(x), Some(y)) {
    Some(Rows({ index: x.0, abs: x.1, }, { index: y.0, abs: y.1, }))
  } else {
    None
  }
  match area {
    Some(r) =>
      Some(Call("TRIMRANGE", [Area(sheet, r), Number(mode), Number(mode)]))
    None => {
      self.pos = start
      None
    }
  }
}

///|
/// pos から s が続くか（読み進めない）。
fn Parser::at(self : Parser, s : String) -> Bool {
  self.match_len(s) is Some(_)
}

///|
/// 今の位置から s が続いていれば、その文字の数。
/// WHY 文字の配列に写さずに比べる: 式を読むたびに何度も呼ばれ、写す分の確保と解放が、ブックを開く時間の 1 割近くを使った（2026-12-06）
fn Parser::match_len(self : Parser, s : String) -> Int32? {
  let mut i = 0
  for c in s {
    if self.peek_at(self.pos + i) != Some(c) {
      return None
    }
    i += 1
  }
  Some(i)
}

///|
/// `3`、`$3` を行の端として読む（行の番号は 0 から）。
fn parse_row_part(w : String) -> (Int32, Bool)? {
  let abs = w.has_prefix("$")
  let digits = if abs { w[1:].to_owned() } else { w }
  if digits.length() == 0 ||
    digits.to_array().iter().any(c => c < '0' || c > '9') {
    return None
  }
  let n = @string.parse_int(digits) catch { _ => return None }
  if n < 1 || n > @core.MAX_ROWS {
    None
  } else {
    Some((n - 1, abs))
  }
}

///|
/// `1:3`、`$2:$2` の形なら行の範囲として読む。違えば位置を戻して None。
fn Parser::try_row_area(self : Parser, sheet : String?) -> Expr? {
  let start = self.pos
  let a = self.row_part()
  if a is Some((r1, abs1)) && self.peek() == Some(':') {
    self.pos += 1
    if self.row_part() is Some((r2, abs2)) &&
      !(self.peek() is Some(c) && is_word_char(c)) {
      return Some(
        Area(sheet, Rows({ index: r1, abs: abs1, }, { index: r2, abs: abs2, })),
      )
    }
  }
  self.pos = start
  None
}

///|
fn Parser::row_part(self : Parser) -> (Int32, Bool)? {
  let start = self.pos
  if self.peek() == Some('$') {
    self.pos += 1
  }
  while self.peek() is Some(c) && c >= '0' && c <= '9' {
    self.pos += 1
  }
  parse_row_part(String::from_array(self.src[start:self.pos]))
}

///|
/// w が `A`、`$C` の形で、`:` と列の綴りが続けば、列の範囲として読む。違えば位置を戻して None。
fn Parser::try_col_area(self : Parser, sheet : String?, w : String) -> Expr? {
  guard parse_col_part(w) is Some((c1, abs1)) else { return None }
  let save = self.pos
  if self.peek() != Some(':') {
    return None
  }
  self.pos += 1
  let w2 = self.read_word()
  if parse_col_part(w2) is Some((c2, abs2)) && self.peek() != Some('(') {
    return Some(
      Area(sheet, Cols({ index: c1, abs: abs1, }, { index: c2, abs: abs2, })),
    )
  }
  self.pos = save
  None
}

///|
fn parse_col_part(w : String) -> (Int32, Bool)? {
  let abs = w.has_prefix("$")
  let letters : StringView = if abs { w[1:] } else { w[:] }
  if letters.length() == 0 || letters.length() > 3 {
    return None
  }
  match @core.letters_to_col(letters.to_upper()) {
    Some(c) => Some((c, abs))
    None => None
  }
}

///|
/// `A1`、`$B$2`、`c3` を読む。小文字も受け、Excel と同じく大文字に直して持つ。
fn parse_cell_addr(w : String) -> CellAddr? {
  let cs = w.to_array()
  let mut i = 0
  let col_abs = cs.get(i) == Some('$')
  if col_abs {
    i += 1
  }
  let ls = i
  while i < cs.length() && upper(cs[i]) >= 'A' && upper(cs[i]) <= 'Z' {
    i += 1
  }
  if i == ls || i - ls > 3 {
    return None
  }
  let letters = String::from_array(cs[ls:i]).to_upper()
  let row_abs = cs.get(i) == Some('$')
  if row_abs {
    i += 1
  }
  let ds = i
  while i < cs.length() && cs[i] >= '0' && cs[i] <= '9' {
    i += 1
  }
  if i == ds || i != cs.length() || cs[ds] == '0' {
    return None
  }
  guard @core.letters_to_col(letters) is Some(col) else { return None }
  let n = @string.parse_int(String::from_array(cs[ds:i])) catch {
    _ => return None
  }
  if n > @core.MAX_ROWS {
    return None
  }
  Some({ row: n - 1, col, row_abs, col_abs, })
}

///|
/// 引用の要らない語。関数、真偽値、セル、列の範囲、シート名、定義された名前のどれか。
fn Parser::word(self : Parser) -> Expr raise ParseError {
  let start = self.pos
  let w = self.read_word()
  if self.peek() == Some('!') {
    self.pos += 1
    return self.reference_after_sheet(w)
  }
  // `A1:Sheet2!B2` の A1 は、引用の無いシートの名前になれない（セルの番地に読める名前は引用する）ので、範囲の演算子
  if self.peek() == Some(':') && w != "" && parse_cell_addr(w) is None {
    let save = self.pos
    self.pos += 1
    let last = self.read_word()
    if last != "" && self.peek() == Some('!') {
      self.pos += 1
      return self.span_reference({ first: w, last, }, start)
    }
    self.pos = save
  }
  // 構造化参照 `Sales[列]`。表の名前と `[` の間に空白は入らない。セルの参照の後ろに `[` は来ないので、
  // セルの番地に読める綴り（`T1`）も表の名前として読む。Excel は表の名前にセルの番地の綴りを許さないが
  // （FIXME: Microsoft の文書で確かめていない）、ファイルにあれば読む
  if self.peek() == Some('[') && is_table_name_spelling(w) {
    return self.structured(Some(w))
  }
  // 関数の名前と `(` の間に空白は入らない
  if self.peek() == Some('(') {
    self.pos += 1
    let name = function_name(w)
    return self.apply_suffix(
      Call(name, self.call_args(lambda_params=name == "LAMBDA")),
    )
  }
  let up = w.to_upper()
  if up == "TRUE" {
    return Bool(true)
  }
  if up == "FALSE" {
    return Bool(false)
  }
  if self.try_col_area(None, w) is Some(e) {
    return e
  }
  if parse_cell_addr(w) is Some(a) {
    return self.spill_suffix(Cell(None, a))
  }
  if w.has_prefix("$") || w.length() == 0 {
    self.pos = start
    self.fail("参照が読めない")
  }
  if w.to_lower().has_prefix("_xlop.") {
    self.pos = start
    self.fail("省ける引数の名前は LAMBDA の引数にだけ書ける")
  }
  // LET が束縛した名前は、xlsx では `_xlpm.` を付けて書かれる。外して持ち、印字で付け直す
  match w.to_lower().strip_prefix("_xlpm.") {
    Some(_) => Name(String::from_array(w.to_array()[6:]))
    None => Name(w)
  }
}

///|
/// 構造化参照の表の名前として読む綴りか。名前の綴り（is_name_spelling）と違い、セルの番地に読める語も入れる。
fn is_table_name_spelling(w : String) -> Bool {
  guard w.to_array().get(0) is Some(c) && is_word_char(c) else { return false }
  !((c >= '0' && c <= '9') || c == '.' || c == '$') &&
  !(w.to_upper() is ("TRUE" | "FALSE"))
}

///|
/// 構文解析が定義された名前か束縛した名前（Expr::Name）として読む綴りか。数、`.`、`$` で始まる語、TRUE と FALSE、
/// セルの参照に読める語は、ほかの式になる。
fn is_name_spelling(w : String) -> Bool {
  guard w.to_array().get(0) is Some(c) && is_word_char(c) else { return false }
  !((c >= '0' && c <= '9') || c == '.' || c == '$') &&
  !(w.to_upper() is ("TRUE" | "FALSE")) &&
  parse_cell_addr(w) is None
}

///|
/// 関数の値を返す式の後ろの `(...)`（`LAMBDA(x,x+1)(5)`）を読む。続けて書けば続けて呼ぶ。
fn Parser::apply_suffix(self : Parser, callee : Expr) -> Expr raise ParseError {
  let mut e = callee
  while self.peek() == Some('(') {
    self.pos += 1
    e = Apply(e, self.call_args())
  }
  e
}

///|
fn function_name(w : String) -> String {
  // LET と LAMBDA が束縛した名前で呼ぶ関数（`_xlpm.f(3)`）は、接頭辞を外した綴りのまま持つ
  if w.to_lower().strip_prefix("_xlpm.") is Some(_) {
    return String::from_array(w.to_array()[6:])
  }
  let up = w.to_upper()
  for prefix in ["_XLFN._XLWS.", "_XLFN.", "_XLWS.", "__XLUDF."] {
    if up.strip_prefix(prefix) is Some(rest) &&
      function_prefix(rest.to_owned()) != "" {
      return rest.to_owned()
    }
  }
  // 実装した関数は大文字で持つ。実装していない関数（知らない接頭辞付きの関数、名前の管理に置いた LAMBDA の名前も）は、
  // 書かれた綴りのまま持って書き戻す（Excel も知らない関数の名前は打った綴りのまま見せる）。
  // 引く側（組み込みの関数、定義された名前、束縛した名前）は大文字小文字を区別しない
  if implemented_functions.contains(up) {
    up
  } else {
    w
  }
}

///|
fn Parser::args(
  self : Parser,
  lambda_params~ : Bool,
) -> Array[Expr] raise ParseError {
  let args : Array[Expr] = []
  if self.eat(")") {
    return args
  }
  while true {
    self.skip_ws()
    let arg = if self.peek() is Some(',' | ')') {
      Missing
    } else if lambda_params && self.optional_param() is Some(name) {
      OptionalParam(name)
    } else {
      self.expr()
    }
    args.push(arg)
    if args.length() > max_arguments {
      self.fail(
        "関数の引数が多すぎる（\{max_arguments} 個まで）",
      )
    }
    if self.eat(",") {
      continue
    }
    self.expect(")")
    break
  }
  if args.last() is Some(OptionalParam(_)) {
    self.fail(
      "LAMBDA の最後の引数は計算の式で、省ける引数にできない",
    )
  }
  args
}

///|
/// LAMBDA の省ける引数の名前（`[y]`、xlsx の `_xlop.y`）を読む。続くのが `,` か `)` のときだけ読み、違えば位置を戻して None。
/// 根拠: LAMBDA の文書の構文「LAMBDA([parameter1, parameter2, …,] calculation)」と、[MS-XLSX] 2.2.2 Formulas の
/// `lambda-parameter-name = parameter-name / "_xlop." Name`
/// （https://learn.microsoft.com/en-us/openspecs/office_standards/ms-xlsx/3d025add-118d-4413-9856-ab65712ec1b0 、2026-12-06 に読んだ）。
/// FIXME: Excel が保存したファイルで `_xlop.` の綴りを確かめていない
fn Parser::optional_param(self : Parser) -> String? {
  let start = self.pos
  let name = if self.peek() == Some('[') {
    self.pos += 1
    let w = self.read_word()
    if w == "" || self.peek() != Some(']') {
      self.pos = start
      return None
    }
    self.pos += 1
    w
  } else {
    let w = self.read_word()
    guard w.to_lower().strip_prefix("_xlop.") is Some(rest) && rest != "" else {
      self.pos = start
      return None
    }
    rest.to_owned()
  }
  self.skip_ws()
  // 最後の引数（後ろが `)`）は LAMBDA の計算の式なので、`[y]` は表の名前を省いた構造化参照として読む
  let last_ok = self.src[start] != '['
  if self.peek() == Some(',') || (last_ok && self.peek() == Some(')')) {
    Some(name)
  } else {
    self.pos = start
    None
  }
}

///|
fn Parser::array_const(self : Parser) -> Expr raise ParseError {
  self.pos += 1
  let rows : Array[Array[@core.Value]] = []
  let row : Array[@core.Value] = []
  while true {
    row.push(self.array_item())
    if self.eat(",") {
      continue
    }
    if self.eat(";") {
      rows.push(row.copy())
      row.clear()
      continue
    }
    self.expect("}")
    rows.push(row.copy())
    break
  }
  let width = rows[0].length()
  if rows.iter().any(r => r.length() != width) {
    self.fail("配列の定数の行の長さが揃っていない")
  }
  ArrayConst(rows)
}

///|
fn Parser::array_item(self : Parser) -> @core.Value raise ParseError {
  self.skip_ws()
  match self.peek() {
    Some('"') => Text(self.string_lit())
    Some('#') => Error(self.error_lit())
    Some('-') => {
      self.pos += 1
      Number(-self.number_lit())
    }
    Some('+') => {
      self.pos += 1
      Number(self.number_lit())
    }
    Some(c) if (c >= '0' && c <= '9') || c == '.' => Number(self.number_lit())
    _ => {
      let start = self.pos
      match self.read_word().to_upper() {
        "TRUE" => Bool(true)
        "FALSE" => Bool(false)
        _ => {
          self.pos = start
          self.fail(
            "配列の定数に書けるのは数値、文字列、真偽値、エラー値だけ",
          )
          Empty
        }
      }
    }
  }
}

///|
/// 今の位置から `[数字]` が続けば、その `]` の次の位置。表の名前を省いた構造化参照 `[列]` と分けるのに使う
/// （列の名前が数字だけで、後ろに `!` か語が続く綴りは、構造化参照としては書かれない）。
fn Parser::book_prefix_end(self : Parser) -> Int32? {
  guard self.peek() == Some('[') else { return None }
  let mut i = self.pos + 1
  while self.peek_at(i) is Some(c) && c >= '0' && c <= '9' {
    i += 1
  }
  guard i > self.pos + 1 && self.peek_at(i) == Some(']') else { return None }
  match self.peek_at(i + 1) {
    Some(c) if c == '!' || is_word_char(c) => Some(i + 1)
    _ => None
  }
}

///|
/// 外部のブックの番号の数字。大きすぎれば None。
fn book_number(digits : StringView) -> Int32? {
  let mut n = 0
  for c in digits {
    guard c >= '0' && c <= '9' && n < 100_000_000 else { return None }
    n = n * 10 + (c.to_int() - '0'.to_int())
  }
  Some(n)
}

///|
/// `[n]` の番号と残りのシート名。`[1]Sheet1` は Some((1, "Sheet1"))。
fn split_book_prefix(sheet : String) -> (Int32, String)? {
  guard sheet.has_prefix("[") else { return None }
  guard sheet.find("]") is Some(close) && close > 1 else { return None }
  let digits = sheet.unsafe_substring(start=1, end=close)
  guard digits.iter().all(c => c >= '0' && c <= '9') else { return None }
  book_number(digits).map(n => {
    (n, sheet.unsafe_substring(start=close + 1, end=sheet.length()))
  })
}

///|
/// 外部のブックの参照 `[n]Sheet1!A1`、`[n]Sheet1!A1:B2`、`[n]Sheet1!名前`、`[n]!名前`。番号 0 は式のあるブックを指し、
/// `[0]!名前` は `名前`、`[0]Sheet1!A1` は `Sheet1!A1` と同じに読む。根拠: Excel が保存した値。公開のテストのブック
/// （POI の test-data/spreadsheet/56737.xlsx と ref-56737.xlsx）で、`[0]!NR_Global_B2` はブックの名前の指すセルの値、
/// `[1]Uses!$A$1` は externalLink の部品の控えの値だった（2026-12-06 に確かめた）。
fn Parser::book_reference(self : Parser) -> Expr raise ParseError {
  let start = self.pos
  let close = self.book_prefix_end().unwrap() - 1
  let digits = StringBuilder()
  for i = self.pos + 1; i < close; i = i + 1 {
    digits.write_char(self.peek_at(i).unwrap())
  }
  guard book_number(digits.to_string()) is Some(book) else {
    self.fail("外部のブックの番号が読めない")
    return Missing
  }
  self.pos = close + 1
  if self.peek() == Some('!') {
    self.pos += 1
    let at = self.pos
    let w = self.read_word()
    if !is_name_spelling(w) {
      self.pos = at
      self.fail("外部のブックの '!' の後に名前が要る")
    }
    // `[1]!関数(…)` は外部のブック（アドイン）の関数。実装していない関数として、書かれた綴りのまま持つ
    if self.peek() == Some('(') {
      self.pos += 1
      let name = if book == 0 { w } else { "[\{book}]!\{w}" }
      return Call(name, self.call_args())
    }
    return if book == 0 { Name(w) } else { External(book, BookName(None, w)) }
  }
  let sheet = self.read_word()
  if self.peek() != Some('!') {
    self.fail("シート名の後に '!' が要る")
  }
  self.pos += 1
  self.external_after_sheet(book, sheet, start)
}

///|
/// 外部のブックのシート名と `!` の後の参照。番号 0 は式のあるブックの参照のまま返す。
fn Parser::external_after_sheet(
  self : Parser,
  book : Int32,
  sheet : String,
  start : Int32,
) -> Expr raise ParseError {
  let e = self.reference_after_sheet(sheet)
  if book == 0 {
    return e
  }
  match e {
    // `[1]Data!A1:A3` の `:A3` は、自分のブックの参照なら範囲の演算子で読むが、外部の参照は 1 つの範囲にする
    Cell(Some(s), a) if self.peek() == Some(':') => {
      let at = self.pos
      self.pos += 1
      match parse_cell_addr(self.read_word()) {
        Some(b) => External(book, BookArea(s, Cells(a, b)))
        None => {
          self.pos = at
          External(book, BookCell(s, a))
        }
      }
    }
    Cell(Some(s), a) => External(book, BookCell(s, a))
    Area(Some(s), a) => External(book, BookArea(s, a))
    SheetName(s, n) => External(book, BookName(Some(s), n))
    _ => {
      self.pos = start
      self.fail("外部のブックの参照はセル、範囲、名前だけ")
      Missing
    }
  }
}
