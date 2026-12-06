///|
/// 開始タグ（`<x a="1">` か `<x a="1"/>`）の文字の属性を書き換える。edits は (属性の名前, 値) で、値が Some なら
/// 置き換えるか後ろに足し、None なら外す。名前は書かれたとおり（接頭辞を含む）に比べる。
/// 触れない属性、空白、引用符は元の文字のまま残す。値は quote に合わせて逃がす。
/// 開始タグとして読めなければ XmlError。
pub fn edit_start_tag(
  tag : String,
  edits : Array[(String, String?)],
) -> String raise XmlError {
  let r = Reader(@utf8.encode(tag))
  guard r.next() is Some(StartTag(t)) else {
    raise XmlError(offset=0, message="not a start tag")
  }
  let buf = StringBuilder(capacity=tag.length() + 16)
  buf.write_char('<')
  buf.write_string(utf8_string(t.name))
  let done : Array[String] = []
  for a in t.attrs() {
    let name = utf8_string(a.name)
    match edits.search_by(e => e.0 == name) {
      None => {
        buf.write_string(utf8_string(a.space))
        buf.write_string(utf8_string(a.name))
        buf.write_string(utf8_string(a.eq))
        buf.write_char(a.quote.to_char())
        buf.write_string(utf8_string(a.raw))
        buf.write_char(a.quote.to_char())
      }
      Some(i) => {
        done.push(name)
        if edits[i].1 is Some(v) {
          buf.write_string(utf8_string(a.space))
          buf.write_string(utf8_string(a.name))
          buf.write_string(utf8_string(a.eq))
          buf.write_char(a.quote.to_char())
          buf.write_string(escape_attr(v, a.quote))
          buf.write_char(a.quote.to_char())
        }
      }
    }
  }
  for e in edits {
    if e.1 is Some(v) && !done.contains(e.0) {
      buf.write_string(" " + e.0 + "=\"" + escape_attr(v, Double) + "\"")
    }
  }
  buf.write_string(utf8_string(t.tail))
  buf.write_string(if t.self_closing { "/>" } else { ">" })
  buf.to_string()
}
