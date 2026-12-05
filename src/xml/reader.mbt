///|
/// 開始タグの属性1つを、書かれたままの部品で持つ。どれも読んでいる文字列の一部を指す。
/// `<c  r = 'A1'>` なら、space=`  `、name=`r`、eq=` = `、quote=`'`、raw=`A1`。
pub(all) struct RawAttr {
  space : StringView
  name : StringView
  eq : StringView
  quote : Quote
  raw : StringView
}

///|
/// 開始タグ。tail は最後の属性の後ろから `>` か `/>` までの空白。
pub(all) struct RawTag {
  name : StringView
  attrs : Array[RawAttr]
  tail : StringView
  self_closing : Bool
}

///|
/// 引き出し型（pull）で読む1つの出来事。中身は読んでいる文字列の一部を指し、書かれたままの形で返す。
/// 文字の参照を戻すには、文字データは `unescape_text`、属性は `RawAttr::value` を使う。
pub(all) enum Event {
  /// `<?xml ...?>`。中身は `xml` の後ろから `?>` の前まで（先頭の空白を含む）
  Decl(StringView)
  StartTag(RawTag)
  /// `</name tail>`
  EndTag(name~ : StringView, tail~ : StringView)
  /// 文字データ。参照は戻していない
  Text(StringView)
  /// `<![CDATA[` と `]]>` の間
  CData(StringView)
  /// `<!--` と `-->` の間
  Comment(StringView)
  /// `<?target rest?>`。rest は target の後ろから `?>` の前まで（先頭の空白を含む）
  Pi(target~ : StringView, rest~ : StringView)
  /// `<!DOCTYPE` と `>` の間。内部サブセットの宣言は解釈しない
  Doctype(StringView)
}

///|
/// XML の文字列を前から読み、出来事を1つずつ返す。
/// 木を作らないので、大きなシートを読むときや、変えたセルの所だけを差し替えて書き戻すときに使う。
/// 出来事の位置は `event_start` と `event_end` で分かる。元の文字列のその範囲が、出来事の書かれたままの形。
/// 整形式（タグの対応、属性の重複、参照の綴り、根の要素が1つ）は読みながら確かめ、破れていれば XmlError。
struct Reader {
  src : String
  mut pos : Int32
  mut ev_start : Int32
  stack : Array[StringView]
  mut seen_root : Bool
  mut seen_doctype : Bool
}

///|
pub fn Reader::Reader(src : String) -> Reader {
  {
    src,
    pos: 0,
    ev_start: 0,
    stack: [],
    seen_root: false,
    seen_doctype: false,
  }
}

///|
/// 直前に返した出来事の、元の文字列での始まり。
pub fn Reader::event_start(self : Reader) -> Int32 {
  self.ev_start
}

///|
/// 直前に返した出来事の、元の文字列での終わり（その次の位置）。
pub fn Reader::event_end(self : Reader) -> Int32 {
  self.pos
}

///|
/// いま開いている要素の深さ。根の開始タグを返した直後は 1。
pub fn Reader::depth(self : Reader) -> Int32 {
  self.stack.length()
}

///|
/// 属性の意味の値。参照を戻し、書かれたままのタブと改行を空白にする。
pub fn RawAttr::value(self : RawAttr) -> String {
  unescape_attr(self.raw)
}

///|
/// `view` の中に XML 1.0 の Char でない文字があれば断る。`base` は view の始まりの位置。
fn Reader::check_chars(
  self : Reader,
  view : StringView,
  base : Int32,
) -> Unit raise XmlError {
  if first_invalid_char(view) is Some(i) {
    raise self.fail("character not allowed in XML", at=base + i)
  }
}

///|
fn Reader::fail(self : Reader, message : String, at? : Int32) -> XmlError {
  XmlError(offset=at.unwrap_or(self.pos), message~)
}

///|
fn Reader::peek(self : Reader, offset : Int32) -> Int32 {
  let i = self.pos + offset
  if i < self.src.length() {
    self.src.at(i).to_int()
  } else {
    -1
  }
}

///|
fn Reader::view(self : Reader, start : Int32, end : Int32) -> StringView {
  self.src.unsafe_view(start~, end~)
}

///|
fn Reader::starts_with(self : Reader, s : String) -> Bool {
  self.pos + s.length() <= self.src.length() &&
  self.src.unsafe_range_equal(start=self.pos, s, other_start=0, len=s.length())
}

///|
/// 次の出来事。文書の終わりでは None。
pub fn Reader::next(self : Reader) -> Event? raise XmlError {
  let src = self.src
  let n = src.length()
  self.ev_start = self.pos
  if self.pos >= n {
    if self.stack.length() > 0 {
      let open = self.stack[self.stack.length() - 1]
      raise self.fail("unclosed element <\{open}>")
    }
    if !self.seen_root {
      raise self.fail("no root element")
    }
    return None
  }
  if src.at(self.pos) != '<' {
    return Some(self.read_text())
  }
  match self.peek(1) {
    '/' => Some(self.read_end_tag())
    '?' => Some(self.read_pi())
    '!' =>
      if self.starts_with("<!--") {
        Some(self.read_comment())
      } else if self.starts_with("<![CDATA[") {
        Some(self.read_cdata())
      } else if self.starts_with("<!DOCTYPE") {
        Some(self.read_doctype())
      } else {
        raise self.fail("unknown markup <!")
      }
    _ => Some(self.read_start_tag())
  }
}

///|
fn Reader::read_text(self : Reader) -> Event raise XmlError {
  let src = self.src
  let n = src.length()
  let start = self.pos
  let in_root = self.stack.length() > 0
  let all = self.view(0, n)
  let mut i = start
  while i < n {
    let c = src.at(i).to_int()
    if c == '<' {
      break
    }
    if !in_root && !is_space(c) {
      raise self.fail("text outside the root element", at=i)
    }
    if c == '&' {
      i = self.check_reference(i)
      continue
    }
    if c == '>' &&
      i - 2 >= start &&
      src.at(i - 1) == ']' &&
      src.at(i - 2) == ']' {
      raise self.fail("]]> is not allowed in text", at=i - 2)
    }
    i += self.char_len(all, i, c)
  }
  self.pos = i
  Text(self.view(start, i))
}

///|
/// `src[at]` の `&` から始まる参照を確かめ、`;` の次の位置を返す。
fn Reader::check_reference(self : Reader, at : Int32) -> Int32 raise XmlError {
  let rest = self.view(at, self.src.length())
  match decode_reference(rest, 0) {
    Some((_, next)) => at + next
    None => raise self.fail("bad reference", at~)
  }
}

///|
fn is_space(c : Int32) -> Bool {
  c == ' ' || c == '\n' || c == '\t' || c == '\r'
}

///|
fn Reader::skip_space(self : Reader) -> Unit {
  while is_space(self.peek(0)) {
    self.pos += 1
  }
}

///|
/// 名前の文字。ASCII の外は、XML 1.0 の範囲を細かく分けずに受け入れる。
fn is_name_start(c : Int32) -> Bool {
  (c >= 'a' && c <= 'z') ||
  (c >= 'A' && c <= 'Z') ||
  c == '_' ||
  c == ':' ||
  c >= 0xC0
}

///|
fn is_name_char(c : Int32) -> Bool {
  is_name_start(c) ||
  (c >= '0' && c <= '9') ||
  c == '-' ||
  c == '.' ||
  c == 0xB7
}

///|
fn Reader::read_name(self : Reader) -> StringView raise XmlError {
  let start = self.pos
  guard is_name_start(self.peek(0)) else { raise self.fail("expected a name") }
  self.pos += 1
  while is_name_char(self.peek(0)) {
    self.pos += 1
  }
  self.view(start, self.pos)
}

///|
fn Reader::read_start_tag(self : Reader) -> Event raise XmlError {
  if self.stack.length() == 0 && self.seen_root {
    raise self.fail("content after the root element")
  }
  self.pos += 1
  let name = self.read_name()
  let attrs : Array[RawAttr] = []
  let src = self.src
  let n = src.length()
  let mut tail = self.view(self.pos, self.pos)
  let mut self_closing = false
  while true {
    let space_start = self.pos
    self.skip_space()
    let space = self.view(space_start, self.pos)
    match self.peek(0) {
      '>' => {
        tail = space
        self.pos += 1
        break
      }
      '/' => {
        guard self.peek(1) == '>' else { raise self.fail("expected />") }
        tail = space
        self_closing = true
        self.pos += 2
        break
      }
      -1 => raise self.fail("unexpected end in a start tag")
      _ => ()
    }
    guard space.length() > 0 else {
      raise self.fail("expected a space before an attribute")
    }
    let name_start = self.pos
    let attr_name = self.read_name()
    let eq_start = self.pos
    self.skip_space()
    guard self.peek(0) == '=' else { raise self.fail("expected =") }
    self.pos += 1
    self.skip_space()
    let eq = self.view(eq_start, self.pos)
    let q = self.peek(0)
    guard q == '"' || q == '\'' else { raise self.fail("expected a quote") }
    self.pos += 1
    let value_start = self.pos
    let all = self.view(0, n)
    let mut i = value_start
    while true {
      guard i < n else { raise self.fail("unclosed attribute value", at=i) }
      let c = src.at(i).to_int()
      if c == q {
        break
      }
      if c == '<' {
        raise self.fail("< is not allowed in an attribute value", at=i)
      }
      if c == '&' {
        i = self.check_reference(i)
        continue
      }
      i += self.char_len(all, i, c)
    }
    let raw = self.view(value_start, i)
    self.pos = i + 1
    for a in attrs {
      if a.name == attr_name {
        raise self.fail("duplicate attribute \{attr_name}", at=name_start)
      }
    }
    attrs.push({
      space,
      name: attr_name,
      eq,
      quote: if q == '"' {
        Double
      } else {
        Single
      },
      raw,
    })
  }
  self.seen_root = true
  if !self_closing {
    self.stack.push(name)
  }
  StartTag({ name, attrs, tail, self_closing, })
}

///|
fn Reader::read_end_tag(self : Reader) -> Event raise XmlError {
  let at = self.pos
  self.pos += 2
  let name = self.read_name()
  let tail_start = self.pos
  self.skip_space()
  let tail = self.view(tail_start, self.pos)
  guard self.peek(0) == '>' else { raise self.fail("expected >") }
  self.pos += 1
  guard self.stack.pop() is Some(open) else {
    raise self.fail("end tag </\{name}> without a start tag", at~)
  }
  guard open == name else {
    raise self.fail("end tag </\{name}> does not match <\{open}>", at~)
  }
  EndTag(name~, tail~)
}

///|
/// `end` を探し、見つけた位置を返す。pos は動かさない。
fn Reader::find(
  self : Reader,
  end : String,
  what : String,
) -> Int32 raise XmlError {
  match self.src.unsafe_view(start=self.pos, end=self.src.length()).find(end) {
    Some(i) => self.pos + i
    None => raise self.fail("unclosed \{what}")
  }
}

///|
fn Reader::read_comment(self : Reader) -> Event raise XmlError {
  self.pos += 4
  let start = self.pos
  let end = self.find("--", "comment")
  guard self.src.unsafe_view(start=end, end=self.src.length()).has_prefix("-->") else {
    raise self.fail("-- is not allowed in a comment", at=end)
  }
  self.pos = end + 3
  let body = self.view(start, end)
  self.check_chars(body, start)
  Comment(body)
}

///|
fn Reader::read_cdata(self : Reader) -> Event raise XmlError {
  guard self.stack.length() > 0 else {
    raise self.fail("CDATA outside the root element")
  }
  self.pos += 9
  let start = self.pos
  let end = self.find("]]>", "CDATA section")
  self.pos = end + 3
  let body = self.view(start, end)
  self.check_chars(body, start)
  CData(body)
}

///|
fn Reader::read_pi(self : Reader) -> Event raise XmlError {
  let at = self.pos
  self.pos += 2
  let target = self.read_name()
  let rest_start = self.pos
  if !(self.peek(0) == '?' && self.peek(1) == '>') && !is_space(self.peek(0)) {
    raise self.fail("expected a space after the processing instruction target")
  }
  let end = self.find("?>", "processing instruction")
  self.pos = end + 2
  let rest = self.view(rest_start, end)
  self.check_chars(rest, rest_start)
  if target.to_lower() == "xml" {
    guard target == "xml" && at == 0 else {
      raise self.fail("the XML declaration must be at the start", at~)
    }
    return Decl(rest)
  }
  Pi(target~, rest~)
}

///|
fn Reader::read_doctype(self : Reader) -> Event raise XmlError {
  if self.seen_root || self.seen_doctype {
    raise self.fail("DOCTYPE must come once, before the root element")
  }
  self.seen_doctype = true
  self.pos += 9
  guard is_space(self.peek(0)) else {
    raise self.fail("expected a space after <!DOCTYPE")
  }
  let start = self.pos
  let src = self.src
  let n = src.length()
  let mut depth = 0
  let mut quote = -1
  while self.pos < n {
    let c = src.at(self.pos).to_int()
    if quote >= 0 {
      if c == quote {
        quote = -1
      }
    } else if c == '"' || c == '\'' {
      quote = c
    } else if c == '[' {
      depth += 1
    } else if c == ']' {
      depth -= 1
    } else if c == '>' && depth == 0 {
      self.pos += 1
      let body = self.view(start, self.pos - 1)
      self.check_chars(body, start)
      return Doctype(body)
    }
    self.pos += 1
  }
  raise self.fail("unclosed DOCTYPE", at=start)
}

///|
/// `src[i]`（code unit は c）から始まる文字の code unit の数。XML 1.0 の Char でなければ断る。
fn Reader::char_len(
  self : Reader,
  all : StringView,
  i : Int32,
  c : Int32,
) -> Int32 raise XmlError {
  if c >= 0x20 && c < 0xD800 {
    return 1
  }
  match xml_char_len(all, i) {
    0 => raise self.fail("character not allowed in XML", at=i)
    len => len
  }
}
