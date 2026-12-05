# 使い方: python3 -I make_merge_book.py <フォルダ>
# merge.xlsx と merge.orig.xlsx を作る。シート S は <mergeCells>（B8:C9、E8:F8）を持ち、後ろに pageMargins。
# S の C9（結合 B8:C9 の左上でないセル）にも値がある。シート N は <mergeCells> を持たず、sheetData の後ろに autoFilter、dataValidations、pageMargins を持つ。
import sys, os, zipfile, shutil
d = sys.argv[1]; os.makedirs(d, exist_ok=True)
NS = 'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'
ct = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>'''
rels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'''
wb = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook {NS}><sheets><sheet name="S" sheetId="1" r:id="rId1"/><sheet name="N" sheetId="2" r:id="rId2"/></sheets><calcPr calcId="191029"/></workbook>'''
wbrels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/></Relationships>'''
s1 = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet {NS}><dimension ref="A1:F9"/><sheetViews><sheetView workbookViewId="0"/></sheetViews><sheetFormatPr defaultRowHeight="15"/><sheetData><row r="1"><c r="A1" t="inlineStr"><is><t>head</t></is></c></row><row r="2"><c r="D2"><v>4</v></c></row><row r="5"><c r="B5"><f>1+2</f><v>3</v></c></row><row r="8"><c r="B8"><v>8</v></c><c r="E8"><v>9</v></c></row><row r="9"><c r="C9"><v>1</v></c></row></sheetData><mergeCells count="2"><mergeCell ref="B8:C9"/><mergeCell ref="E8:F8"/></mergeCells><pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" header="0.3" footer="0.3"/></worksheet>'''
s2 = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet {NS}><dimension ref="A1:C4"/><sheetViews><sheetView workbookViewId="0"/></sheetViews><sheetFormatPr defaultRowHeight="15"/><sheetData><row r="1"><c r="A1"><v>1</v></c><c r="B1"><v>2</v></c><c r="C1"><v>3</v></c></row><row r="4"><c r="A4"><v>7</v></c></row></sheetData><autoFilter ref="A1:C4"/><dataValidations count="1"><dataValidation type="whole" sqref="C3"><formula1>0</formula1><formula2>9</formula2></dataValidation></dataValidations><pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" header="0.3" footer="0.3"/></worksheet>'''
p = os.path.join(d, 'merge.xlsx')
with zipfile.ZipFile(p, 'w', zipfile.ZIP_DEFLATED) as z:
    for n, t in [('[Content_Types].xml', ct), ('_rels/.rels', rels), ('xl/workbook.xml', wb), ('xl/_rels/workbook.xml.rels', wbrels), ('xl/worksheets/sheet1.xml', s1), ('xl/worksheets/sheet2.xml', s2)]:
        z.writestr(n, t)
shutil.copy(p, os.path.join(d, 'merge.orig.xlsx'))
print(p)
