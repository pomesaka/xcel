# 範囲の移動の元に戻す（moved の控え）の確かめのブック。
# 使い方: python3 -I make_undo_move_book.py <フォルダ>   → undo.xlsx と undo.orig.xlsx（SKILL.md の「範囲の移動」の元に戻す）
# S: A1..A4 に 1,2,3,4。B1 =SUM(A1:A2)、B2 =Tot+1。D1:E2 の結合（D1 "m"）。G1:G2 の配列数式 {=A1:A2*10}。
#    I1:I3 に条件付き書式（式 SUM($A$1:$A$2)>0、dxf 0）。J1:J3 に入力規則（整数 1〜10）。
#    K1:L3 に 101..106（動かす元）。K5 に 7。
# T: A1 =SUM(Rng)、B1 に 5、A2 =S!A3*2。
# 名前: Tot = S!$A$3、Rng = S!$A$1:$A$2、Tn = T!$B$1（T の名前を変えると綴りが変わる）。
import sys, os, zipfile, shutil
d = sys.argv[1]; os.makedirs(d, exist_ok=True)
NS = 'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'
WS = 'application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml'
ct = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="{WS}"/><Override PartName="/xl/worksheets/sheet2.xml" ContentType="{WS}"/></Types>'''
rels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'''
wb = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook {NS}><sheets><sheet name="S" sheetId="1" r:id="rId1"/><sheet name="T" sheetId="2" r:id="rId2"/></sheets><definedNames><definedName name="Rng">S!$A$1:$A$2</definedName><definedName name="Tn">T!$B$1</definedName><definedName name="Tot">S!$A$3</definedName></definedNames><calcPr calcId="191029"/></workbook>'''
W = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet'
wbrels = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="{W}" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="{W}" Target="worksheets/sheet2.xml"/><Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>'''
styles = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="1"><font><sz val="11"/><name val="Calibri"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles><dxfs count="1"><dxf><fill><patternFill><bgColor rgb="FFFFFF00"/></patternFill></fill></dxf></dxfs></styleSheet>'''
HEAD = '<sheetViews><sheetView workbookViewId="0"/></sheetViews><sheetFormatPr defaultRowHeight="15"/>'
PM = '<pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" header="0.3" footer="0.3"/>'
def c(at, f=None, v=None, t=None, arr=None):
    if t == 'str':
        return f'<c r="{at}" t="inlineStr"><is><t>{v}</t></is></c>'
    fx = ''
    if f:
        fx = f'<f t="array" ref="{arr}">{f}</f>' if arr else f'<f>{f}</f>'
    vx = f'<v>{v}</v>' if v is not None else ''
    return f'<c r="{at}">{fx}{vx}</c>'
def sheet(cells, extra, dim):
    by = {}
    for at, x in cells:
        r = int(''.join(ch for ch in at if ch.isdigit())); by.setdefault(r, []).append(x)
    rx = ''.join(f'<row r="{r}">{"".join(by[r])}</row>' for r in sorted(by))
    return f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<worksheet {NS}><dimension ref="{dim}"/>{HEAD}<sheetData>{rx}</sheetData>{extra}{PM}</worksheet>'
S = [('A1', c('A1', v=1)), ('B1', c('B1', 'SUM(A1:A2)', 3)), ('D1', c('D1', v='m', t='str')), ('G1', c('G1', 'A1:A2*10', 10, arr='G1:G2')),
     ('K1', c('K1', v=101)), ('L1', c('L1', v=102)),
     ('A2', c('A2', v=2)), ('B2', c('B2', 'Tot+1', 4)), ('G2', c('G2', v=20)), ('K2', c('K2', v=103)), ('L2', c('L2', v=104)),
     ('A3', c('A3', v=3)), ('K3', c('K3', v=105)), ('L3', c('L3', v=106)),
     ('A4', c('A4', v=4)), ('K5', c('K5', v=7))]
extra = ('<mergeCells count="1"><mergeCell ref="D1:E2"/></mergeCells>'
         '<conditionalFormatting sqref="I1:I3"><cfRule type="expression" dxfId="0" priority="1"><formula>SUM($A$1:$A$2)&gt;0</formula></cfRule></conditionalFormatting>'
         '<dataValidations count="1"><dataValidation type="whole" allowBlank="1" showErrorMessage="1" sqref="J1:J3"><formula1>1</formula1><formula2>10</formula2></dataValidation></dataValidations>')
s1 = sheet(S, extra, 'A1:L5')
T = [('A1', c('A1', 'SUM(Rng)', 3)), ('B1', c('B1', v=5)), ('A2', c('A2', 'S!A3*2', 6))]
s2 = sheet(T, '', 'A1:B2')
p = os.path.join(d, 'undo.xlsx')
with zipfile.ZipFile(p, 'w', zipfile.ZIP_DEFLATED) as z:
    for n, x in [('[Content_Types].xml', ct), ('_rels/.rels', rels), ('xl/workbook.xml', wb), ('xl/_rels/workbook.xml.rels', wbrels), ('xl/styles.xml', styles), ('xl/worksheets/sheet1.xml', s1), ('xl/worksheets/sheet2.xml', s2)]:
        z.writestr(n, x)
shutil.copy(p, os.path.join(d, 'undo.orig.xlsx'))
print(p)
