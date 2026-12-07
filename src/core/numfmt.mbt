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
/// 節の条件。`[>=100]` なら { op: Ge, value: 100.0 }。
priv struct SectionCondition {
  op : CmpOp
  value : Double
}

///|
fn SectionCondition::matches(self : SectionCondition, x : Double) -> Bool {
  // x は NaN でない（NumFmt::format_number が先に #NUM! にする）。value は書式の文字の `nan` から NaN になりうる。
  // Double::compare は NaN との比べで 0 を返すので、< と == で比べていたときと同じに、<> だけを当てる。
  // -0.0 と 0.0 の compare は 0 で、== と同じ（native と js で確かめた。MoonBit 1.0.0-rc1、2026-12）
  if self.value.is_nan() {
    return self.op is Ne
  }
  self.op.holds(x.compare(self.value))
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
  /// 東アジアの組み込みの番号（27〜36、50〜81）の書式。ロケールが表を持たない番号は無い。
  builtin_east_asian : Map[Int32, String]
  /// 言語の小文字の 2 文字（`en`、`ja`）。地域ごとの振る舞いは、ここから導く（`Locale::japanese_era`）
  lang : String
}

///|
/// ロケールの指定の無い書式の `e` と `ee` を、元号の年で出すか。偽なら西暦の 4 桁の年
/// （MS-OI29500 2.1.713 の注記 f「e and ee become yyyy in all locales other than JPN/CHT」）。
fn Locale::japanese_era(self : Locale) -> Bool {
  self.lang == "ja"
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
    builtin_east_asian: Map([]),
    lang: "en",
  }
}

///|
/// 日本語（ja-JP）。月と曜日の名前と AM/PM は英語のまま（日本語版の Excel も `ddd` は `Mon` で、
/// 日本語の曜日は `aaa` で出す）。変わるのは組み込みの番号の書式だけ。
/// - 27〜36、50〜58 は ECMA-376 Part 1 の 18.8.30 の ja-jp の表
///   （https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.spreadsheet.numberingformat に転載）
/// - 14 と 22 は、18.8.30 にも MS-OI29500 2.1.712（en-US の m/d/yyyy だけを書く）にも ja-JP の値が無い。
///   日本語版の Excel の短い日付に合わせた仮の決め
/// FIXME: 日本語版の Excel で、番号 14 と 22 のセルの表示を確かめる
pub fn Locale::ja_jp() -> Locale {
  let wareki = "[$-411]ge.m.d"
  let wareki_long = "[$-411]ggge\"年\"m\"月\"d\"日\""
  let year_month = "yyyy\"年\"m\"月\""
  let month_day = "m\"月\"d\"日\""
  {
    ..Locale::en_us(),
    builtin_date: "yyyy/m/d",
    builtin_datetime: "yyyy/m/d h:mm",
    lang: "ja",
    builtin_east_asian: Map([
      (27, wareki),
      (28, wareki_long),
      (29, wareki_long),
      (30, "m/d/yy"),
      (31, "yyyy\"年\"m\"月\"d\"日\""),
      (32, "h\"時\"mm\"分\""),
      (33, "h\"時\"mm\"分\"ss\"秒\""),
      (34, year_month),
      (35, month_day),
      (36, wareki),
      (50, wareki),
      (51, wareki_long),
      (52, year_month),
      (53, month_day),
      (54, wareki_long),
      (55, year_month),
      (56, month_day),
      (57, wareki),
      (58, wareki_long),
    ]),
  }
}

///|
/// POSIX のロケール名（`ja_JP.UTF-8`、`ja`、`C`）から。言語の部分（`_` `.` `@` の前）が `ja` なら
/// 日本語、ほかと空は en-US。
pub fn Locale::from_lang(name : String) -> Locale {
  let mut end = name.length()
  for i, c in name {
    if c == '_' || c == '.' || c == '@' {
      end = i
      break
    }
  }
  match slice(name, 0, end).to_lower() {
    "ja" => Locale::ja_jp()
    _ => Locale::en_us()
  }
}

///|
/// 組み込みの番号（`numFmtId` の 0〜49）の書式。xlsx の styles.xml に書かれない番号で、
/// ECMA-376 の 18.8.30 の表と Excel（en-US）の表示に合わせる。番号 27〜36 と 50 以降は、
/// 東アジアのロケールの書式で、ロケールが表を持たなければ None。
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
    _ => locale.builtin_east_asian.get(id)
  }
}

///|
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
  /// 書かれた `E` か `e` と、`E+` なら true、`E-` なら false。
  Exp(String, Bool)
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
  /// `aaa`（3、`月`）と `aaaa`（4、`月曜日`）。日本語の曜日。
  JaWeekday(Int32)
  /// `g`（1、`R`）、`gg`（2、`令`）、`ggg`（3、`令和`）。元号の名前。
  EraName(Int32)
  /// `e`（1）と `ee`（2、ゼロ埋め）。元号の年か西暦の年かは EraYearMode で決まる。
  EraYear(Int32, EraYearMode)
  /// 分数の分母の桁（`?` か `#`）。桁の数で分母の上限が決まる（`??` なら 99）。
  Denom(DigitKind)
  /// 決まった分母（`?/4` の 4）。
  FixedDenom(Int32)
}

///|
/// `e` と `ee` の年の出し方。節のロケールの指定（`[$-411]` など）で決まり、指定が無ければ表示の Locale に従う。
priv enum EraYearMode {
  ByLocale
  /// 元号の年。元年は 1。
  Japanese
  /// 元号の年で、元年を `元`（`[$-ja-JP-x-gannen]`）。
  Gannen
  /// 日本語でないロケールの指定。西暦の 4 桁の年。
  Gregorian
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
  // `@` は最後の節にだけ置ける（`0;"Z"@;"X"` は読めない）。
  // 根拠: Excel が保存した値。pycel の tests/fixtures/text.xlsx で TEXT("X", ";-  ##.0;""ZERO""@;""X""") は
  // #VALUE!（2026-12-06 に確かめた）。
  for i, sec in sections {
    if i < sections.length() - 1 && sec.tokens.iter().any(fn(t) { t is At }) {
      return Err(Invalid("最後でない節の @"))
    }
  }
  Ok({ sections, })
}

///|
/// 文字の節。4 つめの節か、2 つ以上の節の最後で `@` を持つ節か、1 つだけの節で `@` を持つ節。
/// 根拠: Excel が保存した値。pycel の tests/fixtures/text.xlsx で TEXT(0, "w;x;z@") は w、TEXT(-1, "w;x@") は -w
/// （`@` の節は数に使わない。2026-12-06 に確かめた）。
fn NumFmt::text_section(self : NumFmt) -> Section? {
  let n = self.sections.length()
  if n == 4 {
    return Some(self.sections[3])
  }
  match self.sections.last() {
    Some(sec) if sec.tokens.iter().any(fn(t) { t is At }) => Some(sec)
    _ => None
  }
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
  // 演算子と数の間の空白は読み飛ばす（`[< 10]`。POI の FormatChoiceTests.xlsx を Excel で保存した値）。
  let value = @string.parse_double(rest.trim(chars=" ").to_owned()) catch {
    _ => return None
  }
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
  // 分数の `/` を読んだ後、分母をまだ読んでいない間は真。
  let after_slash : Ref[Bool] = { val: false, }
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
      '0'..<='9' | '?' | '#' if after_slash.val => {
        // 分数の分母。1〜9 で始まれば決まった分母（続く 0 も数字）、`0`、`?`、`#` で始まれば分母の桁。
        after_slash.val = false
        if c >= '1' && c <= '9' {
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
          while i < n && (chars[i] == '?' || chars[i] == '#' || chars[i] == '0') {
            tokens.push(
              Denom(
                match chars[i] {
                  '?' => Question
                  '#' => Hash
                  _ => Zero
                },
              ),
            )
            i = i + 1
          }
          if tokens.filter(fn(t) { t is Denom(_) }).length() > 5 {
            return Err(
              Unsupported("分母の桁が 5 より多い分数の書式"),
            )
          }
        }
      }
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
        // 桁の後ろの `/` で、後ろ（間に文字を挟んでよい）に分母の桁か数字があれば分数。
        if !after_slash.val &&
          !tokens.iter().any(fn(t) { t is Slash }) &&
          tokens.iter().any(is_digit_tok) &&
          denominator_follows(chars, i + 1) {
          tokens.push(Slash)
          after_slash.val = true
          i = i + 1
        } else {
          lit("/")
          i = i + 1
        }
      'E' | 'e' if i + 1 < n && (chars[i + 1] == '+' || chars[i + 1] == '-') => {
        tokens.push(Exp(c.to_string(), chars[i + 1] == '+'))
        i = i + 2
      }
      _ =>
        if starts_with(i, "general") {
          tokens.push(General)
          i = i + 7
        } else if starts_with(i, "g/標準") {
          // 日本語版の Excel が General を表す綴り。g の元号より先に見る
          tokens.push(General)
          i = i + 4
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
              // 6 つ以上は月の名前（mmmm と同じ）。根拠は Excel が保存した値（TEXT(130,"mmmmm mmmmmm mmmmmmm") が "M May May"）
              tokens.push(MonthOrMinute(if k > 5 { 4 } else { k }))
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
            'a' => {
              // aaa と aaaa は日本語の曜日。a と aa は書式として受け付ける。根拠は Excel が保存した値
              // （TEXT(3,"[<=1]a;[=2]aa;xxx") が "xxx"。書式を断れば #VALUE! になる）。
              // FIXME: a と aa、5 つ以上を文字として出した。Excel の表示は確かめていない
              let k = run(i, 'a')
              if k != 3 && k != 4 {
                lit(String::from_array(chars[i:i + k].to_owned()))
              } else {
                tokens.push(JaWeekday(k))
              }
              i = i + k
            }
            'g' => {
              // 日本語でない地域とロケールの指定でも元号の名前を出す。e と違い Microsoft の文書に記述が無い（未検証）
              let k = run(i, 'g')
              tokens.push(EraName(if k > 3 { 3 } else { k }))
              i = i + k
            }
            'e' => {
              let k = run(i, 'e')
              tokens.push(EraYear(if k > 2 { 2 } else { k }, ByLocale))
              i = i + k
            }
            'b' => {
              // b は書式として受け付ける。根拠は Excel が保存した値（TEXT(1,"[<=1]x;[<=2]a;b") が "x"）。
              // FIXME: 文字として出した。b を仏暦の年として出すかは確かめていない
              lit(c.to_string())
              i = i + 1
            }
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
/// chars[from:] に、分母になる桁（`?`、`#`、数字）があるか。引用符の中、`\`、`_`、`*`、`!` の次の文字は数えない。
/// 根拠: POI の NumberFormatTests.xlsx を Excel で保存した値（`#\:#=/=#` は `/` の後ろに `=` を挟んでも分数）。
fn denominator_follows(chars : Array[Char], from : Int32) -> Bool {
  let mut i = from
  while i < chars.length() {
    match chars[i] {
      '"' => {
        i = i + 1
        while i < chars.length() && chars[i] != '"' {
          i = i + 1
        }
        i = i + 1
      }
      '\\' | '_' | '*' | '!' => i = i + 2
      '?' | '#' => return true
      c => {
        if c.is_ascii_digit() {
          return true
        }
        i = i + 1
      }
    }
  }
  false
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
    | Elapsed(_, _)
    | JaWeekday(_)
    | EraName(_)
    | EraYear(_, _) => true
    _ => false
  }
}

///|
/// 節のロケールの指定（`[$-411]` の `411`。小文字にした綴り）から、`e` と `ee` の出し方を決める。
/// `,` の後ろ（`[$-ja-JP-x-gannen,80]` の数の体系）は見ない。
fn era_year_mode(code : String?) -> EraYearMode {
  guard code is Some(code) && code != "" else { return ByLocale }
  let lang = match code.find(",") {
    Some(k) => slice(code, 0, k)
    None => code
  }
  match lang {
    // `ja-jp-x-gannen` の綴りは Microsoft の文書に無い。SpreadJS と @IT の記事の綴り（未検証）
    "ja-jp-x-gannen" => Gannen
    "411" | "0411" | "ja-jp" | "ja" => Japanese
    // LCID の下の 2 バイトが 0411 なら日本語（`[$-30411]` のように暦や数の体系のバイトが付く）
    l if l.length() > 4 && l.has_suffix("0411") => Japanese
    _ => Gregorian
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
  // 日付の字句と `#`、`?` の桁を混ぜた書式は読めない。根拠: pycel の tests/fixtures/text.xlsx で
  // TEXT(空, "#,#""ZZ""#.0Y00") は #VALUE!（2026-12-06 に確かめた）
  if is_date && tokens.iter().any(fn(t) { t is Digit(Hash | Question) }) {
    return Err(Invalid("日付と # か ? の桁を混ぜた節"))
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
        // 秒の後の m も分（`s:m` は秒:分。POI の ElapsedFormatTests.xlsx を Excel で保存した値）。
        let minute = k <= 2 &&
          (
            prev is Some(Hour(_)) ||
            prev is Some(Elapsed(Hours, _)) ||
            prev is Some(Second(_)) ||
            prev is Some(Elapsed(Seconds, _)) ||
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
    let mode = era_year_mode(locale_code)
    for j in 0..<out.length() {
      if out[j] is EraYear(k, _) {
        out[j] = EraYear(k, mode)
      }
    }
    return Ok({ tokens: out, color, cond, kind: DateSection, currency, })
  }
  // 数の節。`,` は、両側が桁の字句なら桁の区切り（小数部では何も出さない）、桁の後で後ろに桁が無ければ 1,000 で割り、
  // 桁の後で少し先に桁があれば消える。桁の後でない `,` は文字。
  // 根拠: Excel が保存した値。pycel の tests/fixtures/text.xlsx で 890123.456789 は `0,x#.00.0` で 89012x3.45.7、
  // `#x,0x#.00.0` で 8901x,2x3.45.7、`#.###,x,##` で 890123.456x,79（2026-12-06 に確かめた）。
  let out = tokens.copy()
  let has_slash = out.iter().any(fn(t) { t is Slash })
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
      // 後ろ（指数の前まで）にまだ桁があるのに、すぐ後ろが桁でない `,` は、区切りでも割るのでもなく消える
      // 探すのは同じ部分（整数部なら小数点の手前、小数部なら指数の手前）。分数の節では探さない（`#, ?/?` は割る）
      let in_fraction = out[:j].iter().any(fn(t) { t is Point })
      let mut later_digit = false
      for t in out[q:] {
        if t is Exp(_, _) || t is Slash || (t is Point && !in_fraction) {
          break
        }
        if is_digit_tok(t) {
          later_digit = true
          break
        }
      }
      out[j] = if prev_digit && next_digit {
        ThousandsSep
      } else if prev_digit && later_digit && !has_slash {
        Lit("")
      } else if prev_digit {
        Scale
      } else {
        Lit(",")
      }
    }
  }
  if out.iter().any(fn(t) { t is Slash }) {
    if out.iter().any(fn(t) { t is (Point | Exp(_, _)) }) {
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
    // 分子と `/` の間の文字は飛ばす（`#_#/#` の分子は 2 つめでなく 1 つめの `#`。`_#` は空白）。
    let mut j = slash - 1
    while j >= 0 && !(out[j] is Digit(_)) {
      j = j - 1
    }
    while j >= 0 && out[j] is Digit(k) {
      out[j] = Num(k)
      j = j - 1
    }
    return Ok({ tokens: out, color, cond, kind: FractionSection, currency, })
  }
  // 桁と `@` を 1 つの節に混ぜた書式は読めない。根拠: pycel の tests/fixtures/text.xlsx で
  // TEXT(空, "#,#""ZZ""#.0""YY""00@") は #VALUE!（2026-12-06 に確かめた）
  if out.iter().any(is_digit_tok) && out.iter().any(fn(t) { t is At }) {
    return Err(Invalid("桁と @ を混ぜた節"))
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
  match self.format_or_overflow(v, locale~, date_system~) {
    Ok(d) => d
    Err(color) => { text: overflow_text, color, }
  }
}

///|
/// format と同じだが、日付と時刻の書式で値を表示できない（範囲の外か、1900 年基準の負の時刻）ときは、
/// セルを `#` で埋める代わりに None を返す。TEXT 関数はこのとき #VALUE! にする。
pub fn NumFmt::format_checked(
  self : NumFmt,
  v : Value,
  locale~ : Locale = Locale::en_us(),
  date_system~ : DateSystem = Date1900,
) -> Display? {
  self.format_or_overflow(v, locale~, date_system~).to_option()
}

///|
/// 表示か、表示できないときはその節の色。
fn NumFmt::format_or_overflow(
  self : NumFmt,
  v : Value,
  locale~ : Locale,
  date_system~ : DateSystem,
) -> Result[Display, Color?] {
  let v = match (v, self.temporal()) {
    (Number(x), Some(DateValue)) => Value::Number(date_system.to_1900(x))
    (v, _) => v
  }
  match v {
    Empty => Ok({ text: "", color: None, })
    Bool(b) => Ok({ text: if b { "TRUE" } else { "FALSE" }, color: None, })
    Error(e) => Ok({ text: e.to_excel(), color: None, })
    Text(s) => Ok(self.format_text(s))
    Number(x) => self.format_number(x, locale, date_system)
  }
}

///|
fn NumFmt::format_text(self : NumFmt, s : String) -> Display {
  // 文字の節（text_section）が無ければ、文字をそのまま出す。
  match self.text_section() {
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
fn NumFmt::format_number(
  self : NumFmt,
  x : Double,
  locale : Locale,
  date_system : DateSystem,
) -> Result[Display, Color?] {
  // xlsx のセルの値には NaN と無限大が入らない。計算の途中で出たら、もっともらしい数にせず #NUM! にする。
  if x.is_nan() || x.is_inf() {
    return Ok({ text: "#NUM!", color: None, })
  }
  // 文字の節（4 つめか、2 つ以上の節の最後の `@` の節）は数に使わない。1 つだけの `@` の節は数にも使う。
  let secs = if self.sections.length() >= 2 && self.text_section() is Some(_) {
    self.sections[0:self.sections.length() - 1].to_owned()
  } else {
    self.sections
  }
  if secs.length() == 0 {
    return Ok({ text: general_number(x), color: None, })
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
    // どの条件の節にも当たらなければ、General で出す（`[<10]#" Wow"` で 10 は 10、`[=-10]` で -11 は -11）。
    // 根拠: POI の FormatChoiceTests.xlsx と FormatConditionTests.xlsx を Excel で保存した値。
    None => Ok({ text: general_number(x), color: None, })
    Some((sec, sign_in_format)) => {
      let neg = x < 0.0 && !sign_in_format
      let ax = x.abs()
      // 経過時間の節は長さなので、1904 年基準のブックでは負の値も `-` と絶対値で出す。1900 年基準では、日付と
      // 時刻の節（経過時間も）の負の値は表示できない。日付の節は範囲の外も表示できない。
      // 根拠: Excel が保存した値。POI の ElapsedFormatTests.xlsx（date1904）で `[h]:m:s` の -0.0854… は -2:3:4。
      // pycel の tests/fixtures/text.xlsx（1900 年基準）で TEXT(-1, "[h]:m") は #VALUE!（2026-12-06 に確かめた）。
      let elapsed = sec.tokens.iter().any(fn(t) { t is Elapsed(_, _) })
      // ただし、経過時間の 1 つの単位だけを出す節（`[h]`、`[m]`、`[s]`）は 1900 年基準でも `-` と絶対値で出す
      // （同じブックで TEXT(-1, "[h]") は -24、TEXT(-1, "[s].000") は #VALUE!）。
      let single_elapsed = sec.tokens
        .iter()
        .all(fn(t) { t is (Lit(_) | Elapsed(_, _)) }) &&
        sec.tokens.iter().filter(fn(t) { t is Elapsed(_, _) }).count() == 1
      if sec.kind is DateSection &&
        x < 0.0 &&
        date_system is Date1900 &&
        !single_elapsed {
        return Err(sec.color)
      }
      let body = match sec.kind {
        GeneralSection => {
          let buf = StringBuilder()
          for t in sec.tokens {
            match t {
              Lit(l) => buf.write_string(l)
              General => buf.write_string(general_digits(ax))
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
              At => buf.write_string(general_digits(ax))
              _ => ()
            }
          }
          Some(buf.to_string())
        }
        NumberSection => Some(format_digits(sec.tokens, ax))
        FractionSection => Some(format_fraction(sec.tokens, ax))
        DateSection =>
          format_datetime(sec.tokens, if elapsed { ax } else { x }, locale)
      }
      match body {
        None => Err(sec.color)
        Some(b) =>
          Ok({
            text: if neg && (!(sec.kind is DateSection) || elapsed) {
              "-" + b
            } else {
              b
            },
            color: sec.color,
          })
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
    // `?` の空白の位置に来る区切りも空白にする（`?,?????????` で 1234567 は 4 つの空白と 1,234,567）。
    // 根拠: POI の NumberFormatTests.xlsx を Excel で保存した値。
    if thousands && p > 0 && p % 3 == 0 && ch != "" {
      if ch == " " {
        "  "
      } else {
        ch + ","
      }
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
/// 字句が書式で何文字を占めるか。分数の一部を空白で埋めるときに数える。
fn tok_width(t : Tok) -> Int32 {
  match t {
    Lit(l) => l.length()
    FixedDenom(d) => d.to_string().length()
    _ => 1
  }
}

///|
/// 分数の節の字句に、0 以上の値 x を当てはめる。
/// 根拠: TEXT の文書の例（TEXT(4.34,"# ?/?") は 4 1/3）、数の書式の文書の例（`# ???/???` で 5.25 は 5 1/4）と、
/// Apache POI の NumberFormatTests.xlsx を Excel で保存した値。値から推せない決まりは POI の
/// CellNumberFormatter（同じブックで確かめている）に合わせた。
/// - 分数が 0 で分子に `0` が無ければ、整数部の後ろから分母までを、どこかに `?` があれば空白で埋め、無ければ消す
/// - 整数部が 0 で、分数が 0 なのに整数部が `#` 1 つだけか、分数が 0 でなく整数部に `0` が無ければ、整数部の最後の
///   桁から分子の前までを、整数部か分子に `?` があれば空白で埋め（`#` の桁は何も出さない）、無ければ消す。
///   消さない整数部は 0 も出す
/// - 分母は、桁の数が足りるか `0` を含めば右に寄せ、ほかは左に寄せて `?` を空白にする
/// - 分数が 0 のときの分母は 1（決まった分母ならその数）
/// FIXME: 分母の桁が k 個なら分母が 10^k - 1 以下でいちばん近い分数にし、近さが同じなら分母の小さいほうを
/// 取ることは、文書の例から推した。決まった分母への丸めも Excel で確かめていない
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
  let has = fn(kinds : Array[DigitKind], want : DigitKind) -> Bool {
    kinds
    .iter()
    .any(fn(k) {
      match (k, want) {
        (Zero, Zero) | (Hash, Hash) | (Question, Question) => true
        _ => false
      }
    })
  }
  let improper = int_kinds.length() == 0
  let mut whole = if improper { 0.0 } else { x.floor() }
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
  if !improper && num >= den.to_double() && num > 0.0 {
    whole = whole + 1.0
    num = 0.0
  }
  let den = if num == 0.0 && fixed is None { 1 } else { den }
  let fraction_zero = num == 0.0
  // 字句の位置。整数部の最後の桁、分子の最初の桁、分母の最後の字句。
  let mut last_int = -1
  let mut first_num = -1
  let mut last_den = -1
  for j, t in tokens {
    match t {
      Digit(_) => last_int = j
      Num(_) => if first_num < 0 { first_num = j }
      Denom(_) | FixedDenom(_) => last_den = j
      _ => ()
    }
  }
  // 空白で埋めるか消す字句の範囲 [blank_from, blank_to) と、埋めるか。
  let mut blank_from = -1
  let mut blank_to = -1
  let mut blank_spaces = false
  // 整数部を消すときは、範囲の中の `#` の桁は空白にせず何も出さない（`#\:?/#` で 0.75 は ` 3/4`）。
  let mut blank_hash_empty = false
  let mut int_digits = integer_digits(whole)
  if !improper {
    if fraction_zero && !has(num_kinds, Zero) {
      blank_from = last_int + 1
      blank_to = last_den + 1
      blank_spaces = has(int_kinds, Question) ||
        has(num_kinds, Question) ||
        has(den_kinds, Question)
    } else {
      let int_only_hash = int_kinds.length() == 1 && has(int_kinds, Hash)
      let remove = whole == 0.0 &&
        (
          (fraction_zero && int_only_hash) ||
          (!fraction_zero && !has(int_kinds, Zero))
        )
      if remove {
        int_digits = ""
        blank_from = last_int
        blank_to = first_num
        blank_spaces = has(int_kinds, Question) || has(num_kinds, Question)
        blank_hash_empty = true
      }
    }
  }
  let (int_lead, int_out) = place_right(int_digits, int_kinds, thousands)
  let (num_lead, num_out) = place_right(integer_digits(num), num_kinds, false)
  let den_str = den.to_string()
  let den_out : Array[String] = if den_str.length() >= den_kinds.length() ||
    has(den_kinds, Zero) {
    let (lead, out) = place_right(den_str, den_kinds, false)
    if out.length() > 0 {
      out[0] = lead + out[0]
    }
    out
  } else {
    let cs = den_str.to_array()
    Array::makei(den_kinds.length(), fn(j) {
      if j < cs.length() {
        cs[j].to_string()
      } else {
        pad_of(den_kinds[j])
      }
    })
  }
  let buf = StringBuilder()
  let mut ii = 0
  let mut ni = 0
  let mut di = 0
  for j, t in tokens {
    if j >= blank_from && j < blank_to {
      if blank_spaces {
        buf.write_string(
          if blank_hash_empty && t is Digit(Hash) {
            ""
          } else {
            " ".repeat(tok_width(t))
          },
        )
      }
      match t {
        Digit(_) => ii = ii + 1
        Num(_) => ni = ni + 1
        Denom(_) => di = di + 1
        _ => ()
      }
      continue
    }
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
        if ni == 0 {
          buf.write_string(num_lead)
        }
        buf.write_string(num_out[ni])
        ni = ni + 1
      }
      Slash => buf.write_string("/")
      Denom(_) => {
        buf.write_string(den_out[di])
        di = di + 1
      }
      FixedDenom(d) => buf.write_string(d.to_string())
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
      Exp(_, _) => part = 2
      ThousandsSep => if part == 0 { thousands = true }
      _ => ()
    }
  }
  let has_exp = tokens.iter().any(fn(t) { t is Exp(_, _) })
  // 指数の書式では、`%` と 1,000 で割る `,` は値を変えない（`#%e-#` で 123456.789 は 1%e5）。
  // 根拠: POI の NumberFormatApproxTests.xlsx を Excel で保存した値。
  if !has_exp {
    for t in tokens {
      match t {
        Scale => x = x / 1000.0
        Percent => x = x * 100.0
        _ => ()
      }
    }
  }
  let d = frac_kinds.length()
  let (ds, point) = decimal_digits(x)
  let mut int_str = ""
  let mut frac_str = ""
  let mut exp_val = 0
  if has_exp {
    let n_int = if int_kinds.length() == 0 { 1 } else { int_kinds.length() }
    // 整数部の桁が 2 つ以上なら、指数を桁の数の倍数にする。`0` だけの桁（`0000.0000e-0` で 123456.789 は
    // 0012.3457e4）も同じ。根拠: POI の NumberFormatApproxTests.xlsx を Excel で保存した値。
    let engineering = n_int > 1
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
  // 指数の書式で値が 0 なら、整数部の桁の字句のどれにも 0 を出す（`#,######.####e-#` で 0 は 0,000,000.e0）。
  // 根拠: POI の NumberFormatApproxTests.xlsx を Excel で保存した値。
  let int_digits = if has_exp && ds.length() == 0 {
    "0".repeat(int_kinds.length())
  } else if int_str == "0" {
    ""
  } else {
    int_str
  }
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
  // 指数の符号は `E` の後ろでなく、指数の最初の桁の前に出す（`e+|0|` で e|+5|）。
  let exp_plus = tokens.iter().any(fn(t) { t is Exp(_, true) })
  let exp_sign = if exp_val < 0 { "-" } else if exp_plus { "+" } else { "" }
  let (exp_lead, exp_out) = place_right(
    exp_val.abs().to_string(),
    exp_kinds,
    false,
  )
  let mut ei = 0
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
        } else {
          if ei == 0 {
            buf.write_string(exp_sign + exp_lead)
          }
          buf.write_string(exp_out[ei])
          ei = ei + 1
        }
      Point =>
        if part == 0 {
          if !lead_done {
            buf.write_string(lead)
            lead_done = true
          }
          buf.write_string(".")
          part = 1
        } else if part == 1 {
          // 小数部の 2 つめからの `.` は文字。小数の桁は、全部の `.` の後ろの桁を数えて丸める
          // （pycel の tests/fixtures/text.xlsx で 890123.456789 は `#.###.#.#.#` で 890123.456.7.8.9）
          buf.write_string(".")
        }
      Exp(e, _) => {
        if !lead_done {
          buf.write_string(lead)
          lead_done = true
        }
        part = 2
        // 書かれたとおりの大文字か小文字で出す。
        buf.write_string(e)
        if exp_kinds.length() == 0 {
          buf.write_string(exp_sign + exp_lead)
        }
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
  sign + general_digits(x.abs())
}

///|
/// 0 以上の ax の General の文字。符号は 11 文字に数えない（-1.234567891 は 12 文字で出す）。
/// 根拠: POI の GeneralFormatTests.xlsx を Excel で保存した TEXT の値。
fn general_digits(ax : Double) -> String {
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
  // 11 文字に、小数点と整数部（e < 0 なら "0"）が入る。
  let width = 11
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
  // 経過時間だけの節（年月日を出さない）は長さなので、日付の範囲（9999-12-31）を超えても出す。
  // 根拠: Excel が保存した値。pycel の tests/fixtures/text.xlsx で TEXT(71003160, "[hh]") は 1704075840、
  // 範囲を超えた 2958466 の TEXT(…, "h") は #VALUE!（2026-12-06 に確かめた）。
  let calendar = tokens.iter().any(fn(t) { t is (Year(_) | Month(_) | Day(_)) })
  let any_elapsed = tokens.iter().any(fn(t) { t is Elapsed(_, _) })
  let found = match serial_to_datetime(x, subsecond_digits=digits) {
    Some(dt) => Some(dt)
    None if any_elapsed && !calendar => elapsed_datetime(x, digits)
    None => None
  }
  guard found is Some(dt) else { return None }
  let has_ampm = tokens.iter().any(fn(t) { t is AmPm(_) })
  // `[h]` のある節では、括弧の無い h も経過した時間の数を出す（`[h] h` は 75 75）。分と秒も同じ。
  // 根拠: POI の ElapsedFormatTests.xlsx を Excel で保存した値。
  let has_elapsed = fn(u : ElapsedUnit) -> Bool {
    tokens
    .iter()
    .any(fn(t) {
      match (t, u) {
        (Elapsed(Hours, _), Hours)
        | (Elapsed(Minutes, _), Minutes)
        | (Elapsed(Seconds, _), Seconds) => true
        _ => false
      }
    })
  }
  let total_hours = has_elapsed(Hours)
  let total_minutes = has_elapsed(Minutes)
  let total_seconds = has_elapsed(Seconds)
  let total_secs = dt.serial.to_int64() * 86400L +
    (dt.hour * 3600 + dt.minute * 60 + dt.second).to_int64()
  let zero_pad = fn(n : Int32, w : Int32) -> String {
    n.to_string().pad_start(w, '0')
  }
  let total_pad = fn(n : Int64, w : Int32) -> String {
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
      Hour(k) if total_hours =>
        buf.write_string(total_pad(total_secs / 3600L, k))
      Minute(k) if total_minutes =>
        buf.write_string(total_pad(total_secs / 60L, k))
      Second(k) if total_seconds => buf.write_string(total_pad(total_secs, k))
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
      JaWeekday(k) => {
        let wd = match weekday(dt.serial) {
          Some(w) => w.index()
          None => 0
        }
        let name = ja_weekdays[wd]
        buf.write_string(if k == 3 { name } else { name + "曜日" })
      }
      EraName(k) =>
        match japanese_era(dt.date) {
          Some((era, _)) =>
            buf.write_string(
              match k {
                1 => era.letter
                2 => era.short
                _ => era.name
              },
            )
          None => ()
        }
      EraYear(k, mode) => {
        let japanese = match mode {
          ByLocale => locale.japanese_era()
          Japanese | Gannen => true
          Gregorian => false
        }
        match (japanese, japanese_era(dt.date)) {
          (true, Some((_, 1))) if mode is Gannen => buf.write_string("元")
          (true, Some((_, y))) => buf.write_string(zero_pad(y, k))
          // 明治より前と、日本語でない地域は西暦の 4 桁
          _ => buf.write_string(dt.date.year.to_string())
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
/// 日付の範囲を超えた経過時間の、時刻の部分。date は使わない（年月日を出さない節だけが呼ぶ）。
fn elapsed_datetime(x : Double, digits : Int32) -> DateTime? {
  if x.is_nan() || x.is_inf() || x < 0.0 || x > 1.0e9 {
    return None
  }
  let mut scale = 1L
  for _ in 0..<digits {
    scale = scale * 10L
  }
  let total = (x * 86400.0 * scale.to_double()).round().to_int64()
  let day_units = 86400L * scale
  let rest = total % day_units
  let secs = (rest / scale).to_int()
  Some({
    date: { year: 9999, month: 12, day: 31, },
    serial: (total / day_units).to_int(),
    hour: secs / 3600,
    minute: secs % 3600 / 60,
    second: secs % 60,
    subsecond: (rest % scale).to_int(),
  })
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
      Exp(_, _) => break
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
    scientific: has(fn(t) { t is Exp(_, _) }),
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
