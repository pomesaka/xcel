///|
/// 部品の XML の文字を直す道具。根の直下の子の位置（TopLevel）、文字の範囲の編集、タグと属性の書き換え、文字の逃がし。

///|
/// 開始タグの属性を書き換える（@xml.edit_start_tag）。
fn start_tag(
  part : String,
  tag : String,
  edits : Array[(String, String?)],
) -> String raise XlsxError {
  @xml.edit_start_tag(tag, edits) catch {
    e => raise fail(part, "cannot edit a start tag: \{e}")
  }
}

///|
/// 空の要素のタグ（`<x a="1"/>`）を、開始タグと終了タグ（`<x a="1">` と `</x>`）にする。
/// 開始タグ（`<x>`）を渡すと、そのまま返す。
fn open_close(tag : String) -> (String, String) {
  let chars = tag.to_array()
  let mut end = 1
  while end < chars.length() && !" \t\r\n/>".contains_char(chars[end]) {
    end += 1
  }
  let name = String::from_array(chars[1:end])
  let open = if tag.has_suffix("/>") {
    String::from_array(chars[:chars.length() - 2]).trim_end().to_owned() + ">"
  } else {
    tag
  }
  (open, "</" + name + ">")
}

///|
/// 開始タグ（`<x a="1">`）を、空の要素のタグ（`<x a="1"/>`）にする。空の要素のタグはそのまま返す。
fn as_empty(tag : String) -> String {
  if tag.has_suffix("/>") {
    tag
  } else {
    tag.unsafe_substring(start=0, end=tag.length() - 1) + "/>"
  }
}

///|
/// 部品の文字の範囲 [start, end) を text に置き換える編集。start == end なら挿入。位置は Src の中の位置。
priv struct TextEdit {
  start : Int32
  end : Int32
  text : String
}

///|
/// 編集を文書の順（始まり、終わりの順）に並べ、重なる編集を断る。始まりも終わりも同じ編集（同じ位置への挿入 2 つなど）は、積んだ順を保つ。
/// 並べ方はここだけで決める。sort_by と sort_by_key は安定でない（17 件以上はクイックソート）ので、安定な並べ替えを使う。
/// 重なる編集（前の編集の終わりより前で始まる編集）は断る。apply_edits は重なりを見ずに書くので、同じ要素を 2 つの道が
/// 書き直すと、壊れた XML を保存する。幅の無い挿入は、前の編集の終わりと同じ位置なら重ならない
fn sort_edits(part : String, edits : Array[TextEdit]) -> Unit raise XlsxError {
  edits
  .mut_view()
  .stable_sort_by((a, b) => (a.start, a.end).compare((b.start, b.end)))
  for i in 1..<edits.length() {
    let (a, b) = (edits[i - 1], edits[i])
    if b.start < a.end {
      raise fail(
        part,
        "overlapping edits [\{a.start}, \{a.end}) and [\{b.start}, \{b.end})",
      )
    }
  }
}

///|
/// 元の文字に編集を当てる。編集は文書の順に並び、重ならない。
fn apply_edits(src : Src, edits : Array[TextEdit]) -> String {
  let buf = StringBuilder(capacity=src.length())
  let mut pos = 0
  for e in edits {
    buf.write_string(src.slice(pos, e.start))
    buf.write_string(e.text)
    pos = e.end
  }
  buf.write_string(src.slice(pos, src.length()))
  buf.to_string()
}

///|
/// apply_edits を当てた文字を、UTF-8 のバイト列で作る（bom なら頭に BOM を付ける）。
/// WHY: シートの部品は大きい（実際のブックで 9.6MB）。当てた文字を String（UTF-16 で 2 倍）に組んでから UTF-8 に
/// 直すと、組む途中と写しと直した後が同時に残り、保存の RSS の山を押し上げる。元のバイト列は写さずに範囲で読む
fn edited_utf8(src : Src, edits : Array[TextEdit], bom : Bool) -> Bytes {
  // WHY 大きさを先に数えて配列を 1 つだけ取る: Buffer に書いて to_bytes すると、伸ばす途中の配列と写しが
  // 部品の大きさだけ並ぶ。実際のブック（9.6MB の部品）で保存の footprint の山が約 9MB 高かった（2026-12-06）
  let texts = edits.map(e => @utf8.encode(e.text))
  let mut size = src.length() + (if bom { 3 } else { 0 })
  for i, e in edits {
    size += texts[i].length() - (e.end - e.start)
  }
  let out = FixedArray::make(size, b'\x00')
  let mut at = 0
  if bom {
    out.blit_from_bytesview(0, b"\xEF\xBB\xBF")
    at = 3
  }
  let mut pos = 0
  for i, e in edits {
    out.blit_from_bytesview(at, src.bytes[pos:e.start])
    at += e.start - pos
    out.blit_from_bytesview(at, texts[i])
    at += texts[i].length()
    pos = e.end
  }
  out.blit_from_bytesview(at, src.bytes[pos:])
  out.unsafe_reinterpret_as_bytes()
}

///|
fn xml_text(part : String, s : String) -> String raise XlsxError {
  @xml.escape_text(s) catch {
    e => raise fail(part, "cannot write text: \{e}")
  }
}

///|
/// 文字を ST_Xstring に逃がす（decode_xstring の逆）。XML 1.0 で書けない文字は `_xHHHH_` にし、
/// 文字そのものとしての `_xHHHH_` は、頭の `_` を `_x005F_` にして、読んだときに文字に戻らないようにする。
fn encode_xstring(s : String) -> String {
  let chars = s.to_array()
  let n = chars.length()
  let is_hex = (c : Char) => {
    (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')
  }
  let needs = chars.iter().any(c => c == '_' || c.to_int() < 0x20)
  guard needs else { return s }
  let buf = StringBuilder(capacity=n + 8)
  for i, c in chars {
    let code = c.to_int()
    if code < 0x20 && code != 0x9 && code != 0xA && code != 0xD {
      buf.write_string("_x")
      buf.write_string(hex4(code))
      buf.write_string("_")
    } else if c == '_' &&
      i + 6 < n &&
      chars[i + 1] == 'x' &&
      is_hex(chars[i + 2]) &&
      is_hex(chars[i + 3]) &&
      is_hex(chars[i + 4]) &&
      is_hex(chars[i + 5]) &&
      chars[i + 6] == '_' {
      buf.write_string("_x005F_")
    } else {
      buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
fn hex4(n : Int32) -> String {
  let digits = "0123456789ABCDEF".to_array()
  let buf = StringBuilder()
  for shift in [12, 8, 4, 0] {
    buf.write_char(digits[(n >> shift) & 0xF])
  }
  buf.to_string()
}

///|
/// 部品の文字（BOM の有無と、BOM を外した文字）。UTF-8 として読めないか、XML で書けない文字があれば断る。
fn part_text(archive : Overlay, part : String) -> (Bool, Src) raise XlsxError {
  guard part_bytes(archive, part) is Some(bytes) else {
    raise fail(part, "part not found")
  }
  let (bom, body) = @xml.strip_bom(bytes)
  @xml.check_chars(body) catch {
    e => raise fail(part, "\{e}")
  }
  (bom, { bytes: body, })
}

///|
fn put_text(
  archive : Overlay,
  part : String,
  bom : Bool,
  text : String,
) -> Unit {
  let body = @utf8.encode(text)
  archive.replace(part, if bom { b"\xEF\xBB\xBF" + body } else { body })
}

///|
/// 部品の根の要素の直下の子。(局所名, 位置, 属性)。
priv struct TopChild {
  name : String
  span : Span
  attrs : Map[String, String]
}

///|
/// 部品の根の開始タグの位置、根の直下の子、根の終了タグの始まり。
priv struct TopLevel {
  root : Span
  root_name : String
  children : Array[TopChild]
}

///|
/// 根の直下の子 c の後ろに items を足し、count の属性を count にする編集。空の要素（`<x/>`）は開いて閉じ直す。
fn append_to_child(
  part : String,
  src : Src,
  c : TopChild,
  items : String,
  count : Int32,
) -> Array[TextEdit] raise XlsxError {
  let tag = start_tag(part, src.slice(c.span.start, c.span.tag_end), [
    ("count", Some(count.to_string())),
  ])
  match c.span.close {
    Some(close) =>
      [
        { start: c.span.start, end: c.span.tag_end, text: tag, },
        { start: close, end: close, text: items, },
      ]
    None => {
      let (open, end_tag) = open_close(tag)
      [{ start: c.span.start, end: c.span.end, text: open + items + end_tag, }]
    }
  }
}

///|
fn top_level(part : String, src : Src) -> TopLevel raise XlsxError {
  let r = src.reader()
  let mut root : Span? = None
  let mut root_name = ""
  let children : Array[TopChild] = []
  let open : Array[TopChild] = []
  while true {
    let ev = r.next() catch { e => raise fail(part, "\{e}") }
    guard ev is Some(ev) else { break }
    match ev {
      StartTag(tag) => {
        let depth = parent_depth(tag, r.depth())
        if depth == 0 {
          root = Some({
            start: r.event_start(),
            tag_end: r.event_end(),
            close: None,
            end: r.event_end(),
          })
          root_name = @xml.utf8_string(tag.name)
        } else if depth == 1 {
          let attrs : Map[String, String] = Map([])
          for a in tag.attrs() {
            attrs.set(@xml.utf8_string(a.name), a.value())
          }
          let c : TopChild = {
            name: @xml.utf8_string(tag_local(tag.name)),
            span: {
              start: r.event_start(),
              tag_end: r.event_end(),
              close: None,
              end: r.event_end(),
            },
            attrs,
          }
          children.push(c)
          if !tag.self_closing {
            open.push(c)
          }
        }
      }
      EndTag(..) =>
        if r.depth() == 1 && open.pop() is Some(c) {
          c.span.close = Some(r.event_start())
          c.span.end = r.event_end()
        } else if r.depth() == 0 && root is Some(s) {
          s.close = Some(r.event_start())
          s.end = r.event_end()
        }
      _ => ()
    }
  }
  guard root is Some(root) else { raise fail(part, "no root element") }
  { root, root_name, children, }
}

///|
/// 根の要素の名前の接頭辞（`x:workbook` なら `x:`）。
fn prefix_of(name : String) -> String {
  match name.split_once(":") {
    Some((p, _)) => p.to_owned() + ":"
    None => ""
  }
}

///|
/// 開始タグ（tag）の属性 name の値。
fn root_attr(
  part : String,
  tag : String,
  name : StringView,
) -> String? raise XlsxError {
  let r = @xml.Reader(@utf8.encode(tag))
  match (r.next() catch { e => raise fail(part, "\{e}") }) {
    Some(StartTag(t)) => raw_attr(t, @utf8.encode(name))
    _ => None
  }
}

///|
/// 部品の根の直下の子のうち、pick に当たるものを消す。
fn remove_children(
  archive : Overlay,
  part : String,
  pick : (TopChild) -> Bool,
) -> Unit raise XlsxError {
  let (bom, src) = part_text(archive, part)
  let top = top_level(part, src)
  let edits = top.children
    .filter(pick)
    .map(c => { start: c.span.start, end: c.span.end, text: "", })
  if !edits.is_empty() {
    put_text(archive, part, bom, apply_edits(src, edits))
  }
}

///|
/// 根の直下の子 c の今の文字。part_edits が書き直していれば、その編集を all から抜いてその文字を返し、
/// 消していれば（空の文字に書き直していれば）None。
fn take_child_text(src : Src, all : Array[TextEdit], span : Span) -> String? {
  match all.search_by(e => e.start == span.start && e.end == span.end) {
    Some(j) =>
      match all.remove(j).text {
        "" => None
        text => Some(text)
      }
    None => Some(src.slice(span.start, span.end))
  }
}

///|
/// 子の要素 name の文字を順に。
fn element_children(
  part : String,
  text : String,
  name : String,
) -> Array[String] raise XlsxError {
  let src = Src::of_string(text)
  let top = top_level(part, src)
  top.children
  .filter(c => c.name == name)
  .map(c => src.slice(c.span.start, c.span.end))
}

///|
/// 開始タグの文字（`<x a="1">` か `<x a="1"/>`）。
fn start_tag_text(part : String, text : String) -> String raise XlsxError {
  let src = Src::of_string(text)
  let top = top_level(part, src)
  src.slice(top.root.start, top.root.tag_end)
}

///|
/// worksheet の部品の元の要素を消し、first の位置に text を置く編集を all に入れる。元が無ければ、kind を足す位置
/// （worksheet_insert_at）に足す。
fn replace_elements(
  part : String,
  top : TopLevel,
  all : Array[TextEdit],
  spans : Array[Span],
  kind : WorksheetChild,
  text : String,
) -> Unit raise XlsxError {
  match spans {
    [first, .. rest] => {
      all.push({ start: first.start, end: first.end, text, })
      for s in rest {
        all.push({ start: s.start, end: s.end, text: "", })
      }
    }
    [] => {
      if text == "" {
        return
      }
      let at = worksheet_insert_at(part, top, kind)
      all.push({ start: at, end: at, text, })
    }
  }
}

///|
fn attr_text(part : String, s : String) -> String raise XlsxError {
  @xml.escape_attr(s, Double) catch {
    e => raise fail(part, "cannot write an attribute: \{e}")
  }
}

///|
/// 要素の文字を木にする。
fn element_of(part : String, text : String) -> @xml.Element raise XlsxError {
  (@xml.parse(text) catch { e => raise fail(part, "\{e}") }).root()
}

///|
fn set_attr(
  part : String,
  e : @xml.Element,
  name : String,
  value : String,
) -> Unit raise XlsxError {
  e.set_attr(name, value) catch {
    err => raise fail(part, "cannot set \{name}: \{err}")
  }
}

///|
/// 部品の文字に編集を当てて書く。編集が無ければ触らない。
fn put_edits(
  archive : Overlay,
  name : String,
  bom : Bool,
  src : Src,
  edits : Array[TextEdit],
) -> Unit raise XlsxError {
  if edits.is_empty() {
    return
  }
  sort_edits(name, edits)
  put_text(archive, name, bom, apply_edits(src, edits))
}
