///|
/// GET /api/book の返事のシート 1 つ。hidden は隠したシート（hidden と veryHidden）。
#derive(Eq, Debug)
pub(all) struct BookSheet {
  name : String
  hidden : Bool
}

///|
/// GET /api/book の返事。サーバーは to_json で書き、画面と CLI は of_json で読む。
/// `{"file", "path": 絶対パス | null, "sheets": [{"name", "hidden"}], "circular", "active"?, "version", "saved_version",
/// "agent_writes", "date1904", "today", "can_format"}`。
#derive(Eq, Debug)
pub(all) struct BookReply {
  /// 画面の題に出すファイルの名前
  file : String
  /// 開いたファイルの絶対パス。--demo のブックは None。CLI はこれで、動いているサーバーが同じブックを開いているかを決める
  path : String?
  sheets : Array[BookSheet]
  /// circular_json の形
  circular : Json
  /// 開いたときに選ばれていたシートの今の名前。消されていれば None。画面は、URL にシートの指定が無ければこれを開く
  active : String?
  version : Int32
  saved_version : Int32
  /// エージェントの見ていない書き込みの数（帯のボタンの件数）
  agent_writes : Int32
  /// 打った日付を 1904 年基準のシリアル値にするか
  date1904 : Bool
  /// サーバーの今日（1900 年基準の整数のシリアル値）。年を省いて打った日付の年にする
  today : Int32
  /// 書式を変えられるか（styles.xml の有るブック）。偽なら、書式の口は 409 で断る
  can_format : Bool
}

///|
pub fn BookReply::to_json(self : BookReply) -> Json {
  let o : Map[String, Json] = {
    "file": Json::string(self.file),
    "path": match self.path {
      Some(p) => Json::string(p)
      None => Json::null()
    },
    "sheets": Json::array(
      self.sheets.map(s => {
        "name": Json::string(s.name),
        "hidden": Json::boolean(s.hidden),
      }),
    ),
    "circular": self.circular,
    "version": Json::number(self.version.to_double()),
    "saved_version": Json::number(self.saved_version.to_double()),
    "agent_writes": Json::number(self.agent_writes.to_double()),
    "date1904": Json::boolean(self.date1904),
    "today": Json::number(self.today.to_double()),
    "can_format": Json::boolean(self.can_format),
  }
  if self.active is Some(a) {
    o["active"] = Json::string(a)
  }
  Json::object(o)
}

///|
pub fn BookReply::of_json(j : Json) -> Result[BookReply, String] {
  guard j is Object(o) else {
    return Err("返事がオブジェクトでない")
  }
  let text = (key : String) => reply_text(o, key)
  let int = (key : String) => reply_int(o, key)
  let flag = (key : String) => {
    match o.get(key) {
      Some(True) => Ok(true)
      Some(False) => Ok(false)
      _ => Err("\{key} が真偽でない")
    }
  }
  let file = match text("file") {
    Ok(f) => f
    Err(m) => return Err(m)
  }
  let path = match o.get("path") {
    Some(Null) => None
    Some(String(p)) => Some(p)
    _ => return Err("path が文字でも null でもない")
  }
  let sheet = (s : Json) => {
    match s {
      Object({ "name": String(name), "hidden": True, .. }) =>
        Ok(BookSheet::{ name, hidden: true, })
      Object({ "name": String(name), "hidden": False, .. }) =>
        Ok(BookSheet::{ name, hidden: false, })
      _ => Err("sheets の項目を読めない")
    }
  }
  // list_of は欄が無ければ空にするが、シートの並びは必ず書く（無ければシートの無いブックと取り違える）
  guard o.get("sheets") is Some(Array(_)) else {
    return Err("sheets が並びでない")
  }
  let sheets = match list_of(o, "sheets", sheet) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  guard o.get("circular") is Some(circular) else {
    return Err("circular が無い")
  }
  let active = match o.get("active") {
    None => None
    Some(String(a)) => Some(a)
    Some(_) => return Err("active が文字でない")
  }
  let version = match int("version") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let saved_version = match int("saved_version") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let agent_writes = match int("agent_writes") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let date1904 = match flag("date1904") {
    Ok(b) => b
    Err(m) => return Err(m)
  }
  let today = match int("today") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let can_format = match flag("can_format") {
    Ok(b) => b
    Err(m) => return Err(m)
  }
  Ok({
    file,
    path,
    sheets,
    circular,
    active,
    version,
    saved_version,
    agent_writes,
    date1904,
    today,
    can_format,
  })
}

///|
/// POST /api/save の返事（200 のとき）。`{"saved": 書いた先の絶対パス, "version", "saved_version", "full_calc_on_load"}`。
/// version と saved_version はどちらも書いた版（書くのを待つ間に通った書き込みはファイルに入っていない）。
/// full_calc_on_load は、Excel が開いたときに全部を計算し直す印を付けたか。
#derive(Eq, Debug)
pub(all) struct SaveReply {
  saved : String
  version : Int32
  full_calc_on_load : Bool
}

///|
pub fn SaveReply::to_json(self : SaveReply) -> Json {
  {
    "saved": Json::string(self.saved),
    "version": Json::number(self.version.to_double()),
    "saved_version": Json::number(self.version.to_double()),
    "full_calc_on_load": Json::boolean(self.full_calc_on_load),
  }
}

///|
pub fn SaveReply::of_json(j : Json) -> Result[SaveReply, String] {
  guard j is Object(o) else {
    return Err("返事がオブジェクトでない")
  }
  let saved = match reply_text(o, "saved") {
    Ok(s) => s
    Err(m) => return Err(m)
  }
  let version = match reply_int(o, "version") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  match reply_int(o, "saved_version") {
    Ok(v) if v == version => ()
    Ok(_) => return Err("saved_version が version と違う")
    Err(m) => return Err(m)
  }
  let full_calc_on_load = match o.get("full_calc_on_load") {
    Some(True) => true
    Some(False) => false
    _ => return Err("full_calc_on_load が真偽でない")
  }
  Ok({ saved, version, full_calc_on_load, })
}

///|
/// event: saved の data。保存した後の今の版と、最後に保存した版。保存は版を上げない。
#derive(Eq, Debug)
pub(all) struct SavedEvent {
  version : Int32
  saved_version : Int32
}

///|
pub fn SavedEvent::to_json(self : SavedEvent) -> Json {
  {
    "version": Json::number(self.version.to_double()),
    "saved_version": Json::number(self.saved_version.to_double()),
  }
}

///|
pub fn SavedEvent::of_json(j : Json) -> Result[SavedEvent, String] {
  guard j is Object(o) else {
    return Err("data がオブジェクトでない")
  }
  let version = match reply_int(o, "version") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let saved_version = match reply_int(o, "saved_version") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  Ok({ version, saved_version, })
}
