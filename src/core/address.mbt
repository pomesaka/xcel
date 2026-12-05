///|
/// Excel の上限。列は XFD（16384 列）、行は 1048576 行。
pub const MAX_COLS : Int32 = 16384

///|
pub const MAX_ROWS : Int32 = 1048576

///|
/// セルの位置。row と col は 0 から数える（A1 は row=0, col=0）。
#derive(Eq, Hash, Compare, Debug)
pub(all) struct CellRef {
  row : Int32
  col : Int32
}

///|
/// 0 から数えた列の番号を、A、B、…、Z、AA の綴りにする。
pub fn col_to_letters(col : Int32) -> String {
  let buf = StringBuilder()
  let chars : Array[Char] = []
  let mut n = col + 1
  while n > 0 {
    let r = (n - 1) % 26
    chars.push(Int32::unsafe_to_char(65 + r))
    n = (n - 1) / 26
  }
  for i = chars.length() - 1; i >= 0; i = i - 1 {
    buf.write_char(chars[i])
  }
  buf.to_string()
}

///|
/// A、AA などの綴りを、0 から数えた列の番号にする。英大文字以外を含むか、上限を超えれば None。
pub fn letters_to_col(s : StringView) -> Int32? {
  if s.length() == 0 {
    return None
  }
  let mut n = 0
  for c in s {
    if c < 'A' || c > 'Z' {
      return None
    }
    n = n * 26 + (c.to_int() - 64)
    if n > MAX_COLS {
      return None
    }
  }
  Some(n - 1)
}

///|
/// `B3` の形を CellRef にする。`$` は読み飛ばす（絶対参照かどうかは式の側が持つ）。
pub fn CellRef::parse(s : StringView) -> CellRef? {
  let letters = StringBuilder()
  let digits = StringBuilder()
  let mut seen_digit = false
  for c in s {
    if c == '$' {
      continue
    } else if c >= 'A' && c <= 'Z' && !seen_digit {
      letters.write_char(c)
    } else if c >= '0' && c <= '9' && letters.to_string().length() > 0 {
      seen_digit = true
      digits.write_char(c)
    } else {
      return None
    }
  }
  let col = match letters_to_col(letters.to_string()) {
    Some(c) => c
    None => return None
  }
  let d = digits.to_string()
  if d.length() == 0 || d.has_prefix("0") {
    return None
  }
  let row = @string.parse_int(d) catch { _ => return None }
  if row < 1 || row > MAX_ROWS {
    return None
  }
  Some({ row: row - 1, col, })
}

///|
/// A1 形式の綴り。
pub fn CellRef::to_a1(self : CellRef) -> String {
  col_to_letters(self.col) + (self.row + 1).to_string()
}

///|
/// 長方形の範囲。start が左上、end が右下になるように作る。
#derive(Eq, Debug)
pub(all) struct Range {
  start : CellRef
  end : CellRef
}

///|
/// `A1:C3` か `B2`（1 セルの範囲）を読む。逆向きに書かれた範囲は左上と右下に直す。
pub fn Range::parse(s : StringView) -> Range? {
  let parts = s.split(":").to_array()
  match parts {
    [one] =>
      match CellRef::parse(one) {
        Some(c) => Some({ start: c, end: c, })
        None => None
      }
    [a, b] =>
      match (CellRef::parse(a), CellRef::parse(b)) {
        (Some(x), Some(y)) =>
          Some({
            start: {
              row: @cmp.minimum(x.row, y.row),
              col: @cmp.minimum(x.col, y.col),
            },
            end: {
              row: @cmp.maximum(x.row, y.row),
              col: @cmp.maximum(x.col, y.col),
            },
          })
        _ => None
      }
    _ => None
  }
}

///|
pub fn Range::contains(self : Range, c : CellRef) -> Bool {
  c.row >= self.start.row &&
  c.row <= self.end.row &&
  c.col >= self.start.col &&
  c.col <= self.end.col
}

///|
/// 2 つの範囲が 1 つ以上のセルを共有するか。
pub fn Range::overlaps(self : Range, other : Range) -> Bool {
  self.start.row <= other.end.row &&
  other.start.row <= self.end.row &&
  self.start.col <= other.end.col &&
  other.start.col <= self.end.col
}

///|
pub fn Range::to_a1(self : Range) -> String {
  if self.start == self.end {
    self.start.to_a1()
  } else {
    self.start.to_a1() + ":" + self.end.to_a1()
  }
}
