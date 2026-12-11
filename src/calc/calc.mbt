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
  /// 編集としての結合を、範囲の中の中身か、配列数式かこぼれる式が塞ぐ（@core.Sheet::merge_blocker）
  MergeBlocked(@core.MergeBlock)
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
  /// シートの並びの位置を読む関数（SHEET、SHEETS）を、式か使う名前の中に含むか。シートを並べ替えたときに計算し直す
  reads_sheet_order : Bool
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
/// ブックの再計算。式を読み、依存の逆引きを持ち、変えたセルから下流だけを計算し直す。
/// 計算した値は、ブックのセルの value に書く。
///
/// 依存は、式に書かれた参照と、OFFSET のように評価で決まった参照の範囲（前の評価の結果）から読む。
/// INDIRECT のように読む先が引数の値の外で決まる関数は、揮発性として毎回計算する。
pub struct Calc {
  priv book : @core.Workbook
  /// セルの書き込み口。セルと式、隠れ、フィルターの書き込みと番地のずれる編集は、これを通す（Calc::new が取る）
  priv writer : @core.CellWriter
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
/// 式を読み、依存の逆引きを作る。まだ計算しない。today は TODAY() が返すシリアル値、
/// now は NOW() が返すシリアル値（小数部が時刻）。now を省くと today の 0 時。
pub fn Calc::new(book : @core.Workbook, today~ : Int32, now? : Double) -> Calc {
  let calc = {
    book,
    writer: book.claim_writer(),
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
/// 行か列 first から last（0 から数え、両端を含む）を隠すか見せる。set_hidden_spans の範囲が 1 つのもの。
pub fn Calc::set_hidden(
  self : Calc,
  sheet : String,
  axis : @core.Axis,
  first : Int32,
  last : Int32,
  hidden : Bool,
) -> Result[Report, CalcError] {
  self.set_hidden_spans(sheet, axis, [(first, last)], hidden)
}

///|
/// 行か列の spans（0 から数え、両端を含む）を隠すか見せる。行の隠れを変える唯一の入口
/// （書き込み口の set_row_hidden を直に呼ぶと、行の見え方を読む式が古い値のまま残る）。
/// 先に全部の範囲を確かめ、1 つでもシートの外なら Model(OutOfBounds) で断り、何も変えない。
/// 行のときは、行の見え方を読む式（SUBTOTAL、AGGREGATE）のうち、変えた行を読む式とその下流を、まとめて 1 回計算し直す
/// （範囲が重なって同じ式が seeds に 2 度入っても、recalc_from が 1 度だけ計算する）。
/// 列の隠れは式の値を変えない（SUBTOTAL と AGGREGATE は隠れた列を除かない）ので、計算しない。
pub fn Calc::set_hidden_spans(
  self : Calc,
  sheet : String,
  axis : @core.Axis,
  spans : Array[(Int32, Int32)],
  hidden : Bool,
) -> Result[Report, CalcError] {
  guard self.canonical(sheet) is Some(name) && self.sheets.get(name) is Some(s) else {
    return Err(NoSheet(sheet))
  }
  if self.writer.set_hidden_spans(s, axis, spans, hidden) is Err(e) {
    return Err(Model(e))
  }
  let seeds = match axis {
    Rows => spans.map(sp => self.row_readers(name, sp.0, sp.1)).flatten()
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
  if self.writer.set_auto_filter(s, filter) is Err(e) {
    return Err(Model(e))
  }
  let changed : Array[(Int32, Bool)] = []
  for p in plan {
    let was = s.row_hidden(p.0)
    if was != p.1 {
      // 行は、filter_hidden_rows とフィルターの範囲（set_auto_filter が確かめた）か、上で確かめた rows が決めたので、シートの中
      self.writer.set_row_hidden(s, p.0, p.0, p.1) |> ignore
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
/// シート sheet に結合 range を足す。ブックに入ったシートの結合を足す唯一の入口。
/// こぼれる式は結合へこぼせない（Calc::fenced）ので、結果の大きさの範囲（want）が range に掛かるこぼれる式を計算し直す。
/// 今こぼしている範囲に掛かる結合は MergeBlocked で断るので、計算し直すのは、ほかの理由で #SPILL! の式だけになる。
/// 編集としての結合を範囲の中身か配列数式かこぼれる式が塞げば MergeBlocked で、既にある結合と重なれば
/// Model(OverlappingMerge) で断り、何も変えない（両方なら OverlappingMerge）。開くときの結合は Sheet の下書きで足し、断らない。
pub fn Calc::merge(
  self : Calc,
  sheet : String,
  range : @core.Range,
) -> Result[Report, CalcError] {
  guard self.canonical(sheet) is Some(name) && self.sheets.get(name) is Some(s) else {
    return Err(NoSheet(sheet))
  }
  // 重なりを先に断る（add_merge が確かめる）。塞ぐものを先に断ると、書き手が値を消した後に重なりで断られ、消した値が戻らない
  if self.writer.add_merge(s, range) is Err(e) {
    return Err(Model(e))
  }
  if s.merge_blocker(range) is Some(b) {
    self.writer.remove_merge(s, range)
    return Err(MergeBlocked(b))
  }
  Ok(self.recalc_from(self.spills_over(name, range), []))
}

///|
/// シート sheet の、range に掛かる結合を全部外し、外した結合を足した順に返す。ブックに入ったシートの結合を外す唯一の入口。
/// 外した結合に、結果の大きさの範囲（want）が掛かるこぼれる式を計算し直す（塞がれて #SPILL! だった式がこぼし直す）。
pub fn Calc::unmerge(
  self : Calc,
  sheet : String,
  range : @core.Range,
) -> Result[(Report, Array[@core.Range]), CalcError] {
  guard self.canonical(sheet) is Some(name) && self.sheets.get(name) is Some(s) else {
    return Err(NoSheet(sheet))
  }
  let removed = s.merges().filter(m => m.overlaps(range))
  for m in removed {
    self.writer.remove_merge(s, m)
  }
  let owners : Array[CellKey] = []
  for m in removed {
    owners.append(self.spills_over(name, m))
  }
  Ok((self.recalc_from(owners, []), removed))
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
  let (cell, rename) = match self.writer.write_table_header(s, at, cell) {
    Ok(p) => p
    Err(e) => return Err(Model(e))
  }
  let renamed = match rename {
    Some(r) =>
      match
        self.writer.rename_table_column(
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
  if self.writer.set(s, at, cell) is Err(e) {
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
    clear_span(
      self.writer,
      s,
      a,
      k => next_range is Some(nr) && nr.contains(k),
      cleared,
    )
  }
  // こぼれた範囲のセルを書いた。持ち主を譲らせて（Calc::give_way）計算し直す。こぼした範囲の外の、こぼしたい
  // 範囲のセルは recalc_from が見る
  let owners : Array[CellKey] = []
  for a in self.arrays {
    if a.is_spill() && a.sheet == name && a.owner != key && a.range.contains(at) {
      owners.push(a.owner)
      self.give_way(s, a, k => k == at, cleared)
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
    clear_span(self.writer, s, a, _ => false, cleared)
    self.writer.set(
      s,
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
/// こぼれる式の範囲が変わった後に、続けて計算する回数の限り。
let spill_rounds : Int32 = 16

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
