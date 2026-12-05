///|
/// セルの付加情報の部品（xl/metadata.xml）のうち、動的配列の印（XLDAPR）だけを扱う。
///
/// Excel はこぼれる式の持ち主のセルに `cm`（cellMetadata の、1 から数える番号。[MS-OI29500] 2.1.590）を付け、
/// その項目の `<rc t v>` が、metadataTypes の t 番目（1 から）の型と、その型の futureMetadata の v 番目（0 から）の
/// `<bk>` を指す。型の名前が XLDAPR で、その bk の `xda:dynamicArrayProperties` が `fDynamic="1"` なら動的配列
/// （[MS-XLSX] 2.2.4.4、CT_DynamicArrayProperties）。

///|
/// 開いたブックの、動的配列の印の控え。保存で印を足すときの番号も、開いたときに数えておく。
priv struct DynamicMeta {
  /// metadata.xml の部品の名前。無ければ None
  part : String?
  /// 動的配列を表す cm の値（1 から数える）
  cells : Array[Int32]
  /// metadataTypes の型の数と、XLDAPR の型の番号（1 から）
  types : Int32
  xldapr : Int32?
  /// XLDAPR の futureMetadata の bk の数
  future_bks : Int32
  /// cellMetadata の bk の数
  cell_bks : Int32
}

///|
let no_metadata : DynamicMeta = {
  part: None,
  cells: [],
  types: 0,
  xldapr: None,
  future_bks: 0,
  cell_bks: 0,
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
    return no_metadata
  }
  let part = rels[i].target
  guard part_bytes(archive, part) is Some(bytes) else { return no_metadata }
  let root = parse_bytes(part, bytes)
  let types = match child(root, "metadataTypes") {
    Some(t) => children(t, "metadataType").map(e => e.attr("name")).to_array()
    None => []
  }
  let future_bks = children(root, "futureMetadata")
    .filter(f => f.attr("name") == Some("XLDAPR"))
    .map(f => children(f, "bk").count())
    .fold(init=0, (a, b) => a + b)
  {
    part: Some(part),
    cells: dynamic_cells(root, types),
    types: types.length(),
    xldapr: types.search(Some("XLDAPR")).map(i => i + 1),
    future_bks,
    cell_bks: match child(root, "cellMetadata") {
      Some(c) => children(c, "bk").count()
      None => 0
    },
  }
}

///|
/// metadata の根の要素から、動的配列を表す cm の値（1 から数える）。
fn dynamic_cells(root : @xml.Element, types : Array[String?]) -> Array[Int32] {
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
      let t = rc
        .attr("t")
        .bind(s => Some(@string.parse_int(s)) catch { _ => None })
      let v = rc
        .attr("v")
        .bind(s => Some(@string.parse_int(s)) catch { _ => None })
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

///|
/// 保存で、こぼれる式に付ける cm。保存の始めに決め、シートを書く間に使ったかを控える。
priv struct DynamicPlan {
  /// 付ける cm の値
  cm : Int32?
  /// cm が、開いたときの metadata.xml にすでにある印を指すか。false なら、使ったときに印を足す
  existing : Bool
  mut used : Bool
}

///|
/// 付ける cm を決める。印があればその番号、metadata.xml に印が無ければ cellMetadata の後ろに足す番号、
/// metadata.xml が無ければ（cell_bks は 0）、足す部品の 1 番。
fn DynamicPlan::new(meta : DynamicMeta) -> DynamicPlan {
  match meta.cells {
    [first, ..] => { cm: Some(first), existing: true, used: false, }
    [] => { cm: Some(meta.cell_bks + 1), existing: false, used: false, }
  }
}

///|
/// metadata.xml の無いブックに足す部品。動的配列の印だけを持ち、cm="1" が指す。
let new_metadata : String = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n" +
  "<metadata xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:xda=\"\{dynamic_array_ns}\">" +
  "<metadataTypes count=\"1\">\{xldapr_type("")}</metadataTypes>" +
  "<futureMetadata name=\"XLDAPR\" count=\"1\"><bk><extLst><ext uri=\"\{dynamic_array_uri}\"><xda:dynamicArrayProperties fDynamic=\"1\" fCollapsed=\"0\"/></ext></extLst></bk></futureMetadata>" +
  "<cellMetadata count=\"1\"><bk><rc t=\"1\" v=\"0\"/></bk></cellMetadata>" +
  "</metadata>"

///|
/// XLDAPR の metadataType。p は要素の接頭辞
fn xldapr_type(p : String) -> String {
  "<\{p}metadataType name=\"XLDAPR\" minSupportedVersion=\"120000\" copy=\"1\" pasteAll=\"1\" pasteValues=\"1\" merge=\"1\" splitFirst=\"1\" rowColShift=\"1\" clearFormats=\"1\" clearComments=\"1\" assign=\"1\" coerce=\"1\" cellMeta=\"1\"/>"
}

///|
/// workbook の部品と同じ置き場に metadata.xml を足し、workbook の関係と [Content_Types].xml の項目を足す。
/// 名前が使われていれば（関係から外れた部品が残っている）、metadata2.xml のように番号を付ける。
fn add_metadata_part(
  archive : Overlay,
  workbook : String,
) -> Unit raise XlsxError {
  let dir = match workbook.rev_find("/") {
    Some(i) => workbook.unsafe_substring(start=0, end=i + 1)
    None => ""
  }
  let mut name = "metadata.xml"
  let mut n = 1
  while archive.has(dir + name) {
    n += 1
    name = "metadata\{n}.xml"
  }
  put_text(archive, dir + name, false, new_metadata)
  add_relationship(
    archive, workbook, "http://schemas.openxmlformats.org/officeDocument/2006/relationships/sheetMetadata",
    name,
  )
  |> ignore
  add_override(
    archive,
    dir + name,
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheetMetadata+xml",
  )
}

///|
/// こぼれる式に cm を付けたのに、開いたときの metadata.xml に印が無ければ、印を足す。metadata.xml が無ければ部品ごと足す。
/// XLDAPR の型が無ければ metadataTypes に足し、XLDAPR の futureMetadata に fDynamic の bk を、cellMetadata に
/// それを指す bk を後ろに足す（前からの番号は変えないので、ほかのセルの cm と vm はそのまま）。
/// 無い子を作るときの位置は CT_Metadata のスキーマの順。
fn save_dynamic_meta(
  archive : Overlay,
  workbook : String,
  meta : DynamicMeta,
  plan : DynamicPlan,
) -> Unit raise XlsxError {
  guard plan.used && !plan.existing else { return }
  guard meta.part is Some(part) else {
    add_metadata_part(archive, workbook)
    return
  }
  let (bom, src) = part_text(archive, part)
  let top = top_level(part, src)
  let p = prefix_of(top.root_name)
  let edits : Array[(Int32, Int32, String)] = []
  // 子（which で選ぶ）の後ろに items を足し count を直す。子が無ければ、before のどれかの前（無ければ根の終わり）に作る
  let append = (
    which : (TopChild) -> Bool,
    open_tag : String,
    name : String,
    items : String,
    count : Int32,
    before : Array[String],
  ) => {
    match top.children.search_by(which) {
      Some(i) =>
        edits.append(append_to_child(part, src, top.children[i], items, count))
      None => {
        let at = match top.children.search_by(c => before.contains(c.name)) {
          Some(i) => top.children[i].span.start
          None => top.root.close.unwrap_or(top.root.tag_end)
        }
        edits.push((at, at, open_tag + items + "</\{p}\{name}>"))
      }
    }
  }
  let t = match meta.xldapr {
    Some(t) => t
    None => {
      let n = meta.types + 1
      append(
        c => c.name == "metadataTypes",
        "<\{p}metadataTypes count=\"\{n}\">",
        "metadataTypes",
        xldapr_type(p),
        n,
        [
          "metadataStrings", "mdxMetadata", "futureMetadata", "cellMetadata", "valueMetadata",
          "extLst",
        ],
      )
      n
    }
  }
  append(
    c => c.name == "futureMetadata" && c.attrs.get("name") == Some("XLDAPR"),
    "<\{p}futureMetadata name=\"XLDAPR\" count=\"\{meta.future_bks + 1}\">",
    "futureMetadata",
    "<\{p}bk><\{p}extLst><\{p}ext uri=\"\{dynamic_array_uri}\"><xda:dynamicArrayProperties xmlns:xda=\"\{dynamic_array_ns}\" fDynamic=\"1\" fCollapsed=\"0\"/></\{p}ext></\{p}extLst></\{p}bk>",
    meta.future_bks + 1,
    ["cellMetadata", "valueMetadata", "extLst"],
  )
  append(
    c => c.name == "cellMetadata",
    "<\{p}cellMetadata count=\"\{meta.cell_bks + 1}\">",
    "cellMetadata",
    "<\{p}bk><\{p}rc t=\"\{t}\" v=\"\{meta.future_bks}\"/></\{p}bk>",
    meta.cell_bks + 1,
    ["valueMetadata", "extLst"],
  )
  // 同じ位置に足すもの（無い子を 2 つ作る）は、足した順に並べる
  let ordered = edits.mapi((i, e) => (e.0, i, e))
  ordered.sort_by_key(e => (e.0, e.1))
  put_text(archive, part, bom, apply_edits(src, ordered.map(e => e.2)))
}
