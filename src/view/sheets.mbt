///|
/// シートの編集の口の種類。口で決まる。
#derive(Eq, Debug)
pub(all) enum SheetOp {
  AddSheet
  RenameSheet
  DeleteSheet
}

///|
/// POST /api/sheets/add（`{"name"}`）、/api/sheets/rename（`{"sheet", "name"}`）、/api/sheets/delete（`{"sheet"}`）の本文。
/// どれも `"base"?: 読んだ版` を受ける。
#derive(Eq, Debug)
pub(all) enum SheetBody {
  Add(name~ : String, base~ : Int32?)
  Rename(sheet~ : String, name~ : String, base~ : Int32?)
  Delete(sheet~ : String, base~ : Int32?)
}

///|
/// 口の path。CLI が送る先と、サーバーが受ける口を sheet_route と対にして 1 か所で決める。
pub fn sheet_path(op : SheetOp) -> String {
  match op {
    AddSheet => "/api/sheets/add"
    RenameSheet => "/api/sheets/rename"
    DeleteSheet => "/api/sheets/delete"
  }
}

///|
pub fn sheet_route(path : String) -> SheetOp? {
  let ops = [AddSheet, RenameSheet, DeleteSheet]
  ops.search_by(op => sheet_path(op) == path).map(i => ops[i])
}

///|
/// 返事と SSE に書く操作の名前。
pub fn sheet_op_name(op : SheetOp) -> String {
  match op {
    AddSheet => "add"
    RenameSheet => "rename"
    DeleteSheet => "delete"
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
  }
  if base is Some(b) {
    o["base"] = Json::number(b.to_double())
  }
  Json::object(o)
}

///|
/// シートの口の返事と event: sheets の data のうち、当てた編集を表す欄（`op`、`sheet`、名前の変更なら `from`）。
/// サーバーが返事を組むときと、画面が sheet_edit_of_reply で読み戻すときの形を、ここ 1 か所で決める。
pub fn sheet_edit_fields(edit : @core.SheetEdit) -> Map[String, Json] {
  match edit {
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
  }
}

///|
/// sheet_edit_fields の逆。返事か event: sheets の data から、当てた編集を読む。読めなければ None。
pub fn sheet_edit_of_reply(j : Json) -> @core.SheetEdit? {
  guard j is Object(o) && o.get("sheet") is Some(String(sheet)) else {
    return None
  }
  let op = match o.get("op") {
    Some(String(name)) =>
      [AddSheet, RenameSheet, DeleteSheet]
      .iter()
      .find_first(op => sheet_op_name(op) == name)
    _ => None
  }
  match (op, o.get("from")) {
    (Some(AddSheet), _) => Some(Add(name=sheet))
    (Some(RenameSheet), Some(String(from))) => Some(Rename(from~, to=sheet))
    (Some(DeleteSheet), _) => Some(Delete(name=sheet))
    _ => None
  }
}
