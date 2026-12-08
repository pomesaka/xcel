///|
/// 日付のシリアル値の基準。xlsx の `<workbookPr date1904="1">`。
#derive(Eq, Debug)
pub(all) enum DateSystem {
  Date1900
  /// 1904-01-01 をシリアル値 0 とする。1900 年基準のシリアル値は、これに 1462 を足した値。
  Date1904
}

///|
/// この基準のシリアル値を、date.mbt の関数が読む 1900 年基準のシリアル値にする。
pub fn DateSystem::to_1900(self : DateSystem, serial : Double) -> Double {
  match self {
    Date1900 => serial
    Date1904 => serial + 1462.0
  }
}

///|
/// 1900 年基準のシリアル値を、この基準のシリアル値にする。
pub fn DateSystem::from_1900(self : DateSystem, serial : Double) -> Double {
  match self {
    Date1900 => serial
    Date1904 => serial - 1462.0
  }
}

///|
/// 名前の定義。xlsx の `<definedName>`。
#derive(Eq, Debug)
pub(all) struct DefinedName {
  name : String
  /// シートだけで使える名前なら、そのシートの位置（0 から）。ブック全体なら None。
  local_sheet : Int32?
  /// `=` を付けない式。`Sheet1!$A$1:$A$9` など。
  formula : String
  hidden : Bool
}

///|
/// ブック。シートの並び、書式の表、名前の定義を持つ。
pub struct Workbook {
  priv sheets : Array[Sheet]
  styles : StyleTable
  /// add_defined_name で足す。
  priv defined_names : Array[DefinedName]
  priv mut date_system : DateSystem
  /// Workbook::apply で当てた番地を変える編集。当てた順。保存は行の編集とシートの編集を開いたときの部品に当て直し、
  /// 範囲の移動と並べ替えは数だけを見る（当て直さず、比べで書く。行の編集の当て直しが移動の前の位置で断らないかを、
  /// xlsx の入口の確かめが見るのに使う）
  priv history : Array[BookEdit]
  /// 外部のブック。式の `[n]` の n 番目が n - 1 番目。外部のブックでない外部の参照は None（external.mbt）
  priv externals : Array[ExternalBook?]
  /// セルの書き込み口（CellWriter）を渡したか。Workbook::claim_writer が 1 回だけ渡す
  priv mut writer_claimed : Bool
}

///|
pub fn Workbook::new() -> Workbook {
  {
    sheets: [],
    styles: StyleTable::new(),
    defined_names: [],
    date_system: Date1900,
    history: [],
    externals: [],
    writer_claimed: false,
  }
}

///|
/// Excel がシートの名前に許さない文字。
let forbidden_sheet_chars : Array[Char] = ['\\', '/', '?', '*', '[', ']', ':']

///|
/// シートの名前が Excel の決まりに合うか。
pub fn is_valid_sheet_name(name : String) -> Bool {
  let n = name.length()
  n >= 1 &&
  n <= 31 &&
  !name.has_prefix("'") &&
  !name.has_suffix("'") &&
  !name.iter().any(fn(c) { forbidden_sheet_chars.contains(c) })
}

///|
/// シートの名前を比べる鍵。大文字と小文字を区別しない。find_index と、restore の重なりの検査（@view.parse_restore）がこれを通す。
/// FIXME: ほかにシートの名前を直に to_lower で比べる所（xcel-serve、formula、comment、web）をこれに寄せる
/// FIXME: String::to_lower は ASCII しか変えない（MoonBit 1.0.0-rc1）。Excel と違い、Ä と ä は別のシートになる
pub fn sheet_name_key(name : String) -> String {
  name.to_lower()
}

///|
fn Workbook::find_index(self : Workbook, name : String) -> Int32? {
  let key = sheet_name_key(name)
  for i, s in self.sheets {
    if sheet_name_key(s.name()) == key {
      return Some(i)
    }
  }
  None
}

///|
/// シートを末尾に足し、その位置を返す。名前が決まりに合わないか、ほかのシートと重なれば断る。
/// 外からは、下書きを入れる Workbook::add_sheet を通す。
fn Workbook::push_sheet(
  self : Workbook,
  sheet : Sheet,
) -> Result[Int32, ModelError] {
  if self.check_sheet_name(sheet.name(), None) is Err(e) {
    return Err(e)
  }
  self.sheets.push(sheet)
  Ok(self.sheets.length() - 1)
}

///|
/// シートの名前が Excel の決まりに合い、except の位置のほかのシートと重ならない（大文字と小文字は区別しない）か。
fn Workbook::check_sheet_name(
  self : Workbook,
  name : String,
  except : Int32?,
) -> Result[Unit, ModelError] {
  guard is_valid_sheet_name(name) else { return Err(InvalidSheetName(name)) }
  match self.find_index(name) {
    Some(k) if Some(k) != except => Err(DuplicateSheetName(name))
    _ => Ok(())
  }
}

///|
/// シートの名前を変える。式の中のシートの名前は書き換えない（数式の担当がする）。
pub fn CellWriter::rename_sheet(
  self : CellWriter,
  index : Int32,
  name : String,
) -> Result[Unit, ModelError] {
  guard index >= 0 && index < self.live().sheets.length() else {
    return Err(OutOfBounds("sheet=\{index}"))
  }
  if self.live().check_sheet_name(name, Some(index)) is Err(e) {
    return Err(e)
  }
  self.live().sheets[index].name = name
  Ok(())
}

///|
pub fn Workbook::sheet_count(self : Workbook) -> Int32 {
  self.sheets.length()
}

///|
pub fn Workbook::sheet_at(self : Workbook, index : Int32) -> Sheet? {
  self.sheets.get(index)
}

///|
/// 名前でシートを引く。大文字と小文字は区別しない（Excel と同じ）。
pub fn Workbook::sheet(self : Workbook, name : String) -> Sheet? {
  match self.find_index(name) {
    Some(i) => Some(self.sheets[i])
    None => None
  }
}

///|
/// シートの位置。
pub fn Workbook::sheet_index(self : Workbook, name : String) -> Int32? {
  self.find_index(name)
}

///|
/// シートを並びの順に返す。
pub fn Workbook::sheets(self : Workbook) -> Array[Sheet] {
  self.sheets.copy()
}

///|
/// 1904 年基準のブックの日付を、date.mbt の関数が読む 1900 年基準のシリアル値にする。
pub fn Workbook::to_1900_serial(self : Workbook, serial : Double) -> Double {
  self.date_system.to_1900(serial)
}

///|
/// セルを、セルの書式の表示の形式で表示の文字にする。セルが無ければ空の文字。
/// ロケールは StyleTable::locale を使う。書式の番号が無いか、表示の形式が読めなければ Err。
pub fn Workbook::display(
  self : Workbook,
  sheet : Sheet,
  at : CellRef,
) -> Result[Display, NumFmtError] {
  guard sheet.get(at) is Some(cell) else {
    return Ok({ text: "", color: None, })
  }
  self.display_value(cell.style, cell.value)
}

///|
/// 値 v を、書式の番号 style の表示の形式で表示の文字にする（display と同じ決まりで、セルの今の値でない値を見せる。
/// 変更の一覧の、書き込みの前の値など）。書式の番号が無いか、表示の形式が読めなければ Err。
pub fn Workbook::display_value(
  self : Workbook,
  style : Int32,
  v : Value,
) -> Result[Display, NumFmtError] {
  match self.styles.num_fmt_of(style) {
    Err(e) => Err(e)
    Ok(nf) =>
      Ok(
        nf.format(v, locale=self.styles.locale(), date_system=self.date_system),
      )
  }
}

///|
pub fn Workbook::date_system(self : Workbook) -> DateSystem {
  self.date_system
}

///|
pub fn Workbook::set_date_system(self : Workbook, d : DateSystem) -> Unit {
  self.date_system = d
}

///|
/// 名前の定義を足す。local_sheet がシートの範囲の外か、同じ範囲（ブック全体か同じシート）に
/// 同じ名前（大文字と小文字は区別しない）があれば断る。
/// Calc が書き込み口を取った後に呼ぶと止める（add_sheet と同じ）。Calc は名前の式を作るときに読む（src/calc の
/// register.mbt、name_readers.mbt）ので、後から足すと名前を使う式が古いまま残る。Calc の後に名前が変わるのは、シートの
/// 名前の変更と削除（Calc::apply）だけ
pub fn Workbook::add_defined_name(
  self : Workbook,
  d : DefinedName,
) -> Result[Unit, ModelError] {
  guard !self.writer_claimed else {
    abort(
      "Calc が書き込み口を持つブックに、名前（\{d.name}）を足そうとした。名前は Calc を作る前に足す",
    )
  }
  match d.local_sheet {
    Some(i) if i < 0 || i >= self.sheets.length() =>
      return Err(OutOfBounds("definedName \{d.name} の localSheetId \{i}"))
    _ => ()
  }
  let lower = d.name.to_lower()
  for e in self.defined_names {
    if e.local_sheet == d.local_sheet && e.name.to_lower() == lower {
      return Err(DuplicateDefinedName(d.name))
    }
  }
  self.defined_names.push(d)
  Ok(())
}

///|
pub fn Workbook::defined_names(self : Workbook) -> Array[DefinedName] {
  self.defined_names.copy()
}
