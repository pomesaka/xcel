///|
/// 式を打つ途中の、参照の差し込みと `$` の切り替え。画面が、矢印キーと押した所で参照を差し込み、F4 で `$` を回すのに使う。

///|
/// 打っている文字が式か（`=` で始まる）。参照の色分け、差し込み、`$` の切り替えは、式のときだけ働く。
pub fn is_formula_text(text : String) -> Bool {
  text.has_prefix("=")
}

///|
/// 式の caret の位置（UTF-16）に参照を差し込めるか。式で、caret の前の空白でない文字が `=`、演算子、`(`、`,` の
/// どれかのとき。閉じていない文字列の定数の中（caret の前の `"` が奇数）では差し込まない。
pub fn ref_insert_point(text : String, caret : Int32) -> Bool {
  guard is_formula_text(text) && caret >= 1 && caret <= text.length() else {
    return false
  }
  let mut quotes = 0
  for k in 0..<caret {
    if text[k] == '"' {
      quotes += 1
    }
  }
  guard quotes % 2 == 0 else { return false }
  let mut i = caret - 1
  // 式の字句と同じく、空白、タブ、改行（⌥Enter で入れた）を読み飛ばす
  while i > 0 &&
        (
          text[i] == ' ' ||
          text[i] == '\n' ||
          text[i] == '\r' ||
          text[i] == '\t'
        ) {
    i -= 1
  }
  match text[i] {
    '=' | '+' | '-' | '*' | '/' | '^' | '&' | '<' | '>' | '(' | ',' => true
    _ => false
  }
}

///|
/// caret の位置（参照の中か、すぐ後ろ）の参照の `$` を、`A1` → `$A$1` → `A$1` → `$A1` → `A1` の順に 1 つ進める。
/// 範囲は両方の角を同じ形にする。返すのは書き換えた式と、参照の後ろの位置。式でないか、参照が無ければ None。
/// FIXME: 列だけと行だけの参照（`A:C`、`3:5`）は回さない
pub fn cycle_absolute(text : String, caret : Int32) -> (String, Int32)? {
  guard is_formula_text(text) else { return None }
  let refs = formula_refs(text)
  guard refs.search_by(f => f.start <= caret && caret <= f.end) is Some(k) else {
    return None
  }
  let f = refs[k]
  let seg = text.clamped_view(start=f.start, end=f.end).to_owned()
  // シート名はそのまま。最後の `!` の後ろが角
  let (head, body) = match seg.rev_find("!") {
    Some(i) =>
      (
        seg.clamped_view(end=i + 1).to_owned(),
        seg.clamped_view(start=i + 1).to_owned(),
      )
    None => ("", seg)
  }
  let corners : Array[(RefPart, RefPart)] = []
  for s in body.split(":") {
    guard cell_parts(s.to_owned()) is Some(p) else { return None }
    corners.push(p)
  }
  // 1 つめの角の形から次の形を決める
  let (c, r) = corners[0]
  let (col_abs, row_abs) = match (c.absolute, r.absolute) {
    (false, false) => (true, true)
    (true, true) => (false, true)
    (false, true) => (true, false)
    (true, false) => (false, false)
  }
  let written = corners.map(p => {
    (if col_abs { "$" } else { "" }) +
    @core.col_to_letters(p.0.index) +
    (if row_abs { "$" } else { "" }) +
    (p.1.index + 1).to_string()
  })
  let out = head + written.join(":")
  let before = text.clamped_view(end=f.start).to_owned()
  let after = text.clamped_view(start=f.end).to_owned()
  Some((before + out + after, f.start + out.length()))
}

///|
/// ASCII の英字か。
fn is_letter(ch : UInt16) -> Bool {
  let c = ch.to_int()
  (c >= 'A'.to_int() && c <= 'Z'.to_int()) ||
  (c >= 'a'.to_int() && c <= 'z'.to_int())
}

///|
/// 関数の名前に使える文字（英数字、`.`、`_`）か。
fn name_char(ch : UInt16) -> Bool {
  let c = ch.to_int()
  is_letter(ch) ||
  (c >= '0'.to_int() && c <= '9'.to_int()) ||
  c == '.'.to_int() ||
  c == '_'.to_int()
}

///|
/// 打っている途中の関数の名前の候補。caret の直前が、参照を差し込める位置（ref_insert_point）から始まる英字の語なら、
/// その語の始まりと、語で始まる実装した関数の名前（大文字と小文字を区別せず、辞書順）を返す。ほかは None。
/// 名前の一覧は @formula.implemented_function_names だけから引く。
pub fn function_candidates(
  text : String,
  caret : Int32,
) -> (Int32, Array[String])? {
  guard is_formula_text(text) && caret <= text.length() else { return None }
  let mut start = caret
  while start > 1 && name_char(text.code_unit_at(start - 1)) {
    start -= 1
  }
  guard start < caret && is_letter(text.code_unit_at(start)) else {
    return None
  }
  guard ref_insert_point(text, start) else { return None }
  let prefix = text.clamped_view(start~, end=caret).to_owned().to_upper()
  let names = @formula.implemented_function_names().filter(n => {
    n.has_prefix(prefix)
  })
  guard !names.is_empty() else { return None }
  names.sort_by((a, b) => a.lexical_compare(b))
  Some((start, names))
}

///|
/// caret を囲むいちばん内側の関数の呼び出しの名前（大文字）と、caret が何番目の引数か（0 から）。
/// 文字列の定数（`"…"`）、引用したシート名（`'…'`）、配列の定数（`{…}`）の中の `,` と括弧は数えない。
/// 関数の呼び出しの中でなければ None。
pub fn call_at(text : String, caret : Int32) -> (String, Int32)? {
  guard is_formula_text(text) && caret <= text.length() else { return None }
  // (名前, 引数の番号)。名前の無い括弧（`(1+2)`）と配列の定数は名前を空にして積む
  let stack : Array[(String, Int32)] = []
  let mut i = 1
  while i < caret {
    let ch = text[i]
    if ch == '"' || ch == '\'' {
      // 閉じる引用まで飛ばす（`""` と `''` は中の引用）
      let mut j = i + 1
      while j < caret && text[j] != ch {
        j += 1
      }
      i = j + 1
      continue
    }
    match ch {
      '(' => {
        let mut s = i
        while s > 1 && name_char(text.code_unit_at(s - 1)) {
          s -= 1
        }
        stack.push((text.clamped_view(start=s, end=i).to_owned().to_upper(), 0))
      }
      '{' => stack.push(("{", 0))
      ')' | '}' => ignore(stack.pop())
      ',' =>
        match stack.last() {
          Some((name, k)) => stack[stack.length() - 1] = (name, k + 1)
          None => ()
        }
      _ => ()
    }
    i += 1
  }
  // 配列の定数と名前の無い括弧の中なら、その外の呼び出し
  for k = stack.length() - 1; k >= 0; k = k - 1 {
    let (name, n) = stack[k]
    if name != "" && name != "{" {
      return Some((name, n))
    }
  }
  None
}
