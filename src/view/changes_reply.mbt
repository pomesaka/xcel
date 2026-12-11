///|
/// GET /api/changes と /api/agent-changes（と、それぞれの clear）の返事。サーバーが組んで to_json で書き、画面は of_json で読む。
/// CLI の `xcel changes` は返事をそのまま出す（形は docs/agent-guide.md の「人が画面で変えたこと」）。
/// `{"version", "saved_version", "changes": [ChangedCell], "removed": [RemovedBand]}`。
#derive(Eq, Debug)
pub(all) struct ChangesReply {
  version : Int32
  /// 最後に保存した版。エージェントが保存の要否を version と比べて決める
  saved_version : Int32
  /// シートの並び、行、列の順
  changes : Array[ChangedCell]
  /// 消した順
  removed : Array[RemovedBand]
}

///|
/// 記録を消してから変わったセル 1 つ。
/// `{"sheet", "at", "before", "before_kind"?, "after", "text", "before_text", "after_text", "version", "op", "styled"}`。
#derive(Eq, Debug)
pub(all) struct ChangedCell {
  sheet : String
  at : @core.CellRef
  /// 記録を消してから初めて書く直前の中身（式は種類つき。JSON は before と before_kind）
  before : RecordedEntry
  /// 今の中身
  after : Entry
  /// 今のセルの表示の文字（式なら計算の結果）
  text : String
  /// before と after を、セルの今の表示の形式で見せる文字
  before_text : String
  after_text : String
  /// そのセルを最後に書いた書き込みが上げた後の版。同じ版のセルは 1 回の書き込みで変わった
  version : Int32
  /// JSON は op と styled
  op : WriteOp
}

///|
/// 消した帯の番地（消した時点のもの）と、詰めた向き。JSON は range と shift で、行は "7:8" と "up"、列は "B:C" と "left"、
/// セルは "B2:C4" と "up" か "left"。行と列の丸ごとは向きが決まるので、向きを持つのはセルだけ。
#derive(Eq, Debug)
pub(all) enum RemovedSpan {
  /// 行の first から last（0 から、両端を含む）
  Rows(first~ : Int32, last~ : Int32)
  /// 列の first から last（0 から、両端を含む）
  Cols(first~ : Int32, last~ : Int32)
  /// セルの範囲と、詰めた向き
  Cells(@core.Range, RemovedShift)
}

///|
/// セルの削除で詰めた向き。@core.CellShift のうち削除の向きだけで、挿入の向き（下、右）は持てない。
#derive(Eq, Debug)
pub(all) enum RemovedShift {
  /// 上へ詰めた（shift は "up"）
  Upward
  /// 左へ詰めた（shift は "left"）
  Leftward
}

///|
/// 人が消した行、列、セルの帯 1 つ。
/// `{"sheet", "range", "version", "shift", "cells": [{"at", "before"}], "more"?}`。
#derive(Eq, Debug)
pub(all) struct RemovedBand {
  sheet : String
  span : RemovedSpan
  /// 削除した書き込みが上げた後の版。changes の version と同じ数え方
  version : Int32
  /// 消えたセルの、人が書く前の中身。空のセルは入れない。先頭の何件かだけ
  cells : Array[(@core.CellRef, Entry)]
  /// cells に入れなかった残りの件数。0 なら JSON に more を書かない
  more : Int32
}

///|
/// range の綴り（"7:8"、"B:C"、"B2:C4"）。
fn RemovedSpan::range_text(self : RemovedSpan) -> String {
  match self {
    Rows(first~, last~) => "\{first + 1}:\{last + 1}"
    Cols(first~, last~) =>
      @core.col_to_letters(first) + ":" + @core.col_to_letters(last)
    Cells(r, _) => r.to_a1()
  }
}

///|
/// 詰めた向き（shift の綴り）。
fn RemovedSpan::shift(self : RemovedSpan) -> @core.CellShift {
  match self {
    Rows(..) | Cells(_, Upward) => Up
    Cols(..) | Cells(_, Leftward) => Left
  }
}

///|
/// 帯の左上のセル。消した所は詰まって無いので、詰めた後に最初に来る行か列の端を指す。
pub fn RemovedSpan::top_left(self : RemovedSpan) -> @core.CellRef {
  match self {
    Rows(first~, ..) => { row: first, col: 0, }
    Cols(first~, ..) => { row: 0, col: first, }
    Cells(r, _) => r.start
  }
}

///|
/// range と shift の綴りから読む。行の綴りなら up、列の綴りなら left でなければ読めない。
fn RemovedSpan::of_text(
  range : String,
  shift : String,
) -> Result[RemovedSpan, String] {
  let shift = match parse_shift(shift, Delete) {
    Ok(s) => s
    Err(m) => return Err(m)
  }
  let parts = range.split(":").map(p => p.to_owned()).collect()
  let digits = (s : String) => {
    s != "" && s.iter().all(ch => ch >= '0' && ch <= '9')
  }
  let letters = (s : String) => {
    s != "" && s.iter().all(ch => ch >= 'A' && ch <= 'Z')
  }
  let span = match parts {
    [a, b] if digits(a) && digits(b) =>
      match (@core.CellRef::parse("A" + a), @core.CellRef::parse("A" + b)) {
        (Some(x), Some(y)) if shift is Up =>
          RemovedSpan::Rows(first=x.row, last=y.row)
        _ => return Err("行の range を読めない: " + range)
      }
    [a, b] if letters(a) && letters(b) =>
      match (@core.CellRef::parse(a + "1"), @core.CellRef::parse(b + "1")) {
        (Some(x), Some(y)) if shift is Left =>
          RemovedSpan::Cols(first=x.col, last=y.col)
        _ => return Err("列の range を読めない: " + range)
      }
    // セルの範囲。1 つのセルなら "A3"
    _ =>
      match @core.Range::parse(range) {
        Some(r) => Cells(r, if shift is Up { Upward } else { Leftward })
        None => return Err("range を読めない: " + range)
      }
  }
  Ok(span)
}

///|
pub fn ChangedCell::to_json(self : ChangedCell) -> Json {
  let o : Map[String, Json] = {
    "sheet": Json::string(self.sheet),
    "at": Json::string(self.at.to_a1()),
    "after": self.after.to_json(),
    "text": Json::string(self.text),
    "before_text": Json::string(self.before_text),
    "after_text": Json::string(self.after_text),
    "version": Json::number(self.version.to_double()),
  }
  self.before.write_json(o)
  self.op.write_json(o)
  Json::object(o)
}

///|
pub fn ChangedCell::of_json(j : Json) -> Result[ChangedCell, String] {
  guard j is Object(o) else {
    return Err("changes の項目がオブジェクトでない")
  }
  let text_of = (key : String) => reply_text(o, key)
  let sheet = match text_of("sheet") {
    Ok(s) => s
    Err(m) => return Err(m)
  }
  let at = match text_of("at").map(a => @core.CellRef::parse(a)) {
    Ok(Some(a)) => a
    _ => return Err("at がセルの番地でない")
  }
  let before = match
    RecordedEntry::of_json(o.get("before"), o.get("before_kind")) {
    Ok(b) => b
    Err(m) => return Err(m)
  }
  let after = match o.get("after").map(entry_of_json) {
    Some(Ok(e)) => e
    Some(Err(m)) => return Err("after: " + m)
    None => return Err("after が無い")
  }
  let texts = [text_of("text"), text_of("before_text"), text_of("after_text")]
  let shown = []
  for t in texts {
    match t {
      Ok(s) => shown.push(s)
      Err(m) => return Err(m)
    }
  }
  let version = match reply_int(o, "version") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  guard WriteOp::of_json(o.get("op"), o.get("styled")) is Some(op) else {
    return Err("op と styled を読めない")
  }
  Ok({
    sheet,
    at,
    before,
    after,
    text: shown[0],
    before_text: shown[1],
    after_text: shown[2],
    version,
    op,
  })
}

///|
pub fn RemovedBand::to_json(self : RemovedBand) -> Json {
  let o : Map[String, Json] = {
    "sheet": Json::string(self.sheet),
    "range": Json::string(self.span.range_text()),
    "version": Json::number(self.version.to_double()),
    "shift": Json::string(shift_name(self.span.shift())),
    "cells": Json::array(
      self.cells.map(c => {
        "at": Json::string(c.0.to_a1()),
        "before": c.1.to_json(),
      }),
    ),
  }
  if self.more > 0 {
    o["more"] = Json::number(self.more.to_double())
  }
  Json::object(o)
}

///|
pub fn RemovedBand::of_json(j : Json) -> Result[RemovedBand, String] {
  guard j is Object(o) else {
    return Err("removed の項目がオブジェクトでない")
  }
  let sheet = match reply_text(o, "sheet") {
    Ok(s) => s
    Err(m) => return Err(m)
  }
  let span = match (reply_text(o, "range"), reply_text(o, "shift")) {
    (Ok(r), Ok(s)) =>
      match RemovedSpan::of_text(r, s) {
        Ok(span) => span
        Err(m) => return Err(m)
      }
    (Err(m), _) | (_, Err(m)) => return Err(m)
  }
  let version = match reply_int(o, "version") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let cells = match
    required_list(o, "cells", c => {
      match c {
        Object(co) =>
          match
            (
              co
              .get("at")
              .bind(a => {
                if a is String(t) {
                  @core.CellRef::parse(t)
                } else {
                  None
                }
              }),
              co.get("before").map(entry_of_json),
            ) {
            (Some(at), Some(Ok(before))) => Ok((at, before))
            _ => Err("removed の cells の項目を読めない")
          }
        _ => Err("removed の cells の項目がオブジェクトでない")
      }
    }) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  let more = match o.get("more") {
    None => 0
    Some(Number(n, ..)) if n >= 1.0 => n.to_int()
    _ => return Err("more が 1 以上の数でない")
  }
  Ok({ sheet, span, version, cells, more, })
}

///|
pub fn ChangesReply::to_json(self : ChangesReply) -> Json {
  {
    "version": Json::number(self.version.to_double()),
    "saved_version": Json::number(self.saved_version.to_double()),
    "changes": Json::array(self.changes.map(c => c.to_json())),
    "removed": Json::array(self.removed.map(r => r.to_json())),
  }
}

///|
pub fn ChangesReply::of_json(j : Json) -> Result[ChangesReply, String] {
  guard j is Object(o) else {
    return Err("返事がオブジェクトでない")
  }
  let version = match reply_int(o, "version") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let saved_version = match reply_int(o, "saved_version") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let changes = match required_list(o, "changes", ChangedCell::of_json) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  let removed = match required_list(o, "removed", RemovedBand::of_json) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  Ok({ version, saved_version, changes, removed, })
}
