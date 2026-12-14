///|
/// 図を読む（Book::drawing、Book::unplaced_media、read_parts）のテスト。XML は ECMA-376 Part 1 の XSD
/// （dml-spreadsheetDrawing.xsd と dml-main.xsd）の要素の順に組む。値は作り物。

///|
let xdr_ns : String = "xmlns:xdr=\"http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing\" xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\" xmlns:mc=\"http://schemas.openxmlformats.org/markup-compatibility/2006\" xmlns:a14=\"http://schemas.microsoft.com/office/drawing/2010/main\""

///|
let rel_type : String = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"

///|
fn rel(
  id : String,
  kind : String,
  target : String,
  external~ : Bool = false,
) -> String {
  let mode = if external { " TargetMode=\"External\"" } else { "" }
  "<Relationship Id=\"\{id}\" Type=\"\{rel_type}/\{kind}\" Target=\"\{target}\"\{mode}/>"
}

///|
fn rels_xml(body : String) -> String {
  "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\r\n<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">\{body}</Relationships>"
}

///|
/// 12 色のテーマ。accent1 は 4472C4、dk1 は sysClr の 000000、lt1 は FFFFFF。
let theme_xml : String = "<a:theme xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" name=\"T\"><a:themeElements><a:clrScheme name=\"T\">" +
  "<a:dk1><a:sysClr val=\"windowText\" lastClr=\"000000\"/></a:dk1><a:lt1><a:sysClr val=\"window\" lastClr=\"FFFFFF\"/></a:lt1>" +
  "<a:dk2><a:srgbClr val=\"44546A\"/></a:dk2><a:lt2><a:srgbClr val=\"E7E6E6\"/></a:lt2>" +
  "<a:accent1><a:srgbClr val=\"4472C4\"/></a:accent1><a:accent2><a:srgbClr val=\"ED7D31\"/></a:accent2>" +
  "<a:accent3><a:srgbClr val=\"A5A5A5\"/></a:accent3><a:accent4><a:srgbClr val=\"FFC000\"/></a:accent4>" +
  "<a:accent5><a:srgbClr val=\"5B9BD5\"/></a:accent5><a:accent6><a:srgbClr val=\"70AD47\"/></a:accent6>" +
  "<a:hlink><a:srgbClr val=\"0563C1\"/></a:hlink><a:folHlink><a:srgbClr val=\"954F72\"/></a:folHlink>" +
  "</a:clrScheme></a:themeElements></a:theme>"

///|
/// シート S が図の部品 xl/drawings/drawing1.xml（中身は anchors を wsDr で包んだもの、関係は drawing_rels）を持つブック。
/// theme が真ならテーマの部品も足す。extra はほかの部品（画像、グラフ）。
fn drawing_parts(
  anchors : String,
  drawing_rels~ : String = "",
  extra~ : Array[(String, String)] = [],
  theme~ : Bool = true,
) -> Array[(String, String)] {
  let mut parts = @testbook.with_part(
    @testbook.minimal_parts(),
    "xl/worksheets/sheet1.xml",
    Some(@testbook.sheet_xml("", after="<drawing r:id=\"rId1\"/>")),
  )
  parts = @testbook.with_part(
    parts,
    "xl/worksheets/_rels/sheet1.xml.rels",
    Some(rels_xml(rel("rId1", "drawing", "../drawings/drawing1.xml"))),
  )
  parts = @testbook.with_part(
    parts,
    "xl/drawings/drawing1.xml",
    Some("<xdr:wsDr \{xdr_ns}>\{anchors}</xdr:wsDr>"),
  )
  if drawing_rels != "" {
    parts = @testbook.with_part(
      parts,
      "xl/drawings/_rels/drawing1.xml.rels",
      Some(rels_xml(drawing_rels)),
    )
  }
  if theme {
    parts = @testbook.with_part(
      parts,
      "xl/_rels/workbook.xml.rels",
      Some(
        rels_xml(
          rel("rId1", "worksheet", "worksheets/sheet1.xml") +
          rel("rId9", "theme", "theme/theme1.xml"),
        ),
      ),
    )
    parts = @testbook.with_part(parts, "xl/theme/theme1.xml", Some(theme_xml))
  }
  for p in extra {
    parts = @testbook.with_part(parts, p.0, Some(p.1))
  }
  parts
}

///|
/// アンカーの子の図を 1 つ包む。
fn two_cell(
  body : String,
  from~ : String = "1,0,1,0",
  to~ : String = "5,0,4,0",
  edit_as~ : String = "",
) -> String {
  let mark = (tag : String, v : String) => {
    guard v.split(",").to_array() is [c, co, r, ro] else { abort("mark") }
    "<xdr:\{tag}><xdr:col>\{c}</xdr:col><xdr:colOff>\{co}</xdr:colOff><xdr:row>\{r}</xdr:row><xdr:rowOff>\{ro}</xdr:rowOff></xdr:\{tag}>"
  }
  let attr = if edit_as == "" { "" } else { " editAs=\"\{edit_as}\"" }
  "<xdr:twoCellAnchor\{attr}>\{mark("from", from)}\{mark("to", to)}\{body}<xdr:clientData/></xdr:twoCellAnchor>"
}

///|
fn xfrm(
  x : Int32,
  y : Int32,
  w : Int32,
  h : Int32,
  attrs~ : String = "",
) -> String {
  "<a:xfrm\{attrs}><a:off x=\"\{x}\" y=\"\{y}\"/><a:ext cx=\"\{w}\" cy=\"\{h}\"/></a:xfrm>"
}

///|
/// 図形 1 つ。sp_pr は spPr の xfrm の後ろ、style は xdr:style の中、text は txBody の段落の並び。
fn sp(
  id : Int32,
  box : String,
  geom~ : String = "<a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom>",
  sp_pr~ : String = "",
  style~ : String = "",
  text~ : String = "",
  descr~ : String = "",
) -> String {
  let d = if descr == "" { "" } else { " descr=\"\{descr}\"" }
  let st = if style == "" { "" } else { "<xdr:style>\{style}</xdr:style>" }
  let tx = if text == "" {
    ""
  } else {
    "<xdr:txBody><a:bodyPr/><a:lstStyle/>\{text}</xdr:txBody>"
  }
  "<xdr:sp macro=\"\" textlink=\"\"><xdr:nvSpPr><xdr:cNvPr id=\"\{id}\" name=\"図形 \{id}\"\{d}/><xdr:cNvSpPr/></xdr:nvSpPr><xdr:spPr>\{box}\{geom}\{sp_pr}</xdr:spPr>\{st}\{tx}</xdr:sp>"
}

///|
/// つなぎ線 1 つ。glue は cNvCxnSpPr の中（a:stCxn と a:endCxn）、ln は spPr の a:ln の中。
fn cxn(
  id : Int32,
  box : String,
  glue~ : String = "",
  ln~ : String = "",
) -> String {
  let line = if ln == "" { "" } else { "<a:ln>\{ln}</a:ln>" }
  "<xdr:cxnSp macro=\"\"><xdr:nvCxnSpPr><xdr:cNvPr id=\"\{id}\" name=\"線 \{id}\"/><xdr:cNvCxnSpPr>\{glue}</xdr:cNvCxnSpPr></xdr:nvCxnSpPr><xdr:spPr>\{box}<a:prstGeom prst=\"straightConnector1\"><a:avLst/></a:prstGeom>\{line}</xdr:spPr></xdr:cxnSp>"
}

///|
fn pic(id : Int32, embed : String, box : String) -> String {
  "<xdr:pic><xdr:nvPicPr><xdr:cNvPr id=\"\{id}\" name=\"図 \{id}\" descr=\"写真\"/><xdr:cNvPicPr/></xdr:nvPicPr><xdr:blipFill><a:blip r:embed=\"\{embed}\"/><a:stretch><a:fillRect/></a:stretch></xdr:blipFill><xdr:spPr>\{box}<a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></xdr:spPr></xdr:pic>"
}

///|
fn grp(id : Int32, group_xfrm : String, body : String) -> String {
  "<xdr:grpSp><xdr:nvGrpSpPr><xdr:cNvPr id=\"\{id}\" name=\"グループ \{id}\"/><xdr:cNvGrpSpPr/></xdr:nvGrpSpPr><xdr:grpSpPr>\{group_xfrm}</xdr:grpSpPr>\{body}</xdr:grpSp>"
}

///|
fn grp_xfrm(
  off : (Int32, Int32, Int32, Int32),
  ch : (Int32, Int32, Int32, Int32),
) -> String {
  "<a:xfrm><a:off x=\"\{off.0}\" y=\"\{off.1}\"/><a:ext cx=\"\{off.2}\" cy=\"\{off.3}\"/><a:chOff x=\"\{ch.0}\" y=\"\{ch.1}\"/><a:chExt cx=\"\{ch.2}\" cy=\"\{ch.3}\"/></a:xfrm>"
}

///|
fn frame(id : Int32, uri : String, data : String) -> String {
  "<xdr:graphicFrame macro=\"\"><xdr:nvGraphicFramePr><xdr:cNvPr id=\"\{id}\" name=\"グラフ \{id}\"/><xdr:cNvGraphicFramePr/></xdr:nvGraphicFramePr><xdr:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"0\" cy=\"0\"/></xdr:xfrm><a:graphic><a:graphicData uri=\"\{uri}\">\{data}</a:graphicData></a:graphic></xdr:graphicFrame>"
}

///|
let chart_uri : String = "http://schemas.openxmlformats.org/drawingml/2006/chart"

///|
fn chart_ref(id : String) -> String {
  "<c:chart xmlns:c=\"http://schemas.openxmlformats.org/drawingml/2006/chart\" r:id=\"\{id}\"/>"
}

///|
fn chart_xml(title : String) -> String {
  "<c:chartSpace xmlns:c=\"http://schemas.openxmlformats.org/drawingml/2006/chart\" xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\"><c:chart>\{title}<c:plotArea/></c:chart></c:chartSpace>"
}

///|
/// f が誤りを raise するか。
fn raises(f : () -> Unit raise) -> Bool {
  f() catch {
    _ => return true
  }
  false
}

///|
/// シート S の図の、根の直下の図の並び。
fn items_of(parts : Array[(String, String)]) -> Array[@drawing.Item] raise {
  guard open_parts(parts).drawing("S") is Some(d) else { fail("図が無い") }
  d.items
}

///|
fn body_of(
  anchors : String,
  drawing_rels~ : String = "",
  extra~ : Array[(String, String)] = [],
  theme~ : Bool = true,
) -> @drawing.Body raise {
  guard items_of(drawing_parts(anchors, drawing_rels~, extra~, theme~)) is [i] else {
    fail("図が 1 つでない")
  }
  i.body
}

///|
test "drawing: アンカーの 3 種と editAs を、今の番地のアンカーに読む" {
  let cell = (a : String) => @core.CellRef::parse(a).unwrap()
  let box = xfrm(0, 0, 10, 10)
  let cases : Array[(String, String, @drawing.Anchor)] = [
    (
      "editAs 無しは両端が動く",
      two_cell(sp(2, box)),
      TwoCell(from=cell("B2"), to=cell("F5")),
    ),
    (
      "editAs=twoCell",
      two_cell(sp(2, box), edit_as="twoCell"),
      TwoCell(from=cell("B2"), to=cell("F5")),
    ),
    (
      "editAs=oneCell は to も書いてある",
      two_cell(sp(2, box), edit_as="oneCell"),
      OneCell(from=cell("B2"), to=Some(cell("F5"))),
    ),
    ("editAs=absolute", two_cell(sp(2, box), edit_as="absolute"), Absolute),
    (
      "oneCellAnchor は to を持たない",
      "<xdr:oneCellAnchor><xdr:from><xdr:col>2</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>3</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:from><xdr:ext cx=\"10\" cy=\"10\"/>\{sp(2, box)}<xdr:clientData/></xdr:oneCellAnchor>",
      OneCell(from=cell("C4"), to=None),
    ),
    (
      "absoluteAnchor",
      "<xdr:absoluteAnchor><xdr:pos x=\"0\" y=\"0\"/><xdr:ext cx=\"10\" cy=\"10\"/>\{sp(2, box)}<xdr:clientData/></xdr:absoluteAnchor>",
      Absolute,
    ),
  ]
  for c in cases {
    guard items_of(drawing_parts(c.1)) is [i] else { fail(c.0) }
    assert_eq(i.anchor, Some(c.2), msg=c.0)
  }
}

///|
test "drawing: box を種類ごとの xfrm の置き場から読み、無ければ None。2^31 を超える EMU もそのまま" {
  let cases : Array[(String, String, @drawing.Box?)] = [
    (
      "図形は spPr の a:xfrm",
      sp(2, xfrm(10, 20, 30, 40)),
      Some({ x: 10L, y: 20L, w: 30L, h: 40L, }),
    ),
    ("xfrm の無い図形", sp(2, ""), None),
    (
      "graphicFrame は xdr:xfrm",
      "<xdr:graphicFrame macro=\"\"><xdr:nvGraphicFramePr><xdr:cNvPr id=\"3\" name=\"g\"/><xdr:cNvGraphicFramePr/></xdr:nvGraphicFramePr><xdr:xfrm><a:off x=\"5\" y=\"6\"/><a:ext cx=\"7\" cy=\"8\"/></xdr:xfrm><a:graphic><a:graphicData uri=\"x\"/></a:graphic></xdr:graphicFrame>",
      Some({ x: 5L, y: 6L, w: 7L, h: 8L, }),
    ),
    (
      "シートの下の方の大きな座標",
      sp(
        2, "<a:xfrm><a:off x=\"0\" y=\"3000000000\"/><a:ext cx=\"1\" cy=\"1\"/></a:xfrm>",
      ),
      Some({ x: 0L, y: 3000000000L, w: 1L, h: 1L, }),
    ),
  ]
  for c in cases {
    guard items_of(drawing_parts(two_cell(c.1))) is [i] else { fail(c.0) }
    assert_eq(i.box, c.2, msg=c.0)
  }
}

///|
test "drawing: 図形の id、名前、descr、形、文字を読む" {
  let text = "<a:p><a:r><a:t>上の</a:t></a:r><a:r><a:t>箱</a:t></a:r></a:p><a:p><a:r><a:t>2 行め</a:t></a:r><a:br/><a:r><a:t>改行の後</a:t></a:r></a:p>"
  guard items_of(
      drawing_parts(two_cell(sp(7, xfrm(0, 0, 1, 1), text~, descr="説明"))),
    )
    is [i] else {
    fail("1 つでない")
  }
  assert_eq(i.id, Some(7))
  assert_eq(i.name, "図形 7")
  assert_eq(i.descr, "説明")
  guard i.body is Shape(geom~, text~, ..) else { fail("図形でない") }
  assert_eq(geom, Some("rect"))
  assert_eq(text, "上の箱\n2 行め\n改行の後")
  // 自由な形と、文字の無い図形
  let free = body_of(two_cell(sp(2, xfrm(0, 0, 1, 1), geom="<a:custGeom/>")))
  guard free is Shape(geom~, text~, ..) else { fail("図形でない") }
  assert_eq(geom, None)
  assert_eq(text, "")
  // id の無い cNvPr
  let no_id = "<xdr:sp><xdr:nvSpPr><xdr:cNvPr name=\"x\"/><xdr:cNvSpPr/></xdr:nvSpPr><xdr:spPr/></xdr:sp>"
  guard items_of(drawing_parts(two_cell(no_id))) is [j] else {
    fail("1 つでない")
  }
  assert_eq(j.id, None)
  assert_eq(j.descr, "")
}

///|
test "drawing: 塗りと線の色。spPr を先に、無ければ xdr:style。テーマの色を解き、明るさの変更があれば解かない" {
  let solid = (rgb : String?, scheme : String?) => {
    Some(@drawing.Paint::Solid(rgb~, scheme~))
  }
  let accent = "<a:schemeClr val=\"accent1\"/>"
  let style = "<a:lnRef idx=\"2\"><a:schemeClr val=\"accent1\"><a:shade val=\"50000\"/></a:schemeClr></a:lnRef><a:fillRef idx=\"1\">\{accent}</a:fillRef><a:effectRef idx=\"0\">\{accent}</a:effectRef><a:fontRef idx=\"minor\"><a:schemeClr val=\"lt1\"/></a:fontRef>"
  // (名前, spPr の xfrm と形の後ろ, style, テーマがあるか, 塗り, 線)
  let cases : Array[
    (String, String, String, Bool, @drawing.Paint?, @drawing.Paint?),
  ] = [
    ("指定が無い", "", "", true, None, None),
    (
      "塗らない",
      "<a:noFill/><a:ln><a:noFill/></a:ln>",
      "",
      true,
      Some(NoPaint),
      Some(NoPaint),
    ),
    (
      "RGB",
      "<a:solidFill><a:srgbClr val=\"FF0000\"/></a:solidFill><a:ln><a:solidFill><a:srgbClr val=\"00FF00\"/></a:solidFill></a:ln>",
      "",
      true,
      solid(Some("FF0000"), None),
      solid(Some("00FF00"), None),
    ),
    (
      "テーマの色を解く",
      "<a:solidFill>\{accent}</a:solidFill>",
      "",
      true,
      solid(Some("4472C4"), Some("accent1")),
      None,
    ),
    (
      "tx1 は dk1、bg1 は lt1",
      "<a:solidFill><a:schemeClr val=\"bg1\"/></a:solidFill><a:ln><a:solidFill><a:schemeClr val=\"tx1\"/></a:solidFill></a:ln>",
      "",
      true,
      solid(Some("FFFFFF"), Some("bg1")),
      solid(Some("000000"), Some("tx1")),
    ),
    (
      "明るさの変更があれば解かない",
      "<a:solidFill><a:schemeClr val=\"accent1\"><a:lumMod val=\"75000\"/></a:schemeClr></a:solidFill><a:ln><a:solidFill><a:srgbClr val=\"FF0000\"><a:lumOff val=\"10000\"/></a:srgbClr></a:solidFill></a:ln>",
      "",
      true,
      solid(None, Some("accent1")),
      solid(None, None),
    ),
    (
      "透明度だけなら解く",
      "<a:solidFill><a:srgbClr val=\"FF0000\"><a:alpha val=\"50000\"/></a:srgbClr></a:solidFill>",
      "",
      true,
      solid(Some("FF0000"), None),
      None,
    ),
    (
      "システムの色",
      "<a:solidFill><a:sysClr val=\"windowText\" lastClr=\"112233\"/></a:solidFill>",
      "",
      true,
      solid(Some("112233"), None),
      None,
    ),
    (
      "グラデーション",
      "<a:gradFill/>",
      "",
      true,
      Some(Other(kind="gradFill")),
      None,
    ),
    (
      "spPr に無ければ style",
      "",
      style,
      true,
      solid(Some("4472C4"), Some("accent1")),
      solid(None, Some("accent1")),
    ),
    (
      "spPr が style より先",
      "<a:solidFill><a:srgbClr val=\"FF0000\"/></a:solidFill>",
      style,
      true,
      solid(Some("FF0000"), None),
      solid(None, Some("accent1")),
    ),
    (
      "style の idx 0 は塗らない",
      "",
      "<a:lnRef idx=\"0\">\{accent}</a:lnRef><a:fillRef idx=\"0\">\{accent}</a:fillRef>",
      true,
      Some(NoPaint),
      Some(NoPaint),
    ),
    // 塗りの型の 2 番より後は既定のテーマでグラデーションなので、単色と言わない。線の型は番号に依らず色
    (
      "style の塗りの型の 3 番",
      "",
      "<a:lnRef idx=\"3\">\{accent}</a:lnRef><a:fillRef idx=\"3\">\{accent}</a:fillRef>",
      true,
      Some(Other(kind="fillRef 3")),
      solid(Some("4472C4"), Some("accent1")),
    ),
    (
      "テーマの部品が無ければ解かない",
      "<a:solidFill>\{accent}</a:solidFill>",
      "",
      false,
      solid(None, Some("accent1")),
      None,
    ),
  ]
  for c in cases {
    let body = body_of(
      two_cell(sp(2, xfrm(0, 0, 1, 1), sp_pr=c.1, style=c.2)),
      theme=c.3,
    )
    guard body is Shape(fill~, line~, ..) else { fail(c.0) }
    assert_eq(fill, c.4, msg=c.0)
    assert_eq(line, c.5, msg=c.0)
  }
}

///|
test "drawing: つなぎ線の結び目、端の点（反転と回転）、矢印" {
  let glue = "<a:stCxn id=\"2\" idx=\"3\"/><a:endCxn id=\"5\" idx=\"1\"/>"
  let arrow = (head : String, tail : String) => {
    "<a:headEnd type=\"\{head}\"/><a:tailEnd type=\"\{tail}\"/>"
  }
  // (名前, xfrm の属性, glue, ln, start, end, 矢印)
  let cases : Array[
    (String, String, String, String, @drawing.End, @drawing.End, @drawing.Arrow),
  ] = [
    (
      "結ばれた線は左上から右下へ",
      "",
      glue,
      "",
      { shape: Some(2), site: Some(3), at: Some((100L, 200L)), },
      { shape: Some(5), site: Some(1), at: Some((400L, 600L)), },
      NoArrow,
    ),
    (
      "左右の反転",
      " flipH=\"1\"",
      "",
      arrow("none", "triangle"),
      { shape: None, site: None, at: Some((400L, 200L)), },
      { shape: None, site: None, at: Some((100L, 600L)), },
      AtEnd,
    ),
    (
      "上下の反転",
      " flipV=\"1\"",
      "",
      arrow("triangle", "none"),
      { shape: None, site: None, at: Some((100L, 600L)), },
      { shape: None, site: None, at: Some((400L, 200L)), },
      AtStart,
    ),
    (
      "両方の反転と両端の矢印",
      " flipH=\"1\" flipV=\"1\"",
      "",
      arrow("arrow", "stealth"),
      { shape: None, site: None, at: Some((400L, 600L)), },
      { shape: None, site: None, at: Some((100L, 200L)), },
      Both,
    ),
    // 中心 (250, 400) の周りに時計回りに 90 度: 左上 (100, 200) は (450, 250) へ、右下 (400, 600) は (50, 550) へ
    (
      "90 度の回転",
      " rot=\"5400000\"",
      "",
      "",
      { shape: None, site: None, at: Some((450L, 250L)), },
      { shape: None, site: None, at: Some((50L, 550L)), },
      NoArrow,
    ),
  ]
  for c in cases {
    let body = body_of(
      two_cell(cxn(9, xfrm(100, 200, 300, 400, attrs=c.1), glue=c.2, ln=c.3)),
    )
    guard body is Connector(start~, end~, arrow~, geom~, ..) else { fail(c.0) }
    assert_eq(geom, Some("straightConnector1"), msg=c.0)
    assert_eq(start, c.4, msg=c.0)
    assert_eq(end, c.5, msg=c.0)
    assert_eq(arrow, c.6, msg=c.0)
  }
  // xfrm の無い線は端の点を持たない
  guard body_of(two_cell(cxn(9, "", glue~))) is Connector(start~, ..) else {
    fail("線でない")
  }
  assert_eq(start, { shape: Some(2), site: Some(3), at: None, })
}

///|
test "drawing: グループの子は、グループの変換を重ねたシートの座標。子は anchor を持たない" {
  // 外のグループは子の座標を 2 倍に広げて (1000, 1000) へ、内のグループは子の座標をそのまま (10, 10) ずらす
  let inner = grp(
    4,
    grp_xfrm((100, 100, 50, 50), (90, 90, 50, 50)),
    cxn(5, xfrm(90, 90, 50, 50)),
  )
  let outer = grp(
    2,
    grp_xfrm((1000, 1000, 400, 400), (0, 0, 200, 200)),
    sp(3, xfrm(10, 20, 30, 40)) + inner,
  )
  guard items_of(drawing_parts(two_cell(outer))) is [g] else {
    fail("1 つでない")
  }
  assert_eq(g.box, Some({ x: 1000L, y: 1000L, w: 400L, h: 400L, }))
  guard g.body is Group(children=[s, i]) else {
    fail("グループの子が 2 つでない")
  }
  assert_eq(s.anchor, None)
  assert_eq(s.box, Some({ x: 1020L, y: 1040L, w: 60L, h: 80L, }))
  guard i.body is Group(children=[l]) else {
    fail("内のグループの子が 1 つでない")
  }
  assert_eq(i.box, Some({ x: 1200L, y: 1200L, w: 100L, h: 100L, }))
  assert_eq(l.box, Some({ x: 1200L, y: 1200L, w: 100L, h: 100L, }))
  guard l.body is Connector(start~, ..) else { fail("線でない") }
  assert_eq(start.at, Some((1200L, 1200L)))
  // 子の座標の大きさが 0 のグループは、倍率が決まらないので子の box を持たない
  let zero = grp(
    2,
    grp_xfrm((0, 0, 10, 10), (0, 0, 0, 10)),
    sp(3, xfrm(0, 0, 1, 1)),
  )
  guard items_of(drawing_parts(two_cell(zero))) is [z] else {
    fail("1 つでない")
  }
  guard z.body is Group(children=[c]) else { fail("子が 1 つでない") }
  assert_eq(c.box, None)
}

///|
test "drawing: 画像と画像の塗りを、描画の部品の関係から部品の名前に解く" {
  let rels = rel("rId1", "image", "../media/image1.png") +
    rel("rId2", "image", "/xl/media/image2.png") +
    rel("rId3", "image", "https://example.com/a.png", external=true)
  let blip = (id : String) => {
    "<a:blipFill><a:blip r:embed=\"\{id}\"/></a:blipFill>"
  }
  let cases : Array[(String, String, String?)] = [
    (
      "上の階層を指す Target",
      pic(2, "rId1", xfrm(0, 0, 1, 1)),
      Some("xl/media/image1.png"),
    ),
    (
      "根からの Target",
      pic(2, "rId2", xfrm(0, 0, 1, 1)),
      Some("xl/media/image2.png"),
    ),
    ("無い関係", pic(2, "rId9", xfrm(0, 0, 1, 1)), None),
    (
      "図形の画像の塗り",
      sp(2, xfrm(0, 0, 1, 1), sp_pr=blip("rId1")),
      Some("xl/media/image1.png"),
    ),
  ]
  for c in cases {
    let media = match body_of(two_cell(c.1), drawing_rels=rels) {
      Picture(media~) => media
      Shape(media~, ..) => media
      _ => fail(c.0)
    }
    assert_eq(media, c.2, msg=c.0)
  }
  // 外を指す画像は部品でないので、書き出せる画像として扱わない
  assert_eq(
    body_of(two_cell(pic(2, "rId3", xfrm(0, 0, 1, 1))), drawing_rels=rels),
    Picture(media=None),
  )
}

///|
test "drawing: グラフの題と、グラフでない graphicFrame" {
  let rels = rel("rId1", "chart", "../charts/chart1.xml")
  let chart = (title : String) => [("xl/charts/chart1.xml", chart_xml(title))]
  let rich = "<c:title><c:tx><c:rich><a:bodyPr/><a:p><a:r><a:t>売上の</a:t></a:r><a:r><a:t>推移</a:t></a:r></a:p></c:rich></c:tx></c:title>"
  let cached = "<c:title><c:tx><c:strRef><c:f>S!$A$1</c:f><c:strCache><c:ptCount val=\"1\"/><c:pt idx=\"0\"><c:v>題のセル</c:v></c:pt></c:strCache></c:strRef></c:tx></c:title>"
  let cases : Array[(String, String, String?)] = [
    ("題の文字", rich, Some("売上の推移")),
    ("題のセルの控え", cached, Some("題のセル")),
    ("題が無い", "", None),
    ("自動の題", "<c:title/>", None),
  ]
  for c in cases {
    let body = body_of(
      two_cell(frame(2, chart_uri, chart_ref("rId1"))),
      drawing_rels=rels,
      extra=chart(c.1),
    )
    assert_eq(body, Chart(title=c.2), msg=c.0)
  }
  let smart = "http://schemas.openxmlformats.org/drawingml/2006/diagram"
  assert_eq(body_of(two_cell(frame(2, smart, ""))), Graphic(uri=smart))
  // 外を指すグラフの関係は部品でないので、題を読まず、図の全部を断りもしない
  assert_eq(
    body_of(
      two_cell(frame(2, chart_uri, chart_ref("rId1"))),
      drawing_rels=rel(
        "rId1",
        "chart",
        "https://example.com/c.xml",
        external=true,
      ),
    ),
    Chart(title=None),
  )
  // グラフの部品が無ければ、題の無いグラフと見分けられないので断る
  let book = open_parts(
    drawing_parts(
      two_cell(frame(2, chart_uri, chart_ref("rId1"))),
      drawing_rels=rels,
    ),
  )
  assert_true(raises(() => book.drawing("S") |> ignore))
}

///|
test "drawing: mc:AlternateContent は Choice の中を読み、Fallback は読まない" {
  let alt = (choice : String, fallback : String) => {
    "<mc:AlternateContent><mc:Choice Requires=\"a14\">\{choice}</mc:Choice><mc:Fallback>\{fallback}</mc:Fallback></mc:AlternateContent>"
  }
  // 根の直下でアンカーを包む
  let top = alt(
    two_cell(sp(2, xfrm(0, 0, 1, 1))),
    two_cell(sp(3, xfrm(0, 0, 1, 1))),
  )
  assert_eq(items_of(drawing_parts(top)).map(i => i.id), [Some(2)])
  // グループの中で図を包む
  let inner = grp(
    2,
    grp_xfrm((0, 0, 1, 1), (0, 0, 1, 1)),
    alt(sp(3, xfrm(0, 0, 1, 1)), sp(4, xfrm(0, 0, 1, 1))),
  )
  guard items_of(drawing_parts(two_cell(inner))) is [g] else {
    fail("1 つでない")
  }
  guard g.body is Group(children~) else { fail("グループでない") }
  assert_eq(children.map(i => i.id), [Some(3)])
}

///|
test "drawing: 図の部品の無いシートは None、アンカーの無い部品は空" {
  let book = open_parts(@testbook.minimal_parts())
  assert_eq(book.drawing("S"), None)
  assert_eq(book.drawing("無いシート"), None)
  assert_eq(open_parts(drawing_parts("")).drawing("S"), Some({ items: [], }))
}

///|
test "drawing: 壊れた図の部品は断る" {
  let cases : Array[(String, Array[(String, String)])] = [
    (
      "XML として読めない",
      @testbook.with_part(
        drawing_parts(""),
        "xl/drawings/drawing1.xml",
        Some("<xdr:wsDr"),
      ),
    ),
    (
      "関係の先の部品が無い",
      @testbook.with_part(drawing_parts(""), "xl/drawings/drawing1.xml", None),
    ),
    (
      "アンカーの点に col が無い",
      drawing_parts(
        "<xdr:twoCellAnchor><xdr:from><xdr:colOff>0</xdr:colOff><xdr:row>0</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:from><xdr:to><xdr:col>1</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>1</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:to>\{sp(2, "")}<xdr:clientData/></xdr:twoCellAnchor>",
      ),
    ),
  ]
  for c in cases {
    let book = open_parts(c.1) catch { _ => continue }
    assert_true(raises(() => book.drawing("S") |> ignore), msg=c.0)
  }
}

///|
test "unplaced_media: どのシートの図も使わない xl/media の部品を名前の順に並べる" {
  let rels = rel("rId1", "image", "../media/image1.png") +
    rel("rId2", "image", "../media/image2.png")
  let anchors = two_cell(pic(2, "rId1", xfrm(0, 0, 1, 1))) +
    two_cell(
      sp(
        3,
        xfrm(0, 0, 1, 1),
        sp_pr="<a:blipFill><a:blip r:embed=\"rId2\"/></a:blipFill>",
      ),
    )
  let media = [
    ("xl/media/image1.png", "p1"),
    ("xl/media/image2.png", "p2"),
    ("xl/media/image9.png", "p9"),
    ("xl/media/image3.jpeg", "p3"),
  ]
  let book = open_parts(drawing_parts(anchors, drawing_rels=rels, extra=media))
  assert_eq(book.unplaced_media(), [
    "xl/media/image3.jpeg", "xl/media/image9.png",
  ])
  assert_eq(@xlsx.Book::open(@testbook.sample()).unplaced_media(), [])
}

///|
test "read_parts: 名前の部品を渡した順に返し、無い名前は断る" {
  let bytes = @testbook.build(
    drawing_parts("", extra=[("xl/media/a.png", "A"), ("xl/media/b.png", "B")]),
  )
  let got = @xlsx.read_parts(bytes, ["xl/media/b.png", "xl/media/a.png"])
  assert_eq(got.map(p => (p.0, @utf8.decode(p.1))), [
    ("xl/media/b.png", "B"),
    ("xl/media/a.png", "A"),
  ])
  assert_true(
    raises(() => @xlsx.read_parts(bytes, ["xl/media/c.png"]) |> ignore),
  )
}

///|
test "drawing: 図を読んでも、保存したバイト列は元と同じ" {
  let rels = rel("rId1", "image", "../media/image1.png")
  let bytes = @testbook.build(
    drawing_parts(
      two_cell(pic(2, "rId1", xfrm(0, 0, 1, 1))),
      drawing_rels=rels,
      extra=[("xl/media/image1.png", "p")],
    ),
  )
  let book = @xlsx.Book::open(bytes)
  book.drawing("S") |> ignore
  book.unplaced_media() |> ignore
  assert_eq(book.save(), bytes)
}

///|
test "drawing: xfrm の無いグループと、回したか反転したグループの子は、位置を決めず box と at を持たない" {
  let child = sp(3, xfrm(0, 0, 10, 10)) + cxn(4, xfrm(0, 0, 10, 10))
  let cases : Array[(String, String)] = [
    (
      "xfrm の無いグループ",
      "<xdr:grpSp><xdr:nvGrpSpPr><xdr:cNvPr id=\"2\" name=\"g\"/><xdr:cNvGrpSpPr/></xdr:nvGrpSpPr><xdr:grpSpPr/>\{child}</xdr:grpSp>",
    ),
    (
      "回したグループ",
      grp(
        2, "<a:xfrm rot=\"5400000\"><a:off x=\"0\" y=\"0\"/><a:ext cx=\"10\" cy=\"10\"/><a:chOff x=\"0\" y=\"0\"/><a:chExt cx=\"10\" cy=\"10\"/></a:xfrm>",
        child,
      ),
    ),
    (
      "反転したグループ",
      grp(
        2, "<a:xfrm flipH=\"1\"><a:off x=\"0\" y=\"0\"/><a:ext cx=\"10\" cy=\"10\"/><a:chOff x=\"0\" y=\"0\"/><a:chExt cx=\"10\" cy=\"10\"/></a:xfrm>",
        child,
      ),
    ),
  ]
  for c in cases {
    guard items_of(drawing_parts(two_cell(c.1))) is [g] else { fail(c.0) }
    guard g.body is Group(children=[s, l]) else { fail(c.0) }
    assert_eq(s.box, None, msg=c.0)
    assert_eq(l.box, None, msg=c.0)
    guard l.body is Connector(start~, end~, ..) else { fail(c.0) }
    assert_eq((start.at, end.at), (None, None), msg=c.0)
  }
}

///|
test "drawing: 回した図形は rot を持ち、box は回す前の箱。回したつなぎ線の端は、子の座標で回してからグループで写す" {
  guard items_of(
      drawing_parts(
        two_cell(sp(2, xfrm(0, 0, 10, 20, attrs=" rot=\"5400000\""))),
      ),
    )
    is [s] else {
    fail("1 つでない")
  }
  assert_eq(s.rot, 5400000)
  assert_eq(s.box, Some({ x: 0L, y: 0L, w: 10L, h: 20L, }))
  // 横だけ 2 倍に広げるグループの中で、(0, 0, 100, 0) の線を 90 度回す。子の座標で回すと端は (50, -50) と (50, 50)、
  // それを横 2 倍で写すと (100, -50) と (100, 50)。広げた後の箱 (0, 0, 200, 0) を回すと (100, -100) と (100, 100) になり違う
  let g = grp(
    2,
    grp_xfrm((0, 0, 200, 100), (0, 0, 100, 100)),
    cxn(3, xfrm(0, 0, 100, 0, attrs=" rot=\"5400000\"")),
  )
  guard items_of(drawing_parts(two_cell(g))) is [g] else {
    fail("1 つでない")
  }
  guard g.body is Group(children=[l]) else { fail("子が 1 つでない") }
  guard l.body is Connector(start~, end~, ..) else { fail("線でない") }
  assert_eq((start.at, end.at), (Some((100L, -50L)), Some((100L, 50L))))
}
