///|
/// POST /api/move と POST /api/sort の返事に共通の欄を読む。
fn reply_int(o : Map[String, Json], key : String) -> Result[Int32, String] {
  match o.get(key) {
    Some(Number(n, ..)) => Ok(n.to_int())
    _ => Err("\{key} が数でない")
  }
}

///|
fn reply_text(o : Map[String, Json], key : String) -> Result[String, String] {
  match o.get(key) {
    Some(String(s)) => Ok(s)
    _ => Err("\{key} が文字でない")
  }
}

///|
fn reply_ids(o : Map[String, Json]) -> Result[Array[String], String] {
  list_of(o, "comments_moved", id_of_json("comments_moved"))
}

///|
/// コメントの id の並びの 1 項目を読む関数。key はエラーの文に出す欄の名前。
fn id_of_json(key : String) -> (Json) -> Result[String, String] {
  j => {
    match j {
      String(s) => Ok(s)
      _ => Err("\{key} の項目が文字でない")
    }
  }
}

///|
/// POST /api/move の返事。サーバーは to_json で書き、画面は of_json で読む。
/// `{"version", "sheet", "from", "to_sheet", "to", "changed", "restored", "comments_moved", "circular", "undo",
/// "same_rows"?}`。undo は元に戻す本文で、元と同じ所への移動なら null。same_rows は版を上げたときだけ書く。
#derive(Eq, Debug)
pub(all) struct MoveReply {
  version : Int32
  sheet : String
  from : @core.Range
  to_sheet : String
  /// 先の範囲
  to : @core.Range
  /// 値の変わったセルの数
  changed : Int32
  restored : Restored
  comments_moved : Array[String]
  /// circular_json の形
  circular : Json
  undo : MoveBody?
  /// 番地の並び。版を上げたときだけ持ち、same_rows の欄に書く（RowsLayout::put_same）
  layout : RowsLayout?
}

///|
pub fn MoveReply::to_json(self : MoveReply) -> Json {
  let o : Map[String, Json] = {
    "version": Json::number(self.version.to_double()),
    "sheet": Json::string(self.sheet),
    "from": Json::string(self.from.to_a1()),
    "to_sheet": Json::string(self.to_sheet),
    "to": Json::string(self.to.to_a1()),
    "changed": Json::number(self.changed.to_double()),
    "restored": self.restored.to_json(),
    "comments_moved": Json::array(
      self.comments_moved.map(id => Json::string(id)),
    ),
    "circular": self.circular,
    "undo": match self.undo {
      Some(u) => u.to_json()
      None => Json::null()
    },
  }
  if self.layout is Some(l) {
    l.put_same(o)
  }
  Json::object(o)
}

///|
pub fn MoveReply::of_json(j : Json) -> Result[MoveReply, String] {
  guard j is Object(o) else {
    return Err("返事がオブジェクトでない")
  }
  let range = (key : String) => {
    match o.get(key) {
      Some(String(a)) if @core.Range::parse(a) is Some(r) => Ok(r)
      _ => Err("\{key} が範囲でない")
    }
  }
  let undo = match o.get("undo") {
    None | Some(Null) => None
    Some(u) =>
      match parse_move_body(u) {
        Ok(b) => Some(b)
        Err(m) => return Err("undo: " + m)
      }
  }
  guard o.get("circular") is Some(circular) else {
    return Err("circular が無い")
  }
  guard o.get("restored") is Some(r) else { return Err("restored が無い") }
  match
    (
      (reply_int(o, "version"), reply_text(o, "sheet"), range("from")),
      (reply_text(o, "to_sheet"), range("to"), reply_int(o, "changed")),
      (Restored::of_json(r), reply_ids(o)),
    ) {
    (
      (Ok(version), Ok(sheet), Ok(from)),
      (Ok(to_sheet), Ok(to), Ok(changed)),
      (Ok(restored), Ok(comments_moved)),
    ) =>
      Ok({
        version,
        sheet,
        from,
        to_sheet,
        to,
        changed,
        restored,
        comments_moved,
        circular,
        undo,
        layout: layout_of(j),
      })
    ((Err(m), _, _), _, _)
    | ((_, Err(m), _), _, _)
    | ((_, _, Err(m)), _, _)
    | (_, (Err(m), _, _), _)
    | (_, (_, Err(m), _), _)
    | (_, (_, _, Err(m)), _)
    | (_, _, (Err(m), _))
    | (_, _, (_, Err(m))) => Err(m)
  }
}

///|
/// POST /api/sort の返事。サーバーは to_json で書き、画面は of_json で読む。
/// `{"version", "sheet", "range", "moved", "changed", "restored", "comments_moved", "circular", "undo", "same_rows"?}`。
/// undo は元に戻す本文で、位置の変わる行が無ければ null。
#derive(Eq, Debug)
pub(all) struct SortReply {
  version : Int32
  sheet : String
  range : @core.Range
  /// 位置の変わった行の数
  moved : Int32
  changed : Int32
  restored : Restored
  comments_moved : Array[String]
  circular : Json
  undo : SortBody?
  layout : RowsLayout?
}

///|
pub fn SortReply::to_json(self : SortReply) -> Json {
  let o : Map[String, Json] = {
    "version": Json::number(self.version.to_double()),
    "sheet": Json::string(self.sheet),
    "range": Json::string(self.range.to_a1()),
    "moved": Json::number(self.moved.to_double()),
    "changed": Json::number(self.changed.to_double()),
    "restored": self.restored.to_json(),
    "comments_moved": Json::array(
      self.comments_moved.map(id => Json::string(id)),
    ),
    "circular": self.circular,
    "undo": match self.undo {
      Some(u) => u.to_json()
      None => Json::null()
    },
  }
  if self.layout is Some(l) {
    l.put_same(o)
  }
  Json::object(o)
}

///|
pub fn SortReply::of_json(j : Json) -> Result[SortReply, String] {
  guard j is Object(o) else {
    return Err("返事がオブジェクトでない")
  }
  guard o.get("range") is Some(String(a)) &&
    @core.Range::parse(a) is Some(range) else {
    return Err("range が範囲でない")
  }
  let undo = match o.get("undo") {
    None | Some(Null) => None
    Some(u) =>
      match parse_sort_body(u) {
        Ok(b) => Some(b)
        Err(m) => return Err("undo: " + m)
      }
  }
  guard o.get("circular") is Some(circular) else {
    return Err("circular が無い")
  }
  guard o.get("restored") is Some(r) else { return Err("restored が無い") }
  match
    (
      (reply_int(o, "version"), reply_text(o, "sheet")),
      (reply_int(o, "moved"), reply_int(o, "changed")),
      (Restored::of_json(r), reply_ids(o)),
    ) {
    (
      (Ok(version), Ok(sheet)),
      (Ok(moved), Ok(changed)),
      (Ok(restored), Ok(comments_moved)),
    ) =>
      Ok({
        version,
        sheet,
        range,
        moved,
        changed,
        restored,
        comments_moved,
        circular,
        undo,
        layout: layout_of(j),
      })
    ((Err(m), _), _, _)
    | ((_, Err(m)), _, _)
    | (_, (Err(m), _), _)
    | (_, (_, Err(m)), _)
    | (_, _, (Err(m), _))
    | (_, _, (_, Err(m))) => Err(m)
  }
}

///|
/// 返事の same_rows の欄から、番地の並び。欄が無ければ None（版を上げなかった返事）。
fn layout_of(j : Json) -> RowsLayout? {
  match RowsLayout::read_event(j) {
    Some((version, Some(same))) => Some({ version, same, })
    _ => None
  }
}
