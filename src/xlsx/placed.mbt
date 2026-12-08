///|
/// シートに付く、セルの位置を持つ部品（表、メモ、図）の位置と、行と列の編集の書き戻し。
/// core のモデルには入れず、ハイパーリンクの ref と同じく、開いたときの部品から読み、記録した行と列の編集を保存で当て直す。
/// 編集の前の確かめ（Book::check_line_edit）と保存（save_placed）は、同じ Placed::check で断る。
///
/// - 表: ref と、中の autoFilter と sortState の ref を範囲と同じにずらす（中への挿入で伸びる）。計算列と集計の式は
///   参照をずらす。見出しの行か集計の行を消す、データの行が無くなる、表を全部消す、表の列を足すか消す編集は断る
/// - メモ: comments の ref、VML の x:Row と x:Column、スレッドのコメントの ref をセルと一緒に動かす。VML の x:Anchor
///   （メモの箱の位置）は、セルが動いた差だけずらし、大きさを変えない。消えたセルのメモは、3 つの部品から消す
/// - 図: twoCellAnchor（editAs が twoCell か無い）は from と to を別々に動かす（中への挿入で伸び、削除で縮む）。
///   oneCellAnchor と editAs="oneCell" は from が動いた差だけ動かし、大きさを保つ。absoluteAnchor と editAs="absolute" は動かさない
///
/// Excel の実際の挙動（見出しの行の削除、図の全部の削除、メモの箱の位置）は確かめていない。
/// FIXME: 見出しか集計の行を消す、表か図を全部消す、表の列を足すか消す編集は、Excel は受ける（未検証）。今は断る

///|
/// シートの、セルの位置を持つ部品の、開いたときの位置。
priv struct Placed {
  tables : Array[TablePlace]
  notes : NotesPlace?
  drawing : DrawingPlace?
}

///|
/// 1 つの表（xl/tables/tableN.xml）と、部品から読んだ表。動かし方の決まりは core の Table::after_edit。
priv struct TablePlace {
  part : String
  /// 部品から読んだ表。モデルが断った表（Book の warnings に出たもの）も、ここでは部品のとおりに持つ。
  /// 列の数が範囲の幅と違えば、columns は幅に合わせた名前の無い列（式だけを残す）
  table : @core.Table
  /// モデルに読んだ表なら、その名前。読めずに warnings に出た表は None で、列の数と名前を変えない（部品の列を書けないため）
  model : String?
}

///|
/// メモ（legacy のコメント）。cells はメモのセル（comments の部品の comment の ref の順。部品が無ければ VML の箱の順）。
priv struct NotesPlace {
  /// comments の部品。Excel は必ず置くが、無ければ VML の箱だけを動かす
  comments : String?
  /// メモの箱を描く VML の部品（legacyDrawing）
  vml : String
  /// スレッドのコメントの部品
  threaded : String?
  cells : Array[@core.CellRef]
}

///|
/// 図の部品（xl/drawings/drawingN.xml）と、根の直下のアンカーの並び。
priv struct DrawingPlace {
  part : String
  anchors : Array[Anchor]
}

///|
/// 図のアンカー。
#derive(Eq)
priv enum Anchor {
  /// 両端がセルと一緒に動く（twoCellAnchor の editAs が twoCell か無い）
  TwoCell(from~ : Mark, to~ : Mark)
  /// 左上だけがセルと一緒に動き、大きさを保つ（oneCellAnchor は to が無い。twoCellAnchor の editAs="oneCell" は to を同じ差だけ動かす）
  OneCell(from~ : Mark, to~ : Mark?)
  /// 動かない（absoluteAnchor、twoCellAnchor の editAs="absolute"）
  Absolute
}

///|
/// アンカーの点。セル（0 から数えた行と列）と、セルの左上からのずれ（EMU）。
#derive(Eq)
priv struct Mark {
  row : Int32
  row_off : Int64
  col : Int32
  col_off : Int64
}

///|
fn Mark::pos(self : Mark, axis : @core.Axis) -> Int32 {
  match axis {
    Rows => self.row
    Cols => self.col
  }
}

///|
fn Mark::off(self : Mark, axis : @core.Axis) -> Int64 {
  match axis {
    Rows => self.row_off
    Cols => self.col_off
  }
}

///|
fn Mark::at(self : Mark, axis : @core.Axis, pos : Int32, off : Int64) -> Mark {
  match axis {
    Rows => { ..self, row: pos, row_off: off, }
    Cols => { ..self, col: pos, col_off: off, }
  }
}

///|
/// 点を 1 つの編集で動かす。消える行か列の中の点は、消えた所（残った次の行か列の頭）に寄せる。
/// end は図の右下の点か。右下の点がちょうど挿入の位置の頭（ずれ 0）にあれば、図はその行を覆わないので動かさない。
/// シートの端の外へ出れば None。
fn Mark::moved(self : Mark, e : @core.LineEdit, end : Bool) -> Mark? {
  let axis = e.axis()
  let (i, off) = (self.pos(axis), self.off(axis))
  match e {
    Insert(at~, ..) if end && i == at && off == 0L => Some(self)
    Insert(..) => e.index(i).map(n => self.at(axis, n, off))
    Delete(at~, ..) =>
      match e.index(i) {
        Some(n) => Some(self.at(axis, n, off))
        None => Some(self.at(axis, at, 0L))
      }
  }
}

///|
fn axis_limit(axis : @core.Axis) -> Int32 {
  match axis {
    Rows => @core.MAX_ROWS
    Cols => @core.MAX_COLS
  }
}

///|
/// アンカーを 1 つの編集で動かす。断るなら理由。
fn Anchor::after_one(
  self : Anchor,
  e : @core.LineEdit,
) -> Result[Anchor, String] {
  // 帯の編集は、図の下のセルを動かすなら断り、動かさないなら図もそのまま
  if e.across() is Band(..) {
    return match self.cells() {
      Some(r) if e.below().overlaps(r) =>
        Err("shifting cells under a drawing is not supported")
      _ => Ok(self)
    }
  }
  let axis = e.axis()
  match self {
    Absolute => Ok(self)
    TwoCell(from~, to~) => {
      guard from.moved(e, false) is Some(f) && to.moved(e, true) is Some(t) else {
        return Err("a drawing would go past the edge of the sheet")
      }
      let before = (from.pos(axis), from.off(axis)) <
        (to.pos(axis), to.off(axis))
      let after = (f.pos(axis), f.off(axis)) < (t.pos(axis), t.off(axis))
      // 大きさ 0 の図は、ちょうどその行への挿入で from だけが動き、向きが逆になる
      if (f.pos(axis), f.off(axis)) > (t.pos(axis), t.off(axis)) {
        return Err("a drawing of zero size cannot be moved by this edit")
      }
      if before && !after {
        return Err(
          "deleting every row or column under a drawing is not supported",
        )
      }
      Ok(TwoCell(from=f, to=t))
    }
    OneCell(from~, to~) => {
      guard from.moved(e, false) is Some(f) else {
        return Err("a drawing would go past the edge of the sheet")
      }
      let d = f.pos(axis) - from.pos(axis)
      match to {
        None => Ok(OneCell(from=f, to=None))
        Some(t) => {
          let n = t.pos(axis) + d
          guard n < axis_limit(axis) else {
            return Err("a drawing would go past the edge of the sheet")
          }
          Ok(OneCell(from=f, to=Some(t.at(axis, n, t.off(axis)))))
        }
      }
    }
  }
}

///|
/// アンカーを編集の並びで順に動かす。
fn Anchor::after(
  self : Anchor,
  edits : ArrayView[@core.LineEdit],
) -> Result[Anchor, String] {
  let mut a = self
  for e in edits {
    match a.after_one(e) {
      Ok(x) => a = x
      Err(m) => return Err(m)
    }
  }
  Ok(a)
}

///|
/// アンカーが覆うセルの範囲。動かない図は None（セルの位置を持たない）。
fn Anchor::cells(self : Anchor) -> @core.Range? {
  match self {
    Absolute => None
    TwoCell(from~, to~) | OneCell(from~, to=Some(to)) =>
      Some({
        start: { row: from.row, col: from.col, },
        end: { row: to.row, col: to.col, },
      })
    OneCell(from~, to=None) =>
      Some({
        start: { row: from.row, col: from.col, },
        end: { row: from.row, col: from.col, },
      })
  }
}

///|
/// 表を編集の並びで順に動かす（core の Table::after_edit）。計算列と集計の式は、読めて参照をずらせることも確かめる。
/// sheet は表のあるシートの、開いたときの名前（式の参照の home）。
fn TablePlace::after(
  self : TablePlace,
  sheet : String,
  edits : ArrayView[@core.LineEdit],
) -> Result[@core.Table, String] {
  let mut t = self.table
  // モデルに入らなかった表の計算列の式は、部品の式に編集を当て直して書く（table_formula_after）ので、
  // 式を読む基準の最初のデータの行が動く編集は書けない。モデルの表は、モデルの式から書く
  let calculated = self.table.columns.iter().any(c => c.calculated is Some(_))
  for e in edits {
    match t.after_edit(e) {
      Ok(x) => {
        if self.model is None && calculated && t.moves_calculated_base(x, e) {
          return Err(
            "the table \{t.name} was not read (see warnings), so its first data row with a calculated column cannot be inserted or deleted",
          )
        }
        t = x
      }
      Err(m) => return Err(m)
    }
  }
  if self.model is None && t.columns.length() != self.table.columns.length() {
    return Err(
      "the table \{t.name} was not read (see warnings), so its columns cannot be inserted or deleted",
    )
  }
  // 断りの文には、どの列のどの式かを出す（直す人が式を探せるように）
  for c in self.table.columns {
    for f in [("calculated column", c.calculated), ("totals", c.totals_formula)] {
      guard f.1 is Some(text) else { continue }
      if table_formula_after(text, sheet, edits) is None {
        return Err(
          "the \{f.0} formula of the column \{c.name} of the table \{t.name} cannot be read, so its references cannot be moved: =\{text}",
        )
      }
    }
  }
  Ok(t)
}

///|
/// 表の式に編集を順に当てた綴り。読めなければ None。
fn table_formula_after(
  text : String,
  sheet : String,
  edits : ArrayView[@core.LineEdit],
) -> String? {
  let mut t = text
  for e in edits {
    match @formula.line_edit_rewrite(sheet, e)(t, sheet, 0, 0) {
      Some(x) => t = x
      None => return None
    }
  }
  Some(t)
}

///|
/// 編集の並び（そのシートの、開いたときからの全部）を当てて書き戻せるか。断るなら XlsxError。
/// sheet はシートの開いたときの名前。
fn Placed::check(
  self : Placed,
  part : String,
  sheet : String,
  edits : ArrayView[@core.LineEdit],
) -> Unit raise XlsxError {
  for t in self.tables {
    if t.after(sheet, edits) is Err(m) {
      raise fail(part, m)
    }
  }
  if self.drawing is Some(d) {
    for a in d.anchors {
      if a.after(edits) is Err(m) {
        raise fail(part, m)
      }
    }
  }
  // 帯の編集は、メモのあるセルを動かすなら断る。FIXME: Excel はメモをセルと一緒に動かす（未検証）。
  // 保存の vml の位置を帯ごとに当て直す作りを確かめていないので、今は断る
  if self.notes is Some(n) {
    for c in n.cells {
      let mut now : @core.CellRef? = Some(c)
      for e in edits {
        guard now is Some(at) else { break }
        if e.across() is Band(..) && e.below().overlaps({ start: at, end: at, }) {
          raise fail(
            part,
            "shifting the cell \{at.to_a1()} with a note is not supported",
          )
        }
        now = e.cell(at)
      }
    }
  }
}

///|
/// 範囲が表、メモ、図に掛かる理由（Placed::overlap）。range は確かめた範囲。
priv enum Overlap {
  /// 表の部品の名前
  Table(range~ : @core.Range, part~ : String)
  /// メモのあるセル
  Note(range~ : @core.Range, at~ : @core.CellRef)
  /// 図のアンカーのセルの範囲
  Drawing(range~ : @core.Range, at~ : @core.Range)
  /// 位置を求められない図
  StuckDrawing(range~ : @core.Range)
}

///|
/// 範囲の移動と並べ替えの断り（XlsxError）の文。
fn Overlap::message(self : Overlap) -> String {
  match self {
    Table(range~, part~) =>
      "the range \{range.to_a1()} overlaps the table \{part}"
    Note(range~, at~) =>
      "the range \{range.to_a1()} has a note at \{at.to_a1()}"
    Drawing(range~, at~) =>
      "the range \{range.to_a1()} is under a drawing at \{at.to_a1()}"
    StuckDrawing(range~) =>
      "the range \{range.to_a1()} is near a drawing that cannot move"
  }
}

///|
/// 範囲（今の番地）が、表、メモのセル、図のアンカーに掛かれば、その理由。lines はシートの開いたときからの行と列の編集で、
/// 今の位置を求めるのに使う。範囲の移動と並べ替えは部品を書き直さないので、掛かれば断る。
/// FIXME: Excel は、切り取りと貼り付けと並べ替えでメモをセルと一緒に動かす（未検証）
fn Placed::overlap(
  self : Placed,
  sheet : String,
  lines : ArrayView[@core.LineEdit],
  range : @core.Range,
) -> Overlap? {
  // lines は check を通った編集なので、after が断る枝（読めない式、動かせない図）には実際には届かない。届いたら断る側にする
  for t in self.tables {
    match t.after(sheet, lines) {
      Ok(x) if !x.range.overlaps(range) => ()
      _ => return Some(Table(range~, part=t.part))
    }
  }
  if self.notes is Some(n) {
    for c in n.cells {
      guard @core.cell_after(lines, c) is Some(at) else { continue }
      if range.overlaps({ start: at, end: at, }) {
        return Some(Note(range~, at~))
      }
    }
  }
  if self.drawing is Some(d) {
    for a in d.anchors {
      match a.after(lines) {
        Ok(x) =>
          match x.cells() {
            Some(r) if r.overlaps(range) => return Some(Drawing(range~, at=r))
            _ => ()
          }
        Err(_) => return Some(StuckDrawing(range~))
      }
    }
  }
  None
}

///|
/// 要素の関係の id（`r:id` などの、局所名が id の属性）。
fn rel_id(attrs : Map[String, String]) -> String? {
  attrs
  .iter()
  .find_first(a => a.0 == "id" || a.0.has_suffix(":id"))
  .map(a => a.1)
}

///|
/// 関係の id（`r:id` などの属性）が指す部品。見つからなければ断る。
fn rel_target(
  part : String,
  rels : Array[Rel],
  attrs : Map[String, String],
) -> String raise XlsxError {
  guard rel_id(attrs) is Some(id) && rels.search_by(r => r.id == id) is Some(i) else {
    raise fail(part, "a related part of the sheet is not found")
  }
  rels[i].target
}

///|
/// シートの部品の、関係の先の部品を指す子 placed（WorksheetChild::lines が Placed の子）から、表、メモ、図の位置を読む。
/// 読めない部品があれば断る（位置を書き戻せないため）。
fn read_placed(
  archive : Overlay,
  part : String,
  src : Src,
  placed : Array[(WorksheetChild, TopChild)],
  opened : Map[String, @core.Table],
) -> Placed raise XlsxError {
  let rels = read_rels(archive, part)
  let tables = []
  let mut notes : NotesPlace? = None
  let mut drawing : DrawingPlace? = None
  for p in placed {
    let (kind, c) = p
    match kind {
      TableParts => {
        let e = element_of(part, src.slice(c.span.start, c.span.end))
        for t in children(e, "tablePart") {
          let attrs : Map[String, String] = Map([])
          for a in t.attrs {
            attrs[a.name] = a.value()
          }
          let target = rel_target(part, rels, attrs)
          tables.push({
            ..read_table(archive, target),
            model: opened.get(target).map(x => x.name),
          })
        }
      }
      LegacyDrawing => {
        let vml = rel_target(part, rels, c.attrs)
        let comments = rels.search_by(r => rel_kind(r) == "comments")
        let threaded = rels.search_by(r => rel_kind(r) == "threadedComment")
        notes = Some(
          read_notes(
            archive,
            comments.map(i => rels[i].target),
            vml,
            threaded.map(i => rels[i].target),
          ),
        )
      }
      Drawing => {
        let target = rel_target(part, rels, c.attrs)
        drawing = Some({ part: target, anchors: read_anchors(archive, target), })
      }
      // lines() が Placed なのに読む枝の無い子。黙って読まずに通すと、その部品の位置をずらさずに書く
      _ => raise fail(part, "<\{c.name}> has no related part to read")
    }
  }
  // メモの部品が legacyDrawing の無いシートに付くことはない（Excel は VML で箱を描く）。あれば位置を書けないので断る
  if notes is None && rels.iter().any(r => rel_kind(r) == "comments") {
    raise fail(part, "comments without a legacy drawing are not supported")
  }
  { tables, notes, drawing, }
}

///|
/// 表の部品を、位置を書き戻すために読む。名前、列、列の数がモデルの決まりに合わなくても読む（read_table_part）。
/// 列の数が範囲の幅と違えば、式のある列だけを残して幅に合わせる（編集を確かめるのに使う。部品の列は書き換えない）。
/// 名前が無ければ部品の名前を、断る理由の文に使う。
fn read_table(archive : Overlay, part : String) -> TablePlace raise XlsxError {
  let t = read_table_part(archive, part)
  let width = t.range.end.col - t.range.start.col + 1
  let columns = if t.columns.length() == width {
    t.columns
  } else {
    let formulas = t.columns.filter(c => {
      c.calculated is Some(_) || c.totals_formula is Some(_)
    })
    Array::makei(width, i => {
      formulas
      .get(i)
      .unwrap_or({ name: "", calculated: None, totals_formula: None, })
    })
  }
  let name = if t.name.is_empty() { part } else { t.name }
  { part, table: { ..t, name, columns, }, model: None, }
}

///|
fn read_notes(
  archive : Overlay,
  comments : String?,
  vml : String,
  threaded : String?,
) -> NotesPlace raise XlsxError {
  let (_, vml_text) = part_text(archive, vml)
  // Note でない ClientData（フォームのコントロール）は、メモでないので位置を書き戻せない
  for s in vml_shapes(vml, vml_text) {
    if s.note is None {
      raise fail(
        vml, "a legacy drawing with objects other than notes is not supported",
      )
    }
  }
  guard comments is Some(name) else {
    let cells = vml_shapes(vml, vml_text).filter_map(s => {
      s.note.map(n => @core.CellRef::{ row: n.0, col: n.1, })
    })
    return { comments: None, vml, threaded, cells, }
  }
  let root = parse_part(archive, name)
  let cells = []
  if child(root, "commentList") is Some(list) {
    for c in children(list, "comment") {
      guard c.attr("ref") is Some(r) && @core.Range::parse(r) is Some(at) else {
        raise fail(name, "a comment without ref")
      }
      cells.push(at.start)
    }
  }
  { comments: Some(name), vml, threaded, cells, }
}

///|
/// VML の 1 つの v:shape。note はメモの ClientData の (行, 列)。ClientData はあるが Note でなければ None。
priv struct VmlShape {
  span : (Int32, Int32)
  note : (Int32, Int32)?
}

///|
/// VML の v:shape を文字で探す。VML は XML として読めないことがあるので、木にしない。
/// ClientData の無い shape は飛ばす（セルの位置を持たない）。
fn vml_shapes(name : String, text : Src) -> Array[VmlShape] raise XlsxError {
  let out = []
  let mut pos = 0
  while text.find(b"<v:shape", from=pos) is Some(start) {
    let after = start + 8
    // <v:shapetype> は飛ばす
    if after < text.length() &&
      !(text.bytes[after] is (b' ' | b'\t' | b'\r' | b'\n' | b'>')) {
      pos = after
      continue
    }
    guard text.find(b"</v:shape>", from=start) is Some(close) else {
      raise fail(name, "a v:shape is not closed")
    }
    let end = close + 10
    let body = text.sub(start, end)
    pos = end
    guard body.find(b"ClientData") is Some(_) else { continue }
    let note = if body.find(b"ObjectType=\"Note\"") is Some(_) {
      match (vml_int(body, "x:Row"), vml_int(body, "x:Column")) {
        (Some(r), Some(c)) => Some((r, c))
        _ => raise fail(name, "a note without x:Row or x:Column")
      }
    } else {
      None
    }
    out.push({ span: (start, end), note, })
  }
  if out.is_empty() && text.find(b"ClientData") is Some(_) {
    raise fail(
      name, "the legacy drawing is not written with the v: and x: prefixes",
    )
  }
  out
}

///|
/// VML の `<tag>数</tag>` の数。
fn vml_int(body : Src, tag : String) -> Int32? {
  guard vml_text_span(body, tag) is Some((s, e)) else { return None }
  Some(@string.parse_int(body.slice(s, e).trim())) catch {
    _ => None
  }
}

///|
/// VML の `<tag>…</tag>` の中身の位置。
fn vml_text_span(body : Src, tag : String) -> (Int32, Int32)? {
  let open = @utf8.encode("<" + tag + ">")
  guard body.find(open) is Some(i) else { return None }
  let s = i + open.length()
  guard body.find(@utf8.encode("</" + tag + ">"), from=s) is Some(e) else {
    return None
  }
  Some((s, e))
}

///|
/// 図の部品の、根の直下のアンカーを読む。
fn read_anchors(
  archive : Overlay,
  name : String,
) -> Array[Anchor] raise XlsxError {
  let (_, src) = part_text(archive, name)
  let top = top_level(name, src)
  let out = []
  for c in top.children {
    match c.name {
      "twoCellAnchor" | "oneCellAnchor" | "absoluteAnchor" =>
        out.push(
          read_anchor(
            name,
            element_of(name, src.slice(c.span.start, c.span.end)),
          ),
        )
      // Excel が新しい図（グラフの種類など）を古い版向けの図と並べて包む mc:AlternateContent は、中のアンカーを読まない
      "AlternateContent" =>
        raise fail(name, "a drawing in mc:AlternateContent cannot be moved")
      _ => ()
    }
  }
  out
}

///|
fn read_anchor(name : String, e : @xml.Element) -> Anchor raise XlsxError {
  let mark = (tag : String) => {
    guard child(e, tag) is Some(m) else {
      raise fail(name, "an anchor without \{tag}")
    }
    let num = (t : String) => {
      guard child(m, t) is Some(x) else {
        raise fail(name, "an anchor without \{t}")
      }
      @string.parse_int64(x.text().trim()) catch {
        _ => raise fail(name, "\{t} is not an integer")
      }
    }
    {
      row: num("row").to_int(),
      row_off: num("rowOff"),
      col: num("col").to_int(),
      col_off: num("colOff"),
    }
  }
  match local_name(e.name) {
    "absoluteAnchor" => Absolute
    "oneCellAnchor" => OneCell(from=mark("from"), to=None)
    _ =>
      match e.attr("editAs") {
        Some("absolute") => Absolute
        Some("oneCell") => OneCell(from=mark("from"), to=Some(mark("to")))
        _ => TwoCell(from=mark("from"), to=mark("to"))
      }
  }
}

///|
/// 表、メモ、図の部品を書く。moves はそのシートの行と列の編集（当てた順）、sheet はシートの開いたときの名前。
/// tables はモデルのそのシートの表で、表の部品の列の名前（tableColumn@name。見出しのセルを書き換えると変わる）と、
/// 計算列と集計の式（シートの名前と列の名前の変更で変わる）を合わせる。
/// 変わらない部品は元のバイト列のまま。
fn save_placed(
  archive : Overlay,
  part : String,
  sheet : String,
  placed : Placed,
  moves : Array[@core.LineEdit],
  tables : Array[@core.Table],
) -> Unit raise XlsxError {
  if !moves.is_empty() {
    placed.check(part, sheet, moves[:])
  }
  for t in placed.tables {
    let model = match t.model {
      Some(n) =>
        match tables.iter().find_first(m => m.name == n) {
          Some(m) => Some(m)
          None => raise fail(t.part, "the table \{n} is not in the sheet")
        }
      // モデルに無い表（読めずに warnings に出た表）は、列の並びと名前を変えない
      None => None
    }
    save_table(archive, t, sheet, moves, model)
  }
  if moves.is_empty() {
    return
  }
  if placed.notes is Some(n) {
    save_notes(archive, n, moves)
  }
  if placed.drawing is Some(d) {
    save_drawing(archive, d, moves)
  }
}

///|
/// 部品の `<sortState>`（text）を shift でずらした要素の全体。変わらなければ None、残らなければ空の文字。
fn sort_state_edit(
  part : String,
  text : String,
  shift : (@core.Range) -> @core.Range?,
) -> String? raise XlsxError {
  let e = element_of(part, text)
  match shift_sort_state(part, e, shift) {
    Kept(changed=true) => Some(e.to_string())
    Kept(changed=false) => None
    Gone => Some("")
  }
}

///|
/// `<sortState>` をずらした結果。
priv enum SortStateShift {
  /// 残す。changed なら要素を書き換えた
  Kept(changed~ : Bool)
  /// ref が消えたか、sortCondition が 1 つも残らない。要素ごと外す
  Gone
}

///|
/// `<sortState>` の要素 e の ref と、各 `<sortCondition>` の ref を shift で移す。e をその場で書き換える。
/// 範囲が消えた sortCondition は除く（Excel が条件の列を消したときに同じく除くかは確かめていない）。条件を持っていて
/// 全部除いたときと、sortState の ref が消えたときは Gone（元から条件の無い sortState は残す）。
/// 並べ替えの状態は表示の記録なので、外しても値は変わらない。
/// 見るのは sortState と sortCondition の ref だけで、`<extLst>` の中の ref はずらさない（Excel がそこに範囲を書くかは
/// 確かめていない）。ref の無い sortState と sortCondition は、XSD で ref が必須なので断る
fn shift_sort_state(
  part : String,
  e : @xml.Element,
  shift : (@core.Range) -> @core.Range?,
) -> SortStateShift raise XlsxError {
  let mut changed = false
  match e.attr("ref").bind(x => @core.Range::parse(x)) {
    Some(r) =>
      match shift(r) {
        None => return Gone
        Some(moved) =>
          if moved != r {
            set_attr(part, e, "ref", moved.to_a1())
            changed = true
          }
      }
    None => raise fail(part, "sortState without ref")
  }
  let kept : Array[@xml.Node] = []
  let mut read = 0
  let mut kept_conditions = 0
  for node in e.children {
    guard node is Element(sc) && named(sc, "sortCondition") else {
      kept.push(node)
      continue
    }
    guard sc.attr("ref").bind(x => @core.Range::parse(x)) is Some(r) else {
      raise fail(part, "sortCondition without ref")
    }
    read += 1
    match shift(r) {
      None => changed = true
      Some(moved) => {
        if moved != r {
          set_attr(part, sc, "ref", moved.to_a1())
          changed = true
        }
        kept_conditions += 1
        kept.push(node)
      }
    }
  }
  if read > 0 && kept_conditions == 0 {
    return Gone
  }
  e.children.clear()
  e.children.append(kept)
  Kept(changed~)
}

///|
/// 要素の文字を value にする。
fn set_text(
  name : String,
  e : @xml.Element,
  value : String,
) -> Unit raise XlsxError {
  e.children.clear()
  e.children.push(
    @xml.Node::text(
      @xml.Text::of(value) catch {
        err => raise fail(name, "cannot write \{e.name}: \{err}")
      },
    ),
  )
}

///|
/// 表の部品を、編集の後の表に合わせて書き直す。ref、中の autoFilter（filterColumn の colId を列の位置で数え直し、
/// 消えた列の絞り込みは除く）と sortState（消えた列の sortCondition は除く）、tableColumns（消えた列の要素を除き、
/// 足した列は表の中で一意な id の要素を足す）、計算列と集計の式の参照。列の名前（tableColumn@name）は、モデルの表（model）の
/// 列の名前にする。モデルに無い表（読めずに warnings に出た表）は、列の並びと名前を変えない。
/// FIXME: 表の列を id か名前で指すほかの部品（スライサーのキャッシュの tableSlicerCache の tableId と column、
/// クエリーテーブルの queryTableField の tableColumnId、表を元にしたピボットのキャッシュの worksheetSource と cacheField）を
/// 確かめずに、列の挿入、削除、名前の変更を書く。これらのあるブックでは、列の数か名前を変える編集を断る
fn save_table(
  archive : Overlay,
  t : TablePlace,
  sheet : String,
  moves : Array[@core.LineEdit],
  model : @core.Table?,
) -> Unit raise XlsxError {
  let name = t.part
  let after = match t.after(sheet, moves[:]) {
    Ok(x) => x
    Err(m) => raise fail(name, m)
  }
  let old = t.table.range
  let range = after.range
  // 元の列の、編集の後の位置（消えれば None）。オートフィルターの colId と同じ決まりで数える
  let moved = (i : Int32) => @core.filter_col_after(old, range, moves[:], i)
  let (bom, src) = part_text(archive, name)
  let top = top_level(name, src)
  let edits : Array[TextEdit] = []
  if range != old {
    let tag = src.slice(top.root.start, top.root.tag_end)
    edits.push({
      start: top.root.start,
      end: top.root.tag_end,
      text: start_tag(name, tag, [("ref", Some(range.to_a1()))]),
    })
  }
  let shift = (r : @core.Range) => t.table.inner_after(range, r, moves[:])
  for c in top.children {
    let slice = src.slice(c.span.start, c.span.end)
    match c.name {
      "autoFilter" => {
        let e = element_of(name, slice)
        // ref の無い autoFilter（ref は省ける属性）は動かすものが無いので触らない
        guard e.attr("ref").bind(x => @core.Range::parse(x)) is Some(r) else {
          continue
        }
        guard shift(r) is Some(new) else {
          raise fail(name, "the range \{r.to_a1()} would be deleted")
        }
        if auto_filter_edit(name, slice, r, new, moves, shift) is Some(text) {
          edits.push({ start: c.span.start, end: c.span.end, text, })
        }
      }
      // 範囲が消えたか、並べ替えの列を全部消したら、オートフィルターの中のものと同じく除く
      "sortState" =>
        if sort_state_edit(name, slice, shift) is Some(text) {
          edits.push({ start: c.span.start, end: c.span.end, text, })
        }
      "tableColumns" => {
        let e = element_of(name, slice)
        let mut formulas_changed = false
        let cols = children(e, "tableColumn").to_array()
        let width = range.end.col - range.start.col + 1
        let slots : Array[@xml.Element?] = Array::make(width, None)
        let mut max_id = 0
        for i, col in cols {
          max_id = max_id.max(attr_int(name, col, "id").unwrap_or(0))
          if moved(i) is Some(k) && k >= 0 && k < width {
            slots[k] = Some(col)
          }
          for f in col.elements() {
            guard named(f, "calculatedColumnFormula") ||
              named(f, "totalsRowFormula") else {
              continue
            }
            let before = f.text()
            guard table_formula_after(before, sheet, moves[:]) is Some(text) else {
              raise fail(name, "cannot read the formula \{before}")
            }
            if text != before {
              set_text(name, f, text)
              formulas_changed = true
            }
          }
        }
        guard model is Some(m) else {
          // モデルに無い表（読めずに warnings に出た表）は列の数を変えない（TablePlace::after が断る）。
          // 部品の列の並びと名前はそのままにし、式だけを書き直す
          if formulas_changed {
            edits.push({
              start: c.span.start,
              end: c.span.end,
              text: e.to_string(),
            })
          }
          continue
        }
        guard m.range == range && m.columns.length() == width else {
          raise fail(
            name,
            "the table \{m.name} in the model (\{m.range.to_a1()}, \{m.columns.length()} columns) differs from its part after the edits (\{range.to_a1()})",
          )
        }
        let tag = cols.get(0).map(x => x.name).unwrap_or("tableColumn")
        let mut changed = formulas_changed
        for i in 0..<cols.length() {
          if !(moved(i) is Some(k) && k >= 0 && k < width) {
            changed = true
          }
        }
        let out : Array[@xml.Node] = []
        for k, slot in slots {
          let col = match slot {
            Some(col) => col
            None => {
              // 足した列
              max_id += 1
              changed = true
              element_of(name, "<\{tag} id=\"\{max_id}\"/>")
            }
          }
          let want = m.columns[k].name
          if col.attr("name").map(decode_xstring) != Some(want) {
            set_attr(name, col, "name", encode_xstring(want))
            changed = true
          }
          if model_formulas(name, col, m.columns[k]) {
            changed = true
          }
          out.push(@xml.Node::element(col))
        }
        if changed {
          e.children.clear()
          e.children.append(out)
          set_attr(name, e, "count", width.to_string())
          edits.push({
            start: c.span.start,
            end: c.span.end,
            text: e.to_string(),
          })
        }
      }
      _ => ()
    }
  }
  put_edits(archive, name, bom, src, edits)
}

///|
/// 表の列の部品の計算列と集計の式を、モデルの式にそろえる。部品の式は編集を当て直した綴り（save_table）で、
/// 意味が同じなら（same_formula と同じ決まり）その綴りを残す。書き換えたら true。
/// モデルの式は、編集を当て直すほかに、シートの名前の変更と表の列の名前の変更で変わる。
/// 部品とモデルで式のある無しが違えば断る（式を足すか消す編集はまだ無い）。
fn model_formulas(
  part : String,
  col : @xml.Element,
  model : @core.TableColumn,
) -> Bool raise XlsxError {
  let mut changed = false
  for
    pair in [
      ("calculatedColumnFormula", model.calculated),
      ("totalsRowFormula", model.totals_formula),
    ] {
    let (tag, want) = pair
    let found = col.elements().filter(f => named(f, tag)).collect()
    match (found.get(0), want) {
      (None, None) => ()
      (Some(f), Some(w)) =>
        if !same_formula(
            Some(@core.Formula::normal(f.text())),
            Some(@core.Formula::normal(w)),
          ) {
          set_text(part, f, w)
          changed = true
        }
      _ =>
        raise fail(
          part,
          "the \{tag} of the column \{model.name} differs between the part and the model",
        )
    }
  }
  changed
}

///|
fn save_notes(
  archive : Overlay,
  n : NotesPlace,
  moves : Array[@core.LineEdit],
) -> Unit raise XlsxError {
  if n.comments is Some(name) {
    let (bom, src) = part_text(archive, name)
    let top = top_level(name, src)
    let edits : Array[TextEdit] = []
    for c in top.children {
      guard c.name == "commentList" else { continue }
      let e = element_of(name, src.slice(c.span.start, c.span.end))
      let mut changed = false
      let gone : Array[@xml.Element] = []
      for x in children(e, "comment") {
        guard x.attr("ref") is Some(r) && @core.Range::parse(r) is Some(at) else {
          continue
        }
        match @core.cell_after(moves[:], at.start) {
          None => {
            gone.push(x)
            changed = true
          }
          Some(to) if to != at.start => {
            set_attr(name, x, "ref", to.to_a1())
            changed = true
          }
          Some(_) => ()
        }
      }
      e.children.retain(node => {
        !(node is Element(x) && gone.iter().any(g => physical_equal(g, x)))
      })
      if changed {
        edits.push({
          start: c.span.start,
          end: c.span.end,
          text: e.to_string(),
        })
      }
    }
    put_edits(archive, name, bom, src, edits)
  }
  save_vml(archive, n.vml, moves)
  if n.threaded is Some(name) {
    let (bom, src) = part_text(archive, name)
    let top = top_level(name, src)
    let edits : Array[TextEdit] = []
    for c in top.children {
      guard c.name == "threadedComment" &&
        c.attrs.get("ref") is Some(r) &&
        @core.Range::parse(r) is Some(at) else {
        continue
      }
      match @core.cell_after(moves[:], at.start) {
        None => edits.push({ start: c.span.start, end: c.span.end, text: "", })
        Some(to) if to != at.start => {
          let tag = src.slice(c.span.start, c.span.tag_end)
          edits.push({
            start: c.span.start,
            end: c.span.tag_end,
            text: start_tag(name, tag, [("ref", Some(to.to_a1()))]),
          })
        }
        Some(_) => ()
      }
    }
    put_edits(archive, name, bom, src, edits)
  }
}

///|
/// VML のメモの箱を、セルと一緒に動かす。消えたセルの箱は消す。
fn save_vml(
  archive : Overlay,
  name : String,
  moves : Array[@core.LineEdit],
) -> Unit raise XlsxError {
  let (bom, src) = part_text(archive, name)
  let edits : Array[TextEdit] = []
  for s in vml_shapes(name, src) {
    guard s.note is Some((row, col)) else { continue }
    let (start, end) = s.span
    match @core.cell_after(moves[:], { row, col, }) {
      None => edits.push({ start, end, text: "", })
      Some(to) if to.row != row || to.col != col => {
        let body = src.sub(start, end)
        let inner : Array[TextEdit] = []
        let put = (tag : String, text : String) => {
          if vml_text_span(body, tag) is Some((a, b)) {
            inner.push({ start: a, end: b, text, })
          }
        }
        put("x:Row", to.row.to_string())
        put("x:Column", to.col.to_string())
        if vml_text_span(body, "x:Anchor") is Some((a, b)) {
          let anchor = vml_anchor(
            name,
            body.slice(a, b),
            to.row - row,
            to.col - col,
          )
          inner.push({ start: a, end: b, text: anchor, })
        }
        sort_edits(name, inner)
        edits.push({ start, end, text: apply_edits(body, inner), })
      }
      Some(_) => ()
    }
  }
  put_edits(archive, name, bom, src, edits)
}

///|
/// x:Anchor（左の列, ずれ, 上の行, ずれ, 右の列, ずれ, 下の行, ずれ）の行と列を、drow と dcol だけずらす。
/// 箱が 0 より前に出るなら、0 で止めて大きさを保つ（左上と右下を同じだけ動かす）。
fn vml_anchor(
  name : String,
  text : String,
  drow : Int32,
  dcol : Int32,
) -> String raise XlsxError {
  let items = text.split(",").map(s => s.trim().to_owned()).collect()
  guard items.length() == 8 else {
    raise fail(name, "x:Anchor does not have 8 numbers")
  }
  let n = []
  for s in items {
    n.push(
      @string.parse_int(s) catch {
        _ => raise fail(name, "x:Anchor has a number that is not an integer")
      },
    )
  }
  let clamp = (d : Int32, a : Int32, b : Int32) => {
    let low = -(if a < b { a } else { b })
    if d < low {
      low
    } else {
      d
    }
  }
  let dc = clamp(dcol, n[0], n[4])
  let dr = clamp(drow, n[2], n[6])
  n[0] += dc
  n[4] += dc
  n[2] += dr
  n[6] += dr
  n.map(x => x.to_string()).join(", ")
}

///|
fn save_drawing(
  archive : Overlay,
  d : DrawingPlace,
  moves : Array[@core.LineEdit],
) -> Unit raise XlsxError {
  let name = d.part
  let (bom, src) = part_text(archive, name)
  let top = top_level(name, src)
  let edits : Array[TextEdit] = []
  let mut k = 0
  for c in top.children {
    guard c.name == "twoCellAnchor" ||
      c.name == "oneCellAnchor" ||
      c.name == "absoluteAnchor" else {
      continue
    }
    let before = d.anchors[k]
    k += 1
    let after = match before.after(moves[:]) {
      Ok(a) => a
      Err(m) => raise fail(name, m)
    }
    guard after != before else { continue }
    let e = element_of(name, src.slice(c.span.start, c.span.end))
    let write = (tag : String, m : Mark) => {
      guard child(e, tag) is Some(x) else { return }
      let put = (t : String, v : String) => {
        if child(x, t) is Some(y) {
          set_text(name, y, v)
        }
      }
      put("row", m.row.to_string())
      put("rowOff", m.row_off.to_string())
      put("col", m.col.to_string())
      put("colOff", m.col_off.to_string())
    }
    match after {
      TwoCell(from~, to~) | OneCell(from~, to=Some(to)) => {
        write("from", from)
        write("to", to)
      }
      OneCell(from~, to=None) => write("from", from)
      Absolute => ()
    }
    edits.push({ start: c.span.start, end: c.span.end, text: e.to_string(), })
  }
  put_edits(archive, name, bom, src, edits)
}
