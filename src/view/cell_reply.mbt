///|
/// 書式の帯に出す、打つ先のセルの書式（GET /api/cell の format）。CellFormatView を帯のボタンの形に写したもの。
/// `{"bold", "fill": "#RRGGBB" | null, "align": parse_align の綴り | null, "valign": parse_valign の綴り | null,
/// "num_fmt": 文字 | null}`
#derive(Eq, Debug)
pub(all) struct FormatShown {
  bold : Bool
  /// 単色の塗りの `#RRGGBB`。塗りが無ければ None
  fill : String?
  /// 横の揃え。帯のボタンに無い揃え（繰り返し、両端など）は None
  align : @core.HAlign?
  /// 縦の揃え。帯のボタンに無い揃え（両端揃え、均等割り付け）は None
  valign : @core.VAlign?
  /// 表示の形式の文字。番号がどこにも無い書式は None
  num_fmt : String?
}

///|
pub fn CellFormatView::shown(self : CellFormatView) -> FormatShown {
  {
    bold: self.bold,
    fill: self.fill,
    align: if align_name(self.horizontal) is Some(_) {
      Some(self.horizontal)
    } else {
      None
    },
    valign: if valign_name(self.vertical) is Some(_) {
      Some(self.vertical)
    } else {
      None
    },
    num_fmt: self.num_fmt,
  }
}

///|
pub fn FormatShown::to_json(self : FormatShown) -> Json {
  let text = (s : String?) => {
    match s {
      Some(t) => Json::string(t)
      None => Json::null()
    }
  }
  {
    "bold": Json::boolean(self.bold),
    "fill": text(self.fill),
    "align": text(self.align.bind(align_name)),
    "valign": text(self.valign.bind(valign_name)),
    "num_fmt": text(self.num_fmt),
  }
}

///|
pub fn FormatShown::of_json(j : Json) -> Result[FormatShown, String] {
  guard j is Object(o) && o.get("bold") is Some(True | False as b) else {
    return Err("format の bold が無い")
  }
  let text = (key : String) => {
    match o.get(key) {
      Some(String(t)) => Ok(Some(t))
      None | Some(Null) => Ok(None)
      Some(_) => Err("format の \{key} が文字でない")
    }
  }
  let align = match text("align") {
    Ok(None) => None
    Ok(Some(a)) =>
      match parse_align(a) {
        Some(h) => Some(h)
        None => return Err("format の align を読めない: " + a)
      }
    Err(m) => return Err(m)
  }
  let valign = match text("valign") {
    Ok(None) => None
    Ok(Some(v)) =>
      match parse_valign(v) {
        Some(x) => Some(x)
        None => return Err("format の valign を読めない: " + v)
      }
    Err(m) => return Err(m)
  }
  match (text("fill"), text("num_fmt")) {
    (Ok(fill), Ok(num_fmt)) =>
      Ok({ bold: b is True, fill, align, valign, num_fmt, })
    (Err(m), _) | (_, Err(m)) => Err(m)
  }
}

///|
/// GET /api/cell の返事。サーバーは to_json で書き、画面は of_json で読む。
/// validation は @view.validation_json の形（画面が入力規則として読む）、note は @view.note_json の形（画面が札に出す）。
#derive(Eq, Debug)
pub(all) struct CellReply {
  at : @core.CellRef
  /// 数式バーに出す文字
  input : String
  format : FormatShown
  version : Int32
  validation : Json?
  note : Json?
  /// セルのリンクの行き先（cell_link で決めたもの）。開いてよいかは画面が link_target で決める
  link : String?
  /// Google の書き出しの包みの式なら、元の式
  google : GoogleOriginal?
}

///|
pub fn CellReply::to_json(self : CellReply) -> Json {
  let o : Map[String, Json] = {
    "at": Json::string(self.at.to_a1()),
    "input": Json::string(self.input),
    "format": self.format.to_json(),
    "version": Json::number(self.version.to_double()),
  }
  if self.validation is Some(v) {
    o["validation"] = v
  }
  if self.note is Some(n) {
    o["note"] = n
  }
  if self.link is Some(l) {
    o["link"] = Json::string(l)
  }
  if self.google is Some(g) {
    o["google"] = g.to_json()
  }
  Json::object(o)
}

///|
pub fn CellReply::of_json(j : Json) -> Result[CellReply, String] {
  guard j is Object(o) else {
    return Err("返事がオブジェクトでない")
  }
  guard o.get("at") is Some(String(a)) && @core.CellRef::parse(a) is Some(at) else {
    return Err("at が番地でない")
  }
  guard o.get("input") is Some(String(input)) else {
    return Err("input が無い")
  }
  guard o.get("version") is Some(Number(v, ..)) else {
    return Err("version が無い")
  }
  let format = match o.get("format") {
    Some(f) =>
      match FormatShown::of_json(f) {
        Ok(f) => f
        Err(m) => return Err(m)
      }
    None => return Err("format が無い")
  }
  let link = match o.get("link") {
    None => None
    Some(String(l)) => Some(l)
    Some(_) => return Err("link が文字でない")
  }
  let google = match o.get("google") {
    None => None
    Some(g) =>
      match GoogleOriginal::of_json(g) {
        Some(g) => Some(g)
        None => return Err("google を読めない")
      }
  }
  Ok({
    at,
    input,
    format,
    version: v.to_int(),
    validation: o.get("validation"),
    note: o.get("note"),
    link,
    google,
  })
}
