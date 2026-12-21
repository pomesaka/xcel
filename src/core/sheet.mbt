///|
/// モデルへの指定が矛盾するか、範囲の外を指すときのエラー。
#derive(Eq, Debug)
pub(all) enum ModelError {
  /// セルか範囲が、Excel の行と列の上限の外にある。
  OutOfBounds(String)
  /// 結合の範囲が、すでにある結合と重なる。(足そうとした範囲, 重なった範囲)
  OverlappingMerge(Range, Range)
  /// 列の情報の範囲が、すでにある列の情報と重なる。(足そうとした min, max)
  OverlappingColumns(Int32, Int32)
  /// シートの名前が Excel の決まり（1〜31 文字、`\ / ? * [ ] :` を含まない、`'` で始まらず終わらない）に合わない。
  InvalidSheetName(String)
  /// 同じ名前のシートがある（大文字と小文字は区別しない）。
  DuplicateSheetName(String)
  /// 同じ範囲（ブック全体か同じシート）に、同じ名前の定義がある。
  DuplicateDefinedName(String)
  /// 条件付き書式か入力規則の範囲が空。
  EmptyRanges
  /// ブックにその名前のシートが無い。
  NoSheet(String)
  /// 行の編集が、配列数式の範囲の一部だけを動かす。(式のあるセル, 配列数式の範囲)
  SplitsArray(String, Range)
  /// 範囲の移動か並べ替えかセルの挿入と削除が、結合の一部だけを動かすか上書きする。(シートの名前, 結合の範囲)
  SplitsMerge(String, Range)
  /// セルの挿入と削除が、こぼれる式の範囲の一部だけを動かす。(式のあるセル, こぼれた範囲)
  SplitsSpill(String, Range)
  /// セルの挿入と削除が、オートフィルターの範囲の一部だけを動かす。(シートの名前, フィルターの範囲)
  SplitsFilter(String, Range)
  /// 行の編集で参照をずらす式が読めない。(式のある場所, 式)
  UnreadableFormula(String, String)
  /// 消すと見えるシートが無くなる（最後の 1 枚か、ほかが全部隠れている）。消そうとしたシートの名前
  LastVisibleSheet(String)
  /// シートを移す編集の元の位置が、今のシートの位置と違う（見た後にほかの編集で並びが変わった）。(シートの名前, 編集の元の位置)
  StaleSheetPosition(String, Int32)
  /// シートを移す先の位置が、並びの外（0 から シートの数 - 1 まで）
  SheetPositionOutOfRange(Int32)
  /// 入力規則の範囲が、ほかの入力規則と重なる（Excel は 1 つのセルに 1 つの規則しか許さない）。(足そうとした範囲, 重なった範囲)
  OverlappingValidation(Range, Range)
  /// 指した規則が無い。入力規則なら index、条件付き書式なら priority を文字にしたもの
  NoRule(String)
  /// 表が決まり（Workbook::add_table）に合わない。(表の名前, 理由)
  InvalidTable(String, String)
}

///|
/// 編集としての結合を塞ぐもの。
#derive(Eq, Debug)
pub(all) struct MergeBlock {
  kind : MergeBlockKind
  /// 塞ぐセル。ArrayFormula なら式の持ち主のセル、Filled なら値か式のあるセル。行、列の順
  cells : Array[CellRef]
}

///|
#derive(Eq, Debug)
pub(all) enum MergeBlockKind {
  /// 配列数式かこぼれる式の範囲が結合の範囲に掛かる
  ArrayFormula
  /// 結合の範囲の左上でないセルに、値か式がある。Excel は消して結合するが、黙って値を消さないよう断る
  Filled
}

///|
/// 式の種類。
#derive(Eq, Debug)
pub(all) enum FormulaKind {
  Normal
  /// 配列数式（xlsx の `t="array"` と ref）。式は範囲の左上のセルだけが持ち、範囲のほかのセルは
  /// 計算した値だけを持つ。再計算は、この範囲に結果を広げる。
  Array(Range)
  /// こぼれる式（動的配列）。範囲は最後にこぼした範囲で、左上がこの式のセル。範囲のほかのセルは、こぼした値だけを持つ。
  /// 配列数式と違い、範囲は評価のたびに結果の大きさで決め直す（src/calc）。
  Spill(Range)
}

///|
/// セルの式。共有の式のまとまり（xlsx の si と ref）は書き方の都合なので持たない。
#derive(Eq, Debug)
pub(all) struct Formula {
  /// `=` を付けない式。
  text : String
  kind : FormulaKind
}

///|
pub fn Formula::normal(text : String) -> Formula {
  { text, kind: Normal, }
}

///|
/// at のセルに書く、こぼれる式。範囲は持ち主だけで、計算が結果の大きさで決め直す。
/// 画面と CLI で打った式はこれにする（Excel 365 は、打った式の結果が配列なら範囲へこぼす）。
pub fn Formula::spill(text : String, at : CellRef) -> Formula {
  { text, kind: Spill({ start: at, end: at, }), }
}

///|
/// 配列数式かこぼれる式の範囲が、持ち主のセルの外へ広がっていれば、その範囲。1 セルの範囲（画面と CLI で打った、
/// 結果が 1 つのこぼれる式など）と、ふつうの式は None。範囲を割る編集が塞ぐかを決めるのに使う。
pub fn Formula::spread(self : Formula) -> Range? {
  match self.kind {
    Array(r) | Spill(r) if r.start != r.end => Some(r)
    _ => None
  }
}

///|
/// xlsx のメモかスレッドのコメントの 1 件。at は書いた日時（ISO 8601）で、legacy のメモには無い。
#derive(Eq, Debug)
pub(all) struct NoteEntry {
  author : String
  at : String?
  text : String
}

///|
/// セルに付いた、xlsx のメモ（legacy のコメント）かスレッドのコメント。読むだけで、xcel からは書かない。
/// xcel のコメント（src/comment）とは別のもの。
#derive(Eq, Debug)
pub(all) enum Note {
  /// legacy のメモ（xl/comments の部品）
  Memo(NoteEntry)
  /// スレッドのコメント（xl/threadedComments の部品）。先頭が最初の書き込みで、後ろが返信
  Thread(Array[NoteEntry])
}

///|
/// セル。値と式と書式の番号。値も式も無く書式だけ持つセルもある（ガントの塗りの枠など）。
/// 組み立ては Cell::new と with_* だけを通す（フィールドは外から読むだけ）。
#derive(Eq, Debug)
pub struct Cell {
  /// 式があれば、最後に計算した値（xlsx の `<v>`）。
  value : Value
  /// 式。共有の式は、読む側がセルごとの式に展開して入れる。
  formula : Formula?
  /// StyleTable::cell_formats の番号。0 は既定の書式。
  style : Int32
  /// 読み（ふりがな）。xlsx の共有文字列か inlineStr の `<rPh>` の `<t>` をつないだ写しで、値が文字で式の無いセルだけが持つ。
  /// 値を替えると消える（with_value）。セルと一緒に動くので、移動、並べ替え、行の挿入で付いていく。PHONETIC が返す
  phonetic : String?
  /// xlsx のメモかスレッドのコメントの写し。読むだけ。値を替えても消えない（Excel は内容のクリアでもメモを残す）。
  /// セルと一緒に動く。値も式も書式も無くメモだけのセルもある。保存はこれを書かず、部品の位置を当て直す（placed.mbt）
  note : Note?
}

///|
/// セル。式も書式も無いなら、値だけを渡す。
pub fn Cell::new(
  value : Value,
  formula? : Formula,
  style~ : Int32 = 0,
  phonetic? : String,
  note? : Note,
) -> Cell {
  { value, formula, style, phonetic, note, }
}

///|
/// 値を替えたセル。読みは元の文字のものなので消す。
pub fn Cell::with_value(self : Cell, value : Value) -> Cell {
  { ..self, value, phonetic: None, }
}

///|
/// メモだけを替えたセル。
pub fn Cell::with_note(self : Cell, note : Note?) -> Cell {
  { ..self, note, }
}

///|
/// 式だけを替えたセル。
pub fn Cell::with_formula(self : Cell, formula : Formula?) -> Cell {
  { ..self, formula, }
}

///|
/// 書式の番号だけを替えたセル。
pub fn Cell::with_style(self : Cell, style : Int32) -> Cell {
  { ..self, style, }
}

///|
/// 値も式も読みもメモも無く、書式の番号だけを持つセルか（番号が 0 でもよい）。シートはこのセルを書式の帯に入れる。
/// 欄を全部書くのは、Cell に欄が増えたときにここで止め、新しい欄を持つセルを帯に入れて消さないため。
fn Cell::is_style_only(self : Cell) -> Bool {
  self is { value: Empty, formula: None, phonetic: None, note: None, style: _, }
}

///|
/// 行に書かれた高さ（ポイント）。xlsx の `<row>` の ht と customHeight の写し。
/// Custom は customHeight="1" の付いた高さで、人が決めた（見出しの境のドラッグ、メニュー、`xcel row-height`）。
/// Fitted は customHeight の無い高さで、中身に合わせた（Excel が書くか、画面が改行に合わせて伸ばした）。
/// 中身に合わせる書き込み（POST /api/rows/height の fit）は Custom の行を変えない。
#derive(Eq, Debug)
pub(all) enum RowHeight {
  Custom(Double)
  Fitted(Double)
}

///|
/// 高さのポイント。種類を問わない。
pub fn RowHeight::points(self : RowHeight) -> Double {
  match self {
    Custom(h) | Fitted(h) => h
  }
}

///|
/// 行の情報。xlsx の `<row>` の ht、customHeight、hidden、s（customFormat のとき）。
#derive(Eq, Debug)
pub(all) struct RowInfo {
  /// None はシートの既定の高さ。
  height : RowHeight?
  hidden : Bool
  style : Int32?
  /// グループ化の深さ（0〜7）と、畳んでいるか。xlsx の outlineLevel と collapsed。
  outline_level : Int32
  collapsed : Bool
}

///|
/// 列の情報。xlsx の `<col>`。min と max は 0 から数えた列の番号で、両端を含む。
#derive(Eq, Debug)
pub(all) struct ColumnInfo {
  min : Int32
  max : Int32
  /// 文字の幅を単位にした、ファイルに書かれた幅。None はシートの既定の幅。
  width : Double?
  hidden : Bool
  style : Int32?
  outline_level : Int32
  collapsed : Bool
}

///|
/// 既定のほか何も持たない行の情報か（持つ意味の無い情報）。
pub fn RowInfo::is_plain(self : RowInfo) -> Bool {
  self
  is {
    height: None,
    hidden: false,
    style: None,
    outline_level: 0,
    collapsed: false,
  }
}

///|
/// 範囲（min と max）のほか、既定のほか何も持たない列の情報か。
pub fn ColumnInfo::is_plain(self : ColumnInfo) -> Bool {
  self
  is {
    width: None,
    hidden: false,
    style: None,
    outline_level: 0,
    collapsed: false,
    ..
  }
}

///|
/// シートの見え方。xlsx の `<sheet state="…">`。
#derive(Eq, Debug)
pub(all) enum SheetVisibility {
  Visible
  Hidden
  VeryHidden
}

///|
/// シートの種類。xlsx の workbook.xml.rels の関係の種類の写し。
/// セルを読むのは Worksheet だけで、ほかは位置と名前を保つために空のシートとして置く。
#derive(Eq, Debug)
pub(all) enum SheetKind {
  Worksheet
  Chart
  Dialog
  /// Excel 4.0 のマクロのシート（国際版のマクロのシートも含む）。
  Macro
  /// 知らない関係の種類。関係の種類の名前（`worksheet` のような末尾の部分）を持つ。
  Other(String)
}

///|
priv struct RowData {
  mut info : RowInfo?
  cells : RowCells
}

///|
/// 行の中のセル。中身のセル（Cell::is_style_only でないセル）と書式の帯の 2 つで持つ。
/// 中身のセルは列の番号の昇順に並べた 2 つの配列で持ち、二分探索で引く。xlsx は列の順にセルを書くので、
/// 読むときの挿入はたいてい末尾に足すだけで済む。木（SortedMap）より、開く時間とメモリが小さい。
/// 書式の帯は、書式だけのセルが同じ書式の番号で続く列の範囲で、run_first、run_last、run_style の同じ位置が 1 本を表す。
/// WHY: 実際のブックのセルの 98% は書式だけのセル（ガントの塗りの枠など）で、横に同じ書式が続く。
/// セルを 1 つずつ持つと、モデルの大半をこのセルが占める。
/// 決まり（check_runs が確かめる）:
/// 1. 1 つの列は、中身のセル、ちょうど 1 本の帯、どちらでもない、のどれか 1 つにだけ入る
/// 2. 帯は列の昇順で重ならず、隣り合う同じ書式の帯は 1 本につなぐ
/// 3. 帯には書式だけのセルだけが入り、中身のセルの並びには書式だけのセルを入れない
/// 帯の割りとつなぎは set、put_blank、remove だけが行う。
priv struct RowCells {
  cols : Array[Int32]
  cells : Array[Cell]
  run_first : Array[Int32]
  run_last : Array[Int32]
  run_style : Array[Int32]
}

///|
/// 書式の番号ごとの、書式だけの Cell の控え。帯のセルを読むときに、番号ごとに 1 つの Cell を返す
/// （Cell は書き換えられないので、共有しても見え方は変わらない）。
priv struct Blanks {
  cells : Map[Int32, Cell]
}

///|
fn Blanks::new() -> Blanks {
  { cells: Map([]), }
}

///|
fn Blanks::get(self : Blanks, style : Int32) -> Cell {
  match self.cells.get(style) {
    Some(c) => c
    None => {
      let c = Cell::new(Empty, style~)
      self.cells[style] = c
      c
    }
  }
}

///|
fn RowCells::new() -> RowCells {
  { cols: [], cells: [], run_first: [], run_last: [], run_style: [], }
}

///|
/// col のある位置か、無ければ入れる位置。中身のセルだけを見る。
fn RowCells::search(self : RowCells, col : Int32) -> (Bool, Int32) {
  let n = self.cols.length()
  if n == 0 || self.cols[n - 1] < col {
    return (false, n)
  }
  let mut lo = 0
  let mut hi = n
  while lo < hi {
    let mid = (lo + hi) / 2
    if self.cols[mid] < col {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  (lo < n && self.cols[lo] == col, lo)
}

///|
/// 終わりの列が col 以上の最初の帯の位置。col を含む帯があればその位置で、無ければ col より右の最初の帯（無ければ帯の数）。
fn RowCells::run_search(self : RowCells, col : Int32) -> Int32 {
  let n = self.run_last.length()
  if n == 0 || self.run_last[n - 1] < col {
    return n
  }
  let mut lo = 0
  let mut hi = n
  while lo < hi {
    let mid = (lo + hi) / 2
    if self.run_last[mid] < col {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  lo
}

///|
/// col を含む帯の位置。
fn RowCells::run_at(self : RowCells, col : Int32) -> Int32? {
  let j = self.run_search(col)
  if j < self.run_first.length() && self.run_first[j] <= col {
    Some(j)
  } else {
    None
  }
}

///|
fn RowCells::get(self : RowCells, col : Int32, blanks : Blanks) -> Cell? {
  match self.search(col) {
    (true, i) => Some(self.cells[i])
    _ =>
      match self.run_at(col) {
        Some(j) => Some(blanks.get(self.run_style[j]))
        None => None
      }
  }
}

///|
/// セルを置く。同じ列のセルは置き換える。書式だけのセルは帯に入れ、ほかは中身のセルに入れる。
fn RowCells::set(self : RowCells, col : Int32, cell : Cell) -> Unit {
  if cell.is_style_only() {
    self.put_blank(col, cell.style)
  } else {
    self.cut_run(col)
    match self.search(col) {
      (true, i) => self.cells[i] = cell
      (false, i) =>
        if i == self.cols.length() {
          self.cols.push(col)
          self.cells.push(cell)
        } else {
          self.cols.insert(i, col)
          self.cells.insert(i, cell)
        }
    }
  }
}

///|
/// col に書式 style だけのセルを置く。同じ列の中身のセルは外す。
fn RowCells::put_blank(self : RowCells, col : Int32, style : Int32) -> Unit {
  if self.search(col) is (true, i) {
    self.cols.remove(i) |> ignore
    self.cells.remove(i) |> ignore
  }
  self.put_run(col, style)
}

///|
fn RowCells::remove(self : RowCells, col : Int32) -> Unit {
  if self.search(col) is (true, i) {
    self.cols.remove(i) |> ignore
    self.cells.remove(i) |> ignore
  } else {
    self.cut_run(col)
  }
}

///|
/// col を帯から外す。帯の中ほどなら 2 本に割る。
fn RowCells::cut_run(self : RowCells, col : Int32) -> Unit {
  guard self.run_at(col) is Some(j) else { return }
  let first = self.run_first[j]
  let last = self.run_last[j]
  if first == last {
    self.run_first.remove(j) |> ignore
    self.run_last.remove(j) |> ignore
    self.run_style.remove(j) |> ignore
  } else if col == first {
    self.run_first[j] = col + 1
  } else if col == last {
    self.run_last[j] = col - 1
  } else {
    self.run_last[j] = col - 1
    self.run_first.insert(j + 1, col + 1)
    self.run_last.insert(j + 1, last)
    self.run_style.insert(j + 1, self.run_style[j])
  }
}

///|
/// col を書式 style の帯に入れる。隣の帯が同じ書式なら、つなぐ。col は中身のセルに無いこと。
fn RowCells::put_run(self : RowCells, col : Int32, style : Int32) -> Unit {
  // 右端に足す（ファイルを読むときはたいていこれ）
  let n = self.run_last.length()
  if n == 0 || self.run_last[n - 1] < col {
    if n > 0 &&
      self.run_last[n - 1] == col - 1 &&
      self.run_style[n - 1] == style {
      self.run_last[n - 1] = col
    } else {
      self.run_first.push(col)
      self.run_last.push(col)
      self.run_style.push(style)
    }
    return
  }
  if self.run_at(col) is Some(j) {
    if self.run_style[j] == style {
      return
    }
    self.cut_run(col)
  }
  // col を含む帯は無い。j は col より右の最初の帯
  let j = self.run_search(col)
  let joins_left = j > 0 &&
    self.run_last[j - 1] == col - 1 &&
    self.run_style[j - 1] == style
  let joins_right = j < self.run_first.length() &&
    self.run_first[j] == col + 1 &&
    self.run_style[j] == style
  match (joins_left, joins_right) {
    (true, true) => {
      self.run_last[j - 1] = self.run_last[j]
      self.run_first.remove(j) |> ignore
      self.run_last.remove(j) |> ignore
      self.run_style.remove(j) |> ignore
    }
    (true, false) => self.run_last[j - 1] = col
    (false, true) => self.run_first[j] = col
    (false, false) =>
      if j == self.run_first.length() {
        self.run_first.push(col)
        self.run_last.push(col)
        self.run_style.push(style)
      } else {
        self.run_first.insert(j, col)
        self.run_last.insert(j, col)
        self.run_style.insert(j, style)
      }
  }
}

///|
/// 帯の並びが同じか（同じ列に同じ書式の帯がある）。
fn RowCells::same_runs(self : RowCells, other : RowCells) -> Bool {
  self.run_first == other.run_first &&
  self.run_last == other.run_last &&
  self.run_style == other.run_style
}

///|
fn RowCells::shrink_to_fit(self : RowCells) -> Unit {
  self.cols.shrink_to_fit()
  self.cells.shrink_to_fit()
  self.run_first.shrink_to_fit()
  self.run_last.shrink_to_fit()
  self.run_style.shrink_to_fit()
}

///|
/// セルの数（帯のセルも 1 つずつ数える）。
fn RowCells::length(self : RowCells) -> Int32 {
  let mut n = self.cols.length()
  for j in 0..<self.run_first.length() {
    n = n + self.run_last[j] - self.run_first[j] + 1
  }
  n
}

///|
fn RowCells::is_empty(self : RowCells) -> Bool {
  self.cols.is_empty() && self.run_first.is_empty()
}

///|
fn RowCells::copy(self : RowCells) -> RowCells {
  {
    cols: self.cols.copy(),
    cells: self.cells.copy(),
    run_first: self.run_first.copy(),
    run_last: self.run_last.copy(),
    run_style: self.run_style.copy(),
  }
}

///|
/// セルを列の順に。帯のセルは、書式の番号ごとの控えの Cell。
fn RowCells::iter(self : RowCells, blanks : Blanks) -> Iter[(Int32, Cell)] {
  self.iter_from(0, blanks)
}

///|
/// 中身のセル（帯の外のセル）だけを列の順に。
fn RowCells::content(self : RowCells) -> Iter[(Int32, Cell)] {
  (0).until(self.cols.length()).map(i => (self.cols[i], self.cells[i]))
}

///|
/// 列が from 以上のセルを列の順に。
fn RowCells::iter_from(
  self : RowCells,
  from : Int32,
  blanks : Blanks,
) -> Iter[(Int32, Cell)] {
  let mut i = self.search(from).1
  let mut j = self.run_search(from)
  let runs = self.run_first.length()
  // 次に返す帯の列と、その帯の Cell
  let mut k = 0
  let mut blank : Cell? = None
  if j < runs {
    k = if self.run_first[j] > from { self.run_first[j] } else { from }
    blank = Some(blanks.get(self.run_style[j]))
  }
  Iter(fn() {
    let has_cell = i < self.cols.length()
    if j < runs && (!has_cell || k < self.cols[i]) {
      let out = (k, blank.unwrap())
      if k == self.run_last[j] {
        j = j + 1
        if j < runs {
          k = self.run_first[j]
          blank = Some(blanks.get(self.run_style[j]))
        }
      } else {
        k = k + 1
      }
      Some(out)
    } else if has_cell {
      let out = (self.cols[i], self.cells[i])
      i = i + 1
      Some(out)
    } else {
      None
    }
  })
}

///|
/// シート。セルは行ごとに列の順で持ち、値の無い場所には何も置かない。
/// 1,200 行 × 700 列で 84 万セルほどになるので、セルの数に比例した大きさにする。
pub struct Sheet {
  /// 名前の重なりを Workbook が確かめるので、名前は CellWriter::rename_sheet で変える。
  priv mut name : String
  priv mut visibility : SheetVisibility
  priv mut kind : SheetKind
  /// 開いたファイルで、シートが図（グラフ、画像、図形、フォームのコントロール）を持っていたか。図の中身と位置はモデルに
  /// 入れず、xlsx の部品のまま残す。xcel の編集では変えない。SheetDraft::set_has_drawings で書く
  priv mut has_drawings : Bool
  /// 行を外すか並びを入れ替えるのは drop_row と replace_rows だけで、そこで rows_detached を上げる
  priv rows : @sorted_map.SortedMap[Int32, RowData]
  /// rows から RowData を外した回数。前に取った RowWriter が、外れた RowData に書くのを止める
  priv mut rows_detached : Int32
  /// min の順に並び、重ならない。add_columns で足す。
  priv columns : Array[ColumnInfo]
  /// 重ならない。add_merge で足す。
  priv merges : Array[Range]
  priv mut freeze : Freeze?
  /// add_conditional_format で足す。
  priv conditional_formats : Array[ConditionalFormat]
  /// add_validation で足す。
  priv validations : Array[DataValidation]
  priv mut auto_filter : AutoFilter?
  /// 重ならない。Workbook::add_table で足す（表の名前はブックの中で一意なので、ブックが確かめる）。
  priv tables : Array[Table]
  /// ポイント。xlsx の sheetFormatPr の defaultRowHeight。
  priv mut default_row_height : Double
  /// 文字の幅を単位にした既定の幅。xlsx の sheetFormatPr の defaultColWidth。書かれていなければ None。
  priv mut default_col_width : Double?
  /// 帯のセルを読むときに返す、書式の番号ごとの書式だけの Cell。
  priv blanks : Blanks
}

///|
/// Excel の新しいシートの既定の行の高さ（ポイント）。
pub const DEFAULT_ROW_HEIGHT : Double = 15.0

///|
pub fn Sheet::new(name : String) -> Sheet {
  {
    name,
    visibility: Visible,
    kind: Worksheet,
    has_drawings: false,
    rows: @sorted_map.SortedMap([]),
    rows_detached: 0,
    columns: [],
    merges: [],
    freeze: None,
    conditional_formats: [],
    validations: [],
    auto_filter: None,
    tables: [],
    default_row_height: DEFAULT_ROW_HEIGHT,
    default_col_width: None,
    blanks: Blanks::new(),
  }
}

///|
fn in_bounds(c : CellRef) -> Bool {
  c.row >= 0 && c.row < MAX_ROWS && c.col >= 0 && c.col < MAX_COLS
}

///|
fn check_range(r : Range) -> Result[Unit, ModelError] {
  if in_bounds(r.start) &&
    in_bounds(r.end) &&
    r.start.row <= r.end.row &&
    r.start.col <= r.end.col {
    Ok(())
  } else {
    Err(OutOfBounds(r.to_a1()))
  }
}

///|
pub fn Sheet::get(self : Sheet, at : CellRef) -> Cell? {
  match self.rows.get(at.row) {
    Some(row) => row.cells.get(at.col, self.blanks)
    None => None
  }
}

///|
/// row の行を外す。行を外すのはこれと replace_rows だけにする（RowWriter が外れた行に書くのを、数えて止めるため）。
fn Sheet::drop_row(self : Sheet, row : Int32) -> Unit {
  if self.rows.contains(row) {
    self.rows.remove(row)
    self.rows_detached += 1
  }
}

///|
/// 行の並びを rows に入れ替える（行の編集で行が動く）。
fn Sheet::replace_rows(self : Sheet, rows : Array[(Int32, RowData)]) -> Unit {
  self.rows.clear()
  for p in rows {
    self.rows.set(p.0, p.1)
  }
  self.rows_detached += 1
}

///|
/// row の行。無ければ、行の情報もセルも無い行を作って入れる（セルを置く前に呼ぶ）。
fn Sheet::row_data_or_new(self : Sheet, row : Int32) -> RowData {
  match self.rows.get(row) {
    Some(r) => r
    None => {
      let r : RowData = { info: None, cells: RowCells::new(), }
      self.rows.set(row, r)
      r
    }
  }
}

///|
/// セルを置く。同じ位置のセルは置き換える。
fn Sheet::set(
  self : Sheet,
  at : CellRef,
  cell : Cell,
) -> Result[Unit, ModelError] {
  guard in_bounds(at) else {
    return Err(OutOfBounds("row=\{at.row} col=\{at.col}"))
  }
  self.put(at, cell)
  Ok(())
}

///|
/// シートの中の at にセルを置く。
fn Sheet::put(self : Sheet, at : CellRef, cell : Cell) -> Unit {
  self.row_data_or_new(at.row).cells.set(at.col, cell)
}

///|
/// セルの書式の番号だけを替える。値と式は変えないので、再計算の依存（src/calc）を通さなくてよい。
/// セルが無ければ、値の無い書式だけのセルを作る。値も式も無く書式が 0 になったセルは消す。
pub fn Sheet::set_style(
  self : Sheet,
  at : CellRef,
  style : StyleId,
) -> Result[Unit, ModelError] {
  guard in_bounds(at) else {
    return Err(OutOfBounds("row=\{at.row} col=\{at.col}"))
  }
  self.restyle(at, style.value)
  Ok(())
}

///|
/// シートの中の at の書式の番号を替える。値も式も無く書式が 0 になったセルは消す。
fn Sheet::restyle(self : Sheet, at : CellRef, style : Int32) -> Unit {
  let cell = match self.get(at) {
    Some(c) => c.with_style(style)
    None => Cell::new(Empty, style~)
  }
  if cell is { value: Empty, formula: None, style: 0, note: None, .. } {
    self.remove(at)
  } else {
    self.put(at, cell)
  }
}

///|
/// 書式の番号を、(番地, 番号) の順に替える（Sheet::set_style と同じ決まり）。先に全部の番地を確かめ、1 つでも
/// シートの外なら何も替えずに断る。
pub fn Sheet::set_styles(
  self : Sheet,
  changes : Array[(CellRef, StyleId)],
) -> Result[Unit, ModelError] {
  for c in changes {
    guard in_bounds(c.0) else {
      return Err(OutOfBounds("row=\{c.0.row} col=\{c.0.col}"))
    }
  }
  for c in changes {
    self.restyle(c.0, c.1.value)
  }
  Ok(())
}

///|
/// セルを消す。行の情報が無く、セルも無くなった行は持たない。
fn Sheet::remove(self : Sheet, at : CellRef) -> Unit {
  match self.rows.get(at.row) {
    Some(row) => {
      row.cells.remove(at.col)
      if row.cells.is_empty() && row.info is None {
        self.drop_row(at.row)
      }
    }
    None => ()
  }
}

///|
/// 行の、列の順のセル。
pub fn Sheet::row_cells(self : Sheet, row : Int32) -> Array[(Int32, Cell)] {
  match self.rows.get(row) {
    Some(r) => r.cells.iter(self.blanks).collect()
    None => []
  }
}

///|
/// 全部のセルを、行の順、行の中は列の順に返す。同じシートなら同じ順になる。
pub fn Sheet::cells(self : Sheet) -> Iter[(CellRef, Cell)] {
  self.rows
  .iter()
  .flat_map(fn(rd) {
    let (row, data) = rd
    data.cells.iter(self.blanks).map(fn(cc) { ({ row, col: cc.0, }, cc.1) })
  })
}

///|
/// self を元のシートとして other と比べ、セルの有る無しが違う番地と、両方にあって same(元, 今) が偽の番地を、
/// 行の順、行の中は列の順に返す。same は同じ Cell を同じと答えること（帯のセルは書式の番号ごとに 1 つの Cell なので、
/// 帯の並びが同じ行は帯のセルを比べない）。
/// WHY: 保存は、読み直した元のシートと今のシートを比べて書き換えるセルを決める。セルを 1 つずつ get で引くと、
/// 実際のブック（42 万セルの大半が書式だけ）で保存の時間の 4 分の 1 をここで使った（2026-12-06）
pub fn Sheet::changed_cells(
  self : Sheet,
  other : Sheet,
  same : (Cell, Cell) -> Bool,
) -> Array[CellRef] {
  let out : Array[CellRef] = []
  let all = (row : Int32, it : Iter[(Int32, Cell)]) => {
    for p in it {
      out.push({ row, col: p.0, })
    }
  }
  let a = self.rows.iter()
  let b = other.rows.iter()
  let mut x = a.next()
  let mut y = b.next()
  while true {
    match (x, y) {
      (None, None) => break
      (Some((ra, da)), Some((rb, db))) if ra == rb => {
        if da.cells.same_runs(db.cells) {
          diff_row(ra, da.cells.content(), db.cells.content(), same, out)
        } else {
          diff_row(
            ra,
            da.cells.iter(self.blanks),
            db.cells.iter(other.blanks),
            same,
            out,
          )
        }
        x = a.next()
        y = b.next()
      }
      (Some((ra, da)), Some((rb, _))) if ra < rb => {
        all(ra, da.cells.iter(self.blanks))
        x = a.next()
      }
      (Some((ra, da)), None) => {
        all(ra, da.cells.iter(self.blanks))
        x = a.next()
      }
      (_, Some((rb, db))) => {
        all(rb, db.cells.iter(other.blanks))
        y = b.next()
      }
    }
  }
  out
}

///|
/// 1 つの行の、列の順に並んだ元のセル a と今のセル b を比べ、違う列を out に足す。
fn diff_row(
  row : Int32,
  a : Iter[(Int32, Cell)],
  b : Iter[(Int32, Cell)],
  same : (Cell, Cell) -> Bool,
  out : Array[CellRef],
) -> Unit {
  let mut x = a.next()
  let mut y = b.next()
  while true {
    match (x, y) {
      (None, None) => break
      (Some((ca, va)), Some((cb, vb))) if ca == cb => {
        if !same(va, vb) {
          out.push({ row, col: ca, })
        }
        x = a.next()
        y = b.next()
      }
      (Some((ca, _)), Some((cb, _))) if ca < cb => {
        out.push({ row, col: ca, })
        x = a.next()
      }
      (Some((ca, _)), None) => {
        out.push({ row, col: ca, })
        x = a.next()
      }
      (_, Some((cb, _))) => {
        out.push({ row, col: cb, })
        y = b.next()
      }
    }
  }
}

///|
/// 書式の帯の、range の中にかかる部分。行の中で、書式だけのセル（Cell::is_style_only）が同じ書式で続く列の範囲。
#derive(Eq, Debug)
pub(all) struct StyleRun {
  row : Int32
  /// 始めと終わりの列（両端を含む）
  first : Int32
  last : Int32
  style : Int32
}

///|
/// range の中の書式の帯を、行の順、行の中は列の順に返す。帯は range の列の幅で切る。
/// 隣り合う帯は書式が違う（同じ書式の帯はシートがつないでいる）。
pub fn Sheet::style_runs(self : Sheet, range : Range) -> Array[StyleRun] {
  let out = []
  self.rows
  .range(low=range.start.row, high=range.end.row)
  .each((row, data) => {
    let cs = data.cells
    for j = cs.run_search(range.start.col); j < cs.run_first.length(); j = j + 1 {
      guard cs.run_first[j] <= range.end.col else { break }
      out.push({
        row,
        first: if cs.run_first[j] < range.start.col {
          range.start.col
        } else {
          cs.run_first[j]
        },
        last: if cs.run_last[j] > range.end.col {
          range.end.col
        } else {
          cs.run_last[j]
        },
        style: cs.run_style[j],
      })
    }
  })
  out
}

///|
/// 書式だけのセル（Cell::is_style_only）を除いたセルを、cells と同じ順に返す。
/// WHY: 式のあるセルだけを探す所（再計算の依存を作る、開いたときの再計算の要否）で、書式の帯をセルに広げない
pub fn Sheet::content_cells(self : Sheet) -> Iter[(CellRef, Cell)] {
  self.rows
  .iter()
  .flat_map(fn(rd) {
    let (row, data) = rd
    data.cells.content().map(fn(cc) { ({ row, col: cc.0, }, cc.1) })
  })
}

///|
/// 範囲 r の中にあるセルの番地。範囲の行だけを見るので、シートの全部のセルをなめない。
fn Sheet::cells_in(self : Sheet, r : Range) -> Array[CellRef] {
  self.cells_within(r).map(p => p.0)
}

///|
/// 範囲 r の中にあるセルを、行の順、行の中は列の順に返す。範囲の行だけを見るので、シートの全部のセルをなめない。
pub fn Sheet::cells_within(self : Sheet, r : Range) -> Array[(CellRef, Cell)] {
  let out = []
  self.rows
  .range(low=r.start.row, high=r.end.row)
  .each((row, data) => {
    let cells = data.cells.iter_from(r.start.col, self.blanks)
    while cells.next() is Some((col, cell)) && col <= r.end.col {
      out.push(({ row, col, }, cell))
    }
  })
  out
}

///|
/// 行ごとのセルの並びを、今のセルの数の大きさに詰める。ファイルを読み終えた後に 1 回呼ぶ。
/// WHY: 読むときは並びの末尾に足していくので、並びの容量が倍々に伸び、余りが残る。実際のブック（42 万セル）で
/// 容量の和がセルの数の 1.5 倍になり、詰めるとモデルが 13.2MB から 8.6MB になった（2026-12-06）
pub fn Sheet::shrink_to_fit(self : Sheet) -> Unit {
  for _, rd in self.rows {
    rd.cells.shrink_to_fit()
  }
}

///|
/// 書式 style だけを持つ、値も式も無いセル。書式の番号ごとに同じ Cell を返す。
/// WHY: ファイルを読むときに書式だけのセルを置く。セルの数だけ Cell を作らない
pub fn Sheet::blank(self : Sheet, style : Int32) -> Cell {
  self.blanks.get(style)
}

///|
/// 1 つの行に、書式だけのセルを続けて置く書き込み口。行を毎回シートから引かない。
/// 下書き（SheetDraft::row_writer）からだけ取れる。下書きをブックに入れた後に書くと止める。取った後に、シートが書き込み口の行を
/// 外す（どの口を通っても、外すのは Sheet::drop_row と replace_rows だけ）と、書くときに止める（外れた行に書くと、セルが消えるため）。
/// WHY: ファイルを読むときに、セルの大半（実際のブックで 98%）を書式だけのセルとして置く。セルごとに行を木から引くと、
/// 開く時間の 3% を使った（2026-12-06、open-bench の xlsx を 80 回くり返す所に sample を当てた）。
/// 行を外したかは、シートの rows_detached が変わったときだけ引き直して確かめるので、ふだんは引かない。
/// WHY NOT Sheet::set の中で最後に引いた行を控える: 控えが要るのはファイルを読む間だけだ。Sheet の欄にすると、ブックに入った
/// 後も控えがシートに残り、Calc の書き込みも含めた全部の set が控えを確かめる。読む所だけが持つ書き込み口に閉じる。
pub struct RowWriter {
  priv draft : SheetDraft
  /// 最後に行を確かめたときのシートの rows_detached
  priv mut detached : Int32
  priv row : Int32
  priv mut data : RowData?
}

///|
/// 書き込み口の行の col に、値も式も無く書式 style だけを持つセルを置く。SheetDraft::set(at, sheet.blank(style)) と同じ。
pub fn RowWriter::set_blank(
  self : RowWriter,
  col : Int32,
  style : Int32,
) -> Result[Unit, ModelError] {
  let sheet = self.draft.writable()
  if sheet.rows_detached != self.detached {
    if self.data is Some(d) {
      guard sheet.rows.get(self.row) is Some(now) && physical_equal(now, d) else {
        abort(
          "RowWriter を取った後に、その行がシート（\{sheet.name()}）から外れた。RowWriter を取り直す",
        )
      }
    }
    self.detached = sheet.rows_detached
  }
  guard in_bounds({ row: self.row, col, }) else {
    return Err(OutOfBounds("row=\{self.row} col=\{col}"))
  }
  let data = match self.data {
    Some(d) => d
    None => {
      let d = sheet.row_data_or_new(self.row)
      self.data = Some(d)
      d
    }
  }
  data.cells.put_blank(col, style)
  Ok(())
}

///|
pub fn Sheet::cell_count(self : Sheet) -> Int32 {
  let mut n = 0
  self.rows.each(fn(_, r) { n = n + r.cells.length() })
  n
}

///|
/// セルを含む最小の範囲。セルが無ければ None。行の情報だけの行と、値も式も書式も無くメモだけのセルは数えない
/// （メモの位置は xlsx の <dimension> に入らず、読むだけのメモで範囲を広げないため）。
pub fn Sheet::used_range(self : Sheet) -> Range? {
  let mut min_row = MAX_ROWS
  let mut max_row = -1
  let mut min_col = MAX_COLS
  let mut max_col = -1
  self.rows.each(fn(row, data) {
    let kept = data.cells
      .iter(self.blanks)
      .filter(p => !(p.1 is { value: Empty, formula: None, style: 0, .. }))
      .map(p => p.0)
      .collect()
    match (kept.get(0), kept.last()) {
      (Some(c0), Some(c1)) => {
        if row < min_row {
          min_row = row
        }
        if row > max_row {
          max_row = row
        }
        if c0 < min_col {
          min_col = c0
        }
        if c1 > max_col {
          max_col = c1
        }
      }
      _ => ()
    }
  })
  if max_row < 0 {
    None
  } else {
    Some({
      start: { row: min_row, col: min_col, },
      end: { row: max_row, col: max_col, },
    })
  }
}

///|
pub fn Sheet::row_info(self : Sheet, row : Int32) -> RowInfo? {
  match self.rows.get(row) {
    Some(r) => r.info
    None => None
  }
}

///|
/// 行の情報を置く。None を渡すと消す。
fn Sheet::set_row_info(
  self : Sheet,
  row : Int32,
  info : RowInfo?,
) -> Result[Unit, ModelError] {
  guard row >= 0 && row < MAX_ROWS else {
    return Err(OutOfBounds("row=\{row}"))
  }
  match self.rows.get(row) {
    Some(r) => {
      r.info = info
      if info is None && r.cells.is_empty() {
        self.drop_row(row)
      }
    }
    None =>
      if info is Some(_) {
        self.rows.set(row, { info, cells: RowCells::new(), })
      }
  }
  Ok(())
}

///|
/// 行の情報に書かれた高さ（ポイント）。種類（Custom か Fitted）を問わない。無ければ None（シートの既定の高さ）。
pub fn Sheet::custom_row_height(self : Sheet, row : Int32) -> Double? {
  self.row_height_kind(row).map(RowHeight::points)
}

///|
/// 行の情報に書かれた高さを、種類と一緒に返す。無ければ None（シートの既定の高さ）。
pub fn Sheet::row_height_kind(self : Sheet, row : Int32) -> RowHeight? {
  match self.row_info(row) {
    Some({ height, .. }) => height
    None => None
  }
}

///|
/// 列の情報に書かれた幅。無ければ None（シートの既定の幅）。
pub fn Sheet::custom_column_width(self : Sheet, col : Int32) -> Double? {
  match self.column_info(col) {
    Some({ width, .. }) => width
    None => None
  }
}

///|
/// 行の高さ（ポイント）。行の情報に高さが無ければ、シートの既定の高さ。
pub fn Sheet::row_height(self : Sheet, row : Int32) -> Double {
  match self.row_info(row) {
    Some({ height: Some(h), .. }) => h.points()
    _ => self.default_row_height
  }
}

///|
/// 情報を持つ行の番号を、小さい順に返す。
pub fn Sheet::rows_with_info(self : Sheet) -> Array[(Int32, RowInfo)] {
  let out = []
  self.rows.each(fn(row, data) {
    match data.info {
      Some(i) => out.push((row, i))
      None => ()
    }
  })
  out
}

///|
/// 列の情報を足す。すでにある列の情報と重なれば断る。
fn Sheet::add_columns(
  self : Sheet,
  info : ColumnInfo,
) -> Result[Unit, ModelError] {
  guard info.min >= 0 && info.max < MAX_COLS && info.min <= info.max else {
    return Err(OutOfBounds("col=\{info.min}..\{info.max}"))
  }
  let mut at = self.columns.length()
  for i, c in self.columns {
    if c.max >= info.min && c.min <= info.max {
      return Err(OverlappingColumns(info.min, info.max))
    }
    if c.min > info.max && at == self.columns.length() {
      at = i
    }
  }
  self.columns.insert(at, info)
  Ok(())
}

///|
/// 列の情報を、min の順に返す。
pub fn Sheet::columns(self : Sheet) -> Array[ColumnInfo] {
  self.columns.copy()
}

///|
/// 列を含む列の情報。
pub fn Sheet::column_info(self : Sheet, col : Int32) -> ColumnInfo? {
  // columns は min の順で重ならないので、二分探索で引く。
  let mut lo = 0
  let mut hi = self.columns.length()
  while lo < hi {
    let mid = (lo + hi) / 2
    let c = self.columns[mid]
    if col < c.min {
      hi = mid
    } else if col > c.max {
      lo = mid + 1
    } else {
      return Some(c)
    }
  }
  None
}

///|
/// 列の幅（文字の幅が単位）。列の情報にもシートの既定にも無ければ None で、そのときは
/// Excel の既定の幅になる。幅を文字から見積もらないため、ここでは値を作らない。
pub fn Sheet::column_width(self : Sheet, col : Int32) -> Double? {
  match self.column_info(col) {
    Some({ width: Some(w), .. }) => Some(w)
    _ => self.default_col_width
  }
}

///|
/// 行 first から last（0 から数え、両端を含む）の高さを height（None はシートの既定の高さ）にする。
/// ほかの行の情報（隠す、書式、グループ）は残す。情報が既定だけになった行は、情報を持たない。
pub fn Sheet::set_row_height(
  self : Sheet,
  first : Int32,
  last : Int32,
  height : RowHeight?,
) -> Result[Unit, ModelError] {
  self.update_rows(first, last, i => { ..i, height, })
}

///|
/// 行 first から last（0 から数え、両端を含む）を隠すか見せる。ほかの行の情報（高さ、書式、グループ）は残す。
fn Sheet::set_row_hidden(
  self : Sheet,
  first : Int32,
  last : Int32,
  hidden : Bool,
) -> Result[Unit, ModelError] {
  self.update_rows(first, last, i => { ..i, hidden, })
}

///|
/// 行が隠れているか。
pub fn Sheet::row_hidden(self : Sheet, row : Int32) -> Bool {
  self.row_info(row) is Some({ hidden: true, .. })
}

///|
/// 行 first から last の情報を f で替える。情報の無い行は既定の情報に f を当て、既定だけになった行は情報を持たない。
fn Sheet::update_rows(
  self : Sheet,
  first : Int32,
  last : Int32,
  f : (RowInfo) -> RowInfo,
) -> Result[Unit, ModelError] {
  match LineSpan::check(Rows, first, last) {
    Ok(span) => Ok(self.update_rows_in(span, f))
    Err(e) => Err(e)
  }
}

///|
/// 確かめた行か列の範囲（0 から数え、両端を含む）。LineSpan::check だけが作る。
priv struct LineSpan {
  first : Int32
  last : Int32
}

///|
fn LineSpan::check(
  axis : Axis,
  first : Int32,
  last : Int32,
) -> Result[LineSpan, ModelError] {
  let (limit, name) = match axis {
    Rows => (MAX_ROWS, "row")
    Cols => (MAX_COLS, "col")
  }
  guard first >= 0 && first <= last && last < limit else {
    return Err(OutOfBounds("\{name}=\{first}..\{last}"))
  }
  Ok({ first, last, })
}

///|
fn Sheet::update_rows_in(
  self : Sheet,
  span : LineSpan,
  f : (RowInfo) -> RowInfo,
) -> Unit {
  let { first, last, } = span
  for row = first; row <= last; row = row + 1 {
    let before = self.row_info(row)
    let info = f(before.unwrap_or(plain_row_info))
    if before is None && info.is_plain() {
      continue
    }
    self.set_row_info(row, if info.is_plain() { None } else { Some(info) })
    |> ignore
  }
}

///|
/// 既定のほか何も持たない行の情報。
pub let plain_row_info : RowInfo = {
  height: None,
  hidden: false,
  style: None,
  outline_level: 0,
  collapsed: false,
}

///|
/// 列 min から max（0 から数え、両端を含む）の幅を width（文字の幅が単位。None はシートの既定の幅）にする。
/// ほかの列の情報（隠す、書式、グループ）は残す。
pub fn Sheet::set_column_width(
  self : Sheet,
  min : Int32,
  max : Int32,
  width : Double?,
) -> Result[Unit, ModelError] {
  self.update_columns(min, max, c => { ..c, width, })
}

///|
/// 行の高さか列の幅を替える 1 つの指定。範囲は 0 から数え、両端を含む。
pub(all) enum SizeChange {
  RowHeight(first~ : Int32, last~ : Int32, height~ : RowHeight?)
  ColumnWidth(min~ : Int32, max~ : Int32, width~ : Double?)
}

///|
/// changes を順に当てる。先に全部の範囲を確かめ、1 つでもシートの外なら何も替えずに断る。
pub fn Sheet::set_sizes(
  self : Sheet,
  changes : Array[SizeChange],
) -> Result[Unit, ModelError] {
  let spans = []
  for c in changes {
    let span = match c {
      RowHeight(first~, last~, ..) => LineSpan::check(Rows, first, last)
      ColumnWidth(min~, max~, ..) => LineSpan::check(Cols, min, max)
    }
    match span {
      Ok(s) => spans.push(s)
      Err(e) => return Err(e)
    }
  }
  for i, c in changes {
    match c {
      RowHeight(height~, ..) =>
        self.update_rows_in(spans[i], r => { ..r, height, })
      ColumnWidth(width~, ..) =>
        self.update_columns_in(spans[i], col => { ..col, width, })
    }
  }
  Ok(())
}

///|
/// 列 min から max（0 から数え、両端を含む）を隠すか見せる。ほかの列の情報（幅、書式、グループ）は残す。
fn Sheet::set_column_hidden(
  self : Sheet,
  min : Int32,
  max : Int32,
  hidden : Bool,
) -> Result[Unit, ModelError] {
  self.update_columns(min, max, c => { ..c, hidden, })
}

///|
/// 行か列の spans（0 から数え、両端を含む）を隠すか見せる。先に全部の範囲を確かめ、1 つでもシートの外なら
/// 何も替えずに断る。
fn Sheet::set_hidden_spans(
  self : Sheet,
  axis : Axis,
  spans : Array[(Int32, Int32)],
  hidden : Bool,
) -> Result[Unit, ModelError] {
  let checked = []
  for sp in spans {
    match LineSpan::check(axis, sp.0, sp.1) {
      Ok(c) => checked.push(c)
      Err(e) => return Err(e)
    }
  }
  for c in checked {
    match axis {
      Rows => self.update_rows_in(c, i => { ..i, hidden, })
      Cols => self.update_columns_in(c, col => { ..col, hidden, })
    }
  }
  Ok(())
}

///|
/// 列が隠れているか。
pub fn Sheet::column_hidden(self : Sheet, col : Int32) -> Bool {
  self.column_info(col) is Some({ hidden: true, .. })
}

///|
/// 列 min から max の情報を f で替える。範囲に掛かる列の情報は、範囲の内と外に分け、内の側だけを替える。
/// 列の情報の無い列には、既定の情報に f を当てたものを足す。情報が既定だけになった範囲は持たない。
fn Sheet::update_columns(
  self : Sheet,
  min : Int32,
  max : Int32,
  f : (ColumnInfo) -> ColumnInfo,
) -> Result[Unit, ModelError] {
  match LineSpan::check(Cols, min, max) {
    Ok(span) => Ok(self.update_columns_in(span, f))
    Err(e) => Err(e)
  }
}

///|
fn Sheet::update_columns_in(
  self : Sheet,
  span : LineSpan,
  f : (ColumnInfo) -> ColumnInfo,
) -> Unit {
  let { first: min, last: max, } = span
  let out : Array[ColumnInfo] = []
  let keep = (c : ColumnInfo) => if !c.is_plain() { out.push(c) }
  // 範囲の中で、まだ情報の無い列の始まり
  let mut next = min
  let fill_gap = (upto : Int32) => {
    if next <= upto {
      keep(
        f({
          min: next,
          max: upto,
          width: None,
          hidden: false,
          style: None,
          outline_level: 0,
          collapsed: false,
        }),
      )
    }
  }
  for c in self.columns {
    if c.max < min || c.min > max {
      out.push(c)
      continue
    }
    if c.min < min {
      out.push({ ..c, max: min - 1, })
    }
    let lo = @cmp.maximum(c.min, min)
    let hi = @cmp.minimum(c.max, max)
    fill_gap(lo - 1)
    keep({ ..f(c), min: lo, max: hi, })
    next = hi + 1
    if c.max > max {
      out.push({ ..c, min: max + 1, })
    }
  }
  fill_gap(max)
  out.sort_by_key(c => c.min)
  self.columns.clear()
  self.columns.append(out)
}

///|
/// 結合を足す。すでにある結合と重なれば断る。1 セルだけの結合（ほかの道具が書くことがある）は、
/// 表示に影響しないので受ける。
fn Sheet::add_merge(self : Sheet, r : Range) -> Result[Unit, ModelError] {
  match check_range(r) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  for m in self.merges {
    if m.overlaps(r) {
      return Err(OverlappingMerge(r, m))
    }
  }
  self.merges.push(r)
  Ok(())
}

///|
fn Sheet::remove_merge(self : Sheet, r : Range) -> Unit {
  self.merges.retain(fn(m) { m != r })
}

///|
/// 編集として range を結合できないなら、塞ぐもの。持ち主の外へ広がった配列数式かこぼれる式の範囲（Formula::spread）に
/// 掛かるなら ArrayFormula を、そうでなく左上でないセルに値か式があれば Filled を返す。1 セルの式は、ふつうの式と同じく
/// 左上なら塞がない。こぼれる式は、後で結果が広がれば、結合に当たって #SPILL! になる（calc の fenced）。
/// 開くときの結合（ファイルの結合）には使わない（Excel のファイルは、左上でないセルに値を持つ結合を持てる）。
/// FIXME: 1 セルの CSE 配列数式（Array）を左上に持つ結合を Excel が受けるかは確かめていない
pub fn Sheet::merge_blocker(self : Sheet, range : Range) -> MergeBlock? {
  let arrays = []
  let filled = []
  for p in self.content_cells() {
    let (at, c) = p
    if c.formula.bind(f => f.spread()) is Some(r) && r.overlaps(range) {
      arrays.push(at)
    }
    if range.contains(at) &&
      at != range.start &&
      (c.formula is Some(_) || c.value != Empty) {
      filled.push(at)
    }
  }
  if !arrays.is_empty() {
    Some({ kind: ArrayFormula, cells: arrays, })
  } else if !filled.is_empty() {
    Some({ kind: Filled, cells: filled, })
  } else {
    None
  }
}

///|
/// 結合を、足した順に返す。
pub fn Sheet::merges(self : Sheet) -> Array[Range] {
  self.merges.copy()
}

///|
/// セルを含む結合の範囲。
pub fn Sheet::merge_at(self : Sheet, at : CellRef) -> Range? {
  for m in self.merges {
    if m.contains(at) {
      return Some(m)
    }
  }
  None
}

///|
pub fn Sheet::name(self : Sheet) -> String {
  self.name
}

///|
pub fn Sheet::visibility(self : Sheet) -> SheetVisibility {
  self.visibility
}

///|
pub fn Sheet::set_visibility(self : Sheet, v : SheetVisibility) -> Unit {
  self.visibility = v
}

///|
pub fn Sheet::kind(self : Sheet) -> SheetKind {
  self.kind
}

///|
pub fn Sheet::set_kind(self : Sheet, kind : SheetKind) -> Unit {
  self.kind = kind
}

///|
/// 開いたファイルで、シートが図を持っていたか（Sheet の has_drawings の欄）。
/// FIXME: 行と列の削除で図が丸ごと消えるときに Excel が図も消すかは確かめていない。開いたときの事実のまま変えないので、
/// 間違えるなら「図を持つ」の向き
pub fn Sheet::has_drawings(self : Sheet) -> Bool {
  self.has_drawings
}

///|
pub fn Sheet::freeze(self : Sheet) -> Freeze? {
  self.freeze
}

///|
/// 行と列を固定する。None で固定を外す。負の数と上限を超える数は断る。
pub fn Sheet::set_freeze(self : Sheet, f : Freeze?) -> Result[Unit, ModelError] {
  match f {
    Some({ rows: 0, cols: 0, }) =>
      // 「固定しない」は None だけで表す。
      Err(OutOfBounds("freeze rows=0 cols=0"))
    Some({ rows, cols, }) if rows < 0 ||
      rows >= MAX_ROWS ||
      cols < 0 ||
      cols >= MAX_COLS => Err(OutOfBounds("freeze rows=\{rows} cols=\{cols}"))
    _ => {
      self.freeze = f
      Ok(())
    }
  }
}

///|
pub fn Sheet::auto_filter(self : Sheet) -> AutoFilter? {
  self.auto_filter
}

///|
fn Sheet::set_auto_filter(
  self : Sheet,
  f : AutoFilter?,
) -> Result[Unit, ModelError] {
  match f {
    Some(af) =>
      match check_range(af.range) {
        Err(e) => return Err(e)
        Ok(_) => ()
      }
    None => ()
  }
  self.auto_filter = f
  Ok(())
}

///|
pub fn Sheet::default_row_height(self : Sheet) -> Double {
  self.default_row_height
}

///|
pub fn Sheet::set_default_row_height(self : Sheet, h : Double) -> Unit {
  self.default_row_height = h
}

///|
pub fn Sheet::default_col_width(self : Sheet) -> Double? {
  self.default_col_width
}

///|
pub fn Sheet::set_default_col_width(self : Sheet, w : Double?) -> Unit {
  self.default_col_width = w
}

///|
fn check_ranges(ranges : Array[Range]) -> Result[Unit, ModelError] {
  if ranges.length() == 0 {
    return Err(EmptyRanges)
  }
  for r in ranges {
    match check_range(r) {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
  }
  Ok(())
}

///|
/// 条件付き書式を足す。範囲が空か、上限の外なら断る。dxf の番号はブックの書式の表にあるので、
/// ここでは確かめず、評価のときに CfFailure として返す。
pub fn Sheet::add_conditional_format(
  self : Sheet,
  cf : ConditionalFormat,
) -> Result[Unit, ModelError] {
  match check_ranges(cf.ranges) {
    Err(e) => Err(e)
    Ok(_) => {
      self.conditional_formats.push(cf)
      Ok(())
    }
  }
}

///|
pub fn Sheet::conditional_formats(self : Sheet) -> Array[ConditionalFormat] {
  self.conditional_formats.copy()
}

///|
/// 入力規則を足す。範囲が空か、上限の外なら断る。
pub fn Sheet::add_validation(
  self : Sheet,
  v : DataValidation,
) -> Result[Unit, ModelError] {
  match check_ranges(v.ranges) {
    Err(e) => Err(e)
    Ok(_) => {
      self.validations.push(v)
      Ok(())
    }
  }
}

///|
pub fn Sheet::validations(self : Sheet) -> Array[DataValidation] {
  self.validations.copy()
}
