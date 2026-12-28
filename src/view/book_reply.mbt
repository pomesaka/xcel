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
  /// サーバーのビルドの印（xcel-serve の実行ファイルの中身のハッシュ）。欄の無い返事（印を名乗らない前の版）は None。
  /// CLI は、これが組の xcel-serve の印と同じでなければ書き込みを送らない（cmd/xcel の build_mismatch）
  build : String?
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
  if self.build is Some(b) {
    o["build"] = Json::string(b)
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
  let sheets = match required_list(o, "sheets", sheet) {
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
  let build = match o.get("build") {
    None => None
    Some(String(b)) => Some(b)
    Some(_) => return Err("build が文字でない")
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
    build,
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

///|
/// POST /api/book/rename の返事。path は新しい xlsx の絶対パス、file はそのファイル名、moved は動かしたファイル
/// （元, 先。xlsx が先頭）。warning は、動かしたがサーバーの記録を書き直せなかったときの知らせ。
#derive(Eq, Debug)
pub(all) struct RenameReply {
  path : String
  file : String
  moved : Array[(String, String)]
  warning : String?
}

///|
pub fn RenameReply::to_json(self : RenameReply) -> Json {
  let o : Map[String, Json] = {
    "path": Json::string(self.path),
    "file": Json::string(self.file),
    "moved": Json::array(
      self.moved.map(m => { "from": Json::string(m.0), "to": Json::string(m.1) }),
    ),
  }
  if self.warning is Some(w) {
    o["warning"] = Json::string(w)
  }
  Json::object(o)
}

///|
pub fn RenameReply::of_json(j : Json) -> Result[RenameReply, String] {
  guard j is Object(o) else {
    return Err("返事がオブジェクトでない")
  }
  let { path, file, } = match RenamedEvent::of_json(j) {
    Ok(e) => e
    Err(m) => return Err(m)
  }
  guard o.get("moved") is Some(Array(list)) else {
    return Err("moved が配列でない")
  }
  let moved : Array[(String, String)] = []
  for m in list {
    guard m is Object(mo) &&
      reply_text(mo, "from") is Ok(from) &&
      reply_text(mo, "to") is Ok(to) else {
      return Err("moved の 1 件が {from, to} でない")
    }
    moved.push((from, to))
  }
  let warning = match o.get("warning") {
    None => None
    Some(String(w)) => Some(w)
    Some(_) => return Err("warning が文字でない")
  }
  Ok({ path, file, moved, warning, })
}

///|
/// event: renamed の data。開いているブックの新しい絶対パスとファイル名。名前の変更は版を上げない。
#derive(Eq, Debug)
pub(all) struct RenamedEvent {
  path : String
  file : String
}

///|
pub fn RenamedEvent::to_json(self : RenamedEvent) -> Json {
  { "path": Json::string(self.path), "file": Json::string(self.file) }
}

///|
pub fn RenamedEvent::of_json(j : Json) -> Result[RenamedEvent, String] {
  guard j is Object(o) else {
    return Err("data がオブジェクトでない")
  }
  let path = match reply_text(o, "path") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let file = match reply_text(o, "file") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  Ok({ path, file, })
}
