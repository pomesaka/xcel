///|
/// セルの場所。sheet はブックに登録されたとおりのシート名。
#derive(Eq, Hash, Compare, Debug)
pub(all) struct CellKey {
  sheet : String
  at : @core.CellRef
}

///|
/// 評価しなかった理由。どちらの場合もセルは保存された値のまま残す。
#derive(Eq, Debug)
pub(all) enum Skip {
  /// 実装していない関数を使っている（関数の名前）
  Unimplemented(Array[String])
  /// 式を読めない（読めなかった理由）
  Unparsable(String)
}

///|
/// 計算の結果の知らせ。
#derive(Eq, Debug)
pub(all) struct Report {
  /// 計算で値の変わったセル。シートの順、行、列の順
  changed : Array[CellKey]
  /// 循環参照に関わるセル。値は変えずに残す。シートの順、行、列の順
  circular : Array[CellKey]
  /// 評価しなかったセル
  skipped : Array[(CellKey, Skip)]
}

///|
#derive(Eq, Debug)
pub(all) enum CalcError {
  NoSheet(String)
  /// 配列数式の範囲の、持ち主でないセルを書こうとした。中身は持ち主のセル
  PartOfArray(CellKey)
  Model(@core.ModelError)
}

///|
/// 評価する式のセル。
priv struct FormulaCell {
  expr : @formula.Expr
  /// 配列数式なら、値を配る範囲（左上がこの式のセル）。普通の式なら None
  array : @core.Range?
  is_volatile : Bool
  /// 値を読む範囲（定義された名前の中の参照も含む）。シート名はブックの綴りに直してある
  precedents : Array[(String, @core.Range)]
}

///|
/// 依存の逆引きの 1 件。range のセルが変わると target の式を計算し直す。
priv struct Dependent {
  range : @core.Range
  target : CellKey
}

///|
/// 範囲の列が多いもの（行全体の参照など）は、列ごとの索引に入れずに、まとめて持つ。
const WIDE_COLS : Int32 = 1024

///|
/// シートごとの依存の逆引き。列の番号から、その列を読む式を引く。
priv struct SheetIndex {
  by_col : Map[Int32, Array[Dependent]]
  wide : Array[Dependent]
}

///|
/// ブックの再計算。式を読み、依存の逆引きを持ち、変えたセルから下流だけを計算し直す。
/// 計算した値は、ブックのセルの value に書く。
///
/// 依存は式に書かれた参照から読む。OFFSET のように参照の先を計算で決める関数は揮発性として
/// 毎回計算するので、式に書かれていない参照の先が変わっても計算し直される。
pub struct Calc {
  priv book : @core.Workbook
  priv today : Int32
  priv formulas : Map[CellKey, FormulaCell]
  priv skipped : Map[CellKey, Skip]
  priv index : Map[String, SheetIndex]
  /// 小文字にしたシート名から、ブックの綴りへ
  priv sheet_names : Map[String, String]
  priv extents : Map[String, @formula.Extent?]
  /// 配列数式が値を配る範囲。範囲のセルを読むときに、先に持ち主の式を計算するのに使う
  priv arrays : Array[ArraySpan]
  /// 条件付き書式と入力規則の式を、綴りから読んだ結果。同じ式を範囲のセルの数だけ読まないため
  priv parsed : Map[String, Result[@formula.Expr, String]]
}

///|
priv struct ArraySpan {
  sheet : String
  range : @core.Range
  owner : CellKey
}

///|
/// 式を読み、依存の逆引きを作る。まだ計算しない。today は TODAY() が返すシリアル値。
pub fn Calc::new(book : @core.Workbook, today~ : Int32) -> Calc {
  let calc = {
    book,
    today,
    formulas: Map([]),
    skipped: Map([]),
    index: Map([]),
    sheet_names: Map([]),
    extents: Map([]),
    arrays: [],
    parsed: Map([]),
  }
  for sheet in book.sheets() {
    calc.sheet_names[sheet.name().to_lower()] = sheet.name()
    calc.index[sheet.name()] = { by_col: Map([]), wide: [], }
  }
  for sheet in book.sheets() {
    for entry in sheet.cells() {
      let (at, cell) = entry
      if cell.formula is Some(f) {
        calc.register({ sheet: sheet.name(), at, }, f)
      }
    }
  }
  calc
}

///|
fn Calc::canonical(self : Calc, sheet : String) -> String? {
  // 多くはブックの綴りのまま来るので、小文字にする前に引く
  if self.index.contains(sheet) {
    return Some(sheet)
  }
  self.sheet_names.get(sheet.to_lower())
}

///|
/// 式のセルを登録する。読めない式と、実装していない関数を使う式は、評価しない一覧に入れる。
fn Calc::register(self : Calc, key : CellKey, formula : @core.Formula) -> Unit {
  let expr = @formula.parse(formula.text) catch {
    @formula.ParseError(pos~, message~) => {
      self.skipped[key] = Unparsable("\{pos}: \{message}")
      return
    }
  }
  let missing = expr.unimplemented_functions()
  if missing.length() > 0 {
    self.skipped[key] = Unimplemented(missing)
    return
  }
  let precedents = []
  let mut is_volatile = expr.is_volatile()
  self.collect_precedents(key.sheet, expr, precedents, [], v => {
    is_volatile = is_volatile || v
  })
  let array = match formula.kind {
    Normal => None
    Array(r) => Some(r)
  }
  let fc = { expr, array, is_volatile, precedents, }
  if array is Some(r) {
    self.arrays.push({ sheet: key.sheet, range: r, owner: key, })
  }
  self.formulas[key] = fc
  for p in precedents {
    self.index_add(p.0, { range: p.1, target: key, })
  }
}

///|
/// 式の参照と、使う定義された名前の中の参照を集める。名前の中に揮発性の関数があれば on_volatile に知らせる。
fn Calc::collect_precedents(
  self : Calc,
  sheet : String,
  expr : @formula.Expr,
  out : Array[(String, @core.Range)],
  seen : Array[String],
  on_volatile : (Bool) -> Unit,
) -> Unit {
  for r in expr.references() {
    let s = match r.sheet {
      None => Some(sheet)
      Some(name) => self.canonical(name)
    }
    if s is Some(s) {
      out.push((s, r.range))
    }
  }
  for name in expr.defined_names() {
    let lower = name.to_lower()
    if seen.contains(lower) {
      continue
    }
    seen.push(lower)
    if self.defined_name(sheet, name) is Some(e) {
      on_volatile(e.is_volatile())
      self.collect_precedents(sheet, e, out, seen, on_volatile)
    }
  }
}

///|
/// 定義された名前を、大文字小文字を区別せずに引く。シートに限った名前を、ブック全体の名前より先に使う。
/// 読めない名前の式は無いものとして扱い、#NAME? になる。
fn Calc::defined_name(
  self : Calc,
  sheet : String,
  name : String,
) -> @formula.Expr? {
  let lower = name.to_lower()
  let here = self.book.sheet_index(sheet)
  let mut global : String? = None
  for d in self.book.defined_names() {
    if d.name.to_lower() != lower {
      continue
    }
    match d.local_sheet {
      Some(i) if Some(i) == here =>
        return Some(@formula.parse(d.formula)) catch { _ => None }
      Some(_) => ()
      None => global = Some(d.formula)
    }
  }
  match global {
    Some(f) => Some(@formula.parse(f)) catch { _ => None }
    None => None
  }
}

///|
fn Calc::index_add(self : Calc, sheet : String, d : Dependent) -> Unit {
  guard self.index.get(sheet) is Some(ix) else { return }
  let r = d.range
  if r.end.col - r.start.col + 1 > WIDE_COLS {
    ix.wide.push(d)
    return
  }
  for c = r.start.col; c <= r.end.col; c = c + 1 {
    match ix.by_col.get(c) {
      Some(list) => list.push(d)
      None => ix.by_col[c] = [d]
    }
  }
}

///|
fn Calc::index_remove(self : Calc, key : CellKey) -> Unit {
  guard self.formulas.get(key) is Some(fc) else { return }
  for p in fc.precedents {
    guard self.index.get(p.0) is Some(ix) else { continue }
    let r = p.1
    if r.end.col - r.start.col + 1 > WIDE_COLS {
      ix.wide.retain(d => d.target != key)
    } else {
      for c = r.start.col; c <= r.end.col; c = c + 1 {
        if ix.by_col.get(c) is Some(list) {
          list.retain(d => d.target != key)
        }
      }
    }
  }
}

///|
/// key のセルを読む式。
fn Calc::dependents_of(
  self : Calc,
  key : CellKey,
  f : (CellKey) -> Unit,
) -> Unit {
  guard self.index.get(key.sheet) is Some(ix) else { return }
  if ix.by_col.get(key.at.col) is Some(list) {
    for d in list {
      if d.range.contains(key.at) {
        f(d.target)
      }
    }
  }
  for d in ix.wide {
    if d.range.contains(key.at) {
      f(d.target)
    }
  }
}

///|
/// 式のセル key の値を読む式。配列数式は範囲の全部のセルに値を配るので、範囲のセルを読む式も入れる。
fn Calc::each_dependent(
  self : Calc,
  key : CellKey,
  f : (CellKey) -> Unit,
) -> Unit {
  match self.formulas.get(key) {
    Some({ array: Some(r), .. }) =>
      for i = r.start.row; i <= r.end.row; i = i + 1 {
        for j = r.start.col; j <= r.end.col; j = j + 1 {
          self.dependents_of({ sheet: key.sheet, at: { row: i, col: j, }, }, f)
        }
      }
    _ => self.dependents_of(key, f)
  }
}

///|
/// ブックの全部の式を計算し直す。
pub fn Calc::recalc_all(self : Calc) -> Report {
  let dirty : @hashset.HashSet[CellKey] = @hashset.HashSet([])
  for entry in self.formulas {
    dirty.insert(entry.0)
  }
  self.run(dirty)
}

///|
/// セルを書き、そのセルから下流の式と、揮発性の式とその下流を計算し直す。
pub fn Calc::set_cell(
  self : Calc,
  sheet : String,
  at : @core.CellRef,
  cell : @core.Cell,
) -> Result[Report, CalcError] {
  guard self.canonical(sheet) is Some(name) && self.book.sheet(name) is Some(s) else {
    return Err(NoSheet(sheet))
  }
  let key = { sheet: name, at, }
  // Excel と同じく、配列数式の範囲の一部だけは書き換えさせない。持ち主（左上）のセルを書くと、配列数式ごと置き換える
  if self.arrays.search_by(a => {
      a.sheet == name && a.range.contains(at) && a.owner != key
    })
    is Some(i) {
    return Err(PartOfArray(self.arrays[i].owner))
  }
  if s.set(at, cell) is Err(e) {
    return Err(Model(e))
  }
  // 置き換えた配列数式が値を配っていた、持ち主の外のセルを空にする
  let cleared : Array[CellKey] = []
  if self.formulas.get(key) is Some({ array: Some(r), .. }) {
    for i = r.start.row; i <= r.end.row; i = i + 1 {
      for j = r.start.col; j <= r.end.col; j = j + 1 {
        let k = { sheet: name, at: { row: i, col: j, }, }
        if k != key && s.get(k.at) is Some(c) && c.value != Empty {
          s.set(k.at, { ..c, value: Empty, }) |> ignore
          cleared.push(k)
        }
      }
    }
  }
  self.index_remove(key)
  self.arrays.retain(a => a.owner != key)
  self.formulas.remove(key)
  self.skipped.remove(key)
  self.extents.clear()
  if cell.formula is Some(f) {
    self.register(key, f)
  }
  let dirty : @hashset.HashSet[CellKey] = @hashset.HashSet([])
  let queue : Array[CellKey] = []
  fn mark(k : CellKey) {
    if self.formulas.contains(k) && !dirty.contains(k) {
      dirty.insert(k)
      queue.push(k)
    }
  }
  mark(key)
  for entry in self.formulas {
    if entry.1.is_volatile {
      mark(entry.0)
    }
  }
  // 値を読む式は、書いたセルが式でなくても下流になる
  self.dependents_of(key, mark)
  for k in cleared {
    self.dependents_of(k, mark)
  }
  while queue.pop() is Some(k) {
    self.each_dependent(k, mark)
  }
  Ok(self.run(dirty))
}

///|
priv enum Mark {
  Visiting
  Done
}

///|
/// 1 回の計算の状態。
priv struct Pass {
  calc : Calc
  dirty : @hashset.HashSet[CellKey]
  marks : Map[CellKey, Mark]
  stack : Array[CellKey]
  circular : @hashset.HashSet[CellKey]
  changed : Array[CellKey]
}

///|
/// dirty の式を、シートの順と行の順に計算する。前のセルを読む式が多いので、この順にすると
/// 読む先がたいてい計算済みで、たどる深さが浅くなる。
fn Calc::run(self : Calc, dirty : @hashset.HashSet[CellKey]) -> Report {
  let pass = {
    calc: self,
    dirty,
    marks: Map([]),
    stack: [],
    circular: @hashset.HashSet([]),
    changed: [],
  }
  let sheet_order = self.book.sheets().map(s => s.name())
  let rank = (k : CellKey) => {
    (sheet_order.search(k.sheet).unwrap_or(0), k.at.row, k.at.col)
  }
  let start = dirty.iter().collect()
  start.sort_by_key(rank)
  for k in self.topo_order(start, dirty) {
    pass.compute(k) |> ignore
  }
  pass.changed.sort_by_key(rank)
  let circular = pass.circular.iter().collect()
  circular.sort_by_key(rank)
  let skipped = self.skipped.iter().collect()
  skipped.sort_by_key(e => rank(e.0))
  { changed: pass.changed, circular, skipped, }
}

///|
/// dirty の式を、静的な参照で読む先が先に来る順に並べる。compute は読む先を再帰で計算するので、
/// この順で呼ぶと再帰が浅くなる（ブラウザの js はスタックが浅く、上向きの数千段の鎖で溢れたため）。
/// 循環があっても止まり、循環の検出は compute に任せる。たどるのは明示のスタックで、再帰しない。
fn Calc::topo_order(
  self : Calc,
  start : Array[CellKey],
  dirty : @hashset.HashSet[CellKey],
) -> Array[CellKey] {
  // 下流へたどった帰りがけの順。逆にすると、読む先が先に来る
  let post : Array[CellKey] = []
  let seen : @hashset.HashSet[CellKey] = @hashset.HashSet([])
  for root in start {
    if seen.contains(root) {
      continue
    }
    seen.insert(root)
    let stack : Array[(CellKey, Array[CellKey], Int32)] = [
      (root, self.dirty_dependents(root, dirty), 0),
    ]
    while stack.last() is Some((k, next, i)) {
      if i < next.length() {
        stack[stack.length() - 1] = (k, next, i + 1)
        let d = next[i]
        if !seen.contains(d) {
          seen.insert(d)
          stack.push((d, self.dirty_dependents(d, dirty), 0))
        }
      } else {
        post.push(k)
        stack.pop() |> ignore
      }
    }
  }
  post.rev_in_place()
  post
}

///|
fn Calc::dirty_dependents(
  self : Calc,
  key : CellKey,
  dirty : @hashset.HashSet[CellKey],
) -> Array[CellKey] {
  let out = []
  self.each_dependent(key, d => if dirty.contains(d) { out.push(d) })
  out
}

///|
fn Calc::stored(self : Calc, key : CellKey) -> @core.Value {
  match self.book.sheet(key.sheet) {
    Some(s) =>
      match s.get(key.at) {
        Some(c) => c.value
        None => Empty
      }
    None => Empty
  }
}

///|
/// セルの値。計算し直す式なら、まだなら計算する。
fn Pass::value_of(self : Pass, key : CellKey) -> @core.Value {
  if self.dirty.contains(key) {
    return self.compute(key)
  }
  for a in self.calc.arrays {
    if a.sheet == key.sheet &&
      a.range.contains(key.at) &&
      a.owner != key &&
      self.dirty.contains(a.owner) {
      self.compute(a.owner) |> ignore
      break
    }
  }
  self.calc.stored(key)
}

///|
fn Pass::compute(self : Pass, key : CellKey) -> @core.Value {
  match self.marks.get(key) {
    Some(Done) => return self.calc.stored(key)
    Some(Visiting) => {
      // 計算中のセルにもう一度来た。スタックの、そのセルから上が循環になっている
      match self.stack.search(key) {
        Some(i) =>
          for j = i; j < self.stack.length(); j = j + 1 {
            self.circular.insert(self.stack[j])
          }
        None => ()
      }
      return self.calc.stored(key)
    }
    None => ()
  }
  guard self.calc.formulas.get(key) is Some(fc) else {
    return self.calc.stored(key)
  }
  self.marks[key] = Visiting
  self.stack.push(key)
  let env = self.env(key)
  let results : Array[(CellKey, @core.Value)] = match fc.array {
    None => [(key, @formula.eval_value(fc.expr, env))]
    Some(r) =>
      spread(key.sheet, r, @formula.evaluate(fc.expr, env, array=true), env)
  }
  self.stack.pop() |> ignore
  self.marks[key] = Done
  if self.circular.contains(key) {
    return self.calc.stored(key)
  }
  for e in results {
    self.write(e.0, e.1)
  }
  results[0].1
}

///|
/// 値を書き、変わっていれば changed に載せる。配列数式の範囲のように、まだセルが無ければ作る。
fn Pass::write(self : Pass, key : CellKey, v : @core.Value) -> Unit {
  if self.calc.stored(key) == v {
    return
  }
  guard self.calc.book.sheet(key.sheet) is Some(s) else { return }
  let cell = match s.get(key.at) {
    Some(c) => { ..c, value: v, }
    None => {
      // 使っている範囲が広がるかもしれないので、控えた大きさを捨てる
      self.calc.extents.remove(key.sheet)
      @core.Cell::of_value(v)
    }
  }
  s.set(key.at, cell) |> ignore
  self.changed.push(key)
}

///|
/// 配列数式の結果を範囲のセルに配る。1 行か 1 列の結果は広げ、大きさの足りない所は #N/A にする。
fn spread(
  sheet : String,
  r : @core.Range,
  v : @formula.Val,
  env : @formula.Env,
) -> Array[(CellKey, @core.Value)] {
  let rows : Array[Array[@core.Value]] = match v {
    Arr(rows) => rows
    Scalar(x) => [[x]]
    Ref(s, rr) => {
      // 配る先の大きさの分だけ読む（`{=A:A}` で 1,048,576 行を読まない）
      let last_row = @cmp.minimum(
        rr.end.row,
        rr.start.row + r.end.row - r.start.row,
      )
      let last_col = @cmp.minimum(
        rr.end.col,
        rr.start.col + r.end.col - r.start.col,
      )
      let out = []
      for i = rr.start.row; i <= last_row; i = i + 1 {
        let row = []
        for j = rr.start.col; j <= last_col; j = j + 1 {
          row.push((env.get_cell)(s, { row: i, col: j, }))
        }
        out.push(row)
      }
      out
    }
  }
  let out = []
  for i = r.start.row; i <= r.end.row; i = i + 1 {
    for j = r.start.col; j <= r.end.col; j = j + 1 {
      let di = if rows.length() == 1 { 0 } else { i - r.start.row }
      let dj = if rows[0].length() == 1 { 0 } else { j - r.start.col }
      let x : @core.Value = if di < rows.length() && dj < rows[0].length() {
        match rows[di][dj] {
          Empty => Number(0.0)
          x => x
        }
      } else {
        Error(NA)
      }
      out.push(({ sheet, at: { row: i, col: j, }, }, x))
    }
  }
  out
}

///|
fn Pass::env(self : Pass, key : CellKey) -> @formula.Env {
  let calc = self.calc
  {
    sheet: key.sheet,
    cell: key.at,
    today: calc.today,
    get_cell: (sheet, at) => {
      match calc.canonical(sheet) {
        Some(name) => self.value_of({ sheet: name, at, })
        None => Empty
      }
    },
    sheet_extent: sheet => calc.extent(sheet),
    number_format: (sheet, at) => calc.number_format(sheet, at),
    defined_name: name => calc.defined_name(key.sheet, name),
  }
}

///|
fn Calc::extent(self : Calc, sheet : String) -> @formula.Extent? {
  guard self.canonical(sheet) is Some(name) else { return None }
  if self.extents.get(name) is Some(e) {
    return e
  }
  let e : @formula.Extent? = match self.book.sheet(name) {
    None => None
    Some(s) =>
      match s.used_range() {
        Some(r) => Some({ rows: r.end.row + 1, cols: r.end.col + 1, })
        None => Some({ rows: 0, cols: 0, })
      }
  }
  self.extents[name] = e
  e
}

///|
fn Calc::number_format(
  self : Calc,
  sheet : String,
  at : @core.CellRef,
) -> Result[@core.NumFmt, @core.NumFmtError] {
  // セルが無ければ書式の番号 0（cellXfs の最初の xf）を使う
  let style = match self.canonical(sheet) {
    Some(name) =>
      match self.book.sheet(name) {
        Some(s) =>
          match s.get(at) {
            Some(c) => c.style
            None => 0
          }
        None => 0
      }
    None => 0
  }
  self.book.styles.num_fmt_of(style)
}
