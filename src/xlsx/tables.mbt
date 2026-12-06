///|
/// 1 つの表の部品を、書いてあるとおりに読む。式で使う名前は displayName（[MS-XLSX] Formulas の table-name）、無ければ name、
/// どちらも無ければ空。tableColumn に name が無ければ空の名前の列。モデルの決まり（名前が空でない、列の数が範囲の幅と同じ、
/// 列の名前が重ならない）に合うかは、使う側が確かめる（モデルは Workbook::add_table、位置の書き戻しは read_placed）。
/// 表の autoFilter は条件（filterColumn）まで読む。ref が無いか読めない部品だけを断る。
fn[P : PartSource] read_table_part(
  archive : P,
  part : String,
) -> @core.Table raise XlsxError {
  let root = parse_part(archive, part)
  let name = match root.attr("displayName") {
    Some(n) => n
    None => root.attr("name").unwrap_or("")
  }
  let columns = []
  if child(root, "tableColumns") is Some(cols) {
    for c in children(cols, "tableColumn") {
      columns.push(@core.TableColumn::{
        name: decode_xstring(c.attr("name").unwrap_or("")),
        calculated: child(c, "calculatedColumnFormula").map(f => f.text()),
        totals_formula: child(c, "totalsRowFormula").map(f => f.text()),
      })
    }
  }
  // ref の無い autoFilter は範囲が分からないので読まない（保存の save_table も触らない）
  let auto_filter = match child(root, "autoFilter") {
    Some(e) =>
      match e.attr("ref").bind(r => @core.Range::parse(r)) {
        Some(range) =>
          Some(@core.AutoFilter::{ range, columns: filter_columns(part, e), })
        None => None
      }
    None => None
  }
  {
    name,
    range: range_attr(part, root, "ref"),
    header_rows: attr_int(part, root, "headerRowCount").unwrap_or(1),
    totals_rows: attr_int(part, root, "totalsRowCount").unwrap_or(0),
    columns,
    auto_filter,
  }
}
