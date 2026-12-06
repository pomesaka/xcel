///|
/// 値が #REF! になる構造化参照（知らない表と列、見出しか集計の行の無い表の #Headers と #Totals、表の外で
/// 表の名前を省いた形）を持つ式。式の綴りは正しいのに指す先が無く、直さないと壊れたままなので、xcel check がいつも出す。
/// 表のデータの行の外で使った [#This Row] は #VALUE! で、#REF! でないので入れない（同じ式を表の中へ動かせば値が出る）。
/// 指す先の決まりは評価と同じ StructuredRef::resolve だけを通す。
#derive(Eq, Debug)
pub(all) struct BrokenRef {
  /// 式のある場所
  place : BrokenPlace
  /// `=` を付けない式
  formula : String
  /// 指せない理由（人が読む文）
  reason : String
}

///|
/// 壊れた式のある場所。
#derive(Eq, Debug)
pub(all) enum BrokenPlace {
  /// セルの式
  Cell(String, @core.CellRef)
  /// 名前の定義の式
  Name(String)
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
        out.push({ place: Cell(sheet.name(), at), formula: f.text, reason, })
      }
    }
  }
  for d in book.defined_names() {
    guard d.formula.contains("[") else { continue }
    // 名前の定義には式のセルが無いので、表の名前を省いた形は引けない（使うセルで決まる）。named で外す。
    // at は #This Row を決めるのにだけ使い、#This Row の外（ThisRowOutside）はもともと出さないので、どのセルでもよい
    let at : @core.CellRef = { row: 0, col: 0, }
    let lookup = (table : String?) => table.bind(n => book.find_table(n))
    if first_fault(d.formula, lookup, at, named=true) is Some(reason) {
      out.push({ place: Name(d.name), formula: d.formula, reason, })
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
    let table = lookup(r.table).map(st => st.table)
    if r.resolve(table, at) is Err(fault) {
      found = fault_text(r.table, table, fault)
    }
  })
  found
}

///|
/// 指せない理由の文。#REF! にならない ThisRowOutside は None（BrokenRef に入れない）。
fn fault_text(
  name : String?,
  table : @core.Table?,
  fault : @formula.StructuredFault,
) -> String? {
  let shown = match (name, table) {
    (Some(n), _) => n
    (None, Some(t)) => t.name
    (None, None) => ""
  }
  match fault {
    NoTable =>
      match name {
        Some(n) => Some("表 \{n} が無い")
        None =>
          Some(
            "表の名前を省いた構造化参照が、表の外にある",
          )
      }
    NoColumn(c) => Some("表 \{shown} に列 \{c} が無い")
    NoHeaders =>
      Some("表 \{shown} に見出しの行が無いのに #Headers を指す")
    NoTotals =>
      Some("表 \{shown} に集計の行が無いのに #Totals を指す")
    NoData => Some("表 \{shown} にデータの行が無い")
    ThisRowOutside => None
  }
}

///|
/// xcel check の broken_refs。セルなら sheet と at、名前の定義なら name。
pub fn broken_refs_json(list : Array[BrokenRef]) -> Json {
  Json::array(
    list.map(b => {
      let o : Map[String, Json] = Map([])
      match b.place {
        Cell(s, at) => {
          o["sheet"] = Json::string(s)
          o["at"] = Json::string(at.to_a1())
        }
        Name(n) => o["name"] = Json::string(n)
      }
      o["formula"] = Json::string(b.formula)
      o["reason"] = Json::string(b.reason)
      Json::object(o)
    }),
  )
}
