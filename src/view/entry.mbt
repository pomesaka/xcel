///|
/// セルに書く中身。画面のセルと数式バー、CLI の引数に打った文字を parse_entry で読んだもの。
/// サーバー、CLI、画面が同じ形で受け渡す（JSON は Entry::to_json）。
#derive(Eq, Debug)
pub(all) enum Entry {
  /// 先頭の "=" を除いた式の文字。
  Formula(String)
  /// 値。Empty は空のセル。
  Value(@core.Value)
}

///|
/// 打った文字を、書く中身にする。上から順に当てる。
/// 1. 空 → 空のセル
/// 2. "'" で始まる → 残りを文字（Excel と同じく、数や式に見える文字をそのまま入れる書き方）
/// 3. "=" で始まり 2 文字以上 → 式
/// 4. 前後の空白を除いて数に読める（parse_typed_number。桁区切り、%、$、括弧の負の数、指数も） → 数
/// 5. TRUE、FALSE（大文字小文字を問わない） → 真偽
/// 6. エラー値の綴り（#N/A など。大文字小文字を問わない） → エラー値
/// 7. 日付か時刻（@formula.read_datetime_text。DATEVALUE と同じ形で、`2026/1/2`、`1/5`、`1月5日`、`5-Jan`、`9:30`、
///    `2026/1/2 9:30` など。暦に無い日と 1900/3/1 より前は除く） → シリアル値。年を省いた日付は today の年にし、
///    today が None なら読まない（文字になる）。date_system が Date1904 のブックでは、日付を 1904 年基準で返す
/// 8. ほか → 打ったままの文字
/// 打った文字が表す表示の形式は parse_input が返す。
pub fn parse_entry(
  text : String,
  date_system~ : @core.DateSystem = Date1900,
  today~ : Int32? = None,
) -> Entry {
  parse_input(text, date_system~, today~).entry
}

///|
/// 打った文字を読んだもの。num_fmt は、打った形が表す表示の形式（組み込みの番号か書式の文字）。
/// Excel と同じく、書くセルの形式が標準のときだけ、書く側（サーバー）がこの形式を当てる。
#derive(Eq, Debug)
pub(all) struct Input {
  entry : Entry
  /// 日付は 14、時刻の付いた日付は 22。日付か時刻を返す関数を頭に置いた式も同じ（formula_num_fmt）。
  /// 桁区切り、%、$、指数を書いた数は、その形（parse_typed_number）。ほかは None
  num_fmt : @core.NumFmtSpec?
}

///|
/// parse_entry と同じ順に読み、打った形が表す表示の形式も返す。
/// today は 1900 年基準の今日のシリアル値（サーバーの /api/book の today）。年を省いた日付の年にだけ使う。
pub fn parse_input(
  text : String,
  date_system~ : @core.DateSystem = Date1900,
  today~ : Int32? = None,
) -> Input {
  if !text.has_prefix("'") &&
    !text.has_prefix("=") &&
    read_date(text.trim().to_owned(), today) is Some((serial, shape)) {
    let value = match (shape, date_system) {
      (Time(..), _) | (_, Date1900) => serial
      (_, Date1904) => serial - 1462.0
    }
    return {
      entry: Value(Number(value)),
      num_fmt: Some(Builtin(date_fmt(shape))),
    }
  }
  let entry = read_entry(text)
  let num_fmt = match entry {
    Formula(f) => formula_num_fmt(f).map(n => @core.NumFmtSpec::Builtin(n))
    Value(Number(_)) if !text.has_prefix("'") =>
      parse_typed_number(text.trim().to_owned()).bind(n => n.num_fmt)
    _ => None
  }
  { entry, num_fmt, }
}

///|
/// 日付か時刻を返す関数を頭に置いた式（`TODAY()+7` など）の表示の形式。Excel は、形式が標準のセルにこれらの式を
/// 打つと、頭の関数の返す値に合わせて形式を当てる。TODAY と DATE は日付（14）、NOW は日時（22）、TIME は時刻（18）。
/// view は式を読まない（依存は core だけ）ので、最初の `(` の前の名前で見る。
/// FIXME: 当てる関数と番号は実機で確かめていない。EDATE、EOMONTH、WORKDAY などは Excel が形式を当てるか分からないので入れていない。
fn formula_num_fmt(formula : String) -> Int32? {
  guard formula.find("(") is Some(k) else { return None }
  match formula[:k].trim(chars=" ").to_upper() {
    "TODAY" | "DATE" => Some(14)
    "NOW" => Some(22)
    "TIME" => Some(18)
    _ => None
  }
}

///|
/// 日付のほかの読み方（parse_entry の 1〜6 と 8）。
fn read_entry(text : String) -> Entry {
  if text == "" {
    return Value(Empty)
  }
  if text.has_prefix("'") {
    return Value(Text(text.exact_view(start=1).to_owned()))
  }
  if text.has_prefix("=") && text.length() >= 2 {
    return Formula(text.exact_view(start=1).to_owned())
  }
  let t = text.trim().to_owned()
  if parse_typed_number(t) is Some(n) {
    return Value(Number(n.value))
  }
  match t.to_upper() {
    "TRUE" => return Value(Bool(true))
    "FALSE" => return Value(Bool(false))
    _ => ()
  }
  if @core.ErrorValue::from_excel(t.to_upper()) is Some(e) {
    return Value(Error(e))
  }
  Value(Text(text))
}

///|
/// 打った数の値と、打った形が表す表示の形式。
priv struct TypedNumber {
  value : Double
  num_fmt : @core.NumFmtSpec?
}

///|
/// Excel（en-US）が数として受ける打ち方を読む。読めなければ None（文字として入れる）。
/// - 符号は先頭に 1 つまで。括弧で囲めば負の数（`(1,234)`）。括弧の中には符号を書けない
/// - 先頭の `$` は通貨（`$1,234`、`-$5`、`$-5`）。形式は書式の文字 `"$"#,##0`（小数があれば `"$"#,##0.00`）。組み込みの
///   通貨の 5〜8 は、ISO/IEC 29500-1 の numFmt の表に無く（"Ids not specified in the listing, such as 5, 6, 7, and 8, shall
///   follow the number format specified by the formatCode attribute"）、開く Excel のロケールで記号が変わりうるので当てない。
///   FIXME: Excel（en-US）が負の数に当てる形（`$#,##0_);($#,##0)` など）は確かめていない。負の数も同じ文字にしている
/// - 後ろの `%` はパーセント（値は 100 で割る）。組み込みの 9（小数があれば 10）
/// - 桁区切りの `,` は、先頭の組が 1〜3 桁、続く組がちょうど 3 桁。組み込みの 3（小数があれば 4）
/// - 指数（`1e3`）。組み込みの 11（`0.00E+00`）
/// 根拠: Microsoft の文書で確かめたのは、`10%` をパーセントの形式にすること（Microsoft 365 blog の
/// "How to do percentages in Excel"）と、`1e9` を `1.00E+09` の指数にすること（"Stop automatically changing numbers
/// to dates"）だけ（2026-12-06）。組み込みの番号の書式は ISO/IEC 29500-1 の numFmt の表。
/// FIXME: 桁区切り、通貨、括弧の負の数の読み方と、小数の有無で形式の番号を変えること、`$` と `%` を一緒に書けないこと、
/// 後ろのマイナス（`5-`）と位置のずれた桁区切り（`12,34`）を文字にすることは、文書に無く、実機で確かめていない。
/// 通貨の記号は Windows の地域の設定に従うとの報告があり、en-US の `$` だけを読む。
fn parse_typed_number(text : String) -> TypedNumber? {
  let mut s : StringView = text[:]
  let mut negative = false
  if s.has_prefix("(") && s.has_suffix(")") {
    negative = true
    s = s[1:s.length() - 1]
  }
  let mut signed = false
  let take_sign = (v : StringView) => {
    if v.has_prefix("-") || v.has_prefix("+") {
      (Some(v.has_prefix("-")), v[1:])
    } else {
      (None, v)
    }
  }
  let read_sign = () => {
    let (sign, rest) = take_sign(s)
    match sign {
      Some(minus) => {
        if signed || negative {
          return false
        }
        signed = true
        negative = minus
        s = rest
      }
      None => ()
    }
    true
  }
  if !read_sign() {
    return None
  }
  let currency = s.has_prefix("$")
  if currency {
    s = s[1:]
    if !read_sign() {
      return None
    }
  }
  let percent = s.has_suffix("%")
  if percent {
    s = s[:s.length() - 1]
  }
  if currency && percent {
    return None
  }
  guard parse_plain_number(s) is Some((v, grouped, decimals, exponent)) else {
    return None
  }
  if exponent && (grouped || currency || percent) {
    return None
  }
  let v = if percent { v / 100.0 } else { v }
  let num_fmt : @core.NumFmtSpec? = if exponent {
    Some(Builtin(11))
  } else if percent {
    Some(Builtin(if decimals { 10 } else { 9 }))
  } else if currency {
    Some(Code(if decimals { "\"$\"#,##0.00" } else { "\"$\"#,##0" }))
  } else if grouped {
    Some(Builtin(if decimals { 4 } else { 3 }))
  } else {
    None
  }
  Some({ value: if negative { -v } else { v }, num_fmt, })
}

///|
/// 符号の無い 10 進の数（桁区切りの `,` と指数を含んでよい）。戻りは（値、桁区切りを書いたか、小数を書いたか、指数を書いたか）。
/// "inf"、"nan"、"0x10" のような、parse_double が読める数でない綴りは読まない。
fn parse_plain_number(s : StringView) -> (Double, Bool, Bool, Bool)? {
  let cs = s.to_array()
  let mut i = 0
  let digits = StringBuilder()
  // 整数の部分。桁区切りがあれば、先頭の組が 1〜3 桁、続く組がちょうど 3 桁
  let mut group = 0
  let mut grouped = false
  let mut int_digits = 0
  while i < cs.length() && (cs[i] is ('0'..<='9') || cs[i] == ',') {
    if cs[i] == ',' {
      if group == 0 || group > 3 || (grouped && group != 3) {
        return None
      }
      grouped = true
      group = 0
    } else {
      digits.write_char(cs[i])
      group += 1
      int_digits += 1
    }
    i += 1
  }
  if grouped && group != 3 {
    return None
  }
  let mut frac_digits = 0
  if i < cs.length() && cs[i] == '.' {
    digits.write_char('.')
    i += 1
    while i < cs.length() && cs[i] is ('0'..<='9') {
      digits.write_char(cs[i])
      frac_digits += 1
      i += 1
    }
  }
  if int_digits + frac_digits == 0 {
    return None
  }
  let mut exponent = false
  if i < cs.length() && cs[i] is ('e' | 'E') {
    exponent = true
    digits.write_char('e')
    i += 1
    if i < cs.length() && cs[i] is ('+' | '-') {
      digits.write_char(cs[i])
      i += 1
    }
    let start = i
    while i < cs.length() && cs[i] is ('0'..<='9') {
      digits.write_char(cs[i])
      i += 1
    }
    if i == start {
      return None
    }
  }
  if i != cs.length() {
    return None
  }
  let v = @string.parse_double(digits.to_string()) catch { _ => return None }
  if v.is_inf() || v.is_nan() {
    return None
  }
  Some((v, grouped, frac_digits > 0, exponent))
}

///|
/// 打った文字を日付か時刻として読む。1900/3/1（61）より前の日付は読まない。Excel は 1900/2/29 があるものとして
/// 数えるので、その前後で数がずれる。
fn read_date(t : String, today : Int32?) -> (Double, @formula.DateTextShape)? {
  let year = today.bind(d => @core.serial_to_date(d)).map(d => d.year)
  guard @formula.read_datetime_text(t, year~) is Some((serial, shape)) else {
    return None
  }
  guard shape is Time(..) || serial >= 61.0 else { return None }
  // DATEVALUE の読み方は時に上限を置かない（`25:00` も読む）。セルに打った時刻は 0〜23 時だけを読み、ほかは文字にする
  // FIXME: Excel が `25:00` を打ったセルをどう読むかは確かめていない
  if t.split(" ").filter(p => p.contains(":")).collect() is [clock, ..] &&
    clock.split(":").collect() is [h, ..] &&
    (@string.parse_int(h) catch { _ => 0 }) > 23 {
    return None
  }
  Some((serial, shape))
}

///|
/// 打った日付か時刻の形に当てる、組み込みの表示の形式の番号（ISO/IEC 29500-1 の numFmt の表）。
/// 年を省いた日付は 16（d-mmm）。Microsoft の "Stop automatically changing numbers to dates" に
/// 「12/2 changes to 2-Dec」とある（2026-12-06 に確かめた）。年を省いたときに今年になることは、DATEVALUE の文書で確かめた。
/// FIXME: 時刻だけの 18〜21 は、文書で確かめていない。
fn date_fmt(shape : @formula.DateTextShape) -> Int32 {
  match shape {
    Date => 14
    DateNoYear => 16
    DateTime => 22
    Time(seconds=false, ampm=false) => 20
    Time(seconds=true, ampm=false) => 21
    Time(seconds=false, ampm=true) => 18
    Time(seconds=true, ampm=true) => 19
  }
}

///|
/// セルの中身。式があれば式、無ければ値。セルが無ければ空。
pub fn entry_of_cell(cell : @core.Cell?) -> Entry {
  match cell {
    Some({ formula: Some(f), .. }) => Formula(@formula.display_formula(f.text))
    Some(c) => Value(c.value)
    None => Value(Empty)
  }
}

///|
/// セルの中身を、数式バーに出す文字にする。parse_entry に渡すと同じ中身に戻る。
/// - 式は "=" を付ける。日付の書式の数は yyyy/mm/dd（時刻があれば hh:mm:ss も）、ほかの数は元の数に戻る最短の 10 進
/// - 文字のうち、parse_entry が文字以外に読むもの（"12"、"=x"、"TRUE"、"'a" など）は、先頭に "'" を付ける
pub fn input_text(wb : @core.Workbook, cell : @core.Cell?) -> String {
  match entry_of_cell(cell) {
    Formula(f) => "=" + f
    Value(Empty) => ""
    Value(Number(x)) => {
      let style = match cell {
        Some(c) => c.style
        None => 0
      }
      match wb.styles.num_fmt_of(style) {
        Ok(nf) if nf.temporal() is Some(DateValue) =>
          match date_input(wb.to_1900_serial(x)) {
            Some(s) => s
            None => number_input(x)
          }
        Ok(nf) if nf.temporal() is Some(TimeOfDay) =>
          match time_input(x) {
            Some(s) => s
            None => number_input(x)
          }
        _ => number_input(x)
      }
    }
    Value(Text(s)) =>
      // 年を省いた日付（`1/5`）も、今日を渡して打ち直せば日付になるので、どの年でも読める形にして確かめる
      if parse_entry(s, date_system=wb.date_system(), today=Some(46000))
        is Value(Text(back)) &&
        back == s {
        s
      } else {
        "'" + s
      }
    Value(Bool(b)) => if b { "TRUE" } else { "FALSE" }
    Value(Error(e)) => e.to_excel()
  }
}

///|
/// 元の数に戻る最短の 10 進。
fn number_input(x : Double) -> String {
  x.to_string()
}

///|
/// 0 以上 1 未満の数（1 日に対する割合）を h:mm:ss にする。秒より細かい時刻を持つ値と、範囲の外は None。
fn time_input(x : Double) -> String? {
  if x < 0.0 || x >= 1.0 {
    return None
  }
  let secs = x * 86400.0
  let whole = secs.round()
  if (secs - whole).abs() > 1.0e-6 || whole >= 86400.0 {
    return None
  }
  let total = whole.to_int()
  let pad = fn(n : Int32) {
    if n < 10 {
      "0" + n.to_string()
    } else {
      n.to_string()
    }
  }
  "\{total / 3600}:\{pad(total / 60 % 60)}:\{pad(total % 60)}" |> Some
}

///|
/// 1900 年基準のシリアル値を yyyy/mm/dd か yyyy/mm/dd hh:mm:ss にする。秒より細かい時刻を持つ値は None（日付で書くと値が変わる）。
fn date_input(serial : Double) -> String? {
  // parse_entry は 1900/3/1（61）より前を日付と読まないので、それより前は数のまま出す
  if serial < 61.0 {
    return None
  }
  let mut day = serial.floor()
  let secs = (serial - day) * 86400.0
  let mut whole = secs.round()
  if (secs - whole).abs() > 1.0e-6 {
    return None
  }
  // 丸めで 24:00:00 になったら翌日の 0 時にする
  if whole >= 86400.0 {
    day = day + 1.0
    whole = 0.0
  }
  guard @core.serial_to_date(day.to_int()) is Some(d) else { return None }
  let pad = fn(n : Int32, w : Int32) -> String {
    let s = n.to_string()
    "0".repeat(@cmp.maximum(0, w - s.length())) + s
  }
  let date = "\{pad(d.year, 4)}/\{pad(d.month, 2)}/\{pad(d.day, 2)}"
  let total = whole.to_int()
  if total == 0 {
    return Some(date)
  }
  Some(
    date +
    " \{pad(total / 3600, 2)}:\{pad(total / 60 % 60, 2)}:\{pad(total % 60, 2)}",
  )
}

///|
/// {"formula": "A1+1"} | {"value": 数 | 文字 | 真偽 | null} | {"error": "#N/A"}。= で始まる式の本文は "=" + 本文で出す。
pub fn Entry::to_json(self : Entry) -> Json {
  match self {
    // entry_of_json の逆にする。entry_of_json は先頭の = を 1 つ外すので、= で始まる式の本文（打った ==A1 の =A1）には
    // = を足して送り、読む側が断れるようにする。ふつうの式は = を付けない（返事と CLI の出力の形を変えない）
    Formula(f) if f.has_prefix("=") => { "formula": Json::string("=" + f) }
    Formula(f) => { "formula": Json::string(f) }
    Value(Empty) => { "value": Json::null() }
    Value(Number(x)) => { "value": Json::number(x) }
    Value(Text(s)) => { "value": Json::string(s) }
    Value(Bool(b)) => { "value": Json::boolean(b) }
    Value(Error(e)) => { "error": Json::string(e.to_excel()) }
  }
}

///|
/// Entry::to_json の形を読む。式の先頭の "=" は 1 つまで付いていてもよい。"==A1" のように 2 つ付いた式は、Excel が打った式を
/// 誤りにするのと同じく断る（1 つずつ外すと、本文を何度読んだかで書く式が変わる）。
pub fn entry_of_json(j : Json) -> Result[Entry, String] {
  match j {
    Object(o) =>
      match (o.get("formula"), o.get("value"), o.get("error")) {
        (Some(String(f)), None, None) => {
          let body = if f.has_prefix("=") {
            f.exact_view(start=1).to_owned()
          } else {
            f
          }
          if body.trim() == "" {
            Err("formula が空")
          } else if body.trim_start().has_prefix("=") {
            // @formula.parse は空白の後の = をもう 1 つ外すので、"= =A1" も同じく断る
            Err("式の先頭の = は 1 つまで: " + f)
          } else {
            Ok(Formula(body))
          }
        }
        (None, Some(v), None) =>
          match v {
            Null => Ok(Value(Empty))
            Number(x, ..) => Ok(Value(Number(x)))
            String(s) => Ok(Value(Text(s)))
            True => Ok(Value(Bool(true)))
            False => Ok(Value(Bool(false)))
            _ => Err("value は数、文字、真偽、null のどれか")
          }
        (None, None, Some(String(e))) =>
          match @core.ErrorValue::from_excel(e) {
            Some(ev) => Ok(Value(Error(ev)))
            None => Err("error はエラー値の綴り（#N/A など）: " + e)
          }
        _ => Err("formula、value、error のどれか 1 つだけを書く")
      }
    _ =>
      Err(
        "中身は {\"formula\": …}、{\"value\": …}、{\"error\": …} のどれか",
      )
  }
}
