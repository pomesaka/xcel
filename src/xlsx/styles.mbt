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
  if child(root, "fonts") is Some(fonts) {
    table.fonts.clear()
    for f in children(fonts, "font") {
      table.fonts.push(read_font(part, f))
    }
  }
  if child(root, "fills") is Some(fills) {
    table.fills.clear()
    for f in children(fills, "fill") {
      table.fills.push(read_fill(part, f, false))
    }
  }
  if child(root, "borders") is Some(borders) {
    table.borders.clear()
    for b in children(borders, "border") {
      table.borders.push(read_border(part, b))
    }
  }
  if child(root, "cellXfs") is Some(xfs) {
    table.cell_formats.clear()
    for xf in children(xfs, "xf") {
      table.cell_formats.push({
        num_fmt_id: attr_int(part, xf, "numFmtId").unwrap_or(0),
        font_id: attr_int(part, xf, "fontId").unwrap_or(0),
        fill_id: attr_int(part, xf, "fillId").unwrap_or(0),
        border_id: attr_int(part, xf, "borderId").unwrap_or(0),
        horizontal: read_horizontal(part, xf, warnings),
      })
    }
  }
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
fn read_font(part : String, f : @xml.Element) -> @core.Font raise XlsxError {
  {
    bold: flag(part, f, "b").unwrap_or(false),
    italic: flag(part, f, "i").unwrap_or(false),
    color: match child(f, "color") {
      Some(c) => Some(read_color(part, c))
      None => None
    },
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
  guard rgb.length() == 8 || rgb.length() == 6 else {
    raise fail(part, "color \"\{rgb}\" is not ARGB")
  }
  let mut v : UInt32 = 0
  for ch in rgb {
    let d = match ch {
      '0'..<='9' => ch.to_int() - '0'.to_int()
      'a'..<='f' => ch.to_int() - 'a'.to_int() + 10
      'A'..<='F' => ch.to_int() - 'A'.to_int() + 10
      _ => raise fail(part, "color \"\{rgb}\" is not hex")
    }
    v = v * 16 + d.reinterpret_as_uint()
  }
  if rgb.length() == 6 {
    v = v | 0xFF000000
  }
  v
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
