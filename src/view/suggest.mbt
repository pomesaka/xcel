///|
/// xcel check の提案。壊れてはいないが、たぶん間違いか、読みにくいもの。終了コードは変えない（read_failed は見ない）。
/// 規則の登録は check_rule.mbt、設計は docs/design/book-lint-and-fit.md。
/// WHY warnings に混ぜない: warnings は開いたときに読めなかった部品の文で、エージェントが規則で絞れない。
/// WHY 終了コードを変えない: 提案は間違いと限らない（わざと 1 行だけ式を変えた表もある）。CI が check の終了コードで止まる。

///|
/// 1 件の提案。規則を足すときは構成子を足し、rule と to_json の網羅の match に書く。
#derive(Eq, Debug)
pub(all) enum Suggestion {
  /// 上と下（か左と右）の式が同じ形なのに、このセルだけ違う。expected は上（か左）の式をこのセルへずらした式
  InconsistentFormula(
    sheet~ : String,
    at~ : @core.CellRef,
    expected~ : String,
    formula~ : String,
  )
  /// 集計の式の範囲の端のすぐ外に、数のセルがある。adjacent はそのセル
  OmitsAdjacent(
    sheet~ : String,
    at~ : @core.CellRef,
    formula~ : String,
    adjacent~ : @core.Range,
  )
  MergedCells(SheetHits)
  /// 手で隠した行と列。count は行と列の数、lines は続いた隠れの名前（xcel read の hidden_rows と同じ `5:9`、`12`、`B:D`）で、
  /// 行を先、列を後に最初の 5 つ
  HiddenLines(sheet~ : String, count~ : Int32, lines~ : Array[String])
  DefaultSheetName(sheet~ : String)
  EmptySheet(sheet~ : String)
  /// 列の中の、打ち直せば数になる文字（set と同じ読み方）のセル。書き出したデータでは列ごと当たるので、列で 1 件
  NumberAsText(ColumnHits)
  /// 列の中の、先頭か末尾に空白のある文字のセル
  PaddingSpaces(ColumnHits)
  LeadingDecimalPoint(ColumnHits)
  MissingThousandsSeparator(ColumnHits)
  NumberInTextColumn(ColumnHits)
  UnitInCell(ColumnHits, unit~ : String)
  ItalicOrUnderline(SheetHits)
  /// 下線の無いリンクのセル
  UnstyledLink(SheetHits)
  HeavyBorders(SheetHits)
  LowContrast(SheetHits)
  /// 文字のある列の幅（width）が上限（limit。全角 max_col_chars 字の幅）を超える。どちらも文字の幅が単位
  ColumnTooWide(sheet~ : String, col~ : Int32, width~ : Double, limit~ : Double)
  /// 折り返すセルを lines 行に描く
  TooManyLines(sheet~ : String, at~ : @core.CellRef, lines~ : Int32)
  /// 書かれた高さ（height）と中身の高さ（fit）がずれる。どちらもポイントで、None は既定の高さ
  RowHeightOff(sheet~ : String, row~ : Int32, height~ : Double?, fit~ : Double?)
  TextClipped(sheet~ : String, at~ : @core.CellRef)
  /// 行 row の、下に揃ったセル。count はセルの数、samples は横に続いたセルの最初の 5 つの範囲
  WrapBottomAligned(
    sheet~ : String,
    row~ : Int32,
    count~ : Int32,
    samples~ : Array[@core.Range],
  )
  /// 行 row と次の行の両方に、表を閉じる下の線がある。count はセルの数、samples は行 row の横に続いたセルの最初の 5 つの範囲
  DoubledBottomBorder(
    sheet~ : String,
    row~ : Int32,
    count~ : Int32,
    samples~ : Array[@core.Range],
  )
}

///|
/// シートの単位の提案の中身。count は当たったセル（か行と列）の数、samples は最初の 5 つの範囲。
#derive(Eq, Debug)
pub(all) struct SheetHits {
  sheet : String
  count : Int32
  samples : Array[@core.Range]
}

///|
/// 列の単位の提案の中身。count はその列で当たったセルの数、samples は続いたセルをまとめた最初の 5 つの範囲。
#derive(Eq, Debug)
pub(all) struct ColumnHits {
  sheet : String
  col : Int32
  count : Int32
  samples : Array[@core.Range]
}

///|
/// 提案の規則。
pub fn Suggestion::rule(self : Suggestion) -> CheckRule {
  match self {
    InconsistentFormula(..) => InconsistentFormula
    OmitsAdjacent(..) => OmitsAdjacent
    MergedCells(_) => MergedCells
    HiddenLines(..) => HiddenLines
    DefaultSheetName(..) => DefaultSheetName
    EmptySheet(..) => EmptySheet
    NumberAsText(_) => NumberAsText
    PaddingSpaces(_) => PaddingSpaces
    LeadingDecimalPoint(_) => LeadingDecimalPoint
    MissingThousandsSeparator(_) => MissingThousandsSeparator
    NumberInTextColumn(_) => NumberInTextColumn
    UnitInCell(_, ..) => UnitInCell
    ItalicOrUnderline(_) => ItalicOrUnderline
    UnstyledLink(_) => UnstyledLink
    HeavyBorders(_) => HeavyBorders
    LowContrast(_) => LowContrast
    ColumnTooWide(..) => ColumnTooWide
    TooManyLines(..) => TooManyLines
    RowHeightOff(..) => RowHeightOff
    TextClipped(..) => TextClipped
    WrapBottomAligned(..) => WrapBottomAligned
    DoubledBottomBorder(..) => DoubledBottomBorder
  }
}

///|
/// シートの中の並びの位置（行、列）。シートの単位は頭、列の単位はその次で列の順、セルは番地、行の単位はその行のセルの前。
fn Suggestion::position(self : Suggestion) -> (Int32, Int32) {
  match self {
    InconsistentFormula(at~, ..)
    | OmitsAdjacent(at~, ..)
    | TooManyLines(at~, ..)
    | TextClipped(at~, ..) => (at.row, at.col)
    RowHeightOff(row~, ..)
    | WrapBottomAligned(row~, ..)
    | DoubledBottomBorder(row~, ..) => (row, -1)
    ColumnTooWide(col~, ..) => (-1, col)
    NumberAsText(h)
    | PaddingSpaces(h)
    | LeadingDecimalPoint(h)
    | MissingThousandsSeparator(h)
    | NumberInTextColumn(h)
    | UnitInCell(h, ..) => (-1, h.col)
    MergedCells(_)
    | HiddenLines(..)
    | DefaultSheetName(..)
    | EmptySheet(..)
    | ItalicOrUnderline(_)
    | UnstyledLink(_)
    | HeavyBorders(_)
    | LowContrast(_) => (-2, 0)
  }
}

///|
/// 返事の 1 件。`{"rule", "sheet", "at", "fix", …}`。式は read の formula と同じく `=` を付けない。
/// シートの単位は `{"rule", "sheet", "count", "samples", "fix"}`、列の単位は `"at": "C:C"` に count と samples を付ける。
pub fn Suggestion::to_json(self : Suggestion) -> Json {
  let spec = self.rule().spec()
  let o : Map[String, Json] = { "rule": Json::string(spec.name) }
  match self {
    InconsistentFormula(sheet~, at~, expected~, formula~) => {
      o["sheet"] = Json::string(sheet)
      o["at"] = Json::string(at.to_a1())
      o["expected"] = Json::string(expected)
      o["formula"] = Json::string(formula)
    }
    OmitsAdjacent(sheet~, at~, formula~, adjacent~) => {
      o["sheet"] = Json::string(sheet)
      o["at"] = Json::string(at.to_a1())
      o["formula"] = Json::string(formula)
      o["adjacent"] = Json::string(adjacent.to_a1())
    }
    MergedCells(h)
    | ItalicOrUnderline(h)
    | UnstyledLink(h)
    | HeavyBorders(h)
    | LowContrast(h) => h.put_json(o)
    HiddenLines(sheet~, count~, lines~) => {
      o["sheet"] = Json::string(sheet)
      o["count"] = Json::number(count.to_double())
      o["samples"] = Json::array(lines.map(Json::string))
    }
    // 数えるものが無いので count は 1、samples は空（シートの単位の形をそろえ、エージェントが単位で読み分けられる）
    DefaultSheetName(sheet~) | EmptySheet(sheet~) =>
      { sheet, count: 1, samples: [], }.put_json(o)
    NumberAsText(h)
    | PaddingSpaces(h)
    | LeadingDecimalPoint(h)
    | MissingThousandsSeparator(h)
    | NumberInTextColumn(h) => h.put_json(o)
    UnitInCell(h, unit~) => {
      h.put_json(o)
      o["unit"] = Json::string(unit)
    }
    ColumnTooWide(sheet~, col~, width~, limit~) => {
      o["sheet"] = Json::string(sheet)
      o["at"] = Json::string(FixAt::Col(col).to_a1())
      o["width"] = Json::number(width)
      o["limit"] = Json::number(limit)
    }
    TooManyLines(sheet~, at~, lines~) => {
      o["sheet"] = Json::string(sheet)
      o["at"] = Json::string(at.to_a1())
      o["lines"] = Json::number(lines.to_double())
      o["note"] = Json::string(
        "文を短くするか、補足の列か外の資料へ移す",
      )
    }
    RowHeightOff(sheet~, row~, height~, fit~) => {
      let size = (h : Double?) => {
        match h {
          Some(v) => Json::number(v)
          None => Json::null()
        }
      }
      o["sheet"] = Json::string(sheet)
      o["at"] = Json::string(FixAt::Row(row).to_a1())
      o["height"] = size(height)
      o["fit"] = size(fit)
    }
    TextClipped(sheet~, at~) => {
      o["sheet"] = Json::string(sheet)
      o["at"] = Json::string(at.to_a1())
    }
    WrapBottomAligned(sheet~, row~, count~, samples~)
    | DoubledBottomBorder(sheet~, row~, count~, samples~) => {
      o["sheet"] = Json::string(sheet)
      o["at"] = Json::string(FixAt::Row(row).to_a1())
      o["count"] = Json::number(count.to_double())
      o["samples"] = Json::array(samples.map(r => Json::string(r.to_a1())))
    }
  }
  o["fix"] = Json::string(spec.fix.name())
  Json::object(o)
}

///|
/// 提案の並びと、規則ごとの件数。
#derive(Eq, Debug)
pub(all) struct Suggestions {
  /// シートの順、行、列、規則の順。1 つの規則で CheckOptions の limit 件まで
  found : Array[Suggestion]
  /// 当てた規則ごとの、上限で切る前の件数。0 件の規則も入る
  summary : Array[(CheckRule, Int32)]
  /// どれかの規則が上限で切られた
  truncated : Bool
}

///|
/// 返事の "suggestions"、"summary"、"suggestions_truncated" を o に入れる。
fn Suggestions::put_json(self : Suggestions, o : Map[String, Json]) -> Unit {
  o["suggestions"] = Json::array(self.found.map(s => s.to_json()))
  o["summary"] = Json::object(
    Map::from_array(
      self.summary.map(p => (p.0.spec().name, Json::number(p.1.to_double()))),
    ),
  )
  o["suggestions_truncated"] = Json::boolean(self.truncated)
}

///|
/// ブックの提案。純粋で、ブックを変えない。hyperlinks はシートの名前から、ハイパーリンクの部品の（範囲, 行き先）
/// （xlsx の Book::hyperlinks。部品はモデルに入らないので、読む側が渡す）。unstyled-link が使う。
pub fn suggestions(
  book : @core.Workbook,
  options : CheckOptions,
  hyperlinks~ : (String) -> Array[(@core.Range, String)],
) -> Suggestions {
  let rules = options.selected()
  let all : Array[Suggestion] = []
  for sheet in book.sheets() {
    let found : Array[Suggestion] = []
    if rules.contains(CheckRule::InconsistentFormula) {
      found.append(inconsistent_formulas(sheet))
    }
    if rules.contains(CheckRule::OmitsAdjacent) {
      found.append(omits_adjacent(book, sheet))
    }
    found.append(
      sheet_suggestions(book, sheet, rules, hyperlinks(sheet.name())),
    )
    found.append(
      layout_suggestions(book, sheet, rules, options.limits, estimate_px),
    )
    // 行、列、規則の順（シートの単位と列の単位は頭）
    found.sort_by_key(s => {
      let (row, col) = s.position()
      (row, col, s.rule().rank())
    })
    all.append(found)
  }
  let counts : Map[String, Int32] = Map([])
  let found = []
  let mut truncated = false
  for s in all {
    let name = s.rule().spec().name
    let n = counts.get(name).unwrap_or(0) + 1
    counts[name] = n
    if n <= options.limit {
      found.push(s)
    } else {
      truncated = true
    }
  }
  {
    found,
    summary: rules.map(r => (r, counts.get(r.spec().name).unwrap_or(0))),
    truncated,
  }
}

///|
/// 普通の式（配列数式とこぼれる式でない）。
fn normal_formula(sheet : @core.Sheet, at : @core.CellRef) -> String? {
  if at.row < 0 ||
    at.col < 0 ||
    at.row >= @core.MAX_ROWS ||
    at.col >= @core.MAX_COLS {
    return None
  }
  match sheet.get(at) {
    Some({ formula: Some({ text, kind: Normal, }), .. }) => Some(text)
    _ => None
  }
}

///|
/// xlsx の表の計算列（calculatedColumnFormula）のデータのセル。
/// WHY 外す: 計算列と違う式は、Excel では別の規則（表の計算列と矛盾する式）で、ここで同じ形と比べると二重に出る。
fn calculated_cells(sheet : @core.Sheet) -> Array[@core.Range] {
  let out = []
  for t in sheet.tables() {
    let first = t.range.start.row + t.header_rows
    let last = t.range.end.row - t.totals_rows
    for i, c in t.columns {
      if c.calculated is Some(_) && first <= last {
        let col = t.range.start.col + i
        out.push(@core.Range::{
          start: @core.CellRef::{ row: first, col, },
          end: @core.CellRef::{ row: last, col, },
        })
      }
    }
  }
  out
}

///|
/// 規則 1（inconsistent-formula）。上の式を下へずらした式（@formula.shift_formula。Excel が式を写すのと同じく、
/// `$` の無い参照をずらす。ほかのシートの参照もずらす）が下の式と同じなのに、上の式をこのセルへずらした式がこのセルの
/// 式と違えば出す。縦で当たらなければ横（左と右）を見る。上、下、このセルのどれも普通の式（配列数式とこぼれる式でない）。
/// 端のセル（片側しか比べられない）は出さない。Excel も両側が一致するときだけ知らせる。
/// WHY diff の relative_formula で比べない: あれは行の挿入でずれない、ほかのシートの参照をずらさずに比べるので、
/// `T!A1`、`T!A2`、`T!A3` と写した列を違う形と見る
fn inconsistent_formulas(sheet : @core.Sheet) -> Array[Suggestion] {
  let name = sheet.name()
  let skip = calculated_cells(sheet)
  // 綴りは、構文木から書き直した形にそろえる（空白や小文字の違いを同じと見る。diff と同じ written_spelling）
  let canonical = written_spelling
  let out = []
  for p in sheet.content_cells() {
    let (at, _) = p
    guard normal_formula(sheet, at) is Some(mine) else { continue }
    if skip.iter().any(r => r.contains(at)) {
      continue
    }
    let pairs : Array[(@core.CellRef, @core.CellRef)] = [
      ({ row: at.row - 1, col: at.col, }, { row: at.row + 1, col: at.col, }),
      ({ row: at.row, col: at.col - 1, }, { row: at.row, col: at.col + 1, }),
    ]
    for pair in pairs {
      let (a, b) = pair
      guard normal_formula(sheet, a) is Some(fa) &&
        normal_formula(sheet, b) is Some(fb) else {
        continue
      }
      // ずらせない（読めない式か、ずらすとシートの外に出る）なら出さない。expected の無い提案は直し方が分からない
      let (to_b, expected) = (
        @formula.shift_formula(fa, a, b),
        @formula.shift_formula(fa, a, at),
      ) catch {
        _ => continue
      }
      // セルの参照も名前も無い式（`=1+2` と `=2-1`）は、写しても形が変わらず、並びに型が無い（コーパスの 2 冊で
      // 当たった）。名前だけの式（`=Rate*2`）は、名前が参照の代わりなので比べる
      if refers(fa) && to_b == canonical(fb) && expected != canonical(mine) {
        out.push(
          Suggestion::InconsistentFormula(
            sheet=name,
            at~,
            expected~,
            formula=mine,
          ),
        )
        break
      }
    }
  }
  out
}

///|
/// 規則 2（omits-adjacent）。集計の関数のまとめる値の引数に、同じシートの 1 列か 1 行で 2 セル以上の書かれた範囲が
/// ちょうど 1 つある式で、範囲の端のすぐ外の 1 セルが数（数の値か、数を返した式）なら出す。
/// 範囲のほかに、評価するまで指す先の決まらない参照（名前、範囲の和、OFFSET など）がある呼び出しは見ない。そちらが
/// 隣のセルを含んでいるかもしれない。
/// 出さない: 外のセルが文字（見出し）、空、エラー、真偽値、日付（`2024/4/1` の見出しの行）。外のセルの式が集計の関数を呼ぶ（小計の段）。
/// 外のセルを同じ式のほかの参照が含む（`SUM(F60:F64)-SUM(F65:F70)`）。動く窓の集計（sliding）。
/// 外のセルの式がこの式のセルを読む（入れると循環になる）。外のセルがこの式のセル自身のときは、集計を呼ぶので小計と同じに外れる。
fn omits_adjacent(
  book : @core.Workbook,
  sheet : @core.Sheet,
) -> Array[Suggestion] {
  let name = sheet.name()
  let out = []
  for p in sheet.content_cells() {
    let (at, cell) = p
    guard cell.formula is Some({ text, kind: Normal, }) else { continue }
    let expr = @formula.parse(text) catch { _ => continue }
    // 同じ式のほかの参照が含むセルは、入れ忘れでない（`SUM(F60:F64)-SUM(F65:F70)` の F65）
    let read = expr.references().filter(u => on_sheet(u.sheet, name))
    let found = []
    for args in expr.aggregated_args() {
      if args.contains(Unresolved) {
        continue
      }
      let ranges = args.filter_map(a => {
        if a is Range(r) {
          Some(r)
        } else {
          None
        }
      })
      guard ranges is [r] && on_sheet(r.sheet, name) else { continue }
      if sliding(sheet, at, text, r.range) {
        continue
      }
      // 上と下の両方が数でも 1 件（下か右を先に見る）。集計の行は範囲の下に置くことが多く、同じ式に同じ規則が
      // 2 件並ぶと、summary の件数が式の数と食い違う
      for c in outside_cells(r.range) {
        if omitted(book, sheet, c, at) &&
          !read.iter().any(u => u.range.contains(c)) &&
          !found.contains(c) {
          found.push(c)
          break
        }
      }
    }
    for c in found {
      out.push(
        Suggestion::OmitsAdjacent(sheet=name, at~, formula=text, adjacent={
          start: c,
          end: c,
        }),
      )
    }
  }
  out
}

///|
/// 式がセルの参照か名前を持つか。読めない式は持たないと見る。
fn refers(text : String) -> Bool {
  let expr = @formula.parse(text) catch { _ => return false }
  !expr.references().is_empty() || !expr.defined_names().is_empty()
}

///|
/// at の式が、範囲の向きに隣のセルの式を写したもので、写すと範囲 r が動くか（動く窓の集計。B1 が `SUM(A1:A3)`、
/// B2 が `SUM(A2:A4)`）。動く窓は、外のセルを足さないのが決まりの集計なので、並びの端の式も含めて見ない
/// （コーパスの 2 冊で 36 件当たった）。隣の式が同じ r を持てば、写しても r は動いていない（`SUM($A$1:$A$2)*C5`）。
fn sliding(
  sheet : @core.Sheet,
  at : @core.CellRef,
  mine : String,
  r : @core.Range,
) -> Bool {
  let neighbors : Array[@core.CellRef] = if r.start.col == r.end.col {
    [{ row: at.row - 1, col: at.col, }, { row: at.row + 1, col: at.col, }]
  } else {
    [{ row: at.row, col: at.col - 1, }, { row: at.row, col: at.col + 1, }]
  }
  let me = written_spelling(mine)
  neighbors
  .iter()
  .any(n => {
    guard normal_formula(sheet, n) is Some(f) else { return false }
    let moved = @formula.shift_formula(f, n, at) catch { _ => return false }
    let theirs = @formula.parse(f) catch { _ => return false }
    moved == me && !theirs.references().iter().any(u => u.range == r)
  })
}

///|
/// 1 列か 1 行で 2 セル以上の範囲の、端のすぐ外のセル（縦なら下と上、横なら右と左）。ほかの形の範囲は空。
fn outside_cells(r : @core.Range) -> Array[@core.CellRef] {
  let s = r.start
  let e = r.end
  let tall = s.col == e.col && e.row > s.row
  let wide = s.row == e.row && e.col > s.col
  let cells = if tall {
    [
      @core.CellRef::{ row: e.row + 1, col: s.col, },
      @core.CellRef::{ row: s.row - 1, col: s.col, },
    ]
  } else if wide {
    [
      @core.CellRef::{ row: s.row, col: e.col + 1, },
      @core.CellRef::{ row: s.row, col: s.col - 1, },
    ]
  } else {
    []
  }
  cells.filter(c => {
    c.row >= 0 && c.col >= 0 && c.row < @core.MAX_ROWS && c.col < @core.MAX_COLS
  })
}

///|
/// c が、at の集計が入れ忘れた数のセルか。
fn omitted(
  book : @core.Workbook,
  sheet : @core.Sheet,
  c : @core.CellRef,
  at : @core.CellRef,
) -> Bool {
  guard sheet.get(c) is Some({ value: Number(_), formula, .. }) else {
    return false
  }
  // 日付は数で持つが、範囲の上の見出し（月の初めの日付の行）によくあり、足す値でない
  if cell_view(book, sheet, c).bind(v => v.date) is Some(_) {
    return false
  }
  match formula {
    None => true
    Some({ text, .. }) => {
      let expr = @formula.parse(text) catch { _ => return false }
      let subtotal = expr
        .function_names()
        .iter()
        .any(n => @formula.aggregates_from(n) is Some(_))
      let reads_at = expr
        .references()
        .iter()
        .any(u => on_sheet(u.sheet, sheet.name()) && u.range.contains(at))
      !subtotal && !reads_at
    }
  }
}

///|
/// 参照が、名前が name のシートを指すか。シート名は大文字と小文字を区別しない（Excel と同じ）。3D 参照は外す。
fn on_sheet(r : @formula.RefSheet, name : String) -> Bool {
  match r {
    Here => true
    Named(s) => @core.same_name(s, name)
    Span(_) => false
  }
}
