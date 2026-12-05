///|
/// テスト用の xlsx を、XML の部品から組み立てる。取引先のブックをテストに使えないので、
/// 能力の確かめのブックと同じ機能を、作り物の値で使う1冊（sample）を置く。テストだけが使う。

///|
/// 部品の名前と中身から xlsx のバイト列を作る。
pub fn build(parts : ArrayView[(String, String)]) -> Bytes {
  let archive = @zip.Archive()
  for p in parts {
    archive.insert(p.0, @utf8.encode(p.1), compression=Deflate)
  }
  @zip.write(archive) catch {
    e => abort("testbook: \{e}")
  }
}

///|
/// 部品の並びのうち name を content に差し替えた（無ければ足した）並び。content が None なら除く。
pub fn with_part(
  parts : Array[(String, String)],
  name : String,
  content : String?,
) -> Array[(String, String)] {
  let out = []
  let mut found = false
  for p in parts {
    if p.0 == name {
      found = true
      if content is Some(c) {
        out.push((name, c))
      }
    } else {
      out.push(p)
    }
  }
  if !found && content is Some(c) {
    out.push((name, c))
  }
  out
}

///|
/// 最小のブックの部品。シートは1枚（名前は `S`、部品は `xl/worksheets/sheet1.xml`）。
/// sharedStrings と styles は、中身を渡したときだけ部品と関係（rels）を足す。metadata（セルの付加情報）は
/// with_metadata で足す。テストは with_part で部品を1つ差し替えて使う。
pub fn minimal_parts(
  shared_strings? : String,
  styles? : String,
  metadata? : String,
) -> Array[(String, String)] {
  let rels = StringBuilder()
  rels.write_string(
    decl +
    "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
    "<Relationship Id=\"rId1\" Type=\"\{rel_ns}/worksheet\" Target=\"worksheets/sheet1.xml\"/>",
  )
  let parts = [
    (
      "[Content_Types].xml",
      decl +
      "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">" +
      "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>" +
      "<Default Extension=\"xml\" ContentType=\"application/xml\"/>" +
      "<Override PartName=\"/xl/workbook.xml\" ContentType=\"\{workbook_type}\"/>" +
      "</Types>",
    ),
    ("_rels/.rels", root_rels),
    (
      "xl/workbook.xml",
      workbook_xml(
        "<sheets><sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/></sheets>",
      ),
    ),
    ("xl/worksheets/sheet1.xml", sheet_xml("")),
  ]
  if styles is Some(body) {
    rels.write_string(
      "<Relationship Id=\"rId3\" Type=\"\{rel_ns}/styles\" Target=\"styles.xml\"/>",
    )
    parts.push(("xl/styles.xml", styles_xml(body)))
  }
  if shared_strings is Some(items) {
    rels.write_string(
      "<Relationship Id=\"rId4\" Type=\"\{rel_ns}/sharedStrings\" Target=\"sharedStrings.xml\"/>",
    )
    parts.push(("xl/sharedStrings.xml", shared_strings_xml(items)))
  }
  rels.write_string("</Relationships>")
  parts.push(("xl/_rels/workbook.xml.rels", rels.to_string()))
  match metadata {
    Some(m) => with_metadata(parts, m)
    None => parts
  }
}

///|
/// 部品の並びに xl/metadata.xml（中身は metadata）を足し、workbook の関係（rId50）と [Content_Types].xml の項目も足す。
pub fn with_metadata(
  parts : Array[(String, String)],
  metadata : String,
) -> Array[(String, String)] {
  let get = (name : String) => {
    parts.iter().filter(p => p.0 == name).map(p => p.1).head().unwrap()
  }
  let parts = with_part(parts, "xl/metadata.xml", Some(metadata))
  let parts = with_part(
    parts,
    "xl/_rels/workbook.xml.rels",
    Some(
      get("xl/_rels/workbook.xml.rels").replace(
        old="</Relationships>",
        new="<Relationship Id=\"rId50\" Type=\"\{rel_ns}/sheetMetadata\" Target=\"metadata.xml\"/></Relationships>",
      ),
    ),
  )
  with_part(
    parts,
    "[Content_Types].xml",
    Some(
      get("[Content_Types].xml").replace(
        old="</Types>",
        new="<Override PartName=\"/xl/metadata.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheetMetadata+xml\"/></Types>",
      ),
    ),
  )
}

///|
/// 動的配列の印だけを持つ metadata の部品。セルの cm="1" が動的配列を指す。文字は、SheetJS 0.18.5 の
/// xlsx.mjs の write_xlmeta_xml（2026-12-06 に読んだ）が書く文字と同じ。
pub let dynamic_metadata : String = decl +
  "<metadata xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:xlrd=\"http://schemas.microsoft.com/office/spreadsheetml/2017/richdata\" xmlns:xda=\"http://schemas.microsoft.com/office/spreadsheetml/2017/dynamicarray\">" +
  "<metadataTypes count=\"1\"><metadataType name=\"XLDAPR\" minSupportedVersion=\"120000\" copy=\"1\" pasteAll=\"1\" pasteValues=\"1\" merge=\"1\" splitFirst=\"1\" rowColShift=\"1\" clearFormats=\"1\" clearComments=\"1\" assign=\"1\" coerce=\"1\" cellMeta=\"1\"/></metadataTypes>" +
  "<futureMetadata name=\"XLDAPR\" count=\"1\"><bk><extLst><ext uri=\"{bdbb8cdc-fa1e-496e-a857-3c3f30c029c3}\"><xda:dynamicArrayProperties fDynamic=\"1\" fCollapsed=\"0\"/></ext></extLst></bk></futureMetadata>" +
  "<cellMetadata count=\"1\"><bk><rc t=\"1\" v=\"0\"/></bk></cellMetadata>" +
  "</metadata>"

///|
/// sheetData の中身から、シートの部品を作る。
pub fn sheet_xml(rows : String, after~ : String = "") -> String {
  decl +
  "<worksheet \{main_ns}><sheetData>\{rows}</sheetData>\{after}</worksheet>"
}

///|
/// 最小のブックに sharedStrings を足すときの部品。
pub fn shared_strings_xml(items : String) -> String {
  decl + "<sst \{main_ns}>\{items}</sst>"
}

///|
/// styles の部品。中身は styleSheet の子。
pub fn styles_xml(body : String) -> String {
  decl + "<styleSheet \{main_ns}>\{body}</styleSheet>"
}

///|
/// workbook の部品。中身は workbook の子。
pub fn workbook_xml(body : String) -> String {
  decl + "<workbook \{main_ns}>\{body}</workbook>"
}

///|
let workbook_type : String = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"

///|
let rel_ns : String = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"

///|
let root_rels : String = decl +
  "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
  "<Relationship Id=\"rId1\" Type=\"\{rel_ns}/officeDocument\" Target=\"xl/workbook.xml\"/>" +
  "</Relationships>"

///|
pub fn sample() -> Bytes {
  build(sample_parts())
}

///|
let decl = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\r\n"

///|
let main_ns = "xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\""

///|
/// 作り物の WBS。シートは「タスク」（ガントの付いた表）と「一覧」（入力規則の選択肢）。
///
/// タスク（sheet1.xml）:
/// - 1行目は見出し（共有文字列）。固定は 1 行と 2 列
/// - A: タスク名（共有文字列。A3 はリッチテキストとふりがな、A4 は `_x000A_` を含む）
/// - B: 開始日（`yyyy/mm/dd`）、C: 終了日（`m/d`）。C2 が共有の式 `B2+2` の基準で、C3:C4 が同じ組
/// - D: 曜日（`ddd`、式 `C2`）、E: 完了（真偽）、F: 状態（入力規則で一覧!A1:A3 から選ぶ）、G: エラー値
/// - H1:J1 は日付の見出し、H2:J4 はガントの枠（書式だけのセル）。条件付き書式で塗る
/// - A6:C6 は結合、A1:G4 にオートフィルター、A7 は inlineStr、B7 は t="str" の式
pub fn sample_parts() -> Array[(String, String)] {
  [
    (
      "[Content_Types].xml",
      decl +
      "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">" +
      "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>" +
      "<Default Extension=\"xml\" ContentType=\"application/xml\"/>" +
      "<Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/>" +
      "<Override PartName=\"/xl/worksheets/sheet1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>" +
      "<Override PartName=\"/xl/worksheets/sheet2.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>" +
      "<Override PartName=\"/xl/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml\"/>" +
      "<Override PartName=\"/xl/sharedStrings.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml\"/>" +
      "<Override PartName=\"/xl/worksheets/sheet3.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>" +
      "<Override PartName=\"/xl/chartsheets/sheet1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.chartsheet+xml\"/>" +
      "<Override PartName=\"/xl/drawings/drawing1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.drawing+xml\"/>" +
      "<Override PartName=\"/xl/persons/person.xml\" ContentType=\"application/vnd.ms-excel.person+xml\"/>" +
      "</Types>",
    ),
    (
      "_rels/.rels",
      decl +
      "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
      "<Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"xl/workbook.xml\"/>" +
      "</Relationships>",
    ),
    (
      "xl/_rels/workbook.xml.rels",
      decl +
      "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
      "<Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet1.xml\"/>" +
      "<Relationship Id=\"rId2\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"/xl/worksheets/sheet2.xml\"/>" +
      "<Relationship Id=\"rId3\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/>" +
      "<Relationship Id=\"rId4\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings\" Target=\"sharedStrings.xml\"/>" +
      "<Relationship Id=\"rId5\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/chartsheet\" Target=\"chartsheets/sheet1.xml\"/>" +
      "<Relationship Id=\"rId6\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet3.xml\"/>" +
      "<Relationship Id=\"rId7\" Type=\"http://schemas.microsoft.com/office/2017/10/relationships/person\" Target=\"persons/person.xml\"/>" +
      "</Relationships>",
    ),
    (
      "xl/workbook.xml",
      decl +
      "<workbook \{main_ns}>" +
      "<workbookPr defaultThemeVersion=\"166925\"/>" +
      "<sheets><sheet name=\"タスク\" sheetId=\"1\" r:id=\"rId1\"/>" +
      "<sheet name=\"グラフ\" sheetId=\"3\" r:id=\"rId5\"/>" +
      "<sheet name=\"一覧\" sheetId=\"2\" state=\"hidden\" r:id=\"rId2\"/>" +
      "<sheet name=\"記録\" sheetId=\"4\" state=\"veryHidden\" r:id=\"rId6\"/></sheets>" +
      "<definedNames><definedName name=\"_xlnm._FilterDatabase\" localSheetId=\"0\" hidden=\"1\">タスク!$A$1:$G$4</definedName>" +
      "<definedName name=\"状態\">一覧!$A$1:$A$3</definedName>" +
      "<definedName name=\"選択肢\" localSheetId=\"2\">一覧!$A$1:$A$3&amp;\"\"</definedName></definedNames>" +
      "</workbook>",
    ),
    (
      "xl/sharedStrings.xml",
      decl +
      "<sst \{main_ns} count=\"12\" uniqueCount=\"12\">" +
      "<si><t>タスク</t></si><si><t>開始</t></si><si><t>終了</t></si><si><t>曜日</t></si>" +
      "<si><t>完了</t></si><si><t>状態</t></si><si><t>エラー</t></si>" +
      "<si><t>設計</t></si>" +
      "<si><r><rPr><b/></rPr><t>実装</t></r><r><t xml:space=\"preserve\"> 前半</t></r><rPh sb=\"0\" eb=\"2\"><t>ジッソウ</t></rPh></si>" +
      "<si><t>試験_x000A_報告_x005F_x0041_</t></si>" +
      "<si><t>未着手</t></si><si><t>完了</t></si>" +
      "</sst>",
    ),
    (
      "xl/styles.xml",
      decl +
      "<styleSheet \{main_ns}>" +
      "<numFmts count=\"3\"><numFmt numFmtId=\"164\" formatCode=\"yyyy/mm/dd\"/><numFmt numFmtId=\"165\" formatCode=\"m/d\"/><numFmt numFmtId=\"166\" formatCode=\"ddd\"/></numFmts>" +
      "<fonts count=\"2\"><font><sz val=\"11\"/><name val=\"Calibri\"/></font>" +
      "<font><b/><i val=\"0\"/><color rgb=\"FFFF0000\"/></font></fonts>" +
      "<fills count=\"4\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill>" +
      "<fill><patternFill patternType=\"solid\"><fgColor theme=\"4\" tint=\"0.59999389629810485\"/><bgColor indexed=\"64\"/></patternFill></fill>" +
      "<fill><gradientFill degree=\"90\"><stop position=\"0\"><color rgb=\"FFFFFFFF\"/></stop></gradientFill></fill></fills>" +
      "<cellXfs count=\"6\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\"/>" +
      "<xf numFmtId=\"164\" fontId=\"0\" fillId=\"0\" applyNumberFormat=\"1\"/>" +
      "<xf numFmtId=\"165\" fontId=\"0\" fillId=\"0\" applyNumberFormat=\"1\"/>" +
      "<xf numFmtId=\"166\" fontId=\"0\" fillId=\"0\" applyNumberFormat=\"1\"/>" +
      "<xf numFmtId=\"0\" fontId=\"1\" fillId=\"2\"/>" +
      "<xf numFmtId=\"14\" fontId=\"0\" fillId=\"3\"/>" +
      "<xf numFmtId=\"3\" fontId=\"0\" fillId=\"0\" applyNumberFormat=\"1\"/>" +
      "<xf numFmtId=\"170\" fontId=\"0\" fillId=\"0\" applyNumberFormat=\"1\"/></cellXfs>" +
      "<dxfs count=\"2\"><dxf><fill><patternFill><bgColor rgb=\"FF4472C4\"/></patternFill></fill></dxf>" +
      "<dxf><font><b/><color auto=\"1\"/></font><numFmt numFmtId=\"167\" formatCode=\"0.0\"/></dxf></dxfs>" +
      "</styleSheet>",
    ),
    (
      "xl/worksheets/sheet1.xml",
      decl +
      "<worksheet \{main_ns} xmlns:x14ac=\"http://schemas.microsoft.com/office/spreadsheetml/2009/9/ac\">" +
      "<sheetPr><outlinePr summaryBelow=\"0\"/></sheetPr><dimension ref=\"A1:J7\"/>" +
      "<sheetViews><sheetView tabSelected=\"1\" workbookViewId=\"0\"><pane xSplit=\"2\" ySplit=\"1\" topLeftCell=\"C2\" activePane=\"bottomRight\" state=\"frozen\"/><selection pane=\"bottomRight\" activeCell=\"C2\" sqref=\"C2\"/></sheetView></sheetViews>" +
      "<sheetFormatPr defaultRowHeight=\"18.75\" x14ac:dyDescent=\"0.4\"/>" +
      "<cols><col min=\"1\" max=\"1\" width=\"20.625\" customWidth=\"1\"/><col min=\"8\" max=\"10\" width=\"3.5\" style=\"4\" customWidth=\"1\"/></cols>" +
      "<sheetData>" +
      "<row r=\"1\" spans=\"1:10\" ht=\"30\" customHeight=\"1\">" +
      "<c r=\"A1\" t=\"s\"><v>0</v></c><c r=\"B1\" t=\"s\"><v>1</v></c><c r=\"C1\" t=\"s\"><v>2</v></c><c r=\"D1\" t=\"s\"><v>3</v></c>" +
      "<c r=\"E1\" t=\"s\"><v>4</v></c><c r=\"F1\" t=\"s\"><v>5</v></c><c r=\"G1\" t=\"s\"><v>6</v></c>" +
      "<c r=\"H1\" s=\"2\"><v>46440</v></c><c s=\"2\"><f>H1+1</f><v>46441</v></c><c s=\"2\"><f>I1+1</f><v>46442</v></c></row>" +
      "<row r=\"2\"><c r=\"A2\" t=\"s\"><v>7</v></c><c r=\"B2\" s=\"1\"><v>46440</v></c>" +
      "<c r=\"C2\" s=\"2\"><f t=\"shared\" ref=\"C2:C4\" si=\"0\">B2+2</f><v>46442</v></c>" +
      "<c r=\"D2\" s=\"3\"><f>C2</f><v>46442</v></c><c r=\"E2\" t=\"b\"><v>1</v></c><c r=\"F2\" t=\"s\"><v>11</v></c>" +
      "<c r=\"G2\" t=\"e\"><f>1/0</f><v>#DIV/0!</v></c><c r=\"H2\" s=\"4\"/><c r=\"I2\" s=\"4\"/><c r=\"J2\" s=\"4\"/></row>" +
      "<row r=\"3\" hidden=\"1\"><c r=\"A3\" t=\"s\"><v>8</v></c><c r=\"B3\" s=\"1\"><v>46441.5</v></c>" +
      "<c r=\"C3\" s=\"2\"><f t=\"shared\" si=\"0\"/><v>46443.5</v></c><c r=\"E3\" t=\"b\"><v>0</v></c><c r=\"F3\" t=\"s\"><v>10</v></c>" +
      "<c r=\"H3\" s=\"4\"/><c r=\"I3\" s=\"4\"/><c r=\"J3\" s=\"4\"/></row>" +
      "<row r=\"4\" s=\"4\" customFormat=\"1\"><c r=\"A4\" t=\"s\"><v>9</v></c><c r=\"B4\" s=\"1\"><v>46442</v></c>" +
      "<c r=\"C4\" s=\"2\"><f t=\"shared\" si=\"0\"/><v>46444</v></c><c r=\"G4\" t=\"e\"><v>#N/A</v></c>" +
      "<c r=\"H4\" s=\"4\"/><c r=\"I4\" s=\"4\"/><c r=\"J4\" s=\"4\"/></row>" +
      "<row r=\"6\"><c r=\"A6\" t=\"s\"><v>0</v></c><c r=\"B6\"/><c r=\"C6\"/></row>" +
      "<row r=\"7\"><c r=\"A7\" t=\"inlineStr\"><is><t>直接_x0009_書いた</t></is></c><c r=\"B7\" t=\"str\"><f>A2&amp;\"!\"</f><v>設計!</v></c>" +
      "<c r=\"C7\" s=\"6\"><v>1234567</v></c><c r=\"D7\"><f>C7*2</f></c><c r=\"E7\" s=\"7\"><v>1</v></c></row>" +
      "<row r=\"8\"><c r=\"B8\"><f t=\"shared\" si=\"1\"/><v>1234568</v></c><c r=\"A8\"><f t=\"shared\" ref=\"A8:B8\" si=\"1\">C7+1</f><v>1234568</v></c></row>" +
      "</sheetData>" +
      "<autoFilter ref=\"A1:G4\"/>" +
      "<mergeCells count=\"1\"><mergeCell ref=\"A6:C6\"/></mergeCells>" +
      "<conditionalFormatting sqref=\"H2:J4\"><cfRule type=\"expression\" dxfId=\"0\" priority=\"2\" stopIfTrue=\"1\"><formula>AND(H$1&gt;=$B2,H$1&lt;=$C2)</formula></cfRule>" +
      "<cfRule type=\"expression\" dxfId=\"1\" priority=\"1\"><formula>H$1=TODAY()</formula></cfRule></conditionalFormatting>" +
      "<conditionalFormatting sqref=\"B2:B4 D2:D4\"><cfRule type=\"cellIs\" dxfId=\"1\" priority=\"3\" operator=\"between\"><formula>46440</formula><formula>46441</formula></cfRule>" +
      "<cfRule type=\"dataBar\" priority=\"4\"><dataBar><cfvo type=\"min\"/><cfvo type=\"max\"/><color rgb=\"FF638EC6\"/></dataBar></cfRule></conditionalFormatting>" +
      "<dataValidations count=\"2\"><dataValidation type=\"list\" allowBlank=\"1\" showInputMessage=\"1\" showErrorMessage=\"1\" promptTitle=\"状態\" prompt=\"一覧から選ぶ\" sqref=\"F2:F4\"><formula1>一覧!$A$1:$A$3</formula1></dataValidation>" +
      "<dataValidation type=\"custom\" errorStyle=\"warning\" showDropDown=\"1\" errorTitle=\"日付\" error=\"日付を入れる\" sqref=\"B2:B4\"><formula1>NOT(ISERROR(DATEVALUE(TEXT(B2,\"yyyy/mm/dd\"))))</formula1></dataValidation></dataValidations>" +
      "<pageMargins left=\"0.7\" right=\"0.7\" top=\"0.75\" bottom=\"0.75\" header=\"0.3\" footer=\"0.3\"/>" +
      "<drawing r:id=\"rId1\"/>" +
      "</worksheet>",
    ),
    (
      "xl/worksheets/_rels/sheet1.xml.rels",
      decl +
      "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
      "<Relationship Id=\"rId1\" Type=\"\{rel_ns}/drawing\" Target=\"../drawings/drawing1.xml\"/>" +
      "</Relationships>",
    ),
    (
      "xl/drawings/drawing1.xml",
      decl +
      "<xdr:wsDr xmlns:xdr=\"http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing\" xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\"/>",
    ),
    (
      "xl/persons/person.xml",
      decl +
      "<personList xmlns=\"http://schemas.microsoft.com/office/spreadsheetml/2018/threadedcomments\" xmlns:x=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"/>",
    ),
    (
      "xl/chartsheets/sheet1.xml",
      decl +
      "<chartsheet \{main_ns}><sheetPr/><sheetViews><sheetView workbookViewId=\"0\"/></sheetViews></chartsheet>",
    ),
    (
      "xl/worksheets/sheet3.xml",
      sheet_xml("<row r=\"1\"><c r=\"A1\"><v>42</v></c></row>"),
    ),
    (
      "xl/worksheets/sheet2.xml",
      decl +
      "<x:worksheet xmlns:x=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\">" +
      "<x:sheetData><x:row r=\"1\"><x:c r=\"A1\" t=\"s\"><x:v>10</x:v></x:c></x:row>" +
      "<x:row r=\"2\"><x:c r=\"A2\" t=\"inlineStr\"><x:is><x:t>着手</x:t></x:is></x:c></x:row>" +
      "<x:row r=\"3\"><x:c r=\"A3\" t=\"s\"><x:v>11</x:v></x:c></x:row></x:sheetData>" +
      "</x:worksheet>",
    ),
  ]
}
