# 表、メモ、図のあるシートの行と列の編集を確かめる最小のブック placed.xlsx（と placed.orig.xlsx）を作る。値は作り物。
# シート P: 表 T1 が A2:B6（見出し 1 行、計算列 B）、メモが D4 と D10（VML の箱つき）、図が 2 つ（E2 から G5 の四角、A12 の四角）。
import sys, zipfile, shutil, os
out = sys.argv[1]
os.makedirs(out, exist_ok=True)
SML = 'application/vnd.openxmlformats-officedocument.spreadsheetml'
CT = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Default Extension="vml" ContentType="application/vnd.openxmlformats-officedocument.vmlDrawing"/><Override PartName="/xl/workbook.xml" ContentType="{SML}.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="{SML}.worksheet+xml"/><Override PartName="/xl/tables/table1.xml" ContentType="{SML}.table+xml"/><Override PartName="/xl/comments1.xml" ContentType="{SML}.comments+xml"/><Override PartName="/xl/drawings/drawing1.xml" ContentType="application/vnd.openxmlformats-officedocument.drawing+xml"/></Types>'''
RELS = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'''
WB = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="P" sheetId="1" r:id="rId1"/></sheets><calcPr calcId="191029"/></workbook>'''
WBRELS = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>'''
R = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
NS = f'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="{R}"'
rows = ['<row r="1"><c r="A1"><v>0</v></c></row>',
        '<row r="2"><c r="A2" t="inlineStr"><is><t>q</t></is></c><c r="B2" t="inlineStr"><is><t>d</t></is></c></row>']
for r in range(3, 7):
    rows.append(f'<row r="{r}"><c r="A{r}"><v>{r}</v></c><c r="B{r}"><f>A{r}*2</f><v>{r * 2}</v></c></row>')
rows.append('<row r="10"><c r="D10"><v>1</v></c></row>')
SHEET = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet {NS}><dimension ref="A1:D10"/><sheetData>{''.join(rows)}</sheetData><pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" header="0.3" footer="0.3"/><drawing r:id="rId1"/><legacyDrawing r:id="rId2"/><tableParts count="1"><tablePart r:id="rId3"/></tableParts></worksheet>'''
SHEETRELS = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="{R}/drawing" Target="../drawings/drawing1.xml"/><Relationship Id="rId2" Type="{R}/vmlDrawing" Target="../drawings/vmlDrawing1.vml"/><Relationship Id="rId3" Type="{R}/table" Target="../tables/table1.xml"/><Relationship Id="rId4" Type="{R}/comments" Target="../comments1.xml"/></Relationships>'''
TABLE = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<table xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" id="1" name="T1" displayName="T1" ref="A2:B6"><autoFilter ref="A2:B6"/><tableColumns count="2"><tableColumn id="1" name="q"/><tableColumn id="2" name="d"><calculatedColumnFormula>A3*2</calculatedColumnFormula></tableColumn></tableColumns><tableStyleInfo name="TableStyleMedium2" showFirstColumn="0" showLastColumn="0" showRowStripes="1" showColumnStripes="0"/></table>'''
COMMENTS = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<comments xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><authors><author>x</author></authors><commentList><comment ref="D4" authorId="0"><text><t>n1</t></text></comment><comment ref="D10" authorId="0"><text><t>n2</t></text></comment></commentList></comments>'''


def shape(i, row, col):
    return (f'<v:shape id="_x0000_s{1024 + i}" type="#_x0000_t202" style="position:absolute;visibility:hidden" fillcolor="#ffffe1" o:insetmode="auto">'
            f'<v:fill color2="#ffffe1"/><v:textbox/><x:ClientData ObjectType="Note"><x:MoveWithCells/><x:SizeWithCells/>'
            f'<x:Anchor>\n    {col + 1}, 15, {max(row - 1, 0)}, 10, {col + 3}, 15, {row + 3}, 4</x:Anchor><x:AutoFill>False</x:AutoFill>'
            f'<x:Row>{row}</x:Row><x:Column>{col}</x:Column></x:ClientData></v:shape>')


VML = ('<xml xmlns:v="urn:schemas-microsoft-com:vml" xmlns:o="urn:schemas-microsoft-com:office:office" xmlns:x="urn:schemas-microsoft-com:office:excel">'
       '<o:shapelayout v:ext="edit"><o:idmap v:ext="edit" data="1"/></o:shapelayout>'
       '<v:shapetype id="_x0000_t202" coordsize="21600,21600" o:spt="202" path="m,l,21600r21600,l21600,xe"><v:stroke joinstyle="miter"/><v:path gradientshapeok="t" o:connecttype="rect"/></v:shapetype>'
       + shape(1, 3, 3) + shape(2, 9, 3) + '</xml>')


def sp(i):
    return (f'<xdr:sp macro="" textlink=""><xdr:nvSpPr><xdr:cNvPr id="{i}" name="R{i}"/><xdr:cNvSpPr/></xdr:nvSpPr>'
            '<xdr:spPr><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></xdr:spPr></xdr:sp><xdr:clientData/>')


def mark(tag, col, row, off):
    return f'<xdr:{tag}><xdr:col>{col}</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>{row}</xdr:row><xdr:rowOff>{off}</xdr:rowOff></xdr:{tag}>'


DRAWING = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
           '<xdr:wsDr xmlns:xdr="http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">'
           '<xdr:twoCellAnchor>' + mark('from', 4, 1, 9525) + mark('to', 6, 4, 0) + sp(2) + '</xdr:twoCellAnchor>'
           '<xdr:oneCellAnchor>' + mark('from', 0, 11, 0) + '<xdr:ext cx="914400" cy="457200"/>' + sp(3) + '</xdr:oneCellAnchor>'
           '</xdr:wsDr>')
p = os.path.join(out, 'placed.xlsx')
with zipfile.ZipFile(p, 'w', zipfile.ZIP_DEFLATED) as z:
    for n, d in [('[Content_Types].xml', CT), ('_rels/.rels', RELS), ('xl/workbook.xml', WB), ('xl/_rels/workbook.xml.rels', WBRELS),
                 ('xl/worksheets/sheet1.xml', SHEET), ('xl/worksheets/_rels/sheet1.xml.rels', SHEETRELS), ('xl/tables/table1.xml', TABLE),
                 ('xl/comments1.xml', COMMENTS), ('xl/drawings/vmlDrawing1.vml', VML), ('xl/drawings/drawing1.xml', DRAWING)]:
        z.writestr(n, d)
shutil.copy(p, os.path.join(out, 'placed.orig.xlsx'))
print(p)
