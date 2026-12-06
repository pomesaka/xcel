///|
/// Claude の返事の文の中の番地（`G41`、`B2:C4`、`Sheet!A1:B2`、`'見積 1'!A1`）を拾い、押すとそのセルへ移る片にする。
/// 番地は Excel の A1 の形で、列は英大文字 1〜3 字（`$` を付けてよい）。前後が英数字のもの（`ISO9001A` の中など）は拾わない。
/// シート名の付いた番地は、ブックにあるシートの名前（大文字小文字を区別しない）のときだけ拾う。シート名の無い番地は、
/// コメントのシートの番地とし（Claude はコメントの範囲のシートについて答える）、そのシートの使っている範囲の内に
/// あるものだけを拾う。
/// WHY 範囲の内だけ: 「Q3」「ISO9001」のように番地の形をした語を拾うと、押しても何も無い所へ移る

///|
/// 返事の文の 1 片。
// derive はテストの assert_eq だけが使う
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum TextPart {
  Plain(String)
  /// 番地。text は文に書かれたまま、go は押すと移る行き先（`#` を除いた link_target の形 `'シート'!範囲`）
  Ref(text~ : String, go~ : String)
}

///|
/// 文 text を、番地とほかの文の片に分ける。sheet はコメントのシート、names はブックのシートの名前、used は sheet の
/// 使っている範囲（セルが無いか、まだ分からなければ None。シート名の無い番地を拾わない）。
fn text_parts(
  text : String,
  sheet : String,
  names : Array[String],
  used : @core.Range?,
) -> Array[TextPart] {
  let cs = text.to_array()
  let n = cs.length()
  let parts : Array[TextPart] = []
  let piece = (a : Int32, b : Int32) => String::from_array(cs[a:b].to_owned())
  let mut plain = 0
  let mut i = 0
  while i < n {
    let found = if cs[i] == '!' {
      // シート名の付いた番地。! の前がブックのシートの名前で、後ろが番地
      match (sheet_before(cs, i, names), cells_at(cs, i + 1)) {
        (Some((start, name)), Some((end, range))) if start >= plain =>
          Some((start, end, name, range))
        _ => None
      }
    } else if i == 0 || !(is_word(cs[i - 1]) || cs[i - 1] == '!') {
      match (cells_at(cs, i), used) {
        (Some((end, range)), Some(u)) if u.contains(range.start) &&
          u.contains(range.end) => Some((i, end, sheet, range))
        _ => None
      }
    } else {
      None
    }
    match found {
      Some((start, end, name, range)) => {
        if start > plain {
          parts.push(Plain(piece(plain, start)))
        }
        parts.push(Ref(text=piece(start, end), go=sheet_ref(name, range)))
        plain = end
        i = end
      }
      None => i += 1
    }
  }
  if plain < n {
    parts.push(Plain(piece(plain, n)))
  }
  parts
}

///|
/// 英数字、`_`、`$`。番地の前後にあれば、番地でなく長い語の一部とみなす。
fn is_word(c : Char) -> Bool {
  c.is_ascii_alphabetic() || c.is_ascii_digit() || c == '_' || c == '$'
}

///|
/// cs の i から始まる番地（`A1`、`$A$1`、`A1:B2`）の終わり（含まない）と範囲。後ろが英数字か `!`、`(` なら None。
fn cells_at(cs : Array[Char], i : Int32) -> (Int32, @core.Range)? {
  guard cell_end(cs, i) is Some(e1) else { return None }
  let end = match (cs.get(e1), cell_end(cs, e1 + 1)) {
    (Some(':'), Some(e2)) => e2
    _ => e1
  }
  if cs.get(end) is Some(c) && (is_word(c) || c == '!' || c == '(') {
    return None
  }
  let a1 = String::from_array(cs[i:end].to_owned()).replace_all(old="$", new="")
  @core.Range::parse(a1).map(r => (end, r))
}

///|
/// cs の i から始まる 1 つのセルの番地（`$`、英大文字 1〜3 字、`$`、数字 1〜7 字）の終わり（含まない）。
fn cell_end(cs : Array[Char], i : Int32) -> Int32? {
  let n = cs.length()
  let mut k = i
  if k < n && cs[k] == '$' {
    k += 1
  }
  let letters = k
  while k < n && k - letters < 3 && cs[k] >= 'A' && cs[k] <= 'Z' {
    k += 1
  }
  if k == letters {
    return None
  }
  if k < n && cs[k] == '$' {
    k += 1
  }
  let digits = k
  while k < n && k - digits < 7 && cs[k].is_ascii_digit() {
    k += 1
  }
  if k == digits {
    None
  } else {
    Some(k)
  }
}

///|
/// cs の bang（`!`）の直前に書かれたシートの名前（`'…'` で囲んでも、囲まなくてもよい）の始まりと、ブックでの名前。
/// 名前の前が英数字なら、長い語の一部なので None。いくつも当たれば、長く書かれたもの。
fn sheet_before(
  cs : Array[Char],
  bang : Int32,
  names : Array[String],
) -> (Int32, String)? {
  let mut best : (Int32, String)? = None
  for name in names {
    let quoted = "'" + name.replace_all(old="'", new="''") + "'"
    for written in [quoted, name] {
      let w = written.to_lower().to_array()
      let start = bang - w.length()
      if start < 0 ||
        (start > 0 && is_word(cs[start - 1])) ||
        String::from_array(cs[start:bang].to_owned()).to_lower() !=
        String::from_array(w) {
        continue
      }
      match best {
        Some((s, _)) if s <= start => ()
        _ => best = Some((start, name))
      }
    }
  }
  best
}

///|
/// シート name の範囲 range の、link_target の形（`#` を除く）。
fn sheet_ref(name : String, range : @core.Range) -> String {
  "'" + name.replace_all(old="'", new="''") + "'!" + range.to_a1()
}

///|
/// 片の JSON（パネルの描画が読む）。番地は {"text", "go"}、ほかは {"text"}。
fn TextPart::to_json(self : TextPart) -> Json {
  match self {
    Plain(t) => { "text": Json::string(t) }
    Ref(text~, go~) => { "text": Json::string(text), "go": Json::string(go) }
  }
}
