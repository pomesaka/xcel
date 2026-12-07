///|
/// 範囲の移動（Excel の切り取りと貼り付け）。from_sheet の from の範囲のセルを、to_sheet の to を左上にした
/// 同じ大きさの範囲へ動かす。to_sheet は from_sheet と同じでもよく、元と先が重なってもよい。
/// 式の参照の決まりは src/formula が持つ（@formula.move_rewrite）。ここは、どのセルがどこへ動くかだけを決める。
#derive(Eq, Debug)
pub(all) struct RangeMove {
  from_sheet : String
  from : Range
  to_sheet : String
  /// 移した先の左上
  to : CellRef
}

///|
/// 移した先の範囲（from と同じ大きさ）。
pub fn RangeMove::dest(self : RangeMove) -> Range {
  let drow = self.to.row - self.from.start.row
  let dcol = self.to.col - self.from.start.col
  {
    start: self.to,
    end: { row: self.from.end.row + drow, col: self.from.end.col + dcol, },
  }
}

///|
/// 動かす向き（行の数, 列の数）。
pub fn RangeMove::delta(self : RangeMove) -> (Int32, Int32) {
  (self.to.row - self.from.start.row, self.to.col - self.from.start.col)
}

///|
/// 元と先が同じシートか（大文字と小文字は区別しない）。
pub fn RangeMove::same_sheet(self : RangeMove) -> Bool {
  same_name(self.from_sheet, self.to_sheet)
}

///|
/// シート名が同じか（大文字と小文字を区別しない）。多くは同じ綴りで来るので、小文字にする前に比べる。
fn same_name(a : String, b : String) -> Bool {
  a == b || a.to_lower() == b.to_lower()
}

///|
/// sheet の c のセルが動くなら、動いた先（to_sheet の上の番地）。動かないなら None。
pub fn RangeMove::moved(
  self : RangeMove,
  sheet : String,
  c : CellRef,
) -> CellRef? {
  // 範囲を先に見る。全部のセルについて呼ばれるので、シート名を小文字にするのは範囲に入るときだけ
  guard self.from.contains(c) && same_name(sheet, self.from_sheet) else {
    return None
  }
  let (dr, dc) = self.delta()
  Some({ row: c.row + dr, col: c.col + dc, })
}

///|
/// sheet の範囲 r が全部 from の中にあれば、動いた先の範囲。
pub fn RangeMove::moved_range(
  self : RangeMove,
  sheet : String,
  r : Range,
) -> Range? {
  guard self.from.contains(r.start) &&
    self.from.contains(r.end) &&
    same_name(sheet, self.from_sheet) else {
    return None
  }
  let (dr, dc) = self.delta()
  Some({
    start: { row: r.start.row + dr, col: r.start.col + dc, },
    end: { row: r.end.row + dr, col: r.end.col + dc, },
  })
}

///|
/// sheet の c のセルが、貼り付けで上書きされて無くなるか。先の範囲のうち、同じシートで元の範囲の中のセルは
/// 動くので上書きされない（動いた後のセルが置かれる）。
pub fn RangeMove::overwritten(
  self : RangeMove,
  sheet : String,
  c : CellRef,
) -> Bool {
  self.dest().contains(c) &&
  same_name(sheet, self.to_sheet) &&
  !(self.from.contains(c) && self.same_sheet())
}

///|
/// sheet の範囲 r の全部が、先の範囲で上書きされるか（同じシートで元の範囲と重なれば、その部分は動くので上書きでない）。
pub fn RangeMove::overwritten_range(
  self : RangeMove,
  sheet : String,
  r : Range,
) -> Bool {
  self.dest().contains(r.start) &&
  self.dest().contains(r.end) &&
  same_name(sheet, self.to_sheet) &&
  !(self.from.overlaps(r) && self.same_sheet())
}

///|
/// 元と先が範囲の中か。元の範囲は左上と右下の順に並んでいること。
pub fn RangeMove::check(self : RangeMove) -> Result[Unit, ModelError] {
  let d = self.dest()
  let inside = (r : Range) => {
    r.start.row >= 0 &&
    r.start.col >= 0 &&
    r.start.row <= r.end.row &&
    r.start.col <= r.end.col &&
    r.end.row < MAX_ROWS &&
    r.end.col < MAX_COLS
  }
  guard inside(self.from) && inside(d) else {
    return Err(
      OutOfBounds(
        "範囲の移動 \{self.from_sheet}!\{self.from.to_a1()} → \{self.to_sheet}!\{self.to.to_a1()}",
      ),
    )
  }
  Ok(())
}

///|
/// 範囲 r から cut を除いた残り。重ならなければ r だけ。残りは長方形の並び（上、下、左、右の順に最大 4 つ）。
pub fn Range::subtract(self : Range, cut : Range) -> Array[Range] {
  guard self.overlaps(cut) else { return [self] }
  let out : Array[Range] = []
  let top = cut.start.row
  let bottom = cut.end.row
  if self.start.row < top {
    out.push({ start: self.start, end: { row: top - 1, col: self.end.col, }, })
  }
  if self.end.row > bottom {
    out.push({
      start: { row: bottom + 1, col: self.start.col, },
      end: self.end,
    })
  }
  // 左右は cut と重なる行の帯だけ
  let r0 = @cmp.maximum(self.start.row, top)
  let r1 = @cmp.minimum(self.end.row, bottom)
  if self.start.col < cut.start.col {
    out.push({
      start: { row: r0, col: self.start.col, },
      end: { row: r1, col: cut.start.col - 1, },
    })
  }
  if self.end.col > cut.end.col {
    out.push({
      start: { row: r0, col: cut.end.col + 1, },
      end: { row: r1, col: self.end.col, },
    })
  }
  out
}

///|
/// 2 つの範囲の重なり。重ならなければ None。
pub fn Range::intersect(self : Range, other : Range) -> Range? {
  guard self.overlaps(other) else { return None }
  Some({
    start: {
      row: @cmp.maximum(self.start.row, other.start.row),
      col: @cmp.maximum(self.start.col, other.start.col),
    },
    end: {
      row: @cmp.minimum(self.end.row, other.end.row),
      col: @cmp.minimum(self.end.col, other.end.col),
    },
  })
}

///|
/// 範囲の移動の式の書き換え。動かない式と動く式で決まりが違うので、2 つを組で渡す。
/// どちらも (式, 式のあるシートの名前, 相対の参照を先に動かす行の数, 列の数) を受け取る（FormulaRewrite）。
pub(all) struct MoveRewrite {
  /// 動かない式（範囲の外のセル、定義された名前、動かない条件付き書式と入力規則）
  stay : FormulaRewrite
  /// 動く式（元の範囲の中のセルと、一緒に動く条件付き書式と入力規則）。home は動く前のシート。
  /// 返す式は、動いた先のシート（to_sheet）に置く綴り
  moving : FormulaRewrite
}

///|
/// 範囲の移動で綴りの変わった式。
#derive(Eq, Debug)
pub(all) struct MovedFormula {
  /// 動いた後のシートと番地
  sheet : String
  at : CellRef
  /// 動く前のシートと番地（動かない式なら sheet と at と同じ）
  before_sheet : String
  before_at : CellRef
  /// 書き換える前の式
  before : String
}

///|
/// 範囲の移動の結果。計算し直す式を決めるのと、元に戻す本文を作るのに使う。
#derive(Eq, Debug)
pub(all) struct MoveReport {
  /// 綴りが変わった式（参照が動いたか #REF! になった）
  rewritten : Array[MovedFormula]
  /// 中身が変わった範囲（元の範囲と先の範囲）。これを読む式は値が変わりうる
  changed : Array[(String, Range)]
}

///|
/// 範囲の移動で、元と先の範囲の外で見るセル。範囲の外のセルは、式の参照が元か先の範囲を指すときだけ綴りが変わり、
/// 配列数式とこぼれる式の持ち主は、範囲と重なれば断るのに使う。どちらでもないセルは見なくてよい。
pub(all) enum MoveReach {
  /// ブックの全部のセルを見る。依存の逆引きを持たない呼び手が使う
  Everywhere
  /// 元と先の範囲のほかに見るセル（シート名, 番地）。元か先の範囲を参照しうる式（名前を通した参照も含めてよい）、
  /// 読めないか読む先の分からない式、配列数式とこぼれる式の持ち主を、漏れなく入れる。余分なセルは入れてよい。
  /// 依存の逆引きを持つ呼び手（src/calc）が渡す
  Cells(Array[(String, CellRef)])
}

///|
/// apply_move が見るセル（シートの位置, 番地, セル）。シートの順、シートの中は行と列の順で、重ならない。
fn Workbook::move_cells(
  self : Workbook,
  fi : Int32,
  ti : Int32,
  from : Range,
  dest : Range,
  reach : MoveReach,
) -> Array[(Int32, CellRef, Cell)] {
  let out : Array[(Int32, CellRef, Cell)] = []
  match reach {
    Everywhere =>
      for k, s in self.sheets {
        for p in s.cells() {
          out.push((k, p.0, p.1))
        }
      }
    Cells(extra) => {
      for p in self.sheets[fi].cells_within(from) {
        out.push((fi, p.0, p.1))
      }
      for p in self.sheets[ti].cells_within(dest) {
        out.push((ti, p.0, p.1))
      }
      for e in extra {
        guard self.find_index(e.0) is Some(k) else { continue }
        if self.sheets[k].get(e.1) is Some(cell) {
          out.push((k, e.1, cell))
        }
      }
      out.sort_by((a, b) => {
        let c = a.0.compare(b.0)
        if c != 0 {
          return c
        }
        let c = a.1.row.compare(b.1.row)
        if c != 0 {
          c
        } else {
          a.1.col.compare(b.1.col)
        }
      })
      let mut n = 0
      for i, c in out {
        if i == 0 || c.0 != out[n - 1].0 || c.1 != out[n - 1].1 {
          out[n] = c
          n += 1
        }
      }
      out.truncate(n)
    }
  }
  out
}

///|
/// 1 枚のシートの、移動の後の結合、条件付き書式、入力規則。移動が変えるのはこの 3 つだけ。
/// apply_move が作り、SheetLayout に入れて当てる。
priv struct MovePlanSheet {
  merges : Array[Range]
  conditional_formats : Array[ConditionalFormat]
  validations : Array[DataValidation]
}

///|
/// ブックの範囲の移動。元の範囲のセル（値、式、書式）を先へ動かし、元を空にし、先にあったセルを消す。
/// ブック中の式（セル、条件付き書式、入力規則、定義された名前）の参照を rewrite で書き換える。
/// 結合、条件付き書式、入力規則も、元の範囲と重なる部分を先へ動かし、先の範囲と重なるほかの部分を消す。
/// 行の情報、列の情報、固定、オートフィルターは変えない。
/// 確かめてから一度に変えるので、断るときはブックを変えない。断るのは、シートが無い、範囲が上限の外、
/// 元か先の範囲が結合や配列数式の一部だけと重なる、元の範囲がこぼれた値の一部を含む、読めない式がある、のとき。
/// 移動は記録しない。保存は、開いたときの部品と今のモデルを比べて書く（行の編集と違い、動かないセルの位置は変わらない）。
/// reach は元と先の範囲の外で見るセル（MoveReach）。
pub fn Workbook::apply_move(
  self : Workbook,
  mv : RangeMove,
  rewrite : MoveRewrite,
  reach~ : MoveReach = Everywhere,
) -> Result[MoveReport, ModelError] {
  guard self.find_index(mv.from_sheet) is Some(fi) else {
    return Err(NoSheet(mv.from_sheet))
  }
  guard self.find_index(mv.to_sheet) is Some(ti) else {
    return Err(NoSheet(mv.to_sheet))
  }
  if mv.check() is Err(e) {
    return Err(e)
  }
  // シート名をブックの綴りにそろえる
  let src = self.sheets[fi]
  let dst = self.sheets[ti]
  let mv = { ..mv, from_sheet: src.name, to_sheet: dst.name, }
  let dest = mv.dest()
  let (dr, dc) = mv.delta()
  let shift = (c : CellRef) => { row: c.row + dr, col: c.col + dc, }
  let shift_range = (r : Range) => { start: shift(r.start), end: shift(r.end), }
  // 先の範囲で上書きされる所（同じシートなら、元の範囲は動くので除く）
  let overwritten : Array[Range] = if mv.same_sheet() {
    dest.subtract(mv.from)
  } else {
    [dest]
  }
  let in_block = (r : Range) => mv.moved_range(src.name, r) is Some(_)
  let in_dest = (r : Range) => dest.contains(r.start) && dest.contains(r.end)
  // 結合と配列数式は、一部だけを動かすか上書きできない
  for m in src.merges {
    if m.overlaps(mv.from) && !in_block(m) {
      return Err(SplitsMerge(src.name, m))
    }
  }
  for m in dst.merges {
    let moving = mv.same_sheet() && in_block(m)
    if m.overlaps(dest) && !in_dest(m) && !moving {
      return Err(SplitsMerge(dst.name, m))
    }
  }
  let cells = self.move_cells(fi, ti, mv.from, dest, reach)
  for c in cells {
    let (k, at, cell) = c
    if k != fi {
      continue
    }
    match cell.formula {
      Some({ kind: Array(r), .. }) if r.overlaps(mv.from) && !in_block(r) =>
        return Err(SplitsArray("\{src.name}!\{at.to_a1()}", r))
      // こぼれた値のセルだけを動かすと、持ち主の結果の一部が値として残る
      Some({ kind: Spill(r), .. }) if r.overlaps(mv.from) &&
        !mv.from.contains(at) =>
        return Err(SplitsArray("\{src.name}!\{at.to_a1()}", r))
      _ => ()
    }
  }
  for c in cells {
    let (k, at, cell) = c
    if k != ti {
      continue
    }
    let moving = mv.same_sheet() && mv.from.contains(at)
    match cell.formula {
      Some({ kind: Array(r), .. }) if r.overlaps(dest) && !in_dest(r) && !moving =>
        return Err(SplitsArray("\{dst.name}!\{at.to_a1()}", r))
      _ => ()
    }
  }
  // 動くセル（先の番地と、式を書き換えたセル）
  let placed : Array[(CellRef, Cell)] = []
  let rewritten : Array[MovedFormula] = []
  // 動かないセルの式の書き換え（シートの位置, 番地, 新しい式）
  let stays : Array[(Int32, CellRef, Formula)] = []
  for c in cells {
    let (k, at, cell) = c
    let s = self.sheets[k]
    let moving = k == fi && mv.from.contains(at)
    // 断るときだけ使う。セルの数だけ文字を作らない
    let place = () => "\{s.name}!\{at.to_a1()}"
    if moving {
      let to = shift(at)
      let cell = match cell.formula {
        None => cell
        Some(f) => {
          let text = match (rewrite.moving)(f.text, s.name, 0, 0) {
            Some(t) => t
            None => return Err(UnreadableFormula(place(), f.text))
          }
          let kind = match f.kind {
            Normal => Normal
            Array(r) => Array(shift_range(r))
            // こぼした範囲は計算が決め直す
            Spill(_) => Spill({ start: to, end: to, })
          }
          if text != f.text {
            rewritten.push({
              sheet: dst.name,
              at: to,
              before_sheet: s.name,
              before_at: at,
              before: f.text,
            })
          }
          cell.with_formula(Some({ text, kind, }))
        }
      }
      placed.push((to, cell))
      continue
    }
    // 上書きされるセルの式は消えるので書き換えない
    if k == ti && overwritten.iter().any(r => r.contains(at)) {
      continue
    }
    guard cell.formula is Some(f) else { continue }
    let text = match (rewrite.stay)(f.text, s.name, 0, 0) {
      Some(t) => t
      None => return Err(UnreadableFormula(place(), f.text))
    }
    if text != f.text {
      stays.push((k, at, { ..f, text, }))
      rewritten.push({
        sheet: s.name,
        at,
        before_sheet: s.name,
        before_at: at,
        before: f.text,
      })
    }
  }
  // 結合、条件付き書式、入力規則
  let plans : Array[MovePlanSheet?] = self.sheets.map(_ => None)
  let plan = (k : Int32) => {
    match plans[k] {
      Some(p) => p
      None => {
        let p = {
          merges: self.sheets[k].merges.copy(),
          conditional_formats: [],
          validations: [],
        }
        plans[k] = Some(p)
        p
      }
    }
  }
  // 範囲の並びから、sheet の位置 k で残る部分を除く
  let cut_ranges = (k : Int32, ranges : Array[Range]) => {
    let cuts : Array[Range] = []
    if k == fi {
      cuts.push(mv.from)
    }
    if k == ti {
      cuts.append(overwritten)
    }
    let mut out = ranges
    for c in cuts {
      out = out.iter().flat_map(r => r.subtract(c).iter()).collect()
    }
    out
  }
  let moved_ranges = (ranges : Array[Range]) => {
    ranges.filter_map(r => r.intersect(mv.from).map(shift_range))
  }
  // 式は origin（範囲の並びの左上）に書いたものとして読む。新しい左上（動く前の番地）から見た式に直してから書き換える
  let rebase = (
    f : FormulaRewrite,
    text : String,
    home : String,
    origin : CellRef,
    start_before : CellRef,
    what : String,
  ) => {
    rewrite_with(
      f,
      text,
      home,
      start_before.row - origin.row,
      start_before.col - origin.col,
      "\{home} の\{what}",
    )
  }
  let unshift = (c : CellRef) => { row: c.row - dr, col: c.col - dc, }
  // 先のシートに足す、動いた規則
  let moved_cfs : Array[ConditionalFormat] = []
  let moved_dvs : Array[DataValidation] = []
  for k, s in self.sheets {
    let touched = k == fi || k == ti
    let p = plan(k)
    for cf in s.conditional_formats {
      let kept = if touched { cut_ranges(k, cf.ranges) } else { cf.ranges }
      if !kept.is_empty() {
        let start = top_left(kept)
        let rules = []
        for r in cf.rules {
          let kind = r.kind.map_formulas(t => {
            rebase(
              rewrite.stay,
              t,
              s.name,
              cf.origin(),
              start,
              "条件付き書式",
            )
          }) catch {
            EditRefused(e) => return Err(e)
          }
          rules.push({ ..r, kind, })
        }
        p.conditional_formats.push({ ranges: kept, rules, })
      }
      if k == fi {
        let moved = moved_ranges(cf.ranges)
        if !moved.is_empty() {
          let start = unshift(top_left(moved))
          let rules = []
          for r in cf.rules {
            let kind = r.kind.map_formulas(t => {
              rebase(
                rewrite.moving,
                t,
                s.name,
                cf.origin(),
                start,
                "条件付き書式",
              )
            }) catch {
              EditRefused(e) => return Err(e)
            }
            // priority は下で付け直す。ここでは元の priority を持たせ、並べるのに使う
            rules.push({ ..r, kind, })
          }
          moved_cfs.push({ ranges: moved, rules, })
        }
      }
    }
    for dv in s.validations {
      let kept = if touched { cut_ranges(k, dv.ranges) } else { dv.ranges }
      if !kept.is_empty() {
        let start = top_left(kept)
        let kind = dv.kind.map_formulas(t => {
          rebase(rewrite.stay, t, s.name, dv.origin(), start, "入力規則")
        }) catch {
          EditRefused(e) => return Err(e)
        }
        p.validations.push({ ..dv, ranges: kept, kind, })
      }
      if k == fi {
        let moved = moved_ranges(dv.ranges)
        if !moved.is_empty() {
          let start = unshift(top_left(moved))
          let kind = dv.kind.map_formulas(t => {
            rebase(
              rewrite.moving,
              t,
              s.name,
              dv.origin(),
              start,
              "入力規則",
            )
          }) catch {
            EditRefused(e) => return Err(e)
          }
          moved_dvs.push({ ..dv, ranges: moved, kind, })
        }
      }
    }
  }
  // 動いた規則は残った規則と別の規則にするので、先のシートで使っていない priority を、元の priority の順に付ける
  // （シートの組の並びは priority の順と限らない）
  let order : Array[(Int32, Int32)] = []
  for i, cf in moved_cfs {
    for j, _ in cf.rules {
      order.push((i, j))
    }
  }
  order.sort_by((a, b) => {
    moved_cfs[a.0].rules[a.1].priority.compare(
      moved_cfs[b.0].rules[b.1].priority,
    )
  })
  let first = dst.next_cf_priority()
  for n, o in order {
    let rules = moved_cfs[o.0].rules
    rules[o.1] = { ..rules[o.1], priority: first + n, }
  }
  let names = match
    rewrite_defined_names(
      self.defined_names,
      self.sheets.map(s => s.name),
      rewrite.stay,
    ) {
    Ok(n) => n
    Err(e) => return Err(e)
  }
  // ここから変える
  let moved_merges = src.merges.filter(in_block).map(shift_range)
  for k, s in self.sheets {
    let p = plan(k)
    let merges = p.merges.filter(m => {
      !((k == fi && in_block(m)) ||
      (k == ti && overwritten.iter().any(o => o.overlaps(m))))
    })
    if k == ti {
      merges.append(moved_merges)
      p.conditional_formats.append(moved_cfs)
      p.validations.append(moved_dvs)
    }
    // 移動が変えない欄（固定、オートフィルター、表、列の情報）は、当てる時点のものを残す
    s.set_layout({
      ..s.layout(),
      merges,
      conditional_formats: p.conditional_formats,
      validations: p.validations,
    })
  }
  for st in stays {
    let (k, at, f) = st
    let s = self.sheets[k]
    if s.get(at) is Some(c) {
      s.set(at, c.with_formula(Some(f))).unwrap()
    }
  }
  let block_cells = src.cells_in(mv.from)
  for at in block_cells {
    src.remove(at)
  }
  let dest_cells = dst.cells_in(dest)
  for at in dest_cells {
    dst.remove(at)
  }
  for p in placed {
    dst.set(p.0, p.1).unwrap()
  }
  self.defined_names.clear()
  self.defined_names.append(names)
  self.range_moves += 1
  Ok({ rewritten, changed: [(src.name, mv.from), (dst.name, dest)], })
}

///|
/// これまでに apply_move で当てた範囲の移動と、apply_row_order で当てた行の並べ替えの数。
/// どちらも保存で当て直さず、開いたときの部品と比べて書く。
pub fn Workbook::range_moves(self : Workbook) -> Int32 {
  self.range_moves
}
