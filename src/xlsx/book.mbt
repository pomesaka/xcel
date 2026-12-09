///|
/// 開いた xlsx。読んだモデル（workbook）と、元の zip の部品を持つ。
/// 保存するときは元の部品を写すので、解釈しない部品（drawing、テーマ、拡張）も読んだバイト列のまま残る。
/// 元の zip は圧縮したまま持ち、展開した部品は持たない（Package）。
pub struct Book {
  workbook : @core.Workbook
  priv zip : Package
  /// シートの位置ごとの共有の式の組。workbook のシートの順と対応する。
  /// FIXME: シートを足すか消すと位置がずれる。書き戻しを作るときに、シートとの対応を1か所に寄せる
  priv shared : Array[SharedFormulas]
  /// 開くのは止めないが、読めなかった部品（テーマの色など）。使う側（cf の塗り）が結果に添える。
  priv warnings : Array[String]
  /// 書き戻しに使う、開いたときの部品の名前と、セルの外の写し（シートの名前、定義された名前、書式の表）。
  /// セルの写しは持たない。書き戻しは、元の部品を読み直したシートを元の値として、モデルと比べて変わったセルだけを書く。
  priv parts : BookParts
  /// 開いたときに選ばれていたシート（workbook.xml の最初の workbookView の activeTab が指すシート）の名前。
  /// activeTab が無いか、シートの数の外を指していれば None。
  priv active_sheet : String?
  /// 開いたときの部品から決まる、編集の確かめの控え（facts.mbt）
  priv facts : Facts
}

///|
/// 開いたときの部品の名前と、書式の表の数。保存で、足した文字と書式を元の部品の後ろに足すのに使う。
priv struct BookParts {
  workbook : String
  /// シートの位置ごとの部品。worksheet でないシートは None
  sheets : Array[String?]
  /// シートの名前と表示の状態（元の順）
  sheet_names : Array[(String, @core.SheetVisibility)]
  defined_names : Array[@core.DefinedName]
  shared_strings : String?
  /// sharedStrings.xml の項目（元の順）
  strings : SharedStrings
  styles : String?
  cell_formats : Array[@core.CellFormat]
  /// 元の styles.xml のフォント、罫線、塗り（元の順）。保存は、これが書き換わっていないことを確かめ、後ろに足した分だけを書く。
  /// styles.xml に `<borders>` が無ければ、罫線は StyleTable::new の線の無い 1 つ
  fonts : Array[@core.Font]
  borders : Array[@core.Border]
  fills : Array[@core.Fill]
  /// 元の styles.xml にある、組み込みでない表示の形式
  num_fmts : Array[(Int32, String)]
  /// 元の styles.xml の条件付き書式の書式（dxfs、元の順）。保存は後ろに足した分だけを書く
  dxfs : Array[@core.DiffFormat]
  /// metadata.xml の動的配列の印
  dynamic : DynamicMeta
  /// エラーのリッチな値を指す vm からエラーへの表（rich_error.mbt）
  value_errors : Map[Int32, @core.ErrorValue]
  /// モデルに読んだ表の、部品の名前から開いたときの表。読めずに warnings に出た表は入らない。
  /// 保存は、表の部品とモデルの表をこれで対応させる（名前で引くと、モデルが断った同じ名前の表を取り違える）
  tables : Map[String, @core.Table]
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
  Book::open_package(Package::open(bytes))
}

///|
/// 開いた zip からブックを読む。テストは、塊を小さくした Package を渡す。
fn Book::open_package(archive : Package) -> Book raise XlsxError {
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
  let sst_part = match rel_of("sharedStrings") {
    [r, ..] => Some(r.target)
    [] => None
  }
  let strings = match sst_part {
    Some(p) => read_shared_strings(archive, p)
    None => { texts: [], phonetics: [], plain: [], }
  }
  let dynamic = read_dynamic_meta(archive, rels)
  let value_errors = read_value_errors(archive, rels)
  let sheet_parts = []
  let root = parse_part(archive, workbook_part)
  if child(root, "workbookPr") is Some(pr) &&
    attr_bool(workbook_part, pr, "date1904", false) {
    wb.set_date_system(Date1904)
  }
  let shared = []
  let opened_tables : Map[String, @core.Table] = Map([])
  // シートの位置ごとの、tableParts の関係の id
  let table_ids : Array[Array[String]] = []
  for
    s in child(root, "sheets")
    .map(e => children(e, "sheet").to_array())
    .unwrap_or([]) {
    guard s.attr("name") is Some(name) else {
      raise fail(workbook_part, "sheet without a name")
    }
    let draft = @core.SheetDraft::new(name)
    let sheet = draft.sheet()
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
    sheet_parts.push(part)
    let ids = []
    let formulas = match part {
      Some(p) => {
        let figures = []
        let formulas = read_sheet(
          archive,
          p,
          draft,
          strings,
          wb.date_system(),
          dynamic.cells,
          value_errors,
          table_ids=ids,
          figures~,
        )
        draft.set_has_drawings(has_drawings(archive, p, figures))
        formulas
      }
      None => { groups: {}, members: {}, }
    }
    table_ids.push(ids)
    model(workbook_part, wb.add_sheet(draft)) |> ignore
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
  read_externals(archive, workbook_part, root, rels, wb, warnings)
  // 表の名前は定義された名前と重ならないので、名前を読んだ後に足す（Workbook::add_table が確かめる）。
  // 読めない表はモデルに入れず、開くのは止めない（表を使わない式と編集には関わらない）。その表に掛かる行と列の編集は
  // placed.mbt が部品を読んで断る
  for i, p in sheet_parts {
    guard p is Some(part) else { continue }
    guard !table_ids[i].is_empty() else { continue }
    let name = wb.sheets()[i].name()
    let rels = read_rels(archive, part)
    for id in table_ids[i] {
      // 位置の書き戻し（placed.mbt の read_placed）と同じく、tableParts の tablePart が指す部品を読む
      guard rels.search_by(r => r.id == id) is Some(k) else {
        warnings.push("the table \{id} of \{part} is not read: no relationship")
        continue
      }
      let target = rels[k].target
      try {
        let mut t = read_table_part(archive, target)
        // 表の外に出るオートフィルターは、表ごと外さずにオートフィルターだけを読まない（表の名前を使う式を残すため）
        if t.auto_filter is Some(af) &&
          !(t.range.contains(af.range.start) && t.range.contains(af.range.end)) {
          warnings.push(
            "the auto filter \{af.range.to_a1()} of the table \{target} is not read: outside the table \{t.range.to_a1()}",
          )
          t = { ..t, auto_filter: None, }
        }
        model(target, wb.add_table(name, t))
        opened_tables[target] = t
      } catch {
        e => warnings.push("the table \{target} is not read: \{e}")
      }
    }
  }
  let parts : BookParts = {
    workbook: workbook_part,
    sheets: sheet_parts,
    sheet_names: wb.sheets().map(s => (s.name(), s.visibility())),
    defined_names: wb.defined_names(),
    shared_strings: sst_part,
    strings,
    styles: match rel_of("styles") {
      [r, ..] => Some(r.target)
      [] => None
    },
    cell_formats: wb.styles.cell_formats.copy(),
    fonts: wb.styles.fonts.copy(),
    borders: wb.styles.borders.copy(),
    fills: wb.styles.fills.copy(),
    num_fmts: wb.styles.custom_num_fmts(),
    dxfs: wb.styles.dxfs.copy(),
    dynamic,
    value_errors,
    tables: opened_tables,
  }
  archive.verify_rest()
  let active_sheet = child(root, "bookViews")
    .bind(v => child(v, "workbookView"))
    .bind(v => attr_int(workbook_part, v, "activeTab") catch { _ => None })
    .bind(k => wb.sheets().get(k))
    .map(s => s.name())
  {
    workbook: wb,
    zip: archive,
    shared,
    warnings,
    parts,
    active_sheet,
    facts: Facts::new(),
  }
}

///|
/// 開いたときに選ばれていたシートの名前（workbook.xml の activeTab）。書かれていないか、指す先が無ければ None。
/// 開いた後のシートの名前の変更と削除は映さない。使う側（xcel-serve）が追う。
pub fn Book::active_sheet(self : Book) -> String? {
  self.active_sheet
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
fn[P : PartSource] check_content_type(
  archive : P,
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
  // Override が無ければ、拡張子の Default で決まる（ECMA-376 Part 2 の Default の項目。拡張子の大文字と小文字を区別しないのは、節の番号を含めて未検証）
  let lower = workbook_part.to_lower()
  for d in children(root, "Default") {
    if d.attr("Extension") is Some(e) && lower.has_suffix("." + e.to_lower()) {
      let kind = d.attr("ContentType").unwrap_or("")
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
/// 保存で書式（cellXfs の xf と表示の形式）を足せるか。styles.xml の無いブックは足せず、足したモデルの保存を断る。
pub fn Book::can_add_formats(self : Book) -> Bool {
  self.parts.styles is Some(_)
}

///|
/// 開くときに読めなかった部品の知らせ。
pub fn Book::warnings(self : Book) -> Array[String] {
  self.warnings.copy()
}

///|
/// ファイルの styles.xml から読んだ dxf の数。これより後ろの番号は、開いた後に足した dxf。
pub fn Book::dxfs_read(self : Book) -> Int32 {
  self.parts.dxfs.length()
}

///|
/// ブックに styles.xml があるか。無いブックには書式（条件付き書式の dxf も）を足して保存できない。
pub fn Book::has_styles(self : Book) -> Bool {
  self.parts.styles is Some(_)
}
