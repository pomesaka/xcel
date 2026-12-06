///|
/// 参照の語の、行か列の 1 つの部分（`$` の有無と 0 からの番号）。
priv struct RefPart {
  absolute : Bool
  index : Int32
}

///|
/// `$?英字{1,3}` を列に、`$?数字+` を行に読む。読めなければ None。
fn col_part(s : String) -> RefPart? {
  let abs = s.has_prefix("$")
  let body = if abs { String::from_array(s.to_array()[1:]) } else { s }
  guard body.length() >= 1 && body.length() <= 3 else { return None }
  match @core.letters_to_col(body.to_upper()) {
    Some(col) => Some({ absolute: abs, index: col, })
    None => None
  }
}

///|
fn row_part(s : String) -> RefPart? {
  let abs = s.has_prefix("$")
  let body = if abs { String::from_array(s.to_array()[1:]) } else { s }
  guard body.length() >= 1 &&
    body.length() <= 7 &&
    body.iter().all(c => c >= '0' && c <= '9') else {
    return None
  }
  let n = @string.parse_int(body, radix=10) catch { _ => return None }
  guard n >= 1 && n <= @core.MAX_ROWS else { return None }
  Some({ absolute: abs, index: n - 1, })
}

///|
/// セルの参照の語（`B3`、`$B$3`）を列と行に分ける。
fn cell_parts(w : String) -> (RefPart, RefPart)? {
  let chars = w.to_array()
  let mut i = 0
  if i < chars.length() && chars[i] == '$' {
    i += 1
  }
  while i < chars.length() &&
        (
          (chars[i] >= 'A' && chars[i] <= 'Z') ||
          (chars[i] >= 'a' && chars[i] <= 'z')
        ) {
    i += 1
  }
  let col = String::from_array(chars[:i])
  let row = String::from_array(chars[i:])
  match (col_part(col), row_part(row)) {
    (Some(c), Some(r)) => Some((c, r))
    _ => None
  }
}

///|
fn rel_row(p : RefPart, at : @core.CellRef) -> String {
  if p.absolute {
    "R\{p.index + 1}"
  } else {
    "R[\{p.index - at.row}]"
  }
}

///|
fn rel_col(p : RefPart, at : @core.CellRef) -> String {
  if p.absolute {
    "C\{p.index + 1}"
  } else {
    "C[\{p.index - at.col}]"
  }
}

///|
/// 式の中の、sheet（比べているシート）を指す参照を、at からの相対の形（`R[1]C[-2]`、`$` の付いた側は `R5`、
/// `C3` の絶対の番号）に直す。行だけの参照（`3:5`）は `R[..]`、列だけの参照（`A:C`）は `C[..]` にする。
/// ほかのシートを指す参照は、行の挿入でずれないので、元の文字のまま残す。
/// シート名の付かない参照は sheet を指すと見る。
fn relative_formula(
  text : String,
  at : @core.CellRef,
  sheet : String,
) -> String {
  let pieces = @formula.formula_pieces(text)
  let n = pieces.length()
  // i 番目の語の前に付いたシート名が sheet か（付いていなければ true）。範囲の後ろ半分は前半を継ぐ
  let mut range_self = true
  let on_sheet = (i : Int32) => {
    guard i >= 2 && pieces[i - 1] is Sym('!') else { return true }
    match pieces[i - 2] {
      Word(name) => name == sheet
      Quoted(q) => {
        let inner = String::from_array(q.to_array()[1:q.length() - 1])
        inner.replace_all(old="''", new="'") == sheet
      }
      _ => true
    }
  }
  let is_word_at = (i : Int32) => i >= 0 && i < n && pieces[i] is Word(_)
  // 端を切る参照（`A1.:.A10`）の点は、`:` の隣の語の端に付いて来る。参照として読むときは外す
  let lead_dot = (i : Int32, w : String) => {
    i >= 1 && pieces[i - 1] is Sym(':') && w.has_prefix(".")
  }
  let trail_dot = (i : Int32, w : String) => {
    i + 1 < n && pieces[i + 1] is Sym(':') && w.has_suffix(".")
  }
  let core = (i : Int32, w : String) => {
    let cs = w.to_array()
    let from = if lead_dot(i, w) { 1 } else { 0 }
    let to = if trail_dot(i, w) { cs.length() - 1 } else { cs.length() }
    if from >= to {
      w
    } else {
      String::from_array(cs[from:to])
    }
  }
  let word = (i : Int32) => {
    match pieces[i] {
      Word(w) => core(i, w)
      _ => ""
    }
  }
  let buf = StringBuilder(capacity=text.length())
  for i, p in pieces {
    guard p is Word(written) else {
      buf.write_string(p.text())
      continue
    }
    let w = core(i, written)
    let after_colon = i >= 1 && pieces[i - 1] is Sym(':') && is_word_at(i - 2)
    let mine = if after_colon { range_self } else { on_sheet(i) }
    range_self = mine
    let next_is_call = i + 1 < n && pieces[i + 1] is Sym('(')
    let paired = (f : (String) -> RefPart?) => {
      // `3:5` か `A:C` の片方なら、もう片方も同じ形か
      (
        i + 2 < n &&
        pieces[i + 1] is Sym(':') &&
        is_word_at(i + 2) &&
        f(word(i + 2)) is Some(_)
      ) ||
      (after_colon && f(word(i - 2)) is Some(_))
    }
    let out = if !mine ||
      next_is_call ||
      (i + 1 < n && pieces[i + 1] is Sym('!')) {
      w
    } else {
      match cell_parts(w) {
        Some((c, r)) => rel_row(r, at) + rel_col(c, at)
        None =>
          match (row_part(w), col_part(w)) {
            (Some(r), _) if paired(row_part) => rel_row(r, at)
            (_, Some(c)) if paired(col_part) => rel_col(c, at)
            _ => w
          }
      }
    }
    if w != written && lead_dot(i, written) {
      buf.write_char('.')
    }
    buf.write_string(out)
    if w != written && trail_dot(i, written) {
      buf.write_char('.')
    }
  }
  buf.to_string()
}
