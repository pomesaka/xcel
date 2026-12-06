///|
/// 表示の形式（numFmt）を読んで、値を表示の文字にする。
///
/// 書式の文字列は `;` で最大 4 節に分かれる（正、負、ゼロ、文字列）。節ごとに `[Red]` の色と
/// `[>100]` の条件を持てる。数の節は `0 # ? . , % E+` を、日付の節は `y m d h s AM/PM [h]` を読む。
/// 列の幅は見ないので、`*` の繰り返しは出さず、`_x` は空白 1 つにする。

///|
/// 読めない書式。Unsupported は Excel にある機能でまだ実装していないもの、Invalid は書式として壊れているもの。
/// どちらも、呼ぶ側が値をそのまま出すなどして、表示が正しいふりをしないために分けて返す。
#derive(Eq, Debug)
pub(all) enum NumFmtError {
  Unsupported(String)
  Invalid(String)
}

///|
priv enum CompareOp {
  Lt
  Le
  Gt
  Ge
  Eq
  Ne
}

///|
/// 節の条件。`[>=100]` なら { op: Ge, value: 100.0 }。
priv struct SectionCondition {
  op : CompareOp
  value : Double
}

///|
fn SectionCondition::matches(self : SectionCondition, x : Double) -> Bool {
  match self.op {
    Lt => x < self.value
    Le => x <= self.value
    Gt => x > self.value
    Ge => x >= self.value
    Eq => x == self.value
    Ne => x != self.value
  }
}

///|
/// 表示の文字と、書式が指定した色。
#derive(Eq, Debug)
pub(all) struct Display {
  text : String
  color : Color?
}

///|
/// 月と曜日の名前、午前と午後、組み込みの番号のうちロケールで変わる書式。
/// Excel の既定（en-US）から始め、ほかのロケールは同じ形で足す。配列の長さ（月 12、曜日 7）を
/// 守るため、外からは組み立てず、Locale::en_us() のような構築子で作る。
pub struct Locale {
  month_names : Array[String]
  month_abbrs : Array[String]
  /// 日曜から。
  day_names : Array[String]
  day_abbrs : Array[String]
  am : String
  pm : String
  /// 組み込みの番号 14（短い日付）と 22（日付と時刻）の書式。
  builtin_date : String
  builtin_datetime : String
}

///|
pub fn Locale::en_us() -> Locale {
  {
    month_names: [
      "January", "February", "March", "April", "May", "June", "July", "August", "September",
      "October", "November", "December",
    ],
    month_abbrs: [
      "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov",
      "Dec",
    ],
    day_names: [
      "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday",
    ],
    day_abbrs: ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"],
    am: "AM",
    pm: "PM",
    builtin_date: "m/d/yyyy",
    builtin_datetime: "m/d/yyyy h:mm",
  }
}

///|
/// 組み込みの番号（`numFmtId` の 0〜49）の書式。xlsx の styles.xml に書かれない番号で、
/// ECMA-376 の 18.8.30 の表と Excel（en-US）の表示に合わせる。番号 27〜36 と 50 以降は、
/// 東アジアのロケールの書式なので None。
pub fn builtin_numfmt(
  id : Int32,
  locale~ : Locale = Locale::en_us(),
) -> String? {
  match id {
    0 => Some("General")
    1 => Some("0")
    2 => Some("0.00")
    3 => Some("#,##0")
    4 => Some("#,##0.00")
    5 => Some("\"$\"#,##0_);\\(\"$\"#,##0\\)")
    6 => Some("\"$\"#,##0_);[Red]\\(\"$\"#,##0\\)")
    7 => Some("\"$\"#,##0.00_);\\(\"$\"#,##0.00\\)")
    8 => Some("\"$\"#,##0.00_);[Red]\\(\"$\"#,##0.00\\)")
    9 => Some("0%")
    10 => Some("0.00%")
    11 => Some("0.00E+00")
    12 => Some("# ?/?")
    13 => Some("# ??/??")
    14 => Some(locale.builtin_date)
    15 => Some("d-mmm-yy")
    16 => Some("d-mmm")
    17 => Some("mmm-yy")
    18 => Some("h:mm AM/PM")
    19 => Some("h:mm:ss AM/PM")
    20 => Some("h:mm")
    21 => Some("h:mm:ss")
    22 => Some(locale.builtin_datetime)
    37 => Some("#,##0 ;(#,##0)")
    38 => Some("#,##0 ;[Red](#,##0)")
    39 => Some("#,##0.00;(#,##0.00)")
    40 => Some("#,##0.00;[Red](#,##0.00)")
    41 => Some("_(* #,##0_);_(* \\(#,##0\\);_(* \"-\"_);_(@_)")
    42 => Some("_(\"$\"* #,##0_);_(\"$\"* \\(#,##0\\);_(\"$\"* \"-\"_);_(@_)")
    43 => Some("_(* #,##0.00_);_(* \\(#,##0.00\\);_(* \"-\"??_);_(@_)")
    44 =>
      Some(
        "_(\"$\"* #,##0.00_);_(\"$\"* \\(#,##0.00\\);_(\"$\"* \"-\"??_);_(@_)",
      )
    45 => Some("mm:ss")
    46 => Some("[h]:mm:ss")
    47 => Some("mm:ss.0")
    48 => Some("##0.0E+0")
    49 => Some("@")
    _ => None
  }
}

///|
#derive(Eq)
priv enum DigitKind {
  Zero
  Hash
  Question
}

///|
priv enum ElapsedUnit {
  Hours
  Minutes
  Seconds
}

///|
priv enum Tok {
  Lit(String)
  Digit(DigitKind)
  Point
  /// 桁の区切りの `,`。数の位置で意味が決まるので、読んだ後に ThousandsSep か Scale にする。
  Comma
  ThousandsSep
  /// 1,000 で割る `,`。
  Scale
  Percent
  /// `E+` なら true、`E-` なら false。
  Exp(Bool)
  At
  General
  Year(Int32)
  /// `m` の並び。月か分かは前後で決まるので、読んだ後に Month か Minute にする。
  MonthOrMinute(Int32)
  Month(Int32)
  Minute(Int32)
  Day(Int32)
  Hour(Int32)
  Second(Int32)
  SubSecond(Int32)
  /// 書かれた綴り（`AM/PM`、`am/pm`、`A/P`、`a/p`）。
  AmPm(String)
  Elapsed(ElapsedUnit, Int32)
  /// 分数の分子の桁。読むときは Digit で、`/` の直前に続く桁を finish_section が Num にする。
  Num(DigitKind)
  /// 分数の `/`。
  Slash
  /// 分数の分母の桁（`?` か `#`）。桁の数で分母の上限が決まる（`??` なら 99）。
  Denom(DigitKind)
  /// 決まった分母（`?/4` の 4）。
  FixedDenom(Int32)
}

///|
priv enum SectionKind {
  NumberSection
  DateSection
  GeneralSection
  /// 分数（`# ?/?`、`?/4`）の節。
  FractionSection
  /// `@` だけ、または文字だけの節。
  TextSection
}

///|
priv struct Section {
  tokens : Array[Tok]
  color : Color?
  cond : SectionCondition?
  kind : SectionKind
  /// 通貨の記号（`$`、`[$¥-411]` の ¥）を持つか。
  currency : Bool
}

///|
/// 読んだ表示の形式。
pub struct NumFmt {
  priv sections : Array[Section]
}

///|
/// 書式の文字列を読む。`General`、空の文字列は General として読む。
pub fn NumFmt::parse(s : String) -> Result[NumFmt, NumFmtError] {
  let raw = match split_sections(s) {
    Ok(raw) => raw
    Err(e) => return Err(e)
  }
  let sections = []
  for r in raw {
    match parse_section(r) {
      Ok(sec) => sections.push(sec)
      Err(e) => return Err(e)
    }
  }
  Ok({ sections, })
}

///|
/// 書式の文字列を `;` で節の文字に分ける。空の文字列は General。
fn split_sections(s : String) -> Result[Array[Array[Char]], NumFmtError] {
  let chars = if s == "" { "General".to_array() } else { s.to_array() }
  let raw : Array[Array[Char]] = [[]]
  // `;` で節に分ける。引用符と `\` の後の `;` は分けない。
  let mut i = 0
  let mut in_quote = false
  while i < chars.length() {
    let c = chars[i]
    if in_quote {
      raw[raw.length() - 1].push(c)
      if c == '"' {
        in_quote = false
      }
    } else if c == '"' {
      in_quote = true
      raw[raw.length() - 1].push(c)
    } else if (c == '\\' || c == '!' || c == '_' || c == '*') &&
      i + 1 < chars.length() {
      raw[raw.length() - 1].push(c)
      raw[raw.length() - 1].push(chars[i + 1])
      i = i + 1
    } else if c == ';' {
      raw.push([])
    } else {
      raw[raw.length() - 1].push(c)
    }
    i = i + 1
  }
  if in_quote {
    return Err(Invalid("閉じていない引用符"))
  }
  if raw.length() > 4 {
    return Err(Invalid("節が 4 つより多い"))
  }
  Ok(raw)
}

///|
/// 小数の桁の上限。Excel の表示形式の小数は 30 桁までと覚えているが、Excel でも文書でも確かめていない（未検証）。
let max_decimals = 30

///|
/// 表示の形式 code の小数の桁を 1 つ増やすか（up）減らした形式の文字（Excel の帯の「小数点以下の表示桁数を増やす」「減らす」）。
/// - 数の節ごとに、小数点の後ろの桁を足し引きする。小数点が無ければ、増やすと整数部の最後の桁の後ろに `.0` を足す。
///   1 桁の小数を減らすと `.` ごと消す。指数の形式は仮数の小数を変える。引用符、`\`、`_`、`*` の文字と角括弧は変えない
/// - 日付、分数、文字の節と、`0` も `#` も持たない数の節（会計の形式の 0 の節 `"-"??`、`?` だけの `???.??`）は変えない
///   （`?` だけの節は桁の揃えに使う形で、どこに桁を足すかの決まりを Excel で確かめていないため）
/// - General は shown（セルに見えている文字）が数なら、その小数の桁から `0.00` の形を作る。数でない文字（`TRUE`、`abc`）は
///   小数 0 桁として扱う。見えている文字を使う決まりは Excel の動きを覚えているもので、確かめていない（未検証）
/// 変わる節が 1 つも無い（日付だけ、小数の無い形式を減らす、30 桁を増やす）か、読めない書式なら None。
pub fn step_decimals(code : String, up : Bool, shown~ : String) -> String? {
  let raw = match split_sections(code) {
    Ok(raw) => raw
    Err(_) => return None
  }
  let kinds = []
  for r in raw {
    match parse_section(r) {
      Ok(sec) => kinds.push(sec.kind)
      Err(_) => return None
    }
  }
  if kinds[0] is GeneralSection {
    return general_step(shown, up)
  }
  let mut changed = false
  let out = []
  for i, r in raw {
    let next = if kinds[i] is NumberSection {
      section_step(r, up)
    } else {
      None
    }
    match next {
      Some(cs) => {
        changed = true
        out.push(String::from_array(cs))
      }
      None => out.push(String::from_array(r))
    }
  }
  if changed {
    Some(out.join(";"))
  } else {
    None
  }
}

///|
/// General のセルの小数の桁を足し引きした形式。見えている文字の小数の桁を数える（`1.2E+10` は指数の形式にする）。
fn general_step(shown : String, up : Bool) -> String? {
  let (d, scientific) = shown_decimals(shown).unwrap_or((0, false))

  let n = if up { d + 1 } else { d - 1 }
  if n < 0 || n > max_decimals {
    return None
  }
  let b = StringBuilder()
  b.write_char('0')
  if n > 0 {
    b.write_char('.')
    for _ in 0..<n {
      b.write_char('0')
    }
  }
  if scientific {
    b.write_string("E+00")
  }
  Some(b.to_string())
}

///|
/// General で見えている数の文字（`-12.50`、`1.2E+10`）の、小数の桁の数と指数の形か。数の形でなければ None。
fn shown_decimals(shown : String) -> (Int32, Bool)? {
  let cs = shown.to_array()
  let n = cs.length()
  let digits = fn(from : Int32) {
    let mut k = from
    while k < n && cs[k] >= '0' && cs[k] <= '9' {
      k = k + 1
    }
    k
  }
  let mut i = if n > 0 && cs[0] == '-' { 1 } else { 0 }
  let int_end = digits(i)
  let mut d = 0
  i = int_end
  if i < n && cs[i] == '.' {
    let e = digits(i + 1)
    d = e - i - 1
    i = e
  }
  if int_end == (if n > 0 && cs[0] == '-' { 1 } else { 0 }) && d == 0 {
    return None
  }
  let mut scientific = false
  if i < n && (cs[i] == 'E' || cs[i] == 'e') {
    let s = if i + 1 < n && (cs[i + 1] == '+' || cs[i + 1] == '-') {
      i + 2
    } else {
      i + 1
    }
    let e = digits(s)
    if e == s {
      return None
    }
    scientific = true
    i = e
  }
  if i == n {
    Some((d, scientific))
  } else {
    None
  }
}

///|
/// 数の節 1 つの小数の桁を足し引きした文字。変えられなければ None。
fn section_step(cs : Array[Char], up : Bool) -> Array[Char]? {
  let n = cs.length()
  // 書式として読む文字（引用符の中、`\` などの後ろの 1 文字、角括弧の中でない文字）の位置
  let live : Array[Int32] = []
  let mut i = 0
  while i < n {
    let c = cs[i]
    if c == '"' {
      i = i + 1
      while i < n && cs[i] != '"' {
        i = i + 1
      }
      i = i + 1
    } else if c == '[' {
      while i < n && cs[i] != ']' {
        i = i + 1
      }
      i = i + 1
    } else if c == '\\' || c == '_' || c == '*' || c == '!' {
      i = i + 2
    } else {
      live.push(i)
      i = i + 1
    }
  }
  let is_digit = fn(k : Int32) { cs[k] == '0' || cs[k] == '#' || cs[k] == '?' }
  // 仮数の終わり（指数の E の位置）
  let mut stop = live.length()
  for j, k in live {
    if (cs[k] == 'E' || cs[k] == 'e') &&
      j + 1 < live.length() &&
      (cs[live[j + 1]] == '+' || cs[live[j + 1]] == '-') {
      stop = j
      break
    }
  }
  let mant = live[0:stop].to_owned()
  guard mant.iter().any(k => cs[k] == '0' || cs[k] == '#') else { return None }
  let out = cs.copy()
  match mant.search_by(k => cs[k] == '.') {
    Some(pj) => {
      // 小数の桁は、小数点の後ろに続く桁の字句
      let mut last = pj
      while last + 1 < mant.length() && is_digit(mant[last + 1]) {
        last = last + 1
      }
      let count = last - pj
      if up {
        if count >= max_decimals {
          return None
        }
        out.insert(mant[last] + 1, '0')
      } else if count == 0 {
        return None
      } else if count == 1 {
        out.remove(mant[last]) |> ignore
        out.remove(mant[pj]) |> ignore
      } else {
        out.remove(mant[last]) |> ignore
      }
    }
    None => {
      guard up else { return None }
      guard mant.rev_iter().find_first(is_digit) is Some(p) else { return None }
      out.insert(p + 1, '0')
      out.insert(p + 1, '.')
    }
  }
  Some(out)
}

///|
fn named_color(name : String) -> Color? {
  match name.to_lower() {
    "black" => Some(Indexed(8))
    "white" => Some(Indexed(9))
    "red" => Some(Indexed(10))
    "green" => Some(Indexed(11))
    "blue" => Some(Indexed(12))
    "yellow" => Some(Indexed(13))
    "magenta" => Some(Indexed(14))
    "cyan" => Some(Indexed(15))
    n =>
      if n.has_prefix("color") {
        // [Color1]〜[Color56] は、既定のパレットの 8 番から数える（未検証）。
        let num = slice(n, 5, n.length())
        let k = @string.parse_int(num) catch { _ => return None }
        if k >= 1 && k <= 56 {
          Some(Indexed(k + 7))
        } else {
          None
        }
      } else {
        None
      }
  }
}

///|
fn parse_condition(body : String) -> SectionCondition? {
  let (op, rest) = if body.has_prefix("<=") {
    (Le, slice(body, 2, body.length()))
  } else if body.has_prefix(">=") {
    (Ge, slice(body, 2, body.length()))
  } else if body.has_prefix("<>") {
    (Ne, slice(body, 2, body.length()))
  } else if body.has_prefix("<") {
    (Lt, slice(body, 1, body.length()))
  } else if body.has_prefix(">") {
    (Gt, slice(body, 1, body.length()))
  } else if body.has_prefix("=") {
    (Eq, slice(body, 1, body.length()))
  } else {
    return None
  }
  let value = @string.parse_double(rest) catch { _ => return None }
  Some({ op, value, })
}

///|
/// `[` と `]` の中を読み、色、条件、経過時間、通貨とロケールのどれかにする。
fn parse_bracket(
  body : String,
  tokens : Array[Tok],
  color : Ref[Color?],
  cond : Ref[SectionCondition?],
  locale_code : Ref[String?],
  currency : Ref[Bool],
) -> NumFmtError? {
  let lower = body.to_lower()
  if body.has_prefix("$") {
    // [$€-407]、[$-411]、[$-x-sysdate]。`-` の前が出す文字、後ろはロケールの番号。
    let inner = slice(body, 1, body.length())
    let sym = match inner.find("-") {
      Some(k) => {
        locale_code.val = Some(slice(inner, k + 1, inner.length()).to_lower())
        slice(inner, 0, k)
      }
      None => inner
    }
    if sym.length() > 0 {
      tokens.push(Lit(sym))
      currency.val = true
    }
    return None
  }
  if body.has_prefix("<") || body.has_prefix(">") || body.has_prefix("=") {
    match parse_condition(body) {
      Some(c) => {
        cond.val = Some(c)
        return None
      }
      None => return Some(Invalid("読めない条件 [" + body + "]"))
    }
  }
  let all_same = fn(ch : Char) -> Bool {
    lower.length() > 0 && lower.iter().all(fn(c) { c == ch })
  }
  if all_same('h') {
    tokens.push(Elapsed(Hours, lower.length()))
    return None
  }
  if all_same('m') {
    tokens.push(Elapsed(Minutes, lower.length()))
    return None
  }
  if all_same('s') {
    tokens.push(Elapsed(Seconds, lower.length()))
    return None
  }
  match named_color(body) {
    Some(c) => {
      color.val = Some(c)
      None
    }
    None => Some(Unsupported("[" + body + "]"))
  }
}

///|
fn is_digit_tok(t : Tok) -> Bool {
  t is Digit(_)
}

///|
fn parse_section(chars : Array[Char]) -> Result[Section, NumFmtError] {
  let tokens : Array[Tok] = []
  let color : Ref[Color?] = { val: None, }
  let cond : Ref[SectionCondition?] = { val: None, }
  let locale_code : Ref[String?] = { val: None, }
  let currency : Ref[Bool] = { val: false, }
  let n = chars.length()
  let lit = fn(s : String) { tokens.push(Lit(s)) }
  // 同じ文字（大文字小文字を問わない）が何個続くか。
  let run = fn(start : Int32, ch : Char) -> Int32 {
    let mut k = start
    while k < n && chars[k].to_string().to_lower() == ch.to_string() {
      k = k + 1
    }
    k - start
  }
  let starts_with = fn(start : Int32, word : String) -> Bool {
    let w = word.to_array()
    if start + w.length() > n {
      return false
    }
    for j in 0..<w.length() {
      if chars[start + j].to_string().to_lower() != w[j].to_string() {
        return false
      }
    }
    true
  }
  let mut i = 0
  while i < n {
    let c = chars[i]
    match c {
      '"' => {
        let buf = StringBuilder()
        i = i + 1
        while i < n && chars[i] != '"' {
          buf.write_char(chars[i])
          i = i + 1
        }
        lit(buf.to_string())
        i = i + 1
      }
      '\\' | '!' => {
        if i + 1 < n {
          lit(chars[i + 1].to_string())
        }
        i = i + 2
      }
      '_' => {
        // 次の文字の幅の空白。幅は見ないので空白 1 つにする。
        lit(" ")
        i = i + 2
      }
      '*' =>
        // 列の幅まで次の文字を繰り返す。幅は見ないので出さない。
        i = i + 2
      '[' => {
        let buf = StringBuilder()
        i = i + 1
        while i < n && chars[i] != ']' {
          buf.write_char(chars[i])
          i = i + 1
        }
        if i >= n {
          return Err(Invalid("閉じていない ["))
        }
        i = i + 1
        match
          parse_bracket(
            buf.to_string(),
            tokens,
            color,
            cond,
            locale_code,
            currency,
          ) {
          Some(e) => return Err(e)
          None => ()
        }
      }
      '0' => {
        tokens.push(Digit(Zero))
        i = i + 1
      }
      '#' => {
        tokens.push(Digit(Hash))
        i = i + 1
      }
      '?' => {
        tokens.push(Digit(Question))
        i = i + 1
      }
      '.' => {
        tokens.push(Point)
        i = i + 1
      }
      ',' => {
        tokens.push(Comma)
        i = i + 1
      }
      '%' => {
        tokens.push(Percent)
        i = i + 1
      }
      '@' => {
        tokens.push(At)
        i = i + 1
      }
      '/' =>
        // 桁の後ろの `/` で、後ろが `?`、`#`、数字なら分数。
        if tokens.iter().any(is_digit_tok) &&
          i + 1 < n &&
          (
            chars[i + 1] == '?' ||
            chars[i + 1] == '#' ||
            chars[i + 1].is_ascii_digit()
          ) {
          if !(tokens.last() is Some(Digit(_))) {
            // FIXME: 分子と `/` の間に文字のある書式（`0 /?`）を Excel が分数として読むか確かめていない。断る
            return Err(Unsupported("分子と / が離れた分数の書式"))
          }
          tokens.push(Slash)
          i = i + 1
          if chars[i] == '0' {
            // FIXME: 分母の 0 の桁（`?/0?` など）の表示を文書で確かめていない。読まずに断る
            return Err(Unsupported("分母が 0 で始まる分数の書式"))
          } else if chars[i].is_ascii_digit() {
            let mut d = 0
            while i < n && chars[i].is_ascii_digit() {
              d = d * 10 + (chars[i].to_int() - 48)
              if d > 99999 {
                return Err(
                  Unsupported("分母が 99999 より大きい分数の書式"),
                )
              }
              i = i + 1
            }
            tokens.push(FixedDenom(d))
          } else {
            while i < n && (chars[i] == '?' || chars[i] == '#') {
              tokens.push(Denom(if chars[i] == '?' { Question } else { Hash }))
              i = i + 1
            }
            if tokens.filter(fn(t) { t is Denom(_) }).length() > 5 {
              return Err(
                Unsupported("分母の桁が 5 より多い分数の書式"),
              )
            }
          }
        } else {
          lit("/")
          i = i + 1
        }
      'E' | 'e' if i + 1 < n && (chars[i + 1] == '+' || chars[i + 1] == '-') => {
        tokens.push(Exp(chars[i + 1] == '+'))
        i = i + 2
      }
      _ =>
        if starts_with(i, "general") {
          tokens.push(General)
          i = i + 7
        } else if starts_with(i, "am/pm") {
          tokens.push(AmPm(String::from_array(chars[i:i + 5].to_owned())))
          i = i + 5
        } else if starts_with(i, "a/p") {
          tokens.push(AmPm(String::from_array(chars[i:i + 3].to_owned())))
          i = i + 3
        } else {
          let lc = c.to_ascii_lowercase()
          match lc {
            'y' => {
              let k = run(i, 'y')
              tokens.push(Year(if k <= 2 { 2 } else { 4 }))
              i = i + k
            }
            'm' => {
              let k = run(i, 'm')
              tokens.push(MonthOrMinute(if k > 5 { 5 } else { k }))
              i = i + k
            }
            'd' => {
              let k = run(i, 'd')
              tokens.push(Day(if k > 4 { 4 } else { k }))
              i = i + k
            }
            'h' => {
              let k = run(i, 'h')
              tokens.push(Hour(if k > 2 { 2 } else { k }))
              i = i + k
            }
            's' => {
              let k = run(i, 's')
              tokens.push(Second(if k > 2 { 2 } else { k }))
              i = i + k
            }
            'a' | 'b' | 'e' | 'g' =>
              // aaa（日本語の曜日）、e と g（和暦）、b（仏暦）。
              return Err(Unsupported(c.to_string() + " の日付の書式"))
            _ => {
              lit(c.to_string())
              i = i + 1
            }
          }
        }
    }
  }
  // `$` は引用符の中でも外でも通貨の記号として数える（CELL("format") の C の判定に使う）。
  let has_dollar = tokens.iter().any(fn(t) { t is Lit(l) && l.contains("$") })
  finish_section(
    tokens,
    color.val,
    cond.val,
    locale_code.val,
    currency.val || has_dollar,
  )
}

///|
fn is_date_tok(t : Tok) -> Bool {
  match t {
    Year(_)
    | MonthOrMinute(_)
    | Day(_)
    | Hour(_)
    | Second(_)
    | AmPm(_)
    | Elapsed(_, _) => true
    _ => false
  }
}

///|
/// 読んだ字句の並びから、文脈で意味の決まる字句（m、`,`、秒の後の `.0`）を決め、節の種類を決める。
fn finish_section(
  tokens : Array[Tok],
  color : Color?,
  cond : SectionCondition?,
  locale_code : String?,
  currency : Bool,
) -> Result[Section, NumFmtError] {
  let is_date = tokens.iter().any(is_date_tok)
  if is_date {
    // F800、F400、x-sysdate、x-systime は、OS の設定の長い日付と時刻。字句を見ても書式が決まらない。
    match locale_code {
      Some("f800" | "f400" | "x-sysdate" | "x-systime") =>
        return Err(Unsupported("システムの日付と時刻の書式"))
      _ => ()
    }
  }
  if is_date {
    let out : Array[Tok] = []
    let mut i = 0
    while i < tokens.length() {
      match tokens[i] {
        // 秒の後の `.0`、`.00`、`.000` は秒の小数。
        Point =>
          if i + 1 < tokens.length() && tokens[i + 1] is Digit(Zero) {
            let mut k = 0
            while i + 1 + k < tokens.length() &&
                  tokens[i + 1 + k] is Digit(Zero) {
              k = k + 1
            }
            out.push(SubSecond(if k > 3 { 3 } else { k }))
            i = i + 1 + k
          } else {
            out.push(Lit("."))
            i = i + 1
          }
        Digit(Zero) => {
          out.push(Lit("0"))
          i = i + 1
        }
        Digit(Hash) => {
          out.push(Lit("#"))
          i = i + 1
        }
        Digit(Question) => {
          out.push(Lit("?"))
          i = i + 1
        }
        Comma => {
          out.push(Lit(","))
          i = i + 1
        }
        Percent => {
          out.push(Lit("%"))
          i = i + 1
        }
        t => {
          out.push(t)
          i = i + 1
        }
      }
    }
    // m は、直前の日付の字句が時か、直後の日付の字句が秒なら分。
    for j in 0..<out.length() {
      if out[j] is MonthOrMinute(k) {
        let mut prev : Tok? = None
        for p = j - 1; p >= 0; p = p - 1 {
          if is_date_tok(out[p]) {
            prev = Some(out[p])
            break
          }
        }
        let mut next : Tok? = None
        for q in (j + 1)..<out.length() {
          if is_date_tok(out[q]) {
            next = Some(out[q])
            break
          }
        }
        // 3 文字以上の m は、時と秒に挟まれても月として出す（未検証）。
        let minute = k <= 2 &&
          (
            prev is Some(Hour(_)) ||
            prev is Some(Elapsed(Hours, _)) ||
            next is Some(Second(_)) ||
            next is Some(Elapsed(Seconds, _))
          )
        out[j] = if minute { Minute(k) } else { Month(k) }
      }
    }
    // 月と曜日の名前、AM/PM は、en-US（409）以外のロケールの指定があれば、その言葉で出せないので断る。
    let has_names = out
      .iter()
      .any(fn(t) {
        match t {
          Month(k) => k >= 3
          Day(k) => k >= 3
          AmPm(sp) => sp.length() == 5
          _ => false
        }
      })
    match locale_code {
      Some(code) if has_names && code != "409" && code != "" =>
        return Err(
          Unsupported("ロケール " + code + " の月と曜日の名前"),
        )
      _ => ()
    }
    return Ok({ tokens: out, color, cond, kind: DateSection, currency, })
  }
  // 数の節。`,` は、両側が桁の字句なら桁の区切り、桁の後で次に桁が来なければ 1,000 で割る。
  let out = tokens.copy()
  for j in 0..<out.length() {
    if out[j] is Comma {
      let prev_digit = j > 0 &&
        (
          is_digit_tok(out[j - 1]) ||
          out[j - 1] is Scale ||
          out[j - 1] is ThousandsSep
        )
      let mut q = j + 1
      while q < out.length() && out[q] is Comma {
        q = q + 1
      }
      let next_digit = q < out.length() && is_digit_tok(out[q])
      out[j] = if prev_digit && next_digit {
        ThousandsSep
      } else if prev_digit {
        Scale
      } else {
        Lit(",")
      }
    }
  }
  if out.iter().any(fn(t) { t is Slash }) {
    if out.iter().any(fn(t) { t is (Point | Exp(_)) }) {
      return Err(Unsupported("小数点か指数のある分数の書式"))
    }
    // `/` の直前に続く桁が分子、それより前の桁が整数部。
    let mut slash = 0
    while !(out[slash] is Slash) {
      slash = slash + 1
    }
    // 分母の後ろに桁か 2 つめの分数があると、どの桁がどの部分か決まらない。
    // FIXME: Excel がこの形（`# ?/? 0`、`?/4?`）をどう読むか確かめていない。断る
    for t in out[slash + 1:] {
      if t is (Digit(_) | Slash) {
        return Err(Unsupported("分母の後ろに桁のある分数の書式"))
      }
    }
    let mut j = slash - 1
    while j >= 0 && out[j] is Digit(k) {
      out[j] = Num(k)
      j = j - 1
    }
    return Ok({ tokens: out, color, cond, kind: FractionSection, currency, })
  }
  let kind = if out.iter().any(is_digit_tok) {
    NumberSection
  } else if out.iter().any(fn(t) { t is General }) {
    GeneralSection
  } else {
    TextSection
  }
  Ok({ tokens: out, color, cond, kind, currency, })
}

///|
/// 日付と時刻の書式の種類。
#derive(Eq, Debug)
pub(all) enum TemporalKind {
  /// 年、月、日のどれかを出す（時刻も出してよい）。値は日付のシリアル値。
  DateValue
  /// 時、分、秒だけを出す。値は 1 日に対する割合。
  TimeOfDay
  /// `[h]` などの経過時間。値は日の数で表した長さで、日付ではない。
  Duration
}

///|
/// 1 つめの節が日付か時刻の書式なら、その種類。CLI が値を日付として返すかを決めるのに使う。
pub fn NumFmt::temporal(self : NumFmt) -> TemporalKind? {
  guard self.sections.get(0) is Some(sec) && sec.kind is DateSection else {
    return None
  }
  if sec.tokens.iter().any(fn(t) { t is Elapsed(_, _) }) {
    Some(Duration)
  } else if sec.tokens.iter().any(fn(t) { t is (Year(_) | Month(_) | Day(_)) }) {
    Some(DateValue)
  } else {
    Some(TimeOfDay)
  }
}

///|
/// 値を表示の文字にする。date_system は値のシリアル値の基準。
/// 1904 年基準でずらすのは日付だけで、経過時間（`[h]`）は長さなのでずらさない。
pub fn NumFmt::format(
  self : NumFmt,
  v : Value,
  locale~ : Locale = Locale::en_us(),
  date_system~ : DateSystem = Date1900,
) -> Display {
  let v = match (v, self.temporal()) {
    (Number(x), Some(DateValue)) => Value::Number(date_system.to_1900(x))
    (v, _) => v
  }
  match v {
    Empty => { text: "", color: None, }
    Bool(b) => { text: if b { "TRUE" } else { "FALSE" }, color: None, }
    Error(e) => { text: e.to_excel(), color: None, }
    Text(s) => self.format_text(s)
    Number(x) => self.format_number(x, locale)
  }
}

///|
fn NumFmt::format_text(self : NumFmt, s : String) -> Display {
  // 4 節あれば 4 つめ。1 節だけで `@` を持てばその節。ほかは文字をそのまま出す。
  let sec = if self.sections.length() == 4 {
    Some(self.sections[3])
  } else if self.sections.length() == 1 &&
    self.sections[0].tokens.iter().any(fn(t) { t is At }) {
    Some(self.sections[0])
  } else {
    None
  }
  match sec {
    None => { text: s, color: None, }
    Some(sec) => {
      let buf = StringBuilder()
      for t in sec.tokens {
        match t {
          Lit(l) => buf.write_string(l)
          At => buf.write_string(s)
          _ => ()
        }
      }
      { text: buf.to_string(), color: sec.color, }
    }
  }
}

///|
/// 日付が範囲の外のとき、Excel はセルを `#` で埋める。幅は見ないので決まった長さにする。
let overflow_text = "########"

///|
fn NumFmt::format_number(self : NumFmt, x : Double, locale : Locale) -> Display {
  // xlsx のセルの値には NaN と無限大が入らない。計算の途中で出たら、もっともらしい数にせず #NUM! にする。
  if x.is_nan() || x.is_inf() {
    return { text: "#NUM!", color: None, }
  }
  // 4 つめの節は文字列のためのもの。数に使う節は前の 3 つまで。
  let secs = if self.sections.length() == 4 {
    self.sections[0:3].to_owned()
  } else {
    self.sections
  }
  if secs.length() == 0 {
    return { text: general_number(x), color: None, }
  }
  // (節, 符号を書式が持つか)。符号を書式が持つ節では、値の絶対値を出す。
  let has_cond = secs.iter().any(fn(s) { s.cond is Some(_) })
  let chosen : (Section, Bool)? = if !has_cond {
    match secs.length() {
      1 => Some((secs[0], false))
      2 => if x < 0.0 { Some((secs[1], true)) } else { Some((secs[0], false)) }
      _ =>
        if x > 0.0 {
          Some((secs[0], false))
        } else if x < 0.0 {
          Some((secs[1], true))
        } else {
          Some((secs[2], false))
        }
    }
  } else {
    // 条件の付いた節は書かれた順に当て、どれにも当たらなければ条件の無い残りの節を使う。
    // FIXME: 条件の節で負の値に符号を付けるかを Excel で確かめる。いまは付ける。
    let mut found : (Section, Bool)? = None
    for s in secs {
      match s.cond {
        Some(c) =>
          if c.matches(x) {
            found = Some((s, false))
            break
          }
        None => {
          found = Some((s, false))
          break
        }
      }
    }
    found
  }
  match chosen {
    None => { text: overflow_text, color: None, }
    Some((sec, sign_in_format)) => {
      let neg = x < 0.0 && !sign_in_format
      let ax = x.abs()
      let body = match sec.kind {
        GeneralSection => {
          let buf = StringBuilder()
          for t in sec.tokens {
            match t {
              Lit(l) => buf.write_string(l)
              General => buf.write_string(general_digits(ax, neg))
              _ => ()
            }
          }
          Some(buf.to_string())
        }
        TextSection => {
          // `@` の節に数が来たら、`@` の位置に General で出す。
          let buf = StringBuilder()
          for t in sec.tokens {
            match t {
              Lit(l) => buf.write_string(l)
              At => buf.write_string(general_digits(ax, neg))
              _ => ()
            }
          }
          Some(buf.to_string())
        }
        NumberSection => Some(format_digits(sec.tokens, ax))
        FractionSection => Some(format_fraction(sec.tokens, ax))
        DateSection => format_datetime(sec.tokens, x, locale)
      }
      match body {
        None => { text: overflow_text, color: sec.color, }
        Some(b) =>
          {
            text: if neg && !(sec.kind is DateSection) {
              "-" + b
            } else {
              b
            },
            color: sec.color,
          }
      }
    }
  }
}

///|
/// 0.digits × 10^point を小数 d 桁に四捨五入し、整数部（0 なら "0"）と小数部（d 桁）を返す。
fn round_decimal(
  ds : Array[Int32],
  point : Int32,
  d : Int32,
) -> (String, String) {
  let keep = point + d
  if keep < 0 {
    return ("0", "0".repeat(d))
  }
  let kept : Array[Int32] = []
  for j in 0..<keep {
    kept.push(if j < ds.length() { ds[j] } else { 0 })
  }
  if keep < ds.length() && ds[keep] >= 5 {
    let mut j = kept.length() - 1
    let mut carry = true
    while carry && j >= 0 {
      if kept[j] == 9 {
        kept[j] = 0
        j = j - 1
      } else {
        kept[j] = kept[j] + 1
        carry = false
      }
    }
    if carry {
      kept.insert(0, 1)
    }
  }
  let digits = StringBuilder()
  for k in kept {
    digits.write_char(Int32::unsafe_to_char(48 + k))
  }
  let s = digits.to_string()
  let len = s.length()
  let int_count = len - d
  if int_count > 0 {
    let mut start = 0
    while start < int_count - 1 && s.get_char(start) == Some('0') {
      start = start + 1
    }
    (slice(s, start, int_count), slice(s, int_count, s.length()))
  } else {
    ("0", "0".repeat(-int_count) + s)
  }
}

///|
/// 桁の字句に当てる数字が無いときに出す文字。0 は 0、? は空白、# は何も出さない。
fn pad_of(k : DigitKind) -> String {
  match k {
    Zero => "0"
    Question => " "
    Hash => ""
  }
}

///|
/// 整数の桁の字句ごとの出力を、右から当てる。桁の字句より多い桁は、いちばん左の字句の前に付ける
/// （返す組の 1 つめ）。thousands なら 3 桁ごとに `,` を付ける。
fn place_right(
  digits : String,
  kinds : Array[DigitKind],
  thousands : Bool,
) -> (String, Array[String]) {
  let out : Array[String] = Array::make(kinds.length(), "")
  let idc = digits.to_array()
  let mut di = idc.length() - 1
  let mut pos = 0
  let with_sep = fn(ch : String, p : Int32) -> String {
    if thousands && p > 0 && p % 3 == 0 && ch != "" && ch != " " {
      ch + ","
    } else {
      ch
    }
  }
  for k = kinds.length() - 1; k >= 0; k = k - 1 {
    let ch = if di >= 0 { idc[di].to_string() } else { pad_of(kinds[k]) }
    out[k] = with_sep(ch, pos)
    di = di - 1
    pos = pos + 1
  }
  let lead_chars : Array[String] = []
  while di >= 0 {
    lead_chars.push(with_sep(idc[di].to_string(), pos))
    di = di - 1
    pos = pos + 1
  }
  let lead = StringBuilder()
  for j = lead_chars.length() - 1; j >= 0; j = j - 1 {
    lead.write_string(lead_chars[j])
  }
  (lead.to_string(), out)
}

///|
/// 0 以上の整数の値を、桁の文字にする。
fn integer_digits(v : Double) -> String {
  let (ds, point) = decimal_digits(v)
  round_decimal(ds, point, 0).0
}

///|
/// 0 以上の f にいちばん近い分数 n/d（d は 1〜max_den）。近さが同じなら分母の小さいほう。
/// 分母を全部試すので、分母の桁が 5 つ（max_den が 99999）の書式では 1 セルに 0.1ms ほどかかる。
fn nearest_fraction(f : Double, max_den : Int32) -> (Double, Int32) {
  let mut best = (0.0, 1)
  let mut best_err = f
  for d in 1..<=max_den {
    let dd = d.to_double()
    let n = (f * dd + 0.5).floor()
    let err = (f - n / dd).abs()
    // 1/3 と 3/9 のように同じ値の分数を、丸めの誤差で大きい分母に取らないよう、差に余裕を持たせる。
    if err < best_err - 1.0e-12 {
      best = (n, d)
      best_err = err
    }
  }
  best
}

///|
/// 分数の節の字句に、0 以上の値 x を当てはめる。
/// 根拠: TEXT の文書の例（TEXT(4.34,"# ?/?") は 4 1/3、TRIM(TEXT(0.34,"# ?/?")) は 1/3 で、TRIM の前は
/// 頭に空白が付く）と、数の書式の文書の例（`# ???/???` で 5.25 は 5 1/4、5.3 は 5 3/10 で、分子をそろえる）。
/// `?` は使わない桁を空白にする。分子は右に、分母は左に寄せる（空白は分子の左、分母の右に付く）。
/// FIXME: 文書に書かれていない次の振る舞いを Excel で確かめる。分母の桁が k 個なら分母が 10^k - 1 以下で
/// いちばん近い分数にし、近さが同じなら分母の小さいほうを取ること（例の 1/3 と 1/4 から推した）、分数が 0 になるとき（4 を `# ?/?` で）
/// 分数の位置を空白で埋めること、値が 0 のとき整数部の `#` に 0 を出すこと、整数部の無い書式（`?/4`）で
/// 整数を分子に含めること（1.25 は 5/4）、決まった分母への丸め、負の数の符号の位置（`- 1/3` になる）
fn format_fraction(tokens : Array[Tok], x0 : Double) -> String {
  let mut x = x0
  let int_kinds : Array[DigitKind] = []
  let num_kinds : Array[DigitKind] = []
  let den_kinds : Array[DigitKind] = []
  let mut fixed : Int32? = None
  let mut thousands = false
  for t in tokens {
    match t {
      Digit(k) => int_kinds.push(k)
      Num(k) => num_kinds.push(k)
      Denom(k) => den_kinds.push(k)
      FixedDenom(d) => fixed = Some(d)
      ThousandsSep => thousands = true
      Scale => x = x / 1000.0
      Percent => x = x * 100.0
      _ => ()
    }
  }
  let has_int = int_kinds.length() > 0
  let mut whole = if has_int { x.floor() } else { 0.0 }
  let f = x - whole
  let (num0, den) = match fixed {
    Some(d) => ((f * d.to_double() + 0.5).floor(), d)
    None => {
      let mut max_den = 1
      for _ in den_kinds {
        max_den = max_den * 10
      }
      nearest_fraction(f, max_den - 1)
    }
  }
  let mut num = num0
  if has_int && num == den.to_double() {
    whole = whole + 1.0
    num = 0.0
  }
  // 整数部のある書式で分数が 0 なら、分数の位置を空白にする。
  let blank = has_int && num == 0.0
  let int_digits = if whole == 0.0 && !blank {
    ""
  } else {
    integer_digits(whole)
  }
  let (int_lead, int_out) = place_right(int_digits, int_kinds, thousands)
  let (num_lead, num_out) = place_right(integer_digits(num), num_kinds, false)
  let den_str = den.to_string().to_array()
  let den_out : Array[String] = []
  for j in 0..<den_kinds.length() {
    den_out.push(
      if j < den_str.length() {
        den_str[j].to_string()
      } else {
        pad_of(den_kinds[j])
      },
    )
  }
  let buf = StringBuilder()
  let mut ii = 0
  let mut ni = 0
  let mut di = 0
  for t in tokens {
    match t {
      Lit(l) => buf.write_string(l)
      Percent => buf.write_string("%")
      Digit(_) => {
        if ii == 0 {
          buf.write_string(int_lead)
        }
        buf.write_string(int_out[ii])
        ii = ii + 1
      }
      Num(_) => {
        if blank {
          buf.write_string(" ")
        } else {
          if ni == 0 {
            buf.write_string(num_lead)
          }
          buf.write_string(num_out[ni])
        }
        ni = ni + 1
      }
      Slash => buf.write_string(if blank { " " } else { "/" })
      Denom(_) => {
        buf.write_string(if blank { " " } else { den_out[di] })
        di = di + 1
      }
      FixedDenom(d) =>
        buf.write_string(
          if blank {
            " ".repeat(d.to_string().length())
          } else {
            d.to_string()
          },
        )
      _ => ()
    }
  }
  buf.to_string()
}

///|
/// 数の節の字句に、0 以上の値 x を当てはめる。
fn format_digits(tokens : Array[Tok], x0 : Double) -> String {
  let mut x = x0
  let int_kinds : Array[DigitKind] = []
  let frac_kinds : Array[DigitKind] = []
  let exp_kinds : Array[DigitKind] = []
  let mut thousands = false
  // 0: 整数部、1: 小数部、2: 指数部
  let mut part = 0
  for t in tokens {
    match t {
      Digit(k) =>
        match part {
          0 => int_kinds.push(k)
          1 => frac_kinds.push(k)
          _ => exp_kinds.push(k)
        }
      Point => if part == 0 { part = 1 }
      Exp(_) => part = 2
      ThousandsSep => thousands = true
      Scale => x = x / 1000.0
      Percent => x = x * 100.0
      _ => ()
    }
  }
  let has_exp = tokens.iter().any(fn(t) { t is Exp(_) })
  let d = frac_kinds.length()
  let (ds, point) = decimal_digits(x)
  let mut int_str = ""
  let mut frac_str = ""
  let mut exp_val = 0
  if has_exp {
    let n_int = if int_kinds.length() == 0 { 1 } else { int_kinds.length() }
    let engineering = n_int > 1 && int_kinds.iter().any(fn(k) { k == Hash })
    let floor_div = fn(a : Int32, b : Int32) -> Int32 {
      if a >= 0 {
        a / b
      } else {
        -((-a + b - 1) / b)
      }
    }
    let mut e = if ds.length() == 0 {
      0
    } else if engineering {
      floor_div(point - 1, n_int) * n_int
    } else {
      point - 1 - (n_int - 1)
    }
    let mut r = round_decimal(ds, point - e, d)
    // 丸めの繰り上がりで整数部の桁が増えたら、指数を上げて丸め直す。
    if ds.length() > 0 && r.0.length() > n_int {
      e = e + (if engineering { n_int } else { 1 })
      r = round_decimal(ds, point - e, d)
    }
    int_str = r.0
    frac_str = r.1
    exp_val = e
  } else {
    let r = round_decimal(ds, point, d)
    int_str = r.0
    frac_str = r.1
  }
  // 整数部が 0 なら、`#` の位置には何も出さず、`0` の位置にだけ 0 を出す。
  let int_digits = if int_str == "0" { "" } else { int_str }
  let (lead, int_out) = place_right(int_digits, int_kinds, thousands)
  // 小数部。末尾の 0 は、`#` なら出さず、`?` なら空白にする。
  let fc = frac_str.to_array()
  let mut last_sig = -1
  for j in 0..<fc.length() {
    if fc[j] != '0' {
      last_sig = j
    }
  }
  let frac_out : Array[String] = []
  for j in 0..<frac_kinds.length() {
    frac_out.push(
      if j <= last_sig {
        fc[j].to_string()
      } else {
        pad_of(frac_kinds[j])
      },
    )
  }
  let buf = StringBuilder()
  let mut ii = 0
  let mut fi = 0
  let mut lead_done = false
  part = 0
  for t in tokens {
    match t {
      Lit(l) => buf.write_string(l)
      Percent => buf.write_string("%")
      Digit(_) =>
        if part == 0 {
          if !lead_done {
            buf.write_string(lead)
            lead_done = true
          }
          buf.write_string(int_out[ii])
          ii = ii + 1
        } else if part == 1 {
          buf.write_string(frac_out[fi])
          fi = fi + 1
        }
      Point =>
        if part == 0 {
          if !lead_done {
            buf.write_string(lead)
            lead_done = true
          }
          buf.write_string(".")
          part = 1
        }
      Exp(plus) => {
        if !lead_done {
          buf.write_string(lead)
          lead_done = true
        }
        part = 2
        let sign = if exp_val < 0 { "-" } else if plus { "+" } else { "" }
        let min_digits = exp_kinds.iter().filter(fn(k) { k == Zero }).count()
        buf.write_string(
          "E" + sign + exp_val.abs().to_string().pad_start(min_digits, '0'),
        )
      }
      _ => ()
    }
  }
  if !lead_done {
    buf.write_string(lead)
  }
  buf.to_string()
}

///|
/// 列の幅を見ない General。有効数字 10 桁ほどで出し、10^11 以上と 10^-9 未満は指数で出す。
/// Excel の General は列の幅で桁を変えるので、標準の幅（11 文字）のときに近づけた値。
pub fn general_number(x : Double) -> String {
  if x.is_nan() || x.is_inf() {
    return "#NUM!"
  }
  let sign = if x < 0.0 { "-" } else { "" }
  sign + general_digits(x.abs(), x < 0.0)
}

///|
/// 0 以上の ax の General の文字。符号を付ける分（negative）だけ、桁を 1 つ減らす。
fn general_digits(ax : Double, negative : Bool) -> String {
  let (ds, point) = decimal_digits(ax)
  if ds.length() == 0 {
    return "0"
  }
  let e = point - 1
  if e >= 11 || e < -9 {
    // 仮数を小数 5 桁に丸め、末尾の 0 を落とす。
    let (i, f) = round_decimal(ds, 1, 5)
    let (i, f, e) = if i.length() > 1 {
      let (i2, f2) = round_decimal(ds, 0, 5)
      (i2, f2, e + 1)
    } else {
      (i, f, e)
    }
    let f = trim_zeros(f)
    let mant = if f == "" { i } else { i + "." + f }
    let es = if e < 0 { "-" } else { "+" }
    return mant + "E" + es + e.abs().to_string().pad_start(2, '0')
  }
  // 11 文字に、符号と小数点と整数部（e < 0 なら "0"）が入る。
  let width = if negative { 10 } else { 11 }
  let decimals = if e >= 0 { width - 1 - (e + 1) } else { width - 2 }
  let decimals = if decimals < 0 { 0 } else { decimals }
  let (i, f) = round_decimal(ds, point, decimals)
  let f = trim_zeros(f)
  if f == "" {
    i
  } else {
    i + "." + f
  }
}

///|
fn trim_zeros(s : String) -> String {
  let cs = s.to_array()
  let mut n = cs.length()
  while n > 0 && cs[n - 1] == '0' {
    n = n - 1
  }
  slice(s, 0, n)
}

///|
fn format_datetime(tokens : Array[Tok], x : Double, locale : Locale) -> String? {
  let mut digits = 0
  for t in tokens {
    if t is SubSecond(k) && k > digits {
      digits = k
    }
  }
  guard serial_to_datetime(x, subsecond_digits=digits) is Some(dt) else {
    return None
  }
  let has_ampm = tokens.iter().any(fn(t) { t is AmPm(_) })
  let total_secs = dt.serial.to_int64() * 86400L +
    (dt.hour * 3600 + dt.minute * 60 + dt.second).to_int64()
  let zero_pad = fn(n : Int32, w : Int32) -> String {
    n.to_string().pad_start(w, '0')
  }
  let buf = StringBuilder()
  for t in tokens {
    match t {
      Lit(l) => buf.write_string(l)
      Year(2) => buf.write_string(zero_pad(dt.date.year % 100, 2))
      Year(_) => buf.write_string(dt.date.year.to_string())
      Month(k) => {
        let m = dt.date.month
        buf.write_string(
          match k {
            1 => m.to_string()
            2 => zero_pad(m, 2)
            3 => locale.month_abbrs[m - 1]
            4 => locale.month_names[m - 1]
            _ => slice(locale.month_names[m - 1], 0, 1)
          },
        )
      }
      Day(k) => {
        let dd = dt.date.day
        let wd = match weekday(dt.serial) {
          Some(w) => w.index()
          None => 0
        }
        buf.write_string(
          match k {
            1 => dd.to_string()
            2 => zero_pad(dd, 2)
            3 => locale.day_abbrs[wd]
            _ => locale.day_names[wd]
          },
        )
      }
      Hour(k) => {
        let h = if has_ampm {
          let h12 = dt.hour % 12
          if h12 == 0 {
            12
          } else {
            h12
          }
        } else {
          dt.hour
        }
        buf.write_string(zero_pad(h, k))
      }
      Minute(k) => buf.write_string(zero_pad(dt.minute, k))
      Second(k) => buf.write_string(zero_pad(dt.second, k))
      SubSecond(k) => {
        // 丸めた桁より短い指定は、上の桁を使う。
        let v = dt.subsecond.to_string().pad_start(digits, '0')
        buf.write_string("." + slice(v, 0, k))
      }
      AmPm(spelling) => {
        let pm = dt.hour >= 12
        if spelling.length() == 3 {
          // A/P と a/p は、書かれた大文字小文字の 1 文字。
          let ch = if pm {
            slice(spelling, 2, 3)
          } else {
            slice(spelling, 0, 1)
          }
          buf.write_string(ch)
        } else {
          buf.write_string(if pm { locale.pm } else { locale.am })
        }
      }
      Elapsed(unit, k) => {
        let v = match unit {
          Hours => total_secs / 3600L
          Minutes => total_secs / 60L
          Seconds => total_secs
        }
        buf.write_string(v.to_string().pad_start(k, '0'))
      }
      _ => ()
    }
  }
  Some(buf.to_string())
}

///|
/// 文字列の [start, end) を、UTF-16 の位置で切り出す。
fn slice(s : String, start : Int32, end : Int32) -> String {
  s[start:end].to_owned()
}

///|
/// 表示の形式の 1 つめの節の種類。
#derive(Eq, Debug)
pub(all) enum NumFmtKind {
  GeneralKind
  NumberKind
  DateKind
  FractionKind
  TextKind
}

///|
/// 読んだ表示の形式の要約。CELL("format") のように、書式の種類だけを知りたい側が使う。
#derive(Eq, Debug)
pub(all) struct NumFmtSummary {
  kind : NumFmtKind
  /// 1 つめの節の、小数点より後（指数より前）の桁の字句の数。
  decimals : Int32
  thousands : Bool
  percent : Bool
  scientific : Bool
  currency : Bool
  year : Bool
  /// m、mm の月。
  month_number : Bool
  /// mmm 以上の月の名前。
  month_name : Bool
  /// d、dd の日。ddd 以上の曜日は数えない。
  day : Bool
  weekday : Bool
  hour : Bool
  minute : Bool
  second : Bool
  ampm : Bool
  /// 2 つめの節（負の数）が [Red] を持つか。
  negative_red : Bool
  /// 2 つめの節（負の数）が `(` を持つか。
  negative_parens : Bool
}

///|
pub fn NumFmt::summary(self : NumFmt) -> NumFmtSummary {
  let first = self.sections[0]
  let has = fn(p : (Tok) -> Bool) -> Bool { first.tokens.iter().any(p) }
  let mut decimals = 0
  let mut after_point = false
  for t in first.tokens {
    match t {
      Point => after_point = true
      Exp(_) => break
      Digit(_) if after_point => decimals = decimals + 1
      _ => ()
    }
  }
  let (negative_red, negative_parens) = match self.sections.get(1) {
    Some(sec) =>
      (
        sec.color == Some(Indexed(10)),
        sec.tokens.iter().any(fn(t) { t is Lit(l) && l.contains("(") }),
      )
    None => (false, false)
  }
  {
    kind: match first.kind {
      GeneralSection => GeneralKind
      NumberSection => NumberKind
      DateSection => DateKind
      FractionSection => FractionKind
      TextSection => TextKind
    },
    decimals: if first.kind is NumberSection {
      decimals
    } else {
      0
    },
    thousands: has(fn(t) { t is ThousandsSep }),
    percent: has(fn(t) { t is Percent }),
    scientific: has(fn(t) { t is Exp(_) }),
    currency: first.currency,
    year: has(fn(t) { t is Year(_) }),
    month_number: has(fn(t) { t is Month(k) && k <= 2 }),
    month_name: has(fn(t) { t is Month(k) && k >= 3 }),
    day: has(fn(t) { t is Day(k) && k <= 2 }),
    weekday: has(fn(t) { t is Day(k) && k >= 3 }),
    hour: has(fn(t) { t is (Hour(_) | Elapsed(Hours, _)) }),
    minute: has(fn(t) { t is (Minute(_) | Elapsed(Minutes, _)) }),
    second: has(fn(t) { t is (Second(_) | Elapsed(Seconds, _)) }),
    ampm: has(fn(t) { t is AmPm(_) }),
    negative_red,
    negative_parens,
  }
}
