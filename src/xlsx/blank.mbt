///|
/// 空のブック（シートは Sheet1 だけで、セルは無い）の xlsx のバイト列。`xcel new` が、これを開いてシートの編集を当てて保存する。
/// 部品は ECMA-376 が求めるものと、styles.xml（書式を足せる）と、空の sharedStrings.xml だけを持つ（テーマと docProps は持たない）。
/// WHY NOT 雛形の xlsx をファイルで持つ: 中身がバイト列で、差分を読めない。部品を XML の文字で組む
pub fn blank_book() -> Bytes {
  let archive = @zip.Archive()
  for p in blank_parts {
    archive.insert(p.0, @utf8.encode(p.1), compression=Deflate)
  }
  // 名前の重ならない固定の部品だけなので、書き出しは失敗しない
  @zip.write(archive) catch {
    e => abort("blank_book: \{e}")
  }
}

///|
let blank_decl = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\r\n"

///|
let blank_main_ns = "xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\""

///|
let blank_rel_ns = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"

///|
let blank_ct_base = "application/vnd.openxmlformats-officedocument.spreadsheetml"

///|
let blank_parts : Array[(String, String)] = [
  (
    "[Content_Types].xml",
    blank_decl +
    "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">" +
    "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>" +
    "<Default Extension=\"xml\" ContentType=\"application/xml\"/>" +
    "<Override PartName=\"/xl/workbook.xml\" ContentType=\"\{blank_ct_base}.sheet.main+xml\"/>" +
    "<Override PartName=\"/xl/worksheets/sheet1.xml\" ContentType=\"\{blank_ct_base}.worksheet+xml\"/>" +
    "<Override PartName=\"/xl/styles.xml\" ContentType=\"\{blank_ct_base}.styles+xml\"/>" +
    "<Override PartName=\"/xl/sharedStrings.xml\" ContentType=\"\{blank_ct_base}.sharedStrings+xml\"/>" +
    "</Types>",
  ),
  (
    "_rels/.rels",
    blank_decl +
    "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
    "<Relationship Id=\"rId1\" Type=\"\{blank_rel_ns}/officeDocument\" Target=\"xl/workbook.xml\"/>" +
    "</Relationships>",
  ),
  (
    "xl/workbook.xml",
    blank_decl +
    "<workbook \{blank_main_ns}>" +
    "<bookViews><workbookView/></bookViews>" +
    "<sheets><sheet name=\"Sheet1\" sheetId=\"1\" r:id=\"rId1\"/></sheets>" +
    "</workbook>",
  ),
  (
    "xl/_rels/workbook.xml.rels",
    blank_decl +
    "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
    "<Relationship Id=\"rId1\" Type=\"\{blank_rel_ns}/worksheet\" Target=\"worksheets/sheet1.xml\"/>" +
    "<Relationship Id=\"rId2\" Type=\"\{blank_rel_ns}/styles\" Target=\"styles.xml\"/>" +
    "<Relationship Id=\"rId3\" Type=\"\{blank_rel_ns}/sharedStrings\" Target=\"sharedStrings.xml\"/>" +
    "</Relationships>",
  ),
  (
    "xl/worksheets/sheet1.xml",
    blank_decl +
    "<worksheet \{blank_main_ns}>" +
    "<sheetViews><sheetView tabSelected=\"1\" workbookViewId=\"0\"/></sheetViews>" +
    "<sheetFormatPr defaultRowHeight=\"15\"/>" +
    "<sheetData/>" +
    "<pageMargins left=\"0.7\" right=\"0.7\" top=\"0.75\" bottom=\"0.75\" header=\"0.3\" footer=\"0.3\"/>" +
    "</worksheet>",
  ),
  (
    "xl/styles.xml",
    blank_decl +
    "<styleSheet \{blank_main_ns}>" +
    "<fonts count=\"1\"><font><sz val=\"11\"/><name val=\"Calibri\"/><family val=\"2\"/></font></fonts>" +
    "<fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills>" +
    "<borders count=\"1\"><border><left/><right/><top/><bottom/><diagonal/></border></borders>" +
    "<cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs>" +
    "<cellXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/></cellXfs>" +
    "<cellStyles count=\"1\"><cellStyle name=\"Normal\" xfId=\"0\" builtinId=\"0\"/></cellStyles>" +
    "<dxfs count=\"0\"/>" +
    "</styleSheet>",
  ),
  (
    "xl/sharedStrings.xml",
    blank_decl + "<sst \{blank_main_ns} count=\"0\" uniqueCount=\"0\"/>",
  ),
]
