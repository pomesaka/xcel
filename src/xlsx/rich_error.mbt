///|
/// セルのエラーの、リッチな値（xl/richData/）での持ち方。
///
/// Office は `<v>` のエラーの文字を古い 7 種に限り（[MS-OI29500] 2.1 の v）、#SPILL! と #CALC! のような新しい
/// エラーは、`<v>#VALUE!</v>` に `vm`（valueMetadata の、1 から数える番号）を付けて書く。その項目の `<rc t v>` が
/// XLRICHVALUE の futureMetadata の v 番目（0 から）の `<bk>` を指し、その `xlrd:rvb i` が rdrichvalue.xml の
/// i 番目（0 から）の `<rv s>` を指す。rv の値は、rdrichvaluestructure.xml の s 番目の `<s t="_error">` の
/// `<k n>` と同じ順に並び、`errorType` の値がエラーの種類を決める。

///|
/// errorType の番号と core のエラー。読みと書きがこの表だけを引く。
/// 2、6、13 は、Excel が保存したブック（POI、pycel、formulas の公開のテストのブック）で、式とエラーの種類が
/// 合うことを確かめた（13 は空の結果の FILTER、DROP、TAKE）。
/// FIXME: 8（#SPILL!）は write.mbt の元の注記（[MS-XLSX] 2.3.6.1.3）によるもので、実物のブックでは確かめていない
let rich_error_types : Array[(Int32, @core.ErrorValue)] = [
  (2, Value),
  (6, NA),
  (8, Spill),
  (13, Calc),
]

///|
/// `<v>` に書けないエラーか。書けないエラーは、リッチな値で持ち、`<v>` には #VALUE! を書く。
fn needs_rich_value(e : @core.ErrorValue) -> Bool {
  e is (Spill | Calc)
}

///|
/// errorType の番号のエラー。表に無い番号は None。
fn error_of_rich_type(t : Int32) -> @core.ErrorValue? {
  rich_error_types.search_by(p => p.0 == t).map(i => rich_error_types[i].1)
}

///|
/// workbook の関係から metadata.xml とリッチな値の部品を読み、エラーのリッチな値を指す vm からエラーへの表を作る。
/// 部品が欠けていれば、そこまでで読めた分だけ（たいていは空）。表に無い errorType の vm は入れない。
fn[P : PartSource] read_value_errors(
  archive : P,
  rels : Array[Rel],
) -> Map[Int32, @core.ErrorValue] raise XlsxError {
  let out : Map[Int32, @core.ErrorValue] = Map([])
  let root_of = (kind : String) => {
    match rels.search_by(r => rel_kind(r) == kind) {
      Some(i) =>
        match part_bytes(archive, rels[i].target) {
          Some(bytes) => Some(parse_bytes(rels[i].target, bytes))
          None => None
        }
      None => None
    }
  }
  guard root_of("sheetMetadata") is Some(meta) else { return out }
  guard child(meta, "valueMetadata") is Some(value_meta) else { return out }
  guard root_of("rdRichValue") is Some(values) else { return out }
  guard root_of("rdRichValueStructure") is Some(structures) else { return out }
  let types = match child(meta, "metadataTypes") {
    Some(t) => children(t, "metadataType").map(e => e.attr("name")).to_array()
    None => []
  }
  // XLRICHVALUE の futureMetadata の bk ごとの、rdrichvalue.xml の番号
  let rvb : Array[Int32?] = []
  for f in children(meta, "futureMetadata") {
    if f.attr("name") == Some("XLRICHVALUE") {
      for bk in children(f, "bk") {
        rvb.push(rich_value_index(bk))
      }
    }
  }
  // 構造ごとの、errorType の値の位置。_error でない構造と errorType の無い構造は None
  let error_key : Array[Int32?] = children(structures, "s")
    .map(s => {
      guard s.attr("t") == Some("_error") else { return None }
      children(s, "k")
      .to_array()
      .search_by(k => k.attr("n") == Some("errorType"))
    })
    .to_array()
  let rvs = children(values, "rv").to_array()
  for i, bk in children(value_meta, "bk").to_array() {
    for rc in children(bk, "rc") {
      guard int_attr(rc, "t") is Some(t) &&
        t >= 1 &&
        t <= types.length() &&
        types[t - 1] == Some("XLRICHVALUE") &&
        int_attr(rc, "v") is Some(v) &&
        v >= 0 &&
        v < rvb.length() &&
        rvb[v] is Some(r) &&
        r >= 0 &&
        r < rvs.length() &&
        int_attr(rvs[r], "s") is Some(s) &&
        s >= 0 &&
        s < error_key.length() &&
        error_key[s] is Some(k) &&
        children(rvs[r], "v").to_array().get(k) is Some(field) &&
        int_text(field.text()) is Some(code) &&
        error_of_rich_type(code) is Some(e) else {
        continue
      }
      out.set(i + 1, e)
    }
  }
  out
}

///|
/// futureMetadata の bk の、`xlrd:rvb` の i。
fn rich_value_index(bk : @xml.Element) -> Int32? {
  for ext_lst in children(bk, "extLst") {
    for ext in children(ext_lst, "ext") {
      for rvb in children(ext, "rvb") {
        return int_attr(rvb, "i")
      }
    }
  }
  None
}

///|
fn int_attr(e : @xml.Element, name : StringView) -> Int32? {
  e.attr(name).bind(int_text)
}

///|
fn int_text(s : String) -> Int32? {
  Some(@string.parse_int(s)) catch {
    _ => None
  }
}
