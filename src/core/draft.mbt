///|
/// ブックに入る前のシート。ファイルを読む途中、テストで組むシート、保存と確かめのために部品から読み直す写しが使う。
/// セルと式、隠れ（行と列の情報も隠れを持つ）、オートフィルター、結合、行の編集は、ブックに入る前なら下書きで、ブックに入った後は
/// セルの書き込み口（CellWriter）で書く。Sheet と Workbook の同じ口はパッケージの外に出さない。
/// WHY 分ける: ブックに入ったシートのセルを直に書くと、Calc の依存の逆引きが古くなり、下流のセルが再計算されない
/// （隠れとフィルターでは SUBTOTAL と AGGREGATE が古い値のまま残り、結合ではこぼれる式が #SPILL! のまま残るか、結合へこぼす）。
/// 読む口と、依存に関わらない書式、大きさ、規則の口は、SheetDraft::sheet が返すシートのものを使う。
pub struct SheetDraft {
  priv sheet : Sheet
  /// Workbook::add_sheet でブックに入れたか。入れた後の書き込みはブックのシートを変えるので止める
  priv mut added : Bool
}

///|
pub fn SheetDraft::new(name : String) -> SheetDraft {
  { sheet: Sheet::new(name), added: false, }
}

///|
/// 下書きの中のシート。読む口と、依存に関わらない口（書式、大きさ、規則）に使う。
pub fn SheetDraft::sheet(self : SheetDraft) -> Sheet {
  self.sheet
}

///|
/// ブックに入れた下書きに書こうとしたら止める。
fn SheetDraft::writable(self : SheetDraft) -> Sheet {
  guard !self.added else {
    abort(
      "ブックに入れた下書き（\{self.sheet.name()}）に書こうとした。ブックのシートは CellWriter で書く",
    )
  }
  self.sheet
}

///|
pub fn SheetDraft::set(
  self : SheetDraft,
  at : CellRef,
  cell : Cell,
) -> Result[Unit, ModelError] {
  self.writable().set(at, cell)
}

///|
pub fn SheetDraft::remove(self : SheetDraft, at : CellRef) -> Unit {
  self.writable().remove(at)
}

///|
/// シートが図を持つかの事実を書く。ファイルを読む口が、部品を見て決める（Sheet::has_drawings）。
pub fn SheetDraft::set_has_drawings(self : SheetDraft, has : Bool) -> Unit {
  self.writable().has_drawings = has
}

///|
/// ファイルを読む間に、行ごとに書式だけのセルを足す口。取った後にその行がシートから外れると、RowWriter は書くときに止まる。
pub fn SheetDraft::row_writer(self : SheetDraft, row : Int32) -> RowWriter {
  let sheet = self.writable()
  {
    draft: self,
    detached: sheet.rows_detached,
    row,
    data: sheet.rows.get(row),
  }
}

///|
/// 行の情報（高さ、書式、隠れ）を置く。None を渡すと消す。
pub fn SheetDraft::set_row_info(
  self : SheetDraft,
  row : Int32,
  info : RowInfo?,
) -> Result[Unit, ModelError] {
  self.writable().set_row_info(row, info)
}

///|
/// 列の情報（幅、書式、隠れ）を足す。すでにある列の情報と重なれば断る。
pub fn SheetDraft::add_columns(
  self : SheetDraft,
  info : ColumnInfo,
) -> Result[Unit, ModelError] {
  self.writable().add_columns(info)
}

///|
pub fn SheetDraft::set_row_hidden(
  self : SheetDraft,
  first : Int32,
  last : Int32,
  hidden : Bool,
) -> Result[Unit, ModelError] {
  self.writable().set_row_hidden(first, last, hidden)
}

///|
pub fn SheetDraft::set_column_hidden(
  self : SheetDraft,
  min : Int32,
  max : Int32,
  hidden : Bool,
) -> Result[Unit, ModelError] {
  self.writable().set_column_hidden(min, max, hidden)
}

///|
pub fn SheetDraft::set_auto_filter(
  self : SheetDraft,
  f : AutoFilter?,
) -> Result[Unit, ModelError] {
  self.writable().set_auto_filter(f)
}

///|
/// 結合を足す。ブックに入った後は Calc::merge で足す（結合はこぼれる式を塞ぐ）。
pub fn SheetDraft::add_merge(
  self : SheetDraft,
  r : Range,
) -> Result[Unit, ModelError] {
  self.writable().add_merge(r)
}

///|
/// 結合を外す。ブックに入った後は Calc::unmerge で外す（塞がれたこぼれる式がこぼし直す）。
pub fn SheetDraft::remove_merge(self : SheetDraft, r : Range) -> Unit {
  self.writable().remove_merge(r)
}

///|
pub fn SheetDraft::apply_line_edit(
  self : SheetDraft,
  edited : String,
  edit : LineEdit,
  rewrite : FormulaRewrite,
  shift? : FormulaShift,
) -> Result[Unit, ModelError] {
  self.writable().apply_line_edit(edited, edit, rewrite, shift?)
}

///|
pub fn SheetDraft::rewrite_formulas(
  self : SheetDraft,
  rewrite : FormulaRewrite,
) -> Result[Array[CellRef], ModelError] {
  self.writable().rewrite_formulas(rewrite)
}

///|
/// 下書きを末尾のシートとしてブックに入れ、入ったシートを返す。名前が使えなければ断り、下書きは入れないまま残す。
/// 入れた下書きをもう一度渡したら止める。Calc が書き込み口を取った後も止める（下書きの式が依存のグラフに載らないため。
/// 計算の後にシートを足すのは、Calc::apply の Sheet(Add(..))）。
pub fn Workbook::add_sheet(
  self : Workbook,
  draft : SheetDraft,
) -> Result[Sheet, ModelError] {
  guard !self.writer_claimed else {
    abort(
      "Calc が書き込み口を持つブックに、下書き（\{draft.sheet.name()}）を入れようとした。シートは Calc::apply で足す",
    )
  }
  let sheet = draft.writable()
  match self.push_sheet(sheet) {
    Ok(_) => {
      draft.added = true
      Ok(sheet)
    }
    Err(e) => Err(e)
  }
}

///|
/// ブックに入ったシートのセルと式、隠れ、オートフィルターを書き、番地のずれる編集を当てる口。外のパッケージでは組めない。
/// 2 種類ある。
/// - Calc の書き込み口（Workbook::claim_writer）: 1 つのブックに 1 つで、Calc が持つ。Calc は書いたセルの下流を計算し直し、
///   依存の逆引きを保つ。動いているサーバーのブックは、これだけで書く
/// - 組み立ての書き込み口（Workbook::setup_writer）: Calc を作る前にブックを組み立てるテストが使う（scripts/lint.sh がほかを止める）。
///   Calc が書き込み口を取った後は、書くと止める（Calc の知らない書き込みで、依存が古くなるため）
pub struct CellWriter {
  priv book : Workbook
  /// Calc の書き込み口か
  priv calc : Bool
}

///|
/// Calc の書き込み口を渡す。1 つのブックで 1 回だけで、2 回目は止める（2 つの Calc が同じブックを書くと、片方の依存が古くなる）。
/// Calc::new だけが呼ぶ。
pub fn Workbook::claim_writer(self : Workbook) -> CellWriter {
  guard !self.writer_claimed else {
    abort(
      "ブックのセルの書き込み口（CellWriter）を 2 回渡そうとした",
    )
  }
  self.writer_claimed = true
  { book: self, calc: true, }
}

///|
/// Calc を作る前にブックを組み立てる書き込み口を渡す。何度でも取れる。Calc が書き込み口を取った後に呼ぶか、取った書き込み口で
/// 書くと止める。サーバーの口やコマンドの書き込みには使わない（Calc::set_cell などの Calc の口を通す）。
pub fn Workbook::setup_writer(self : Workbook) -> CellWriter {
  let w = { book: self, calc: false, }
  w.live() |> ignore
  w
}

///|
/// 書けるブック。組み立ての書き込み口で、Calc がもう書き込み口を取っていたら止める。
fn CellWriter::live(self : CellWriter) -> Workbook {
  guard self.calc || !self.book.writer_claimed else {
    abort(
      "Calc が書き込み口を持つブックを、組み立ての書き込み口（setup_writer）で書こうとした。Calc の口で書く",
    )
  }
  self.book
}

///|
/// sheet がこの書き込み口のブックのシートなら、それを返す。ほかのブックか下書きのシートなら止める。
/// シートの数は多くても数十なので、書くたびに並びをたどる。
fn CellWriter::owned(self : CellWriter, sheet : Sheet) -> Sheet {
  guard self.live().sheets.iter().any(s => physical_equal(s, sheet)) else {
    abort(
      "セルの書き込み口が、ブックに無いシート（\{sheet.name()}）に書こうとした",
    )
  }
  sheet
}

///|
pub fn CellWriter::set(
  self : CellWriter,
  sheet : Sheet,
  at : CellRef,
  cell : Cell,
) -> Result[Unit, ModelError] {
  self.owned(sheet).set(at, cell)
}

///|
pub fn CellWriter::remove(
  self : CellWriter,
  sheet : Sheet,
  at : CellRef,
) -> Unit {
  self.owned(sheet).remove(at)
}

///|
/// 行の情報（高さ、書式、隠れ）を置く。None を渡すと消す。
/// 組み立て用（setup_writer で開いた xlsx のブックを組むテスト）。Calc の口からは呼ばない（隠れは Calc::set_hidden を通す）。
pub fn CellWriter::set_row_info(
  self : CellWriter,
  sheet : Sheet,
  row : Int32,
  info : RowInfo?,
) -> Result[Unit, ModelError] {
  self.owned(sheet).set_row_info(row, info)
}

///|
/// 列の情報（幅、書式、隠れ）を足す。すでにある列の情報と重なれば断る。
/// 組み立て用（setup_writer で開いた xlsx のブックを組むテスト）。Calc の口からは呼ばない（隠れは Calc::set_hidden を通す）。
pub fn CellWriter::add_columns(
  self : CellWriter,
  sheet : Sheet,
  info : ColumnInfo,
) -> Result[Unit, ModelError] {
  self.owned(sheet).add_columns(info)
}

///|
pub fn CellWriter::set_row_hidden(
  self : CellWriter,
  sheet : Sheet,
  first : Int32,
  last : Int32,
  hidden : Bool,
) -> Result[Unit, ModelError] {
  self.owned(sheet).set_row_hidden(first, last, hidden)
}

///|
pub fn CellWriter::set_column_hidden(
  self : CellWriter,
  sheet : Sheet,
  min : Int32,
  max : Int32,
  hidden : Bool,
) -> Result[Unit, ModelError] {
  self.owned(sheet).set_column_hidden(min, max, hidden)
}

///|
/// Sheet::set_hidden_spans。全部の範囲を確かめてから書く。
pub fn CellWriter::set_hidden_spans(
  self : CellWriter,
  sheet : Sheet,
  axis : Axis,
  spans : Array[(Int32, Int32)],
  hidden : Bool,
) -> Result[Unit, ModelError] {
  self.owned(sheet).set_hidden_spans(axis, spans, hidden)
}

///|
pub fn CellWriter::set_auto_filter(
  self : CellWriter,
  sheet : Sheet,
  f : AutoFilter?,
) -> Result[Unit, ModelError] {
  self.owned(sheet).set_auto_filter(f)
}

///|
/// 結合を足す。結合はこぼれる式を塞ぐので、ブックのシートの結合は Calc::merge を通して書く。
pub fn CellWriter::add_merge(
  self : CellWriter,
  sheet : Sheet,
  r : Range,
) -> Result[Unit, ModelError] {
  self.owned(sheet).add_merge(r)
}

///|
/// 結合を外す。塞がれていたこぼれる式がこぼし直すので、ブックのシートの結合は Calc::unmerge を通して外す。
pub fn CellWriter::remove_merge(
  self : CellWriter,
  sheet : Sheet,
  r : Range,
) -> Unit {
  self.owned(sheet).remove_merge(r)
}

///|
pub fn CellWriter::write_table_header(
  self : CellWriter,
  sheet : Sheet,
  at : CellRef,
  cell : Cell,
) -> Result[(Cell, ColumnRename?), ModelError] {
  self.owned(sheet).write_table_header(at, cell)
}

///|
pub fn CellWriter::apply(
  self : CellWriter,
  edit : BookEdit,
  rw : Rewrites,
  reach~ : MoveReach = Everywhere,
) -> Result[EditReport, ModelError] {
  self.live().apply(edit, rw, reach~)
}

///|
pub fn CellWriter::apply_with_undo(
  self : CellWriter,
  edit : BookEdit,
  rw : Rewrites,
  reach~ : MoveReach = Everywhere,
) -> Result[(EditReport, Restorable?), ModelError] {
  self.live().apply_with_undo(edit, rw, reach~)
}

///|
pub fn CellWriter::undo(
  self : CellWriter,
  r : Restorable,
  rw : Rewrites,
  reach~ : MoveReach = Everywhere,
) -> Result[(EditReport, Array[NotRestored]), ModelError] {
  self.live().undo(r, rw, reach~)
}

///|
pub fn CellWriter::fill_calculated_rows(
  self : CellWriter,
  sheet : String,
  edit : LineEdit,
  shift : FormulaShift,
) -> Result[Array[CellRef], ModelError] {
  self.live().fill_calculated_rows(sheet, edit, shift)
}

///|
pub fn CellWriter::rename_table_column(
  self : CellWriter,
  table : String,
  from : String,
  to : String,
  rewrite : ColumnRewrite,
) -> Result[Array[(String, CellRef)], ModelError] {
  self.live().rename_table_column(table, from, to, rewrite)
}
