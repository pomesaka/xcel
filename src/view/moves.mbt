///|
/// POST /api/move の本文。画面、CLI、サーバーが、ここの関数で作って読む。
/// 本文の JSON: {"sheet": 元のシート, "from": "A1:B3", "to": "D5"（先の左上）, "to_sheet"?: 先のシート（省けば sheet）,
/// "restore"?: [{"sheet": シート, "at": "B3", Entry の JSON の欄, "expect"?, "style"?, "style_expect"?}],
/// "expect"?: [{"at": "D1", Entry の JSON の欄}], "moved"?: 元に戻す移動の後の版, "base"?}
/// restore は、動かした後に同じ版で書くセル（元に戻すときに、上書きしたセルと #REF! にした式を戻す）。
/// expect は、移動が上書きするセル（先の範囲のうち元の範囲と重なる所を除いた、先のシートのセル）の今の中身の期待。
/// 挙げないセルは空のはず。外れたら動かさずに断る。元に戻す本文とやり直しの本文が付ける（移動で空いたセルに後から
/// 書いた値を、逆向きの移動が消さないように）。POST /api/set の expect の写しを範囲に広げたもの。
/// moved は、元に戻す本文が付ける、戻す移動の後の版。サーバーは、その版で控えた移動の控えで、restore の形で書けない
/// もの（結合、条件付き書式と入力規則、定義された名前、配列数式）も戻す。
/// 1 つのセルの形は POST /api/set の cells と同じ（@view.parse_set_body）。
#derive(Eq, Debug)
pub(all) struct MoveBody {
  mv : @core.RangeMove
  restore : Array[(String, CellWrite)]
  expect : Array[(@core.CellRef, Entry)]?
  moved : Int32?
  base : Int32?
  /// 元に戻す本文なら、元に戻す移動の版（その移動の返事の version）。サーバーは、その移動で控えた変更の記録を
  /// 書き戻す。moved（restore で書けないものの控え）の有無に依らず、返事の undo にサーバーが付ける
  undoes : Int32?
}

///|
pub fn MoveBody::to_json(self : MoveBody) -> Json {
  let o : Map[String, Json] = Map([])
  o["sheet"] = Json::string(self.mv.from_sheet)
  o["from"] = Json::string(self.mv.from.to_a1())
  o["to"] = Json::string(self.mv.to.to_a1())
  if self.mv.to_sheet != self.mv.from_sheet {
    o["to_sheet"] = Json::string(self.mv.to_sheet)
  }
  if !self.restore.is_empty() {
    o["restore"] = restore_to_json(self.restore)
  }
  if self.expect is Some(list) {
    o["expect"] = Json::array(
      list.map(p => {
        guard p.1.to_json() is Object(e) else {
          abort("Entry::to_json の形が変わった")
        }
        let item : Map[String, Json] = Map([])
        item["at"] = Json::string(p.0.to_a1())
        for k, v in e {
          item[k] = v
        }
        Json::object(item)
      }),
    )
  }
  if self.moved is Some(v) {
    o["moved"] = Json::number(v.to_double())
  }
  if self.base is Some(b) {
    o["base"] = Json::number(b.to_double())
  }
  if self.undoes is Some(v) {
    o["undoes"] = Json::number(v.to_double())
  }
  Json::object(o)
}

///|
/// 本文を読む。番地の形と範囲の上限までを確かめる（シートの有無と、動かせるかはサーバーが見る）。
pub fn parse_move_body(j : Json) -> Result[MoveBody, String] {
  guard j is Object(o) else {
    return Err("本文は JSON のオブジェクトで書く")
  }
  guard o.get("sheet") is Some(String(sheet)) else {
    return Err("sheet に動かす範囲のあるシートの名前を書く")
  }
  // 番地は Excel と同じく小文字でも受ける
  guard o.get("from") is Some(String(f)) &&
    @core.Range::parse(f.to_upper()) is Some(from) else {
    return Err("from に動かす範囲（A1:B3 など）を書く")
  }
  guard o.get("to") is Some(String(t)) &&
    @core.CellRef::parse(t.to_upper()) is Some(to) else {
    return Err("to に移す先の左上のセル（D5 など）を書く")
  }
  let to_sheet = match o.get("to_sheet") {
    None | Some(Null) => sheet
    Some(String(s)) => s
    Some(_) => return Err("to_sheet はシートの名前を文字で書く")
  }
  let mv : @core.RangeMove = { from_sheet: sheet, from, to_sheet, to, }
  if mv.check() is Err(_) {
    return Err(
      "移す先 \{to.to_a1()} から \{from.to_a1()} と同じ大きさの範囲が、シートの外に出る",
    )
  }
  let restore = match parse_restore(o) {
    Ok(r) => r
    Err(m) => return Err(m)
  }
  let expect = match o.get("expect") {
    None | Some(Null) => None
    Some(Array(items)) => {
      let list = []
      for item in items {
        guard item is Object(c) &&
          c.get("at") is Some(String(a)) &&
          @core.CellRef::parse(a.to_upper()) is Some(at) else {
          return Err(
            "expect の項目は {\"at\": …, \"value\" か \"formula\": …}",
          )
        }
        match entry_of_json(item) {
          Ok(e) => list.push((at, e))
          Err(m) => return Err("expect: " + m)
        }
      }
      Some(list)
    }
    Some(_) => return Err("expect は配列で書く")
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
  let moved = match o.get("moved") {
    None | Some(Null) => None
    Some(_) =>
      match int_field(o, "moved") {
        Some(v) => Some(v)
        None =>
          return Err(
            "moved に元に戻す移動の後の版（0 以上の整数）を書く",
          )
      }
  }
  let undoes = match o.get("undoes") {
    None | Some(Null) => None
    Some(_) =>
      match int_field(o, "undoes") {
        Some(v) => Some(v)
        None =>
          return Err(
            "undoes に元に戻す移動の版（0 以上の整数）を書く",
          )
      }
  }
  Ok({ mv, restore, expect, moved, base, undoes, })
}

///|
/// 本文の restore（動かした後に同じ版で書くセル）の JSON。範囲の移動と並べ替えの本文が使う。
/// 項目は POST /api/set の cells の 1 つに sheet を足したもの。
fn restore_to_json(restore : Array[(String, CellWrite)]) -> Json {
  Json::array(
    restore.map(p => {
      let body = { sheet: p.0, cells: [p.1], base: None, undoes: None, }
      guard body.to_json() is Object(b) &&
        b.get("cells") is Some(Array([Object(cell)])) else {
        abort("SetBody::to_json の形が変わった")
      }
      let item : Map[String, Json] = Map([])
      item["sheet"] = Json::string(p.0)
      for k, v in cell {
        item[k] = v
      }
      Json::object(item)
    }),
  )
}

///|
/// 本文の restore を読む（restore_to_json の逆）。無ければ空。項目の並びは本文のまま。
/// シートごとの項目を POST /api/set の cells と同じ検査（parse_cell_writes。同じセルの重なり）に通す。
/// サーバーは restore をシートごとの書き込みとして当てるので、検査もシートごとにする。シートは、サーバーが探すのと同じく
/// 大文字と小文字を区別せずにまとめる（@core.sheet_name_key）。"S" と "s" の同じセルも重なりとして断る。
/// WHY 件数の上限を見ない: restore はサーバーが返事の undo に組んだもので、上書きしたセルと #REF! にした式の数だけある。
/// 上限で断ると、サーバー自身が返した undo が送り返すと必ず断られる
fn parse_restore(
  o : Map[String, Json],
) -> Result[Array[(String, CellWrite)], String] {
  let items = match o.get("restore") {
    None | Some(Null) => return Ok([])
    Some(Array(items)) => items
    Some(_) => return Err("restore は配列で書く")
  }
  // 項目ごとのシートの鍵と、鍵ごとの cells（sheet を外した項目）
  let order : Array[(String, String)] = []
  let by_sheet : Map[String, Array[Json]] = Map([])
  for item in items {
    guard item is Object(c) && c.get("sheet") is Some(String(s)) else {
      return Err(
        "restore の項目は {\"sheet\": …, \"at\": …, \"value\" か \"formula\": …}",
      )
    }
    let cell : Map[String, Json] = Map([])
    for k, v in c {
      if k != "sheet" {
        cell[k] = v
      }
    }
    let key = @core.sheet_name_key(s)
    order.push((s, key))
    match by_sheet.get(key) {
      Some(list) => list.push(Json::object(cell))
      None => by_sheet[key] = [Json::object(cell)]
    }
  }
  let parsed : Map[String, Array[CellWrite]] = Map([])
  for key, list in by_sheet {
    match parse_cell_writes(list, None) {
      Ok(cells) => parsed[key] = cells
      Err(m) => {
        let s = order.iter().find_first(p => p.1 == key).unwrap().0
        return Err("restore（シート \{s}）: " + m)
      }
    }
  }
  // 本文の並びに戻す（シートごとの並びは parse_cell_writes が保つ）
  let next : Map[String, Int32] = Map([])
  let restore = []
  for p in order {
    let (s, key) = p
    let i = next.get(key).unwrap_or(0)
    next[key] = i + 1
    restore.push((s, parsed[key][i]))
  }
  Ok(restore)
}
