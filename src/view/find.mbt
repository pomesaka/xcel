///|
/// 検索と置換。画面の ⌘F と ⌘H、サーバーの GET /api/find、CLI の xcel find が同じ決まりで探す。
/// 大文字と小文字は ASCII の英字だけを同じに見る（ascii_lower。長さを変えないので、畳んだ文字の位置が元の位置になる）。
/// ワイルドカード（* ? ~）は使わず、打った文字をそのまま探す。

///|
/// 何を探すか。
#derive(Eq, Debug)
pub(all) enum FindIn {
  /// セルに表示される文字（表示の形式を当てた文字）
  Values
  /// 数式バーに出る文字（式は "=" から。文字の先頭の "'" は見ない）
  Formulas
}

///|
#derive(Eq, Debug)
pub(all) struct FindQuery {
  /// 探す文字。空は parse_find_query が断る
  text : String
  look_in : FindIn
  /// 大文字と小文字を区別する
  match_case : Bool
  /// セルの文字の全体が一致するものだけ
  whole_cell : Bool
}

///|
/// 口の引数（q、in=values|formulas、case=1、whole=1）を読む。get は引数の名前から値を返す。
pub fn parse_find_query(get : (String) -> String?) -> Result[FindQuery, String] {
  let text = get("q").unwrap_or("")
  guard text != "" else { return Err("探す文字が空") }
  let look_in = match get("in") {
    None | Some("values") => Values
    Some("formulas") => Formulas
    Some(other) =>
      return Err("in は values か formulas（\{other} は読めない）")
  }
  let flag = fn(key : String) -> Result[Bool, String] {
    match get(key) {
      None | Some("0") | Some("") => Ok(false)
      Some("1") => Ok(true)
      Some(other) => Err("\{key} は 1 か 0（\{other} は読めない）")
    }
  }
  match (flag("case"), flag("whole")) {
    (Ok(match_case), Ok(whole_cell)) =>
      Ok({ text, look_in, match_case, whole_cell, })
    (Err(e), _) | (_, Err(e)) => Err(e)
  }
}

///|
/// 口の引数にする。parse_find_query で読み戻すと同じ条件になる（画面が GET /api/find の URL を作るのに使う）。
pub fn FindQuery::to_params(self : FindQuery) -> Array[(String, String)] {
  let out = [("q", self.text)]
  if self.look_in == Formulas {
    out.push(("in", "formulas"))
  }
  if self.match_case {
    out.push(("case", "1"))
  }
  if self.whole_cell {
    out.push(("whole", "1"))
  }
  out
}

///|
/// s の中で、探す文字が始まる位置（UTF-16 の位置）。重ならないように左から取る。
/// ascii_lower は長さを変えないので、小文字にした文字の位置がそのまま元の位置になる。
fn FindQuery::positions(self : FindQuery, s : String) -> Array[Int32] {
  let (hay, needle) = if self.match_case {
    (s, self.text)
  } else {
    (ascii_lower(s), ascii_lower(self.text))
  }
  if self.whole_cell {
    return if hay == needle { [0] } else { [] }
  }
  let out = []
  let mut from = 0
  while from <= hay.length() - needle.length() {
    match hay.exact_view(start=from).find(needle) {
      Some(i) => {
        out.push(from + i)
        from = from + i + needle.length()
      }
      None => break
    }
  }
  out
}

///|
/// セルの文字 s が条件に合うか。
pub fn FindQuery::matches(self : FindQuery, s : String) -> Bool {
  !self.positions(s).is_empty()
}

///|
/// 数式バーの文字 input の、合う所を全部 replacement に置き換えた文字。合わなければ None。
/// 先頭の "'"（文字として入れた印）は探さず、置き換えた後も残す（数に見える文字が数に変わらないように）。
/// whole_cell では、"'" の後ろの全体を置き換える。
pub fn FindQuery::replace(
  self : FindQuery,
  input : String,
  replacement : String,
) -> String? {
  let (mark, body) = split_quote(input)
  self.replace_text(body, replacement).map(r => mark + r.0)
}

///|
/// 文字 s の、合う所を全部 replacement に置き換えた文字と、置き換えた数。合わなければ None。
/// replace と違い、先頭の "'" も文字の一部として探す（xcel replace がセルの文字の値に当てる）。
pub fn FindQuery::replace_text(
  self : FindQuery,
  s : String,
  replacement : String,
) -> (String, Int32)? {
  let at = self.positions(s)
  guard !at.is_empty() else { return None }
  let buf = StringBuilder()
  let mut prev = 0
  for i in at {
    buf.write_view(s.exact_view(start=prev, end=i))
    buf.write_string(replacement)
    prev = i + self.text.length()
  }
  buf.write_view(s.exact_view(start=prev))
  Some((buf.to_string(), at.length()))
}

///|
fn split_quote(input : String) -> (String, String) {
  match input.strip_prefix("'") {
    Some(rest) => ("'", rest.to_owned())
    None => ("", input)
  }
}

///|
/// 見つかったセル。text は表示の文字、input は数式バーの文字（置換はこれを書き換えて /api/set で送る）。
#derive(Eq, Debug)
pub(all) struct FindHit {
  at : @core.CellRef
  text : String
  input : String
}

///|
pub fn FindHit::to_json(self : FindHit) -> Json {
  {
    "at": Json::string(self.at.to_a1()),
    "row": Json::number(self.at.row.to_double()),
    "col": Json::number(self.at.col.to_double()),
    "text": Json::string(self.text),
    "input": Json::string(self.input),
  }
}

///|
/// シートの中で条件に合うセルを、行の順、行の中は列の順に、limit 個まで返す。
/// 2 つ目は、limit を超えて合うセルがあったか。spilled は、動的配列の式がこぼした先のセル
/// （式を持たず、数式バーは空。サーバーは calc で見る）。
pub fn find_cells(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  q : FindQuery,
  spilled : (@core.CellRef) -> Bool,
  limit : Int32,
) -> (Array[FindHit], Bool) {
  let hits = []
  for pair in sheet.cells() {
    let (at, cell) = pair
    // spilled は calc の配列を回るので、要るセルでだけ呼ぶ（Values ではセルが合ったときだけ）
    let input = () => if spilled(at) { "" } else { input_text(wb, Some(cell)) }
    let text = () => cell_view(wb, sheet, at).map(v => v.text).unwrap_or("")
    let hit = match q.look_in {
      Values => {
        let t = text()
        if q.matches(t) {
          Some({ at, text: t, input: input(), })
        } else {
          None
        }
      }
      Formulas => {
        let i = input()
        if q.matches(split_quote(i).1) {
          Some({ at, text: text(), input: i, })
        } else {
          None
        }
      }
    }
    if hit is Some(h) {
      if hits.length() >= limit {
        return (hits, true)
      }
      hits.push(h)
    }
  }
  (hits, false)
}

///|
/// ASCII の英字だけを小文字にする。ほかの文字は変えず、長さも変えない（String::to_lower は今は同じ動きだが、
/// ASCII の外も変えるようになると、置換の位置がずれるので自分で持つ）。
fn ascii_lower(s : String) -> String {
  let buf = StringBuilder()
  for ch in s {
    buf.write_char(
      if ch >= 'A' && ch <= 'Z' {
        ch.to_ascii_lowercase()
      } else {
        ch
      },
    )
  }
  buf.to_string()
}
