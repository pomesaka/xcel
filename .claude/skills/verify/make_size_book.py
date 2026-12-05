# 行の高さと列の幅を確かめる最小のブック size.xlsx（と size.orig.xlsx）を作る。値は作り物。
# <col> に style、hidden、outlineLevel を、<row> に spans、s、customFormat、outlineLevel、hidden を持たせ、
# 保存で ht、customHeight、width、customWidth のほかが残るかを見る。
import sys, zipfile, shutil, os
out = sys.argv[1]
os.makedirs(out, exist_ok=True)
CT = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>'''
RELS = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'''
WB = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="S1" sheetId="1" r:id="rId1"/><sheet name="S2" sheetId="2" r:id="rId2"/></sheets><calcPr calcId="191029"/></workbook>'''
WBRELS = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/><Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>'''
STYLES = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs></styleSheet>'''
NS = 'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"'
S1 = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet {NS}><sheetFormatPr defaultRowHeight="15"/><cols><col min="1" max="1" width="10" customWidth="1"/><col min="2" max="4" width="20" style="1" customWidth="1" outlineLevel="1"/><col min="6" max="6" width="12" hidden="1" customWidth="1"/></cols><sheetData>
<row r="1" spans="1:5" ht="20" customHeight="1"><c r="A1"><v>1</v></c><c r="B1"><v>2</v></c><c r="C1"><v>3</v></c><c r="D1"><v>4</v></c><c r="E1"><v>5</v></c></row>
<row r="2" spans="1:5" s="1" customFormat="1"><c r="A2" s="1"><f>SUM(A1:E1)</f><v>15</v></c></row>
<row r="3" spans="1:5" outlineLevel="1" hidden="1"><c r="A3"><v>7</v></c></row>
<row r="4" spans="1:5" ht="30" customHeight="1"><c r="A4"><v>8</v></c></row>
<row r="7" spans="1:5"><c r="A7"><v>9</v></c></row>
</sheetData></worksheet>'''
S2 = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet {NS}><sheetData>
<row r="1"><c r="A1"><f>S1!A2</f><v>15</v></c></row>
</sheetData></worksheet>'''
p = os.path.join(out, 'size.xlsx')
with zipfile.ZipFile(p, 'w', zipfile.ZIP_DEFLATED) as z:
    for n, d in [('[Content_Types].xml', CT), ('_rels/.rels', RELS), ('xl/workbook.xml', WB), ('xl/_rels/workbook.xml.rels', WBRELS), ('xl/styles.xml', STYLES), ('xl/worksheets/sheet1.xml', S1), ('xl/worksheets/sheet2.xml', S2)]:
        z.writestr(n, d)
shutil.copy(p, os.path.join(out, 'size.orig.xlsx'))
print(p)
