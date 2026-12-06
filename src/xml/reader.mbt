///|
/// 開始タグの属性1つを、書かれたままの部品で持つ。どれも読んでいるバイト列（UTF-8）の一部を指す。
/// `<c  r = 'A1'>` なら、space=`  `、name=`r`、eq=` = `、quote=`'`、raw=`A1`。
pub(all) struct RawAttr {
  space : BytesView
  name : BytesView
  eq : BytesView
  quote : Quote
  raw : BytesView
}

///|
/// 開始タグ。tail は最後の属性の後ろから `>` か `/>` までの空白。
/// 属性は、名前の後ろから tail の前までの書かれたままの並び（attr_text）で持ち、`attr` か `attrs` で読む。
/// WHY 属性ごとに RawAttr を作らない: シートのセルの数（数十万）だけ開始タグを読み、属性ごとの割り当てと解放が
/// 開く時間の大きな部分を占めていた。並びは Reader が読むときに確かめているので、切り出しは失敗しない。
pub(all) struct RawTag {
  name : BytesView
  attr_text : BytesView
  tail : BytesView
  self_closing : Bool
}

///|
/// 開始タグの属性を、割り当てずに前から 1 つずつ読む読み手。`advance` が true を返す間、`name_is` と `raw` で今の属性を見る。
/// 属性ごとに RawAttr を作らず、名前ごとに並びを読み直さないため、セルの数だけ読むシートで使う。
pub struct AttrCursor {
  priv text : BytesView
  priv mut next : Int32
  priv mut space : Int32
  priv mut name : Int32
  priv mut name_end : Int32
  priv mut value : Int32
  priv mut value_end : Int32
}

///|
pub fn RawTag::cursor(self : RawTag) -> AttrCursor {
  {
    text: self.attr_text,
    next: 0,
    space: 0,
    name: 0,
    name_end: 0,
    value: 0,
    value_end: 0,
  }
}

///|
/// 次の属性へ進む。もう無ければ false。並びは Reader が読むときに確かめているので、ここでは確かめない。
pub fn AttrCursor::advance(self : AttrCursor) -> Bool {
  let t = self.text
  let n = t.length()
  let mut i = self.next
  if i >= n {
    return false
  }
  self.space = i
  while i < n && is_space(t.unsafe_get(i).to_int()) {
    i += 1
  }
  self.name = i
  while i < n && t.unsafe_get(i) != b'=' && !is_space(t.unsafe_get(i).to_int()) {
    i += 1
  }
  self.name_end = i
  while t.unsafe_get(i) != b'"' && t.unsafe_get(i) != b'\'' {
    i += 1
  }
  let q = t.unsafe_get(i)
  i += 1
  self.value = i
  while t.unsafe_get(i) != q {
    i += 1
  }
  self.value_end = i
  self.next = i + 1
  true
}

///|
/// 今の属性の名前が name か。接頭辞を含めて比べる。
pub fn AttrCursor::name_is(self : AttrCursor, name : BytesView) -> Bool {
  same_bytes(self.text, self.name, self.name_end, name)
}

///|
/// 今の属性の書かれたままの値（引用符の内側）。
pub fn AttrCursor::raw(self : AttrCursor) -> BytesView {
  self.text[self.value:self.value_end]
}

///|
/// 今の属性を RawAttr にする。
fn AttrCursor::to_attr(self : AttrCursor) -> RawAttr {
  let t = self.text
  {
    space: t[self.space:self.name],
    name: t[self.name:self.name_end],
    eq: t[self.name_end:self.value - 1],
    quote: if t[self.value - 1] == b'"' {
      Double
    } else {
      Single
    },
    raw: t[self.value:self.value_end],
  }
}

///|
/// 属性の書かれたままの値（引用符の内側）。名前は接頭辞を含めて比べる。無ければ None。
pub fn RawTag::attr(self : RawTag, name : BytesView) -> BytesView? {
  let c = self.cursor()
  while c.advance() {
    if c.name_is(name) {
      return Some(c.raw())
    }
  }
  None
}

///|
/// 属性を書かれた順に。
pub fn RawTag::attrs(self : RawTag) -> Array[RawAttr] {
  let c = self.cursor()
  let out = []
  while c.advance() {
    out.push(c.to_attr())
  }
  out
}

///|
/// t[a:b] が name と同じバイトか。
fn same_bytes(t : BytesView, a : Int32, b : Int32, name : BytesView) -> Bool {
  guard b - a == name.length() else { return false }
  for k in 0..<(b - a) {
    if t.unsafe_get(a + k) != name.unsafe_get(k) {
      return false
    }
  }
  true
}

///|
/// 引き出し型（pull）で読む1つの出来事。中身は読んでいるバイト列の一部を指し、書かれたままの形で返す。
/// 文字の参照を戻すには、文字データは `unescape_utf8`、属性は `RawAttr::value` を使う。参照の無い部分を
/// 文字列にするには `utf8_string` を使う。Reader が UTF-8 として確かめた後なので、どれも失敗しない。
pub(all) enum Event {
  /// `<?xml ...?>`。中身は `xml` の後ろから `?>` の前まで（先頭の空白を含む）
  Decl(BytesView)
  StartTag(RawTag)
  /// `</name tail>`
  EndTag(name~ : BytesView, tail~ : BytesView)
  /// 文字データ。参照は戻していない
  Text(BytesView)
  /// `<![CDATA[` と `]]>` の間
  CData(BytesView)
  /// `<!--` と `-->` の間
  Comment(BytesView)
  /// `<?target rest?>`。rest は target の後ろから `?>` の前まで（先頭の空白を含む）
  Pi(target~ : BytesView, rest~ : BytesView)
  /// `<!DOCTYPE` と `>` の間。内部サブセットの宣言は解釈しない
  Doctype(BytesView)
}

///|
/// UTF-8 の XML のバイト列を前から読み、出来事を1つずつ返す。BOM は渡す前に外す。
/// 木を作らないので、大きなシートを読むときや、変えたセルの所だけを差し替えて書き戻すときに使う。
/// WHY 文字列でなくバイト列を読む: 10MB ほどのシートを UTF-16 の String にすると、2 倍の大きさを一時に取る。
/// 出来事の位置は `event_start` と `event_end` で分かる（文書の頭からのバイトの位置）。元のバイト列のその範囲が、出来事の書かれたままの形。
/// 整形式（タグの対応、属性の重複、参照の綴り、根の要素が1つ、UTF-8 と XML 1.0 の Char）は読みながら確かめ、破れていれば XmlError。
///
/// 文書を塊に分けて渡すこともできる（`Reader::streaming`、`feed`、`step`）。読み手は、読み終えていない残りと
/// 新しい塊をつないだ窓（src）だけを持つ。窓は塊を受け取るたびに新しく作り、前の窓は書き換えないので、
/// 前に返した出来事のバイト列は、その後に塊を受け取っても同じに読める。
/// WHY: 展開すると 10MB ほどになるシートの部品を、全部を展開せずに読むため。
struct Reader {
  /// 窓。文書の [base, base + src.length()) の部分
  mut src : BytesView
  /// 窓の頭の、文書の頭からの位置
  mut base : Int32
  /// 最後の塊まで受け取ったか。受け取る前は、窓の終わりで切れた出来事を断らずに NeedMore にする
  mut final_ : Bool
  /// 窓を作り直しても残す位置（文書の頭から）。`view` で切り出す範囲の頭
  mut keep_from : Int32?
  /// 窓の中の位置
  mut pos : Int32
  mut ev_start : Int32
  /// 開いている要素の名前。窓を指すので、指している窓は要素が閉じるまで捨てられない。
  /// 窓を書き換えずに作り直す決まりがあるので、塊を受け取った後も名前は同じに読める（窓を使い回すと壊れる）
  stack : Array[BytesView]
  /// read_start_tag が属性の名前の位置を控える（タグごとに空にして使い回す）
  names : Array[Int32]
  mut seen_root : Bool
  mut seen_doctype : Bool
}

///|
/// 文書を丸ごと読む読み手。最後の塊を 1 つ受け取った読み手と同じ。
pub fn Reader::Reader(src : BytesView) -> Reader {
  {
    src,
    base: 0,
    final_: true,
    keep_from: None,
    pos: 0,
    ev_start: 0,
    stack: [],
    names: [],
    seen_root: false,
    seen_doctype: false,
  }
}

///|
/// 塊を `feed` で受け取りながら読む読み手。まだ何も受け取っていない。
pub fn Reader::streaming() -> Reader {
  { ..Reader(b""), final_: false, }
}

///|
/// `step` の答え。
pub(all) enum Step {
  /// 次の出来事
  Ev(Event)
  /// 次の出来事が窓の中で終わらない。`feed` で次の塊を渡してから、もう一度 `step` を呼ぶ
  NeedMore
  /// 文書の終わり
  End
}

///|
/// 次の塊を渡す。last は、それが最後の塊か。`step` が NeedMore を返した後か、読み始める前に呼ぶ。
/// more は写すので、呼んだ後に書き換えてよい。
/// 窓は、読み終えていない出来事の頭（keep があればそこ）から後ろを写し直す。1 つの出来事（大きな文字データ、
/// keep で残す子）が長いほど、塊ごとに写す量が増える。壊れた出来事も、最後の塊までは NeedMore になるので、
/// 壊れた所から後ろを全部窓に溜めてから断る。どちらも xlsx のシートでは、壊れたか稀なブックでしか起きない。
pub fn Reader::feed(self : Reader, more : BytesView, last~ : Bool) -> Unit {
  guard !self.final_ else { abort("feed after the last chunk") }
  // 窓の中で残す所の頭。読み終えていない所か、keep の所の早い方
  let cut = match self.keep_from {
    Some(k) => if k - self.base < self.pos { k - self.base } else { self.pos }
    None => self.pos
  }
  let rest = self.src[cut:]
  let next = FixedArray::make(rest.length() + more.length(), b'\x00')
  next.blit_from_bytesview(0, rest)
  next.blit_from_bytesview(rest.length(), more)
  self.src = next.unsafe_reinterpret_as_bytes()
  self.base += cut
  self.pos -= cut
  self.ev_start -= cut
  self.final_ = last
}

///|
/// 窓を作り直しても、文書の at から先を残す。None で残すのをやめる。
/// at から後の出来事を、終わってから `view` でまとめて切り出すときに使う。
pub fn Reader::keep(self : Reader, at : Int32?) -> Unit {
  self.keep_from = at
}

///|
/// 文書の [start, end) のバイト列。窓の中（読み終えていない所か、keep で残した所）にある範囲だけを切れる。
pub fn Reader::view(self : Reader, start : Int32, end : Int32) -> BytesView {
  self.src[start - self.base:end - self.base]
}

///|
/// 直前に返した出来事の、元のバイト列での始まり。
pub fn Reader::event_start(self : Reader) -> Int32 {
  self.base + self.ev_start
}

///|
/// 直前に返した出来事の、元のバイト列での終わり（その次の位置）。
pub fn Reader::event_end(self : Reader) -> Int32 {
  self.base + self.pos
}

///|
/// いま開いている要素の深さ。根の開始タグを返した直後は 1。
pub fn Reader::depth(self : Reader) -> Int32 {
  self.stack.length()
}

///|
/// 属性の意味の値。参照を戻し、書かれたままのタブと改行を空白にする。
pub fn RawAttr::value(self : RawAttr) -> String {
  attr_value(self.raw)
}

///|
/// 属性の書かれたままの値（`RawTag::attr` が返すもの）を、意味の値にする。`RawAttr::value` と同じ。
pub fn attr_value(raw : BytesView) -> String {
  unescape_attr(utf8_string(raw))
}

///|
/// `view` の中に XML 1.0 の Char でない文字があれば断る。`base` は view の始まりの位置。
fn Reader::check_chars(
  self : Reader,
  view : BytesView,
  base : Int32,
) -> Unit raise XmlError {
  if first_invalid_utf8(view) is Some(i) {
    raise self.fail("character not allowed in XML", at=base + i)
  }
}

///|
fn Reader::fail(self : Reader, message : String, at? : Int32) -> XmlError {
  XmlError(offset=self.base + at.unwrap_or(self.pos), message~)
}

///|
fn Reader::peek(self : Reader, offset : Int32) -> Int32 {
  let i = self.pos + offset
  if i < self.src.length() {
    self.src.unsafe_get(i).to_int()
  } else {
    -1
  }
}

///|
/// 窓の中の位置で切る。
fn Reader::in_window(self : Reader, start : Int32, end : Int32) -> BytesView {
  self.src.unsafe_view(start~, end~)
}

///|
fn Reader::starts_with(self : Reader, s : Bytes) -> Bool {
  self.in_window(self.pos, self.src.length()).has_prefix(s)
}

///|
/// 次の出来事。文書の終わりでは None。塊を受け取りながら読む読み手では `step` を使う。
pub fn Reader::next(self : Reader) -> Event? raise XmlError {
  match self.step() {
    Ev(e) => Some(e)
    End => None
    NeedMore => raise self.fail("more input is needed")
  }
}

///|
/// 次の出来事か、次の塊が要ることか、文書の終わり。
/// 最後の塊を受け取る前は、窓の終わりで切れた出来事を断らずに NeedMore を返し、状態をその出来事の頭に戻す。
/// 本当に壊れた出来事も、最後の塊を受け取るまでは NeedMore になり、受け取った後に同じ読みで断る。
pub fn Reader::step(self : Reader) -> Step raise XmlError {
  self.ev_start = self.pos
  if self.final_ {
    return match self.read_event() {
      Some(e) => Ev(e)
      None => End
    }
  }
  // 断った読みが変える状態は seen_doctype だけ（積むのと降ろすのは、読みが通ってから）
  let seen_doctype = self.seen_doctype
  let ev = self.read_event() catch { _ => None }
  match ev {
    // 文字データは次の `<` で終わる。窓の終わりまで続いたら、続きがあるかもしれない
    Some(Text(_)) if self.pos >= self.src.length() => ()
    Some(e) => return Ev(e)
    // 窓が尽きたか、窓の終わりで切れて読めなかった
    None => ()
  }
  self.pos = self.ev_start
  self.seen_doctype = seen_doctype
  NeedMore
}

///|
/// 窓の中の次の出来事を読む。窓が尽きたら None。
fn Reader::read_event(self : Reader) -> Event? raise XmlError {
  let src = self.src
  let n = src.length()
  if self.pos >= n {
    guard self.final_ else { return None }
    if self.stack.length() > 0 {
      let open = self.stack[self.stack.length() - 1]
      raise self.fail("unclosed element <\{utf8_string(open)}>")
    }
    if !self.seen_root {
      raise self.fail("no root element")
    }
    return None
  }
  if src.unsafe_get(self.pos) != b'<' {
    return Some(self.read_text())
  }
  match self.peek(1) {
    '/' => Some(self.read_end_tag())
    '?' => Some(self.read_pi())
    '!' =>
      if self.starts_with(b"<!--") {
        Some(self.read_comment())
      } else if self.starts_with(b"<![CDATA[") {
        Some(self.read_cdata())
      } else if self.starts_with(b"<!DOCTYPE") {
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
  let mut i = start
  while i < n {
    let c = src.unsafe_get(i).to_int()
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
      src.unsafe_get(i - 1) == b']' &&
      src.unsafe_get(i - 2) == b']' {
      raise self.fail("]]> is not allowed in text", at=i - 2)
    }
    i += self.char_len(i, c)
  }
  self.pos = i
  Text(self.in_window(start, i))
}

///|
/// `src[at]` の `&` から始まる参照を確かめ、`;` の次の位置を返す。参照の綴りは ASCII なので、`;` までを文字列にして読む。
fn Reader::check_reference(self : Reader, at : Int32) -> Int32 raise XmlError {
  let n = self.src.length()
  let semi = for i in (at + 1)..<n {
    if self.src.unsafe_get(i) == b';' {
      break i
    }
  } nobreak {
    raise self.fail("bad reference", at~)
  }
  let text = @utf8.decode_lossy(self.in_window(at, semi + 1))
  match decode_reference(text, 0) {
    Some((_, next)) if next == text.length() => semi + 1
    _ => raise self.fail("bad reference", at~)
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
/// 名前の文字（code point）。ASCII の外は、XML 1.0 の範囲を細かく分けずに受け入れる。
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
fn Reader::read_name(self : Reader) -> BytesView raise XmlError {
  let start = self.pos
  guard self.name_char_len(true) is len && len > 0 else {
    raise self.fail("expected a name")
  }
  self.pos += len
  while self.name_char_len(false) is len && len > 0 {
    self.pos += len
  }
  self.in_window(start, self.pos)
}

///|
/// pos から始まる名前の文字のバイトの数。名前の文字でなければ 0。ASCII の外は UTF-8 として読めるものだけを受ける。
fn Reader::name_char_len(self : Reader, first : Bool) -> Int32 {
  let c = self.peek(0)
  if c < 0 {
    0
  } else if c < 0x80 {
    let ok = if first { is_name_start(c) } else { is_name_char(c) }
    if ok {
      1
    } else {
      0
    }
  } else {
    match utf8_decode_at(self.src, self.pos) {
      Some((cp, len)) if is_name_char(cp) && is_xml_char(cp) => len
      _ => 0
    }
  }
}

///|
fn Reader::read_start_tag(self : Reader) -> Event raise XmlError {
  if self.stack.length() == 0 && self.seen_root {
    raise self.fail("content after the root element")
  }
  self.pos += 1
  let name = self.read_name()
  let attrs_start = self.pos
  // 属性の名前の (始まり, 終わり)。重なりを確かめるのに使い、タグごとに空にする
  let names = self.names
  names.clear()
  let src = self.src
  let n = src.length()
  let mut attrs_end = self.pos
  let mut self_closing = false
  while true {
    let space_start = self.pos
    self.skip_space()
    match self.peek(0) {
      '>' => {
        attrs_end = space_start
        self.pos += 1
        break
      }
      '/' => {
        guard self.peek(1) == '>' else { raise self.fail("expected />") }
        attrs_end = space_start
        self_closing = true
        self.pos += 2
        break
      }
      -1 => raise self.fail("unexpected end in a start tag")
      _ => ()
    }
    guard self.pos > space_start else {
      raise self.fail("expected a space before an attribute")
    }
    let name_start = self.pos
    let attr_name = self.read_name()
    self.skip_space()
    guard self.peek(0) == '=' else { raise self.fail("expected =") }
    self.pos += 1
    self.skip_space()
    let q = self.peek(0)
    guard q == '"' || q == '\'' else { raise self.fail("expected a quote") }
    self.pos += 1
    let value_start = self.pos
    let mut i = value_start
    while true {
      guard i < n else { raise self.fail("unclosed attribute value", at=i) }
      let c = src.unsafe_get(i).to_int()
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
      i += self.char_len(i, c)
    }
    self.pos = i + 1
    let name_end = name_start + attr_name.length()
    for k = 0; k < names.length(); k = k + 2 {
      if same_bytes(src, names[k], names[k + 1], attr_name) {
        raise self.fail(
          "duplicate attribute \{utf8_string(attr_name)}",
          at=name_start,
        )
      }
    }
    names.push(name_start)
    names.push(name_end)
  }
  self.seen_root = true
  if !self_closing {
    self.stack.push(name)
  }
  let attr_text = self.in_window(attrs_start, attrs_end)
  let tail = self.in_window(
    attrs_end,
    self.pos - (if self_closing { 2 } else { 1 }),
  )
  StartTag({ name, attr_text, tail, self_closing, })
}

///|
fn Reader::read_end_tag(self : Reader) -> Event raise XmlError {
  let at = self.pos
  self.pos += 2
  let name = self.read_name()
  let tail_start = self.pos
  self.skip_space()
  let tail = self.in_window(tail_start, self.pos)
  guard self.peek(0) == '>' else { raise self.fail("expected >") }
  self.pos += 1
  // 合っているのを確かめてから降ろす。断るときに積んだものを変えないので、step は読みの前に戻せる
  let depth = self.stack.length()
  guard depth > 0 else {
    raise self.fail("end tag </\{utf8_string(name)}> without a start tag", at~)
  }
  let open = self.stack[depth - 1]
  guard open == name else {
    raise self.fail(
      "end tag </\{utf8_string(name)}> does not match <\{utf8_string(open)}>",
      at~,
    )
  }
  self.stack.unsafe_pop() |> ignore
  EndTag(name~, tail~)
}

///|
/// `end` を探し、見つけた位置を返す。pos は動かさない。
fn Reader::find(
  self : Reader,
  end : Bytes,
  what : String,
) -> Int32 raise XmlError {
  match self.in_window(self.pos, self.src.length()).find(end) {
    Some(i) => self.pos + i
    None => raise self.fail("unclosed \{what}")
  }
}

///|
fn Reader::read_comment(self : Reader) -> Event raise XmlError {
  self.pos += 4
  let start = self.pos
  let end = self.find(b"--", "comment")
  guard self.in_window(end, self.src.length()).has_prefix(b"-->") else {
    raise self.fail("-- is not allowed in a comment", at=end)
  }
  self.pos = end + 3
  let body = self.in_window(start, end)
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
  let end = self.find(b"]]>", "CDATA section")
  self.pos = end + 3
  let body = self.in_window(start, end)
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
  let end = self.find(b"?>", "processing instruction")
  self.pos = end + 2
  let rest = self.in_window(rest_start, end)
  self.check_chars(rest, rest_start)
  if target is [b'x' | b'X', b'm' | b'M', b'l' | b'L'] {
    guard target == b"xml" && self.base + at == 0 else {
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
    let c = src.unsafe_get(self.pos).to_int()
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
      let body = self.in_window(start, self.pos - 1)
      self.check_chars(body, start)
      return Doctype(body)
    }
    self.pos += 1
  }
  raise self.fail("unclosed DOCTYPE", at=start)
}

///|
/// `src[i]`（バイトは c）から始まる文字のバイトの数。UTF-8 として読めないか、XML 1.0 の Char でなければ断る。
fn Reader::char_len(
  self : Reader,
  i : Int32,
  c : Int32,
) -> Int32 raise XmlError {
  if c >= 0x20 && c < 0x80 {
    return 1
  }
  match utf8_xml_char_len(self.src, i) {
    0 => raise self.fail("character not allowed in XML", at=i)
    len => len
  }
}
