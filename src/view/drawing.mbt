///|
/// `xcel drawing` の答えと、`xcel sheets` の図の数。形は docs/agent-guide.md の「図を読む」にある。
/// 図の値は src/drawing の型で、xlsx の Book::drawing が作る（ReadSource の drawing）。

///|
/// `xcel drawing` の出力。sheet を省けば、図のあるシートだけを並べる。
/// graph が真なら、図を構成図として読んだ形（graph_json）で並べる。
fn drawing_json(
  src : ReadSource,
  sheet : String?,
  graph : Bool,
) -> Json raise ReadError {
  let one = (name : String, d : @drawing.SheetDrawing) => {
    if graph {
      graph_json(name, d.graph())
    } else {
      {
        "sheet": Json::string(name),
        "objects": Json::array(d.items.map(item_json)),
      }
    }
  }
  let names = match sheet {
    Some(_) => [sheet_named(src.book, sheet).name()]
    None => src.book.sheets().map(s => s.name())
  }
  let sheets : Array[Json] = []
  for name in names {
    let d = (src.drawing)(name) catch {
      e =>
        raise ReadError(
          "シート \{name} の図の部品が読めない: \{e}",
        )
    }
    match d {
      // --sheet を省いたときは、図の無い部品（Excel が図を全部消した後に残す空の部品）のシートを出さない
      Some(d) if sheet is Some(_) || !d.items.is_empty() =>
        sheets.push(one(name, d))
      _ if sheet is Some(_) => sheets.push(one(name, { items: [], }))
      _ => ()
    }
  }
  let o : Map[String, Json] = { "sheets": Json::array(sheets) }
  // 使われない画像を決めるには全部のシートの図を読む。ほかのシートの図が読めなくても、頼まれたシートの答えは返す
  let media : Result[Array[String], Error] = Ok((src.unplaced_media)()) catch {
    e => Err(e)
  }
  match media {
    Ok(media) =>
      o["unplaced_media"] = Json::array(media.map(m => Json::string(m)))
    Err(e) => {
      o["unplaced_media"] = Json::null()
      o["unplaced_media_error"] = Json::string("\{e}")
    }
  }
  Json::object(o)
}

///|
/// `xcel drawing` の答えの、画像の部品の名前（図とグループの子の media、unplaced_media）。重ねず、出てきた順。
/// 答えの形は drawing_json と item_json が決めるので、読む決まりもここに置く。形が違えば Err（理由）。
pub fn drawing_reply_media(reply : Json) -> Result[Array[String], String] {
  let out : Array[String] = []
  let add = (m : String) => if !out.contains(m) { out.push(m) }
  fn walk(
    objects : Array[Json],
    add : (String) -> Unit,
  ) -> Result[Unit, String] {
    for o in objects {
      guard o is Object(o) else { return Err("図が object でない") }
      match o.get("media") {
        None | Some(Null) => ()
        Some(String(m)) => add(m)
        Some(_) => return Err("media が文字でない")
      }
      match o.get("children") {
        None => ()
        Some(Array(c)) =>
          match walk(c, add) {
            Ok(_) => ()
            Err(e) => return Err(e)
          }
        Some(_) => return Err("children が配列でない")
      }
    }
    Ok(())
  }

  guard reply is Object(r) && r.get("sheets") is Some(Array(sheets)) else {
    return Err("sheets の無い答え")
  }
  for s in sheets {
    // 部品の形（objects。グループの子は children）か、構成図の形（nodes。グループの子も平らに並ぶ）
    let objects = match s {
      Object(s) =>
        match (s.get("objects"), s.get("nodes")) {
          (Some(Array(o)), None) | (None, Some(Array(o))) => o
          _ => return Err("objects か nodes の無いシート")
        }
      _ => return Err("シートが object でない")
    }
    match walk(objects, add) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  match r.get("unplaced_media") {
    Some(Array(list)) =>
      for m in list {
        guard m is String(m) else {
          return Err("unplaced_media が文字でない")
        }
        add(m)
      }
    Some(Null) => ()
    _ => return Err("unplaced_media の無い答え")
  }
  Ok(out)
}

///|
/// `xcel sheets` の "drawing"。図の無いシート（部品が無いか、Excel が図を全部消した後に残す空の部品）は null、
/// 読めなければ {"error"}（sheets は止めない）。
fn drawing_counts_json(src : ReadSource, sheet : String) -> Json {
  let d = (src.drawing)(sheet) catch {
    e => return { "error": Json::string("\{e}") }
  }
  match d {
    None => Json::null()
    Some(d) if d.items.is_empty() => Json::null()
    Some(d) => {
      let c = d.counts()
      {
        "shapes": Json::number(c.shapes.to_double()),
        "connectors": Json::number(c.connectors.to_double()),
        "pictures": Json::number(c.pictures.to_double()),
        "groups": Json::number(c.groups.to_double()),
        "charts": Json::number(c.charts.to_double()),
        "other": Json::number(c.other.to_double()),
      }
    }
  }
}

///|
fn item_json(item : @drawing.Item) -> Json {
  let o : Map[String, Json] = {
    "id": opt_int(item.id),
    "name": Json::string(item.name),
    "descr": Json::string(item.descr),
  }
  if item.anchor is Some(a) {
    o["anchor"] = anchor_json(a)
  }
  o["box"] = match item.box {
    Some(b) => { "x": emu(b.x), "y": emu(b.y), "w": emu(b.w), "h": emu(b.h) }
    None => Json::null()
  }
  o["rot"] = Json::number(item.rot.to_double() / 60000.0)
  let text = (v : String?) => {
    match v {
      Some(s) => Json::string(s)
      None => Json::null()
    }
  }
  let kind = match item.body {
    Shape(geom~, text=t, fill~, line~, media~) => {
      o["geom"] = text(geom)
      o["text"] = Json::string(t)
      o["fill"] = paint_json(fill)
      o["line"] = paint_json(line)
      o["media"] = text(media)
      "shape"
    }
    Connector(geom~, start~, end~, arrow~, line~) => {
      o["geom"] = text(geom)
      o["start"] = end_json(start)
      o["end"] = end_json(end)
      o["arrow"] = Json::string(
        match arrow {
          NoArrow => "none"
          AtStart => "start"
          AtEnd => "end"
          Both => "both"
        },
      )
      o["line"] = paint_json(line)
      "connector"
    }
    Picture(media~) => {
      o["media"] = text(media)
      "picture"
    }
    Group(children~) => {
      o["children"] = Json::array(children.map(item_json))
      "group"
    }
    Chart(title~) => {
      o["title"] = text(title)
      "chart"
    }
    Graphic(uri~) => {
      o["uri"] = Json::string(uri)
      "graphic"
    }
  }
  o["kind"] = Json::string(kind)
  Json::object(o)
}

///|
/// EMU の数。Int64 を JSON の数にする（シートの大きさの EMU は 2^53 より十分小さい）。
fn emu(v : Int64) -> Json {
  Json::number(v.to_double())
}

///|
fn anchor_json(a : @drawing.Anchor) -> Json {
  let cell = (c : @core.CellRef?) => {
    match c {
      Some(c) => Json::string(c.to_a1())
      None => Json::null()
    }
  }
  let (kind, from, to) = match a {
    TwoCell(from~, to~) => ("two_cell", Some(from), Some(to))
    OneCell(from~, to~) => ("one_cell", Some(from), to)
    Absolute => ("absolute", None, None)
  }
  { "kind": Json::string(kind), "from": cell(from), "to": cell(to) }
}

///|
fn end_json(e : @drawing.End) -> Json {
  let int = (v : Int32?) => {
    match v {
      Some(n) => Json::number(n.to_double())
      None => Json::null()
    }
  }
  {
    "shape": int(e.shape),
    "site": int(e.site),
    "at": match e.at {
      Some((x, y)) => Json::array([emu(x), emu(y)])
      None => Json::null()
    },
  }
}

///|
fn paint_json(p : @drawing.Paint?) -> Json {
  let text = (v : String?) => {
    match v {
      Some(s) => Json::string(s)
      None => Json::null()
    }
  }
  match p {
    None => Json::null()
    Some(NoPaint) => { "type": Json::string("none") }
    Some(Solid(rgb~, scheme~)) =>
      {
        "type": Json::string("solid"),
        "rgb": text(rgb),
        "scheme": text(scheme),
      }
    Some(Other(kind~)) =>
      { "type": Json::string("other"), "kind": Json::string(kind) }
  }
}

///|
/// 距離（EMU）を pt の数にする。小数 1 桁。
fn pt(v : Int64) -> Json {
  Json::number(
    (v.to_double() / @drawing.EMU_PER_PT.to_double() * 10.0).round() / 10.0,
  )
}

///|
fn opt_int(v : Int32?) -> Json {
  match v {
    Some(n) => Json::number(n.to_double())
    None => Json::null()
  }
}

///|
fn point_json(p : (Int64, Int64)?) -> Json {
  match p {
    Some((x, y)) => Json::array([emu(x), emu(y)])
    None => Json::null()
  }
}

///|
/// `xcel drawing --as graph` の 1 つのシート。形は docs/agent-guide.md の「図を構成図として読む」にある。
fn graph_json(name : String, g : @drawing.Graph) -> Json {
  // 図の欄は「図を読む」の形（item_json）のまま。グループの子は nodes に平らに並ぶので children は出さない
  let node = (n : @drawing.Node) => {
    guard item_json(n.item) is Object(o) else { abort("item_json は object") }
    o.remove("children")
    o["parents"] = Json::array(n.parents.map(opt_int))
    if n.labels is Some(labels) {
      o["labels"] = Json::array(
        labels.map(l => {
          "id": Json::number(l.id.to_double()),
          "text": Json::string(l.text),
          "distance": pt(l.distance),
          "side": Json::string(
            match l.side {
              Below => "below"
              Above => "above"
              Left => "left"
              Right => "right"
              Over => "over"
            },
          ),
          "same_group": Json::boolean(l.same_group),
          "marker": Json::boolean(l.marker),
        }),
      )
    }
    Json::object(o)
  }
  let path_end = (e : @drawing.PathEnd) => {
    let o : Map[String, Json] = {
      "at": point_json(e.at),
      "glued": opt_int(e.glued),
      "candidates": Json::array(
        e.candidates.map(c => {
          "id": Json::number(c.id.to_double()),
          "distance": pt(c.distance),
          "inside": Json::boolean(c.inside),
          "marker": Json::boolean(c.marker),
        }),
      ),
    }
    if e.junction is Some(j) {
      o["junction"] = Json::number(j.to_double())
    }
    Json::object(o)
  }
  {
    "sheet": Json::string(name),
    "nodes": Json::array(g.nodes.map(node)),
    "edges": Json::array(
      g.edges.map(e => {
        "segments": Json::array(e.segments.map(opt_int)),
        "from": path_end(e.from),
        "to": path_end(e.to),
        "arrow": Json::string(
          match e.arrow {
            NoHead => "none"
            AtTo => "end"
            BothEnds => "both"
          },
        ),
        "inner_arrows": Json::number(e.inner_arrows.to_double()),
        "gaps": Json::array(e.gaps.map(pt)),
      }),
    ),
    "junctions": Json::array(
      g.junctions.map(j => {
        "at": point_json(Some(j.at)),
        "segments": Json::array(j.segments.map(opt_int)),
      }),
    ),
  }
}
