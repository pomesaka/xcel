///|
/// xlsx のメモとスレッドのコメント（Cell::note）を、画面と CLI に出す形。
/// `{"kind": "memo"|"thread", "entries": [{"author", "at"?, "text"}]}`。thread の先頭が最初の書き込みで、後ろが返信。
pub fn note_json(n : @core.Note) -> Json {
  let entry = (e : @core.NoteEntry) => {
    let o : Map[String, Json] = {
      "author": Json::string(e.author),
      "text": Json::string(e.text),
    }
    if e.at is Some(at) {
      o["at"] = Json::string(at)
    }
    Json::object(o)
  }
  let (kind, entries) = match n {
    Memo(e) => ("memo", [e])
    Thread(list) => ("thread", list)
  }
  { "kind": Json::string(kind), "entries": Json::array(entries.map(entry)) }
}

///|
/// シートの、範囲（無ければ全部）に掛かるメモ。行の順に `{"ref", note_json の欄}` を並べる。
pub fn notes_json(sheet : @core.Sheet, range? : @core.Range) -> Json {
  let out : Array[Json] = []
  for pair in sheet.content_cells() {
    let (at, cell) = pair
    guard cell.note is Some(n) else { continue }
    if range is Some(r) && !r.contains(at) {
      continue
    }
    guard note_json(n) is Object(o) else { continue }
    o["ref"] = Json::string(at.to_a1())
    out.push(Json::object(o))
  }
  Json::array(out)
}
