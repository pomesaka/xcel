///|
/// シートの図（DrawingML の描画の部品）を、読むための値（@drawing.SheetDrawing）にする。xcel は図を編集しないので、
/// モデルに入れず、開いたときの部品と記録した行とシートの編集から毎回作る。部品は開いた後に変わらないので、
/// 部品ごとに 1 回だけ読んで覚え（Facts の drawings）、アンカーの番地は呼ぶたびに今の行の編集を当てる。
///
/// 形は ECMA-376 Part 1 の 20.5（SpreadsheetML Drawing）と 20.1（DrawingML）。要素は局所名で引く（接頭辞は書き手が選ぶ）。

///|
/// 描画の部品の根の直下の図 1 つ。anchor は開いたときのアンカー（行の編集を当てる前）。
priv struct ReadAnchor {
  anchor : Anchor
  item : @drawing.Item
}

///|
/// 今のシート sheet の図。図の部品の無いシート、足したシート、worksheet でないシートは None。
/// FIXME: グラフのシート（chartsheet）の図の部品を読む
/// 部品が読めなければ XlsxError。
pub fn Book::drawing(
  self : Book,
  sheet : String,
) -> @drawing.SheetDrawing? raise XlsxError {
  let history = sheet_history(self)
  guard self.workbook.sheet_index(sheet) is Some(i) &&
    history.origins[i] is Some(k) &&
    self.parts.sheets.get(k) is Some(Some(part)) else {
    return None
  }
  let archive = Overlay::new(self.zip)
  guard drawing_part(archive, part) is Some(name) else { return None }
  let read = match self.facts.drawings.get(name) {
    Some(r) => r
    None => {
      let r = read_drawing(archive, name, self.workbook.styles.colors().theme)
      self.facts.drawings.set(name, r)
      r
    }
  }
  let lines = moves_of(history.lines, self.parts.sheet_names[k].0)
  let items = read.map(r => {
    let anchor = match r.anchor.after(lines[:]) {
      Ok(a) => a
      // 記録した編集は Placed::check を通っているので、ここに来るのは確かめと食い違ったとき
      Err(m) => raise fail(name, m)
    }
    { ..r.item, anchor: Some(anchor.to_drawing()), }
  })
  Some({ items, })
}

///|
/// xl/media の下の部品のうち、どのシートの図も使っていないもの（名前の順）。
/// 「セル内に配置」した画像（xl/richData）とヘッダーの画像は、ここに出る。
/// FIXME: セル内に配置した画像を、それを持つセルに結ぶ
pub fn Book::unplaced_media(self : Book) -> Array[String] raise XlsxError {
  let used : Map[String, Bool] = Map([])
  for sheet in self.workbook.sheets() {
    if self.drawing(sheet.name()) is Some(d) {
      for m in d.media() {
        used.set(m, true)
      }
    }
  }
  let out = self.zip.index
    .keys()
    .filter(n => n.has_prefix("xl/media/") && !used.contains(n))
    .collect()
  out.sort_by((a, b) => a.lexical_compare(b))
  out
}

///|
/// xlsx のバイト列から、名前の部品の中身。ブックを開かずに zip だけを読む（`xcel drawing -o` が画像を取り出すのに使う）。
/// 無い部品があれば XlsxError。
pub fn read_parts(
  xlsx : BytesView,
  names : Array[String],
) -> Array[(String, Bytes)] raise XlsxError {
  let zip = Package::open(xlsx)
  names.map(n => {
    guard zip.get(n) is Some(b) else { raise fail(n, "part not found") }
    (n, b.to_owned())
  })
}

///|
/// シートの部品の、図の部品（関係の種類が drawing）の名前。worksheet は図の部品を 1 つだけ持つ。
fn[P : PartSource] drawing_part(
  archive : P,
  part : String,
) -> String? raise XlsxError {
  let rels = read_rels(archive, part)
  rels.search_by(r => rel_kind(r) == "drawing").map(i => rels[i].target)
}

///|
/// placed のアンカーを、読む値のアンカーにする。
fn Anchor::to_drawing(self : Anchor) -> @drawing.Anchor {
  let cell = (m : Mark) => ({ row: m.row, col: m.col, } : @core.CellRef)
  match self {
    TwoCell(from~, to~) => TwoCell(from=cell(from), to=cell(to))
    OneCell(from~, to~) => OneCell(from=cell(from), to=to.map(cell))
    Absolute => Absolute
  }
}

///|
/// 図を読む間に引くもの。
priv struct DrawingCtx {
  /// 描画の部品の名前（誤りの文に出す）
  part : String
  archive : Overlay
  /// 描画の部品の関係（画像とグラフの部品を引く）
  rels : Array[Rel]
  /// テーマの 12 色（clrScheme の順）。読めなかったら空
  theme : Array[UInt32]
}

///|
/// 描画の部品を読む。根の直下のアンカーごとに 1 つ。mc:AlternateContent は mc:Choice の中を読む。
fn read_drawing(
  archive : Overlay,
  part : String,
  theme : Array[UInt32],
) -> Array[ReadAnchor] raise XlsxError {
  let root = parse_part(archive, part)
  let ctx = { part, archive, rels: read_rels(archive, part), theme, }
  let out = []
  for e in chosen(root) {
    match local_name(e.name) {
      "twoCellAnchor" | "oneCellAnchor" | "absoluteAnchor" => {
        let anchor = read_anchor(part, e)
        // アンカーの子のうち図は 1 つ（from、to、pos、ext、clientData の外）
        for c in chosen(e) {
          if read_item(ctx, c, identity) is Some(item) {
            out.push({ anchor, item, })
            break
          }
        }
      }
      _ => ()
    }
  }
  out
}

///|
/// e の子の要素。mc:AlternateContent は、最初の mc:Choice の子（無ければ mc:Fallback の子）に置き換える。
/// WHY Choice: Excel は新しい書き方（図形の拡張など）を Choice に、古い版向けの近い形を Fallback に書く。
fn chosen(e : @xml.Element) -> Array[@xml.Element] {
  let out = []
  for c in e.elements() {
    if named(c, "AlternateContent") {
      let pick = match child(c, "Choice") {
        Some(x) => Some(x)
        None => child(c, "Fallback")
      }
      if pick is Some(p) {
        out.append(chosen(p))
      }
    } else {
      out.push(c)
    }
  }
  out
}

///|
/// 子の座標をシートの座標にする変換。グループの中の図の xfrm はグループの子の座標（chOff と chExt）で書く。
priv struct Frame {
  /// 子の座標の位置と大きさを、シートの座標にする（外のグループの変換も重ねる）
  /// 倍率が決まらない（chExt が 0）グループの中なら None
  apply : (@drawing.Box) -> @drawing.Box?
}

///|
let identity : Frame = { apply: b => Some(b), }

///|
/// 子の位置が決まらない（xfrm の無いグループ、回したか反転したグループの中）変換。
let nowhere : Frame = { apply: _ => None, }

///|
/// 10 進の整数。読めなければ None。
fn int_of(v : String) -> Int32? {
  Some(@string.parse_int(v)) catch {
    _ => None
  }
}

///|
/// 要素の、局所名が name の属性。
fn attr_of(e : @xml.Element, name : String) -> String? {
  for a in e.attrs {
    if local_name(a.name) == name {
      return Some(a.value())
    }
  }
  None
}

///|
fn int64_attr(
  ctx : DrawingCtx,
  e : @xml.Element,
  name : String,
) -> Int64 raise XlsxError {
  guard attr_of(e, name) is Some(v) else {
    raise fail(ctx.part, "\{e.name} without \{name}")
  }
  @string.parse_int64(v) catch {
    _ => raise fail(ctx.part, "\{e.name} \{name} is not an integer")
  }
}

///|
/// a:xfrm（graphicFrame は xdr:xfrm）の位置と大きさ、左右と上下の反転、回転（60000 分の 1 度）。
fn read_xfrm(
  ctx : DrawingCtx,
  x : @xml.Element,
) -> (@drawing.Box, Bool, Bool, Int32) raise XlsxError {
  guard child(x, "off") is Some(off) && child(x, "ext") is Some(ext) else {
    raise fail(ctx.part, "xfrm without off or ext")
  }
  let box : @drawing.Box = {
    x: int64_attr(ctx, off, "x"),
    y: int64_attr(ctx, off, "y"),
    w: int64_attr(ctx, ext, "cx"),
    h: int64_attr(ctx, ext, "cy"),
  }
  let flag = (n : String) => attr_of(x, n) is Some("1" | "true")
  let rot = attr_of(x, "rot").bind(int_of).unwrap_or(0)
  (box, flag("flipH"), flag("flipV"), rot)
}

///|
/// グループの xfrm から、子の座標をシートの座標にする変換（@drawing.Box::in_group を外の変換に重ねる）。
/// 回したか反転したグループは、子の位置を当てないので None にする（正しそうな誤った座標を出さない）。
/// FIXME: グループの xfrm の rot と flip を子に当てる
fn group_frame(
  ctx : DrawingCtx,
  outer : Frame,
  x : @xml.Element,
) -> Frame raise XlsxError {
  let (group, flip_h, flip_v, rot) = read_xfrm(ctx, x)
  if flip_h || flip_v || rot % 21600000 != 0 {
    return nowhere
  }
  guard child(x, "chOff") is Some(co) && child(x, "chExt") is Some(ce) else {
    raise fail(ctx.part, "group xfrm without chOff or chExt")
  }
  let space : @drawing.Box = {
    x: int64_attr(ctx, co, "x"),
    y: int64_attr(ctx, co, "y"),
    w: int64_attr(ctx, ce, "cx"),
    h: int64_attr(ctx, ce, "cy"),
  }
  { apply: b => b.in_group(group~, space~).bind(outer.apply), }
}

///|
/// 図 1 つを読む。図でない要素（clientData、from など）は None。
fn read_item(
  ctx : DrawingCtx,
  e : @xml.Element,
  frame : Frame,
) -> @drawing.Item? raise XlsxError {
  let kind = local_name(e.name).to_owned()
  guard kind is ("sp" | "cxnSp" | "pic" | "grpSp" | "graphicFrame") else {
    return None
  }
  let nv = e.elements().find_first(c => local_name(c.name).has_prefix("nv"))
  let c_nv = nv.bind(n => child(n, "cNvPr"))
  let id = c_nv.bind(c => attr_of(c, "id")).bind(int_of)
  let name = c_nv.bind(c => attr_of(c, "name")).unwrap_or("")
  let descr = c_nv.bind(c => attr_of(c, "descr")).unwrap_or("")
  let pr = child(e, if kind == "grpSp" { "grpSpPr" } else { "spPr" })
  let xfrm = match kind {
    "graphicFrame" => child(e, "xfrm")
    _ => pr.bind(p => child(p, "xfrm"))
  }
  // 部品に書いた（グループの子の座標の）位置、反転、回転
  let written = match xfrm {
    Some(x) => Some(read_xfrm(ctx, x))
    None => None
  }
  let box = written.bind(l => (frame.apply)(l.0))
  let rot = written.map(l => l.3).unwrap_or(0)
  let body : @drawing.Body = match kind {
    "sp" =>
      Shape(
        geom=geom_of(pr),
        text=child(e, "txBody").map(text_of).unwrap_or(""),
        fill=fill_of(ctx, e, pr),
        line=line_of(ctx, e, pr),
        media=pr.bind(p => child(p, "blipFill")).bind(b => media_of(ctx, b)),
      )
    "cxnSp" => {
      let cnv = nv.bind(n => child(n, "cNvCxnSpPr"))
      let glued = (tag : String) => cnv.bind(c => child(c, tag))
      // 端は子の座標で決めてから、点をグループの変換で写す（回転は、軸ごとに倍率の違う変換と入れ替えられない）
      let point = (p : (Int64, Int64)) => {
        let zero : @drawing.Box = { x: p.0, y: p.1, w: 0L, h: 0L, }
        (frame.apply)(zero).map(b => (b.x, b.y))
      }
      let ends = written.bind(l => {
        let (b, fh, fv, rot) = l
        let (s, t) = b.ends(flip_h=fh, flip_v=fv, rot~)
        match (point(s), point(t)) {
          (Some(s), Some(t)) => Some((s, t))
          _ => None
        }
      })
      let end_of = (tag : String, last : Bool) => {
        (
          {
            shape: glued(tag).bind(c => attr_of(c, "id")).bind(int_of),
            site: glued(tag).bind(c => attr_of(c, "idx")).bind(int_of),
            at: ends.map(e => if last { e.1 } else { e.0 }),
          } : @drawing.End)
      }
      Connector(
        geom=geom_of(pr),
        start=end_of("stCxn", false),
        end=end_of("endCxn", true),
        arrow=arrow_of(pr),
        line=line_of(ctx, e, pr),
      )
    }
    "pic" => Picture(media=child(e, "blipFill").bind(b => media_of(ctx, b)))
    "grpSp" => {
      let inner = match xfrm {
        Some(x) => group_frame(ctx, frame, x)
        // 子の xfrm を写す先が無い
        None => nowhere
      }
      let children = []
      for c in chosen(e) {
        if read_item(ctx, c, inner) is Some(i) {
          children.push(i)
        }
      }
      Group(children~)
    }
    _ => {
      let data = child(e, "graphic").bind(g => child(g, "graphicData"))
      let uri = data.bind(d => attr_of(d, "uri")).unwrap_or("")
      match data.bind(d => child(d, "chart")) {
        Some(c) => Chart(title=chart_title(ctx, c))
        None => Graphic(uri~)
      }
    }
  }
  Some({ id, name, descr, anchor: None, box, rot, body, })
}

///|
fn geom_of(pr : @xml.Element?) -> String? {
  pr.bind(p => child(p, "prstGeom")).bind(g => attr_of(g, "prst"))
}

///|
/// txBody の文字。段落（a:p）を改行でつなぎ、段落の中の a:br も改行にする。
fn text_of(body : @xml.Element) -> String {
  let paras = children(body, "p")
    .map(p => {
      let buf = StringBuilder()
      for c in p.elements() {
        match local_name(c.name) {
          "r" | "fld" =>
            if child(c, "t") is Some(t) {
              buf.write_string(t.text())
            }
          "br" => buf.write_char('\n')
          _ => ()
        }
      }
      buf.to_string()
    })
    .collect()
  paras.join("\n")
}

///|
/// 画像の塗り（blipFill）の a:blip の r:embed が指す部品。関係が無いか、外を指せば（r:link の画像も）None。
fn media_of(ctx : DrawingCtx, blip_fill : @xml.Element) -> String? {
  guard child(blip_fill, "blip").bind(b => attr_of(b, "embed")) is Some(id) &&
    ctx.rels.search_by(r => r.id == id) is Some(i) &&
    !ctx.rels[i].external else {
    return None
  }
  Some(ctx.rels[i].target)
}

///|
/// 線の矢印。a:ln の headEnd は始点、tailEnd は終点に付く。type が none か無ければ付かない。
fn arrow_of(pr : @xml.Element?) -> @drawing.Arrow {
  let ln = pr.bind(p => child(p, "ln"))
  let has = (tag : String) => {
    ln.bind(l => child(l, tag)).bind(h => attr_of(h, "type")) is Some(t) &&
    t != "none"
  }
  match (has("headEnd"), has("tailEnd")) {
    (false, false) => NoArrow
    (true, false) => AtStart
    (false, true) => AtEnd
    (true, true) => Both
  }
}

///|
/// 図形の塗り。spPr に書いてあればそれ、無ければ xdr:style の fillRef。
fn fill_of(
  ctx : DrawingCtx,
  e : @xml.Element,
  pr : @xml.Element?,
) -> @drawing.Paint? {
  match pr.bind(p => paint_in(ctx, p)) {
    Some(p) => Some(p)
    None => style_ref(ctx, e, "fillRef")
  }
}

///|
/// 線の色。spPr の a:ln に書いてあればそれ、無ければ xdr:style の lnRef。
fn line_of(
  ctx : DrawingCtx,
  e : @xml.Element,
  pr : @xml.Element?,
) -> @drawing.Paint? {
  match pr.bind(p => child(p, "ln")).bind(l => paint_in(ctx, l)) {
    Some(p) => Some(p)
    None => style_ref(ctx, e, "lnRef")
  }
}

///|
/// 要素の子の塗り（noFill、solidFill、gradFill、pattFill、blipFill、grpFill）。無ければ None。
fn paint_in(ctx : DrawingCtx, e : @xml.Element) -> @drawing.Paint? {
  for c in e.elements() {
    match local_name(c.name) {
      "noFill" => return Some(NoPaint)
      "solidFill" =>
        return Some(
          match c.elements().head() {
            Some(color) => solid(ctx, color)
            None => Solid(rgb=None, scheme=None)
          },
        )
      "gradFill" | "pattFill" | "blipFill" | "grpFill" as k =>
        return Some(Other(kind=k.to_owned()))
      _ => ()
    }
  }
  None
}

///|
/// xdr:style の fillRef か lnRef の色。idx が 0 なら塗らない（ECMA-376 20.1.4.2.10）。
/// fillRef の idx はテーマの塗りの型（fillStyleLst）の番号で、2 番より後は Office の既定のテーマではグラデーションなので、
/// 1 番のほかは単色と言わずに Other にする（テーマの fmtScheme は読まない）。線の型（lnStyleLst）は太さが違うだけなので色を出す。
fn style_ref(
  ctx : DrawingCtx,
  e : @xml.Element,
  tag : String,
) -> @drawing.Paint? {
  guard child(e, "style").bind(s => child(s, tag)) is Some(r) else {
    return None
  }
  match (tag, attr_of(r, "idx")) {
    (_, Some("0")) => return Some(NoPaint)
    ("fillRef", Some(i)) if i != "1" => return Some(Other(kind="fillRef \{i}"))
    _ => ()
  }
  r.elements().head().map(c => solid(ctx, c))
}

///|
/// DrawingML の色の要素（srgbClr、schemeClr、sysClr、prstClr など）を単色にする。
/// 明るさの変更（lumMod、tint など。alpha のほか）が付けば、rgb は解かない（正しそうな誤った色を出さない）。
fn solid(ctx : DrawingCtx, color : @xml.Element) -> @drawing.Paint {
  let changed = color.elements().any(m => local_name(m.name) != "alpha")
  let value = attr_of(color, "val")
  match local_name(color.name) {
    "srgbClr" => Solid(rgb=if changed { None } else { value }, scheme=None)
    "sysClr" =>
      Solid(
        rgb=if changed { None } else { attr_of(color, "lastClr") },
        scheme=None,
      )
    "schemeClr" => {
      let rgb = if changed {
        None
      } else {
        value.bind(v => theme_rgb(ctx.theme, v))
      }
      Solid(rgb~, scheme=value)
    }
    _ => Solid(rgb=None, scheme=None)
  }
}

///|
/// テーマの色の名前を RRGGBB にする。tx1、bg1、tx2、bg2 は dk1、lt1、dk2、lt2 の別名（Excel の既定の色の対応）。
/// テーマが読めないか、知らない名前（phClr など）なら None。
fn theme_rgb(theme : Array[UInt32], name : String) -> String? {
  let slot = match name {
    "tx1" => "dk1"
    "bg1" => "lt1"
    "tx2" => "dk2"
    "bg2" => "lt2"
    n => n
  }
  guard theme_color_names.search(slot) is Some(i) && theme.get(i) is Some(argb) else {
    return None
  }
  let hex = "0123456789ABCDEF"
  let buf = StringBuilder()
  for shift in [20, 16, 12, 8, 4, 0] {
    buf.write_char(
      hex[((argb >> shift) & 0xFU).reinterpret_as_int()].unsafe_to_char(),
    )
  }
  Some(buf.to_string())
}

///|
/// グラフの部品（c:chart の r:id の先）の題。題の文字（c:rich）か、題のセルの控えの値（c:strRef の c:strCache）。
/// 題が無いか、自動の題（系列の名前）だけなら None。c:chart の関係が無い（外を指す）ときも None。
fn chart_title(ctx : DrawingCtx, c : @xml.Element) -> String? raise XlsxError {
  guard attr_of(c, "id") is Some(id) &&
    ctx.rels.search_by(r => r.id == id) is Some(i) &&
    !ctx.rels[i].external else {
    return None
  }
  // 部品が無いか読めなければ断る（題を None にすると、題の無いグラフと見分けられない）
  let root = parse_part(ctx.archive, ctx.rels[i].target)
  guard child(root, "chart") is Some(chart) &&
    child(chart, "title") is Some(title) &&
    child(title, "tx") is Some(tx) else {
    return None
  }
  match (child(tx, "rich"), child(tx, "strRef")) {
    (Some(rich), _) => Some(text_of(rich))
    (None, Some(r)) =>
      child(r, "strCache").map(cache => {
        children(cache, "pt")
        .filter_map(pt => child(pt, "v").map(v => v.text()))
        .collect()
        .join("")
      })
    _ => None
  }
}
