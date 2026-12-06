///|
/// sharedStrings.xml の文字を順に読む。リッチテキスト（`<r>`）は文字をつなぎ、
/// ふりがな（`<rPh>`）は文字に入れずに読みとして別に持つ。`_xHHHH_` は文字に戻す。
fn[P : PartSource] read_shared_strings(
  archive : P,
  part : String,
) -> SharedStrings raise XlsxError {
  let root = parse_part(archive, part)
  let items = children(root, "si").to_array()
  let phonetics = items.map(phonetic_text)
  {
    texts: items.map(rich_text),
    phonetics,
    // 書式（`<r>`）を持つ項目は、文字が同じでも別のものとして扱う。読みのある項目は、文字と読みの組で使い回す
    plain: items.mapi((i, si) => {
      si
      .elements()
      .all(c => {
        named(c, "t") ||
        (phonetics[i] is Some(_) && (named(c, "rPh") || named(c, "phoneticPr")))
      })
    }),
  }
}

///|
/// sharedStrings.xml の項目の文字と、`<t>` だけの項目か。
priv struct SharedStrings {
  texts : Array[String]
  /// 項目の読み（`<rPh>` の `<t>` をつないだもの）。`<rPh>` が無ければ None
  phonetics : Array[String?]
  /// 書式（`<r>`）が無く、文字と読みの組で使い回してよい項目か
  plain : Array[Bool]
}

///|
/// `<si>` か `<is>` の読み。`<rPh>` の中の `<t>` をつなぐ。`<rPh>` が無ければ None。
fn phonetic_text(e : @xml.Element) -> String? {
  let buf = StringBuilder()
  let mut found = false
  for c in e.elements() {
    if named(c, "rPh") {
      found = true
      for t in children(c, "t") {
        buf.write_string(t.text())
      }
    }
  }
  if found {
    Some(decode_xstring(buf.to_string()))
  } else {
    None
  }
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
