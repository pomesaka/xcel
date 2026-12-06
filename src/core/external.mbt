///|
/// 外部のブック。式の `[1]Sheet1!A1` の `[1]` が指す、別のファイルのブック。xlsx では
/// xl/externalLinks/externalLinkN.xml の externalBook で、Excel が保存のときに控えた、そのブックのシート名、名前、
/// 式が読むセルの値を持つ。xcel は外部のファイルを開かず、控えの値を読むだけで、編集では変わらない。
#derive(Debug, Eq)
pub(all) struct ExternalBook {
  /// シート名の並び（sheetNames）。名前の sheet と cells の添え字はこの並びの位置
  sheets : Array[String]
  /// 外部のブックの名前（definedNames）
  names : Array[ExternalName]
  /// シートごとの控え（sheetDataSet）。添え字は sheets と同じ
  cells : Array[ExternalCells]
}

///|
/// 外部のブックの 1 枚のシートの控え。
#derive(Debug, Eq)
pub(all) struct ExternalCells {
  values : Map[CellRef, Value]
  /// Excel が最後に外部のブックを読めなかった（sheetData の refreshError）。控えの値はその前に読んだもの
  refresh_error : Bool
}

///|
/// 外部のブックの定義された名前。refers_to は外部のブックの中の式の綴り（先頭の `=` を除く。`'Defines'!$B$2`）。
#derive(Debug, Eq)
pub(all) struct ExternalName {
  name : String
  /// そのシートに限った名前ならシートの位置（sheetId）。ブック全体の名前なら None
  sheet : Int32?
  refers_to : String
}

///|
/// sheet の名前のシートの位置。大文字小文字を区別しない。
pub fn ExternalBook::sheet_index(self : ExternalBook, sheet : String) -> Int32? {
  let lower = sheet.to_lower()
  for i, s in self.sheets {
    if s.to_lower() == lower {
      return Some(i)
    }
  }
  None
}

///|
/// 控えの値。シートが無ければ None。控えに無いセルは Empty（Excel は空のセルを控えない）だが、外部のブックを読めなかった
/// シート（refresh_error）では #REF!。控えのあるセルは、読めなかったシートでも控えの値。
/// 根拠: Excel が保存した値。公開のテストのブック（formulas の test/test_files/test.xlsx）で、refreshError の
/// シートの控えのあるセル `[1]Sheet1!$A$1` は控えの値、sheetNames にあり refreshError で控えのセルが 1 つも無い
/// シート MISSING の `[2]MISSING!A1` は #REF! だった（2026-12-06 に確かめた）。
/// FIXME: 控えに無いセルが、外部のブックで空のセルか、Excel が控えなかった値のあるセルかは区別できない
pub fn ExternalBook::value(
  self : ExternalBook,
  sheet : String,
  at : CellRef,
) -> Value? {
  self.sheet_index(sheet).map(i => self.cached_value(i, at))
}

///|
/// 範囲の控えの値を行の並びで。シートが無ければ None。clip_rows が真なら下の端を、clip_cols が真なら右の端を、
/// 控えのあるセルの所までに切る（列全体と行全体を 1,048,576 行や 16,384 列の配列にしない）。切っても 1 行 1 列は残す。
pub fn ExternalBook::values(
  self : ExternalBook,
  sheet : String,
  range : Range,
  clip_rows~ : Bool = false,
  clip_cols~ : Bool = false,
) -> Array[Array[Value]]? {
  guard self.sheet_index(sheet) is Some(i) else { return None }
  let mut last_row = range.start.row
  let mut last_col = range.start.col
  if (clip_rows || clip_cols) && self.cells.get(i) is Some(c) {
    for at, _ in c.values {
      last_row = if at.row > last_row { at.row } else { last_row }
      last_col = if at.col > last_col { at.col } else { last_col }
    }
  }
  let end_row = if clip_rows && last_row < range.end.row {
    last_row
  } else {
    range.end.row
  }
  let end_col = if clip_cols && last_col < range.end.col {
    last_col
  } else {
    range.end.col
  }
  let rows = []
  for r = range.start.row; r <= end_row; r = r + 1 {
    let row = []
    for c = range.start.col; c <= end_col; c = c + 1 {
      row.push(self.cached_value(i, { row: r, col: c, }))
    }
    rows.push(row)
  }
  Some(rows)
}

///|
/// i 番目のシートの at の控えの値（value の決まり）。
fn ExternalBook::cached_value(
  self : ExternalBook,
  i : Int32,
  at : CellRef,
) -> Value {
  match self.cells.get(i) {
    Some(c) =>
      match c.values.get(at) {
        Some(v) => v
        None => if c.refresh_error { Error(Ref) } else { Empty }
      }
    None => Empty
  }
}

///|
/// 名前の式の綴り。sheet が Some ならそのシートに限った名前を引き、無ければブック全体の名前を引く（xcel のブックの
/// 名前と同じ決め方。Calc::name_text）。大文字小文字を区別しない。
/// FIXME: 外部のブックに無いシートの名前の sheet は、ブック全体の名前を返す（自分のブックの SheetName と同じ）
pub fn ExternalBook::name_text(
  self : ExternalBook,
  sheet : String?,
  name : String,
) -> String? {
  let lower = name.to_lower()
  let here = sheet.bind(s => self.sheet_index(s))
  let mut global : String? = None
  for n in self.names {
    if n.name.to_lower() != lower {
      continue
    }
    match n.sheet {
      Some(i) if Some(i) == here => return Some(n.refers_to)
      Some(_) => ()
      None => global = Some(n.refers_to)
    }
  }
  global
}

///|
/// 外部のブックを足す。式の番号 `[n]` は足した順の n 番目（1 から）。外部のブックでない外部の参照（DDE、OLE）も
/// 番号を占めるので、None で足す。
pub fn Workbook::add_external(self : Workbook, book : ExternalBook?) -> Unit {
  self.externals.push(book)
}

///|
/// 式の `[n]` が指す外部のブック。番号が範囲の外か、外部のブックでなければ None。
pub fn Workbook::external(self : Workbook, n : Int32) -> ExternalBook? {
  if n < 1 || n > self.externals.length() {
    return None
  }
  self.externals[n - 1]
}
