///|
/// データの並べ替えの鍵。col はシートの列（0 から）で、並べる範囲の中の列であること。
#derive(Eq, Debug)
pub(all) struct SortKey {
  col : Int32
  descending : Bool
}

///|
/// 並べ替えの指定。range は並べる行だけ（見出しの行は、受ける口が range から除いて渡す）。
/// keys は 1 から MAX_SORT_KEYS 個で、列は重ならない。行を並べる向きだけを持つ（左から右の並べ替えは作らない）。
#derive(Eq, Debug)
pub(all) struct SortSpec {
  sheet : String
  range : Range
  keys : Array[SortKey]
  case_sensitive : Bool
}

///|
/// 並べ替えの鍵の数の上限。Excel の並べ替えの画面と、ECMA-376 の sortCondition の maxOccurs が 64。
pub const MAX_SORT_KEYS : Int32 = 64

///|
/// 鍵が 1 から MAX_SORT_KEYS 個で、列が範囲の中で重ならず、範囲が上限の中か。
pub fn SortSpec::check(self : SortSpec) -> Result[Unit, String] {
  if check_range(self.range) is Err(_) {
    return Err("範囲が上限の外: \{self.range.to_a1()}")
  }
  if self.keys.is_empty() {
    return Err("鍵が無い")
  }
  if self.keys.length() > MAX_SORT_KEYS {
    return Err(
      "鍵は \{MAX_SORT_KEYS} 個まで（\{self.keys.length()} 個）",
    )
  }
  let seen : Array[Int32] = []
  for k in self.keys {
    if k.col < self.range.start.col || k.col > self.range.end.col {
      return Err(
        "鍵の列 \{col_to_letters(k.col)} が範囲 \{self.range.to_a1()} の外",
      )
    }
    if seen.contains(k.col) {
      return Err("鍵の列 \{col_to_letters(k.col)} が重なる")
    }
    seen.push(k.col)
  }
  Ok(())
}

///|
/// 行の並べ替え（範囲の中の行の置換）。rows[i] は、range の i 番目の行に来る、並べ替えの前の行（0 から数えたシートの行）。
/// 範囲の中のセルを行ごと入れ替えるだけで、範囲の外のセル、行の情報（高さ、隠れ、行の書式）、列、結合、
/// 条件付き書式と入力規則の範囲、定義された名前は変えない。
/// 鍵で並べた置換は src/formula の sort_order が作る（隠れた行は動かさない）。
#derive(Eq, Debug)
pub(all) struct RowOrder {
  sheet : String
  range : Range
  rows : Array[Int32]
}

///|
/// rows が range の行の置換（重なりも抜けも無い）で、range が上限の中か。
pub fn RowOrder::check(self : RowOrder) -> Result[Unit, ModelError] {
  let r = self.range
  let fail = () => Err(OutOfBounds("並べ替え \{self.sheet}!\{r.to_a1()}"))
  if check_range(r) is Err(_) {
    return fail()
  }
  let height = r.end.row - r.start.row + 1
  if self.rows.length() != height {
    return fail()
  }
  let seen = FixedArray::make(height, false)
  for row in self.rows {
    if row < r.start.row || row > r.end.row || seen[row - r.start.row] {
      return fail()
    }
    seen[row - r.start.row] = true
  }
  Ok(())
}

///|
/// 逆の置換。当てると、並べ替えの前の並びに戻る。
pub fn RowOrder::inverse(self : RowOrder) -> RowOrder {
  let start = self.range.start.row
  let rows = Array::make(self.rows.length(), 0)
  for i, row in self.rows {
    rows[row - start] = start + i
  }
  { ..self, rows, }
}

///|
/// どの行も動かないか。
pub fn RowOrder::is_identity(self : RowOrder) -> Bool {
  let start = self.range.start.row
  for i, row in self.rows {
    if row != start + i {
      return false
    }
  }
  true
}

///|
/// 位置の変わる行の数。
pub fn RowOrder::moved_rows(self : RowOrder) -> Int32 {
  let start = self.range.start.row
  let mut n = 0
  for i, row in self.rows {
    if row != start + i {
      n += 1
    }
  }
  n
}

///|
/// sheet の c のセルが動くなら、動いた先。動かない（範囲の外か、行が変わらない）なら None。
pub fn RowOrder::moved(
  self : RowOrder,
  sheet : String,
  c : CellRef,
) -> CellRef? {
  guard self.range.contains(c) && same_name(sheet, self.sheet) else {
    return None
  }
  let start = self.range.start.row
  // rows の逆を引く。全部のセルについて呼ぶ所では、inverse を先に作って rows を引く
  for i, row in self.rows {
    if row == c.row {
      return if start + i == c.row {
        None
      } else {
        Some({ ..c, row: start + i, })
      }
    }
  }
  None
}

///|
/// 行の並べ替えの結果。計算し直す式を決めるのと、元に戻す本文を作るのに使う。
#derive(Eq, Debug)
pub(all) struct RowOrderReport {
  /// 綴りが変わった式（動いたセルの式だけ。範囲の外の式は書き換えない）
  rewritten : Array[MovedFormula]
  /// 中身が入れ替わった範囲
  changed : Range
}

///|
/// 行の並べ替えを当てる。動いたセルの式は rewrite に (式, シートの名前, 行の差, 0) で渡し、相対の参照を行の差だけずらす
/// （src/formula の sort_rewrite）。範囲の外の式は、範囲を指していても書き換えない（Excel の並べ替えと同じ）。
/// 確かめてから一度に変えるので、断るときはブックを変えない。断るのは、シートが無い、置換でないか範囲が上限の外、
/// 結合が範囲に掛かる、2 つ以上のセルの配列数式かこぼれた範囲が範囲に掛かる、読めない式がある、のとき。
/// FIXME: Excel は同じ大きさの結合だけの範囲なら並べ替えを受ける。今は結合が掛かれば断る
/// 保存は並べ替えを当て直さず、範囲の移動と同じく、開いたときの部品と今のモデルを比べて書く（history には数として残る）。
pub fn CellWriter::apply_row_order(
  self : CellWriter,
  order : RowOrder,
  rewrite : FormulaRewrite,
) -> Result[RowOrderReport, ModelError] {
  self
  .apply(Sort(order), { stay: rewrite, moving: rewrite, shift: None, })
  .map(r => {
    rewritten: r.formulas.map(f => f.moved_formula()),
    changed: order.range,
  })
}

///|
/// 行の並べ替えの計画（apply_row_order の決まり）。行が動かなければ何もしない（記録もしない）。
fn Workbook::plan_sort(
  self : Workbook,
  order : RowOrder,
  rw : Rewrites,
) -> Result[Planned, ModelError] {
  guard self.find_index(order.sheet) is Some(k) else {
    return Err(NoSheet(order.sheet))
  }
  if order.check() is Err(e) {
    return Err(e)
  }
  let s = self.sheets[k]
  let order = { ..order, sheet: s.name, }
  let range = order.range
  for m in s.merges {
    if m.overlaps(range) {
      return Err(SplitsMerge(s.name, m))
    }
  }
  let single = (r : Range) => r.start == r.end
  for p in s.content_cells() {
    let (at, cell) = p
    match cell.formula {
      Some({ kind: Array(r) | Spill(r), .. }) if !single(r) && r.overlaps(range) =>
        return Err(SplitsArray("\{s.name}!\{at.to_a1()}", r))
      _ => ()
    }
  }
  if order.is_identity() {
    return Ok(Noop)
  }
  let start = range.start.row
  let placed : Array[(CellRef, Cell)] = []
  let rewritten : Array[FormulaChange] = []
  let moved : Array[(String, CellRef)] = []
  let changed_rows : Array[Int32] = []
  for i, from in order.rows {
    let to = start + i
    if from == to {
      continue
    }
    changed_rows.push(to)
    let drow = to - from
    for cc in s.row_cells(from) {
      let (col, cell) = cc
      if col < range.start.col || col > range.end.col {
        continue
      }
      let at : CellRef = { row: from, col, }
      let dest : CellRef = { row: to, col, }
      let cell = match cell.formula {
        None => cell
        Some(f) => {
          // 1 つのセルの配列数式とこぼれる式だけが来る（上で断った）
          let nf = rewrite_formula(rw.moving, f, At(to=dest), s.name, drow, 0, () => {
            "\{s.name}!\{at.to_a1()}"
          }) catch {
            EditRefused(e) => return Err(e)
          }
          if nf.text != f.text {
            rewritten.push({
              sheet: s.name,
              at: dest,
              before_sheet: s.name,
              before_at: at,
              before: f.text,
              after: nf.text,
            })
          }
          moved.push((s.name, dest))
          cell.with_formula(Some(nf))
        }
      }
      placed.push((dest, cell))
    }
  }
  let removed = changed_rows.map(row => {
    start: { row, col: range.start.col, },
    end: { row, col: range.end.col, },
  })
  let sheets = self.sheets.mapi((i, sh) => {
    if i == k {
      CellsMoved(
        cells=Patch(removed~, placed~),
        layout=sh.layout(),
        formulas=[],
        moved=[],
      )
    } else {
      Untouched
    }
  })
  Ok(
    Apply({
      edit: Sort(order),
      sheets,
      names: None,
      list: Keep,
      formulas: rewritten,
      moved,
      changed: [(s.name, range)],
    }),
  )
}
