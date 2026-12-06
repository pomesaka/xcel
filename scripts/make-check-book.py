#!/usr/bin/env python3
"""保存の検査（scripts/save-validate.sh）に使う、作り物のブックを作る。

    python3 -I scripts/make-check-book.py <出力の .xlsx>

verify のブック（.claude/skills/verify/make_*_book.py）が持たない部品をまとめて持つ。
- 共有文字列（count と uniqueCount が合う）、表示の形式（numFmts の 164）、太字の xf、dxfs
- metadata.xml と、cm="1" の動的配列の式（D1 の SEQUENCE(2) が D1:D2 にこぼれる）
- 共有の式の組（A6:C6）
- 条件付き書式（dxfId 0）、入力規則、結合、列の幅、ほかのシートを指す式
- docProps の core.xml と app.xml
"""

import sys
import zipfile

DECL = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\r\n'
MAIN = ('xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"')
REL = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
SML = "application/vnd.openxmlformats-officedocument.spreadsheetml"

CT = (DECL + '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      f'<Override PartName="/xl/workbook.xml" ContentType="{SML}.sheet.main+xml"/>'
      f'<Override PartName="/xl/worksheets/sheet1.xml" ContentType="{SML}.worksheet+xml"/>'
      f'<Override PartName="/xl/worksheets/sheet2.xml" ContentType="{SML}.worksheet+xml"/>'
      f'<Override PartName="/xl/styles.xml" ContentType="{SML}.styles+xml"/>'
      f'<Override PartName="/xl/sharedStrings.xml" ContentType="{SML}.sharedStrings+xml"/>'
      f'<Override PartName="/xl/metadata.xml" ContentType="{SML}.sheetMetadata+xml"/>'
      '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>'
      '<Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/>'
      '</Types>')

ROOT_RELS = (DECL + '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
             f'<Relationship Id="rId1" Type="{REL}/officeDocument" Target="xl/workbook.xml"/>'
             '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>'
             f'<Relationship Id="rId3" Type="{REL}/extended-properties" Target="docProps/app.xml"/>'
             '</Relationships>')

CORE = (DECL + '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
        'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" '
        'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">'
        '<dc:creator>check</dc:creator>'
        '<dcterms:created xsi:type="dcterms:W3CDTF">2026-12-01T00:00:00Z</dcterms:created>'
        '</cp:coreProperties>')

APP = (DECL + '<Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties">'
       '<Application>Microsoft Excel</Application></Properties>')

WB = (DECL + f'<workbook {MAIN}><workbookPr/><bookViews><workbookView activeTab="0"/></bookViews>'
      '<sheets><sheet name="A" sheetId="1" r:id="rId1"/><sheet name="B" sheetId="2" r:id="rId2"/></sheets>'
      '<definedNames><definedName name="Tot">A!$B$1:$B$3</definedName>'
      '<definedName name="Loc" localSheetId="1">B!$A$1</definedName></definedNames>'
      '<calcPr calcId="191029"/></workbook>')

WB_RELS = (DECL + '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
           f'<Relationship Id="rId1" Type="{REL}/worksheet" Target="worksheets/sheet1.xml"/>'
           f'<Relationship Id="rId2" Type="{REL}/worksheet" Target="worksheets/sheet2.xml"/>'
           f'<Relationship Id="rId3" Type="{REL}/styles" Target="styles.xml"/>'
           f'<Relationship Id="rId4" Type="{REL}/sharedStrings" Target="sharedStrings.xml"/>'
           f'<Relationship Id="rId5" Type="{REL}/sheetMetadata" Target="metadata.xml"/>'
           '</Relationships>')

STYLES = (DECL + f'<styleSheet {MAIN}>'
          '<numFmts count="1"><numFmt numFmtId="164" formatCode="0.0%"/></numFmts>'
          '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font>'
          '<font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
          '<fills count="2"><fill><patternFill patternType="none"/></fill>'
          '<fill><patternFill patternType="gray125"/></fill></fills>'
          '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
          '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
          '<cellXfs count="3"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
          '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
          '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/></cellXfs>'
          '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
          '<dxfs count="1"><dxf><fill><patternFill><bgColor rgb="FFFFC7CE"/></patternFill></fill></dxf></dxfs>'
          '</styleSheet>')

SST = (DECL + f'<sst {MAIN} count="4" uniqueCount="3">'
       '<si><t>name</t></si><si><t>alpha</t></si><si><t>beta</t></si></sst>')

# testbook の dynamic_metadata と同じ文字（SheetJS 0.18.5 の write_xlmeta_xml が書く形）
METADATA = (DECL + '<metadata xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
            'xmlns:xlrd="http://schemas.microsoft.com/office/spreadsheetml/2017/richdata" '
            'xmlns:xda="http://schemas.microsoft.com/office/spreadsheetml/2017/dynamicarray">'
            '<metadataTypes count="1"><metadataType name="XLDAPR" minSupportedVersion="120000" copy="1" '
            'pasteAll="1" pasteValues="1" merge="1" splitFirst="1" rowColShift="1" clearFormats="1" '
            'clearComments="1" assign="1" coerce="1" cellMeta="1"/></metadataTypes>'
            '<futureMetadata name="XLDAPR" count="1"><bk><extLst><ext uri="{bdbb8cdc-fa1e-496e-a857-3c3f30c029c3}">'
            '<xda:dynamicArrayProperties fDynamic="1" fCollapsed="0"/></ext></extLst></bk></futureMetadata>'
            '<cellMetadata count="1"><bk><rc t="1" v="0"/></bk></cellMetadata></metadata>')

SHEET1 = (DECL + f'<worksheet {MAIN}>'
          '<sheetViews><sheetView workbookViewId="0"/></sheetViews>'
          '<sheetFormatPr defaultRowHeight="15"/>'
          '<cols><col min="1" max="1" width="12" customWidth="1"/></cols>'
          '<sheetData>'
          '<row r="1"><c r="A1" t="s" s="1"><v>0</v></c><c r="B1" s="2"><v>0.25</v></c>'
          '<c r="C1"><f>B1*2</f><v>0.5</v></c>'
          '<c r="D1" cm="1"><f t="array" ref="D1:D2">SEQUENCE(2)</f><v>1</v></c></row>'
          '<row r="2"><c r="A2" t="s"><v>1</v></c><c r="B2"><v>2</v></c><c r="D2"><v>2</v></c></row>'
          '<row r="3"><c r="A3" t="s"><v>2</v></c><c r="B3"><v>3</v></c>'
          '<c r="C3"><f>SUM(B1:B3)</f><v>5.25</v></c></row>'
          '<row r="4"><c r="A4" t="s"><v>1</v></c><c r="F4"><v>9</v></c></row>'
          '<row r="6"><c r="A6"><f t="shared" ref="A6:C6" si="0">B2*2</f><v>4</v></c>'
          '<c r="B6"><f t="shared" si="0"/><v>0</v></c><c r="C6"><f t="shared" si="0"/><v>0</v></c></row>'
          '</sheetData>'
          '<mergeCells count="1"><mergeCell ref="F1:G2"/></mergeCells>'
          '<conditionalFormatting sqref="B1:B3"><cfRule type="cellIs" dxfId="0" priority="1" operator="greaterThan">'
          '<formula>1</formula></cfRule></conditionalFormatting>'
          '<dataValidations count="1"><dataValidation type="list" allowBlank="1" showInputMessage="1" '
          'showErrorMessage="1" sqref="E1:E3"><formula1>$A$2:$A$3</formula1></dataValidation></dataValidations>'
          '<pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" header="0.3" footer="0.3"/>'
          '</worksheet>')

SHEET2 = (DECL + f'<worksheet {MAIN}><sheetData>'
          '<row r="1"><c r="A1"><f>A!B2+SUM(Tot)</f><v>5.25</v></c><c r="B1"><f>A!C3</f><v>5.25</v></c></row>'
          '</sheetData></worksheet>')

PARTS = [
    ("[Content_Types].xml", CT),
    ("_rels/.rels", ROOT_RELS),
    ("docProps/core.xml", CORE),
    ("docProps/app.xml", APP),
    ("xl/workbook.xml", WB),
    ("xl/_rels/workbook.xml.rels", WB_RELS),
    ("xl/styles.xml", STYLES),
    ("xl/sharedStrings.xml", SST),
    ("xl/metadata.xml", METADATA),
    ("xl/worksheets/sheet1.xml", SHEET1),
    ("xl/worksheets/sheet2.xml", SHEET2),
]


def main(out):
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for name, text in PARTS:
            z.writestr(name, text.encode("utf-8"))


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print(__doc__, file=sys.stderr)
        sys.exit(2)
    main(sys.argv[1])
