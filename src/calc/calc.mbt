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
  /// ブックにあるが式を読めない定義された名前を使っている（名前。空白の交差の演算子のように、xcel が読まない綴りの名前）。
  /// 名前の中の参照が分からないので、どのセルを書いても古いかもしれない式になる
  UnreadableName(Array[String])
}

///|
/// 式が使う、計算できないもの（Calc::register が Calc::walk_names で集める）。
priv struct Missing {
  /// 実装していない関数
  functions : Array[String]
  /// ブックにあるが読めない定義された名前
  names : Array[String]
}

///|
/// 計算の結果の知らせ。
#derive(Eq, Debug)
pub(all) struct Report {
  /// 計算で値の変わったセル。シートの順、行、列の順
  changed : Array[CellKey]
  /// 循環参照に関わるセル。値は変えずに残す。シートの順、行、列の順
  circular : Array[CellKey]
  /// ブックにある、計算できない式の全部。値は保存されたまま残す
  skipped : Array[(CellKey, Skip)]
  /// skipped のうち、今回の計算で計算し直すはずだったのに、計算できずに値を変えなかった式。値は古いかもしれない。
  /// set_cell では書いたセルの下流（計算できない式を経由した先も含む）、recalc_all では skipped の全部、
  /// recalc_missing では保存された値の無いものと、Excel が揮発性とする関数を使う式の下流。読む先の分からない式（読めない式、揮発性の関数か評価で決まる参照を含む式）は、
  /// どのセルを書いても下流とみなす。保存で、開いた Excel に計算し直させるかを決めるのに使う。順は skipped と同じ。
  /// 読めない定義された名前を使う式も、名前の中の参照が分からないので、どのセルを書いても下流とみなす。
  /// FIXME: 計算できない配列数式は範囲を覚えないので、範囲の持ち主でないセルを読む式から先は下流に入らない。
  stale : Array[(CellKey, Skip)]
}

///|
#derive(Eq, Debug)
pub(all) enum CalcError {
  NoSheet(String)
  /// 配列数式の範囲の、持ち主でないセルを書こうとした。中身は持ち主のセル
  PartOfArray(CellKey)
  Model(@core.ModelError)
  /// 解釈しない条件（@core.FilterCriterion::Kept）を持つフィルターに、条件を当て直そうとした。中身はシートの名前
  KeptFilter(String)
}

///|
/// 評価する式のセル。
priv struct FormulaCell {
  /// 式の形。同じ形の式のセルは、Calc::shapes の同じ形を指す。式はセルの位置で FormulaShape::at に戻して使う（Calc::expr_of）
  form : @formula.FormulaShape
  /// 結果を配る形
  shape : Shape
  is_volatile : Bool
  /// Excel が揮発性とする関数（TODAY、OFFSET、INDIRECT など）を、式か使う名前の中に含むか。開いたときに計算し直す
  excel_volatile : Bool
  /// 行の見え方を読む関数（SUBTOTAL、AGGREGATE）を、式か使う名前の中に含むか。行を隠すか見せたときに計算し直す
  reads_rows : Bool
  /// 読む範囲（定義された名前の中の参照も含む）。シート名はブックの綴りに直してある。
  /// 前の value_reads 個が値を読む範囲（@formula.Expr::value_references）で、残りは OFFSET の基準や ROW の引数のように
  /// 位置だけを使う範囲。値を読む範囲は循環参照の判定だけが見る
  precedents : Array[(String, @core.Range)]
  value_reads : Int32
  /// 評価で決まる参照（OFFSET の結果など）の、いま覚えている範囲
  mut dynamic : Dynamic
}

///|
/// 式の、評価で決まる参照（@formula.Expr::has_dynamic_refs）の状態。
priv enum Dynamic {
  /// 評価で決まる参照を作らない式
  NoDynamic
  /// まだ評価していない。読む先が分からないので、揮発性の式と同じに毎回計算する
  Unevaluated
  /// 前の評価で作った範囲。シート名はブックの綴り。範囲は引数の値だけで決まり、引数が読む範囲は
  /// precedents か、同じ評価で作った範囲（入れ子の OFFSET）にあるので、引数が変われば式が計算し直されて、
  /// ここも差し替わる
  Evaluated(Array[(String, @core.Range)])
}

///|
/// 依存の逆引きの組。同じ範囲を読む式を 1 つにまとめる。range のセルが変わると targets の式を計算し直す。
/// 守る決まり: 1 つのシートの逆引きに、同じ範囲の組は 1 つだけ（SheetIndex::add が cells と ranges で引く）。
/// 式が無くなった組は外す。1 回のたどり（Walk）の中で組を開くのは 1 回だけ。
/// WHY: 列全体を読む約 1,600 の VLOOKUP があるブックで、揮発性の式（約 3,800）の 1 つ 1 つから下流を引くたびに、
/// 1,600 件をなめ直し、書き込み 1 回の 7 割が逆引きのたどりだった（2026-12-06）
priv struct ReaderGroup {
  range : @core.Range
  targets : Array[CellKey]
  /// 最後にこの組を開いたたどりの番号（Walk）。0 はまだ開いていない
  mut opened : Int64
}

///|
/// 1 回のたどり。番号は Calc::walk が配る。逆引きを引くときに渡すと、このたどりで開いた組を飛ばす。
/// 渡してよいのは、同じ式を何度知らせても結果の同じ f（下流に印を付ける）だけ。知らせるたびに辺を作る
/// たどり（topo_order）は、組を飛ばすと辺が落ちるので、組を節にして自分で印を見る。
/// 番号が組の opened と同じなら、このたどりで組を全部開いた後なので、飛ばしてよい。ほかのたどりが間で
/// 開いて opened を書き換えても、開き直して同じ式を知らせるだけで、飛ばしすぎない。
priv struct Walk {
  id : Int64
}

///|
/// 新しいたどりを始める。
fn Calc::walk(self : Calc) -> Walk {
  self.walks += 1
  { id: self.walks, }
}

///|
/// 組を、まだ walk の中で開いていなければ開く。
fn ReaderGroup::open(
  self : ReaderGroup,
  walk : Walk?,
  f : (CellKey) -> Unit,
) -> Unit {
  if walk is Some(w) {
    if self.opened == w.id {
      return
    }
    self.opened = w.id
  }
  for t in self.targets {
    f(t)
  }
}

///|
/// 範囲の列が多いもの（行全体の参照など）は、列ごとの索引に入れずに、まとめて持つ。
const WIDE_COLS : Int32 = 1024

///|
/// 逆引きの塊の行の数。列の中を、この行の数ごとの塊に分けて引く。
/// 列ごとの 1 本の並びで持つと、1 列に n 個の式が並ぶシート（上のセルを読む鎖）で、セルを 1 つ引くたびに
/// n 個をなめ、計算が n の 2 乗になった（2 万段の鎖のテストが 36 秒、2026-12-06）。
const BLOCK_ROWS : Int32 = 64

///|
/// 1 つの範囲を塊に分けて入れる、塊の数の上限。超える範囲（列の長い範囲）は、列ごとの並び（tall）に入れる。
/// 大きな範囲を読む式 1 つで、塊の項目が数万に増えないため。
const MAX_BLOCKS : Int32 = 1024

///|
/// シートごとの依存の逆引き。セルの列と行の塊から、そのセルを読む式を引く。
priv struct SheetIndex {
  /// 1 つのセルの番地（cell_key）から、そのセルだけを読む組。
  /// WHY 塊と分ける: 多くの式が同じ塊のセルを 1 つずつ読むシートで、塊の並びが千を超え、
  /// セルを 1 つ引くたびに、ほかのセルを読む項目をなめていた（実際のブックで、なめた項目の 97% が 1 セルの参照の外れ、2026-12-06）
  cells : Map[Int64, ReaderGroup]
  /// 2 セル以上の範囲の組を、範囲（range_key）で引く。組を足し引きするときに、同じ範囲の組を探すのに使う
  ranges : Map[(Int64, Int64), ReaderGroup]
  /// 列と行の塊（block_key）から、その塊に掛かる範囲の組
  blocks : Map[Int32, Array[ReaderGroup]]
  /// 列から、その列の長い範囲の組
  tall : Map[Int32, Array[ReaderGroup]]
  wide : Array[ReaderGroup]
}

///|
fn SheetIndex::new() -> SheetIndex {
  { cells: Map([]), ranges: Map([]), blocks: Map([]), tall: Map([]), wide: [], }
}

///|
/// 列と行の塊の番号を 1 つの数にする。行の塊は 1048576 / 64 = 16384 個（14 ビット）に収まる。
fn block_key(col : Int32, block : Int32) -> Int32 {
  (col << 14) | block
}

///|
/// セルの番地を 1 つの数にする。行は 1048576 行（20 ビット）に収まる。
fn cell_key(at : @core.CellRef) -> Int64 {
  (at.col.to_int64() << 20) | at.row.to_int64()
}

///|
fn range_key(r : @core.Range) -> (Int64, Int64) {
  (cell_key(r.start), cell_key(r.end))
}

///|
/// r を読む target を足す。同じ範囲の組があれば、その組に足す。
fn SheetIndex::add(
  self : SheetIndex,
  r : @core.Range,
  target : CellKey,
) -> Unit {
  if r.start == r.end {
    let k = cell_key(r.start)
    match self.cells.get(k) {
      Some(g) => g.targets.push(target)
      None => self.cells[k] = { range: r, targets: [target], opened: 0, }
    }
    return
  }
  let k = range_key(r)
  match self.ranges.get(k) {
    Some(g) => g.targets.push(target)
    None => {
      let g = { range: r, targets: [target], opened: 0, }
      self.ranges[k] = g
      self.each_list(r, true, list => list.push(g))
    }
  }
}

///|
/// r を読む target を外す。組が空になったら、組を外す。
fn SheetIndex::remove(
  self : SheetIndex,
  r : @core.Range,
  target : CellKey,
) -> Unit {
  if r.start == r.end {
    let k = cell_key(r.start)
    guard self.cells.get(k) is Some(g) else { return }
    g.targets.retain(t => t != target)
    if g.targets.is_empty() {
      self.cells.remove(k)
    }
    return
  }
  let k = range_key(r)
  guard self.ranges.get(k) is Some(g) else { return }
  g.targets.retain(t => t != target)
  if g.targets.is_empty() {
    self.ranges.remove(k)
    self.each_list(r, false, list => list.retain(x => !physical_equal(x, g)))
  }
}

///|
/// 2 セル以上の範囲の組を入れる先の並び。塊に分けるか、列ごとの並びか、まとめた並びか。
fn SheetIndex::each_list(
  self : SheetIndex,
  r : @core.Range,
  create : Bool,
  f : (Array[ReaderGroup]) -> Unit,
) -> Unit {
  let cols = r.end.col - r.start.col + 1
  if cols > WIDE_COLS {
    f(self.wide)
    return
  }
  let b0 = r.start.row / BLOCK_ROWS
  let b1 = r.end.row / BLOCK_ROWS
  let by_block = cols * (b1 - b0 + 1) <= MAX_BLOCKS
  for c = r.start.col; c <= r.end.col; c = c + 1 {
    if by_block {
      for b = b0; b <= b1; b = b + 1 {
        list_at(self.blocks, block_key(c, b), create, f)
      }
    } else {
      list_at(self.tall, c, create, f)
    }
  }
}

///|
fn[K : Hash + Eq] list_at(
  m : Map[K, Array[ReaderGroup]],
  k : K,
  create : Bool,
  f : (Array[ReaderGroup]) -> Unit,
) -> Unit {
  match m.get(k) {
    Some(list) => f(list)
    None =>
      if create {
        let list = []
        m[k] = list
        f(list)
      }
  }
}

///|
/// ブックの再計算。式を読み、依存の逆引きを持ち、変えたセルから下流だけを計算し直す。
/// 計算した値は、ブックのセルの value に書く。
///
/// 依存は、式に書かれた参照と、OFFSET のように評価で決まった参照の範囲（前の評価の結果）から読む。
/// INDIRECT のように読む先が引数の値の外で決まる関数は、揮発性として毎回計算する。
pub struct Calc {
  priv book : @core.Workbook
  priv today : Int32
  priv now : Double
  priv formulas : Map[CellKey, FormulaCell]
  priv skipped : Map[CellKey, SkippedCell]
  priv index : Map[String, SheetIndex]
  /// 評価で決まった参照の逆引き。静的な参照と分けて持ち、式を評価するたびに差し替える
  priv dynamic_index : Map[String, SheetIndex]
  /// ブックの綴りのシート名から、シート。Workbook::sheet は名前を小文字にして探すので、読むたびに使わない
  priv sheets : Map[String, @core.Sheet]
  /// 小文字にしたシート名（と、式に書かれて一度引いた綴り）から、ブックの綴りへ
  priv sheet_names : Map[String, String]
  priv extents : Map[String, @formula.Extent?]
  /// 配列数式が値を配る範囲。範囲のセルを読むときに、先に持ち主の式を計算するのに使う
  priv arrays : Array[ArraySpan]
  /// 条件付き書式と入力規則の式を、綴りから読んだ結果。同じ式を範囲のセルの数だけ読まないため
  priv parsed : Map[String, Result[@formula.Expr, String]]
  /// 定義された名前の式を、綴りから読んだ結果。読めない式は None
  priv names_parsed : Map[String, @formula.Expr?]
  /// セルの式を、綴りから読んだ結果（読めなければ理由）。行の編集と範囲の移動は、式の書き換えと依存の作り直しで
  /// 同じ式を 2 回読むので、1 回で済ませる。build が今のセルの式の綴りだけに作り直す（書き込みで足した綴りは次の build まで残る）
  /// 木はセルごとに持たず、読んだ位置と形で持つ（式の綴りは、どの位置で読んでも同じ式になる）
  priv mut exprs : Map[
    String,
    Result[(@formula.FormulaShape, @core.CellRef), String],
  ]
  /// 式の形の置き場。同じ形を 1 つにまとめ、FormulaCell と exprs が同じ形を指すようにする。build が作り直す
  /// （書き込みで足した形は次の build まで残る）
  priv mut shapes : @formula.ShapeTable
  /// 1 回の編集の間だけ持つ、綴りから戻した式。式の書き換え（reader）で戻した式を、続く依存の作り直し（register）で
  /// もう一度戻さずに使う。読む口（Calc::reader）を使う公開の関数が、頭の defer で、抜けるときに空にする。
  /// WHY: 控え（exprs）は形しか持たないので、戻すたびに木を作る。2 回作ると、実際のブックの行の挿入と削除が約 7% 遅くなった（2026-12-06）
  priv lent : Map[String, @formula.Expr]
  /// ブックで今、循環参照になっている式のセル。計算のたびに、計算したセルの分だけ Report.circular で差し替える。
  /// build は作り直さない（edit_lines が番地をずらす）
  priv circular : @hashset.HashSet[CellKey]
  /// このCalcが計算して値を変えたセル（Pass::write）。読む口の computed の印で、ファイルやExcelが保存した値でなく
  /// xcel の値だと知らせる。セルの番地につくので、行の編集、移動、並べ替えで circular と一緒にずらす（Calc::shift_marks）。
  /// 定数を書いたセルからは set_cell が外す。値が空になったセルは残りうるので、読む側が値のあるセルだけを見る
  priv computed : @hashset.HashSet[CellKey]
  /// 依存のグラフの循環の控え。計算の前に循環と見る式（Calc::run の known）を、全部の式をたどらずに決める
  priv graph_cycles : GraphCycles
  /// 完全一致の検索に索引を使うか（Pass::column_index）。索引あり・なしで同じ値になることを確かめるテストだけが外す
  priv column_indexes : Ref[Bool]
  /// 最後に配ったたどり（Walk）の番号
  priv mut walks : Int64
}

///|
/// 計算できない式。読む先が分かれば逆引き（index）に載せ、書いたセルの下流かを決めるのに使う。
priv struct SkippedCell {
  reason : Skip
  reads : Reads
}

///|
priv enum Reads {
  /// 式に書かれた参照と、使う名前の中の参照
  Known(Array[(String, @core.Range)])
  /// 読めない式か、揮発性の関数か評価で決まる参照を含む式。どのセルを書いても下流とみなす
  Anything
}

///|
/// 式の結果を配る形。
priv enum Shape {
  /// 普通の式。結果は式のセルだけに入る
  Single
  /// 配列数式かこぼれる式。arrays に載せたのと同じ ArraySpan を指す
  Spans(ArraySpan)
}

///|
priv enum SpanKind {
  /// 配列数式（xlsx の t="array"）。範囲は変わらない
  Fixed
  /// こぼれる式。範囲は評価のたびに結果の大きさで決め直す
  Spill
}

///|
/// 配列数式とこぼれる式が値を配る範囲。左上が持ち主（owner）の式のセル。範囲はここだけが持つ
/// （こぼれる式の範囲を変えるときは Calc::set_spill_range を通し、持ち主のセルの式の種類もそろえる）。
/// 配列数式は range と want が同じで変わらない。こぼれる式の range は最後にこぼした範囲（塞がれていれば持ち主だけ）、
/// want は結果の大きさの範囲。want のセルを書けば、塞いだか空けたかもしれないので持ち主を計算し直す。
priv struct ArraySpan {
  sheet : String
  owner : CellKey
  kind : SpanKind
  mut range : @core.Range
  mut want : @core.Range
}

///|
fn ArraySpan::is_spill(self : ArraySpan) -> Bool {
  self.kind is Spill
}

///|
/// 式を読み、依存の逆引きを作る。まだ計算しない。today は TODAY() が返すシリアル値、
/// now は NOW() が返すシリアル値（小数部が時刻）。now を省くと today の 0 時。
pub fn Calc::new(book : @core.Workbook, today~ : Int32, now? : Double) -> Calc {
  let calc = {
    book,
    today,
    now: now.unwrap_or(today.to_double()),
    formulas: Map([]),
    skipped: Map([]),
    index: Map([]),
    dynamic_index: Map([]),
    sheets: Map([]),
    sheet_names: Map([]),
    extents: Map([]),
    arrays: [],
    parsed: Map([]),
    names_parsed: Map([]),
    exprs: Map([]),
    shapes: @formula.ShapeTable::new(),
    lent: Map([]),
    circular: @hashset.HashSet([]),
    computed: @hashset.HashSet([]),
    graph_cycles: GraphCycles::new(),
    column_indexes: { val: true, },
    walks: 0,
  }
  calc.build()
  calc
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
    self.sheet_names[sheet.name().to_lower()] = sheet.name()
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
  let name = self.sheet_names.get(sheet.to_lower())
  // 式に書かれた綴りでも引けるように覚える。どの綴りも、小文字にすれば同じシートを指す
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
      let key = at.to_lower() + "!" + name.to_lower()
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
  let lower = name.to_lower()
  let here = self.book.sheet_index(sheet)
  let mut global : String? = None
  for d in self.book.defined_names() {
    if d.name.to_lower() != lower {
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
fn index_add(
  index : Map[String, SheetIndex],
  sheet : String,
  range : @core.Range,
  target : CellKey,
) -> Unit {
  guard index.get(sheet) is Some(ix) else { return }
  ix.add(range, target)
}

///|
/// ranges を読む key を、逆引きから外す。
fn index_remove(
  index : Map[String, SheetIndex],
  key : CellKey,
  ranges : Array[(String, @core.Range)],
) -> Unit {
  for p in ranges {
    guard index.get(p.0) is Some(ix) else { continue }
    ix.remove(p.1, key)
  }
}

///|
/// 式のセルを外す前に、key を読む項目を逆引きから外す。
fn Calc::unindex(self : Calc, key : CellKey) -> Unit {
  if self.skipped.get(key) is Some({ reads: Known(precedents), .. }) {
    index_remove(self.index, key, precedents)
  }
  guard self.formulas.get(key) is Some(fc) else { return }
  index_remove(self.index, key, fc.precedents)
  if fc.dynamic is Evaluated(found) {
    index_remove(self.dynamic_index, key, found)
  }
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
/// key のセルを読む式。
fn Calc::dependents_of(
  self : Calc,
  key : CellKey,
  f : (CellKey) -> Unit,
  walk? : Walk,
) -> Unit {
  self.groups_of(key, g => g.open(walk, f))
}

///|
/// key のセルを含む範囲の組。静的な参照と評価で決まった参照の両方。
fn Calc::groups_of(
  self : Calc,
  key : CellKey,
  f : (ReaderGroup) -> Unit,
) -> Unit {
  groups_in(self.index, key, f)
  groups_in(self.dynamic_index, key, f)
}

///|
fn dependents_in(
  index : Map[String, SheetIndex],
  key : CellKey,
  f : (CellKey) -> Unit,
  walk? : Walk,
) -> Unit {
  groups_in(index, key, g => g.open(walk, f))
}

///|
/// key のセルを含む範囲の組。
fn groups_in(
  index : Map[String, SheetIndex],
  key : CellKey,
  f : (ReaderGroup) -> Unit,
) -> Unit {
  guard index.get(key.sheet) is Some(ix) else { return }
  if ix.cells.get(cell_key(key.at)) is Some(g) {
    f(g)
  }
  let lists = [
    ix.blocks.get(block_key(key.at.col, key.at.row / BLOCK_ROWS)),
    ix.tall.get(key.at.col),
  ]
  for list in lists {
    guard list is Some(list) else { continue }
    for g in list {
      if g.range.contains(key.at) {
        f(g)
      }
    }
  }
  for g in ix.wide {
    if g.range.contains(key.at) {
      f(g)
    }
  }
}

///|
/// 範囲と重なる範囲を読む式。dependents_in を範囲に広げたもの。
fn dependents_in_range(
  index : Map[String, SheetIndex],
  sheet : String,
  range : @core.Range,
  f : (CellKey) -> Unit,
  walk? : Walk,
) -> Unit {
  guard index.get(sheet) is Some(ix) else { return }
  // 範囲が小さければセルごとに引き、大きければ 1 セルの組を全部なめる
  let area = (range.end.row - range.start.row + 1).to_int64() *
    (range.end.col - range.start.col + 1).to_int64()
  if area <= ix.cells.length().to_int64() {
    for r = range.start.row; r <= range.end.row; r = r + 1 {
      for c = range.start.col; c <= range.end.col; c = c + 1 {
        if ix.cells.get(cell_key({ row: r, col: c, })) is Some(g) {
          g.open(walk, f)
        }
      }
    }
  } else {
    for _, g in ix.cells {
      if range.contains(g.range.start) {
        g.open(walk, f)
      }
    }
  }
  for _, g in ix.ranges {
    if g.range.overlaps(range) {
      g.open(walk, f)
    }
  }
}

///|
/// 式のセル key の値を読む式。配列数式は範囲の全部のセルに値を配るので、範囲のセルを読む式も入れる。
fn Calc::each_dependent(
  self : Calc,
  key : CellKey,
  f : (CellKey) -> Unit,
  walk? : Walk,
) -> Unit {
  self.each_group(key, g => g.open(walk, f))
}

///|
/// 式のセル key の値を読む式の組。配列数式は範囲の全部のセルの組。
fn Calc::each_group(
  self : Calc,
  key : CellKey,
  f : (ReaderGroup) -> Unit,
) -> Unit {
  match self.span_of(key) {
    Some(a) => {
      let r = a.range
      for i = r.start.row; i <= r.end.row; i = i + 1 {
        for j = r.start.col; j <= r.end.col; j = j + 1 {
          self.groups_of({ sheet: key.sheet, at: { row: i, col: j, }, }, f)
        }
      }
    }
    None => self.groups_of(key, f)
  }
}

///|
/// 行か列 first から last（0 から数え、両端を含む）を隠すか見せる。行の隠れを変える唯一の入口
/// （Sheet::set_row_hidden を直に呼ぶと、行の見え方を読む式が古い値のまま残る）。
/// 行のときは、行の見え方を読む式（SUBTOTAL、AGGREGATE）のうち、変えた行を読む式とその下流を計算し直す。
/// 列の隠れは式の値を変えない（SUBTOTAL と AGGREGATE は隠れた列を除かない）ので、計算しない。
pub fn Calc::set_hidden(
  self : Calc,
  sheet : String,
  axis : @core.Axis,
  first : Int32,
  last : Int32,
  hidden : Bool,
) -> Result[Report, CalcError] {
  guard self.canonical(sheet) is Some(name) && self.sheets.get(name) is Some(s) else {
    return Err(NoSheet(sheet))
  }
  let r = match axis {
    Rows => s.set_row_hidden(first, last, hidden)
    Cols => s.set_column_hidden(first, last, hidden)
  }
  if r is Err(e) {
    return Err(Model(e))
  }
  let seeds = match axis {
    Rows => self.row_readers(name, first, last)
    Cols => []
  }
  Ok(self.recalc_from(seeds, [], with_volatile=false))
}

///|
/// シートのオートフィルターを filter にし、行の隠れを作り直す。オートフィルターを変える唯一の入口。
/// - rows が None なら、filter の条件を当てる（Workbook::filter_hidden_rows）。見出しの次の行から最後の行までを作り直し、
///   前のフィルターの範囲にあって新しい範囲に無い行は見せる。filter が None なら、前の範囲の行を全部見せる
/// - rows が Some なら、条件を当てずに、その (最初, 最後, 隠すか) のとおりに隠れを置く。元に戻すのに使う（返事の before）
/// 条件を当てるとき、前か新しいフィルターが解釈しない条件（Kept）を持てば KeptFilter で断り、何も変えない
/// （評価できない条件で隠れた行を作り直すと、Excel の見え方と変わる）。外す（filter が None）のは受ける。
/// 隠れが変わった行と、フィルターの範囲が変わった行（フィルターで隠れた行か、手で隠した行かが変わる）を読む
/// SUBTOTAL と AGGREGATE とその下流を計算し直す。返すのは、計算の結果と、隠れを変えた行の (行, 前に隠れていたか)。
pub fn Calc::set_auto_filter(
  self : Calc,
  sheet : String,
  filter : @core.AutoFilter?,
  rows? : Array[(Int32, Int32, Bool)],
) -> Result[(Report, Array[(Int32, Bool)]), CalcError] {
  guard self.canonical(sheet) is Some(name) && self.sheets.get(name) is Some(s) else {
    return Err(NoSheet(sheet))
  }
  if rows is Some(runs) {
    for r in runs {
      if r.0 < 0 || r.0 > r.1 || r.1 >= @core.MAX_ROWS {
        return Err(Model(OutOfBounds("rows \{r.0}..\{r.1}")))
      }
    }
  }
  let old = s.auto_filter()
  let kept = (f : @core.AutoFilter?) => f is Some(af) && af.has_kept()
  if rows is None && filter is Some(_) && (kept(old) || kept(filter)) {
    return Err(KeptFilter(name))
  }
  // 置く隠れ（行, 隠すか）
  let plan : Array[(Int32, Bool)] = match rows {
    Some(runs) => {
      let out = []
      for r in runs {
        for row = r.0; row <= r.1; row = row + 1 {
          out.push((row, r.2))
        }
      }
      out
    }
    None => {
      let out = match filter {
        Some(af) => self.book.filter_hidden_rows(s, af)
        None => []
      }
      let covered = match filter.bind(af => af.body_rows()) {
        Some((first, last)) => (row : Int32) => row >= first && row <= last
        None => (_ : Int32) => false
      }
      if old.bind(af => af.body_rows()) is Some((first, last)) {
        for row = first; row <= last; row = row + 1 {
          if !covered(row) {
            out.push((row, false))
          }
        }
      }
      out
    }
  }
  if s.set_auto_filter(filter) is Err(e) {
    return Err(Model(e))
  }
  let changed : Array[(Int32, Bool)] = []
  for p in plan {
    let was = s.row_hidden(p.0)
    if was != p.1 {
      // 行は、filter_hidden_rows とフィルターの範囲（set_auto_filter が確かめた）か、上で確かめた rows が決めたので、シートの中
      s.set_row_hidden(p.0, p.0, p.1) |> ignore
      changed.push((p.0, was))
    }
  }
  changed.sort_by((a, b) => a.0.compare(b.0))
  // 読み直す行: 隠れを変えた行と、前と新しいフィルターの範囲（見え方の種類が変わりうる）
  let spans : Array[(Int32, Int32)] = changed.map(p => (p.0, p.0))
  if old != filter {
    for f in [old, filter] {
      if f.bind(af => af.body_rows()) is Some(span) {
        spans.push(span)
      }
    }
  }
  // 行ごとに式を探すと、行の数だけ全部の式をなめるので、囲む 1 つの範囲で探す（余分に計算し直す式は値が変わらない）
  let seeds = match spans {
    [] => []
    _ => {
      let first = spans.fold(init=spans[0].0, (m, p) => @cmp.minimum(m, p.0))
      let last = spans.fold(init=spans[0].1, (m, p) => @cmp.maximum(m, p.1))
      self.row_readers(name, first, last)
    }
  }
  Ok((self.recalc_from(seeds, [], with_volatile=false), changed))
}

///|
/// 行の見え方を読む式のうち、シート name の行 first から last を読むもの。評価で決まる参照をまだ覚えていない式も入れる。
fn Calc::row_readers(
  self : Calc,
  name : String,
  first : Int32,
  last : Int32,
) -> Array[CellKey] {
  let rows : @core.Range = {
    start: { row: first, col: 0, },
    end: { row: last, col: @core.MAX_COLS - 1, },
  }
  let touches = (refs : Array[(String, @core.Range)]) => {
    refs.iter().any(p => p.0 == name && p.1.overlaps(rows))
  }
  let out = []
  for key, f in self.formulas {
    guard f.reads_rows else { continue }
    let reads = touches(f.precedents) ||
      (match f.dynamic {
        NoDynamic => false
        Unevaluated => true
        Evaluated(refs) => touches(refs)
      })
    if reads {
      out.push(key)
    }
  }
  out
}

///|
/// 行の見え方。条件のあるオートフィルター（シートのか表の）の範囲で隠れた行は、フィルターで隠れた行とみなす
/// （決まりは core の Sheet::filtered_row）。シートが無ければ見える行。
fn Calc::row_visibility(
  self : Calc,
  sheet : String,
  row : Int32,
) -> @formula.RowVisibility {
  guard self.canonical(sheet) is Some(name) &&
    self.sheets.get(name) is Some(s) &&
    s.row_info(row) is Some({ hidden: true, .. }) else {
    return Shown
  }
  if s.filtered_row(row) {
    Filtered
  } else {
    Hidden
  }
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

///|
/// key が配列数式かこぼれる式の持ち主なら、その範囲。
fn Calc::span_of(self : Calc, key : CellKey) -> ArraySpan? {
  match self.formulas.get(key) {
    Some({ shape: Spans(a), .. }) => Some(a)
    _ => None
  }
}

///|
/// at のセルが、こぼれる式がこぼした値のセル（持ち主でない、範囲の中のセル）か。人の書き込みの前の中身は、
/// こぼした値でなく空として扱う（元に戻すで値を書き戻すと、範囲を塞いでしまうため）。
pub fn Calc::is_spilled(
  self : Calc,
  sheet : String,
  at : @core.CellRef,
) -> Bool {
  guard self.canonical(sheet) is Some(name) else { return false }
  self.arrays
  .iter()
  .any(a => {
    a.is_spill() && a.sheet == name && a.owner.at != at && a.range.contains(at)
  })
}

///|
/// こぼれる式の範囲を変える。持ち主のセルの式の種類（Spill の範囲）も同じに直す。
fn Calc::set_spill_range(
  self : Calc,
  a : ArraySpan,
  range : @core.Range,
) -> Unit {
  a.range = range
  self.graph_cycles.touch(a.owner)
  guard self.sheets.get(a.sheet) is Some(s) &&
    s.get(a.owner.at) is Some({ formula: Some(f), .. } as c) &&
    f.kind != Spill(range) else {
    return
  }
  s.set(a.owner.at, c.with_formula(Some({ ..f, kind: Spill(range), })))
  |> ignore
}

///|
/// ブックの全部の式を計算し直す。
pub fn Calc::recalc_all(self : Calc) -> Report {
  let dirty : @hashset.HashSet[CellKey] = @hashset.HashSet([])
  for entry in self.formulas {
    dirty.insert(entry.0)
  }
  self.run(dirty, self.skipped.keys().collect())
}

///|
/// 保存された値を信じ、保存された値の無い式（ほかの道具で書いたファイルで起きる）と、Excel が揮発性とする関数
/// （TODAY、NOW、OFFSET、INDIRECT など。@formula.Expr::is_excel_volatile）を使う式とその下流だけを計算する。
/// ブックを開いたときに、recalc_all の代わりに使う。ほかの保存された値のある式は値を変えない。
/// 評価で決まる参照（OFFSET など）は、保存された値の上で式を評価して範囲だけを覚え、値は書かない。
/// こうすると、後の set_cell は、書いたセルの下流だけを計算する（まだ評価していない式を毎回計算しない）。
/// changed は計算で値の入ったセル（配列数式は範囲のセルも）。
pub fn Calc::recalc_missing(self : Calc) -> Report {
  let reader = self.read_only()
  for entry in self.formulas {
    let (key, fc) = entry
    guard fc.dynamic is Unevaluated else { continue }
    let found = []
    let env = reader.env(key, self.dynamic_sink(found))
    match fc.shape {
      Single => @formula.eval_value(expr_of(key, fc), env) |> ignore
      Spans(_) => @formula.evaluate(expr_of(key, fc), env, array=true) |> ignore
    }
    self.remember_dynamic(key, fc, found)
  }
  // Excel が揮発性とする関数を使う式は、Excel と同じく下流ごと計算し直す。値の無い式はその式だけを計算し、
  // 下流の保存された値は残す
  // FIXME: 計算できない式そのものが揮発性の関数を使うときは、stale に入らない（SkippedCell が関数の名前を持たない）
  let volatile_keys = self.formulas
    .iter()
    .filter(e => e.1.excel_volatile)
    .map(e => e.0)
    .collect()
  let missing = self.formulas
    .keys()
    .filter(k => self.stored(k) is Empty)
    .collect()
  let missing_skipped = self.skipped
    .keys()
    .filter(k => self.stored(k) is Empty)
    .collect()
  // 保存された値のある循環も見つける。依存のグラフで決まるので、式を評価しない（保存された値を変えない）
  for comp in self.graph_cycles().comps.values() {
    for k in comp {
      self.circular.insert(k)
    }
  }
  let report = self.recalc_from(
    volatile_keys,
    [],
    with_volatile=false,
    only=(missing, missing_skipped),
  )
  // 開いたときに見つけた循環は、計算しなかった式のものも知らせる
  { ..report, circular: self.circular(), }
}

///|
/// roots からたどれる依存のグラフで、循環に入る計算する式。式を評価しない。
/// グラフの辺は、式が値を読む参照（FormulaCell::value_precedents。OFFSET の基準や ROW の引数のように位置だけを使う参照は入らない）と、
/// 覚えている評価で決まった参照（OFFSET などの前の評価の範囲）。IF の通らない枝の参照も辺にする
/// （評価で読んだセルで決めると、SUM が引数のエラーで止まるように、読む先が値と計算の順で変わり、
/// 同じブックでも開き方で循環が変わる）。
/// FIXME: INDEX が切り出したセルは評価で決まるが、依存として覚えない。INDEX だけでできた循環は、計算の中で
/// 自分に戻ってきたときだけ見つかり（Pass::compute）、開いたときの保存された値の循環は見つからない
fn Calc::cycles_from(
  self : Calc,
  roots : Array[CellKey],
) -> Array[Array[CellKey]] {
  cycles(roots, k => {
    // 1 つのセルを読む式は、表の列や列全体を読む式で数千になることがあるので、重なりを集合で除く
    let out : Array[CellKey] = []
    let seen : @hashset.HashSet[CellKey] = @hashset.HashSet([])
    self.value_dependents(k, d => {
      if !seen.contains(d) {
        seen.insert(d)
        out.push(d)
      }
    })
    out
  })
}

///|
/// 式のセル k の値を読む式。each_dependent から、位置だけを使う参照で k を指す式を除く。
fn Calc::value_dependents(
  self : Calc,
  k : CellKey,
  f : (CellKey) -> Unit,
) -> Unit {
  let r = match self.span_of(k) {
    Some(a) => a.range
    None => { start: k.at, end: k.at, }
  }
  for i = r.start.row; i <= r.end.row; i = i + 1 {
    for j = r.start.col; j <= r.end.col; j = j + 1 {
      let at : @core.CellRef = { row: i, col: j, }
      let key = { sheet: k.sheet, at, }
      dependents_in(self.index, key, d => {
        if self.formulas.get(d) is Some(fc) &&
          fc.value_precedents().any(p => p.0 == k.sheet && p.1.contains(at)) {
          f(d)
        }
      })
      dependents_in(self.dynamic_index, key, d => {
        if self.formulas.contains(d) {
          f(d)
        }
      })
    }
  }
}

///|
/// nodes から next でたどるグラフの、循環に入る強連結成分。Tarjan を明示のスタックで回し、
/// 2 つ以上の節の成分と、自分へ辺のある節を返す。たどれた節の成分は、たどり始めの節によらず全部正しい。
fn cycles(
  nodes : Array[CellKey],
  next : (CellKey) -> Array[CellKey],
) -> Array[Array[CellKey]] {
  let index : Map[CellKey, Int32] = Map([])
  let low : Map[CellKey, Int32] = Map([])
  let on_stack : @hashset.HashSet[CellKey] = @hashset.HashSet([])
  let stack : Array[CellKey] = []
  let out : Array[Array[CellKey]] = []
  let mut counter = 0
  for root in nodes {
    if index.contains(root) {
      continue
    }
    let work : Array[(CellKey, Array[CellKey], Int32)] = []
    let visit = (k : CellKey) => {
      index[k] = counter
      low[k] = counter
      counter += 1
      stack.push(k)
      on_stack.insert(k)
      work.push((k, next(k), 0))
    }
    visit(root)
    while work.last() is Some((k, succ, i)) {
      if i < succ.length() {
        work[work.length() - 1] = (k, succ, i + 1)
        let d = succ[i]
        if !index.contains(d) {
          visit(d)
        } else if on_stack.contains(d) {
          low[k] = @cmp.minimum(low[k], index[d])
        }
        continue
      }
      work.pop() |> ignore
      if work.last() is Some((parent, _, _)) {
        low[parent] = @cmp.minimum(low[parent], low[k])
      }
      if low[k] != index[k] {
        continue
      }
      let component = []
      while stack.pop() is Some(m) {
        on_stack.remove(m)
        component.push(m)
        if m == k {
          break
        }
      }
      if component.length() > 1 || succ.contains(k) {
        out.push(component)
      }
    }
  }
  out
}

///|
/// 評価で作った範囲を found に集める口。シート名はブックの綴りに直し、同じ範囲は 1 度だけ入れる。
fn Calc::dynamic_sink(
  self : Calc,
  found : Array[(String, @core.Range)],
) -> (String, @core.Range) -> Unit {
  (sheet, r) => {
    if self.canonical(sheet) is Some(name) && !found.contains((name, r)) {
      found.push((name, r))
    }
  }
}

///|
/// セルを書き、そのセルから下流の式と、揮発性の式とその下流を計算し直す。
/// 評価で決まる参照を持つ式は、前の評価で作った範囲を読む式として下流に入る。まだ評価していなければ揮発性と同じに扱う。
pub fn Calc::set_cell(
  self : Calc,
  sheet : String,
  at : @core.CellRef,
  cell : @core.Cell,
) -> Result[Report, CalcError] {
  defer self.lent.clear()
  guard self.canonical(sheet) is Some(name) && self.sheets.get(name) is Some(s) else {
    return Err(NoSheet(sheet))
  }
  let key = { sheet: name, at, }
  // Excel と同じく、配列数式の範囲の一部だけは書き換えさせない（こぼれる式は書かせる）。持ち主（左上）のセルを書くと、配列数式ごと置き換える
  if self.arrays.search_by(a => {
      !a.is_spill() && a.sheet == name && a.range.contains(at) && a.owner != key
    })
    is Some(i) {
    return Err(PartOfArray(self.arrays[i].owner))
  }
  // こぼれる式をこぼれる式で置き換えるときは、前の範囲を引き継ぐ。前にこぼした値は、新しい結果で上書きするか
  // 計算が空にする（残したセルを塞ぐセルと見ない。同じ値になったセルを changed に載せない）
  let old_span = self.span_of(key)
  let cell = match (old_span, cell.formula) {
    (Some({ kind: Spill, range, .. }), Some({ kind: Spill(_), .. } as f)) =>
      cell.with_formula(Some({ ..f, kind: Spill(range), }))
    _ => cell
  }
  // 表の見出しのセルは、列の名前と同じ文字にする。文字が変わるなら列の名前を変え、名指す式の綴りも直す。
  // 断るならセルを書かない
  let (cell, rename) = match s.write_table_header(at, cell) {
    Ok(p) => p
    Err(e) => return Err(Model(e))
  }
  let renamed = match rename {
    Some(r) =>
      match
        self.book.rename_table_column(
          r.table,
          r.from,
          r.to,
          @formula.column_rewrite(
            r.table,
            r.from,
            Some(r.to),
            read=self.reader(),
          ),
        ) {
        Ok(cells) => cells.map(p => { sheet: p.0, at: p.1, })
        Err(e) => return Err(Model(e))
      }
    None => []
  }
  if s.set(at, cell) is Err(e) {
    return Err(Model(e))
  }
  // 綴りの変わった式（条件付き書式と入力規則と名前の式も）を読み直す。列の名前の変更はまれなので、依存を作り直す。
  // 指す先は変わらないが、書き換えたセルも計算し直す（読み直した式で値が変わらないことを確かめる）
  if rename is Some(_) {
    self.build()
  }
  // 置き換えた配列数式かこぼれる式が値を配っていた、持ち主の外のセルを空にする。新しい配列数式が配るセルは、
  // 計算で上書きするので残す（同じ値になったセルを changed に載せないため）
  let cleared : Array[(CellKey, @core.Value)] = []
  let next_range = match cell.formula {
    Some({ kind: Array(nr) | Spill(nr), .. }) => Some(nr)
    _ => None
  }
  if self.span_of(key) is Some(a) {
    clear_span(s, a, k => next_range is Some(nr) && nr.contains(k), cleared)
  }
  // こぼれた範囲のセルを書いた。Excel と同じく、こぼした値を先に消して範囲を持ち主だけにし、持ち主を計算し直す
  // （書いた中身が塞ぐので #SPILL! になる）。こぼした範囲の外の、こぼしたい範囲のセルは recalc_from が見る
  let owners : Array[CellKey] = []
  for a in self.arrays {
    if a.is_spill() && a.sheet == name && a.owner != key && a.range.contains(at) {
      owners.push(a.owner)
      clear_span(s, a, k => k == at, cleared)
      self.set_spill_range(a, { start: a.owner.at, end: a.owner.at, })
    }
  }
  let edges_before = self.graph_edges(key)
  self.unindex(key)
  self.arrays.retain(a => a.owner != key)
  self.formulas.remove(key)
  self.skipped.remove(key)
  // 計算する式なら recalc_from が計算して決め直す。値と計算できない式は計算しないので、ここで外す
  self.circular.remove(key)
  // 書いた中身は書き手の値。式なら recalc_from が計算して値を変えたときに印を付け直す
  self.computed.remove(key)
  self.touch_extent(name, at)
  for k in cleared {
    self.touch_extent(name, k.0.at)
  }
  if cell.formula is Some(f) {
    self.register(key, f)
  }
  // 値を値で書き直すか、同じ参照の式に書き直したなら、循環は変わらない
  if self.graph_edges(key) != edges_before {
    self.graph_cycles.touch(key)
  }
  // こぼれる式を、評価しない式（読めない式、実装していない関数）で置き換えた。範囲を引き継いだが配る式が無いので、
  // 前にこぼした値を空にし、式の範囲を持ち主だけに戻す
  if old_span is Some({ kind: Spill, .. } as a) &&
    self.span_of(key) is None &&
    s.get(at) is Some({ formula: Some({ kind: Spill(_), .. } as f), .. } as c) {
    clear_span(s, a, _ => false, cleared)
    s.set(
      at,
      c.with_formula(Some({ ..f, kind: Spill({ start: at, end: at, }), })),
    )
    |> ignore
  }
  let report = self.recalc_from(
    [key, ..owners, ..renamed],
    cleared.map(c => c.0),
  )
  Ok(self.with_cleared(report, cleared))
}

///|
/// key のセルが依存のグラフ（Calc::cycles_from）に持つ辺を決めるもの。値を読む参照、こぼれる範囲、評価で決まった参照
/// （まだ評価していなければ None）。計算する式でなければ None。書き込みの前後で比べ、変わったときだけ GraphCycles に知らせる。
fn Calc::graph_edges(
  self : Calc,
  key : CellKey,
) -> (Array[(String, @core.Range)], @core.Range?, Array[(String, @core.Range)]?)? {
  guard self.formulas.get(key) is Some(fc) else { return None }
  let range = match fc.shape {
    Spans(a) => Some(a.range)
    Single => None
  }
  let dynamic = match fc.dynamic {
    NoDynamic => Some([])
    Unevaluated => None
    Evaluated(found) => Some(found)
  }
  Some((fc.value_precedents().collect(), range, dynamic))
}

///|
/// 計算の前に空にしたセル（cleared。前の値と組）を、知らせの changed に入れる。計算が前と同じ値に戻したセルは外す。
fn Calc::with_cleared(
  self : Calc,
  report : Report,
  cleared : Array[(CellKey, @core.Value)],
) -> Report {
  if cleared.length() == 0 {
    return report
  }
  let changed : @hashset.HashSet[CellKey] = @hashset.HashSet(report.changed)
  for c in cleared {
    if self.stored(c.0) == c.1 {
      changed.remove(c.0)
    } else {
      changed.insert(c.0)
    }
  }
  let out = changed.iter().collect()
  out.sort_by_key(self.rank())
  { ..report, changed: out, }
}

///|
/// 配列数式かこぼれる式の範囲の、持ち主と keep のほかのセルの値を空にし、空にしたセルを cleared に足す。
fn clear_span(
  s : @core.Sheet,
  a : ArraySpan,
  keep : (@core.CellRef) -> Bool,
  cleared : Array[(CellKey, @core.Value)],
) -> Unit {
  let r = a.range
  for i = r.start.row; i <= r.end.row; i = i + 1 {
    for j = r.start.col; j <= r.end.col; j = j + 1 {
      let k = { sheet: a.sheet, at: { row: i, col: j, }, }
      if k == a.owner || keep(k.at) {
        continue
      }
      if s.get(k.at) is Some(c) && c.value != Empty {
        s.set(k.at, c.with_value(Empty)) |> ignore
        cleared.push((k, c.value))
      }
    }
  }
}

///|
/// seeds の式と、seeds と changed_values（式でなく値が変わったセル）の下流を計算し直す。
/// with_volatile なら、揮発性の関数と、評価で決まる参照をまだ覚えていない式も計算する。
/// only の式（計算できる式と、計算できない式）は、下流をたどらずにその式だけを計算する（stale に入れる）。
fn Calc::recalc_from(
  self : Calc,
  seeds : Array[CellKey],
  changed_values : Array[CellKey],
  changed_ranges~ : Array[(String, @core.Range)] = [],
  with_volatile~ : Bool = true,
  only~ : (Array[CellKey], Array[CellKey]) = ([], []),
) -> Report {
  let (dirty, stale) = self.downstream(
    seeds, changed_values, changed_ranges, with_volatile,
  )
  // 下流をたどった後に足す（先に dirty に入れると、mark がその先をたどらない）
  for k in only.0 {
    dirty.insert(k)
  }
  for k in only.1 {
    stale.insert(k)
  }
  self.run(dirty, stale.iter().collect())
}

///|
/// recalc_from の、計算し直す式（dirty）と、下流にある計算できない式（stale）。
fn Calc::downstream(
  self : Calc,
  seeds : Array[CellKey],
  changed_values : Array[CellKey],
  changed_ranges : Array[(String, @core.Range)],
  with_volatile : Bool,
) -> (@hashset.HashSet[CellKey], @hashset.HashSet[CellKey]) {
  let dirty : @hashset.HashSet[CellKey] = @hashset.HashSet([])
  // 下流にある計算できない式。値は変えないので、その先の計算できる式は計算し直さない（後でたどるだけ）
  let stale : @hashset.HashSet[CellKey] = @hashset.HashSet([])
  let queue : Array[CellKey] = []
  fn mark(k : CellKey) {
    if self.formulas.contains(k) {
      if !dirty.contains(k) {
        dirty.insert(k)
        queue.push(k)
      }
    } else if self.skipped.contains(k) {
      stale.insert(k)
    }
  }
  for k in seeds {
    mark(k)
  }
  if with_volatile {
    for entry in self.formulas {
      if entry.1.is_volatile || entry.1.dynamic is Unevaluated {
        mark(entry.0)
      }
    }
  }
  // 読む先の分からない計算できない式は、何かが変われば下流とみなす
  if with_volatile || seeds.length() > 0 || changed_values.length() > 0 {
    for entry in self.skipped {
      if entry.1.reads is Anything {
        mark(entry.0)
      }
    }
  }
  // 値を読む式は、書いたセルが式でなくても下流になる
  // mark は何度呼んでも同じなので、下流の印を付ける間は 1 つのたどりにする
  let walk = self.walk()
  for k in seeds {
    self.dependents_of(k, mark, walk~)
  }
  for k in changed_values {
    self.dependents_of(k, mark, walk~)
  }
  // こぼしたい範囲の、こぼした範囲の外のセルが変わった。塞いだか空けたかもしれないので、持ち主を計算し直す。
  // #SPILL! の持ち主は、want を知らないことがある（ブックから読んだか、行の編集で作り直した）。そのときは、
  // 持ち主から右下のセルが変われば計算し直す（範囲が変わったときの同じ決め方は Calc::spills_over）
  for k in [..seeds, ..changed_values] {
    for a in self.arrays {
      if a.is_spill() &&
        a.sheet == k.sheet &&
        k != a.owner &&
        !a.range.contains(k.at) &&
        (
          a.want.contains(k.at) ||
          (
            self.stored(a.owner) is Error(Spill) &&
            k.at.row >= a.owner.at.row &&
            k.at.col >= a.owner.at.col
          )
        ) {
        mark(a.owner)
      }
    }
  }
  for r in changed_ranges {
    dependents_in_range(self.index, r.0, r.1, mark, walk~)
    dependents_in_range(self.dynamic_index, r.0, r.1, mark, walk~)
  }
  while queue.pop() is Some(k) {
    self.each_dependent(k, mark, walk~)
  }
  // 計算できない式の先にある、計算できない式を探す。間の計算できる式は、値が変わらないので dirty に入れない
  let through : @hashset.HashSet[CellKey] = @hashset.HashSet([])
  let trail = stale.iter().collect()
  // 2 度目に開いた組の式は、どれも stale か through に入った後なので、何もしない
  let walk = self.walk()
  while trail.pop() is Some(k) {
    self.each_dependent(k, walk~, d => {
      if self.skipped.contains(d) {
        if !stale.contains(d) {
          stale.insert(d)
          trail.push(d)
        }
      } else if self.formulas.contains(d) &&
        !dirty.contains(d) &&
        !through.contains(d) {
        through.insert(d)
        trail.push(d)
      }
    })
  }
  (dirty, stale)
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
  /// こぼれる式の範囲が変わって、値が入ったか空になったセル。読む式は、この計算の後でもう一度計算する
  resized : @hashset.HashSet[CellKey]
  /// 完全一致の検索の索引（@formula.Env の column_index）。シート（ブックの綴り）ごとに、探す列か行の範囲と組で持つ。
  /// 範囲のセルの値が変わったら、Pass::write が捨てる。計算の外ではセルの値が変わるので、Pass の間だけ持つ
  indexes : Map[String, Array[(@core.Range, @formula.ColumnIndex)]]
}

///|
/// dirty の式を、シートの順と行の順に計算する。前のセルを読む式が多いので、この順にすると
/// 読む先がたいてい計算済みで、たどる深さが浅くなる。
fn Calc::run(
  self : Calc,
  dirty : @hashset.HashSet[CellKey],
  stale : Array[CellKey],
) -> Report {
  // 計算した式。循環のセルの控えを、この式の分だけ差し替える
  let computed = dirty.iter().collect()
  // 循環の式は、計算しても値を書かない。計算の前の依存のグラフ（評価で決まる参照は前の評価の範囲）で決める。
  // dirty は下流をたどって集めたので、dirty から依存のグラフでたどれる循環は dirty の中にある
  let in_cycles = (keys : Array[CellKey]) => {
    let g = self.graph_cycles()
    let out : @hashset.HashSet[CellKey] = @hashset.HashSet([])
    for k in keys {
      if g.contains(k) {
        out.insert(k)
      }
    }
    out
  }
  let mut known = in_cycles(computed)
  let mut report : Report? = None
  let mut dirty = dirty
  let mut stale = stale
  let mut resized : Array[CellKey] = []
  let mut rounds = 0
  let mut owners : @hashset.HashSet[CellKey] = @hashset.HashSet([])
  while true {
    let (first, more) = self.run_once(dirty, stale, known)
    report = Some(
      match report {
        Some(r) => merge_reports(r, first)
        None => first
      },
    )
    resized = more
    // こぼれる式の範囲が変わったら、値が入ったか空になったセルを読む式を計算し直す。
    // 範囲が互いに押し合う式が止まらないときのために、回数を限る
    while resized.length() > 0 && rounds < spill_rounds {
      let (d, s) = self.downstream([], resized, [], false)
      if d.length() == 0 && s.length() == 0 {
        break
      }
      computed.append(d.iter().collect())
      let (next, more) = self.run_once(d, s.iter().collect(), known)
      report = report.map(r => merge_reports(r, next))
      resized = more
      rounds += 1
    }
    // 評価で決まる参照が変わったので、循環を依存のグラフで決め直す。
    // 計算の前に循環と見て値を書かなかったが、もう循環でない式（OFFSET の範囲が外れた）は、下流ごと計算し直す。
    // 逆に計算の中で循環になった式は、値を書いた後なので、そのまま残す（Excel の「前回の計算値」）
    owners = in_cycles(computed)
    // 依存のグラフに載らない読み方（INDEX が切り出したセル）でできた循環は、計算の中で見つけたものを足す
    for k in report.unwrap().circular {
      owners.insert(k)
    }
    let released = known.iter().filter(k => !owners.contains(k)).collect()
    if released.is_empty() || rounds >= spill_rounds {
      break
    }
    let (d, s) = self.downstream(released, [], [], false)
    computed.append(d.iter().collect())
    dirty = d
    stale = s.iter().collect()
    known = owners
    rounds += 1
  }
  let mut report = report.unwrap()
  // 限りに達しても範囲が決まらない。その範囲のこぼれる式の持ち主を、循環参照として知らせる（値は最後の計算のまま）
  for k in resized {
    for a in self.arrays {
      if a.is_spill() && a.sheet == k.sheet && a.want.contains(k.at) {
        owners.insert(a.owner)
      }
    }
  }
  let rank = self.rank()
  report = { ..report, circular: owners.iter().collect(), }
  report.circular.sort_by_key(rank)
  if rounds > 0 {
    report.changed.sort_by_key(rank)
    report.stale.sort_by_key(e => rank(e.0))
  }
  for k in computed {
    self.circular.remove(k)
  }
  for k in report.circular {
    self.circular.insert(k)
  }
  report
}

///|
/// ブックで今、循環参照になっている式のセル。シートの順、行、列の順。
/// Report.circular はその計算で見つけたものだけだが、こちらは前の計算で見つけて、まだ壊れていないものも含む。
/// 循環の決め方は Calc::cycles_from。
pub fn Calc::circular(self : Calc) -> Array[CellKey] {
  let out = self.circular.iter().collect()
  out.sort_by_key(self.rank())
  out
}

///|
/// このCalcが計算して値を変えたセルか（Calc::computed_cells の一つか）。sheet はブックの綴りでも、大文字と小文字が違ってもよい。
pub fn Calc::computed(self : Calc, sheet : String, at : @core.CellRef) -> Bool {
  match self.canonical(sheet) {
    Some(name) => self.computed.contains({ sheet: name, at, })
    None => false
  }
}

///|
/// このCalcが作られてから計算して値を変えたセル（Calc::new の後の recalc_missing で埋めた値、書き込みの下流など）。シートの順、行、列の順。
/// 値が空になったセルも含みうる。
pub fn Calc::computed_cells(self : Calc) -> Array[CellKey] {
  let out = self.computed.iter().collect()
  out.sort_by_key(self.rank())
  out
}

///|
/// 前のCalcが計算したセルの印を引き継ぐ。シートの編集でCalcを作り直すときに、編集の後の名前と番地にした
/// computed_cells を渡す。無いシートのセルは捨てる。
pub fn Calc::keep_computed(self : Calc, keys : Array[CellKey]) -> Unit {
  for k in keys {
    if self.canonical(k.sheet) is Some(name) {
      self.computed.insert({ sheet: name, at: k.at, })
    }
  }
}

///|
/// セルの番地につく控え（循環のセルと、計算したセルの印）を、編集の後の番地に移す。moved が None を返したセルは外す。
fn Calc::shift_marks(self : Calc, moved : (CellKey) -> CellKey?) -> Unit {
  for set in [self.circular, self.computed] {
    let next = set.iter().filter_map(moved).collect()
    set.clear()
    for k in next {
      set.insert(k)
    }
  }
}

///|
/// こぼれる式の範囲が変わった後に、続けて計算する回数の限り。
let spill_rounds : Int32 = 16

///|
/// 知らせのセルの並べ方。シートの順、行、列の順。
fn Calc::rank(self : Calc) -> (CellKey) -> (Int32, Int32, Int32) {
  let sheet_order = self.book.sheets().map(s => s.name())
  k => (sheet_order.search(k.sheet).unwrap_or(0), k.at.row, k.at.col)
}

///|
/// 続けて計算した 2 つの知らせを 1 つにする。skipped はブックの全部なので後の方を使う。
fn merge_reports(a : Report, b : Report) -> Report {
  let union = (x : Array[CellKey], y : Array[CellKey]) => {
    let seen : @hashset.HashSet[CellKey] = @hashset.HashSet(x)
    let out = x.copy()
    for k in y {
      if !seen.contains(k) {
        seen.insert(k)
        out.push(k)
      }
    }
    out
  }
  let seen : @hashset.HashSet[CellKey] = @hashset.HashSet(a.stale.map(e => e.0))
  let stale = a.stale.copy()
  for e in b.stale {
    if !seen.contains(e.0) {
      seen.insert(e.0)
      stale.push(e)
    }
  }
  {
    changed: union(a.changed, b.changed),
    circular: union(a.circular, b.circular),
    skipped: b.skipped,
    stale,
  }
}

///|
/// dirty の式を 1 回計算し、知らせと、こぼれる式の範囲が変わったセルを返す。
fn Calc::run_once(
  self : Calc,
  dirty : @hashset.HashSet[CellKey],
  stale : Array[CellKey],
  known : @hashset.HashSet[CellKey],
) -> (Report, Array[CellKey]) {
  let pass = {
    calc: self,
    dirty,
    marks: Map([]),
    stack: [],
    circular: @hashset.HashSet(known.iter().collect()),
    changed: [],
    resized: @hashset.HashSet([]),
    indexes: Map([]),
  }
  let rank = self.rank()
  let start = dirty.iter().collect()
  start.sort_by_key(rank)
  for k in self.topo_order(start, dirty) {
    pass.compute(k) |> ignore
  }
  pass.changed.sort_by_key(rank)
  // 計算の中で自分に戻ってきた式（Pass::compute が見つけたもの）。計算の前から循環と見ていた式は除く
  let circular = pass.circular.iter().filter(k => !known.contains(k)).collect()
  circular.sort_by_key(rank)
  let skipped = self.skipped.iter().map(e => (e.0, e.1.reason)).collect()
  skipped.sort_by_key(e => rank(e.0))
  let stale = stale.map(k => (k, self.skipped.get(k).unwrap().reason))
  stale.sort_by_key(e => rank(e.0))
  (
    { changed: pass.changed, circular, skipped, stale, },
    pass.resized.iter().collect(),
  )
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
  // 組は、式と、その組を読む式の間の節にする。組を開くのは最初にたどり着いたときの 1 回で、ほかの式からの辺も
  // 同じ節を指すので落ちない（組を飛ばして辺を落とすと、範囲を読む式が鎖より先に並び、js のスタックが溢れた）
  let walk = self.walk()
  fn next_of(node : TopoNode) -> Array[TopoNode] {
    let out = []
    match node {
      Formula(k) =>
        self.each_group(k, g => if g.opened != walk.id { out.push(Readers(g)) })
      Readers(g) =>
        for t in g.targets {
          if dirty.contains(t) {
            out.push(Formula(t))
          }
        }
    }
    out
  }
  // まだ見ていない節なら、見たことにして真を返す
  fn visit(node : TopoNode) -> Bool {
    match node {
      Formula(k) => {
        if seen.contains(k) {
          return false
        }
        seen.insert(k)
      }
      Readers(g) => {
        if g.opened == walk.id {
          return false
        }
        g.opened = walk.id
      }
    }
    true
  }
  for root in start {
    if !visit(Formula(root)) {
      continue
    }
    let stack : Array[(TopoNode, Array[TopoNode], Int32)] = [
      (Formula(root), next_of(Formula(root)), 0),
    ]
    while stack.last() is Some((node, next, i)) {
      if i < next.length() {
        stack[stack.length() - 1] = (node, next, i + 1)
        let d = next[i]
        if visit(d) {
          stack.push((d, next_of(d), 0))
        }
      } else {
        if node is Formula(k) {
          post.push(k)
        }
        stack.pop() |> ignore
      }
    }
  }
  post.rev_in_place()
  post
}

///|
/// topo_order がたどる節。
priv enum TopoNode {
  Formula(CellKey)
  Readers(ReaderGroup)
}

///|
fn Calc::stored(self : Calc, key : CellKey) -> @core.Value {
  match self.sheets.get(key.sheet) {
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
  match self.calc.sheets.get(key.sheet) {
    Some(s) => self.value_in(s, key)
    None => Empty
  }
}

///|
/// key のセルの値。s は key のシート（引き直さないために呼ぶ側が渡す）。
fn Pass::value_in(self : Pass, s : @core.Sheet, key : CellKey) -> @core.Value {
  let cell = s.get(key.at)
  // 計算し直すのは式のセルだけなので、値のセルは dirty を引かずに返す（範囲を読む式で多く通る）
  if cell is Some({ formula: Some(_), .. }) && self.dirty.contains(key) {
    return self.compute(key)
  }
  for a in self.calc.arrays {
    if a.sheet == key.sheet &&
      a.range.contains(key.at) &&
      a.owner != key &&
      self.dirty.contains(a.owner) {
      self.compute(a.owner) |> ignore
      return self.calc.stored(key)
    }
  }
  match cell {
    Some(c) => c.value
    None => Empty
  }
}

///|
/// FIXME: 読む先のセルがまだ計算されていなければ、ここで再帰して計算する。依存のグラフの順（topo_order）で
/// 並べた式はたいてい済んでいるが、評価で決まる参照（OFFSET で下のセルを読む鎖を逆順に置く）は、初めの計算で
/// グラフに載らずにセルの数だけ再帰する。評価の深さの限り（@formula の max_eval_depth）は 1 つの式の中だけを
/// 数えるので効かない。5,000 セルの鎖は native で通り、50,000 セルは確かめていない（2026-12-06）。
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
  let found : Array[(String, @core.Range)] = []
  let env = self.env(key, self.calc.dynamic_sink(found))
  let mut resize : (ArraySpan, SpillPlan)? = None
  // WHY 評価のたびに木を作る: 式ごとに木を持たないため（FormulaShape）。作るのは相対の参照から根までの節だけで、
  // 実際のブックの recalc_all と書き込みの時間は変わらなかった（2026-12-06、open-bench の calc の段）
  let expr = expr_of(key, fc)
  let results : Array[(CellKey, @core.Value)] = match fc.shape {
    Single => [(key, @formula.eval_value(expr, env))]
    Spans({ kind: Fixed, range, .. }) =>
      spread(key.sheet, range, @formula.evaluate(expr, env, array=true), env)
    Spans({ kind: Spill, .. } as a) => {
      let rows = spill_rows(@formula.evaluate(expr, env, array=true), env)
      let plan = spill_plan(
        a.owner.at,
        a.range,
        rows.length(),
        rows[0].length(),
        self.calc.occupied(a.sheet),
        fenced=self.calc.fenced(a.sheet),
      )
      resize = Some((a, plan))
      spill_values(a, plan, rows)
    }
  }
  self.stack.pop() |> ignore
  self.marks[key] = Done
  self.calc.remember_dynamic(key, fc, found)
  // 循環のセルは計算した値を書かない。Excel は反復計算が無効のとき「0 か前回の計算値」を出す
  // （Microsoft の "Remove or allow a circular reference"）。前の値の無いセル（打ったばかりの式）は 0 にする
  if self.circular.contains(key) {
    if self.calc.stored(key) is Empty {
      self.write(key, Number(0.0))
    }
    return self.calc.stored(key)
  }
  for e in results {
    self.write(e.0, e.1)
  }
  if resize is Some((a, plan)) {
    self.resize(a, plan)
  }
  results[0].1
}

///|
/// こぼれる式の範囲の決め方（spill_plan の結果）。
priv struct SpillPlan {
  /// こぼす範囲。塞がれていれば持ち主だけ
  range : @core.Range
  /// 結果の大きさの範囲。シートの端を越えれば持ち主だけ
  want : @core.Range
  /// 塞がれているか、シートの端を越える。持ち主を #SPILL! にする
  blocked : Bool
}

///|
/// こぼれる式の範囲を、結果の大きさ（h×w）で決め直す。ブックを読まない。
/// 結果の大きさの範囲の、持ち主のほかのセルが、前の範囲（old）の外にあって occupied（値か式がある）なら、塞がれている。
/// シートの端を越えても塞がれている扱い。結果が 2 つ以上のセルで、結果の大きさの範囲（持ち主を含む）に fenced（結合か
/// ファイルの表の範囲に入る）セルがあっても塞がれている（Calc::fenced）。
/// FIXME: 2 つのこぼれる式が、同じ空のセルへ同時にこぼすときは、先に計算した方が取る。Excel の決め方は確かめていない
fn spill_plan(
  owner : @core.CellRef,
  old : @core.Range,
  h : Int32,
  w : Int32,
  occupied : (@core.CellRef) -> Bool,
  fenced~ : (@core.CellRef) -> Bool = _ => false,
) -> SpillPlan {
  let only : @core.Range = { start: owner, end: owner, }
  if owner.row + h > @core.MAX_ROWS || owner.col + w > @core.MAX_COLS {
    return { range: only, want: only, blocked: true, }
  }
  let want : @core.Range = {
    start: owner,
    end: { row: owner.row + h - 1, col: owner.col + w - 1, },
  }
  for i = want.start.row; i <= want.end.row; i = i + 1 {
    for j = want.start.col; j <= want.end.col; j = j + 1 {
      let at : @core.CellRef = { row: i, col: j, }
      if (at != owner && !old.contains(at) && occupied(at)) ||
        (want.start != want.end && fenced(at)) {
        return { range: only, want, blocked: true, }
      }
    }
  }
  { range: want, want, blocked: false, }
}

///|
/// シートのセルが、こぼれる式の範囲に入れないか。Microsoft の "How to correct a #SPILL! error" による。
/// - 結合の範囲: "Spilled array formulas cannot spill into merged cells."。持ち主のセル自身が結合に入る場合は文書に無く、同じに扱う
/// - ファイルの表の範囲: "Spilled array formulas aren't supported in Excel tables."（表の中の持ち主）。
///   表の外の式が表の範囲へこぼれる場合は文書に無く、同じに扱う。こぼれた値が表の見出しのセルを書き換えると、
///   見出しの文字と表の列の名前が食い違う（Calc::set_cell の Sheet::write_table_header を通らない）ため
/// FIXME: 表の外の式が表の範囲へこぼれるときに、Excel が #SPILL! にするかは確かめていない
fn Calc::fenced(self : Calc, sheet : String) -> (@core.CellRef) -> Bool {
  let s = self.sheets.get(sheet)
  let merges = s.map(s => s.merges()).unwrap_or([])
  let tables = s.map(s => s.tables()).unwrap_or([])
  at => {
    merges.iter().any(m => m.contains(at)) ||
    tables.iter().any(t => t.range.contains(at))
  }
}

///|
/// シートのセルが、値か式を持つか（こぼす先を塞ぐか）。
fn Calc::occupied(self : Calc, sheet : String) -> (@core.CellRef) -> Bool {
  let s = self.sheets.get(sheet)
  at => {
    s.bind(s => s.get(at)) is Some(c) &&
    (c.formula is Some(_) || c.value != Empty)
  }
}

///|
/// 決めた範囲に書く値。持ち主が先で、前の範囲で新しい範囲の外のセルは Empty。
/// 塞がれていれば持ち主だけを #SPILL! にする。結果の空のセルは 0 にする（配列数式と同じ）。
fn spill_values(
  a : ArraySpan,
  plan : SpillPlan,
  rows : Array[Array[@core.Value]],
) -> Array[(CellKey, @core.Value)] {
  let owner = a.owner.at
  let range = plan.range
  let values = []
  for i = range.start.row; i <= range.end.row; i = i + 1 {
    for j = range.start.col; j <= range.end.col; j = j + 1 {
      let x : @core.Value = if plan.blocked {
        Error(Spill)
      } else {
        match rows[i - owner.row][j - owner.col] {
          Empty => Number(0.0)
          x => x
        }
      }
      values.push(({ sheet: a.sheet, at: { row: i, col: j, }, }, x))
    }
  }
  let old = a.range
  for i = old.start.row; i <= old.end.row; i = i + 1 {
    for j = old.start.col; j <= old.end.col; j = j + 1 {
      let at : @core.CellRef = { row: i, col: j, }
      if !range.contains(at) {
        values.push(({ sheet: a.sheet, at, }, Empty))
      }
    }
  }
  values
}

///|
/// こぼれる式の結果の並び。範囲の参照は、使っている範囲で切ってから読む（`=A:A` で 1,048,576 行を読まない）。
/// FIXME: 列全体の参照は、Excel は列の全部をこぼす。使っている範囲で切ると、下の空のセルの 0 がこぼれない
fn spill_rows(
  v : @formula.Val,
  env : @formula.Env,
) -> Array[Array[@core.Value]] {
  match v {
    Arr(rows) if rows.length() > 0 && rows[0].length() > 0 => rows
    Arr(_) => [[Error(Calc)]]
    Scalar(x) => [[x]]
    Lambda(_) | Refs(_, _) | Ref3d(_, _) => [[Error(v.unvalued_error())]]
    Ref(s, rr) => {
      let (last_row, last_col) = match (env.sheet_extent)(s) {
        Some(e) =>
          (
            @cmp.maximum(rr.start.row, @cmp.minimum(rr.end.row, e.rows - 1)),
            @cmp.maximum(rr.start.col, @cmp.minimum(rr.end.col, e.cols - 1)),
          )
        None => (rr.start.row, rr.start.col)
      }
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
}

///|
/// こぼれる式の範囲を書き戻す。範囲が変わったら、値が入ったか空になったセルを resized に足す。
fn Pass::resize(self : Pass, a : ArraySpan, plan : SpillPlan) -> Unit {
  a.want = plan.want
  if a.range == plan.range {
    return
  }
  let old = a.range
  self.calc.set_spill_range(a, plan.range)
  for r in [old, plan.range] {
    for i = r.start.row; i <= r.end.row; i = i + 1 {
      for j = r.start.col; j <= r.end.col; j = j + 1 {
        let k = { sheet: a.sheet, at: { row: i, col: j, }, }
        if k != a.owner {
          self.resized.insert(k)
        }
      }
    }
  }
}

///|
/// 値を書き、変わっていれば changed に載せる。配列数式の範囲のように、まだセルが無ければ作る。
fn Pass::write(self : Pass, key : CellKey, v : @core.Value) -> Unit {
  if self.calc.stored(key) == v {
    return
  }
  guard self.calc.sheets.get(key.sheet) is Some(s) else { return }
  let cell = match s.get(key.at) {
    Some(c) => c.with_value(v)
    None => {
      // 使っている範囲が広がるかもしれないので、控えた大きさを捨てる
      self.calc.extents.remove(key.sheet)
      @core.Cell::new(v)
    }
  }
  s.set(key.at, cell) |> ignore
  self.changed.push(key)
  self.calc.computed.insert(key)
  if self.indexes.get(key.sheet) is Some(list) {
    list.retain(e => !e.0.contains(key.at))
  }
}

///|
/// 完全一致の検索の索引を控えから返す。無ければ build で作って控える。
fn Pass::column_index(
  self : Pass,
  sheet : String,
  range : @core.Range,
  build : () -> @formula.ColumnIndex,
) -> @formula.ColumnIndex {
  guard self.calc.canonical(sheet) is Some(name) else { return build() }
  let list = match self.indexes.get(name) {
    Some(l) => l
    None => {
      let l = []
      self.indexes[name] = l
      l
    }
  }
  if list.search_by(e => e.0 == range) is Some(i) {
    return list[i].1
  }
  // 作る間に読んだセルの計算が Pass::write を通るので、控えに入れるのは作った後
  let ix = build()
  list.push((range, ix))
  ix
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
    Lambda(_) | Refs(_, _) | Ref3d(_, _) => [[Error(v.unvalued_error())]]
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
/// key のセルで式を評価する口。評価で作った参照は dynamic_ref に知らせる。
fn Pass::env(
  self : Pass,
  key : CellKey,
  dynamic_ref : (String, @core.Range) -> Unit,
) -> @formula.Env {
  let calc = self.calc
  let own = calc.sheets.get(key.sheet)
  {
    sheet: key.sheet,
    cell: key.at,
    today: calc.today,
    now: calc.now,
    date_system: calc.book.date_system(),
    get_cell: (sheet, at) => {
      // シートを書かない参照は、式のシートの名前（env の sheet）がそのまま来る
      if physical_equal(sheet, key.sheet) && own is Some(s) {
        return self.value_in(s, { sheet: key.sheet, at, })
      }
      match calc.canonical(sheet) {
        Some(name) => self.value_of({ sheet: name, at, })
        None => Empty
      }
    },
    sheet_extent: sheet => calc.extent(sheet),
    number_format: (sheet, at) => calc.number_format(sheet, at),
    external: n => calc.book.external(n),
    defined_name: (sheet, name) => {
      match sheet {
        None => calc.defined_name(key.sheet, name)
        Some(s) => calc.canonical(s).bind(s => calc.defined_name(s, name))
      }
    },
    dynamic_ref,
    spill_range: (sheet, at) => self.spill_range(sheet, at),
    row_visibility: (sheet, row) => calc.row_visibility(sheet, row),
    cell_formula: (sheet, at) => calc.formula_expr(sheet, at),
    cell_phonetic: (sheet, at) => {
      calc
      .canonical(sheet)
      .bind(name => calc.book.sheet(name))
      .bind(s => s.get(at))
      .bind(c => c.phonetic)
    },
    sheet_names: () => calc.book.sheets().map(s => s.name()),
    table: (name, at) => calc.book.table_for(name, key.sheet, at),
    column_index: if calc.column_indexes.val {
      Some((sheet, range, build) => self.column_index(sheet, range, build))
    } else {
      None
    },
  }
}

///|
/// こぼれた範囲の参照（`A1#`）の範囲。持ち主がこの計算でまだ計算されていなければ、先に計算する
/// （範囲は計算で決まるため）。塞がれた（#SPILL! の）持ち主と、こぼれる式でないセルは None。
fn Pass::spill_range(
  self : Pass,
  sheet : String,
  at : @core.CellRef,
) -> @core.Range? {
  guard self.calc.canonical(sheet) is Some(name) else { return None }
  let key = { sheet: name, at, }
  guard self.calc.span_of(key) is Some(a) && a.is_spill() else { return None }
  let v = if self.dirty.contains(key) {
    self.compute(key)
  } else {
    self.calc.stored(key)
  }
  if v is Error(Spill) {
    None
  } else {
    Some(a.range)
  }
}

///|
/// at のセルを書いた後に、控えたシートの大きさを捨てるか決める。Sheet::set はセルを消さないので、
/// 大きさは外に書いたときだけ広がり、縮まない。それ以外は、シートの全部のセルをなめ直さないように
/// 控えを残す（列全体の参照は大きさで切るので、控えは正確でなければならない）。
fn Calc::touch_extent(self : Calc, sheet : String, at : @core.CellRef) -> Unit {
  if self.extents.get(sheet) is Some(Some(e)) &&
    at.row < e.rows &&
    at.col < e.cols {
    return
  }
  self.extents.remove(sheet)
}

///|
fn Calc::extent(self : Calc, sheet : String) -> @formula.Extent? {
  guard self.canonical(sheet) is Some(name) else { return None }
  if self.extents.get(name) is Some(e) {
    return e
  }
  let e : @formula.Extent? = match self.sheets.get(name) {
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
  self.book.styles.num_fmt_of(self.style_at(sheet, at))
}

///|
/// セルの表示の形式の番号（numFmtId）。0 は標準。
fn Calc::num_fmt_id_at(
  self : Calc,
  sheet : String,
  at : @core.CellRef,
) -> Int32 {
  match self.book.styles.cell_formats.get(self.style_at(sheet, at)) {
    Some(f) => f.num_fmt_id
    None => 0
  }
}

///|
/// セルの書式の番号（cellXfs の位置）。
fn Calc::style_at(self : Calc, sheet : String, at : @core.CellRef) -> Int32 {
  // セルが無ければ書式の番号 0（cellXfs の最初の xf）を使う
  match self.canonical(sheet) {
    Some(name) =>
      match self.sheets.get(name) {
        Some(s) =>
          match s.get(at) {
            Some(c) => c.style
            None => 0
          }
        None => 0
      }
    None => 0
  }
}

///|
/// 行の挿入か削除（@core.LineEdit）を当て、依存を作り直し、要る式だけを計算し直す。
/// 計算し直すのは、参照がずれて綴りの変わった式、位置で値の変わる式（ROW() のような）が動いたもの、
/// 動いたか消えたセルの位置を読む式（`SUM(A:A)` のように綴りの変わらない式も）、綴りの変わった名前を使う式
/// （Calc::name_readers）と、それらの下流。
/// 依存を作り直すので、評価で決まる参照（OFFSET など）を持つ式と揮発性の関数は、読む先をまだ覚えていない式として
/// 編集のたびに全部計算し直す。ほかの式は今の値を残す。
/// 書き戻せない編集（表のあるシートなど）は通るので、受ける口（サーバー）は先に src/xlsx の Book::check_line_edit で確かめる。
/// 削除なら、元に戻すための控え（Calc::undo_delete に渡す）も返す。挿入では None。
pub fn Calc::edit_lines(
  self : Calc,
  sheet : String,
  edit : @core.LineEdit,
) -> Result[(Report, @core.DeletedLines?), CalcError] {
  defer self.lent.clear()
  guard self.canonical(sheet) is Some(name) else { return Err(NoSheet(sheet)) }
  // 表の列を消すなら、消える列を名指す式が無いかを先に確かめる
  if self.book.check_column_deletes(name, edit, (t, c) => {
      @formula.column_rewrite(t, c, None, read=self.reader())
    })
    is Err(e) {
    return Err(Model(e))
  }
  let mut deleted = None
  self
  .after_line_edit(name, edit, () => {
    let shift = @formula.formula_shift(read=self.reader())
    let (report, d) = match
      self.book.delete_lines(
        name,
        edit,
        @formula.line_edit_rewrite(name, edit, read=self.reader()),
        shift~,
      ) {
      Ok(r) => r
      Err(e) => return Err(e)
    }
    deleted = d
    // 表に足したデータの行の計算列に式を書く。build の前なので依存に入り、書き換わった式として計算し直す
    match self.book.fill_calculated_rows(name, edit, shift) {
      Ok(cells) => {
        for at in cells {
          report.rewritten.push((name, at))
        }
        Ok(report)
      }
      Err(e) => Err(e)
    }
  })
  .map(r => (r, deleted))
}

///|
/// 行か列の削除を元に戻す（Workbook::undo_delete）。返すのは、計算し直した結果と、書き戻さなかった部分
/// （削除の後にほかで変わったもの）。削除の後に番地のずれる編集があったら呼ばない（呼ぶ側が版で止める）。
pub fn Calc::undo_delete(
  self : Calc,
  deleted : @core.DeletedLines,
) -> Result[(Report, Array[@core.NotRestored]), CalcError] {
  defer self.lent.clear()
  guard self.canonical(deleted.sheet()) is Some(name) else {
    return Err(NoSheet(deleted.sheet()))
  }
  let edit = deleted.restoring_edit()
  let mut skipped = []
  self
  .after_line_edit(name, edit, () => {
    self.book
    .undo_delete(
      deleted,
      @formula.line_edit_rewrite(name, edit, read=self.reader()),
      shift=@formula.formula_shift(read=self.reader()),
    )
    .map(r => {
      skipped = r.1
      r.0
    })
  })
  .map(r => (r, skipped))
}

///|
/// 行か列の編集（apply で当てる）の前後の、こぼれる式の片付け、依存の作り直し、計算し直し。
fn Calc::after_line_edit(
  self : Calc,
  name : String,
  edit : @core.LineEdit,
  apply : () -> Result[@core.LineEditReport, @core.ModelError],
) -> Result[Report, CalcError] {
  // 持ち主が消えるこぼれる式。こぼした値が残るので、編集の後に空にする（編集の後の番地で控える）。
  // 範囲の中を編集したこぼれる式は、core が範囲をずらして式が書き換わる（rewritten）ので、持ち主を計算し直して範囲を決め直す
  let orphaned : Array[@core.Range] = []
  for a in self.arrays {
    if a.is_spill() &&
      a.sheet == name &&
      edit.cell(a.owner.at) is None &&
      edit.range(a.range) is Some(r) {
      orphaned.push(r)
    }
  }
  let names_before = self.book.defined_names()
  let edited = match apply() {
    Ok(r) => r
    Err(e) => return Err(Model(e))
  }
  // FIXME: 実際のブック（式 6040、1 行の挿入、計 約 110ms。2026-12-06 に測った内訳）で、build（依存の作り直し）が約 4 割、
  // 書き換わった式を全部計算し直す recalc_from が約 3 割（式を読む回数は控え exprs で 1 回にした）。直すなら、
  // build は依存を作り直さず、持っている Expr と逆引きのキーを編集に合わせてずらす。計算し直しは、書き換わった式のうち
  // 範囲の大きさが変わった式、#REF! になった式、位置で値の変わる式（depends_on_position）だけにする（平行に動いただけの式は
  // 同じセルを読むので値が変わらない）。calc の作りを変える危うさに見合わないので、PM と確認して今はやらない
  let cleared : Array[(CellKey, @core.Value)] = []
  if self.sheets.get(name) is Some(s) {
    for r in orphaned {
      for i = r.start.row; i <= r.end.row; i = i + 1 {
        for j = r.start.col; j <= r.end.col; j = j + 1 {
          let at : @core.CellRef = { row: i, col: j, }
          if s.get(at) is Some({ formula: None, value: v, .. } as cell) &&
            v != Empty {
            s.set(at, cell.with_value(Empty)) |> ignore
            cleared.push(({ sheet: name, at, }, v))
          }
        }
      }
    }
  }
  self.build()
  // 循環のセルと計算したセルの控えを、編集の後の番地に移す。消えたセルは外す。式が変わったセルは下の計算が決め直す
  self.shift_marks(k => {
    if k.sheet != name {
      return Some(k)
    }
    edit.cell(k.at).map(at => { sheet: name, at, })
  })
  let seeds : Array[CellKey] = edited.rewritten.map(p => {
    sheet: p.0,
    at: p.1,
  })
  for p in edited.moved {
    let key = { sheet: p.0, at: p.1, }
    if self.formulas.get(key) is Some(f) &&
      expr_of(key, f).depends_on_position() {
      seeds.push(key)
    }
  }
  for key in self.name_readers(names_before) {
    if !seeds.contains(key) {
      seeds.push(key)
    }
  }
  let report = self.recalc_from(
    seeds,
    cleared.map(c => c.0),
    changed_ranges=edited.shifted,
  )
  Ok(self.with_cleared(report, cleared))
}

///|
/// 開いたときに recalc_missing で計算する式があるか。保存された値の無い式か、Excel が揮発性とする関数を使いそうな式
/// （定義された名前の中も）があれば true。false なら、依存のグラフを作らずに保存された値をそのまま使ってよい。
/// 関数は綴りで粗く見るので、TODAY や OFFSET を含む名前やシート名で true になっても、計算の手間が増えるだけで値は変わらない。
pub fn needs_recalc_on_open(book : @core.Workbook) -> Bool {
  book
  .sheets()
  .iter()
  .any(s => {
    s
    .content_cells()
    .any(p => {
      match p.1 {
        { formula: Some(_), value: Empty, .. } => true
        { formula: Some(f), .. } => @formula.text_may_be_excel_volatile(f.text)
        _ => false
      }
    })
  }) ||
  book
  .defined_names()
  .iter()
  .any(d => @formula.text_may_be_excel_volatile(d.formula))
}
