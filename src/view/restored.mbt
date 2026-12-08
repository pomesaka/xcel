///|
/// 移動と並べ替えの返事の restored の skipped の 1 件。本文の restore（と、元に戻すときの控え）で書き戻さなかったもの。
/// JSON は、Cell が CellSkip の欄に sheet を足した形、Sheet が `{"sheet", "why": "invalid", "message"}`、
/// Part が `{"sheet"?, "part"}`、Formula が `{"sheet", "at"}`。
#derive(Eq, Debug)
pub(all) enum RestoreSkip {
  /// 書かなかったセル
  Cell(sheet~ : String, skip~ : CellSkip)
  /// シートを丸ごと書けなかった。message はその理由
  Sheet(sheet~ : String, message~ : String)
  /// 書き戻さなかった部品（結合、規則、名前など。名前はシートに属さないので sheet が None）。part は LayoutPart::name の綴り
  Part(sheet~ : String?, part~ : String)
  /// 書き戻さなかった式のセル
  Formula(sheet~ : String, at~ : @core.CellRef)
}

///|
/// 控えで書き戻さなかったもの（@core.NotRestored）から。
pub fn RestoreSkip::of_not_restored(n : @core.NotRestored) -> RestoreSkip {
  match n {
    Layout(sheet, part) => Part(sheet=Some(sheet), part=part.name())
    Names => Part(sheet=None, part="names")
    Formula(sheet, at) => Formula(sheet~, at~)
  }
}

///|
pub fn RestoreSkip::to_json(self : RestoreSkip) -> Json {
  match self {
    Cell(sheet~, skip~) => {
      let o = skip.fields()
      o["sheet"] = Json::string(sheet)
      Json::object(o)
    }
    Sheet(sheet~, message~) =>
      {
        "sheet": Json::string(sheet),
        "why": "invalid",
        "message": Json::string(message),
      }
    Part(sheet=Some(sheet), part~) =>
      { "sheet": Json::string(sheet), "part": Json::string(part) }
    Part(sheet=None, part~) => { "part": Json::string(part) }
    Formula(sheet~, at~) =>
      { "sheet": Json::string(sheet), "at": Json::string(at.to_a1()) }
  }
}

///|
pub fn RestoreSkip::of_json(j : Json) -> Result[RestoreSkip, String] {
  guard j is Object(o) else {
    return Err("restored の skipped の項目がオブジェクトでない")
  }
  let sheet = match o.get("sheet") {
    Some(String(s)) => Some(s)
    _ => None
  }
  match (sheet, o.get("why"), o.get("at"), o.get("part")) {
    (Some(s), Some(_), Some(_), _) =>
      CellSkip::of_json(j).map(skip => Cell(sheet=s, skip~))
    (Some(s), Some(String("invalid")), None, _) =>
      match o.get("message") {
        Some(String(message)) => Ok(Sheet(sheet=s, message~))
        _ => Err("restored の skipped の message が無い")
      }
    (_, None, None, Some(String(part))) => Ok(Part(sheet~, part~))
    (Some(s), None, Some(String(a)), None) =>
      match @core.CellRef::parse(a) {
        Some(at) => Ok(Formula(sheet=s, at~))
        None => Err("restored の skipped の at が番地でない")
      }
    _ => Err("restored の skipped の項目を読めない")
  }
}

///|
/// 移動と並べ替えの返事の restored。本文の restore を書いた結果（restore が無ければ空）。
/// `{"written": [Written の欄に sheet を足した形], "skipped": [RestoreSkip]}`
#derive(Eq, Debug)
pub(all) struct Restored {
  /// （シート, 書いたセル）
  written : Array[(String, Written)]
  skipped : Array[RestoreSkip]
}

///|
pub fn Restored::empty() -> Restored {
  { written: [], skipped: [], }
}

///|
pub fn Restored::to_json(self : Restored) -> Json {
  {
    "written": Json::array(
      self.written.map(w => {
        let o = w.1.fields()
        o["sheet"] = Json::string(w.0)
        Json::object(o)
      }),
    ),
    "skipped": Json::array(self.skipped.map(k => k.to_json())),
  }
}

///|
pub fn Restored::of_json(j : Json) -> Result[Restored, String] {
  guard j is Object(o) else {
    return Err("restored がオブジェクトでない")
  }
  let written_one = (w : Json) => {
    match w {
      Object({ "sheet": String(s), .. }) => Written::of_json(w).map(x => (s, x))
      _ => Err("restored の written に sheet が無い")
    }
  }
  let written = match list_of(o, "written", written_one) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  let skipped = match list_of(o, "skipped", RestoreSkip::of_json) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  Ok({ written, skipped, })
}
