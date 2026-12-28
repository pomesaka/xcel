///|
/// `xcel read --with-format` のセルの書式。既定の値の項目は書かず、何も無ければ None。
/// `{"bold"?, "italic"?, "underline"?, "fill"?, "color"?, "horizontal"?, "vertical"?, "wrap"?, "num_fmt"?,
///   "border"?: {"top"?, "bottom"?, "left"?, "right"?: {"line", "color"?}}}`
/// 色は `#RRGGBB`（テーマの色は解いた色。解けなければ書かない）。揃えと線の綴りは xlsx の属性の値（`format` の `--align` と
/// `--line` が受ける綴りと同じ）。標準の揃え（横の general、縦の bottom）、General の形式は書かない。
pub fn format_json(wb : @core.Workbook, style : Int32) -> Json? {
  guard style != 0 else { return None }
  let st = wb.styles
  let colors = st.colors()
  let l = look_of(st, style)
  let o : Map[String, Json] = Map([])
  let flag = (key : String, on : Bool) => if on { o[key] = Json::boolean(true) }
  flag("bold", l.font.bold)
  flag("italic", l.font.italic)
  flag("underline", l.font.underline is Some(_))
  if l.fill_hex(colors) is Some(h) {
    o["fill"] = Json::string(h)
  }
  if l.font.color.bind(c => c.to_hex(colors)) is Some(h) {
    o["color"] = Json::string(h)
  }
  if l.horizontal != General {
    o["horizontal"] = Json::string(l.horizontal.to_attr())
  }
  if l.vertical != Bottom {
    o["vertical"] = Json::string(l.vertical.to_attr())
  }
  flag("wrap", l.wrap)
  match st.num_fmt_code(l.num_fmt_id) {
    Some(code) if code != "General" => o["num_fmt"] = Json::string(code)
    _ => ()
  }
  let border : Map[String, Json] = Map([])
  let side = (key : String, s : @core.BorderSide?) => {
    guard s is Some(side) else { return }
    let j : Map[String, Json] = { "line": Json::string(side.style.to_attr()) }
    if side.color.bind(c => c.to_hex(colors)) is Some(h) {
      j["color"] = Json::string(h)
    }
    border[key] = Json::object(j)
  }
  side("top", l.border.top)
  side("bottom", l.border.bottom)
  side("left", l.border.left)
  side("right", l.border.right)
  if !border.is_empty() {
    o["border"] = Json::object(border)
  }
  if o.is_empty() {
    None
  } else {
    Some(Json::object(o))
  }
}
