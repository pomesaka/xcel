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
  while i > 0 && text[i] == ' ' {
    i -= 1
  }
  match text[i] {
    '=' | '+' | '-' | '*' | '/' | '^' | '&' | '<' | '>' | '(' | ',' | ';' =>
      true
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
