///|
/// 1 つの向き（行か列）の、位置と大きさ。描く範囲を二分探索で求めるために、先頭からの位置を持つ。
/// starts[i] は i 番目の始まりの位置（ピクセル）、starts[n] は全体の長さ。
struct Axis {
  starts : Array[Double]
}

///|
/// sizes の順に並べた軸を作る。
fn Axis::new(sizes : Array[Double]) -> Axis {
  let starts = Array::make(sizes.length() + 1, 0.0)
  for i, s in sizes {
    starts[i + 1] = starts[i] + s
  }
  { starts, }
}

///|
fn Axis::count(self : Axis) -> Int32 {
  self.starts.length() - 1
}

///|
fn Axis::total(self : Axis) -> Double {
  self.starts[self.count()]
}

///|
fn Axis::start(self : Axis, i : Int32) -> Double {
  self.starts[i]
}

///|
fn Axis::size(self : Axis, i : Int32) -> Double {
  self.starts[i + 1] - self.starts[i]
}

///|
/// 位置 pos を含む番号。範囲の外は端に寄せる。0 件の軸では 0。
fn Axis::index_at(self : Axis, pos : Double) -> Int32 {
  let n = self.count()
  if n == 0 || pos <= 0.0 {
    return 0
  }
  if pos >= self.total() {
    return n - 1
  }
  // starts[lo] <= pos < starts[hi] を保つ
  let mut lo = 0
  let mut hi = n
  while hi - lo > 1 {
    let mid = (lo + hi) / 2
    if self.starts[mid] <= pos {
      lo = mid
    } else {
      hi = mid
    }
  }
  lo
}

///|
/// 固定した先頭 frozen 個の後ろで、スクロール量 scroll、見える長さ view のときに描く番号の範囲 [from, to)。
fn Axis::visible(
  self : Axis,
  frozen : Int32,
  scroll : Double,
  view : Double,
) -> (Int32, Int32) {
  let n = self.count()
  if frozen >= n {
    return (n, n)
  }
  let base = self.starts[frozen]
  let from = self.index_at(base + scroll)
  let to = self.index_at(base + scroll + view) + 1
  (from, @cmp.maximum(from, to))
}

///|
/// Excel の列の幅（文字の幅を単位）をピクセルに。Calibri 11 の数字の幅 7 ピクセルと、左右の余白 5 ピクセル。
/// 幅 8.43 は 64 ピクセルになる。
fn col_px(width : Double) -> Double {
  (width * 7.0 + 5.0).floor()
}

///|
/// 行の高さ（ポイント）をピクセルに（96 dpi）。15 ポイントは 20 ピクセル。
fn row_px(points : Double) -> Double {
  (points * 96.0 / 72.0).round()
}

///|
/// 列の綴り（0 → A、26 → AA）。
fn col_letters(col : Int32) -> String {
  let mut n = col + 1
  let chars = []
  while n > 0 {
    let r = (n - 1) % 26
    chars.push(Int32::unsafe_to_char(65 + r))
    n = (n - 1) / 26
  }
  chars.rev_in_place()
  String::from_array(chars)
}
