///|
/// POST /api/set の本文の形。画面、CLI、サーバー（とそのテスト）が、ここの関数で作って読む。
/// 本文の JSON: {"sheet": 名前, "cells": [{"at": "B3", Entry の JSON の欄, "kind"?: "normal" | "spill", "expect"?: Entry, "num_fmt"?: 番号か書式の文字, "style"?: 番号, "style_expect"?: 番号, "style_set"?: 番号}], "base"?: 版, "undoes"?: 元に戻す書き込みの版}

///|
/// 1 つのセルへの書き込み。expect があれば、今の中身が expect のときだけ書く（元に戻すが、ほかで変わったセルを上書きしないため）。
#derive(Eq, Debug)
pub(all) struct CellWrite {
  at : @core.CellRef
  entry : Entry
  expect : Entry?
  /// 書くときにセルの書式を変えるか。None なら今の書式のまま
  style : StyleWrite?
  /// 式を置く種類。entry が式のときだけ持つ。None なら人が打った式と同じくこぼれる式（Spill）にする。
  /// 元に戻すが、書く前の式を元の種類のまま書き戻すのに使う
  kind : FormulaKindWrite?
}

///|
/// 書く式の種類。@core.FormulaKind の Normal と Spill の写し。こぼした範囲は計算が決め直すので持たない。
/// 配列数式（Array）は POST /api/set で書けないので無い。
#derive(Eq, Debug)
pub(all) enum FormulaKindWrite {
  Normal
  Spill
}

///|
pub fn FormulaKindWrite::to_json(self : FormulaKindWrite) -> Json {
  match self {
    Normal => Json::string("normal")
    Spill => Json::string("spill")
  }
}

///|
fn kind_write_of_json(j : Json) -> FormulaKindWrite? {
  match j {
    String("normal") => Some(Normal)
    String("spill") => Some(Spill)
    _ => None
  }
}

///|
/// セルの式を、書き戻すときの種類にする。式が無いか配列数式なら None。
pub fn kind_write_of_cell(cell : @core.Cell?) -> FormulaKindWrite? {
  match cell {
    Some({ formula: Some({ kind: Normal, .. }), .. }) => Some(Normal)
    Some({ formula: Some({ kind: Spill(_), .. }), .. }) => Some(Spill)
    _ => None
  }
}

///|
/// 変更の記録に残す、書く前の式の種類（changes の before_kind）。@core.FormulaKind の種類だけの写しで、範囲は持たない
/// （記録は行の編集で番地がずれるが、範囲は合わせない）。FormulaKindWrite と違い、POST /api/set で書けない配列数式も持つ。
/// 記録から元に戻す人は、Array のセルを set で書き戻せないと知る。
#derive(Eq, Debug)
pub(all) enum FormulaKindRead {
  Normal
  Spill
  Array
}

///|
pub fn FormulaKindRead::to_json(self : FormulaKindRead) -> Json {
  match self {
    Normal => Json::string("normal")
    Spill => Json::string("spill")
    Array => Json::string("array")
  }
}

///|
pub fn kind_read_of_json(j : Json) -> FormulaKindRead? {
  match j {
    String("normal") => Some(Normal)
    String("spill") => Some(Spill)
    String("array") => Some(Array)
    _ => None
  }
}

///|
/// セルの式の種類。式が無ければ None。
pub fn kind_read_of_cell(cell : @core.Cell?) -> FormulaKindRead? {
  match cell {
    Some({ formula: Some({ kind: Normal, .. }), .. }) => Some(Normal)
    Some({ formula: Some({ kind: Spill(_), .. }), .. }) => Some(Spill)
    Some({ formula: Some({ kind: Array(_), .. }), .. }) => Some(Array)
    _ => None
  }
}

///|
/// set で書き戻すときの種類。配列数式は set で書けないので Err。
pub fn FormulaKindRead::to_write(
  self : FormulaKindRead,
) -> Result[FormulaKindWrite, Unit] {
  match self {
    Normal => Ok(Normal)
    Spill => Ok(Spill)
    Array => Err(())
  }
}

///|
/// 変更の記録の 1 セル（changes の at、before と before_kind、after）を、書く前の中身へ戻す書き込み。式は書く前の種類で
/// 書き戻し、after を expect に付ける（その後にほかで変わったセルはサーバーが書かずに skipped で返す）。
/// 前が配列数式なら set で書けないので Err。
pub fn undo_change(
  at : @core.CellRef,
  before : RecordedEntry,
  after : Entry,
) -> Result[CellWrite, Unit] {
  let kind = match before.kind() {
    Some(k) =>
      match k.to_write() {
        Ok(w) => Some(w)
        Err(e) => return Err(e)
      }
    None => None
  }
  Ok({ at, entry: before.entry(), expect: Some(after), style: None, kind, })
}

///|
/// 書き込みでセルの書式をどう変えるか。
#derive(Eq, Debug)
pub(all) enum StyleWrite {
  /// 打った形が表す表示の形式（Input の num_fmt。JSON の "num_fmt"）。今のセルの形式が標準のときだけ当てる
  Typed(@core.NumFmtSpec)
  /// 書式の番号 to（cellXfs の位置。JSON の "style"）へ戻す。元に戻すが、書き込みで変えた書式を戻すのに使う。
  /// 今の書式が expect（書き込みの後の番号。JSON の "style_expect"）でなければ、ほかで書式が替わったので戻さない
  Restore(to~ : Int32, expect~ : Int32)
  /// 書式の番号（JSON の "style_set"）を、今の書式に関わらず当てる。同じブックの中の貼り付けが、元のセルの書式を写すのに使う
  Set(Int32)
}

///|
/// 本文。base は書き手が読んだときのブックの版。
#derive(Eq, Debug)
pub(all) struct SetBody {
  sheet : String
  cells : Array[CellWrite]
  base : Int32?
  /// 元に戻す本文なら、元に戻す書き込みの版（その書き込みの返事の version）。サーバーは、その書き込みで控えた
  /// 変更の記録を、元に戻したセルについて書き戻す（範囲の移動と並べ替えの undoes と同じ）
  undoes : Int32?
}

///|
pub fn SetBody::to_json(self : SetBody) -> Json {
  let cells = self.cells.map(w => {
    let o : Map[String, Json] = Map([])
    o["at"] = Json::string(w.at.to_a1())
    if w.entry.to_json() is Object(e) {
      for k, v in e {
        o[k] = v
      }
    }
    if w.kind is Some(k) {
      o["kind"] = k.to_json()
    }
    if w.expect is Some(x) {
      o["expect"] = x.to_json()
    }
    match w.style {
      Some(Typed(spec)) => o["num_fmt"] = spec.to_json()
      Some(Restore(to~, expect~)) => {
        o["style"] = Json::number(to.to_double())
        o["style_expect"] = Json::number(expect.to_double())
      }
      Some(Set(n)) => o["style_set"] = Json::number(n.to_double())
      None => ()
    }
    Json::object(o)
  })
  let o : Map[String, Json] = Map([])
  o["sheet"] = Json::string(self.sheet)
  o["cells"] = Json::array(cells)
  if self.base is Some(b) {
    o["base"] = Json::number(b.to_double())
  }
  if self.undoes is Some(v) {
    o["undoes"] = Json::number(v.to_double())
  }
  Json::object(o)
}

///|
/// 1 つのシートに書くセルの並び（本文の cells）を読む。同じセルを 2 回書かないことと、件数の上限（limit。None なら見ない）も見る。
/// POST /api/set の本文と、範囲の移動と並べ替えの restore（シートごと）が、どちらもこれを通す。
fn parse_cell_writes(
  list : Array[Json],
  limit : Int32?,
) -> Result[Array[CellWrite], String] {
  if limit is Some(n) && list.length() > n {
    return Err(
      "cells は 1 回に \{n} セルまで（\{list.length()} セルある）",
    )
  }
  let cells : Array[CellWrite] = []
  let seen : @hashset.HashSet[@core.CellRef] = @hashset.HashSet([])
  for item in list {
    guard item is Object(c) else {
      return Err(
        "cells の要素は {\"at\": …, \"value\" か \"formula\": …}",
      )
    }
    // 番地は Excel と同じく小文字でも受ける
    guard c.get("at") is Some(String(a1)) &&
      @core.CellRef::parse(a1.to_upper()) is Some(at) else {
      return Err("at にセルの番地（B3 など）を書く")
    }
    // 誤りの文は、本文の綴り（h6）でなく読んだ番地（H6）で返す
    let a1 = at.to_a1()
    // 同じセルを 2 回書く本文は、どちらを残すかが決まらない。元に戻す本文（written の before）も途中の中身に戻す
    guard !seen.contains(at) else {
      return Err(a1 + ": 同じセルを cells に 2 回書かない")
    }
    seen.insert(at)
    let body : Map[String, Json] = Map([])
    for k, v in c {
      if k != "at" &&
        k != "kind" &&
        k != "expect" &&
        k != "num_fmt" &&
        k != "style" &&
        k != "style_expect" &&
        k != "style_set" {
        body[k] = v
      }
    }
    let entry = match entry_of_json(Json::object(body)) {
      Ok(e) => e
      Err(m) => return Err(a1 + ": " + m)
    }
    let kind = match (c.get("kind"), entry) {
      (None, _) => None
      (Some(j), Formula(_)) =>
        match kind_write_of_json(j) {
          Some(k) => Some(k)
          None => return Err(a1 + ": kind は \"normal\" か \"spill\"")
        }
      (Some(_), Value(_)) =>
        return Err(a1 + ": kind は formula と一緒に書く")
    }
    let expect = match c.get("expect") {
      None => None
      Some(e) =>
        match entry_of_json(e) {
          Ok(e) => Some(e)
          Err(m) => return Err(a1 + ": expect: " + m)
        }
    }
    let index = fn(key : String) -> Result[Int32?, String] {
      match c.get(key) {
        None => Ok(None)
        Some(Number(n, ..)) if n >= 0.0 && n == n.floor() && n < 65536.0 =>
          Ok(Some(n.to_int()))
        Some(_) => Err(a1 + ": " + key + " は 0 以上の整数")
      }
    }
    let num_fmt = match c.get("num_fmt") {
      None => Ok(None)
      Some(j) =>
        match @core.NumFmtSpec::from_json(j) {
          Some(spec) => Ok(Some(spec))
          None =>
            Err(
              a1 +
              ": num_fmt は 0 以上の整数か、表示の形式の文字",
            )
        }
    }
    let set = match index("style_set") {
      Ok(s) => s
      Err(m) => return Err(m)
    }
    let style = match (num_fmt, index("style"), index("style_expect")) {
      (Err(m), _, _) | (_, Err(m), _) | (_, _, Err(m)) => return Err(m)
      (Ok(None), Ok(None), Ok(None)) if set is Some(n) =>
        Some(StyleWrite::Set(n))
      _ if set is Some(_) =>
        return Err(
          a1 + ": style_set は num_fmt、style と一緒に書かない",
        )
      (Ok(Some(_)), Ok(Some(_)), _) =>
        return Err(a1 + ": num_fmt と style は片方だけ書く")
      (Ok(Some(n)), Ok(None), Ok(None)) => Some(Typed(n))
      (_, Ok(Some(to)), Ok(Some(expect))) => Some(Restore(to~, expect~))
      (_, Ok(Some(_)), Ok(None)) =>
        return Err(
          a1 +
          ": style には style_expect（書き込みの後の書式の番号）を付ける",
        )
      (_, Ok(None), Ok(Some(_))) =>
        return Err(a1 + ": style_expect は style と一緒に書く")
      _ => None
    }
    cells.push({ at, entry, expect, style, kind, })
  }
  Ok(cells)
}

///|
/// 本文を読む。番地と中身の形までを確かめる（式が読めるかとシートの有無は、サーバーが書くときに見る）。
pub fn parse_set_body(j : Json) -> Result[SetBody, String] {
  guard j is Object(o) else {
    return Err("本文は JSON のオブジェクトで書く")
  }
  guard o.get("sheet") is Some(String(sheet)) else {
    return Err("sheet にシートの名前を書く")
  }
  guard o.get("cells") is Some(Array(list)) && !list.is_empty() else {
    return Err("cells に書くセルを 1 つ以上並べる")
  }
  let cells = match parse_cell_writes(list, Some(cell_write_limit)) {
    Ok(c) => c
    Err(m) => return Err(m)
  }
  let base = match o.get("base") {
    None => None
    Some(Number(n, ..)) if n >= 0.0 && n == n.floor() => Some(n.to_int())
    Some(_) =>
      return Err("base は読んだときの版（0 以上の整数）")
  }
  let undoes = match o.get("undoes") {
    None | Some(Null) => None
    Some(Number(n, ..)) if n >= 0.0 && n == n.floor() => Some(n.to_int())
    Some(_) =>
      return Err(
        "undoes に元に戻す書き込みの版（0 以上の整数）を書く",
      )
  }
  Ok({ sheet, cells, base, undoes, })
}

///|
/// 書いたセル 1 つ（返事の written の要素）。
#derive(Eq, Debug)
pub(all) struct Written {
  at : @core.CellRef
  before : Entry
  after : Entry
  /// 書き込みでセルの書式を変えたときの、書く前と書いた後の書式の番号。変えなければ None
  style_before : Int32?
  style_after : Int32?
  /// before が式のときの、その式の種類（kind_write_of_cell）。元に戻すときに、この種類で書き戻す
  before_kind : FormulaKindWrite?
}

///|
pub fn Written::to_json(self : Written) -> Json {
  Json::object(self.fields())
}

///|
/// written の 1 件の欄。呼ぶ側が欄を足せるよう Map で返す。
pub fn Written::fields(self : Written) -> Map[String, Json] {
  let o : Map[String, Json] = {
    "at": Json::string(self.at.to_a1()),
    "before": self.before.to_json(),
    "after": self.after.to_json(),
  }
  if self.style_before is Some(s) {
    o["style_before"] = Json::number(s.to_double())
  }
  if self.style_after is Some(s) {
    o["style_after"] = Json::number(s.to_double())
  }
  if self.before_kind is Some(k) {
    o["before_kind"] = k.to_json()
  }
  o
}

///|
/// Written::to_json の形から。読めない欄があれば Err（before_kind も、戻すときの式の種類なので読み飛ばさない）。
pub fn Written::of_json(w : Json) -> Result[Written, String] {
  guard w is Object(wo) &&
    wo.get("at") is Some(String(a1)) &&
    @core.CellRef::parse(a1) is Some(at) else {
    return Err("written の at が番地でない")
  }
  let entry = (key : String) => {
    match wo.get(key) {
      Some(j) => entry_of_json(j).map_err(m => "written の \{key}: " + m)
      None => Err("written に \{key} が無い")
    }
  }
  let style_of = (key : String) => {
    match wo.get(key) {
      None | Some(Null) => Ok(None)
      Some(Number(n, ..)) => Ok(Some(n.to_int()))
      Some(_) => Err("written の \{key} が書式の番号でない")
    }
  }
  let before = match entry("before") {
    Ok(e) => e
    Err(m) => return Err(m)
  }
  let after = match entry("after") {
    Ok(e) => e
    Err(m) => return Err(m)
  }
  let style_before = match style_of("style_before") {
    Ok(s) => s
    Err(m) => return Err(m)
  }
  let style_after = match style_of("style_after") {
    Ok(s) => s
    Err(m) => return Err(m)
  }
  let before_kind = match wo.get("before_kind") {
    None | Some(Null) => None
    Some(k) =>
      match kind_write_of_json(k) {
        Some(k) => Some(k)
        None => return Err("written の before_kind を読めない")
      }
  }
  Ok({ at, before, after, style_before, style_after, before_kind, })
}

///|
/// 書いたセルを、書く前の中身に戻す本文。書いた後の中身を expect に付けるので、
/// その後にほかで変わったセルは、サーバーが書かずに skipped で返す。
/// 書き込みで書式を変えたセルは、書く前の書式に戻す（書いた後の書式を style_expect に付ける）。元に戻した返事の written を渡すと、やり直しになる。
/// version は written を返した書き込みの版で、undoes に入れる（サーバーがその書き込みの前の変更の記録を書き戻す）。
pub fn revert_body(
  sheet : String,
  written : Array[Written],
  version~ : Int32?,
) -> SetBody {
  {
    sheet,
    cells: written.map(w => {
      at: w.at,
      entry: w.before,
      expect: Some(w.after),
      style: match (w.style_before, w.style_after) {
        (Some(to), Some(expect)) => Some(StyleWrite::Restore(to~, expect~))
        _ => None
      },
      kind: w.before_kind,
    }),
    base: None,
    undoes: version,
  }
}
