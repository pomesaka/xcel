///|
/// styles.xml の書き戻し。モデルが足した書式（xf、font、fill、border、numFmt、dxf）を、元の部品の末尾に足す。

///|
/// 開いたときの styles.xml の後ろに、モデルが足した項目の数。
priv struct StylesAppend {
  xfs : Int32
  fonts : Int32
  fills : Int32
  borders : Int32
  dxfs : Int32
  /// 足した独自の表示の形式（番号、書式の文字）
  num_fmts : Array[(Int32, String)]
}

///|
fn StylesAppend::is_empty(self : StylesAppend) -> Bool {
  self.xfs == 0 &&
  self.fonts == 0 &&
  self.fills == 0 &&
  self.borders == 0 &&
  self.dxfs == 0 &&
  self.num_fmts.is_empty()
}

///|
/// モデルのスタイルの表が、開いたときの部品の後ろに項目を足しただけか。足しただけなら足した数を、
/// 元の項目が変わっていれば断る理由を返す。表示の形式は番号の順を持たないので、元の全部が今も含まれるかで見る
fn styles_appended(
  parts : BookParts,
  styles : @core.StyleTable,
) -> Result[StylesAppend, String] {
  guard prefix_kept(parts.cell_formats, styles.cell_formats) else {
    return Err("changing existing cell formats is not supported")
  }
  guard prefix_kept(parts.fonts, styles.fonts) else {
    return Err("changing existing fonts is not supported")
  }
  guard prefix_kept(parts.fills, styles.fills) else {
    return Err("changing existing fills is not supported")
  }
  guard prefix_kept(parts.borders, styles.borders) else {
    return Err("changing existing borders is not supported")
  }
  guard prefix_kept(parts.dxfs, styles.dxfs) else {
    return Err("changing existing conditional formats (dxf) is not supported")
  }
  let fmts = styles.custom_num_fmts()
  guard parts.num_fmts.iter().all(f => fmts.contains(f)) else {
    return Err("changing existing number formats is not supported")
  }
  Ok({
    xfs: styles.cell_formats.length() - parts.cell_formats.length(),
    fonts: styles.fonts.length() - parts.fonts.length(),
    fills: styles.fills.length() - parts.fills.length(),
    borders: styles.borders.length() - parts.borders.length(),
    dxfs: styles.dxfs.length() - parts.dxfs.length(),
    num_fmts: fmts.filter(p => !parts.num_fmts.contains(p)),
  })
}

///|
/// old が now の先頭と同じか（now は old の後ろに足しただけか）。
fn[T : Eq] prefix_kept(old : Array[T], now : Array[T]) -> Bool {
  now.length() >= old.length() && now[:old.length()] == old[:]
}

///|
/// モデルに足した書式（cellXfs の xf、フォント、塗り、罫線、組み込みでない表示の形式、条件付き書式の dxf）を styles.xml の後ろに足す。
/// 足すものが無ければ何もしない（部品は元のバイト列のまま）。元の項目は書き換えない（styles_appended が確かめる）。
/// 足す先の要素（`<fills>` など）が無ければ、CT_Stylesheet の順の位置に作り、モデルの項目を先頭から全部書く。
/// 要素が無いとき、読んだモデルは StyleTable::new の既定の項目を持つので、それも書かないと番号がずれる。
fn save_styles(
  archive : Overlay,
  parts : BookParts,
  styles : @core.StyleTable,
  added : StylesAppend,
) -> Unit raise XlsxError {
  if added.is_empty() {
    return
  }
  guard parts.styles is Some(part) else {
    raise fail("", "the workbook has no styles part to add formats to")
  }
  let (bom, src) = part_text(archive, part)
  let top = top_level(part, src)
  let p = prefix_of(top.root_name)
  let edits : Array[TextEdit] = []
  // 足す先の要素 name の、書き始める項目の番号。要素が無ければ 0（モデルの項目を全部書く）、あれば元の数 n
  let first = (name : String, n : Int32) => {
    match top.children.search_by(c => c.name == name) {
      Some(_) => n
      None => 0
    }
  }
  // 要素 name の後ろに items を足し、数を count にする。要素が無ければ、CT_Stylesheet の順の位置に作る
  let add = (name : String, items : String, count : Int32) => {
    match top.children.search_by(c => c.name == name) {
      Some(i) =>
        edits.append(append_to_child(part, src, top.children[i], items, count))
      None => {
        let at = stylesheet_insert_at(part, top, name)
        edits.push({
          start: at,
          end: at,
          text: "<\{p}\{name} count=\"\{count}\">\{items}</\{p}\{name}>",
        })
      }
    }
  }
  if !added.num_fmts.is_empty() {
    // numFmts が無ければ parts.num_fmts は空なので、added.num_fmts がモデルの全部
    let items = StringBuilder()
    for f in added.num_fmts {
      let code = @xml.escape_attr(f.1, Double) catch {
        e => raise fail(part, "cannot write numFmt: \{e}")
      }
      items.write_string(
        "<\{p}numFmt numFmtId=\"\{f.0}\" formatCode=\"\{code}\"/>",
      )
    }
    add(
      "numFmts",
      items.to_string(),
      parts.num_fmts.length() + added.num_fmts.length(),
    )
  }
  if added.fonts > 0 {
    let old_fonts = child_texts(part, src, top, "fonts")
    let items = StringBuilder()
    let n = first("fonts", parts.fonts.length())
    for i, f in styles.fonts[n:] {
      match
        styles
        .font_derived_from(n + i)
        .bind(b => old_fonts.get(b).map(text => (b, text))) {
        // フォントの大きさと名前をモデルが持たないので、元の <font> を写して太字、斜体、下線、色だけを替える。CT_Font の子は
        // 順を問わない（sml.xsd の CT_Font は xsd:choice maxOccurs="unbounded"。scripts/save-validate.sh が取る
        // ECMA-376 の版で確かめた）ので、足す子は先頭に置いてよい
        Some((base, text)) => {
          let flag = (on : Bool, name : String) => {
            if on {
              Some("<\{p}\{name}/>")
            } else {
              None
            }
          }
          let text = set_child(part, text, "b", flag(f.bold, "b"))
          let text = set_child(part, text, "i", flag(f.italic, "i"))
          // 下線と色は、元のフォントから変わったときだけ書き換える（読んだ二重線や知らない val、テーマの色のバイトを残す）
          let from = styles.fonts[base]
          let text = if f.underline != from.underline {
            set_child(
              part,
              text,
              "u",
              f.underline.map(u => underline_xml(p, u)),
            )
          } else {
            text
          }
          let text = if f.color != from.color {
            set_child(
              part,
              text,
              "color",
              f.color.map(c => "<\{p}color \{color_attrs(c)}/>"),
            )
          } else {
            text
          }
          items.write_string(text)
        }
        None if n == 0 => items.write_string(font_xml(p, f))
        None =>
          raise fail(
            part, "adding a font that is not based on an existing font is not supported",
          )
      }
    }
    add("fonts", items.to_string(), styles.fonts.length())
  }
  if added.fills > 0 {
    let items = StringBuilder()
    for f in styles.fills[first("fills", parts.fills.length()):] {
      items.write_string(fill_xml(part, p, f))
    }
    add("fills", items.to_string(), styles.fills.length())
  }
  if added.borders > 0 {
    let old_borders = child_texts(part, src, top, "borders")
    let items = StringBuilder()
    let n = first("borders", parts.borders.length())
    for i, b in styles.borders[n:] {
      // 斜線などをモデルが持たないので、元の <border> があれば写して 4 辺だけを替える
      match
        styles.border_derived_from(n + i).bind(base => old_borders.get(base)) {
        Some(text) => items.write_string(border_from(part, p, text, b))
        None => items.write_string(border_xml(p, b))
      }
    }
    add("borders", items.to_string(), styles.borders.length())
  }
  if added.xfs > 0 {
    let items = StringBuilder()
    // 元の cellXfs の xf の文字。with_num_fmt と with_format で足した書式が写す
    let old_xfs = child_texts(part, src, top, "cellXfs")
    let n = first("cellXfs", parts.cell_formats.length())
    for i, f in styles.cell_formats[n:] {
      if styles.derived_from(n + i) is Some(base) &&
        old_xfs.get(base) is Some(text) &&
        parts.cell_formats.get(base) is Some(orig) {
        // 元の xf を写すので、モデルが持たない配置（縦の揃え、折り返し）と保護も元と同じになる
        items.write_string(derived_xf(part, p, text, orig, f))
        continue
      }
      items.write_string(xf_xml(p, f))
    }
    add("cellXfs", items.to_string(), styles.cell_formats.length())
  }
  if added.dxfs > 0 {
    let items = StringBuilder()
    for d in styles.dxfs[first("dxfs", parts.dxfs.length()):] {
      items.write_string(dxf_xml(part, p, d))
    }
    add("dxfs", items.to_string(), styles.dxfs.length())
  }
  sort_edits(part, edits)
  put_text(archive, part, bom, apply_edits(src, edits))
}

///|
/// styleSheet の子の順（ECMA-376 Part 1 の CT_Stylesheet）。
let stylesheet_order : Array[String] = [
  "numFmts", "fonts", "fills", "borders", "cellStyleXfs", "cellXfs", "cellStyles",
  "dxfs", "tableStyles", "colors", "extLst",
]

///|
/// 根の直下に無い子 name を作る位置。CT_Stylesheet の順で name より後ろに来る最初の子の前、無ければ根の終了タグの前。
fn stylesheet_insert_at(
  part : String,
  top : TopLevel,
  name : String,
) -> Int32 raise XlsxError {
  guard stylesheet_order.search(name) is Some(rank) else {
    raise fail(part, "\{name} is not a styleSheet child")
  }
  match
    top.children.search_by(c => {
      stylesheet_order.search(c.name) is Some(r) && r > rank
    }) {
    Some(i) => top.children[i].span.start
    None =>
      match top.root.close {
        Some(at) => at
        None => raise fail(part, "cannot add \{name} to an empty styleSheet")
      }
  }
}

///|
/// 元の `<font>` の無いフォントを書く `<font>`。モデルが持つ太字、斜体、色、下線だけを書き、大きさと名前は書かない（CT_Font の子はどれも省ける）。
fn font_xml(p : String, f : @core.Font) -> String {
  let out = StringBuilder()
  if f.bold {
    out.write_string("<\{p}b/>")
  }
  if f.italic {
    out.write_string("<\{p}i/>")
  }
  if f.color is Some(c) {
    out.write_string("<\{p}color \{color_attrs(c)}/>")
  }
  if f.underline is Some(u) {
    out.write_string(underline_xml(p, u))
  }
  match out.to_string() {
    "" => "<\{p}font/>"
    inner => "<\{p}font>\{inner}</\{p}font>"
  }
}

///|
/// 下線の `<u>`。一本線は val を省く（Excel が書く形）。
fn underline_xml(p : String, u : @core.Underline) -> String {
  match u {
    Single => "<\{p}u/>"
    Double => "<\{p}u val=\"double\"/>"
    SingleAccounting => "<\{p}u val=\"singleAccounting\"/>"
    DoubleAccounting => "<\{p}u val=\"doubleAccounting\"/>"
  }
}

///|
/// 元の xf を写さずに書く `<xf>`。
/// FIXME: core の CellFormat は横の揃えと折り返しのほかの配置（縦の揃え）と保護を持たないので書かない
fn xf_xml(p : String, f : @core.CellFormat) -> String {
  "<\{p}xf numFmtId=\"\{f.num_fmt_id}\" fontId=\"\{f.font_id}\" fillId=\"\{f.fill_id}\" borderId=\"\{f.border_id}\" xfId=\"0\"" +
  (if f.num_fmt_id != 0 { " applyNumberFormat=\"1\"" } else { "" }) +
  (if f.font_id != 0 { " applyFont=\"1\"" } else { "" }) +
  (if f.fill_id != 0 { " applyFill=\"1\"" } else { "" }) +
  (if f.border_id != 0 { " applyBorder=\"1\"" } else { "" }) +
  (match alignment_attrs(f) {
    "" => "/>"
    a => " applyAlignment=\"1\"><\{p}alignment\{a}/></\{p}xf>"
  })
}

///|
/// 根の直下の子 name（fonts、cellXfs など）の、子の要素の文字を順に。name が無ければ空。
fn child_texts(
  part : String,
  src : Src,
  top : TopLevel,
  name : String,
) -> Array[String] raise XlsxError {
  guard top.children.search_by(c => c.name == name) is Some(i) else {
    return []
  }
  let span = top.children[i].span
  let sub = src.sub(span.start, span.end)
  top_level(part, sub).children.map(c => sub.slice(c.span.start, c.span.end))
}

///|
/// 要素の文字 elem の、直下の子 name を child に替える。child が None なら消す。
/// name が無く child があれば、最初の子として足す（CT_Xf の alignment と、Excel が書く <font> の <b> の位置）。
fn set_child(
  part : String,
  elem : String,
  name : String,
  child : String?,
) -> String raise XlsxError {
  let src = Src::of_string(elem)
  let top = top_level(part, src)
  match top.children.search_by(c => c.name == name) {
    Some(i) => {
      let c = top.children[i]
      apply_edits(src, [
        { start: c.span.start, end: c.span.end, text: child.unwrap_or(""), },
      ])
    }
    None =>
      match child {
        None => elem
        Some(text) =>
          match top.root.close {
            Some(_) =>
              apply_edits(src, [
                { start: top.root.tag_end, end: top.root.tag_end, text, },
              ])
            None => {
              let (open, end_tag) = open_close(src.slice(0, top.root.tag_end))
              open + text + end_tag
            }
          }
      }
  }
}

///|
/// 元の xf の文字 text を写し、元の書式 orig から変わった項目（表示の形式、フォント、塗り、横の揃え、折り返し）だけを替える。
fn derived_xf(
  part : String,
  p : String,
  text : String,
  orig : @core.CellFormat,
  f : @core.CellFormat,
) -> String raise XlsxError {
  let attrs : Array[(String, String?)] = []
  if f.num_fmt_id != orig.num_fmt_id {
    attrs.push(("numFmtId", Some(f.num_fmt_id.to_string())))
    attrs.push(("applyNumberFormat", Some("1")))
  }
  if f.font_id != orig.font_id {
    attrs.push(("fontId", Some(f.font_id.to_string())))
    attrs.push(("applyFont", Some("1")))
  }
  if f.fill_id != orig.fill_id {
    attrs.push(("fillId", Some(f.fill_id.to_string())))
    attrs.push(("applyFill", Some("1")))
  }
  if f.border_id != orig.border_id {
    attrs.push(("borderId", Some(f.border_id.to_string())))
    attrs.push(("applyBorder", Some("1")))
  }
  let align_changed = f.horizontal != orig.horizontal ||
    f.vertical != orig.vertical ||
    f.wrap != orig.wrap
  if align_changed {
    attrs.push(("applyAlignment", Some("1")))
  }
  let src = Src::of_string(text)
  let top = top_level(part, src)
  let tag_end = top.root.tag_end
  let out = start_tag(part, src.slice(0, tag_end), attrs) +
    src.slice(tag_end, src.length())
  if align_changed {
    // 変わった属性だけを替え、字下げなどほかの属性は残す
    let edits : Array[(String, String?)] = []
    if f.horizontal != orig.horizontal {
      edits.push(("horizontal", horizontal_attr(f.horizontal)))
    }
    if f.vertical != orig.vertical {
      edits.push(("vertical", vertical_attr(f.vertical)))
    }
    if f.wrap != orig.wrap {
      edits.push(("wrapText", if f.wrap { Some("1") } else { None }))
    }
    let align = match top.children.search_by(c => c.name == "alignment") {
      Some(i) => {
        let c = top.children[i]
        as_empty(
          start_tag(part, src.slice(c.span.start, c.span.tag_end), edits),
        )
      }
      None => "<\{p}alignment\{alignment_attrs(f)}/>"
    }
    return set_child(part, out, "alignment", Some(align))
  }
  out
}

///|
/// 足した塗りの `<fill>`。Excel が単色の塗りに書く形（前景色と、indexed 64 の背景色）。
fn fill_xml(
  part : String,
  p : String,
  f : @core.Fill,
) -> String raise XlsxError {
  match f {
    NoFill => "<\{p}fill><\{p}patternFill patternType=\"none\"/></\{p}fill>"
    Solid(c) =>
      "<\{p}fill><\{p}patternFill patternType=\"solid\"><\{p}fgColor \{color_attrs(c)}/><\{p}bgColor indexed=\"64\"/></\{p}patternFill></\{p}fill>"
    Other("gradient") =>
      raise fail(part, "adding a gradient fill is not supported")
    // gray125 などの模様。<fills> の無い styles.xml で、StyleTable::new の既定の塗りを書くときに通る
    Other(pattern) =>
      "<\{p}fill><\{p}patternFill patternType=\"\{pattern}\"/></\{p}fill>"
  }
}

///|
/// 元の `<border>` の文字 text を写し、4 辺（left、right、top、bottom。start と end の綴りも）だけを b に替える。
/// 開始タグの属性（diagonalUp、diagonalDown、outline）と、ほかの子（diagonal、vertical、horizontal）は残す。
/// 4 辺を先に書き、残す子はその後ろに元の順で書く（CT_Border の順で、4 辺は diagonal より前）。
fn border_from(
  part : String,
  p : String,
  text : String,
  b : @core.Border,
) -> String raise XlsxError {
  let src = Src::of_string(text)
  let top = top_level(part, src)
  let (open, end_tag) = open_close(src.slice(0, top.root.tag_end))
  let kept = StringBuilder()
  for c in top.children {
    guard !(local_name(c.name)
      is ("left" | "right" | "top" | "bottom" | "start" | "end")) else {
      continue
    }
    kept.write_string(src.slice(c.span.start, c.span.end))
  }
  open + border_sides(p, b) + kept.to_string() + end_tag
}

///|
/// 罫線の 4 辺の子（left、right、top、bottom の順）。線の無い辺は空の要素、色の無い辺は `<color>` を書かない（自動の色）。
fn border_sides(p : String, b : @core.Border) -> String {
  let side = (name : String, s : @core.BorderSide?) => {
    match s {
      None => "<\{p}\{name}/>"
      Some({ style, color: None, }) =>
        "<\{p}\{name} style=\"\{style.to_attr()}\"/>"
      Some({ style, color: Some(c), }) =>
        "<\{p}\{name} style=\"\{style.to_attr()}\"><\{p}color \{color_attrs(c)}/></\{p}\{name}>"
    }
  }
  side("left", b.left) +
  side("right", b.right) +
  side("top", b.top) +
  side("bottom", b.bottom)
}

///|
/// 足す `<border>`。辺は CT_Border の順（left、right、top、bottom、diagonal）に書き、線の無い辺は空の要素にする
/// （Excel が書く形）。色の無い辺は `<color>` を書かない（自動の色）。
fn border_xml(p : String, b : @core.Border) -> String {
  "<\{p}border>" + border_sides(p, b) + "<\{p}diagonal/></\{p}border>"
}

///|
/// 色の要素の属性（`rgb="FFRRGGBB"` など）。
fn color_attrs(c : @core.Color) -> String {
  match c {
    Auto => "auto=\"1\""
    Rgb(v) => "rgb=\"\{@core.argb_hex(v)}\""
    Indexed(n) => "indexed=\"\{n}\""
    Theme(t, tint) =>
      if tint == 0.0 {
        "theme=\"\{t}\""
      } else {
        "theme=\"\{t}\" tint=\"\{tint}\""
      }
  }
}

///|
/// 足す `<alignment>` の属性（先頭に空白を付ける）。揃えが既定（横は標準、縦は下）で折り返さなければ空。
fn alignment_attrs(f : @core.CellFormat) -> String {
  (match horizontal_attr(f.horizontal) {
    Some(h) => " horizontal=\"\{h}\""
    None => ""
  }) +
  (match vertical_attr(f.vertical) {
    Some(v) => " vertical=\"\{v}\""
    None => ""
  }) +
  (if f.wrap { " wrapText=\"1\"" } else { "" })
}

///|
/// 縦の揃えの属性の値。Bottom（既定）は書かないので None。
fn vertical_attr(v : @core.VAlign) -> String? {
  match v {
    Bottom => None
    v => Some(v.to_attr())
  }
}

///|
/// 横の揃えの属性の値。General は書かないので None。
fn horizontal_attr(h : @core.HAlign) -> String? {
  match h {
    General => None
    Left => Some("left")
    Center => Some("center")
    Right => Some("right")
    Fill => Some("fill")
    Justify => Some("justify")
    CenterContinuous => Some("centerContinuous")
    Distributed => Some("distributed")
  }
}

///|
/// 足した条件付き書式の書式 `<dxf>`。子の順は font、numFmt、fill（CT_Dxf）。塗りは dxf の書き方に合わせて色を bgColor に書く。
/// 表示の形式は番号を割り当てる要るので、足す dxf には書かない（呼ぶ側が断る）。
fn dxf_xml(
  part : String,
  p : String,
  d : @core.DiffFormat,
) -> String raise XlsxError {
  let out = StringBuilder()
  out.write_string("<\{p}dxf>")
  if d.bold is Some(_) || d.italic is Some(_) || d.font_color is Some(_) {
    out.write_string("<\{p}font>")
    match d.bold {
      Some(true) => out.write_string("<\{p}b/>")
      Some(false) => out.write_string("<\{p}b val=\"0\"/>")
      None => ()
    }
    match d.italic {
      Some(true) => out.write_string("<\{p}i/>")
      Some(false) => out.write_string("<\{p}i val=\"0\"/>")
      None => ()
    }
    if d.font_color is Some(c) {
      out.write_string("<\{p}color \{color_attrs(c)}/>")
    }
    out.write_string("</\{p}font>")
  }
  if d.num_fmt is Some(_) {
    raise fail(
      part, "adding a conditional format with a number format is not supported",
    )
  }
  match d.fill {
    Some(Solid(c)) =>
      out.write_string(
        "<\{p}fill><\{p}patternFill><\{p}bgColor \{color_attrs(c)}/></\{p}patternFill></\{p}fill>",
      )
    Some(NoFill) =>
      out.write_string(
        "<\{p}fill><\{p}patternFill patternType=\"none\"/></\{p}fill>",
      )
    Some(Other(kind)) =>
      raise fail(
        part,
        "adding a \{kind} fill to a conditional format is not supported",
      )
    None => ()
  }
  out.write_string("</\{p}dxf>")
  out.to_string()
}
