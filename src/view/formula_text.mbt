///|
/// 式の文字を、書き換えに要る単位に分けたもの。つなげば元の文字に戻る。
priv enum Piece {
  /// 名前、関数の名前、セルの参照、数など、記号と空白で区切られる語
  Word(String)
  /// 演算子と区切りの記号 1 文字
  Sym(Char)
  /// 引用したシート名 `'…'`（引用符を含む）
  Quoted(String)
  /// 中を書き換えない部分。文字列の定数 `"…"`、構造化参照と外部参照の `[…]`、空白
  Raw(String)
}

///|
fn Piece::text(self : Piece) -> String {
  match self {
    Word(s) | Quoted(s) | Raw(s) => s
    Sym(c) => c.to_string()
  }
}

///|
fn is_formula_symbol(c : Char) -> Bool {
  "+-*/^&=<>(),;:!{}%@#".contains_char(c)
}

///|
/// 式の文字を Piece に分ける。`"…"` と `'…'` は引用符を 2 つ重ねた逃がしを読み、`[…]` は入れ子と、
/// 構造化参照の逃がしの印 `'`（次の 1 文字をそのまま読む）を読む。
/// 閉じていない引用と括弧は、式の終わりまでを 1 つの Raw にする。
fn formula_pieces(text : String) -> Array[Piece] {
  let chars = text.to_array()
  let n = chars.length()
  let out = []
  let take = (from : Int32, to : Int32) => String::from_array(chars[from:to])
  let mut i = 0
  while i < n {
    let c = chars[i]
    if c == '"' || c == '\'' {
      let mut j = i + 1
      while j < n {
        if chars[j] == c {
          if j + 1 < n && chars[j + 1] == c {
            j += 2
            continue
          }
          j += 1
          break
        }
        j += 1
      }
      let s = take(i, if j > n { n } else { j })
      out.push(if c == '"' { Raw(s) } else { Quoted(s) })
      i = j
    } else if c == '[' {
      let mut depth = 0
      let mut j = i
      while j < n {
        let d = chars[j]
        if d == '\'' {
          j += 2
          continue
        }
        if d == '[' {
          depth += 1
        } else if d == ']' {
          depth -= 1
          if depth == 0 {
            j += 1
            break
          }
        }
        j += 1
      }
      let j = if j > n { n } else { j }
      out.push(Raw(take(i, j)))
      i = j
    } else if c == ' ' || c == '\n' || c == '\r' || c == '\t' {
      out.push(Raw(c.to_string()))
      i += 1
    } else if is_formula_symbol(c) {
      out.push(Sym(c))
      i += 1
    } else {
      let mut j = i
      while j < n &&
            !is_formula_symbol(chars[j]) &&
            !"\"'[ \n\r\t".contains_char(chars[j]) {
        j += 1
      }
      out.push(Word(take(i, j)))
      i = j
    }
  }
  out
}

///|
let hidden_prefixes : Array[String] = ["_xlfn.", "_xlws.", "_xlpm."]

///|
/// 式を Excel の画面に近い綴りにする。語の頭の `_xlfn.` `_xlws.` `_xlpm.` の接頭辞を外す（大文字と小文字を区別しない）。
/// 文字列の定数 `"…"`、引用したシート名 `'…'`、構造化参照の `[…]` の中は変えない。`_xlfn.SINGLE(x)` と
/// `_xlfn.ANCHORARRAY(x)` は、Excel の画面の `@x` と `x#` に直さず、接頭辞だけを外す。
/// 見せるためだけの綴りで、ファイルに書き戻す式は元の文字のまま持つ。
pub fn display_formula(text : String) -> String {
  guard text.to_lower().contains("_xl") else { return text }
  let buf = StringBuilder(capacity=text.length())
  for p in formula_pieces(text) {
    match p {
      Word(w) => {
        let mut w = w
        while hidden_prefixes.search_by(h => w.to_lower().has_prefix(h))
              is Some(k) {
          w = String::from_array(w.to_array()[hidden_prefixes[k].length():])
        }
        buf.write_string(w)
      }
      other => buf.write_string(other.text())
    }
  }
  buf.to_string()
}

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
  let pieces = formula_pieces(text)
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
  let word = (i : Int32) => {
    match pieces[i] {
      Word(w) => w
      _ => ""
    }
  }
  let buf = StringBuilder(capacity=text.length())
  for i, p in pieces {
    guard p is Word(w) else {
      buf.write_string(p.text())
      continue
    }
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
    buf.write_string(out)
  }
  buf.to_string()
}
