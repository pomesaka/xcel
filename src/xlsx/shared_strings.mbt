///|
/// sharedStrings.xml の文字を順に読む。リッチテキスト（`<r>`）は文字をつなぎ、
/// ふりがな（`<rPh>`）は読まない。`_xHHHH_` は文字に戻す。
fn[P : PartSource] read_shared_strings(
  archive : P,
  part : String,
) -> Array[String] raise XlsxError {
  let root = parse_part(archive, part)
  children(root, "si").map(rich_text).to_array()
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
