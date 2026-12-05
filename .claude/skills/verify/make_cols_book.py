# 列の挿入と削除を確かめる最小のブック cols.xlsx（と cols.orig.xlsx）を作る。値は作り物。
import sys, zipfile, shutil, os
out = sys.argv[1]
os.makedirs(out, exist_ok=True)
CT = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/worksheets/sheet3.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>'''
RELS = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'''
WB = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="S1" sheetId="1" r:id="rId1"/><sheet name="S2" sheetId="2" r:id="rId2"/><sheet name="Edge" sheetId="3" r:id="rId3"/></sheets><calcPr calcId="191029"/></workbook>'''
WBRELS = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/><Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet3.xml"/></Relationships>'''
NS = 'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"'
S1 = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet {NS}><cols><col min="1" max="1" width="10" customWidth="1"/><col min="2" max="2" width="20" customWidth="1"/><col min="3" max="3" width="30" customWidth="1"/><col min="4" max="4" width="40" customWidth="1"/></cols><sheetData>
<row r="1"><c r="A1"><v>1</v></c><c r="B1"><v>2</v></c><c r="C1"><v>3</v></c><c r="D1"><v>4</v></c><c r="E1"><v>5</v></c></row>
<row r="2"><c r="A2"><f>B1</f><v>2</v></c><c r="B2"><f>C1*10</f><v>30</v></c><c r="C2"><f>SUM(A1:E1)</f><v>15</v></c><c r="D2"><f>SUM(A:C)</f><v>53</v></c><c r="E2"><f>D1</f><v>4</v></c></row>
</sheetData></worksheet>'''
S2 = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet {NS}><sheetData>
<row r="1"><c r="A1"><f>S1!C1</f><v>3</v></c><c r="B1"><f>SUM(S1!B1:D1)</f><v>9</v></c><c r="C1"><f>S1!B1</f><v>2</v></c><c r="D1"><f>SUM(S1!B:B)</f><v>32</v></c></row>
</sheetData></worksheet>'''
S3 = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet {NS}><sheetData>
<row r="1"><c r="A1"><v>7</v></c><c r="XFD1"><v>9</v></c></row>
</sheetData></worksheet>'''
p = os.path.join(out, 'cols.xlsx')
with zipfile.ZipFile(p, 'w', zipfile.ZIP_DEFLATED) as z:
    for n, d in [('[Content_Types].xml', CT), ('_rels/.rels', RELS), ('xl/workbook.xml', WB), ('xl/_rels/workbook.xml.rels', WBRELS), ('xl/worksheets/sheet1.xml', S1), ('xl/worksheets/sheet2.xml', S2), ('xl/worksheets/sheet3.xml', S3)]:
        z.writestr(n, d)
shutil.copy(p, os.path.join(out, 'cols.orig.xlsx'))
print(p)
