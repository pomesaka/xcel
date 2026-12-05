///|
/// sharedStrings.xml の文字を順に読む。リッチテキスト（`<r>`）は文字をつなぎ、
/// ふりがな（`<rPh>`）は読まない。`_xHHHH_` は文字に戻す。
fn[P : PartSource] read_shared_strings(
  archive : P,
  part : String,
) -> SharedStrings raise XlsxError {
  let root = parse_part(archive, part)
  let items = children(root, "si").to_array()
  {
    texts: items.map(rich_text),
    // 書式（`<r>`）や読み（`<rPh>`）を持つ項目は、文字が同じでも別のものとして扱う
    plain: items.map(si => si.elements().all(c => named(c, "t"))),
  }
}

///|
/// sharedStrings.xml の項目の文字と、`<t>` だけの項目か。
priv struct SharedStrings {
  texts : Array[String]
  plain : Array[Bool]
}

///|
/// `<si>` か `<is>` の文字。直下の `<t>` と、`<r>` の中の `<t>` をつなぐ。
fn rich_text(e : @xml.Element) -> String {
  let buf = StringBuilder()
  for c in e.elements() {
    if named(c, "t") {
      buf.write_string(c.text())
    } else if named(c, "r") {
      for t in children(c, "t") {
        buf.write_string(t.text())
      }
    }
  }
  decode_xstring(buf.to_string())
}
