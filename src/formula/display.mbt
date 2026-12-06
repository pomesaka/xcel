///|
/// 式の文字の綴りを、Excel の画面の綴りに直す（数式バー、CLI の read、/api/cell、FORMULATEXT が使う）。
/// ファイルに書き戻す式は元の文字のまま持ち、ここは見せるためだけに使う。

///|
/// 式の文字を、書き換えに要る単位に分けたもの。つなげば元の文字に戻る。
#derive(Eq, Debug)
pub(all) enum FormulaPiece {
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
pub fn FormulaPiece::text(self : FormulaPiece) -> String {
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
pub fn formula_pieces(text : String) -> Array[FormulaPiece] {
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
/// LAMBDA の省ける引数の `_xlop.y` は `[y]` にする。
/// 文字列の定数 `"…"`、引用したシート名 `'…'`、構造化参照の `[…]` の中は変えない。
/// `_xlfn.ANCHORARRAY(x)` は `x#`、`_xlfn.SINGLE(x)` は `@x` にする。`#` は x が参照（シート名と `:` を含んでよい）の
/// とき、`@` は x が参照か 1 つの関数の呼び出しのときだけ付け、ほかは接頭辞だけを外す。
/// 根拠: Excel は、こぼれた範囲の参照 `A1#` と暗黙の交差 `@` を、xlsx に `_xlfn.ANCHORARRAY` と `_xlfn.SINGLE` で書く
/// （https://learn.microsoft.com/en-us/openspecs/office_standards/ms-xlsx/ 、Excel の動的配列の互換の説明）。
/// FIXME: 関数の呼び出しの `@` と、参照でない x を接頭辞だけ外して見せることは、実機で確かめていない。
pub fn display_formula(text : String) -> String {
  let lower = text.to_lower()
  guard lower.contains("_xl") else { return text }
  let ps = formula_pieces(text)
  let buf = StringBuilder(capacity=text.length())
  write_display(buf, ps, 0, ps.length())
  buf.to_string()
}

///|
/// ps の from から to の手前までを、画面の綴りで書く。
fn write_display(
  buf : StringBuilder,
  ps : Array[FormulaPiece],
  from : Int32,
  to : Int32,
) -> Unit {
  let mut i = from
  while i < to {
    match ps[i] {
      Word(w) => {
        let l = w.to_lower()
        let anchor = l == "_xlfn.anchorarray"
        if (anchor || l == "_xlfn.single") &&
          i + 1 < to &&
          ps[i + 1] is Sym('(') &&
          close_paren(ps, i + 1, to) is Some(j) &&
          is_operand(ps, i + 2, j, allow_call=!anchor) {
          if !anchor {
            buf.write_char('@')
          }
          write_display(buf, ps, i + 2, j)
          if anchor {
            buf.write_char('#')
          }
          i = j + 1
          continue
        }
        // LAMBDA の省ける引数の宣言は、画面では `[y]`
        if l.has_prefix("_xlop.") && w.length() > 6 {
          buf.write_char('[')
          buf.write_string(String::from_array(w.to_array()[6:]))
          buf.write_char(']')
          i += 1
          continue
        }
        let mut w = w
        while hidden_prefixes.search_by(h => w.to_lower().has_prefix(h))
              is Some(k) {
          w = String::from_array(w.to_array()[hidden_prefixes[k].length():])
        }
        buf.write_string(w)
      }
      p => buf.write_string(p.text())
    }
    i += 1
  }
}

///|
/// open の `(` に対応する `)` の位置（to の手前まで探す）。
fn close_paren(ps : Array[FormulaPiece], open : Int32, to : Int32) -> Int32? {
  let mut depth = 0
  for k in open..<to {
    match ps[k] {
      Sym('(') => depth += 1
      Sym(')') => {
        depth -= 1
        if depth == 0 {
          return Some(k)
        }
      }
      _ => ()
    }
  }
  None
}

///|
/// from から to の手前までが、参照（語、引用したシート名、`!` と `:`）か、allow_call なら 1 つの関数の呼び出しか。
fn is_operand(
  ps : Array[FormulaPiece],
  from : Int32,
  to : Int32,
  allow_call~ : Bool,
) -> Bool {
  if from >= to {
    return false
  }
  if allow_call &&
    ps[from] is Word(_) &&
    from + 1 < to &&
    ps[from + 1] is Sym('(') &&
    close_paren(ps, from + 1, to) == Some(to - 1) {
    return true
  }
  for k in from..<to {
    match ps[k] {
      Word(_) | Quoted(_) | Sym('!' | ':') => ()
      _ => return false
    }
  }
  true
}
