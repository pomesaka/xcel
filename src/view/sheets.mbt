///|
/// シートの編集の口の種類。口で決まる。
#derive(Eq, Debug)
pub(all) enum SheetOp {
  AddSheet
  RenameSheet
  DeleteSheet
  MoveSheet
}

///|
/// POST /api/sheets/add（`{"name"}`）、/api/sheets/rename（`{"sheet", "name"}`）、/api/sheets/delete（`{"sheet"}`）の本文。
/// /api/sheets/move（`{"sheet", "to"}`。to は移した後の位置で、0 から数えた、隠したシートとグラフのシートを含む全部の並びの
/// 番号。CLI の move-sheet は 1 から数えるので、送る前に 1 を引く）。どれも `"base"?: 読んだ版` を受ける。
#derive(Eq, Debug)
pub(all) enum SheetBody {
  Add(name~ : String, base~ : Int32?)
  Rename(sheet~ : String, name~ : String, base~ : Int32?)
  Delete(sheet~ : String, base~ : Int32?)
  Move(sheet~ : String, to~ : Int32, base~ : Int32?)
}

///|
/// 返事と SSE に書く操作の名前。
pub fn sheet_op_name(op : SheetOp) -> String {
  match op {
    AddSheet => "add"
    RenameSheet => "rename"
    DeleteSheet => "delete"
    MoveSheet => "move"
  }
}

///|
pub fn parse_sheet_body(j : Json, op : SheetOp) -> Result[SheetBody, String] {
  guard j is Object(o) else {
    return Err("本文は JSON のオブジェクトで書く")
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
  let text = (key : String, what : String) => {
    match o.get(key) {
      Some(String(s)) => Ok(s)
      _ => Err("\{key} に\{what}を書く")
    }
  }
  match op {
    AddSheet =>
      text("name", "足すシートの名前").map(name => Add(name~, base~))
    RenameSheet =>
      match
        (text("sheet", "シートの名前"), text("name", "新しい名前")) {
        (Ok(sheet), Ok(name)) => Ok(Rename(sheet~, name~, base~))
        (Err(m), _) | (_, Err(m)) => Err(m)
      }
    DeleteSheet =>
      text("sheet", "消すシートの名前").map(sheet => {
        Delete(sheet~, base~)
      })
    MoveSheet =>
      match (text("sheet", "移すシートの名前"), int_field(o, "to")) {
        (Ok(sheet), Some(to)) => Ok(Move(sheet~, to~, base~))
        (Err(m), _) => Err(m)
        (_, None) =>
          Err(
            "to に移した後の位置（0 から数えた、隠したシートを含む並びの番号）を書く",
          )
      }
  }
}

///|
pub fn SheetBody::to_json(self : SheetBody) -> Json {
  let o : Map[String, Json] = Map([])
  let base = match self {
    Add(name~, base~) => {
      o["name"] = Json::string(name)
      base
    }
    Rename(sheet~, name~, base~) => {
      o["sheet"] = Json::string(sheet)
      o["name"] = Json::string(name)
      base
    }
    Delete(sheet~, base~) => {
      o["sheet"] = Json::string(sheet)
      base
    }
    Move(sheet~, to~, base~) => {
      o["sheet"] = Json::string(sheet)
      o["to"] = Json::number(to.to_double())
      base
    }
  }
  if base is Some(b) {
    o["base"] = Json::number(b.to_double())
  }
  Json::object(o)
}

///|
/// POST /api/sheets/* の返事と event: sheets の data。サーバーは to_json で書き、画面は of_json で読む。
/// `{"version", "op": "add"|"rename"|"delete"|"move", "sheet": 足したか名前を変えた後か消したか移したシートの名前, "from"?: 変える前の名前,
/// "from_index"? と "to_index"?: 移す前と後の位置（move だけ。本文の to と同じく 0 から数える）,
/// "sheets": [今のシートの名前], "changed": 値の変わったセルの数, "comments_removed": [id], "same_rows"?}`。
/// same_rows は版を上げたときだけ書く（同じ綴りへの名前の変更は版を上げない）。
#derive(Eq, Debug)
pub(all) struct SheetReply {
  version : Int32
  edit : @core.SheetEdit
  sheets : Array[String]
  changed : Int32
  comments_removed : Array[String]
  layout : RowsLayout?
  /// 逆の編集で元に戻せるか（画面が元に戻すの歩を積むか）。並べ替えで、3D 参照の端を替えるなど式の綴りを書き換えなかった
  /// ときだけ真。足す、名前の変更、削除は元に戻せないので偽
  undoable : Bool
}

///|
pub fn SheetReply::to_json(self : SheetReply) -> Json {
  let o : Map[String, Json] = match self.edit {
    Add(name~) =>
      {
        "op": Json::string(sheet_op_name(AddSheet)),
        "sheet": Json::string(name),
      }
    Rename(from~, to~) =>
      {
        "op": Json::string(sheet_op_name(RenameSheet)),
        "sheet": Json::string(to),
        "from": Json::string(from),
      }
    Delete(name~) =>
      {
        "op": Json::string(sheet_op_name(DeleteSheet)),
        "sheet": Json::string(name),
      }
    Move(name~, from~, to~) =>
      {
        "op": Json::string(sheet_op_name(MoveSheet)),
        "sheet": Json::string(name),
        "from_index": Json::number(from.to_double()),
        "to_index": Json::number(to.to_double()),
      }
  }
  o["version"] = Json::number(self.version.to_double())
  o["sheets"] = Json::array(self.sheets.map(s => Json::string(s)))
  o["changed"] = Json::number(self.changed.to_double())
  o["comments_removed"] = Json::array(
    self.comments_removed.map(id => Json::string(id)),
  )
  o["undoable"] = Json::boolean(self.undoable)
  if self.layout is Some(l) {
    l.put_same(o)
  }
  Json::object(o)
}

///|
pub fn SheetReply::of_json(j : Json) -> Result[SheetReply, String] {
  guard j is Object(o) else {
    return Err("返事がオブジェクトでない")
  }
  guard o.get("sheet") is Some(String(sheet)) else {
    return Err("sheet が無い")
  }
  let op = match o.get("op") {
    Some(String(name)) =>
      [AddSheet, RenameSheet, DeleteSheet, MoveSheet]
      .iter()
      .find_first(op => sheet_op_name(op) == name)
    _ => None
  }
  let edit : @core.SheetEdit = match (op, o.get("from")) {
    (Some(AddSheet), _) => Add(name=sheet)
    (Some(RenameSheet), Some(String(from))) => Rename(from~, to=sheet)
    (Some(DeleteSheet), _) => Delete(name=sheet)
    (Some(MoveSheet), _) =>
      match (reply_int(o, "from_index"), reply_int(o, "to_index")) {
        (Ok(from), Ok(to)) => Move(name=sheet, from~, to~)
        (Err(m), _) | (_, Err(m)) => return Err(m)
      }
    _ => return Err("op と from を読めない")
  }
  let version = match reply_int(o, "version") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let changed = match reply_int(o, "changed") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let sheets = match list_of(o, "sheets", id_of_json("sheets")) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  let comments_removed = match
    list_of(o, "comments_removed", id_of_json("comments_removed")) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  guard o.get("undoable") is Some(True | False as u) else {
    return Err("undoable が真偽値でない")
  }
  Ok({
    version,
    edit,
    sheets,
    changed,
    comments_removed,
    layout: layout_of(j),
    undoable: u is True,
  })
}

///|
/// シートの名前が決まりに合わないか重なるときの、人に見せる理由。ほかの誤りは None。
/// サーバーのシートの口と `xcel new` が同じ文を出すために、ここに置く。
pub fn sheet_name_refusal(m : @core.ModelError) -> String? {
  match m {
    InvalidSheetName(n) =>
      Some(
        "シートの名前が決まりに合わない（1〜31 文字、\\ / ? * [ ] : を含まない、' で始まらず終わらない、History でない）: \{n}",
      )
    DuplicateSheetName(n) => Some("同じ名前のシートがある: \{n}")
    _ => None
  }
}
