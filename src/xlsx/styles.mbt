///|
/// styles.xml を @core.StyleTable に読む。表示に使う項目（表示の形式、文字の太字と斜体と色、塗り、
/// セルの書式、条件付き書式の差分の書式）だけを読み、罫線や配置は読まない（部品のバイト列は残る）。
fn read_styles(
  archive : @zip.Archive,
  part : String,
  table : @core.StyleTable,
) -> Unit raise XlsxError {
  let root = parse_part(archive, part)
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
  if child(root, "cellXfs") is Some(xfs) {
    table.cell_formats.clear()
    for xf in children(xfs, "xf") {
      table.cell_formats.push({
        num_fmt_id: attr_int(part, xf, "numFmtId").unwrap_or(0),
        font_id: attr_int(part, xf, "fontId").unwrap_or(0),
        fill_id: attr_int(part, xf, "fillId").unwrap_or(0),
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
    let mut v : UInt32 = 0
    guard rgb.length() == 8 || rgb.length() == 6 else {
      raise fail(part, "color rgb=\"\{rgb}\" is not ARGB")
    }
    for ch in rgb {
      let d = match ch {
        '0'..<='9' => ch.to_int() - '0'.to_int()
        'a'..<='f' => ch.to_int() - 'a'.to_int() + 10
        'A'..<='F' => ch.to_int() - 'A'.to_int() + 10
        _ => raise fail(part, "color rgb=\"\{rgb}\" is not hex")
      }
      v = v * 16 + d.reinterpret_as_uint()
    }
    if rgb.length() == 6 {
      v = v | 0xFF000000
    }
    return Rgb(v)
  }
  if attr_int(part, c, "theme") is Some(t) {
    return Theme(t, attr_double(part, c, "tint").unwrap_or(0.0))
  }
  if attr_int(part, c, "indexed") is Some(i) {
    return Indexed(i)
  }
  Auto
}
