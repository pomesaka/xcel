///|
/// 式が使う、計算できないもの（Calc::register が Calc::walk_names で集める）。
priv struct Missing {
  /// 実装していない関数
  functions : Array[String]
  /// ブックにあるが読めない定義された名前
  names : Array[String]
}

///|
/// ブックの式を読み、依存の逆引きを作り直す。今の持ち物は捨てる。
fn Calc::build(self : Calc) -> Unit {
  self.formulas.clear()
  self.skipped.clear()
  self.index.clear()
  self.dynamic_index.clear()
  self.sheets.clear()
  self.sheet_names.clear()
  self.extents.clear()
  self.arrays.clear()
  self.parsed.clear()
  self.names_parsed.clear()
  self.graph_cycles.reset()
  self.shapes = @formula.ShapeTable::new()
  for sheet in self.book.sheets() {
    self.sheets[sheet.name()] = sheet
    self.sheet_names[@core.name_key(sheet.name())] = sheet.name()
    self.index[sheet.name()] = SheetIndex::new()
    self.dynamic_index[sheet.name()] = SheetIndex::new()
  }
  // 控えは、今のセルの式の綴りだけに作り直す。消えた式と書き換わる前の綴りを持ち続けない
  let kept = Map([])
  for sheet in self.book.sheets() {
    for entry in sheet.content_cells() {
      let (at, cell) = entry
      if cell.formula is Some(f) {
        self.register({ sheet: sheet.name(), at, }, f)
        if self.exprs.get(f.text) is Some(r) {
          kept[f.text] = r
        }
      }
    }
  }
  self.exprs = kept
}

///|
/// セルの式の綴りを読む。控え（exprs）にあればそれを返し、無ければ読んで控える。
/// 位置を知らずに読んだ式は、A1 で読んだ形として控える（register が式のセルの位置の形に置き換える）。
fn Calc::read_formula(
  self : Calc,
  text : String,
) -> Result[@formula.Expr, String] {
  if self.lent.get(text) is Some(e) {
    return Ok(e)
  }
  let r = match self.exprs.get(text) {
    Some(Ok((form, at))) => Ok(form.at(at))
    Some(Err(why)) => Err(why)
    None => {
      let r = parse_formula(text)
      let origin : @core.CellRef = { row: 0, col: 0, }
      self.exprs[text] = r.map(e => {
        (@formula.FormulaShape::of(e, origin), origin)
      })
      r
    }
  }
  if r is Ok(e) {
    self.lent[text] = e
  }
  r
}

///|
fn parse_formula(text : String) -> Result[@formula.Expr, String] {
  Ok(@formula.parse(text)) catch {
    @formula.ParseError(pos~, message~) => Err("\{pos}: \{message}")
  }
}

///|
/// at のセルに書かれた式の綴りを読み、式と、置き場（shapes）にまとめた形を返す。控えは at で読んだ形に置き換える。
fn Calc::read_cell_formula(
  self : Calc,
  text : String,
  at : @core.CellRef,
) -> Result[(@formula.Expr, @formula.FormulaShape), String] {
  let expr = match self.exprs.get(text) {
    Some(Err(why)) => return Err(why)
    Some(Ok(_)) if self.lent.get(text) is Some(e) => e
    Some(Ok((form, origin))) => form.at(origin)
    None => {
      // 下へ写した式は、同じ列の上のセルの形を戻して綴りが同じなら、読まずに使う
      if self.shapes.guess(text, at) is Some((e, form)) {
        self.exprs[text] = Ok((form, at))
        return Ok((e, form))
      }
      match parse_formula(text) {
        Ok(e) => e
        Err(why) => {
          self.exprs[text] = Err(why)
          return Err(why)
        }
      }
    }
  }
  let form = self.shapes.intern(expr, at)
  self.exprs[text] = Ok((form, at))
  Ok((expr, form))
}

///|
/// 式のセルの式。形を key の位置に戻す。
fn expr_of(key : CellKey, fc : FormulaCell) -> @formula.Expr {
  fc.form.at(key.at)
}

///|
/// 式の書き換え（@formula.line_edit_rewrite、move_rewrite）に渡す読み方。控えを通す。
fn Calc::reader(self : Calc) -> (String) -> @formula.Expr? {
  text => self.read_formula(text).to_option()
}

///|
fn Calc::canonical(self : Calc, sheet : String) -> String? {
  // 多くはブックの綴りのまま来るので、小文字にする前に引く
  if self.index.contains(sheet) {
    return Some(sheet)
  }
  if self.sheet_names.get(sheet) is Some(name) {
    return Some(name)
  }
  let name = self.sheet_names.get(@core.name_key(sheet))
  // 式に書かれた綴りでも引けるように覚える。どの綴りも、@core.name_key が同じなら同じシートを指す
  if name is Some(n) {
    self.sheet_names[sheet] = n
  }
  name
}

///|
/// 式のセルを登録する。読めない式と、実装していない関数を使う式は、評価しない一覧に入れる。
fn Calc::register(self : Calc, key : CellKey, formula : @core.Formula) -> Unit {
  let (expr, form) = match self.read_cell_formula(formula.text, key.at) {
    Ok(p) => p
    Err(why) => {
      self.skipped[key] = { reason: Unparsable(why), reads: Anything, }
      return
    }
  }
  // 式と、式が使う名前の式（ほかの名前を通しても）を 1 回たどり、読む範囲、関数の性質、計算できないものを集める
  // 値を読む範囲を前に、位置だけを使う範囲を後ろに並べる（FormulaCell::value_reads）
  let precedents = []
  let positional = []
  let mut is_volatile = false
  let mut excel_volatile = false
  let mut has_dynamic = false
  let mut reads_rows = false
  let mut reads_sheet_order = false
  let missing : Missing = { functions: [], names: [], }
  let add = (to : Array[String], m : String) => {
    if !to.contains(m) {
      to.push(m)
    }
  }
  self.walk_names(
    key.sheet,
    expr,
    e => {
      e.each_reference((u, value) => {
        self.add_ref(key.sheet, u, if value { precedents } else { positional })
      })
      is_volatile = is_volatile || e.is_volatile()
      excel_volatile = excel_volatile || e.is_excel_volatile()
      reads_rows = reads_rows || e.reads_row_visibility()
      reads_sheet_order = reads_sheet_order || e.reads_sheet_order()
      has_dynamic = has_dynamic || e.has_dynamic_refs()
    },
    (name, called, found) => {
      match found {
        // ブックにあるが式を読めない名前は、計算しない式にし、保存された値を残す
        Unreadable => add(missing.names, name)
        // ブックに無い名前で呼ぶ関数は、実装していない関数。値として使う名前は Excel と同じく #NAME? になるので数えない
        Absent if called => add(missing.functions, name)
        Absent | Readable(_) => ()
      }
    },
  )
  let value_reads = precedents.length()
  precedents.append(positional)
  if missing.names.length() > 0 {
    self.skipped[key] = {
      reason: UnreadableName(missing.names),
      reads: Anything,
    }
    return
  }
  if missing.functions.length() > 0 {
    let reads = if is_volatile || has_dynamic {
      Anything
    } else {
      for p in precedents {
        index_add(self.index, p.0, p.1, key)
      }
      Known(precedents)
    }
    self.skipped[key] = { reason: Unimplemented(missing.functions), reads, }
    return
  }
  let span = (kind : SpanKind, r : @core.Range) => {
    let a = { sheet: key.sheet, owner: key, kind, range: r, want: r, }
    self.arrays.push(a)
    Spans(a)
  }
  let shape = match formula.kind {
    Normal => Single
    Array(r) => span(Fixed, r)
    Spill(r) => span(Spill, r)
  }
  let dynamic = if has_dynamic { Unevaluated } else { NoDynamic }
  let fc = {
    form,
    shape,
    is_volatile,
    excel_volatile,
    reads_rows,
    reads_sheet_order,
    precedents,
    value_reads,
    dynamic,
  }
  self.formulas[key] = fc
  for p in precedents {
    index_add(self.index, p.0, p.1, key)
  }
}

///|
/// 値を読む範囲。precedents の前の value_reads 個。
fn FormulaCell::value_precedents(
  self : FormulaCell,
) -> Iter[(String, @core.Range)] {
  self.precedents.iter().take(self.value_reads)
}

///|
/// 名前を引いた結果。
priv enum NameLookup {
  /// ブックにあり、式を読めた
  Readable(@formula.Expr)
  /// ブックにあるが、式を読めない
  Unreadable
  /// ブックに無い
  Absent
}

///|
/// expr と、expr から（ほかの名前を通しても）たどれる名前の式を、1 回ずつ visit_expr に渡す（expr が先、名前は深さ優先）。
/// 式が使う名前（値として使う名前と、名前で呼ぶ関数。名前の管理に置いた LAMBDA）を引くたびに、名前、関数として
/// 呼んだか、引いた結果を visit_name に渡す。読めた名前の式は、大文字小文字を区別せずに 1 回だけ中をたどる。
/// 依存の範囲を集めるのも、計算できないものを集めるのも、この 1 つの道筋を通す。
fn Calc::walk_names(
  self : Calc,
  sheet : String,
  expr : @formula.Expr,
  visit_expr : (@formula.Expr) -> Unit,
  visit_name : (String, Bool, NameLookup) -> Unit,
) -> Unit {
  let seen : Array[String] = []
  fn go(e : @formula.Expr) -> Unit {
    visit_expr(e)
    let called = e.unimplemented_functions()
    let uses = [..called, ..e.defined_names()].map(n => (sheet, n))
    // `Sheet1!名前` は書かれたシートで引く。無いシートは引かない（評価で #NAME? になる）
    for q in e.sheet_names() {
      if self.canonical(q.0) is Some(s) {
        uses.push((s, q.1))
      }
    }
    for u in uses {
      let (at, name) = u
      let found = self.lookup_name(at, name)
      visit_name(name, called.contains(name), found)
      let key = @core.name_key(at) + "!" + @core.name_key(name)
      if found is Readable(x) && !seen.contains(key) {
        seen.push(key)
        go(x)
      }
    }
  }
  go(expr)
}

///|
/// 式の参照 r を、シート名をブックの綴りに直して out に足す。シート名の無い参照は sheet を指す。無いシートは除く。
/// 3D 参照は、今のブックの並びで両端の間の全部のシートに広げる。並びが変わる編集（シートの削除）の後は、Calc を
/// 作り直して広げ直す。
fn Calc::add_ref(
  self : Calc,
  sheet : String,
  r : @formula.RefUse,
  out : Array[(String, @core.Range)],
) -> Unit {
  match r.sheet {
    Here => out.push((sheet, r.range))
    Named(name) => if self.canonical(name) is Some(s) { out.push((s, r.range)) }
    Span(span) =>
      if span.resolve(self.book.sheets().map(x => x.name())) is Some(names) {
        names.each(s => out.push((s, r.range)))
      }
  }
}

///|
/// 定義された名前を、大文字小文字を区別せずに引く。シートに限った名前を、ブック全体の名前より先に使う。
/// 読めない名前の式は無いものとして扱い、#NAME? になる（その名前を使う式は計算しない式にする。Calc::walk_names）。
fn Calc::defined_name(
  self : Calc,
  sheet : String,
  name : String,
) -> @formula.Expr? {
  match self.lookup_name(sheet, name) {
    Readable(x) => Some(x)
    Unreadable | Absent => None
  }
}

///|
/// 式に書かれた名前を引く。定義された名前を先に、無ければ表の名前を引く。表の名前だけの `Sales` は、
/// 表のデータの行の全部の列（`Sales[]`）を指す（Using structured references with Excel tables の
/// 「表の名前だけを書けば、見出しと集計を除いた表のデータの全部」）。
/// FIXME: core の add_table は定義された名前と重なる表を断るが、add_defined_name は表と重なる名前を断らない。
/// 重なれば定義された名前を使う
fn Calc::lookup_name(self : Calc, sheet : String, name : String) -> NameLookup {
  match self.name_text(sheet, name) {
    Some(text) =>
      match self.parse_name(text) {
        Some(x) => Readable(x)
        None => Unreadable
      }
    None =>
      match self.book.find_table(name) {
        Some(_) =>
          Readable(Structured({ table: Some(name), items: Data, cols: None, }))
        None => Absent
      }
  }
}

///|
/// 定義された名前の式の綴り。シートに限った名前を、ブック全体の名前より先に使う。無ければ None。
fn Calc::name_text(self : Calc, sheet : String, name : String) -> String? {
  let lower = @core.name_key(name)
  let here = self.book.sheet_index(sheet)
  let mut global : String? = None
  for d in self.book.defined_names() {
    if @core.name_key(d.name) != lower {
      continue
    }
    match d.local_sheet {
      Some(i) if Some(i) == here => return Some(d.formula)
      Some(_) => ()
      None => global = Some(d.formula)
    }
  }
  global
}

///|
/// 名前の式を読む。名前を使う式は評価のたびに名前を引くので、読んだ結果を控える。
fn Calc::parse_name(self : Calc, formula : String) -> @formula.Expr? {
  if self.names_parsed.get(formula) is Some(e) {
    return e
  }
  let e = Some(@formula.parse_name(formula).expr()) catch { _ => None }
  self.names_parsed[formula] = e
  e
}

///|
/// 評価で作った範囲を覚え直す。前と同じなら逆引きに触らない。
fn Calc::remember_dynamic(
  self : Calc,
  key : CellKey,
  fc : FormulaCell,
  found : Array[(String, @core.Range)],
) -> Unit {
  match fc.dynamic {
    NoDynamic => return
    Evaluated(old) => {
      if old == found {
        return
      }
      index_remove(self.dynamic_index, key, old)
    }
    Unevaluated => ()
  }
  for f in found {
    index_add(self.dynamic_index, f.0, f.1, key)
  }
  fc.dynamic = Evaluated(found)
  self.graph_cycles.touch(key)
}

///|
/// セルの式。式の無いセル、こぼした値のセル、シートの無いセルは None。配列数式の範囲のセルは持ち主の式。
fn Calc::formula_expr(
  self : Calc,
  sheet : String,
  at : @core.CellRef,
) -> @formula.Expr? {
  guard self.canonical(sheet) is Some(name) else { return None }
  let key = { sheet: name, at, }
  match self.formulas.get(key) {
    Some(fc) => Some(expr_of(key, fc))
    // 配列数式（CSE）の範囲の、持ち主でないセルは、持ち主の式を持つ（こぼれる式のこぼした値のセルは持たない）
    None =>
      self.arrays
      .search_by(a => !a.is_spill() && a.sheet == name && a.range.contains(at))
      .bind(i => {
        let owner = self.arrays[i].owner
        self.formulas.get(owner).map(fc => expr_of(owner, fc))
      })
  }
}
