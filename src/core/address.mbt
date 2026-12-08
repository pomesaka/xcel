///|
/// Excel の上限。列は XFD（16384 列）、行は 1048576 行。
pub const MAX_COLS : Int32 = 16384

///|
pub const MAX_ROWS : Int32 = 1048576

///|
/// セルの位置。row と col は 0 から数える（A1 は row=0, col=0）。
/// Compare の順は行、列（欄の並びの順で derive が決める）。xlsx のセルの並べと top_left がこの順に頼るので、欄の順を変えない。
#valtype
#derive(Eq, Hash, Compare, Debug)
pub(all) struct CellRef {
  row : Int32
  col : Int32
}

///|
/// 0 から数えた列の番号を、A、B、…、Z、AA の綴りにする。
pub fn col_to_letters(col : Int32) -> String {
  if col >= 0 && col < short_col_names.length() {
    return short_col_names[col]
  }
  letters_of(col)
}

///|
/// 2 文字まで（A から ZZ）の列の綴り。行の編集は式の参照の数だけ綴りを作るので、作り置きを返す
let short_col_names : FixedArray[String] = FixedArray::makei(
  26 + 26 * 26,
  letters_of,
)

///|
fn letters_of(col : Int32) -> String {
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
  parse_a1(s.length(), i => s.unsafe_get(i).to_int())
}

///|
/// `CellRef::parse` と同じ規則で、ASCII のバイト列（xlsx の部品の `r` 属性）を読む。
/// xlsx を開くときにセルの数だけ呼ぶので、文字列を作らずに読む。
pub fn CellRef::parse_ascii(s : BytesView) -> CellRef? {
  parse_a1(s.length(), i => s.unsafe_get(i).to_int())
}

///|
/// `B3` の形の読み。at は i 番目の文字（code unit かバイト）。
fn parse_a1(n : Int32, at : (Int32) -> Int32) -> CellRef? {
  let mut col = 0
  let mut letters = 0
  let mut row = 0
  let mut digits = 0
  for i in 0..<n {
    let c = at(i)
    if c == '$' {
      continue
    } else if c >= 'A' && c <= 'Z' && digits == 0 {
      col = col * 26 + (c - 64)
      letters += 1
      if col > MAX_COLS {
        return None
      }
    } else if c >= '0' && c <= '9' && letters > 0 {
      // 先頭の 0 は断る
      if digits == 0 && c == '0' {
        return None
      }
      row = row * 10 + (c - 48)
      digits += 1
      if row > MAX_ROWS {
        return None
      }
    } else {
      return None
    }
  }
  if letters == 0 || digits == 0 {
    return None
  }
  Some({ row: row - 1, col: col - 1, })
}

///|
/// A1 形式の綴り。
pub fn CellRef::to_a1(self : CellRef) -> String {
  col_to_letters(self.col) + (self.row + 1).to_string()
}

///|
/// 長方形の範囲。start が左上、end が右下になるように作る。
#valtype
#derive(Eq, Debug)
pub(all) struct Range {
  start : CellRef
  end : CellRef
}

///|
/// 2 つの角 a と b を含む最小の範囲。どちらが左上でもよい。
pub fn Range::spanning(a : CellRef, b : CellRef) -> Range {
  {
    start: { row: @cmp.minimum(a.row, b.row), col: @cmp.minimum(a.col, b.col), },
    end: { row: @cmp.maximum(a.row, b.row), col: @cmp.maximum(a.col, b.col), },
  }
}

///|
/// self と other を両方含む最小の範囲。Range は pub(all) で字面でも組めるので、角の向きが逆に書かれた値も
/// 揃えてから囲む（寄せる前の refs.mbt の hull と同じ）。
pub fn Range::hull(self : Range, other : Range) -> Range {
  let lo = (a : Int32, b : Int32, c : Int32, d : Int32) => {
    @cmp.minimum(@cmp.minimum(a, b), @cmp.minimum(c, d))
  }
  let hi = (a : Int32, b : Int32, c : Int32, d : Int32) => {
    @cmp.maximum(@cmp.maximum(a, b), @cmp.maximum(c, d))
  }
  {
    start: {
      row: lo(self.start.row, self.end.row, other.start.row, other.end.row),
      col: lo(self.start.col, self.end.col, other.start.col, other.end.col),
    },
    end: {
      row: hi(self.start.row, self.end.row, other.start.row, other.end.row),
      col: hi(self.start.col, self.end.col, other.start.col, other.end.col),
    },
  }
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
        (Some(x), Some(y)) => Some(Range::spanning(x, y))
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
