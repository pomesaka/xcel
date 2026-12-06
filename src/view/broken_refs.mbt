///|
/// 置き場所によらず指す先の無い構造化参照（知らない表と列、見出しか集計の行の無い表の #Headers と #Totals）を持つ式。
/// 式の綴りは正しいのに値はいつも #REF! で、直さないと壊れたままなので、xcel check がいつも出す。
/// 表のデータの行の外で使った [#This Row]（#VALUE!）は、式を置いた場所の問題なので入れない。
/// 指す先の決まりは評価と同じ StructuredRef::resolve だけを通す。
#derive(Eq, Debug)
pub(all) struct BrokenRef {
  /// 式のある場所。セルなら (シート, セル)、名前の定義なら None
  cell : (String, @core.CellRef)?
  /// 名前の定義なら、その名前
  name : String?
  /// `=` を付けない式
  formula : String
  /// 指せない理由（人が読む文）
  reason : String
}

///|
/// ブックの全部のセルの式と名前の定義から、指す先の無い構造化参照を持つものを、シートの順、行、列、名前の順に。
pub fn broken_refs(book : @core.Workbook) -> Array[BrokenRef] {
  let out : Array[BrokenRef] = []
  for sheet in book.sheets() {
    let cells = sheet
      .cells()
      .filter(p => p.1.formula is Some(f) && f.text.contains("["))
      .collect()
    cells.sort_by((a, b) => compare((a.0.row, a.0.col), (b.0.row, b.0.col)))
    for p in cells {
      let (at, cell) = p
      guard cell.formula is Some(f) else { continue }
      let lookup = (table : String?) => {
        match table {
          Some(n) => book.find_table(n)
          None => book.table_at(sheet.name(), at)
        }
      }
      if first_fault(f.text, lookup, at) is Some(reason) {
        out.push({
          cell: Some((sheet.name(), at)),
          name: None,
          formula: f.text,
          reason,
        })
      }
    }
  }
  for d in book.defined_names() {
    guard d.formula.contains("[") else { continue }
    // 名前の定義には式のセルが無いので、表の名前を省いた形は引けない（評価のときに使ったセルで決まる）
    let lookup = (table : String?) => {
      match table {
        Some(n) => book.find_table(n)
        None => None
      }
    }
    let here : @core.CellRef = { row: 0, col: 0, }
    if first_fault(d.formula, lookup, here, named=true) is Some(reason) {
      out.push({ cell: None, name: Some(d.name), formula: d.formula, reason, })
    }
  }
  out
}

///|
/// 式の中で最初に指せない構造化参照の理由。式が読めなければ None（読めない式は別の所で知らせる）。
/// named なら、表の名前を省いた形は見ない。
fn first_fault(
  text : String,
  lookup : (String?) -> @core.SheetTable?,
  at : @core.CellRef,
  named~ : Bool = false,
) -> String? {
  let expr = @formula.parse(text) catch { _ => return None }
  let mut found : String? = None
  expr.each_structured(r => {
    guard found is None && !(named && r.table is None) else { return }
    let table = match lookup(r.table) {
      Some(st) => Some(st.table)
      None => None
    }
    match r.resolve(table, at) {
      Ok(_) | Err(ThisRowOutside) => ()
      Err(fault) => found = Some(fault_text(r.table, table, fault))
    }
  })
  found
}

///|
fn fault_text(
  name : String?,
  table : @core.Table?,
  fault : @formula.StructuredFault,
) -> String {
  let shown = match (name, table) {
    (Some(n), _) => n
    (None, Some(t)) => t.name
    (None, None) => ""
  }
  match fault {
    NoTable =>
      match name {
        Some(n) => "表 \{n} が無い"
        None =>
          "表の名前を省いた構造化参照が、表の外にある"
      }
    NoColumn(c) => "表 \{shown} に列 \{c} が無い"
    NoHeaders =>
      "表 \{shown} に見出しの行が無いのに #Headers を指す"
    NoTotals => "表 \{shown} に集計の行が無いのに #Totals を指す"
    NoData => "表 \{shown} にデータの行が無い"
    ThisRowOutside => ""
  }
}

///|
/// xcel check の broken_refs。
pub fn broken_refs_json(list : Array[BrokenRef]) -> Json {
  Json::array(
    list.map(b => {
      let o : Map[String, Json] = Map([])
      match b.cell {
        Some((s, at)) => {
          o["sheet"] = Json::string(s)
          o["at"] = Json::string(at.to_a1())
        }
        None => ()
      }
      match b.name {
        Some(n) => o["name"] = Json::string(n)
        None => ()
      }
      o["formula"] = Json::string(b.formula)
      o["reason"] = Json::string(b.reason)
      Json::object(o)
    }),
  )
}
