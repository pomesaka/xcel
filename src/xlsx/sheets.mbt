///|
/// シートの足し、名前の変更、削除の書き戻し。モデルはシートの編集を当てた順に記録し（@core.Workbook::sheet_edits）、
/// 保存は開いたときの部品にそれを当て直す。
///
/// - workbook.xml の `<sheets>` は、残るシートの元の `<sheet>` を写して name だけを直し、足したシートの `<sheet>` を足す。
///   bookViews の activeTab と firstSheet は、指すシートの新しい位置に直す（消したシートなら 0）
/// - 足したシートは空のシートの部品を作り、workbook.xml.rels と [Content_Types].xml に項目を足す
/// - 消したシートは、部品、その関係の部品、workbook.xml.rels と [Content_Types].xml の項目を外す。シートの部品の関係は、
///   アンカーの無い空の図（とその関係と項目）だけを一緒に外し、ほかの関係（コメント、表、図など）があれば断る
/// - 式と名前の定義の書き換えは、行の編集と同じ当て直し（lines.mbt の Replay）で書く
/// - ハイパーリンクの行き先は、名前を変えたシートなら書き換える（lines.mbt の hyperlink_renames）
/// - 名前を変えたか消したシートを、書き換えない部品（グラフ、ピボットのキャッシュ、表、シートの拡張）が指していれば断る
/// FIXME: docProps/app.xml のシートの名前の一覧（TitlesOfParts）は書き直さない。Excel は開くときにこれを読まない（未検証）

///|
/// シートの編集の当て直しに要るもの。
priv struct SheetHistory {
  /// 行の編集。シートの名前は開いたときの名前に直してある。足したシートの行の編集は入れない（元の部品が無い）
  lines : Array[(String, @core.LineEdit)]
  /// シートの名前の変更と削除（その時点の名前, 新しい名前。消したら None, 編集の前のシートの並び）。当てた順。
  /// 並びは、3D 参照の端のシートを消したときに端を寄せるのに使う（@formula.sheet_rewrite）
  renames : Array[(String, String?, Array[String])]
  /// 今のシートごとの、開いたときの位置。足したシートは None
  origins : Array[Int32?]
  /// シートの編集を当て直した後の、今のシートの名前。モデルの名前と違えば、記録の無い名前の変更なので断る
  names : Array[String]
  /// シートの編集が 1 つでもあるか
  edited : Bool
}

///|
/// ブックに記録された行の編集とシートの編集から、当て直しに要るものを作る。
/// 行の編集は、その時点のシートの名前で記録されているので、シートの編集を同じ順にたどって開いたときの名前に直す。
fn sheet_history(book : Book) -> SheetHistory {
  let originals = book.parts.sheet_names.map(p => p.0)
  // 今のシートの（開いたときの位置, 今の名前）
  let cur : Array[(Int32?, String)] = originals.mapi((k, n) => (Some(k), n))
  let find = (name : String) => {
    let lower = name.to_lower()
    cur.search_by(c => c.1.to_lower() == lower)
  }
  let renames = []
  let steps = book.workbook.sheet_edits()
  let mut next = 0
  let apply = (until : Int32) => {
    while next < steps.length() && steps[next].0 <= until {
      match steps[next].1 {
        Add(name~) => cur.push((None, name))
        Rename(from~, to~) =>
          if find(from) is Some(i) {
            renames.push((cur[i].1, Some(to), cur.map(c => c.1)))
            cur[i] = (cur[i].0, to)
          }
        Delete(name~) =>
          if find(name) is Some(i) {
            renames.push((cur[i].1, None, cur.map(c => c.1)))
            cur.remove(i) |> ignore
          }
      }
      next += 1
    }
  }
  let lines = []
  for j, e in book.workbook.line_edits() {
    apply(j)
    if find(e.0) is Some(i) && cur[i].0 is Some(k) {
      lines.push((originals[k], e.1))
    }
  }
  apply(2147483647)
  {
    lines,
    renames,
    origins: cur.map(c => c.0),
    names: cur.map(c => c.1),
    edited: !steps.is_empty(),
  }
}

///|
/// 開いたときの名前の定義に、行の編集とシートの編集を当て直した結果。（開いたときの位置, 名前の定義）の並びで、
/// 消したシートだけの名前は除く。モデルの Workbook::apply_line_edit と apply_sheet_edit と同じ決まり。
fn names_after(
  book : Book,
  history : SheetHistory,
) -> Array[(Int32, @core.DefinedName)] raise XlsxError {
  let part = book.parts.workbook
  let mut names = book.parts.defined_names
  let mut sheets = book.parts.sheet_names.map(p => p.0)
  for e in history.lines {
    names = model(
      part,
      @core.rewrite_defined_names(
        names,
        sheets,
        @formula.line_edit_rewrite(e.0, e.1),
      ),
    )
  }
  let mut out = names.mapi((k, d) => (k, d))
  for r in history.renames {
    let rewritten = model(
      part,
      @core.rewrite_defined_names(
        out.map(p => p.1),
        sheets,
        @formula.sheet_rewrite(r.0, r.1, sheets=r.2),
      ),
    )
    out = out.mapi((k, p) => (p.0, rewritten[k]))
    let lower = r.0.to_lower()
    guard sheets.search_by(n => n.to_lower() == lower) is Some(i) else {
      continue
    }
    match r.1 {
      Some(to) => sheets = sheets.mapi((k, n) => if k == i { to } else { n })
      None => {
        let kept = @core.names_after_sheet_delete(out.map(p => p.1), i)
        out = out
          .filter(p => p.1.local_sheet != Some(i))
          .mapi((k, p) => (p.0, kept[k]))
        sheets = sheets.filter(n => n.to_lower() != lower)
      }
    }
  }
  out
}

///|
/// 名前を変えたか消したシートを、書き換えない部品が指していないかを確かめる。指していれば断る。
fn check_renamed_refs(
  archive : Overlay,
  book : Book,
  history : SheetHistory,
) -> Unit raise XlsxError {
  if history.renames.is_empty() {
    return
  }
  let names = history.renames.map(r => r.0)
  check_outside_names(archive, names)
  for p in book.parts.sheets {
    guard p is Some(part) else { continue }
    let (_, src) = part_text(archive, part)
    for c in top_level(part, src).children {
      // ハイパーリンクの行き先は part_edits が書き換える
      guard c.name == "extLst" else { continue }
      let text = src.unsafe_substring(start=c.span.start, end=c.span.end)
      for n in names {
        if mentions_sheet(text, n) {
          raise fail(
            part, "an extension of a sheet refers to a renamed or deleted sheet",
          )
        }
      }
    }
  }
}

///|
let worksheet_type : String = "application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"

///|
let worksheet_rel : String = "http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet"

///|
/// 足したシートの部品の中身。セルは save_sheet が書く。
let empty_worksheet : String = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\r\n" +
  "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" " +
  "xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\">" +
  "<dimension ref=\"A1\"/><sheetViews><sheetView workbookViewId=\"0\"/></sheetViews>" +
  "<sheetFormatPr defaultRowHeight=\"15\"/><sheetData></sheetData>" +
  "<pageMargins left=\"0.7\" right=\"0.7\" top=\"0.75\" bottom=\"0.75\" header=\"0.3\" footer=\"0.3\"/>" +
  "</worksheet>"

///|
/// workbook.xml のシートの並びと、シートの部品の足し外しを書く。今のシートごとの部品を返す（グラフのシートは None）。
fn save_sheet_list(
  archive : Overlay,
  book : Book,
  history : SheetHistory,
) -> Array[String?] raise XlsxError {
  let part = book.parts.workbook
  let wb = book.workbook
  let (bom, src) = part_text(archive, part)
  let top = top_level(part, src)
  guard top.children.search_by(c => c.name == "sheets") is Some(si) else {
    raise fail(part, "no sheets")
  }
  let span = top.children[si].span
  let sheets_src = src.unsafe_substring(start=span.start, end=span.end)
  let sheets_el = element_of(part, sheets_src)
  let originals = children(sheets_el, "sheet").to_array()
  // 関係の id の属性の（名前, 値）
  let rel_attr = (e : @xml.Element) => {
    e.attrs
    .iter()
    .find_first(a => a.name.has_suffix(":id"))
    .bind(a => e.attr(a.name).map(v => (a.name, v)))
  }
  let rels_part = rels_name(part)
  // 消したシート
  for k, el in originals {
    if history.origins.contains(Some(k)) {
      continue
    }
    guard book.parts.sheets[k] is Some(sheet_part) else {
      raise fail(part, "deleting a chart sheet is not supported")
    }
    remove_sheet_part(archive, sheet_part)
    if rel_attr(el) is Some((_, id)) {
      remove_children(archive, rels_part, c => {
        c.name == "Relationship" && c.attrs.get("Id") == Some(id)
      })
    }
  }
  // 足したシートの部品と関係
  let prefix = match sheets_el.name.split_once(":") {
    Some((p, _)) => p.to_owned() + ":"
    None => ""
  }
  let id_attr = match originals.get(0).bind(el => rel_attr(el)) {
    Some((n, _)) => n
    None => "r:id"
  }
  let mut sheet_id = originals.fold(init=0, (m, el) => {
    match
      el
      .attr("sheetId")
      .bind(t => Some(@string.parse_int(t, radix=10)) catch { _ => None }) {
      Some(n) if n > m => n
      _ => m
    }
  })
  let out = StringBuilder()
  let (open, close) = open_close(
    sheets_src.unsafe_substring(start=0, end=span.tag_end - span.start),
  )
  out.write_string(open)
  let parts : Array[String?] = []
  for i, s in wb.sheets() {
    match history.origins[i] {
      Some(k) => {
        let el = originals[k]
        if el.attr("name") != Some(s.name()) {
          set_attr(part, el, "name", s.name())
        }
        out.write_string(el.to_string())
        parts.push(book.parts.sheets[k])
      }
      None => {
        let mut n = 1
        while archive.has("xl/worksheets/sheet\{n}.xml") {
          n += 1
        }
        let path = "xl/worksheets/sheet\{n}.xml"
        put_text(archive, path, false, empty_worksheet)
        let id = add_relationship(
          archive,
          part,
          worksheet_rel,
          "worksheets/sheet\{n}.xml",
        )
        add_override(archive, path, worksheet_type)
        sheet_id += 1
        let name = @xml.escape_attr(s.name(), Double) catch {
          e => raise fail(part, "\{e}")
        }
        out.write_string(
          "<\{prefix}sheet name=\"\{name}\" sheetId=\"\{sheet_id}\" \{id_attr}=\"\{id}\"/>",
        )
        parts.push(Some(path))
      }
    }
  }
  out.write_string(close)
  let edits = [(span.start, span.end, out.to_string())]
  // bookViews の activeTab と firstSheet を新しい位置に直す
  if top.children.search_by(c => c.name == "bookViews") is Some(bi) {
    let b = top.children[bi].span
    let views = element_of(part, src.unsafe_substring(start=b.start, end=b.end))
    let mut changed = false
    for v in children(views, "workbookView") {
      for attr in ["activeTab", "firstSheet"] {
        guard v
          .attr(attr)
          .bind(t => Some(@string.parse_int(t, radix=10)) catch { _ => None })
          is Some(k) else {
          continue
        }
        let now = history.origins.search(Some(k)).unwrap_or(0)
        if now != k {
          set_attr(part, v, attr, now.to_string())
          changed = true
        }
      }
    }
    if changed {
      edits.push((b.start, b.end, views.to_string()))
    }
  }
  // bookViews は sheets の前にあるので、位置の順に並べてから当てる
  edits.sort_by_key(e => e.0)
  // 名前を変えて戻したなど、中身が元と同じなら書かない（圧縮し直すとバイト列が変わるため）
  let text = apply_edits(src, edits)
  if text != src {
    put_text(archive, part, bom, text)
  }
  parts
}

///|
/// シートの部品と一緒に外す関係の部品（アンカーの無い空の図）。ほかの関係があれば断る。
fn removable_parts(
  archive : Overlay,
  part : String,
) -> Array[String] raise XlsxError {
  let (_, src) = part_text(archive, part)
  let top = top_level(part, src)
  let out = []
  for r in read_rels(archive, part) {
    let drawing = top.children.search_by(c => {
      c.name == "drawing" &&
      c.attrs
      .iter()
      .any(a => (a.0 == "id" || a.0.has_suffix(":id")) && a.1 == r.id)
    })
    guard drawing is Some(d) && empty_drawing(archive, part, top.children[d]) else {
      raise fail(
        part, "deleting a sheet with comments, tables, drawings or other related parts is not supported",
      )
    }
    out.push(r.target)
  }
  out
}

///|
/// シートの部品と、その関係の部品、[Content_Types].xml の項目を外す。関係はアンカーの無い空の図だけを一緒に外し、
/// ほかの関係があれば断る。
fn remove_sheet_part(archive : Overlay, part : String) -> Unit raise XlsxError {
  for p in removable_parts(archive, part) {
    remove_part(archive, p)
  }
  remove_part(archive, part)
}

///|
/// 部品と、その関係の部品、[Content_Types].xml の項目を外す。
fn remove_part(archive : Overlay, part : String) -> Unit raise XlsxError {
  archive.remove(part)
  let rels_part = rels_name(part)
  if archive.has(rels_part) {
    archive.remove(rels_part)
  }
  remove_children(archive, "[Content_Types].xml", c => {
    c.name == "Override" && c.attrs.get("PartName") == Some("/" + part)
  })
}

///|
/// 部品の根の要素の終わりの直前に、子の文字を足す。
fn add_child(
  archive : Overlay,
  part : String,
  child : String,
) -> Unit raise XlsxError {
  let (bom, src) = part_text(archive, part)
  let top = top_level(part, src)
  // 根の終わりのタグ `</…>` の始まり
  guard src.rev_find("</") is Some(at) && at >= top.root.start else {
    raise fail(part, "no closing tag")
  }
  put_text(archive, part, bom, apply_edits(src, [(at, at, child)]))
}

///|
/// シートの編集を当てる前に、保存で断ることになる編集かを確かめる。断るなら XlsxError。
/// 編集はモデルに当てると元に戻しにくいので、編集を受ける口（サーバー）は Workbook::apply_sheet_edit の前にこれを呼ぶ。
/// 確かめるのは、名前を変えるか消すシートを書き換えない部品が指していないか（check_renamed_refs と同じ）と、
/// 消すシートの部品の関係（removable_parts）。足したシートは開いたときの部品に無いので確かめない。
pub fn Book::check_sheet_edit(
  self : Book,
  edit : @core.SheetEdit,
) -> Unit raise XlsxError {
  let name = match edit {
    Add(..) => return
    Rename(from~, ..) => from
    Delete(name~) => name
  }
  let history = sheet_history(self)
  let lower = name.to_lower()
  guard history.names.search_by(n => n.to_lower() == lower) is Some(i) &&
    history.origins[i] is Some(k) else {
    return
  }
  let archive = Overlay::new(self.zip)
  let origin = self.parts.sheet_names[k].0
  check_renamed_refs(archive, self, {
    lines: [],
    renames: [(origin, None, [])],
    origins: [],
    names: [],
    edited: true,
  })
  if edit is Delete(..) {
    match self.parts.sheets[k] {
      Some(part) => removable_parts(archive, part) |> ignore
      None =>
        raise fail(
          self.parts.workbook,
          "deleting a chart sheet is not supported",
        )
    }
  }
}

///|
/// owner の部品の関係の部品に、関係を足し、その id を返す。id は `rId<数>` のうち使っていない最も小さい数。
/// target は owner からの相対の位置（`worksheets/sheet3.xml`）。関係の部品が無ければ断る。
fn add_relationship(
  archive : Overlay,
  owner : String,
  kind : String,
  target : String,
) -> String raise XlsxError {
  let rels = read_rels(archive, owner)
  let mut n = 1
  while rels.iter().any(r => r.id == "rId\{n}") {
    n += 1
  }
  let id = "rId\{n}"
  add_child(
    archive,
    rels_name(owner),
    "<Relationship Id=\"\{id}\" Type=\"\{kind}\" Target=\"\{target}\"/>",
  )
  id
}

///|
/// [Content_Types].xml に、部品の種類の項目を足す。part は先頭の `/` を付けない名前。
fn add_override(
  archive : Overlay,
  part : String,
  content_type : String,
) -> Unit raise XlsxError {
  add_child(
    archive,
    "[Content_Types].xml",
    "<Override PartName=\"/\{part}\" ContentType=\"\{content_type}\"/>",
  )
}

///|
/// シートの拡張（`<extLst>`）に、x14 の条件付き書式か入力規則があるか。足したシート（開いたときに無かったもの）は false。
/// 規則の編集の口が、この規則を見ないまま範囲の重なりと priority を決めないよう、編集を断るのに使う。
pub fn Book::rule_extensions(
  self : Book,
  sheet : String,
) -> Bool raise XlsxError {
  let history = sheet_history(self)
  let lower = sheet.to_lower()
  guard history.names.search_by(n => n.to_lower() == lower) is Some(i) &&
    history.origins[i] is Some(k) &&
    self.parts.sheets[k] is Some(part) else {
    return false
  }
  let (_, src) = part_text(Overlay::new(self.zip), part)
  let top = top_level(part, src)
  top.children
  .iter()
  .any(c => {
    if c.name != "extLst" {
      return false
    }
    let text = src.unsafe_substring(start=c.span.start, end=c.span.end)
    text.contains("conditionalFormatting") || text.contains("dataValidation")
  })
}
