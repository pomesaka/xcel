///|
/// styles.xml を @core.StyleTable に読む。表示に使う項目（表示の形式、文字の太字と斜体と色、塗り、
/// 罫線、セルの書式と横の揃え、条件付き書式の差分の書式）だけを読み、横の揃えのほかの配置は読まない（部品のバイト列は残る）。
fn[P : PartSource] read_styles(
  archive : P,
  part : String,
  table : @core.StyleTable,
  warnings : Array[String],
) -> Unit raise XlsxError {
  let root = parse_part(archive, part)
  // indexedColors は塗りを #RRGGBB にするときだけ使うので、読めなくても開くのは止めず、既定のパレットにする。
  try read_indexed_colors(part, root) catch {
    e =>
      warnings.push(
        "indexedColors are not read, so the default palette is used: \{e}",
      )
  } noraise {
    indexed => table.set_colors({ ..table.colors(), indexed, })
  }
  if child(root, "numFmts") is Some(nfs) {
    for nf in children(nfs, "numFmt") {
      guard attr_int(part, nf, "numFmtId") is Some(id) &&
        nf.attr("formatCode") is Some(code) else {
        raise fail(part, "numFmt without numFmtId or formatCode")
      }
      table.set_num_fmt(id, code)
    }
  }
  let font_keys = []
  if child(root, "fonts") is Some(fonts) {
    table.fonts.clear()
    for f in children(fonts, "font") {
      table.fonts.push(read_font(part, f))
      font_keys.push(canonical(f, skip_child=xcel_font_child))
    }
  }
  if child(root, "fills") is Some(fills) {
    table.fills.clear()
    for f in children(fills, "fill") {
      table.fills.push(read_fill(part, f, false))
    }
  }
  let border_keys = []
  if child(root, "borders") is Some(borders) {
    table.borders.clear()
    for b in children(borders, "border") {
      table.borders.push(read_border(part, b))
      border_keys.push(
        canonical(b, skip_child=c => {
          local_name(c.name)
          is ("left" | "right" | "top" | "bottom" | "start" | "end")
        }),
      )
    }
  }
  let xf_keys = []
  if child(root, "cellXfs") is Some(xfs) {
    table.cell_formats.clear()
    for xf in children(xfs, "xf") {
      xf_keys.push(
        canonical(xf, skip_attr=(e, a) => {
          match (local_name(e), a) {
            (
              "xf",
              "numFmtId"
              | "fontId"
              | "fillId"
              | "applyNumberFormat"
              | "applyFont"
              | "applyFill"
              | "applyAlignment",
            ) => true
            ("alignment", "horizontal" | "vertical" | "wrapText") => true
            _ => false
          }
        }),
      )
      table.cell_formats.push({
        num_fmt_id: attr_int(part, xf, "numFmtId").unwrap_or(0),
        font_id: attr_int(part, xf, "fontId").unwrap_or(0),
        fill_id: attr_int(part, xf, "fillId").unwrap_or(0),
        border_id: attr_int(part, xf, "borderId").unwrap_or(0),
        horizontal: read_horizontal(part, xf, warnings),
        vertical: read_vertical(part, xf, warnings),
        wrap: child(xf, "alignment")
        .bind(a => a.attr("wrapText"))
        .map(v => v == "1" || v == "true")
        .unwrap_or(false),
      })
    }
  }
  table.set_kin(
    xfs=kin_of(xf_keys),
    fonts=kin_of(font_keys),
    borders=kin_of(border_keys),
  )
  if child(root, "dxfs") is Some(dxfs) {
    for d in children(dxfs, "dxf") {
      let font = child(d, "font")
      table.dxfs.push({
        num_fmt: child(d, "numFmt").bind(nf => nf.attr("formatCode")),
        bold: font.bind(f => flag(part, f, "b")),
        italic: font.bind(f => flag(part, f, "i")),
        font_color: match font.bind(f => child(f, "color")) {
          Some(c) => Some(read_color(part, c))
          None => None
        },
        fill: match child(d, "fill") {
          Some(f) => Some(read_fill(part, f, true))
          None => None
        },
      })
    }
  }
}

///|
/// xf の `<alignment horizontal>`。無ければ General。知らない綴りは開くのを止めず、General にして warnings に書く。
fn read_horizontal(
  part : String,
  xf : @xml.Element,
  warnings : Array[String],
) -> @core.HAlign {
  guard child(xf, "alignment").bind(a => a.attr("horizontal")) is Some(h) else {
    return General
  }
  match @core.HAlign::parse(h) {
    Some(a) => a
    None => {
      warnings.push(
        "\{part}: unknown horizontal alignment \{h}, shown as general",
      )
      General
    }
  }
}

///|
/// xf の `<alignment vertical>`。無ければ Bottom。知らない綴りは開くのを止めず、Bottom にして warnings に書く。
fn read_vertical(
  part : String,
  xf : @xml.Element,
  warnings : Array[String],
) -> @core.VAlign {
  guard child(xf, "alignment").bind(a => a.attr("vertical")) is Some(v) else {
    return Bottom
  }
  match @core.VAlign::parse(v) {
    Some(a) => a
    None => {
      warnings.push("\{part}: unknown vertical alignment \{v}, shown as bottom")
      Bottom
    }
  }
}

///|
/// `<border>`。左右は left と right か、start と end（Strict と新しい Excel の綴り）で書かれる。
fn read_border(part : String, b : @xml.Element) -> @core.Border raise XlsxError {
  let side = (names : Array[String]) => {
    for n in names {
      if child(b, n) is Some(e) {
        return read_border_side(part, e)
      }
    }
    None
  }
  {
    left: side(["left", "start"]),
    right: side(["right", "end"]),
    top: side(["top"]),
    bottom: side(["bottom"]),
  }
}

///|
/// 罫線の辺。style が無いか none なら None（Excel の空の `<left/>`）。
fn read_border_side(
  part : String,
  e : @xml.Element,
) -> @core.BorderSide? raise XlsxError {
  guard e.attr("style").bind(s => @core.LineStyle::parse(s)) is Some(style) else {
    return None
  }
  Some({
    style,
    color: match child(e, "color") {
      Some(c) => Some(read_color(part, c))
      None => None
    },
  })
}

///|
/// `<b/>` や `<b val="0"/>` のような真偽の子。無ければ None。
fn flag(
  part : String,
  e : @xml.Element,
  name : StringView,
) -> Bool? raise XlsxError {
  match child(e, name) {
    Some(c) => Some(attr_bool(part, c, "val", true))
    None => None
  }
}

///|
/// フォントの読み比べ（font_kin の組）から外す子。太字の `<b>`、斜体の `<i>` と、xcel が足したフォントに書く形の
/// 下線（`<u/>`）、文字の色（`<color rgb="FFRRGGBB"/>`）。これらだけが違うフォントは同じ組になり、中身（Font）が
/// 同じなら使い回す。外さないと、保存して開き直した後に同じ指定を当てるたびに、前に足したフォントを使い回せず
/// 足し直す。ほかの形（テーマの色、`val` のある下線、小文字の rgb）は組の違いとして残し、元のバイトの違うフォントを
/// 使い回さない。
fn xcel_font_child(c : @xml.Element) -> Bool {
  let attrs = c.attrs.map(a => (a.name, a.value()))
  match (local_name(c.name), attrs) {
    // 太字と斜体は、足したフォントでいつも書き直す（変わらなくても <b/> と <i/> の形にする）ので、形に依らず外す
    ("b" | "i", _) => true
    ("u", []) => true
    ("color", [("rgb", v)]) =>
      v.length() == 8 &&
      v.has_prefix("FF") &&
      v.iter().all(ch => ch is ('0'..<='9' | 'A'..<='F'))
    _ => false
  }
}

///|
/// `<u val>` の下線の種類。val を省けば一本線、`none` は下線なし。知らない val は一本線として読む（描くのは一本線。
/// 保存では、下線を替えないフォントの `<u>` は元のバイトのまま残る）。
fn read_underline(val : String?) -> @core.Underline? {
  match val {
    Some("none") => None
    Some("double") => Some(Double)
    Some("singleAccounting") => Some(SingleAccounting)
    Some("doubleAccounting") => Some(DoubleAccounting)
    _ => Some(Single)
  }
}

///|
fn read_font(part : String, f : @xml.Element) -> @core.Font raise XlsxError {
  {
    bold: flag(part, f, "b").unwrap_or(false),
    italic: flag(part, f, "i").unwrap_or(false),
    color: match child(f, "color") {
      Some(c) => Some(read_color(part, c))
      None => None
    },
    underline: child(f, "u").bind(u => read_underline(u.attr("val"))),
  }
}

///|
/// 塗り。条件付き書式の差分の書式（dxf）では、patternType を省くと solid で、色は bgColor に書かれる。
fn read_fill(
  part : String,
  f : @xml.Element,
  in_dxf : Bool,
) -> @core.Fill raise XlsxError {
  guard child(f, "patternFill") is Some(p) else {
    return if child(f, "gradientFill") is Some(_) {
      Other("gradient")
    } else {
      NoFill
    }
  }
  let pattern = p
    .attr("patternType")
    .unwrap_or(if in_dxf { "solid" } else { "none" })
  match pattern {
    "none" => NoFill
    "solid" => {
      let color = if in_dxf {
        match child(p, "bgColor") {
          Some(c) => Some(c)
          None => child(p, "fgColor")
        }
      } else {
        child(p, "fgColor")
      }
      match color {
        Some(c) => Solid(read_color(part, c))
        // 色を書かない solid は、既定の前景色（Excel では黒）
        None => Solid(Indexed(64))
      }
    }
    other => Other(other)
  }
}

///|
fn read_color(part : String, c : @xml.Element) -> @core.Color raise XlsxError {
  if attr_bool(part, c, "auto", false) {
    return Auto
  }
  if c.attr("rgb") is Some(rgb) {
    return Rgb(parse_argb(part, rgb))
  }
  if attr_int(part, c, "theme") is Some(t) {
    return Theme(t, attr_double(part, c, "tint").unwrap_or(0.0))
  }
  if attr_int(part, c, "indexed") is Some(i) {
    return Indexed(i)
  }
  Auto
}

///|
/// `FFRRGGBB`（ARGB）か `RRGGBB` を数にする。6 桁ならアルファを FF とする。
fn parse_argb(part : String, rgb : String) -> UInt32 raise XlsxError {
  match @core.parse_argb_hex(rgb) {
    Some(v) => v
    None => raise fail(part, "color \"\{rgb}\" is not ARGB")
  }
}

///|
/// styles.xml の `<colors><indexedColors>`。書かれていなければ None（既定のパレットを使う）。
fn read_indexed_colors(
  part : String,
  root : @xml.Element,
) -> Array[UInt32]? raise XlsxError {
  guard child(root, "colors").bind(c => child(c, "indexedColors")) is Some(ic) else {
    return None
  }
  let out = []
  for c in children(ic, "rgbColor") {
    guard c.attr("rgb") is Some(rgb) else {
      raise fail(part, "rgbColor without rgb")
    }
    out.push(parse_argb(part, rgb))
  }
  Some(out)
}

///|
/// clrScheme の子の順。core の ColorContext.theme はこの順で持つ。
let theme_color_names : Array[String] = [
  "dk1", "lt1", "dk2", "lt2", "accent1", "accent2", "accent3", "accent4", "accent5",
  "accent6", "hlink", "folHlink",
]

///|
/// theme1.xml の clrScheme の 12 色。色は `srgbClr val` か、システムの色 `sysClr` の `lastClr`。
/// 12 色のどれかが無いか、ほかの色の書き方（hslClr など）なら XlsxError。番号がずれた表を返さないため。
fn[P : PartSource] read_theme_colors(
  archive : P,
  part : String,
) -> Array[UInt32] raise XlsxError {
  let root = parse_part(archive, part)
  guard child(root, "themeElements").bind(e => child(e, "clrScheme"))
    is Some(scheme) else {
    raise fail(part, "no clrScheme")
  }
  theme_color_names.map(name => {
    guard child(scheme, name) is Some(slot) else {
      raise fail(part, "clrScheme without \{name}")
    }
    let value = match (child(slot, "srgbClr"), child(slot, "sysClr")) {
      (Some(c), _) => c.attr("val")
      (None, Some(c)) => c.attr("lastClr")
      (None, None) => None
    }
    guard value is Some(rgb) else {
      raise fail(part, "clrScheme \{name} has no srgbClr or sysClr lastClr")
    }
    parse_argb(part, rgb)
  })
}

///|
/// 項目ごとの組の番号。同じ鍵の項目は、最初にその鍵を持つ項目の位置を組の番号にする。
fn kin_of(keys : Array[String]) -> Array[Int32] {
  let first : Map[String, Int32] = Map([])
  keys.mapi((i, k) => {
    match first.get(k) {
      Some(j) => j
      None => {
        first.set(k, i)
        i
      }
    }
  })
}

///|
/// 要素を、属性の順と子の順に依らない文字にする。組の鍵に使う（モデルが持たない部分が同じかを見る）。
/// skip_attr は (要素の局所名, 属性の名前) で落とす属性、skip_child は落とす子。属性を持っていたのに全部落ちて、
/// 子も無い子（horizontal だけの `<alignment>`）は無いものとして扱う（`<u/>` のような空の子は残す）。空白だけの文字は落とす。
fn canonical(
  e : @xml.Element,
  skip_attr~ : (StringView, String) -> Bool = (_, _) => false,
  skip_child~ : (@xml.Element) -> Bool = _ => false,
) -> String {
  fn go(e : @xml.Element, top : Bool) -> String {
    let name = local_name(e.name)
    let attrs = e.attrs
      .filter(a => !skip_attr(name, a.name))
      .map(a => a.name + "=" + a.value())
    attrs.sort()
    let kids = []
    for n in e.children {
      match n {
        Element(c) =>
          if !(top && skip_child(c)) {
            let k = go(c, false)
            if k != "" {
              kids.push(k)
            }
          }
        Text(t) => if t.value().trim() != "" { kids.push("\"" + t.value()) }
        _ => ()
      }
    }
    kids.sort()
    if !top && !e.attrs.is_empty() && attrs.is_empty() && kids.is_empty() {
      return ""
    }
    "<" + name.to_owned() + " " + attrs.join(" ") + ">" + kids.join("") + "</>"
  }
  go(e, true)
}
