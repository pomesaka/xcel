///|
/// ブックに入る前のシート。ファイルを読む途中、テストで組むシート、保存と確かめのために部品から読み直す写しが使う。
/// セルと式、隠れ、オートフィルター、行の編集は、ブックに入る前なら下書きで、ブックに入った後は書き手（CellWriter）で書く。
/// FIXME: 今は Sheet と Workbook の同じ口も pub のままで、下書きと書き手を通らずに書ける。xlsx、testbook、calc を
/// 下書きと書き手に移した後に pub を外す。
/// WHY 分ける: ブックに入ったシートのセルを直に書くと、Calc の依存の逆引きが古くなり、下流のセルが再計算されない
/// （隠れとフィルターでは SUBTOTAL と AGGREGATE が古い値のまま残る）。
/// 読む口と、依存に関わらない書式、結合、大きさ、規則の口は、SheetDraft::sheet が返すシートのものを使う。
pub struct SheetDraft {
  priv sheet : Sheet
  /// Workbook::add_draft でブックに入れたか。入れた後の書き込みはブックのシートを変えるので止める
  priv mut added : Bool
}

///|
pub fn SheetDraft::new(name : String) -> SheetDraft {
  { sheet: Sheet::new(name), added: false, }
}

///|
/// 下書きの中のシート。読む口と、依存に関わらない口（書式、結合、大きさ、規則）に使う。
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
/// ファイルを読む間に、行ごとにセルを足す口。
pub fn SheetDraft::row_writer(self : SheetDraft, row : Int32) -> RowWriter {
  self.writable().row_writer(row)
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
/// 入れた下書きをもう一度渡したら止める。
pub fn Workbook::add_draft(
  self : Workbook,
  draft : SheetDraft,
) -> Result[Sheet, ModelError] {
  let sheet = draft.writable()
  match self.add_sheet(sheet) {
    Ok(_) => {
      draft.added = true
      Ok(sheet)
    }
    Err(e) => Err(e)
  }
}

///|
/// ブックに入ったシートのセルと式、隠れ、オートフィルターを書き、番地のずれる編集を当てる口。1 つのブックに 1 つで、
/// Calc が持つ（Calc は書いたセルの下流を計算し直し、依存の逆引きを保つ）。外のパッケージでは組めない。
pub struct CellWriter {
  priv book : Workbook
}

///|
/// ブックの書き手を渡す。1 つのブックで 1 回だけで、2 回目は止める（2 つの Calc が同じブックを書くと、片方の依存が古くなる）。
pub fn Workbook::claim_writer(self : Workbook) -> CellWriter {
  guard !self.writer_claimed else {
    abort("ブックの書き手（CellWriter）を 2 回渡そうとした")
  }
  self.writer_claimed = true
  { book: self, }
}

///|
/// sheet がこの書き手のブックのシートなら、それを返す。ほかのブックか下書きのシートなら止める。
/// シートの数は多くても数十なので、書くたびに並びをたどる。
fn CellWriter::owned(self : CellWriter, sheet : Sheet) -> Sheet {
  guard self.book.sheets.iter().any(s => physical_equal(s, sheet)) else {
    abort(
      "ブックの書き手が、ブックに無いシート（\{sheet.name()}）に書こうとした",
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
pub fn CellWriter::set_auto_filter(
  self : CellWriter,
  sheet : Sheet,
  f : AutoFilter?,
) -> Result[Unit, ModelError] {
  self.owned(sheet).set_auto_filter(f)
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
  self.book.apply(edit, rw, reach~)
}

///|
pub fn CellWriter::apply_with_undo(
  self : CellWriter,
  edit : BookEdit,
  rw : Rewrites,
  reach~ : MoveReach = Everywhere,
) -> Result[(EditReport, Restorable?), ModelError] {
  self.book.apply_with_undo(edit, rw, reach~)
}

///|
pub fn CellWriter::undo(
  self : CellWriter,
  r : Restorable,
  rw : Rewrites,
  reach~ : MoveReach = Everywhere,
) -> Result[(EditReport, Array[NotRestored]), ModelError] {
  self.book.undo(r, rw, reach~)
}

///|
pub fn CellWriter::fill_calculated_rows(
  self : CellWriter,
  sheet : String,
  edit : LineEdit,
  shift : FormulaShift,
) -> Result[Array[CellRef], ModelError] {
  self.book.fill_calculated_rows(sheet, edit, shift)
}

///|
pub fn CellWriter::rename_table_column(
  self : CellWriter,
  table : String,
  from : String,
  to : String,
  rewrite : ColumnRewrite,
) -> Result[Array[(String, CellRef)], ModelError] {
  self.book.rename_table_column(table, from, to, rewrite)
}
