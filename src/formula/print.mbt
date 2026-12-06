///|
/// 式を xlsx の `<f>` に書く綴りにする（先頭の `=` は付けない）。
/// 読んだ式は、次の違いを除いて元の綴りに戻る。空白、大文字小文字、数値の書き方、
/// 英数字だけでないシート名の引用（`シート!A1` は `'シート'!A1`）、`_xlfn.` の付け直し（`TEXTJOIN(` は `_xlfn.TEXTJOIN(`）。
/// 括弧は、Paren のほかに、優先順位から要る所にだけ足す。
/// 変えていない式は xlsx の `<f>` の文字列のまま書き戻し、これは新しく書いた式とずらした式にだけ使う。
pub fn Expr::to_formula(self : Expr) -> String {
  let buf = StringBuilder()
  write_expr(buf, self, 0, [])
  buf.to_string()
}

///|
/// 演算子の強さ。大きいほど強く結合する。
fn binary_prec(op : BinaryOp) -> Int32 {
  match op {
    Eq | Ne | Lt | Le | Gt | Ge => 1
    Concat => 2
    Add | Sub => 3
    Mul | Div => 4
    Pow => 5
    Intersect => 8
    Range => 9
  }
}

///|
fn binary_symbol(op : BinaryOp) -> String {
  match op {
    Range => ":"
    Intersect => " "
    Pow => "^"
    Mul => "*"
    Div => "/"
    Add => "+"
    Sub => "-"
    Concat => "&"
    Eq => "="
    Ne => "<>"
    Lt => "<"
    Le => "<="
    Gt => ">"
    Ge => ">="
  }
}

///|
fn expr_prec(e : Expr) -> Int32 {
  match e {
    Binary(op, _, _) => binary_prec(op)
    Unary(_, _) => 6
    Percent(_) => 7
    _ => 10
  }
}

///|
/// min_prec より弱い式は括弧で囲む。
/// scope は、囲む LET と LAMBDA が束縛した名前。束縛した名前には xlsx の `_xlpm.` を付ける。
/// 束縛した名前で呼ぶ関数は、構文解析が名前を大文字にしているので、束縛した綴りで書く。
fn write_expr(
  buf : StringBuilder,
  e : Expr,
  min_prec : Int32,
  scope : Array[String],
) -> Unit {
  let wrap = expr_prec(e) < min_prec
  if wrap {
    buf.write_char('(')
  }
  match e {
    Number(n) => buf.write_string(number_literal(n))
    Text(s) => {
      buf.write_char('"')
      buf.write_string(s.replace_all(old="\"", new="\"\""))
      buf.write_char('"')
    }
    Bool(b) => buf.write_string(if b { "TRUE" } else { "FALSE" })
    Error(err) => buf.write_string(err.to_excel())
    Cell(sheet, a) => {
      write_sheet(buf, sheet)
      write_cell_addr(buf, a)
    }
    Area(sheet, area) => write_area(buf, sheet, area)
    Ref3d(span, area) => {
      write_span(buf, span)
      match area {
        Cells(a, b) if a == b => write_cell_addr(buf, a)
        _ => write_area(buf, None, area)
      }
    }
    OptionalParam(n) => {
      buf.write_string("_xlop.")
      buf.write_string(n)
    }
    SheetName(sheet, n) => {
      write_sheet(buf, Some(sheet))
      buf.write_string(n)
    }
    External(book, target) => write_external(buf, book, target)
    Name(n) => {
      if bound_spelling(scope, n) is Some(_) {
        buf.write_string("_xlpm.")
      }
      buf.write_string(n)
    }
    Unary(op, x) => {
      buf.write_char(if op is Neg { '-' } else { '+' })
      write_expr(buf, x, 6, scope)
    }
    Percent(x) => {
      write_expr(buf, x, 7, scope)
      buf.write_char('%')
    }
    Binary(op, l, r) => {
      let p = binary_prec(op)
      // 左から結合するので、右に同じ強さの式が来たら括弧が要る
      write_expr(buf, l, p, scope)
      buf.write_string(binary_symbol(op))
      write_expr(buf, r, p + 1, scope)
    }
    Call(name, args) => {
      // 束縛した名前で呼ぶ関数（`f(3)`）は、名前と同じく `_xlpm.` を付ける
      match bound_spelling(scope, name) {
        Some(b) => {
          buf.write_string("_xlpm.")
          buf.write_string(b)
        }
        None => {
          buf.write_string(function_prefix(name))
          buf.write_string(name)
        }
      }
      buf.write_char('(')
      for i, a in args {
        if i > 0 {
          buf.write_char(',')
        }
        if binds_name(name, args, i) && a is Name(n) {
          buf.write_string("_xlpm.")
          buf.write_string(n)
        } else {
          write_expr(buf, a, 0, scope_at(name, args, i, scope))
        }
      }
      buf.write_char(')')
    }
    Apply(callee, args) => {
      write_expr(buf, callee, 9, scope)
      buf.write_char('(')
      for i, a in args {
        if i > 0 {
          buf.write_char(',')
        }
        write_expr(buf, a, 0, scope)
      }
      buf.write_char(')')
    }
    ArrayConst(rows) => {
      buf.write_char('{')
      for i, row in rows {
        if i > 0 {
          buf.write_char(';')
        }
        for j, x in row {
          if j > 0 {
            buf.write_char(',')
          }
          write_value(buf, x)
        }
      }
      buf.write_char('}')
    }
    Paren(x) => {
      buf.write_char('(')
      write_expr(buf, x, 0, scope)
      buf.write_char(')')
    }
    Union(xs) => {
      buf.write_char('(')
      for i, x in xs {
        if i > 0 {
          buf.write_char(',')
        }
        write_expr(buf, x, 0, scope)
      }
      buf.write_char(')')
    }
    Missing => ()
    Structured(r) => write_structured(buf, r)
  }
  if wrap {
    buf.write_char(')')
  }
}

///|
fn write_area(buf : StringBuilder, sheet : String?, area : AreaRef) -> Unit {
  write_sheet(buf, sheet)
  match area {
    Cells(a, b) => {
      write_cell_addr(buf, a)
      buf.write_char(':')
      write_cell_addr(buf, b)
    }
    Cols(a, b) => {
      write_line(buf, a, true)
      buf.write_char(':')
      write_line(buf, b, true)
    }
    Rows(a, b) => {
      write_line(buf, a, false)
      buf.write_char(':')
      write_line(buf, b, false)
    }
  }
}

///|
/// 数式の中の数値の綴り。指数は Excel の書き方（`1.5E-07`）にする。
fn number_literal(n : Double) -> String {
  let s = n.to_string()
  guard s.find("e") is Some(i) else { return s }
  let mantissa = s[:i].to_owned()
  let exp = s[i + 1:].to_owned()
  let (sign, digits) = if exp.has_prefix("-") {
    ("-", exp[1:].to_owned())
  } else if exp.has_prefix("+") {
    ("+", exp[1:].to_owned())
  } else {
    ("+", exp)
  }
  let digits = if digits.length() < 2 { "0" + digits } else { digits }
  mantissa + "E" + sign + digits
}

///|
/// 外部の参照。シート名が引用を要らなければ `[1]Sheet1!A1`、要れば番号ごと引用して `'[1]My Sheet'!A1`、名前だけなら
/// `[1]!名前`。
fn write_external(
  buf : StringBuilder,
  book : Int32,
  target : ExternalTarget,
) -> Unit {
  let sheet = match target {
    BookCell(s, _) | BookArea(s, _) | BookName(Some(s), _) => Some(s)
    BookName(None, _) => None
  }
  match sheet {
    Some(s) if sheet_needs_quote(s) => {
      buf.write_char('\'')
      buf.write_string("[\{book}]")
      buf.write_string(s.replace_all(old="'", new="''"))
      buf.write_char('\'')
    }
    Some(s) => buf.write_string("[\{book}]\{s}")
    None => buf.write_string("[\{book}]")
  }
  buf.write_char('!')
  match target {
    BookCell(_, a) => write_cell_addr(buf, a)
    BookArea(_, area) => write_area(buf, None, area)
    BookName(_, n) => buf.write_string(n)
  }
}

///|
fn write_sheet(buf : StringBuilder, sheet : String?) -> Unit {
  match sheet {
    None => ()
    Some(s) => {
      if sheet_needs_quote(s) {
        buf.write_string(quoted_sheet_name(s))
      } else {
        buf.write_string(s)
      }
      buf.write_char('!')
    }
  }
}

///|
/// シートの名前を、式の参照の形の引用 `'…'` で囲む（中の `'` は `''` にする）。引用の要らない名前も囲む。
/// 引用が要るときだけ囲むなら sheet_needs_quote と組む。
pub fn quoted_sheet_name(name : String) -> String {
  "'" + name.replace_all(old="'", new="''") + "'"
}

///|
/// 3D 参照のシートの並び `Sheet1:Sheet3!`。どちらかの名前が引用を要れば、両端をまとめて 1 組の引用で囲む
/// （[MS-XLSX] の `apostrophe sheet-name-special ":" sheet-name-special apostrophe`）。
fn write_span(buf : StringBuilder, span : SheetSpan) -> Unit {
  if sheet_needs_quote(span.first) || sheet_needs_quote(span.last) {
    buf.write_char('\'')
    buf.write_string(span.first.replace_all(old="'", new="''"))
    buf.write_char(':')
    buf.write_string(span.last.replace_all(old="'", new="''"))
    buf.write_char('\'')
  } else {
    buf.write_string(span.first)
    buf.write_char(':')
    buf.write_string(span.last)
  }
  buf.write_char('!')
}

///|
/// 英字か `_` で始まり、英数字と `_` `.` だけでできていて、セルの番地にも見えない名前だけは引用しない。
/// それ以外（空白、記号、ASCII の外の文字を含む名前）は引用する。Excel は引用した綴りも読む。
fn sheet_needs_quote(s : String) -> Bool {
  let cs = s.to_array()
  if cs.length() == 0 {
    return true
  }
  let first = cs[0]
  if !((first >= 'A' && first <= 'Z') ||
    (first >= 'a' && first <= 'z') ||
    first == '_') {
    return true
  }
  for c in cs {
    if !((c >= 'A' && c <= 'Z') ||
      (c >= 'a' && c <= 'z') ||
      (c >= '0' && c <= '9') ||
      c == '_' ||
      c == '.') {
      return true
    }
  }
  parse_cell_addr(s) is Some(_) ||
  s.to_upper() == "TRUE" ||
  s.to_upper() == "FALSE"
}

///|
fn write_cell_addr(buf : StringBuilder, a : CellAddr) -> Unit {
  if a.col_abs {
    buf.write_char('$')
  }
  buf.write_string(@core.col_to_letters(a.col))
  if a.row_abs {
    buf.write_char('$')
  }
  buf.write_string((a.row + 1).to_string())
}

///|
fn write_line(buf : StringBuilder, l : LineRef, is_col : Bool) -> Unit {
  if l.abs {
    buf.write_char('$')
  }
  if is_col {
    buf.write_string(@core.col_to_letters(l.index))
  } else {
    buf.write_string((l.index + 1).to_string())
  }
}

///|
fn write_value(buf : StringBuilder, v : @core.Value) -> Unit {
  match v {
    Number(n) => buf.write_string(number_literal(n))
    Text(s) => write_expr(buf, Text(s), 0, [])
    Bool(b) => write_expr(buf, Bool(b), 0, [])
    Error(e) => buf.write_string(e.to_excel())
    Empty => ()
  }
}

///|
/// 共有の式（xlsx の `t="shared"`）を、基準のセルから drow 行、dcol 列ずらしたセルの式にする。
/// `$` の付いていない行と列だけが動く。シートの外へ出た参照は `#REF!` になる。
/// qualified が偽なら、シート名の付いた参照はずらさない（並べ替えで動いた式。@formula.sort_rewrite）。
pub fn Expr::shift(
  self : Expr,
  drow : Int32,
  dcol : Int32,
  qualified~ : Bool = true,
) -> Expr {
  let go = (e : Expr) => e.shift(drow, dcol, qualified~)
  match self {
    Cell(Some(_), _) | Area(Some(_), _) | Ref3d(_, _) if !qualified => self
    Cell(sheet, a) =>
      match shift_addr(a, drow, dcol) {
        Some(b) => Cell(sheet, b)
        None => Error(Ref)
      }
    Area(sheet, area) =>
      match shift_area(area, drow, dcol) {
        Some(a2) => Area(sheet, a2)
        None => Error(Ref)
      }
    Ref3d(span, area) =>
      match shift_area(area, drow, dcol) {
        Some(a2) => Ref3d(span, a2)
        None => Error(Ref)
      }
    External(_, _) if !qualified => self
    External(book, BookCell(s, a)) =>
      match shift_addr(a, drow, dcol) {
        Some(b) => External(book, BookCell(s, b))
        None => Error(Ref)
      }
    External(book, BookArea(s, area)) =>
      match shift_area(area, drow, dcol) {
        Some(a2) => External(book, BookArea(s, a2))
        None => Error(Ref)
      }
    External(_, BookName(_, _)) => self
    Unary(op, x) => Unary(op, go(x))
    Percent(x) => Percent(go(x))
    Binary(op, l, r) => Binary(op, go(l), go(r))
    Call(name, args) => Call(name, args.map(go))
    Apply(f, args) => Apply(go(f), args.map(go))
    Paren(x) => Paren(go(x))
    Union(xs) => Union(xs.map(go))
    Number(_)
    | Text(_)
    | Bool(_)
    | Error(_)
    | Name(_)
    | SheetName(_, _)
    | Structured(_)
    | OptionalParam(_)
    | ArrayConst(_)
    | Missing => self
  }
}

///|
/// 範囲の相対の端をずらす。シートの外へ出れば None。
fn shift_area(area : AreaRef, drow : Int32, dcol : Int32) -> AreaRef? {
  if drow == 0 && dcol == 0 {
    return Some(area)
  }
  match area {
    Cells(a, b) =>
      match (shift_addr(a, drow, dcol), shift_addr(b, drow, dcol)) {
        (Some(a2), Some(b2)) => Some(Cells(a2, b2))
        _ => None
      }
    Cols(a, b) =>
      match
        (
          shift_line(a, dcol, @core.MAX_COLS),
          shift_line(b, dcol, @core.MAX_COLS),
        ) {
        (Some(a2), Some(b2)) => Some(Cols(a2, b2))
        _ => None
      }
    Rows(a, b) =>
      match
        (
          shift_line(a, drow, @core.MAX_ROWS),
          shift_line(b, drow, @core.MAX_ROWS),
        ) {
        (Some(a2), Some(b2)) => Some(Rows(a2, b2))
        _ => None
      }
  }
}

///|
fn shift_addr(a : CellAddr, drow : Int32, dcol : Int32) -> CellAddr? {
  if drow == 0 && dcol == 0 {
    return Some(a)
  }
  let row = if a.row_abs { a.row } else { a.row + drow }
  let col = if a.col_abs { a.col } else { a.col + dcol }
  if row < 0 || row >= @core.MAX_ROWS || col < 0 || col >= @core.MAX_COLS {
    None
  } else {
    Some({ ..a, row, col, })
  }
}

///|
fn shift_line(l : LineRef, d : Int32, limit : Int32) -> LineRef? {
  let index = if l.abs { l.index } else { l.index + d }
  if index < 0 || index >= limit {
    None
  } else {
    Some({ ..l, index, })
  }
}

///|
/// 共有の式の基準のセル `from` の式を、`to` のセルの式にする。
pub fn shift_formula(
  formula : String,
  from : @core.CellRef,
  to : @core.CellRef,
) -> String raise ParseError {
  parse(formula).shift(to.row - from.row, to.col - from.col).to_formula()
}
