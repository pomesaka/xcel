# 検索と置換を確かめる、2 シートの xlsx（styles.xml 付き。書式の口も使える）を作る。
# S: A1 Apple、A2 apple pie、A3 APPLE、A4 pineapple、A300 apple far（遠い行。スクロールを見る）、
#    B1 =UPPER(A2)（値 APPLE PIE）、B2 5、B3 =B2*2（値 10）、B4 =CONCAT("app","le")（値 apple）
# T: A1 apple、A2 banana
# S で apple を探すと、値は 7 件（区別すると 4 件、セル全体だと A1 A3 B4 の 3 件）、式は 5 件（A 列だけ）。
# 使い方: python3 -I make_find_book.py <フォルダ>  → find.xlsx、find.orig.xlsx
import sys, zipfile, os

out = sys.argv[1]
os.makedirs(out, exist_ok=True)
NS = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main'
R = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
CT = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
      '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
      '<Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
      '</Types>')
RELS = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        f'<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="{R}/officeDocument" Target="xl/workbook.xml"/></Relationships>')
WB = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      f'<workbook xmlns="{NS}" xmlns:r="{R}">'
      '<sheets><sheet name="S" sheetId="1" r:id="rId1"/><sheet name="T" sheetId="2" r:id="rId2"/></sheets><calcPr calcId="191029"/></workbook>')
WBRELS = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          f'<Relationship Id="rId1" Type="{R}/worksheet" Target="worksheets/sheet1.xml"/>'
          f'<Relationship Id="rId2" Type="{R}/worksheet" Target="worksheets/sheet2.xml"/>'
          f'<Relationship Id="rId3" Type="{R}/styles" Target="styles.xml"/>'
          '</Relationships>')
STYLES = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
          f'<styleSheet xmlns="{NS}">'
          '<fonts count="1"><font><sz val="11"/><name val="Calibri"/></font></fonts>'
          '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>'
          '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
          '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
          '<cellXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/></cellXfs>'
          '</styleSheet>')

def s(ref, text):
    return f'<c r="{ref}" t="inlineStr"><is><t>{text}</t></is></c>'

def n(ref, v):
    return f'<c r="{ref}"><v>{v}</v></c>'

def f(ref, formula, value, text=False):
    t = ' t="str"' if text else ''
    return f'<c r="{ref}"{t}><f>{formula}</f><v>{value}</v></c>'

def sheet(rows):
    body = ''.join(f'<row r="{r}">{"".join(cells)}</row>' for r, cells in rows)
    return ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
            f'<worksheet xmlns="{NS}"><sheetData>{body}</sheetData></worksheet>')

S = sheet([
    (1, [s('A1', 'Apple'), f('B1', 'UPPER(A2)', 'APPLE PIE', True)]),
    (2, [s('A2', 'apple pie'), n('B2', 5)]),
    (3, [s('A3', 'APPLE'), f('B3', 'B2*2', 10)]),
    (4, [s('A4', 'pineapple'), f('B4', 'CONCAT(&quot;app&quot;,&quot;le&quot;)', 'apple', True)]),
    (300, [s('A300', 'apple far')]),
])
T = sheet([(1, [s('A1', 'apple')]), (2, [s('A2', 'banana')])])

for target in ('find.xlsx', 'find.orig.xlsx'):
    with zipfile.ZipFile(os.path.join(out, target), 'w', zipfile.ZIP_DEFLATED) as z:
        z.writestr('[Content_Types].xml', CT)
        z.writestr('_rels/.rels', RELS)
        z.writestr('xl/workbook.xml', WB)
        z.writestr('xl/_rels/workbook.xml.rels', WBRELS)
        z.writestr('xl/styles.xml', STYLES)
        z.writestr('xl/worksheets/sheet1.xml', S)
        z.writestr('xl/worksheets/sheet2.xml', T)
print('ok')
