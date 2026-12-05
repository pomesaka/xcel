///|
/// セルの付加情報の部品（xl/metadata.xml）のうち、動的配列の印（XLDAPR）だけを扱う。
///
/// Excel はこぼれる式の持ち主のセルに `cm`（cellMetadata の、1 から数える番号。[MS-OI29500] 2.1.590）を付け、
/// その項目の `<rc t v>` が、metadataTypes の t 番目（1 から）の型と、その型の futureMetadata の v 番目（0 から）の
/// `<bk>` を指す。型の名前が XLDAPR で、その bk の `xda:dynamicArrayProperties` が `fDynamic="1"` なら動的配列
/// （[MS-XLSX] 2.2.4.4、CT_DynamicArrayProperties）。

///|
/// 開いたブックの、動的配列の印の控え。
priv struct DynamicMeta {
  /// metadata.xml の部品の名前。無ければ None
  part : String?
  /// 動的配列を表す cm の値（1 から数える）。開いたときの metadata.xml から読む
  cells : Array[Int32]
}

///|
let dynamic_array_ns = "http://schemas.microsoft.com/office/spreadsheetml/2017/dynamicarray"

///|
/// futureMetadata の ext の uri（[MS-XLSX] 2.2.4.4 の表）。大文字と小文字は区別せずに比べる
let dynamic_array_uri = "{bdbb8cdc-fa1e-496e-a857-3c3f30c029c3}"

///|
/// workbook の関係から metadata.xml を探して読む。無ければ空。
fn[P : PartSource] read_dynamic_meta(
  archive : P,
  rels : Array[Rel],
) -> DynamicMeta raise XlsxError {
  guard rels.search_by(r => rel_kind(r) == "sheetMetadata") is Some(i) else {
    return { part: None, cells: [] }
  }
  let part = rels[i].target
  guard part_bytes(archive, part) is Some(bytes) else {
    return { part: None, cells: [] }
  }
  { part: Some(part), cells: dynamic_cells(parse_bytes(part, bytes)) }
}

///|
/// metadata の根の要素から、動的配列を表す cm の値（1 から数える）。
fn dynamic_cells(root : @xml.Element) -> Array[Int32] {
  let types = match child(root, "metadataTypes") {
    Some(t) => children(t, "metadataType").map(e => e.attr("name")).to_array()
    None => []
  }
  // XLDAPR の futureMetadata の bk ごとに、fDynamic が立っているか
  let dynamic_bks : Array[Bool] = []
  for f in children(root, "futureMetadata") {
    if f.attr("name") == Some("XLDAPR") {
      for bk in children(f, "bk") {
        dynamic_bks.push(bk_is_dynamic(bk))
      }
    }
  }
  let out = []
  guard child(root, "cellMetadata") is Some(cm) else { return out }
  for i, bk in children(cm, "bk").to_array() {
    let dynamic = children(bk, "rc").any(rc => {
      let t = rc.attr("t").bind(s => (Some(@string.parse_int(s)) catch { _ => None }))
      let v = rc.attr("v").bind(s => (Some(@string.parse_int(s)) catch { _ => None }))
      match (t, v) {
        (Some(t), Some(v)) =>
          t >= 1 &&
          t <= types.length() &&
          types[t - 1] == Some("XLDAPR") &&
          v >= 0 &&
          v < dynamic_bks.length() &&
          dynamic_bks[v]
        _ => false
      }
    })
    if dynamic {
      out.push(i + 1)
    }
  }
  out
}

///|
/// futureMetadata の bk の、dynamicArrayProperties の fDynamic が立っているか。
fn bk_is_dynamic(bk : @xml.Element) -> Bool {
  for ext_lst in children(bk, "extLst") {
    for ext in children(ext_lst, "ext") {
      guard ext.attr("uri").map(u => u.to_lower()) == Some(dynamic_array_uri) else {
        continue
      }
      for p in children(ext, "dynamicArrayProperties") {
        if p.attr("fDynamic") is Some("1" | "true") {
          return true
        }
      }
    }
  }
  false
}
