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
/// 4. 前後の空白を除いて数に読める → 数
/// 5. TRUE、FALSE（大文字小文字を問わない） → 真偽
/// 6. エラー値の綴り（#N/A など。大文字小文字を問わない） → エラー値
/// 7. yyyy/m/d か yyyy-m-d（暦に無い日は除く）、後ろに h:mm か h:mm:ss が付いてもよい → 日付のシリアル値。
///    date_system が Date1904 のブックでは 1904 年基準で返す
/// 8. ほか → 打ったままの文字
/// 打った文字が表す表示の形式は parse_input が返す。
pub fn parse_entry(
  text : String,
  date_system~ : @core.DateSystem = Date1900,
) -> Entry {
  parse_input(text, date_system~).entry
}

///|
/// 打った文字を読んだもの。num_fmt は、打った形が表す表示の形式（組み込みの番号）。
/// Excel と同じく、書くセルの形式が標準のときだけ、書く側（サーバー）がこの形式を当てる。
#derive(Eq, Debug)
pub(all) struct Input {
  entry : Entry
  /// 日付は 14、時刻の付いた日付は 22。日付か時刻を返す関数を頭に置いた式も同じ（formula_num_fmt）。ほかは None
  num_fmt : Int32?
}

///|
/// parse_entry と同じ順に読み、打った形が表す表示の形式も返す。
pub fn parse_input(
  text : String,
  date_system~ : @core.DateSystem = Date1900,
) -> Input {
  let t = text.trim().to_owned()
  if parse_date(t) is Some(serial) &&
    !text.has_prefix("'") &&
    !text.has_prefix("=") {
    return {
      entry: Value(
        Number(
          match date_system {
            Date1900 => serial
            Date1904 => serial - 1462.0
          },
        ),
      ),
      // 時刻を書いたら（0:00 でも）日時の形式
      num_fmt: Some(if t.contains(" ") { 22 } else { 14 }),
    }
  }
  let entry = read_entry(text)
  let num_fmt = match entry {
    Formula(f) => formula_num_fmt(f)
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
  if parse_number(t) is Some(n) {
    return Value(Number(n))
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
/// 10 進の数だけを読む。"inf"、"nan"、"0x10" のような、parse_double が読める数でない綴りは読まない。
fn parse_number(t : String) -> Double? {
  let mut digits = 0
  for c in t {
    match c {
      '0'..<='9' => digits += 1
      '+' | '-' | '.' | 'e' | 'E' => ()
      _ => return None
    }
  }
  if digits == 0 {
    return None
  }
  Some(@string.parse_double(t)) catch {
    _ => None
  }
}

///|
/// yyyy/m/d か yyyy-m-d と、任意の h:mm か h:mm:ss を、1900 年基準のシリアル値にする。
fn parse_date(t : String) -> Double? {
  let (day_part, time_part) = match t.find(" ") {
    Some(i) =>
      (t.exact_view(end=i).to_owned(), Some(t.exact_view(start=i + 1).trim()))
    None => (t, None)
  }
  let sep = if day_part.contains("/") { "/" } else { "-" }
  let ymd = day_part.split(sep).map(fn(s) { small_int(s.to_owned()) }).collect()
  guard ymd is [Some(y), Some(m), Some(d)] && y >= 1900 else { return None }
  // 1900/3/1（61）より前は読まない。Excel は 1900/2/29 があるものとして数えるので、その前後で数がずれる
  guard @core.date_to_serial(y, m, d) is Some(serial) && serial >= 61 else {
    return None
  }
  // date_to_serial は 2 月 30 日を 3 月へ繰り越すので、戻して同じ日かを見る
  guard @core.serial_to_date(serial) is Some(back) &&
    back.year == y &&
    back.month == m &&
    back.day == d else {
    return None
  }
  let frac = match time_part {
    None => 0.0
    Some(tp) => {
      let hms = tp.split(":").map(fn(s) { small_int(s.to_owned()) }).collect()
      let (h, mi, s) = match hms {
        [Some(h), Some(mi)] => (h, mi, 0)
        [Some(h), Some(mi), Some(s)] => (h, mi, s)
        _ => return None
      }
      if h > 23 || mi > 59 || s > 59 {
        return None
      }
      (h * 3600 + mi * 60 + s).to_double() / 86400.0
    }
  }
  Some(serial.to_double() + frac)
}

///|
/// 1〜4 桁の 10 進の数字だけからなる文字を読む。
fn small_int(s : String) -> Int32? {
  if s.length() == 0 || s.length() > 4 {
    return None
  }
  let mut n = 0
  for c in s {
    guard c is ('0'..<='9') else { return None }
    n = n * 10 + (c.to_int() - '0'.to_int())
  }
  Some(n)
}

///|
/// セルの中身。式があれば式、無ければ値。セルが無ければ空。
pub fn entry_of_cell(cell : @core.Cell?) -> Entry {
  match cell {
    Some({ formula: Some(f), .. }) => Formula(display_formula(f.text))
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
        _ => number_input(x)
      }
    }
    Value(Text(s)) =>
      if parse_entry(s, date_system=wb.date_system()) is Value(Text(back)) &&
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
/// {"formula": "A1+1"} | {"value": 数 | 文字 | 真偽 | null} | {"error": "#N/A"}
pub fn Entry::to_json(self : Entry) -> Json {
  match self {
    Formula(f) => { "formula": Json::string(f) }
    Value(Empty) => { "value": Json::null() }
    Value(Number(x)) => { "value": Json::number(x) }
    Value(Text(s)) => { "value": Json::string(s) }
    Value(Bool(b)) => { "value": Json::boolean(b) }
    Value(Error(e)) => { "error": Json::string(e.to_excel()) }
  }
}

///|
/// Entry::to_json の形を読む。式の先頭の "=" は付いていてもよい。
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
