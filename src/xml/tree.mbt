///|
/// 読んだ XML の文書。何も変えずに `to_bytes` で書くと、読んだバイト列と同じになる。
/// そのために、書き方の違い（引用符、空要素の形、タグの中の空白、参照の綴り、改行）を書かれたままの形で持つ。
pub struct Document {
  /// 先頭に UTF-8 の BOM があったか
  bom : Bool
  /// XML 宣言、根の要素、その前後の空白、コメント、処理命令
  children : Array[Node]
}

///|
/// 外からは、読んだ木を見分けるのに使う。組み立てるときは `Node::element` などの関数を使う。
/// 関数が中身を確かめ、書いた後に読めない文書（`]]>` を含む CDATA など）を作らせない。
pub enum Node {
  Element(Element)
  Text(Text)
  /// `<![CDATA[` と `]]>` の間。`]]>` を含めない
  CData(String)
  /// `<!--` と `-->` の間。`--` を含めず、`-` で終えない
  Comment(String)
  /// `<?target rest?>`。rest は target の後ろの空白を含む
  Pi(target~ : String, rest~ : String)
  /// `<?xml rest?>`。rest は `xml` の後ろの空白を含む
  Decl(String)
  /// `<!DOCTYPE` と `>` の間
  Doctype(String)
}

///|
/// 要素。名前は接頭辞を含む修飾名（`x:row`）を文字列のまま持ち、名前空間は解決しない。
pub struct Element {
  name : String
  attrs : Array[Attr]
  children : Array[Node]
  /// 開始タグの、最後の属性の後ろから `>` か `/>` までの空白
  tail : String
  /// 子が無いときに `<a/>` と書くか。`<a></a>` と書かれていたら false
  self_closing : Bool
  /// 終了タグの `</a` と `>` の間の空白
  mut end_tail : String
}

///|
/// 属性。値は書かれたままの形（参照を戻す前）で持つ。意味の値は `value` で読む。
pub struct Attr {
  name : String
  mut raw : String
  quote : Quote
  /// 前の名前か属性との間の空白
  space : String
  /// `=` とその前後の空白
  eq : String
}

///|
/// 文字データ。書かれたままの形（参照を戻す前）で持つ。意味の文字列は `value` で読む。
struct Text {
  mut raw : String
}

///|
/// XML 1.0 で書けない文字（U+0001 など）を含めば XmlError。offset は value の中の位置。
/// xlsx の層は、そうした文字を `_x0001_` の形に変えてから渡す。
pub fn Text::of(value : StringView) -> Text raise XmlError {
  { raw: escape_text(value), }
}

///|
pub fn Text::value(self : Text) -> String {
  unescape_text(self.raw)
}

///|
pub fn Text::raw(self : Text) -> String {
  self.raw
}

///|
/// 書けない文字の扱いは `Text::of` と同じ。
pub fn Text::set(self : Text, value : StringView) -> Unit raise XmlError {
  self.raw = escape_text(value)
}

///|
pub fn Attr::value(self : Attr) -> String {
  unescape_attr(self.raw)
}

///|
/// 新しい要素。子が無ければ `<name/>` と書く。名前として書けなければ XmlError。
pub fn Element::new(name : String) -> Element raise XmlError {
  check_name(name)
  { name, attrs: [], children: [], tail: "", self_closing: true, end_tail: "", }
}

///|
fn check_name(name : StringView) -> Unit raise XmlError {
  guard name.length() > 0 && is_name_start(name.at(0).to_int()) else {
    raise XmlError(offset=0, message="not a name: \{name}")
  }
  for i in 1..<name.length() {
    guard is_name_char(name.at(i).to_int()) else {
      raise XmlError(offset=i, message="not a name: \{name}")
    }
  }
}

///|
pub fn Node::element(e : Element) -> Node {
  Element(e)
}

///|
pub fn Node::text(t : Text) -> Node {
  Text(t)
}

///|
/// コメント。`--` を含むか `-` で終われば XmlError。
pub fn Node::comment(s : String) -> Node raise XmlError {
  if first_invalid_char(s) is Some(i) {
    raise XmlError(offset=i, message="character not allowed in XML")
  }
  if s.contains("--") || s.has_suffix("-") {
    raise XmlError(
      offset=0,
      message="a comment must not contain -- or end with -",
    )
  }
  Comment(s)
}

///|
/// CDATA。`]]>` を含めば XmlError。
pub fn Node::cdata(s : String) -> Node raise XmlError {
  if first_invalid_char(s) is Some(i) {
    raise XmlError(offset=i, message="character not allowed in XML")
  }
  if s.find("]]>") is Some(i) {
    raise XmlError(offset=i, message="CDATA must not contain ]]>")
  }
  CData(s)
}

///|
/// 属性の意味の値。無ければ None。
pub fn Element::attr(self : Element, name : StringView) -> String? {
  for a in self.attrs {
    if name.equal_to_string(a.name) {
      return Some(a.value())
    }
  }
  None
}

///|
/// 属性を書く。あれば引用符と並びの位置を保って値だけを変え、無ければ末尾に ` name="value"` で足す。
/// 名前として書けないか、値に XML 1.0 で書けない文字があれば XmlError で、何も変えない。
pub fn Element::set_attr(
  self : Element,
  name : String,
  value : StringView,
) -> Unit raise XmlError {
  for a in self.attrs {
    if a.name == name {
      a.raw = escape_attr(value, a.quote)
      return
    }
  }
  check_name(name)
  self.attrs.push({
    name,
    raw: escape_attr(value, Double),
    quote: Double,
    space: " ",
    eq: "=",
  })
}

///|
/// 属性を消す。あれば true。
pub fn Element::remove_attr(self : Element, name : StringView) -> Bool {
  for i, a in self.attrs {
    if name.equal_to_string(a.name) {
      self.attrs.remove(i) |> ignore
      return true
    }
  }
  false
}

///|
/// 子の要素を順に。
pub fn Element::elements(self : Element) -> Iter[Element] {
  self.children
  .iter()
  .filter_map(n => if n is Element(e) { Some(e) } else { None })
}

///|
/// 名前（修飾名）が一致する最初の子の要素。
pub fn Element::find(self : Element, name : StringView) -> Element? {
  for n in self.children {
    if n is Element(e) && name.equal_to_string(e.name) {
      return Some(e)
    }
  }
  None
}

///|
/// 子孫の文字データと CDATA を、文書の順につないだ意味の文字列。
pub fn Element::text(self : Element) -> String {
  let buf = StringBuilder()
  fn go(e : Element) {
    for n in e.children {
      match n {
        Text(t) => buf.write_string(t.value())
        CData(s) => buf.write_string(s)
        Element(c) => go(c)
        _ => ()
      }
    }
  }

  go(self)
  buf.to_string()
}

///|
/// 根の要素。
pub fn Document::root(self : Document) -> Element {
  for n in self.children {
    if n is Element(e) {
      return e
    }
  }
  // parse は根の無い文書を断るので、ここには来ない
  abort("xml: document without a root element")
}

///|
/// UTF-8 のバイト列を読む。先頭の BOM は外して覚えておく。UTF-8 として読めなければ XmlError。
/// UTF-16 など、ほかの符号化は扱わない（OOXML の部品は Excel が UTF-8 で書く）。
/// XmlError の offset は、入力のバイト列での位置（BOM を含めて数える）。
pub fn parse_bytes(bytes : BytesView) -> Document raise XmlError {
  let (bom, src) = decode_utf8(bytes)
  let doc = build(src) catch {
    XmlError(offset~, message~) => {
      let prefix = @utf8.encode(src.unsafe_view(start=0, end=offset)).length()
      raise XmlError(offset=prefix + (if bom { 3 } else { 0 }), message~)
    }
  }
  { ..doc, bom, }
}

///|
/// UTF-8 のバイト列を、BOM があったかと、BOM を外した文字列にする。大きな部品を Reader で読むときの前処理。
/// XmlError の offset は、入力のバイト列での位置（BOM を含めて数える）。
pub fn decode_utf8(bytes : BytesView) -> (Bool, String) raise XmlError {
  let bom = bytes.length() >= 3 &&
    bytes[0] == 0xEF &&
    bytes[1] == 0xBB &&
    bytes[2] == 0xBF
  let body = if bom { bytes[3:] } else { bytes }
  let src = @utf8.decode(body) catch {
    @utf8.Malformed(rest) =>
      raise XmlError(
        offset=bytes.length() - rest.length(),
        message="malformed UTF-8 (offset is in bytes)",
      )
  }
  (bom, src)
}

///|
/// 文字列を読む。先頭の U+FEFF は BOM として外し、bom を true にする。XmlError の offset は UTF-16 の位置。
pub fn parse(src : String) -> Document raise XmlError {
  guard src.length() > 0 && src.at(0) == 0xFEFF else { return build(src) }
  let doc = build(src.unsafe_substring(start=1, end=src.length())) catch {
    XmlError(offset~, message~) => raise XmlError(offset=offset + 1, message~)
  }
  { ..doc, bom: true, }
}

///|
/// BOM を外した文字列から木を作る。
fn build(src : String) -> Document raise XmlError {
  let r = Reader(src)
  let top : Array[Node] = []
  let stack : Array[Element] = []
  fn add(node : Node) {
    match stack.last() {
      Some(parent) => parent.children.push(node)
      None => top.push(node)
    }
  }

  while r.next() is Some(ev) {
    match ev {
      StartTag(tag) => {
        let e : Element = {
          name: tag.name.to_owned(),
          attrs: tag.attrs.map(a => {
            name: a.name.to_owned(),
            raw: a.raw.to_owned(),
            quote: a.quote,
            space: common(a.space),
            eq: common(a.eq),
          }),
          children: [],
          tail: common(tag.tail),
          self_closing: tag.self_closing,
          end_tail: "",
        }
        add(Element(e))
        if !tag.self_closing {
          stack.push(e)
        }
      }
      EndTag(tail~, ..) =>
        // Reader がタグの対応を確かめているので、stack は空でない
        stack.unsafe_pop().end_tail = common(tail)
      Text(raw) => add(Text({ raw: raw.to_owned(), }))
      CData(s) => add(CData(s.to_owned()))
      Comment(s) => add(Comment(s.to_owned()))
      Pi(target~, rest~) =>
        add(Pi(target=target.to_owned(), rest=rest.to_owned()))
      Decl(rest) => add(Decl(rest.to_owned()))
      Doctype(s) => add(Doctype(s.to_owned()))
    }
  }
  { bom: false, children: top, }
}

///|
/// よく出る短い空白を、同じ文字列で共有する。数十万のセルを読むときの割り当てを減らす。
fn common(v : StringView) -> String {
  match v {
    "" => ""
    " " => " "
    "=" => "="
    _ => v.to_owned()
  }
}

///|
/// 文書を文字列に書く。BOM は書かない。
pub fn Document::to_string(self : Document) -> String {
  let buf = StringBuilder()
  for n in self.children {
    write_node(buf, n)
  }
  buf.to_string()
}

///|
/// 文書を UTF-8 のバイト列に書く。読んだときに BOM があれば付ける。
pub fn Document::to_bytes(self : Document) -> Bytes {
  @utf8.encode(self.to_string(), bom=self.bom)
}

///|
/// 要素1つを、書かれたままの形で文字列に書く。
pub fn Element::to_string(self : Element) -> String {
  let buf = StringBuilder()
  write_element(buf, self)
  buf.to_string()
}

///|
fn write_node(buf : StringBuilder, n : Node) -> Unit {
  match n {
    Element(e) => write_element(buf, e)
    Text(t) => buf.write_string(t.raw)
    CData(s) => {
      buf.write_string("<![CDATA[")
      buf.write_string(s)
      buf.write_string("]]>")
    }
    Comment(s) => {
      buf.write_string("<!--")
      buf.write_string(s)
      buf.write_string("-->")
    }
    Pi(target~, rest~) => {
      buf.write_string("<?")
      buf.write_string(target)
      buf.write_string(rest)
      buf.write_string("?>")
    }
    Decl(rest) => {
      buf.write_string("<?xml")
      buf.write_string(rest)
      buf.write_string("?>")
    }
    Doctype(s) => {
      buf.write_string("<!DOCTYPE")
      buf.write_string(s)
      buf.write_char('>')
    }
  }
}

///|
fn write_element(buf : StringBuilder, e : Element) -> Unit {
  buf.write_char('<')
  buf.write_string(e.name)
  for a in e.attrs {
    buf.write_string(a.space)
    buf.write_string(a.name)
    buf.write_string(a.eq)
    buf.write_char(a.quote.to_char())
    buf.write_string(a.raw)
    buf.write_char(a.quote.to_char())
  }
  buf.write_string(e.tail)
  if e.children.is_empty() && e.self_closing {
    buf.write_string("/>")
    return
  }
  buf.write_char('>')
  for c in e.children {
    write_node(buf, c)
  }
  buf.write_string("</")
  buf.write_string(e.name)
  buf.write_string(e.end_tail)
  buf.write_char('>')
}

///|
/// 新しい文書。xlsx の部品を新しく作るときに使う。
/// 先頭に `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>` と改行を書く。BOM は付けない。
pub fn Document::Document(root : Element) -> Document {
  {
    bom: false,
    children: [
      Decl(" version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\""),
      Text({ raw: "\n", }),
      Element(root),
    ],
  }
}
