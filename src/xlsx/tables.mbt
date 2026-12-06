///|
/// 1 つの表の部品。式で使う名前は displayName（[MS-XLSX] Formulas の table-name）。無ければ name。
fn[P : PartSource] read_table_model(
  archive : P,
  part : String,
) -> @core.Table raise XlsxError {
  let root = parse_part(archive, part)
  let named = match root.attr("displayName") {
    Some(n) => Some(n)
    None => root.attr("name")
  }
  guard named is Some(name) else {
    raise fail(part, "a table without displayName")
  }
  let columns = []
  if child(root, "tableColumns") is Some(cols) {
    for c in children(cols, "tableColumn") {
      guard c.attr("name") is Some(n) else {
        raise fail(part, "a tableColumn without name")
      }
      columns.push(@core.TableColumn::{
        name: decode_xstring(n),
        calculated: child(c, "calculatedColumnFormula").map(f => f.text()),
        totals_formula: child(c, "totalsRowFormula").map(f => f.text()),
      })
    }
  }
  {
    name,
    range: range_attr(part, root, "ref"),
    header_rows: attr_int(part, root, "headerRowCount").unwrap_or(1),
    totals_rows: attr_int(part, root, "totalsRowCount").unwrap_or(0),
    columns,
  }
}
