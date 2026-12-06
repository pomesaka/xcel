///|
/// REGEXTEST、REGEXEXTRACT、REGEXREPLACE が使う正規表現。Excel の方言は PCRE2 なので、PCRE2 の構文のうち
/// よく使うものを、後戻りで照合する形で持つ。文字は Unicode の符号位置で数える。
/// 持つ構文: 文字と `\` の逃がし、`.`、`[...]`（範囲、否定、`\d` などの組、`[:alpha:]` などの POSIX の組）、
/// `^ $ \A \z \Z \b \B`、`( )`、`(?: )`、名前付きの組（`(?<n> )`、`(?P<n> )`、`(?'n' )`）、
/// `(?= ) (?! ) (?<= ) (?<! )`、`(?> )`、`* + ? {n} {n,} {n,m}` とその控えめ（`?`）と強欲（`+`）、`|`、
/// 後方参照（`\1`、`\k<n>`）、`(?i) (?m) (?s) (?x)` とその範囲を限る形（`(?i: )`）。
/// 持たない構文（`\p{..}`、再帰、条件の組、`\G` など）は、式を読むところで断る（#VALUE!）。
/// FIXME: `\d \w \s \b` と POSIX の組は ASCII だけにした（PCRE2 の UCP を付けない既定）。Excel が UCP を付けるかは
/// 確かめていない。

///|
priv enum RxClass {
  Range(Char, Char)
  Digit(Bool)
  Word(Bool)
  Space(Bool)
  Posix(String, Bool)
}

///|
priv enum RxNode {
  Empty
  Lit(Char, Bool)
  /// dotall なら改行にも合う
  Any(Bool)
  Set(Array[RxClass], Bool, Bool)
  /// multiline なら行の頭と終わりにも合う
  LineStart(Bool)
  LineEnd(Bool)
  TextStart
  TextEnd
  /// 終わりか、終わりの改行の前
  TextEndNl
  WordBound(Bool)
  Seq(Array[RxNode])
  Alt(Array[RxNode])
  Group(Int32, RxNode)
  NonCap(RxNode)
  /// 中身、最小、最大（-1 は上限なし）、欲張りか、強欲か
  Repeat(RxNode, Int32, Int32, Bool, Bool)
  /// 中身、前を見るか、否定か
  Look(RxNode, Bool, Bool)
  Atomic(RxNode)
  Backref(Ref[Int32], Bool)
}

///|
priv struct Regex {
  prog : Array[RxInst]
  /// 繰り返しが覚える位置の数
  regs : Int32
  /// 組の数（0 番は一致の全体なので数えない）
  groups : Int32
  names : Array[(String, Int32)]
}

///|
priv struct RxFlags {
  icase : Bool
  multiline : Bool
  dotall : Bool
  extended : Bool
}

///|
priv struct RxParser {
  src : Array[Char]
  mut pos : Int32
  mut groups : Int32
  names : Array[(String, Int32)]
  /// 名前で書いた後方参照。読み終えてから番号に直す
  pending : Array[(String, Ref[Int32])]
  /// 番号で書いた後方参照。読み終えてから、組があるかを確かめる
  numbered : Array[Int32]
}

///|
/// 式を読む。読めない式は #VALUE!。
fn Regex::parse(pattern : String, icase : Bool) -> Regex raise Fail {
  let p : RxParser = {
    src: pattern.to_array(),
    pos: 0,
    groups: 0,
    names: [],
    pending: [],
    numbered: [],
  }
  let flags = { icase, multiline: false, dotall: false, extended: false, }
  let root = p.alt(flags)
  if p.pos < p.src.length() {
    // 対になる ( の無い )
    raise Fail(Value)
  }
  for n in p.numbered {
    if n > p.groups {
      raise Fail(Value)
    }
  }
  for item in p.pending {
    let (name, slot) = item
    slot.val = match p.names.search_by(x => x.0 == name) {
      Some(i) => p.names[i].1
      None => raise Fail(Value)
    }
  }
  let c : RxCompiler = { regs: 0, }
  let prog = c.program(root)
  { prog, regs: c.regs, groups: p.groups, names: p.names, }
}

///|
fn RxParser::peek(self : RxParser) -> Char? {
  if self.pos < self.src.length() {
    Some(self.src[self.pos])
  } else {
    None
  }
}

///|
fn RxParser::eat(self : RxParser, c : Char) -> Bool {
  if self.peek() == Some(c) {
    self.pos += 1
    true
  } else {
    false
  }
}

///|
fn RxParser::next(self : RxParser) -> Char raise Fail {
  guard self.peek() is Some(c) else { raise Fail(Value) }
  self.pos += 1
  c
}

///|
/// `|` で分かれた並び。`)` か終わりで止まる。
fn RxParser::alt(self : RxParser, flags : RxFlags) -> RxNode raise Fail {
  let alts = []
  let mut flags = flags
  while true {
    let (node, after) = self.seq(flags)
    alts.push(node)
    // 並びの途中の (?i) は、同じ組の後ろの選択肢にも効く
    flags = after
    if !self.eat('|') {
      break
    }
  }
  if alts.length() == 1 {
    alts[0]
  } else {
    Alt(alts)
  }
}

///|
fn RxParser::seq(
  self : RxParser,
  flags : RxFlags,
) -> (RxNode, RxFlags) raise Fail {
  let items : Array[RxNode] = []
  let mut flags = flags
  while self.peek() is Some(c) && c != '|' && c != ')' {
    if flags.extended {
      if c == ' ' || c == '\t' || c == '\n' || c == '\r' {
        self.pos += 1
        continue
      }
      if c == '#' {
        while self.peek() is Some(d) && d != '\n' {
          self.pos += 1
        }
        continue
      }
    }
    // (?i) のように、並びの残りの flags だけを変える組
    if self.at_flag_group() {
      flags = self.flag_group(flags)
      continue
    }
    let atom = self.atom(flags)
    items.push(self.quantified(atom, flags))
  }
  let node = match items.length() {
    0 => Empty
    1 => items[0]
    _ => Seq(items)
  }
  (node, flags)
}

///|
/// `(?` の後が flags の文字だけで `)` で閉じるか。
fn RxParser::at_flag_group(self : RxParser) -> Bool {
  let s = self.src
  let mut i = self.pos
  if !(i + 2 < s.length() && s[i] == '(' && s[i + 1] == '?') {
    return false
  }
  i += 2
  while i < s.length() && "imsx-".contains_char(s[i]) {
    i += 1
  }
  i < s.length() && s[i] == ')' && i > self.pos + 2
}

///|
fn RxParser::flag_group(self : RxParser, flags : RxFlags) -> RxFlags raise Fail {
  self.pos += 2
  let f = self.flag_letters(flags)
  ignore(self.next())
  f
}

///|
/// `i`、`m`、`s`、`x` と、後ろを打ち消す `-` を読む。
fn RxParser::flag_letters(self : RxParser, flags : RxFlags) -> RxFlags {
  let mut on = true
  let mut f = flags
  while self.peek() is Some(c) && "imsx-".contains_char(c) {
    self.pos += 1
    match c {
      '-' => on = false
      'i' => f = { ..f, icase: on, }
      'm' => f = { ..f, multiline: on, }
      's' => f = { ..f, dotall: on, }
      _ => f = { ..f, extended: on, }
    }
  }
  f
}

///|
fn RxParser::quantified(
  self : RxParser,
  atom : RxNode,
  flags : RxFlags,
) -> RxNode raise Fail {
  let mut node = atom
  while true {
    let (min, max) = match self.peek() {
      Some('*') => {
        self.pos += 1
        (0, -1)
      }
      Some('+') => {
        self.pos += 1
        (1, -1)
      }
      Some('?') => {
        self.pos += 1
        (0, 1)
      }
      Some('{') =>
        match self.braces() {
          Some(b) => b
          None => break
        }
      _ => break
    }
    if !atom_can_repeat(node) {
      raise Fail(Value)
    }
    let reluctant = self.eat('?')
    let possessive = !reluctant && self.eat('+')
    node = Repeat(node, min, max, !reluctant, possessive)
    // a** は PCRE2 でも誤り
    if self.peek() is Some('*' | '+' | '?') && !flags.extended {
      raise Fail(Value)
    }
  }
  node
}

///|
fn atom_can_repeat(n : RxNode) -> Bool {
  match n {
    LineStart(_)
    | LineEnd(_)
    | TextStart
    | TextEnd
    | TextEndNl
    | WordBound(_)
    | Repeat(_, _, _, _, _) => false
    _ => true
  }
}

///|
/// `{n}`、`{n,}`、`{n,m}`。形が合わなければ None で、`{` はただの文字になる（PCRE2 と同じ）。
fn RxParser::braces(self : RxParser) -> (Int32, Int32)? raise Fail {
  let s = self.src
  let mut i = self.pos + 1
  let read_int = fn(start : Int32) -> (Int32?, Int32) {
    let mut j = start
    let mut v = 0
    while j < s.length() && s[j].is_ascii_digit() {
      v = @cmp.minimum(v * 10 + (s[j].to_int() - '0'.to_int()), 100000)
      j += 1
    }
    if j == start {
      (None, j)
    } else {
      (Some(v), j)
    }
  }
  let (lo, j) = read_int(i)
  guard lo is Some(min) else { return None }
  i = j
  let max = if i < s.length() && s[i] == ',' {
    let (hi, k) = read_int(i + 1)
    i = k
    hi.unwrap_or(-1)
  } else {
    min
  }
  guard i < s.length() && s[i] == '}' else { return None }
  if max != -1 && max < min {
    raise Fail(Value)
  }
  self.pos = i + 1
  Some((min, max))
}

///|
fn RxParser::atom(self : RxParser, flags : RxFlags) -> RxNode raise Fail {
  let c = self.next()
  match c {
    '.' => Any(flags.dotall)
    '^' => LineStart(flags.multiline)
    '$' => LineEnd(flags.multiline)
    '[' => self.class(flags)
    '(' => self.group(flags)
    '\\' => self.escape(flags)
    '*' | '+' | '?' => raise Fail(Value)
    _ => Lit(c, flags.icase)
  }
}

///|
fn RxParser::group(self : RxParser, flags : RxFlags) -> RxNode raise Fail {
  if !self.eat('?') {
    self.groups += 1
    let n = self.groups
    let inner = self.alt(flags)
    self.close()
    return Group(n, inner)
  }
  let c = self.next()
  match c {
    ':' => {
      let inner = self.alt(flags)
      self.close()
      NonCap(inner)
    }
    '=' | '!' => {
      let inner = self.alt(flags)
      self.close()
      Look(inner, true, c == '!')
    }
    '>' => {
      let inner = self.alt(flags)
      self.close()
      Atomic(inner)
    }
    '<' if self.peek() is Some('=' | '!') => {
      let neg = self.next() == '!'
      let inner = self.alt(flags)
      self.close()
      Look(inner, false, neg)
    }
    '<' => self.named(flags, '>')
    '\'' => self.named(flags, '\'')
    'P' if self.eat('<') => self.named(flags, '>')
    _ => {
      // (?i:...) の形
      self.pos -= 1
      let f = self.flag_letters(flags)
      if !self.eat(':') {
        raise Fail(Value)
      }
      let inner = self.alt(f)
      self.close()
      NonCap(inner)
    }
  }
}

///|
fn RxParser::named(
  self : RxParser,
  flags : RxFlags,
  end : Char,
) -> RxNode raise Fail {
  let name = self.name_until(end)
  if self.names.search_by(x => x.0 == name) is Some(_) {
    raise Fail(Value)
  }
  self.groups += 1
  let n = self.groups
  self.names.push((name, n))
  let inner = self.alt(flags)
  self.close()
  Group(n, inner)
}

///|
fn RxParser::name_until(self : RxParser, end : Char) -> String raise Fail {
  let buf = StringBuilder()
  while true {
    let c = self.next()
    if c == end {
      break
    }
    if !(c.is_ascii_alphabetic() || c.is_ascii_digit() || c == '_') {
      raise Fail(Value)
    }
    buf.write_char(c)
  }
  let name = buf.to_string()
  if name == "" || name[0] is ('0'..<='9') {
    raise Fail(Value)
  }
  name
}

///|
fn RxParser::close(self : RxParser) -> Unit raise Fail {
  if !self.eat(')') {
    raise Fail(Value)
  }
}

///|
fn RxParser::escape(self : RxParser, flags : RxFlags) -> RxNode raise Fail {
  let c = self.next()
  match c {
    'd' => Set([Digit(false)], false, false)
    'D' => Set([Digit(true)], false, false)
    'w' => Set([Word(false)], false, false)
    'W' => Set([Word(true)], false, false)
    's' => Set([Space(false)], false, false)
    'S' => Set([Space(true)], false, false)
    'b' => WordBound(true)
    'B' => WordBound(false)
    'A' => TextStart
    'z' => TextEnd
    'Z' => TextEndNl
    'k' => {
      let close = match self.next() {
        '<' => '>'
        '{' => '}'
        '\'' => '\''
        _ => raise Fail(Value)
      }
      let slot : Ref[Int32] = { val: 0, }
      self.pending.push((self.name_until(close), slot))
      Backref(slot, flags.icase)
    }
    '1'..<='9' => {
      // FIXME: PCRE2 は、組の数より大きい \10 などを 8 進の文字と読む。ここでは数字を全部読んで組の番号にし、
      // 無い組なら式を断る
      let mut n = c.to_int() - '0'.to_int()
      while self.peek() is Some(d) && d.is_ascii_digit() {
        n = @cmp.minimum(n * 10 + (d.to_int() - '0'.to_int()), 100000)
        self.pos += 1
      }
      self.numbered.push(n)
      Backref({ val: n, }, flags.icase)
    }
    _ => Lit(self.escaped_char(c), flags.icase)
  }
}

///|
/// `\` の後の 1 文字が表す文字（組や位置でないもの）。英数字で意味の無いものは断る（PCRE2 と同じ）。
fn RxParser::escaped_char(self : RxParser, c : Char) -> Char raise Fail {
  match c {
    'n' => '\n'
    't' => '\t'
    'r' => '\r'
    'f' => '\u{0C}'
    'v' => '\u{0B}'
    'e' => '\u{1B}'
    'a' => '\u{07}'
    '0' => {
      // \0 の後に 8 進で 2 桁まで
      let mut v = 0
      let mut k = 0
      while k < 2 && self.peek() is Some(d) && d is ('0'..<='7') {
        v = v * 8 + (d.to_int() - '0'.to_int())
        self.pos += 1
        k += 1
      }
      v.unsafe_to_char()
    }
    'x' => {
      let mut v = 0
      if self.eat('{') {
        let mut k = 0
        while self.peek() is Some(d) && d.is_ascii_hexdigit() {
          v = v * 16 + hex_digit(d)
          self.pos += 1
          k += 1
          if v > 0x10FFFF {
            raise Fail(Value)
          }
        }
        if k == 0 || !self.eat('}') {
          raise Fail(Value)
        }
      } else {
        let mut k = 0
        while k < 2 && self.peek() is Some(d) && d.is_ascii_hexdigit() {
          v = v * 16 + hex_digit(d)
          self.pos += 1
          k += 1
        }
      }
      if v >= 0xD800 && v <= 0xDFFF {
        raise Fail(Value)
      }
      v.unsafe_to_char()
    }
    _ if c.is_ascii_alphabetic() || c.is_ascii_digit() => raise Fail(Value)
    _ => c
  }
}

///|
fn hex_digit(c : Char) -> Int32 {
  match c {
    '0'..<='9' => c.to_int() - '0'.to_int()
    'a'..<='f' => c.to_int() - 'a'.to_int() + 10
    _ => c.to_int() - 'A'.to_int() + 10
  }
}

///|
/// `[` の後から `]` まで。
fn RxParser::class(self : RxParser, flags : RxFlags) -> RxNode raise Fail {
  let negated = self.eat('^')
  let items : Array[RxClass] = []
  let mut first = true
  while true {
    let c = self.next()
    // 先頭の ] はただの文字
    if c == ']' && !first {
      break
    }
    first = false
    if c == '[' && self.peek() is Some(':') {
      items.push(self.posix())
      continue
    }
    let lo = if c == '\\' {
      match self.class_escape() {
        Ok(ch) => ch
        Err(item) => {
          items.push(item)
          continue
        }
      }
    } else {
      c
    }
    // a-z の形。- が最後か、後ろが組（\d など）ならただの文字
    if self.peek() is Some('-') &&
      self.pos + 1 < self.src.length() &&
      self.src[self.pos + 1] != ']' {
      self.pos += 1
      let d = self.next()
      let hi = if d == '\\' {
        match self.class_escape() {
          Ok(ch) => ch
          Err(_) => raise Fail(Value)
        }
      } else {
        d
      }
      if hi < lo {
        raise Fail(Value)
      }
      items.push(Range(lo, hi))
    } else {
      items.push(Range(lo, lo))
    }
  }
  Set(items, negated, flags.icase)
}

///|
/// `[...]` の中の `\` の後。文字なら Ok、組なら Err。
fn RxParser::class_escape(self : RxParser) -> Result[Char, RxClass] raise Fail {
  let c = self.next()
  match c {
    'd' => Err(Digit(false))
    'D' => Err(Digit(true))
    'w' => Err(Word(false))
    'W' => Err(Word(true))
    's' => Err(Space(false))
    'S' => Err(Space(true))
    // [] の中の \b は後退の文字
    'b' => Ok('\u{08}')
    _ => Ok(self.escaped_char(c))
  }
}

///|
/// `[:alpha:]` の形（`[` は読んだ後）。
fn RxParser::posix(self : RxParser) -> RxClass raise Fail {
  self.pos += 1
  let neg = self.eat('^')
  let buf = StringBuilder()
  while self.peek() is Some(c) && c.is_ascii_lowercase() {
    buf.write_char(c)
    self.pos += 1
  }
  if !(self.eat(':') && self.eat(']')) {
    raise Fail(Value)
  }
  let name = buf.to_string()
  if ![
      "alpha", "digit", "alnum", "upper", "lower", "space", "punct", "xdigit", "word",
      "blank", "cntrl", "graph", "print", "ascii",
    ].contains(name) {
    raise Fail(Value)
  }
  Posix(name, neg)
}

///|
fn rx_word_char(c : Char) -> Bool {
  c.is_ascii_alphabetic() || c.is_ascii_digit() || c == '_'
}

///|
fn is_space_char(c : Char) -> Bool {
  c == ' ' || (c.to_int() >= 9 && c.to_int() <= 13)
}

///|
fn posix_has(name : String, c : Char) -> Bool {
  match name {
    "alpha" => c.is_ascii_alphabetic()
    "digit" => c.is_ascii_digit()
    "alnum" => c.is_ascii_alphabetic() || c.is_ascii_digit()
    "upper" => c.is_ascii_uppercase()
    "lower" => c.is_ascii_lowercase()
    "space" => is_space_char(c)
    "punct" => c.is_ascii_punctuation()
    "xdigit" => c.is_ascii_hexdigit()
    "word" => rx_word_char(c)
    "blank" => c == ' ' || c == '\t'
    "cntrl" => c.is_ascii_control()
    "graph" => c.is_ascii_graphic()
    "print" => c.is_ascii_graphic() || c == ' '
    _ => c.is_ascii()
  }
}

///|
fn class_has(item : RxClass, c : Char) -> Bool {
  match item {
    Range(lo, hi) => c >= lo && c <= hi
    Digit(neg) => c.is_ascii_digit() != neg
    Word(neg) => rx_word_char(c) != neg
    Space(neg) => is_space_char(c) != neg
    Posix(name, neg) => posix_has(name, c) != neg
  }
}

///|
/// 大文字小文字を区別しないときの比べ方。小文字にそろえる。
fn fold_char(c : Char) -> Char {
  if c.is_ascii() {
    c.to_ascii_lowercase()
  } else {
    match c.to_string().to_lower().iter().next() {
      Some(d) => d
      None => c
    }
  }
}

///|
fn fold_upper(c : Char) -> Char {
  if c.is_ascii() {
    c.to_ascii_uppercase()
  } else {
    match c.to_string().to_upper().iter().next() {
      Some(d) => d
      None => c
    }
  }
}

///|
fn set_has(
  items : Array[RxClass],
  negated : Bool,
  icase : Bool,
  c : Char,
) -> Bool {
  let hit = items.iter().any(x => class_has(x, c)) ||
    (
      icase &&
      ({
        let l = fold_char(c)
        let u = fold_upper(c)
        items.iter().any(x => class_has(x, l) || class_has(x, u))
      })
    )
  hit != negated
}

///|
/// 照合の手数の上限。後戻りが増えすぎる式（`(a+)+b` など）で止まらなくなるのを防ぐ。
/// FIXME: 上限を超えたときに何を返すか（PCRE2 の照合の上限のエラー）を、Excel で確かめていない。#VALUE! にした
const RX_STEP_LIMIT : Int32 = 10000000

///|
/// 命令の数の上限。`{n,m}` は中身を写して並べるので、`(a{1000}){1000}` のような式で命令が増えすぎるのを防ぐ。
/// FIXME: 上限を超えた式を #VALUE! にした。PCRE2 も式の大きさに上限を持つが、同じ値ではない
const RX_PROG_LIMIT : Int32 = 100000

///|
/// 照合の命令。照合は、後戻りの分かれ目を配列の積み荷に積んで進め、再帰しない（長い文字でもスタックが溢れない）。
/// 再帰するのは、先読み、後読み、原子の組の中身だけで、深さは式の入れ子の深さで決まる。
priv enum RxInst {
  Char(Char, Bool)
  Any(Bool)
  Set(Array[RxClass], Bool, Bool)
  LineStart(Bool)
  LineEnd(Bool)
  TextStart
  TextEnd
  TextEndNl
  WordBound(Bool)
  /// 1 つ目の行き先へ進み、合わなければ 2 つ目から後戻りでやり直す
  Split(Int32, Int32)
  Jmp(Int32)
  /// 組の始まりか終わり（caps の番号）にいまの位置を書く
  Save(Int32)
  /// 繰り返しの 1 回の始まりの位置を覚える（regs の番号）
  Mark(Int32)
  /// 覚えた位置から進んでいなければ合わない（空の回で止まらなくなるのを防ぐ）
  Progress(Int32)
  Backref(Ref[Int32], Bool)
  /// 中身、前を見るか、否定か
  Look(Array[RxInst], Bool, Bool)
  Atomic(Array[RxInst])
  Match
}

///|
priv struct RxCompiler {
  mut regs : Int32
}

///|
/// 1 つの式（先読みなどの中身も）を、Match で終わる命令の列にする。
fn RxCompiler::program(
  self : RxCompiler,
  n : RxNode,
) -> Array[RxInst] raise Fail {
  let out = []
  self.emit(n, out)
  out.push(Match)
  out
}

///|
fn RxCompiler::emit(
  self : RxCompiler,
  n : RxNode,
  out : Array[RxInst],
) -> Unit raise Fail {
  if out.length() > RX_PROG_LIMIT {
    raise Fail(Value)
  }
  match n {
    Empty => ()
    Lit(c, icase) => out.push(Char(c, icase))
    Any(dotall) => out.push(Any(dotall))
    Set(items, negated, icase) => out.push(Set(items, negated, icase))
    LineStart(m) => out.push(LineStart(m))
    LineEnd(m) => out.push(LineEnd(m))
    TextStart => out.push(TextStart)
    TextEnd => out.push(TextEnd)
    TextEndNl => out.push(TextEndNl)
    WordBound(w) => out.push(WordBound(w))
    Seq(items) =>
      for item in items {
        self.emit(item, out)
      }
    Alt(alts) => {
      let jumps = []
      for k, a in alts {
        if k + 1 < alts.length() {
          let split = out.length()
          out.push(Split(split + 1, -1))
          self.emit(a, out)
          jumps.push(out.length())
          out.push(Jmp(-1))
          out[split] = Split(split + 1, out.length())
        } else {
          self.emit(a, out)
        }
      }
      for j in jumps {
        out[j] = Jmp(out.length())
      }
    }
    Group(g, inner) => {
      out.push(Save(2 * g))
      self.emit(inner, out)
      out.push(Save(2 * g + 1))
    }
    NonCap(inner) => self.emit(inner, out)
    Repeat(inner, min, max, greedy, possessive) =>
      if possessive {
        out.push(Atomic(self.program(Repeat(inner, min, max, true, false))))
      } else {
        self.emit_repeat(inner, min, max, greedy, out)
      }
    Look(inner, ahead, negate) =>
      out.push(Look(self.program(inner), ahead, negate))
    Atomic(inner) => out.push(Atomic(self.program(inner)))
    Backref(slot, icase) => out.push(Backref(slot, icase))
  }
}

///|
/// 分かれ目。欲張りなら先へ進むほうを、控えめなら飛ばすほうを先に試す。
fn split_to(greedy : Bool, here : Int32, skip : Int32) -> RxInst {
  if greedy {
    Split(here + 1, skip)
  } else {
    Split(skip, here + 1)
  }
}

///|
/// 繰り返し。最小の回数だけ中身を並べ、上限まで飛ばせる中身を並べる。上限が無ければ輪にする。
fn RxCompiler::emit_repeat(
  self : RxCompiler,
  inner : RxNode,
  min : Int32,
  max : Int32,
  greedy : Bool,
  out : Array[RxInst],
) -> Unit raise Fail {
  for _ in 0..<min {
    self.emit(inner, out)
  }
  if max < 0 {
    // L: Split(本体, 出口); Mark; 本体; Progress; Jmp L
    let reg = self.regs
    self.regs += 1
    let top = out.length()
    out.push(Split(-1, -1))
    out.push(Mark(reg))
    self.emit(inner, out)
    out.push(Progress(reg))
    out.push(Jmp(top))
    out[top] = split_to(greedy, top, out.length())
  } else {
    let splits = []
    for _ in min..<max {
      splits.push(out.length())
      out.push(Split(-1, -1))
      self.emit(inner, out)
    }
    for s in splits {
      out[s] = split_to(greedy, s, out.length())
    }
  }
}

///|
/// 後戻りの積み荷。分かれ目と、書き換えた caps と regs の元の値。
priv enum RxFrame {
  Branch(Int32, Int32)
  Cap(Int32, Int32)
  Reg(Int32, Int32)
}

///|
priv struct RxVm {
  text : Array[Char]
  mut steps : Int32
}

///|
fn RxVm::is_word_at(self : RxVm, i : Int32) -> Bool {
  i >= 0 && i < self.text.length() && rx_word_char(self.text[i])
}

///|
/// prog を start から照合する。合えば終わりの位置を返し、caps と regs は合ったときの値になる。
/// 合わなければ None で、caps と regs は元に戻る。target が 0 以上なら、終わりがそこでなければ合わないとする（後読み）。
fn RxVm::exec(
  self : RxVm,
  prog : Array[RxInst],
  start : Int32,
  target : Int32,
  caps : Array[Int32],
  regs : Array[Int32],
) -> Int32? raise Fail {
  let t = self.text
  let len = t.length()
  let stack : Array[RxFrame] = []
  let mut pc = 0
  let mut pos = start
  while true {
    self.steps += 1
    if self.steps > RX_STEP_LIMIT {
      raise Fail(Value)
    }
    let ok = match prog[pc] {
      Char(c, icase) =>
        if pos < len &&
          (t[pos] == c || (icase && fold_char(t[pos]) == fold_char(c))) {
          pos += 1
          true
        } else {
          false
        }
      Any(dotall) =>
        if pos < len && (dotall || t[pos] != '\n') {
          pos += 1
          true
        } else {
          false
        }
      Set(items, negated, icase) =>
        if pos < len && set_has(items, negated, icase, t[pos]) {
          pos += 1
          true
        } else {
          false
        }
      LineStart(multi) => pos == 0 || (multi && t[pos - 1] == '\n')
      LineEnd(multi) =>
        pos == len ||
        (pos == len - 1 && t[pos] == '\n') ||
        (multi && t[pos] == '\n')
      TextStart => pos == 0
      TextEnd => pos == len
      TextEndNl => pos == len || (pos == len - 1 && t[pos] == '\n')
      WordBound(want) =>
        (self.is_word_at(pos - 1) != self.is_word_at(pos)) == want
      Split(a, b) => {
        stack.push(Branch(b, pos))
        pc = a
        continue
      }
      Jmp(a) => {
        pc = a
        continue
      }
      Save(s) => {
        stack.push(Cap(s, caps[s]))
        caps[s] = pos
        true
      }
      Mark(r) => {
        stack.push(Reg(r, regs[r]))
        regs[r] = pos
        true
      }
      Progress(r) => pos != regs[r]
      Backref(slot, icase) => {
        let g = slot.val
        let s = caps[2 * g]
        let e = caps[2 * g + 1]
        if s < 0 || e < 0 || pos + (e - s) > len {
          false
        } else {
          let mut same = true
          for j in 0..<(e - s) {
            let a = t[s + j]
            let b = t[pos + j]
            if !(a == b || (icase && fold_char(a) == fold_char(b))) {
              same = false
              break
            }
          }
          if same {
            pos += e - s
          }
          same
        }
      }
      Look(sub, ahead, negate) => {
        let c2 = caps.copy()
        let found = if ahead {
          self.exec(sub, pos, -1, c2, regs.copy()) is Some(_)
        } else {
          let mut hit = false
          for s = pos; s >= 0; s = s - 1 {
            if self.exec(sub, s, pos, c2, regs.copy()) is Some(_) {
              hit = true
              break
            }
          }
          hit
        }
        if found && !negate {
          // 肯定の先読みと後読みの中の組は、外から見える
          adopt_caps(caps, c2, stack)
        }
        found != negate
      }
      Atomic(sub) => {
        let c2 = caps.copy()
        match self.exec(sub, pos, -1, c2, regs.copy()) {
          Some(e) => {
            adopt_caps(caps, c2, stack)
            pos = e
            true
          }
          None => false
        }
      }
      Match =>
        if target < 0 || pos == target {
          return Some(pos)
        } else {
          false
        }
    }
    if ok {
      pc += 1
      continue
    }
    // 合わなかった。書き換えを戻しながら、いちばん近い分かれ目まで戻る
    let mut resumed = false
    while stack.pop() is Some(f) {
      match f {
        Cap(s, v) => caps[s] = v
        Reg(r, v) => regs[r] = v
        Branch(b, p) => {
          pc = b
          pos = p
          resumed = true
          break
        }
      }
    }
    if !resumed {
      return None
    }
  }
  None
}

///|
/// 中で合った組の値を、後戻りで戻せるように積んでから写す。
fn adopt_caps(
  caps : Array[Int32],
  got : Array[Int32],
  stack : Array[RxFrame],
) -> Unit {
  for s, v in got {
    if caps[s] != v {
      stack.push(Cap(s, caps[s]))
      caps[s] = v
    }
  }
}

///|
/// 一致。caps は 0 番（全体）からの始まりと終わり。
priv struct RxMatch {
  caps : Array[Int32]
}

///|
fn RxMatch::start(self : RxMatch) -> Int32 {
  self.caps[0]
}

///|
fn RxMatch::end(self : RxMatch) -> Int32 {
  self.caps[1]
}

///|
/// n 番の組の文字。合っていない組は None。
fn RxMatch::group(self : RxMatch, text : Array[Char], n : Int32) -> String? {
  let s = self.caps[2 * n]
  if s < 0 {
    None
  } else {
    Some(String::from_array(text[s:self.caps[2 * n + 1]]))
  }
}

///|
/// text の from 文字目から後ろで最初の一致。
fn Regex::find_from(
  self : Regex,
  text : Array[Char],
  from : Int32,
) -> RxMatch? raise Fail {
  let vm : RxVm = { text, steps: 0, }
  let caps = Array::make(2 * (self.groups + 1), -1)
  let regs = Array::make(self.regs, -1)
  for start = from; start <= text.length(); start = start + 1 {
    match vm.exec(self.prog, start, -1, caps, regs) {
      Some(end) => {
        caps[0] = start
        caps[1] = end
        return Some({ caps: caps.copy(), })
      }
      None => ()
    }
  }
  None
}

///|
/// 重ならない一致を、前から順に全部。空の一致の後は 1 文字進める。
fn Regex::find_all(
  self : Regex,
  text : Array[Char],
) -> Array[RxMatch] raise Fail {
  let out = []
  let mut pos = 0
  while pos <= text.length() {
    guard self.find_from(text, pos) is Some(m) else { break }
    out.push(m)
    pos = if m.end() == m.start() { m.end() + 1 } else { m.end() }
  }
  out
}
