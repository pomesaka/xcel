# 範囲の移動の確かめのブック（SKILL.md の「範囲の移動」）。
# 使い方: python3 -I make_move_book.py <フォルダ>
# move.xlsx と move.orig.xlsx を作る。シート S、T、H。
# S: A1..A3 に 1,2,3、A4 に太字の 4（s=1）。B1 =A1*10、B2 =SUM(A1:A3)、B3 =Tot+1、C1 =B1+1。
#    E1:F2 の結合（E1 に "m"）。G1 に 99、H1 =G1*2。K10 に 7。
# T: A1 =S!A1+100、A2 =SUM(S!A1:A3)、A3 =Tot*2、A4 =SUM(Rng)。
# H: A1 に "go"（ハイパーリンクの location）、A2 に 5。
# 名前の定義: Tot = S!$A$3、Rng = S!$A$1:$A$3。
import sys, os, zipfile, shutil
d = sys.argv[1]; os.makedirs(d, exist_ok=True)
NS = 'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'
WS = 'application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml'
ct = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="{WS}"/><Override PartName="/xl/worksheets/sheet2.xml" ContentType="{WS}"/><Override PartName="/xl/worksheets/sheet3.xml" ContentType="{WS}"/></Types>'''
rels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'''
wb = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook {NS}><sheets><sheet name="S" sheetId="1" r:id="rId1"/><sheet name="T" sheetId="2" r:id="rId2"/><sheet name="H" sheetId="3" r:id="rId3"/></sheets><definedNames><definedName name="Rng">S!$A$1:$A$3</definedName><definedName name="Tot">S!$A$3</definedName></definedNames><calcPr calcId="191029"/></workbook>'''
W = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet'
wbrels = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="{W}" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="{W}" Target="worksheets/sheet2.xml"/><Relationship Id="rId3" Type="{W}" Target="worksheets/sheet3.xml"/><Relationship Id="rId4" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>'''
styles = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>'''
HEAD = '<sheetViews><sheetView workbookViewId="0"/></sheetViews><sheetFormatPr defaultRowHeight="15"/>'
PM = '<pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" header="0.3" footer="0.3"/>'
def cell(at, f=None, v=None, s=None, t=None):
    sa = f' s="{s}"' if s else ''
    if t == 'str':
        return f'<c r="{at}" t="inlineStr"{sa}><is><t>{v}</t></is></c>'
    fx = f'<f>{f}</f>' if f else ''
    vx = f'<v>{v}</v>' if v is not None else ''
    return f'<c r="{at}"{sa}>{fx}{vx}</c>'
def sheet(rows, extra='', dim='A1'):
    by = {}
    for at, x in rows:
        r = int(''.join(ch for ch in at if ch.isdigit()))
        by.setdefault(r, []).append(x)
    rx = ''.join(f'<row r="{r}">{"".join(by[r])}</row>' for r in sorted(by))
    return f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<worksheet {NS}><dimension ref="{dim}"/>{HEAD}<sheetData>{rx}</sheetData>{extra}{PM}</worksheet>'
S = [('A1', cell('A1', v=1)), ('B1', cell('B1', 'A1*10', 10)), ('C1', cell('C1', 'B1+1', 11)),
     ('E1', cell('E1', v='m', t='str')), ('G1', cell('G1', v=99)), ('H1', cell('H1', 'G1*2', 198)),
     ('A2', cell('A2', v=2)), ('B2', cell('B2', 'SUM(A1:A3)', 6)),
     ('A3', cell('A3', v=3)), ('B3', cell('B3', 'Tot+1', 4)),
     ('A4', cell('A4', v=4, s=1)), ('K10', cell('K10', v=7))]
s1 = sheet(S, '<mergeCells count="1"><mergeCell ref="E1:F2"/></mergeCells>', 'A1:K10')
T = [('A1', cell('A1', 'S!A1+100', 101)), ('A2', cell('A2', 'SUM(S!A1:A3)', 6)), ('A3', cell('A3', 'Tot*2', 6)), ('A4', cell('A4', 'SUM(Rng)', 6))]
s2 = sheet(T, '', 'A1:A4')
H = [('A1', cell('A1', v='go', t='str')), ('A2', cell('A2', v=5))]
s3 = sheet(H, '', 'A1:A2').replace(PM, '<hyperlinks><hyperlink ref="A1" location="S!A1" display="go"/></hyperlinks>' + PM)
p = os.path.join(d, 'move.xlsx')
with zipfile.ZipFile(p, 'w', zipfile.ZIP_DEFLATED) as z:
    for n, t in [('[Content_Types].xml', ct), ('_rels/.rels', rels), ('xl/workbook.xml', wb), ('xl/_rels/workbook.xml.rels', wbrels), ('xl/styles.xml', styles), ('xl/worksheets/sheet1.xml', s1), ('xl/worksheets/sheet2.xml', s2), ('xl/worksheets/sheet3.xml', s3)]:
        z.writestr(n, t)
shutil.copy(p, os.path.join(d, 'move.orig.xlsx'))
print(p)
