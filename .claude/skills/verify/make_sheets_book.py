# covers: none
# 使い方: python3 -I make_sheets_book.py <フォルダ>
# sheets.xlsx と sheets.orig.xlsx を作る。シートは Data、'空白 入り'、Calc の 3 枚。
# workbook.xml は bookViews（activeTab=2）を持つ。
# Calc はほかの 2 枚を名前で指す式、名前の定義（全体の Total と SpB、空白 入りだけの Loc、Calc だけの CL と Print_Area）、
# 条件付き書式と入力規則の式、ハイパーリンクの location を持つ。Data の B1 も '空白 入り' を指す。
import sys, os, zipfile, shutil
d = sys.argv[1]; os.makedirs(d, exist_ok=True)
NS = 'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'
WS = 'application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml'
ct = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="{WS}"/><Override PartName="/xl/worksheets/sheet2.xml" ContentType="{WS}"/><Override PartName="/xl/worksheets/sheet3.xml" ContentType="{WS}"/></Types>'''
rels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'''
wb = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook {NS}><bookViews><workbookView xWindow="0" yWindow="0" windowWidth="28800" windowHeight="12300" activeTab="2"/></bookViews><sheets><sheet name="Data" sheetId="1" r:id="rId1"/><sheet name="空白 入り" sheetId="2" r:id="rId2"/><sheet name="Calc" sheetId="3" r:id="rId3"/></sheets><definedNames><definedName name="_xlnm.Print_Area" localSheetId="2">Calc!$A$1:$B$5</definedName><definedName name="CL" localSheetId="2">Calc!$A$5</definedName><definedName name="Loc" localSheetId="1">'空白 入り'!$A$1</definedName><definedName name="SpB">'空白 入り'!$B$1</definedName><definedName name="Total">Calc!$A$3</definedName></definedNames><calcPr calcId="191029"/></workbook>'''
W = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet'
wbrels = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="{W}" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="{W}" Target="worksheets/sheet2.xml"/><Relationship Id="rId3" Type="{W}" Target="worksheets/sheet3.xml"/></Relationships>'''
HEAD = '<sheetViews><sheetView workbookViewId="0"/></sheetViews><sheetFormatPr defaultRowHeight="15"/>'
PM = '<pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" header="0.3" footer="0.3"/>'
s1 = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet {NS}><dimension ref="A1:B3"/>{HEAD}<sheetData><row r="1"><c r="A1"><v>1</v></c><c r="B1"><f>'空白 入り'!B1+1</f><v>21</v></c></row><row r="2"><c r="A2"><v>2</v></c></row><row r="3"><c r="A3"><v>3</v></c></row></sheetData>{PM}</worksheet>'''
s2 = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet {NS}><dimension ref="A1:C1"/>{HEAD}<sheetData><row r="1"><c r="A1"><v>10</v></c><c r="B1"><f>A1*2</f><v>20</v></c><c r="C1"><f>Data!A1*100</f><v>100</v></c></row></sheetData>{PM}</worksheet>'''
rows3 = [
    ('A1', "Data!A1+1", 2), ('A2', "'空白 入り'!A1*3", 30), ('A3', "SUM(Data!A1:A3)", 6), ('A4', "A2+1", 31),
    ('A5', None, 5), ('A6', "A5*2", 10), ('A7', 'link', None), ('A8', "Total*2", 12), ('A9', "SpB+0", 20),
    ('A10', "A1+A5", 7), ('A11', "COUNTA('空白 入り'!A1:C1)", 3), ('A12', "A11+1", 4),
]
cells = []
for at, f, v in rows3:
    r = at[1:]
    if f == 'link':
        c = f'<c r="{at}" t="inlineStr"><is><t>go</t></is></c>'
    elif f is None:
        c = f'<c r="{at}"><v>{v}</v></c>'
    else:
        c = f'<c r="{at}"><f>{f}</f><v>{v}</v></c>'
    cells.append(f'<row r="{r}">{c}</row>')
s3 = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet {NS}><dimension ref="A1:A12"/>{HEAD}<sheetData>{''.join(cells)}</sheetData><conditionalFormatting sqref="A1:A3"><cfRule type="expression" priority="1"><formula>'空白 入り'!$A$1&gt;5</formula></cfRule></conditionalFormatting><dataValidations count="2"><dataValidation type="list" sqref="B1"><formula1>Data!$A$1:$A$3</formula1></dataValidation><dataValidation type="custom" sqref="B2"><formula1>'空白 入り'!$A$1&gt;0</formula1></dataValidation></dataValidations><hyperlinks><hyperlink ref="A7" location="'空白 入り'!A1" display="go"/></hyperlinks>{PM}</worksheet>'''
p = os.path.join(d, 'sheets.xlsx')
with zipfile.ZipFile(p, 'w', zipfile.ZIP_DEFLATED) as z:
    for n, t in [('[Content_Types].xml', ct), ('_rels/.rels', rels), ('xl/workbook.xml', wb), ('xl/_rels/workbook.xml.rels', wbrels), ('xl/worksheets/sheet1.xml', s1), ('xl/worksheets/sheet2.xml', s2), ('xl/worksheets/sheet3.xml', s3)]:
        z.writestr(n, t)
shutil.copy(p, os.path.join(d, 'sheets.orig.xlsx'))
print(p)
