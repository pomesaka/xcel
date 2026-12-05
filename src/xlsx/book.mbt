///|
/// 開いた xlsx。読んだモデル（workbook）と、元の zip の部品を持つ。
/// 保存するときは元の部品を写すので、解釈しない部品（drawing、テーマ、拡張）も読んだバイト列のまま残る。
pub struct Book {
  workbook : @core.Workbook
  priv archive : @zip.Archive
  /// シートの位置ごとの共有の式の組。workbook のシートの順と対応する。
  /// FIXME: シートを足すか消すと位置がずれる。書き戻しを作るときに、シートとの対応を1か所に寄せる
  priv shared : Array[SharedFormulas]
  /// 開くのは止めないが、読めなかった部品（テーマの色など）。使う側（cf の塗り）が結果に添える。
  priv warnings : Array[String]
}

///|
/// ブックの本体の部品の、[Content_Types].xml の種類。xlsx、xlsm、テンプレートを読み、xlsb などは断る。
let workbook_content_types : Array[String] = [
  "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml", "application/vnd.ms-excel.sheet.macroEnabled.main+xml",
  "application/vnd.openxmlformats-officedocument.spreadsheetml.template.main+xml",
  "application/vnd.ms-excel.template.macroEnabled.main+xml",
]

///|
/// xlsx のバイト列を開く。zip として読めないか、必要な部品が無いか壊れていれば XlsxError。
pub fn Book::open(bytes : BytesView) -> Book raise XlsxError {
  let archive = @zip.read_all(bytes) catch {
    e => raise fail("", "not a zip: \{e}")
  }
  let workbook_part = match
    read_rels(archive, "").filter(r => rel_kind(r) == "officeDocument") {
    [r, ..] => r.target
    [] => raise fail("_rels/.rels", "no officeDocument relationship")
  }
  check_content_type(archive, workbook_part)
  let wb = @core.Workbook::new()
  let rels = read_rels(archive, workbook_part)
  let rel_of = (kind : StringView) => rels.filter(r => rel_kind(r) == kind)
  let warnings = []
  if rel_of("styles") is [r, ..] {
    read_styles(archive, r.target, wb.styles, warnings)
  }
  if rel_of("theme") is [r, ..] {
    // テーマの色は塗りを #RRGGBB にするときだけ使うので、読めなくても開くのは止めない。
    // 表は空のままにし、テーマの色は None（塗りが無い）になる。
    try read_theme_colors(archive, r.target) catch {
      e =>
        warnings.push(
          "theme colors are not read, so theme fills are missing: \{e}",
        )
    } noraise {
      theme => wb.styles.set_colors({ ..wb.styles.colors(), theme, })
    }
  }
  let strings = match rel_of("sharedStrings") {
    [r, ..] => read_shared_strings(archive, r.target)
    [] => []
  }
  let root = parse_part(archive, workbook_part)
  if child(root, "workbookPr") is Some(pr) &&
    attr_bool(workbook_part, pr, "date1904", false) {
    wb.set_date_system(Date1904)
  }
  let shared = []
  for
    s in child(root, "sheets")
    .map(e => children(e, "sheet").to_array())
    .unwrap_or([]) {
    guard s.attr("name") is Some(name) else {
      raise fail(workbook_part, "sheet without a name")
    }
    let sheet = @core.Sheet::new(name)
    sheet.set_visibility(
      match s.attr("state") {
        Some("hidden") => Hidden
        Some("veryHidden") => VeryHidden
        _ => Visible
      },
    )
    let rid = relationship_id(s)
    let rel = rels.search_by(r => Some(r.id) == rid)
    guard rel is Some(i) else {
      raise fail(workbook_part, "sheet \{name} has no relationship")
    }
    let kind : @core.SheetKind = match rel_kind(rels[i]) {
      "worksheet" => Worksheet
      "chartsheet" => Chart
      "dialogsheet" => Dialog
      "xlMacrosheet" | "xlIntlMacrosheet" => Macro
      other => Other(other.to_owned())
    }
    sheet.set_kind(kind)
    // worksheet でないシート（チャート、ダイアログ、マクロのシート）は、セルを読まずに空のシートを置き、位置を保つ。
    // マクロのシートはセルを持つが、Excel 4.0 のマクロの実行と表示は対象にしない。
    let part = if kind is Worksheet { Some(rels[i].target) } else { None }
    let formulas = match part {
      Some(p) => read_sheet(archive, p, sheet, strings, wb.date_system())
      None => { groups: {}, members: {}, }
    }
    model(workbook_part, wb.add_sheet(sheet)) |> ignore
    shared.push(formulas)
  }
  if child(root, "definedNames") is Some(names) {
    for d in children(names, "definedName") {
      guard d.attr("name") is Some(name) else {
        raise fail(workbook_part, "definedName without a name")
      }
      model(
        workbook_part,
        wb.add_defined_name({
          name,
          local_sheet: attr_int(workbook_part, d, "localSheetId"),
          formula: d.text(),
          hidden: attr_bool(workbook_part, d, "hidden", false),
        }),
      )
    }
  }
  { workbook: wb, archive, shared, warnings, }
}

///|
/// `r:id` の値。接頭辞は文書ごとに違ってよいので、接頭辞の付いた `id` の属性を探す。
fn relationship_id(e : @xml.Element) -> String? {
  for a in e.attrs {
    if a.name.contains(":") && local_name(a.name) == "id" {
      return Some(a.value())
    }
  }
  None
}

///|
fn check_content_type(
  archive : @zip.Archive,
  workbook_part : String,
) -> Unit raise XlsxError {
  let part = "[Content_Types].xml"
  let root = parse_part(archive, part)
  let name = "/" + workbook_part
  for o in children(root, "Override") {
    if o.attr("PartName") == Some(name) {
      let kind = o.attr("ContentType").unwrap_or("")
      guard workbook_content_types.contains(kind) else {
        raise fail(part, "unsupported workbook type \{kind}")
      }
      return
    }
  }
  raise fail(part, "no content type for \{workbook_part}")
}

///|
/// シートの位置と、セルから、そのセルが属する共有の式の組。属さなければ None。
/// 基準でないセルの Cell.formula は、読むときに組の式をずらして入れてある。ずらせなかったセルは None のまま。
pub fn Book::shared_formula(
  self : Book,
  sheet : Int32,
  at : @core.CellRef,
) -> SharedFormula? {
  guard self.shared.get(sheet) is Some(s) else { return None }
  match s.members.get(at) {
    Some(si) => s.groups.get(si)
    None => None
  }
}

///|
/// 開くときに読めなかった部品の知らせ。
pub fn Book::warnings(self : Book) -> Array[String] {
  self.warnings.copy()
}

///|
/// xlsx のバイト列に書く。開いたときの部品をそのまま写す。
/// FIXME: モデルの変更（変えた <c>、足した xf）を書き戻す
/// 部品は圧縮したバイト列のまま写すので、何も変えていなければ元のファイルと同じバイト列になる。
pub fn Book::save(self : Book) -> Bytes raise XlsxError {
  @zip.write(self.archive, preserve=true) catch {
    e => raise fail("", "zip: \{e}")
  }
}
