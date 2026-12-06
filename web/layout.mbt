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
/// i 番目の大きさを size にし、後ろの始まりをずらす（見出しの境をドラッグしている間）。
fn Axis::set_size(self : Axis, i : Int32, size : Double) -> Unit {
  let d = size - self.size(i)
  for j in (i + 1)..<self.starts.length() {
    self.starts[j] += d
  }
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

///|
/// 左揃えの文字が、右の空いたセルへはみ出して届く最後の列（含む）。収まるなら c。
/// - need: 文字を描くのに要る幅（左右の余白を含む）
/// - occupied: 文字があるか結合の一部で、はみ出しを止める列
/// - limit: はみ出してよい列の上限（含まない）。描く範囲の端や固定の境目
/// 幅 0 の列（非表示）は越えて続ける。
fn overflow_end(
  c : Int32,
  need : Double,
  cols : Axis,
  occupied : (Int32) -> Bool,
  limit : Int32,
) -> Int32 {
  let start = cols.start(c)
  let mut end = c
  while start + need > cols.start(end + 1) &&
        end + 1 < limit &&
        !occupied(end + 1) {
    end = end + 1
  }
  end
}

///|
/// 見える行 [r0, r1) と列 [c0, c1) に掛かる塊の番号 (行の塊, 列の塊)。行の塊の順、その中で列の塊の順。
fn chunks_in_view(
  r0 : Int32,
  r1 : Int32,
  c0 : Int32,
  c1 : Int32,
  chunk_rows : Int32,
  chunk_cols : Int32,
) -> Array[(Int32, Int32)] {
  let out = []
  if r0 >= r1 || c0 >= c1 {
    return out
  }
  for cr in (r0 / chunk_rows)..<=((r1 - 1) / chunk_rows) {
    for cc in (c0 / chunk_cols)..<=((c1 - 1) / chunk_cols) {
      out.push((cr, cc))
    }
  }
  out
}

///|
/// change の本文の cells のうち、シート sheet のセルの番地。番地が読めないものは除く。
/// 書いたシートでないシートを見ているときは空（返事の cells は書いたシートのセルだけ）。
fn changed_cells(change : Json, sheet : String) -> Array[@core.CellRef] {
  guard change is Object(o) &&
    o.get("sheet") is Some(String(s)) &&
    s == sheet &&
    o.get("cells") is Some(Array(list)) else {
    return []
  }
  let out = []
  for c in list {
    if c is Object(cell) &&
      cell.get("at") is Some(String(a1)) &&
      @core.CellRef::parse(a1) is Some(at) {
      out.push(at)
    }
  }
  out
}

///|
/// 変わったセルが、描いている格子（rows 行、cols 列）の先に足した余白（extra_rows、extra_cols）に
/// 食い込んだか。食い込んだら形を取り直し、値のある範囲の先にいつも余白が残るように格子を伸ばす。
fn outgrows(rows : Int32, cols : Int32, cells : Array[@core.CellRef]) -> Bool {
  cells
  .iter()
  .any(at => at.row + 1 + extra_rows > rows || at.col + 1 + extra_cols > cols)
}

///|
/// i が、隠れた（大きさ 0 の）行か列の並びの始まりか。見出しの境に印を描くのに使う。
fn hidden_run_start(axis : Axis, i : Int32) -> Bool {
  i < axis.count() && axis.size(i) == 0.0 && (i == 0 || axis.size(i - 1) > 0.0)
}

///|
/// 印を境からどれだけずらして描くか。境をまたいで描くが、最初の行と列（境が見出しの区切りの線に重なる）は内側に寄せる。
fn hidden_mark_offset(i : Int32) -> Double {
  if i == 0 {
    1.0
  } else {
    -1.5
  }
}

///|
/// 隠れた行と列の印の色。見出しの線（#c8c8c8）より濃くし、見出しの文字（#555555）より薄くする
let hidden_mark_color : String = "#8a8a8a"

///|
/// ドラッグで選ぶとき、端でスクロールする 1 フレームの量。pos が lo より前なら負、hi より後ろなら正、間なら 0。
/// 端から離れるほど速くする（Excel と同じ）。最も遅くて 4px、最も速くて 64px。
fn edge_step(pos : Double, lo : Double, hi : Double) -> Double {
  let speed = fn(d : Double) { @cmp.minimum(4.0 + d / 2.0, 64.0) }
  if pos < lo {
    -speed(lo - pos)
  } else if pos > hi {
    speed(pos - hi)
  } else {
    0.0
  }
}
