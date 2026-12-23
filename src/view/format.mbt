///|
/// POST /api/format と POST /api/set で 1 回に書けるセルの数の上限。列全体の選択（約 100 万セル）で、
/// 書式だけのセルをセルの数だけ作り、返事も同じ数だけ並べるのを避ける。貼り付けも同じ上限で断る。
pub let cell_write_limit : Int32 = 65536

///|
/// POST /api/format の本文。書式を当てるか、元に戻すかのどちらか。base は /api/set と同じ。
#derive(Eq, Debug)
pub(all) enum FormatBody {
  /// `{"sheet", "range", "num_fmt"?（書式の文字か番号）, "bold"?, "fill"?, "color"?, "underline"?, "align"?, "valign"?, "wrap"?,
  /// "border"?, "line"?, "border_color"?}`。
  /// 範囲の全部のセルに、書いた項目だけを当てる。罫線（border）は範囲に対する操作で、サーバーが @core.border_patches で
  /// セルごとの辺の替え方に開く（範囲の外隣のセルも替わる）。patch の border は使わない（読むときに入れない）
  Apply(
    sheet~ : String,
    range~ : @core.Range,
    patch~ : @core.FormatPatch,
    border~ : @core.RangeBorder?,
    base~ : Int32?,
  )
  /// `{"sheet", "restore": [{"at", "style", "expect"}]}`。今の書式の番号が expect のセルだけを style に戻す
  Restore(sheet~ : String, items~ : Array[StyleRestore], base~ : Int32?)
}

///|
/// 元に戻す 1 つのセル。style は戻す先の書式の番号、expect は書式を当てた後の番号（返事の style_after）。
#derive(Eq, Debug)
pub(all) struct StyleRestore {
  at : @core.CellRef
  style : Int32
  expect : Int32
}

///|
/// `"align"` の綴りから。受けるのは画面のボタンにある 4 つだけ。
pub fn parse_align(s : String) -> @core.HAlign? {
  match s {
    "general" => Some(General)
    "left" => Some(Left)
    "center" => Some(Center)
    "right" => Some(Right)
    _ => None
  }
}

///|
/// 横の揃えの綴り（parse_align の逆）。帯のボタンに無い揃え（繰り返し、両端など）は None。
pub fn align_name(a : @core.HAlign) -> String? {
  match a {
    General => Some("general")
    Left => Some("left")
    Center => Some("center")
    Right => Some("right")
    _ => None
  }
}

///|
/// `"valign"` の綴りから。受けるのは画面のボタンにある 3 つだけ（両端揃えと均等割り付けは読むだけで書けない）。
pub fn parse_valign(s : String) -> @core.VAlign? {
  @core.VAlign::parse(s).filter(v => valign_name(v) is Some(_))
}

///|
/// 縦の揃えの綴り（parse_valign の逆）。帯のボタンに無い揃え（両端揃え、均等割り付け）は None。
pub fn valign_name(v : @core.VAlign) -> String? {
  match v {
    Top | Center | Bottom => Some(v.to_attr())
    Justify | Distributed => None
  }
}

///|
/// `"fill"` の綴りから。`#RRGGBB`（大文字小文字を問わない）か `none`。
pub fn parse_fill(s : String) -> @core.FillPatch? {
  if s == "none" {
    return Some(ClearFill)
  }
  guard s.has_prefix("#") && s.length() == 7 else { return None }
  match @core.parse_argb_hex(s.exact_view(start=1)) {
    Some(v) => Some(SolidFill(Rgb(v)))
    None => None
  }
}

///|
/// `"color"` の綴りから。`#RRGGBB`（大文字小文字を問わない）か、自動の色に戻す `none`。
pub fn parse_font_color(s : String) -> @core.FontColorPatch? {
  match parse_fill(s) {
    Some(ClearFill) => Some(AutoColor)
    Some(SolidFill(c)) => Some(SetColor(c))
    None => None
  }
}

///|
/// 文字の色の替え方の綴り（parse_font_color の逆）。parse_font_color が作らない色（テーマや番号の色）は None。
pub fn font_color_name(c : @core.FontColorPatch) -> String? {
  match c {
    AutoColor => Some("none")
    SetColor(Rgb(v)) => Some(@core.rgb_hex(v))
    SetColor(_) => None
  }
}

///|
/// 本文を読む。範囲の大きさ、項目の綴り、書式の文字が読めるかをここで確かめる。
pub fn parse_format_body(j : Json) -> Result[FormatBody, String] {
  guard j is Object(o) else {
    return Err("本文は JSON のオブジェクトで書く")
  }
  guard o.get("sheet") is Some(String(sheet)) else {
    return Err("sheet にシートの名前を書く")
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
  let patch_keys = [
    "num_fmt", "bold", "fill", "color", "underline", "align", "valign", "wrap", "border",
    "line", "border_color",
  ]
  let has_patch = patch_keys.iter().any(k => o.contains(k))
  match (o.get("restore"), o.get("range")) {
    (Some(_), Some(_)) => Err("range と restore は一緒に書けない")
    (Some(Array(list)), None) => {
      if has_patch {
        return Err(
          "restore には num_fmt、bold、fill、color、underline、align、valign、wrap、border、line、border_color を書けない",
        )
      }
      guard list.length() <= cell_write_limit else {
        return Err("restore は \{cell_write_limit} セルまで")
      }
      let items = []
      let seen : Map[(Int32, Int32), Bool] = Map([])
      for e in list {
        guard e is Object(r) &&
          r.get("at") is Some(String(a1)) &&
          @core.CellRef::parse(a1) is Some(at) &&
          int_field(r, "style") is Some(style) &&
          int_field(r, "expect") is Some(expect) else {
          return Err(
            "restore の項目は {\"at\": \"B2\", \"style\": 番号, \"expect\": 番号}",
          )
        }
        // 同じセルを 2 回戻す指定は、どちらを当てるかが決まらないので断る
        if seen.contains((at.row, at.col)) {
          return Err("restore に同じセル \{at.to_a1()} が 2 回ある")
        }
        seen.set((at.row, at.col), true)
        items.push({ at, style, expect, })
      }
      Ok(Restore(sheet~, items~, base~))
    }
    (Some(_), None) => Err("restore は配列で書く")
    (None, Some(String(r))) => {
      guard @core.Range::parse(r) is Some(range) else {
        return Err("range に範囲（B2:D4 か B2）を書く")
      }

      guard has_patch else {
        return Err(
          "num_fmt、bold、fill、color、underline、align、valign、wrap、border のどれかを書く",
        )
      }
      // 番号が組み込みか numFmts にあるかは、ブックを見るサーバーが確かめる
      let num_fmt = match o.get("num_fmt").map(@core.NumFmtSpec::from_json) {
        None => None
        Some(Some(Code(code))) if code != "" => {
          if @core.NumFmt::parse(code) is Err(Unsupported(m) | Invalid(m)) {
            return Err("num_fmt の書式を読めない: \{code}（\{m}）")
          }
          Some(@core.NumFmtSpec::Code(code))
        }
        Some(Some(Builtin(n))) => Some(@core.NumFmtSpec::Builtin(n))
        Some(_) =>
          return Err(
            "num_fmt に表示の形式の文字（0.00 など）か番号を書く",
          )
      }
      let bold = match o.get("bold") {
        None => None
        Some(True) => Some(true)
        Some(False) => Some(false)
        Some(_) => return Err("bold は true か false")
      }
      let fill = match o.get("fill") {
        None => None
        Some(String(s)) =>
          match parse_fill(s) {
            Some(f) => Some(f)
            None => return Err("fill は #RRGGBB か none: \{s}")
          }
        Some(_) => return Err("fill は #RRGGBB か none")
      }
      let font_color = match o.get("color") {
        None => None
        Some(String(s)) =>
          match parse_font_color(s) {
            Some(c) => Some(c)
            None => return Err("color は #RRGGBB か none: \{s}")
          }
        Some(_) => return Err("color は #RRGGBB か none")
      }
      let underline = match o.get("underline") {
        None => None
        Some(True) => Some(true)
        Some(False) => Some(false)
        Some(_) => return Err("underline は true か false")
      }
      let horizontal = match o.get("align") {
        None => None
        Some(String(s)) =>
          match parse_align(s) {
            Some(h) => Some(h)
            None =>
              return Err(
                "align は general、left、center、right のどれか: \{s}",
              )
          }
        Some(_) =>
          return Err("align は general、left、center、right のどれか")
      }
      let vertical = match o.get("valign") {
        None => None
        Some(String(s)) =>
          match parse_valign(s) {
            Some(v) => Some(v)
            None =>
              return Err("valign は top、center、bottom のどれか: \{s}")
          }
        Some(_) => return Err("valign は top、center、bottom のどれか")
      }
      let wrap = match o.get("wrap") {
        None => None
        Some(True) => Some(true)
        Some(False) => Some(false)
        Some(_) => return Err("wrap は true か false")
      }
      let text = (key : String) => {
        match o.get(key) {
          None => Ok(None)
          Some(String(s)) => Ok(Some(s))
          Some(_) => Err(key + " は文字で書く")
        }
      }
      let border = match
        text("border").bind(b => {
          text("line").bind(l => {
            text("border_color").bind(c => parse_range_border(b, l, c))
          })
        }) {
        Ok(b) => b
        Err(m) => return Err(m)
      }
      // 罫線は範囲の外隣のセルも替え、返事の formatted に入る。元に戻すの restore が上限に収まるよう、外隣も数える
      let pad = if border is Some(_) { 2 } else { 0 }
      let n = (range.end.row - range.start.row + 1 + pad).to_int64() *
        (range.end.col - range.start.col + 1 + pad).to_int64()
      guard n <= cell_write_limit.to_int64() else {
        let what = if border is Some(_) {
          "（罫線は外隣の 1 行と 1 列も数える）"
        } else {
          ""
        }
        return Err(
          "range は \{cell_write_limit} セルまで\{what}（\{n} セルある）",
        )
      }
      Ok(
        Apply(
          sheet~,
          range~,
          patch={
            ..@core.FormatPatch::none(),
            num_fmt,
            bold,
            fill,
            horizontal,
            vertical,
            wrap,
            font_color,
            underline,
          },
          border~,
          base~,
        ),
      )
    }
    (None, Some(_)) => Err("range に範囲（B2:D4 か B2）を書く")
    (None, None) => Err("range か restore を書く")
  }
}

///|
/// 罫線の操作の名前（本文の border と CLI の --border）。
pub fn border_op_name(op : @core.BorderOp) -> String {
  match op {
    Bottom => "bottom"
    Top => "top"
    Left => "left"
    Right => "right"
    Outside => "outside"
    All => "all"
    NoBorder => "none"
  }
}

///|
/// border_op_name の逆。知らない名前は None。
pub fn parse_border_op(s : String) -> @core.BorderOp? {
  match s {
    "bottom" => Some(Bottom)
    "top" => Some(Top)
    "left" => Some(Left)
    "right" => Some(Right)
    "outside" => Some(Outside)
    "all" => Some(All)
    "none" => Some(NoBorder)
    _ => None
  }
}

///|
/// 罫線の線の名前（本文の line と CLI の --line）。
pub fn border_line_name(line : @core.BorderLine) -> String {
  match line {
    Thin => "thin"
    Medium => "medium"
  }
}

///|
/// border_line_name の逆。知らない名前は None。
pub fn parse_border_line(s : String) -> @core.BorderLine? {
  match s {
    "thin" => Some(Thin)
    "medium" => Some(Medium)
    _ => None
  }
}

///|
/// 本文の border、line、border_color（CLI の --border、--line、--border-color）を読む。どれも無ければ None。
/// line を省けば thin。border_color は #RRGGBB（大文字小文字を問わない）か、自動の色の none で、省けば自動の色。
/// 断るのは、名前と綴りの誤り、border の無い line と border_color、線を引かない border none と border_color の組。
pub fn parse_range_border(
  border : String?,
  line : String?,
  color : String?,
) -> Result[@core.RangeBorder?, String] {
  let line = match line {
    None => None
    Some(s) =>
      match parse_border_line(s) {
        Some(l) => Some(l)
        None => return Err("line は thin か medium: \{s}")
      }
  }
  // 外の None は書いていない、内の None は自動の色。綴りは文字の色（--color）と同じ
  let color : @core.Color?? = match color {
    None => None
    Some(s) =>
      match parse_font_color(s) {
        Some(AutoColor) => Some(None)
        Some(SetColor(c)) => Some(Some(c))
        None => return Err("border_color は #RRGGBB か none: \{s}")
      }
  }
  match border {
    None if line is Some(_) => Err("line は border と一緒に書く")
    None if color is Some(_) =>
      Err("border_color は border と一緒に書く")
    None => Ok(None)
    Some(s) =>
      match parse_border_op(s) {
        Some(NoBorder) if color is Some(_) =>
          Err(
            "border が none のときは線を引かないので、border_color を書けない",
          )
        Some(op) =>
          Ok(
            Some({
              op,
              line: line.unwrap_or(Thin),
              color: color.unwrap_or(None),
            }),
          )
        None =>
          Err(
            "border は bottom、top、left、right、outside、all、none のどれか: \{s}",
          )
      }
  }
}

///|
/// 本文の JSON。parse_format_body と対にする（CLI と画面が送る形）。
pub fn FormatBody::to_json(self : FormatBody) -> Json {
  let o : Map[String, Json] = Map([])
  let (sheet, base) = match self {
    Apply(sheet~, base~, ..) | Restore(sheet~, base~, ..) => (sheet, base)
  }
  o["sheet"] = Json::string(sheet)
  if base is Some(b) {
    o["base"] = Json::number(b.to_double())
  }
  match self {
    Apply(range~, patch~, border~, ..) => {
      o["range"] = Json::string(range.to_a1())
      if border is Some({ op, line, color, }) {
        o["border"] = Json::string(border_op_name(op))
        o["line"] = Json::string(border_line_name(line))
        // 自動の色は書かない（省けば自動）。parse_range_border が作らない色（テーマの色など）も送らない
        if color is Some(Rgb(v)) {
          o["border_color"] = Json::string(@core.rgb_hex(v))
        }
      }
      if patch.num_fmt is Some(spec) {
        o["num_fmt"] = spec.to_json()
      }
      if patch.bold is Some(b) {
        o["bold"] = Json::boolean(b)
      }
      match patch.fill {
        Some(ClearFill) => o["fill"] = Json::string("none")
        Some(SolidFill(Rgb(v))) => o["fill"] = Json::string(@core.rgb_hex(v))
        // parse_fill が作らない色（テーマの色など）は送らない
        _ => ()
      }
      // parse_font_color が作らない色（テーマの色など）は送らない
      if patch.font_color.bind(font_color_name) is Some(c) {
        o["color"] = Json::string(c)
      }
      if patch.underline is Some(u) {
        o["underline"] = Json::boolean(u)
      }
      if patch.horizontal.bind(align_name) is Some(a) {
        o["align"] = Json::string(a)
      }
      if patch.vertical.bind(valign_name) is Some(v) {
        o["valign"] = Json::string(v)
      }
      if patch.wrap is Some(w) {
        o["wrap"] = Json::boolean(w)
      }
    }
    Restore(items~, ..) =>
      o["restore"] = Json::array(
        items.map(r => {
          let j : Json = {
            "at": Json::string(r.at.to_a1()),
            "style": Json::number(r.style.to_double()),
            "expect": Json::number(r.expect.to_double()),
          }
          j
        }),
      )
  }
  Json::object(o)
}
