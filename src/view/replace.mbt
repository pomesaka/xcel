///|
/// xcel replace（POST /api/replace）。範囲の中の文字の値のセルで、探す語を置き換える語にする。
/// 一致は文字のそのまま（正規表現もワイルドカードも無し）で、大文字と小文字、全角と半角を区別する（FindQuery の match_case）。
/// 式のセル、こぼれた先のセル、文字でない値のセルは書き換えず、当たったものを kept に理由と一緒に入れる。
/// 式の中の文字を置き換えると、参照やシートの名前まで変わるため。

///|
/// 当たったが置き換えないセルの理由。JSON の why は "formula"、"spilled"、"in_array"、"in_merge"、"not_text"。
/// 綴りは、set の skipped の why（CellSkip。"changed"、"merged"、"array"、"invalid"）と重ねない。返事の skipped に
/// 両方を並べ、ReplaceReply::of_json が why で分けるため（replace_test.mbt が重ならないことを確かめる）。
#derive(Eq, Debug)
pub(all) enum KeepReason {
  /// 式のセル。式の文字か、値の表示の文字に当たった
  Formula
  /// 動的配列の式がこぼした先のセル。値は持ち主の式が決める
  Spilled
  /// 配列数式の範囲の、左上でないセル。値は持ち主の式が決め、set も書かない（Excel と同じ）
  InArray
  /// 結合の左上でないセル。set は空でない値を書かない
  InMerge
  /// 数、真偽、エラーのセル。数式バーの文字か表示の文字に当たった
  NotText
}

///|
fn KeepReason::name(self : KeepReason) -> String {
  match self {
    Formula => "formula"
    Spilled => "spilled"
    InArray => "in_array"
    InMerge => "in_merge"
    NotText => "not_text"
  }
}

///|
/// 全部の理由。綴りを照らすテストが使う。
pub let keep_reasons : ReadOnlyArray[KeepReason] = [
  Formula,
  Spilled,
  InArray,
  InMerge,
  NotText,
]

///|
/// JSON の why の綴り。
pub fn KeepReason::to_name(self : KeepReason) -> String {
  self.name()
}

///|
fn KeepReason::parse(s : String) -> KeepReason? {
  keep_reasons.iter().find_first(r => r.name() == s)
}

///|
/// 当たったが置き換えないセル。now はそのセルの今の中身。`{"at", "why", "now"}`
#derive(Eq, Debug)
pub(all) struct ReplaceKept {
  at : @core.CellRef
  why : KeepReason
  now : Entry
}

///|
pub fn ReplaceKept::to_json(self : ReplaceKept) -> Json {
  {
    "at": Json::string(self.at.to_a1()),
    "why": Json::string(self.why.name()),
    "now": self.now.to_json(),
  }
}

///|
/// 置き換えるセル。before と after はセルの文字の値で、count は置き換えた所の数。after が空ならセルを空にする。
/// `{"at", "before", "after", "count"}`
#derive(Eq, Debug)
pub(all) struct Replaced {
  at : @core.CellRef
  before : String
  after : String
  count : Int32
}

///|
pub fn Replaced::to_json(self : Replaced) -> Json {
  {
    "at": Json::string(self.at.to_a1()),
    "before": Json::string(self.before),
    "after": Json::string(self.after),
    "count": Json::number(self.count.to_double()),
  }
}

///|
fn Replaced::of_json(j : Json) -> Result[Replaced, String] {
  guard j is Object(o) &&
    o.get("at") is Some(String(a)) &&
    @core.CellRef::parse(a) is Some(at) &&
    o.get("before") is Some(String(before)) &&
    o.get("after") is Some(String(after)) &&
    o.get("count") is Some(Number(n, ..)) else {
    return Err("replaced の項目を読めない")
  }
  Ok({ at, before, after, count: n.to_int(), })
}

///|
/// 書く中身。置き換えた後の文字が数や日付に読めても、文字のまま書く（parse_input を通さない）。文の一部を直すつもりで、
/// セルの型が変わると、文字と比べる式や表示の形式が知らないうちに変わるため。空になったら空のセルにする。
pub fn Replaced::write(self : Replaced) -> CellWrite {
  {
    at: self.at,
    entry: if self.after == "" {
      Value(Empty)
    } else {
      Value(Text(self.after))
    },
    // 計画を作った時点の中身。ほかの書き手が間に書いたら、set と同じく changed で書かない
    expect: Some(Value(Text(self.before))),
    style: None,
    kind: None,
  }
}

///|
/// 置き換えの計画。edits と kept は行の順、行の中は列の順。
#derive(Eq, Debug)
pub(all) struct ReplacePlan {
  edits : Array[Replaced]
  kept : Array[ReplaceKept]
}

///|
/// シート sheet の範囲 range で、find を replacement に置き換える計画。spilled は、動的配列の式がこぼした先のセルか
/// （サーバーは calc で見る）。find が空でないことと find と replacement が違うことは、parse_replace_body が確かめる。
pub fn replace_plan(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  range : @core.Range,
  find : String,
  replacement : String,
  spilled : (@core.CellRef) -> Bool,
) -> ReplacePlan {
  let q : FindQuery = {
    text: find,
    look_in: Values,
    match_case: true,
    whole_cell: false,
  }
  let shown = (at : @core.CellRef) => {
    cell_view(wb, sheet, at).map(v => v.text).unwrap_or("")
  }
  // 配列数式の範囲（持ち主のセル, 範囲）。持ち主は置き換える範囲の外にもありうるので、シートの全部から集める
  let arrays : Array[(@core.CellRef, @core.Range)] = []
  for pair in sheet.cells() {
    if pair.1.formula is Some({ kind: Array(r), .. }) {
      arrays.push((pair.0, r))
    }
  }
  let edits : Array[Replaced] = []
  let kept : Array[ReplaceKept] = []
  for pair in sheet.cells_within(range) {
    let (at, cell) = pair
    let now = entry_of_cell(Some(cell))
    let keep = (why : KeepReason) => kept.push({ at, why, now, })
    // 持ち主の式が値を決めるセル。表示の文字で当たれば理由と一緒に残す
    let owned = if spilled(at) {
      Some(Spilled)
    } else if arrays.iter().any(a => a.0 != at && a.1.contains(at)) {
      Some(InArray)
    } else {
      None
    }
    if owned is Some(why) {
      if q.matches(shown(at)) {
        keep(why)
      }
      continue
    }
    match now {
      Value(Empty) => ()
      Value(Text(s)) =>
        if q.replace_text(s, replacement) is Some((after, count)) {
          // 結合の左上でないセルは set が書かないので、計画の段で残す（dry_run と当てたときの答えを揃える）
          match sheet.merge_at(at) {
            Some(m) if m.start != at => keep(InMerge)
            _ => edits.push({ at, before: s, after, count, })
          }
        }
      Formula(f) =>
        if q.matches("=" + f) || q.matches(shown(at)) {
          keep(Formula)
        }
      Value(Number(_) | Bool(_) | Error(_)) =>
        if q.matches(input_text(wb, Some(cell))) || q.matches(shown(at)) {
          keep(NotText)
        }
    }
  }
  { edits, kept, }
}

///|
/// POST /api/replace の本文。`{"sheet", "range", "find", "replacement", "dry_run"?, "base"?}`。
#derive(Eq, Debug)
pub(all) struct ReplaceBody {
  sheet : String
  range : @core.Range
  find : String
  replacement : String
  dry_run : Bool
  base : Int32?
}

///|
/// 探す語と置き換える語の誤り。探す語が空か、置き換える語と同じなら断る（同じなら書くものが無いのに当たったように見えるため）。
/// parse_replace_body と、サーバーにつなぐ前に断る CLI が通す。
pub fn replace_terms_error(find : String, replacement : String) -> String? {
  if find == "" {
    Some("探す語が空")
  } else if find == replacement {
    Some("探す語と置き換える語が同じ")
  } else {
    None
  }
}

///|
/// 本文を読む。語の誤りは replace_terms_error で断る。
pub fn parse_replace_body(j : Json) -> Result[ReplaceBody, String] {
  guard j is Object(o) else {
    return Err("本文は JSON のオブジェクトで書く")
  }
  guard o.get("sheet") is Some(String(sheet)) else {
    return Err("sheet にシートの名前を書く")
  }
  let range = match o.get("range") {
    Some(String(a1)) =>
      match @core.Range::parse(a1) {
        Some(r) => r
        None => return Err("range が読めない: \{a1}")
      }
    _ => return Err("range に置き換える範囲（A1:H20）を書く")
  }
  guard o.get("find") is Some(String(find)) else {
    return Err("find に探す語を書く")
  }
  guard o.get("replacement") is Some(String(replacement)) else {
    return Err(
      "replacement に置き換える語を書く（消すなら \"\"）",
    )
  }
  if replace_terms_error(find, replacement) is Some(m) {
    return Err(m)
  }
  let dry_run = match o.get("dry_run") {
    None | Some(Null) | Some(False) => false
    Some(True) => true
    Some(_) => return Err("dry_run は真偽")
  }
  let base = match o.get("base") {
    None | Some(Null) => None
    Some(_) =>
      match int_field(o, "base") {
        Some(b) => Some(b)
        None =>
          return Err("base に読んだ版（0 以上の整数）を書く")
      }
  }
  Ok({ sheet, range, find, replacement, dry_run, base, })
}

///|
/// parse_replace_body の逆。CLI が本文を組むのに使う。
pub fn ReplaceBody::to_json(self : ReplaceBody) -> Json {
  let o : Map[String, Json] = {
    "sheet": Json::string(self.sheet),
    "range": Json::string(self.range.to_a1()),
    "find": Json::string(self.find),
    "replacement": Json::string(self.replacement),
    "dry_run": Json::boolean(self.dry_run),
  }
  if self.base is Some(b) {
    o["base"] = Json::number(b.to_double())
  }
  Json::object(o)
}

///|
/// POST /api/replace の返事（event: replace の data も同じ形）。set は POST /api/set と同じ返事で、書いたセル、書けなかった
/// セル、値の変わった下流を持つ（dry_run と、書くセルが無いときは空）。replaced は置き換えたセル（dry_run なら置き換える予定）、
/// kept は当たったが置き換えないセル。
/// JSON は set の欄に `dry_run`、`matched`、`replacements`、`replaced` を足し、`skipped` に kept と set の skipped を
/// この順に並べる（why で見分ける）。
#derive(Eq, Debug)
pub(all) struct ReplaceReply {
  set : SetReply
  dry_run : Bool
  replaced : Array[Replaced]
  kept : Array[ReplaceKept]
}

///|
/// 探す語を含んだセルの数。置き換えたセル、kept、set が書けなかったセルを数える。
pub fn ReplaceReply::matched(self : ReplaceReply) -> Int32 {
  self.replaced.length() + self.kept.length() + self.set.skipped.length()
}

///|
/// 置き換えた所の数の合計。
pub fn ReplaceReply::replacements(self : ReplaceReply) -> Int32 {
  self.replaced.fold(init=0, (n, r) => n + r.count)
}

///|
pub fn ReplaceReply::to_json(self : ReplaceReply) -> Json {
  let o = match self.set.to_json() {
    Object(o) => o.copy()
    _ => Map([])
  }
  o["dry_run"] = Json::boolean(self.dry_run)
  o["matched"] = Json::number(self.matched().to_double())
  o["replacements"] = Json::number(self.replacements().to_double())
  o["replaced"] = Json::array(self.replaced.map(r => r.to_json()))
  o["skipped"] = Json::array(
    [
      ..self.kept.map(k => k.to_json()),
      ..self.set.skipped.map(k => k.to_json()),
    ],
  )
  Json::object(o)
}

///|
pub fn ReplaceReply::of_json(j : Json) -> Result[ReplaceReply, String] {
  guard j is Object(o) else {
    return Err("返事がオブジェクトでない")
  }
  let dry_run = match o.get("dry_run") {
    Some(True) => true
    Some(False) => false
    _ => return Err("dry_run が真偽でない")
  }
  let replaced = match required_list(o, "replaced", Replaced::of_json) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  // skipped を kept と set の skipped に分ける
  let kept : Array[ReplaceKept] = []
  let set_skipped = []
  match o.get("skipped") {
    Some(Array(list)) =>
      for k in list {
        match k {
          Object({ "why": String(w), .. } as ko) if KeepReason::parse(w)
            is Some(why) => {
            guard ko.get("at") is Some(String(a)) &&
              @core.CellRef::parse(a) is Some(at) &&
              ko.get("now") is Some(n) &&
              entry_of_json(n) is Ok(now) else {
              return Err("skipped の項目を読めない")
            }
            kept.push({ at, why, now, })
          }
          _ => set_skipped.push(k)
        }
      }
    _ => return Err("skipped が並びでない")
  }
  let rest = o.copy()
  rest["skipped"] = Json::array(set_skipped)
  let set = match SetReply::of_json(Json::object(rest)) {
    Ok(s) => s
    Err(m) => return Err(m)
  }
  Ok({ set, dry_run, replaced, kept, })
}
