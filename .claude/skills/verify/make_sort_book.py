# 並べ替えの確かめのブック。
# 使い方: python3 -I make_sort_book.py <フォルダ>
# sort.xlsx と sort.orig.xlsx を作る。シート S と M。
# S: 1 行目は見出し（id, key, calc, up, grp）。2..9 行目:
#    A=id（1..8）、B=数・文字・真偽・空の混ざった鍵、C=A{r}*10（同じ行）、D=A{r-1}（1 つ上。D2 は 0）、E=グループの文字（第 2 の鍵）。
#    範囲の外: G1 =B3、G2 =A2、G3 =SUM(A2:A9)、G4 =INDEX(A2:A9,1)。
# M: A1..A4 に 4,3,2,1、A2:B2 の結合。
import sys, os, zipfile, shutil
d = sys.argv[1]; os.makedirs(d, exist_ok=True)
NS = 'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'
WS = 'application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml'
ct = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="{WS}"/><Override PartName="/xl/worksheets/sheet2.xml" ContentType="{WS}"/></Types>'''
rels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'''
wb = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook {NS}><sheets><sheet name="S" sheetId="1" r:id="rId1"/><sheet name="M" sheetId="2" r:id="rId2"/></sheets><calcPr calcId="191029"/></workbook>'''
W = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet'
wbrels = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="{W}" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="{W}" Target="worksheets/sheet2.xml"/><Relationship Id="rId4" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>'''
styles = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>'''
HEAD = '<sheetViews><sheetView workbookViewId="0"/></sheetViews><sheetFormatPr defaultRowHeight="15"/>'
PM = '<pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" header="0.3" footer="0.3"/>'
def cell(at, f=None, v=None, s=None, t=None):
    sa = f' s="{s}"' if s else ''
    if t == 'str':
        return f'<c r="{at}" t="inlineStr"{sa}><is><t>{v}</t></is></c>'
    if t == 'b':
        return f'<c r="{at}" t="b"{sa}><v>{v}</v></c>'
    fx = f'<f>{f}</f>' if f else ''
    vx = f'<v>{v}</v>' if v is not None else ''
    return f'<c r="{at}"{sa}>{fx}{vx}</c>'
def sheet(cells, extra='', dim='A1'):
    by = {}
    for at, x in cells:
        r = int(''.join(ch for ch in at if ch.isdigit()))
        by.setdefault(r, []).append(x)
    rx = ''.join(f'<row r="{r}">{"".join(by[r])}</row>' for r in sorted(by))
    return f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<worksheet {NS}><dimension ref="{dim}"/>{HEAD}<sheetData>{rx}</sheetData>{extra}{PM}</worksheet>'
# B の鍵: (値, 型)。None は空。
keys = [(5, None), ('apple', 'str'), (1, 'b'), None, (2, None), ('Banana', 'str'), (0, 'b'), (5, None)]
grps = ['y', 'x', 'x', 'y', 'x', 'y', 'x', 'x']
S = []
for i, h in enumerate(['id', 'key', 'calc', 'up', 'grp']):
    S.append((f'{"ABCDE"[i]}1', cell(f'{"ABCDE"[i]}1', v=h, t='str', s=1)))
for k in range(8):
    r = k + 2
    S.append((f'A{r}', cell(f'A{r}', v=k + 1)))
    if keys[k] is not None:
        v, t = keys[k]
        S.append((f'B{r}', cell(f'B{r}', v=v, t=t)))
    S.append((f'C{r}', cell(f'C{r}', f'A{r}*10', (k + 1) * 10)))
    if r == 2:
        S.append((f'D{r}', cell(f'D{r}', v=0)))
    else:
        S.append((f'D{r}', cell(f'D{r}', f'A{r-1}', k)))
    S.append((f'E{r}', cell(f'E{r}', v=grps[k], t='str')))
S += [('G1', cell('G1', 'B3', None)), ('G2', cell('G2', 'A2', 1)), ('G3', cell('G3', 'SUM(A2:A9)', 36)), ('G4', cell('G4', 'INDEX(A2:A9,1)', 1))]
s1 = sheet(S, '', 'A1:G9')
M = [(f'A{r}', cell(f'A{r}', v=5 - r)) for r in range(1, 5)]
s2 = sheet(M, '<mergeCells count="1"><mergeCell ref="A2:B2"/></mergeCells>', 'A1:B4')
p = os.path.join(d, 'sort.xlsx')
with zipfile.ZipFile(p, 'w', zipfile.ZIP_DEFLATED) as z:
    for n, t in [('[Content_Types].xml', ct), ('_rels/.rels', rels), ('xl/workbook.xml', wb), ('xl/_rels/workbook.xml.rels', wbrels), ('xl/styles.xml', styles), ('xl/worksheets/sheet1.xml', s1), ('xl/worksheets/sheet2.xml', s2)]:
        z.writestr(n, t)
shutil.copy(p, os.path.join(d, 'sort.orig.xlsx'))
print(p)
