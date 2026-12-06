# 行と列の隠れ、オートフィルター、SUBTOTAL を確かめる 2 シートの xlsx を作る。
# S: A1 name、B1 grp、C1..F1 c d e f。2〜10 行目は A に n2..n10、B に 東 と 西 を交互（2 行目が 東）、C..F に 行*10+列の数。
#    H1 =SUBTOTAL(103,A1:A10)（値 10。隠れた行は数えない）
# T: A1 t、A5 =SUBTOTAL(103,S!A1:A10)（値 10）
# 使い方: python3 -I make_hidden_book.py <フォルダ>  → hidden.xlsx、hidden.orig.xlsx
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
          '</Relationships>')

def s(ref, text):
    return f'<c r="{ref}" t="inlineStr"><is><t>{text}</t></is></c>'

def sheet(rows):
    body = ''.join(f'<row r="{r}">{"".join(cells)}</row>' for r, cells in rows)
    return ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
            f'<worksheet xmlns="{NS}"><sheetData>{body}</sheetData></worksheet>')

rows = [(1, [s('A1', 'name'), s('B1', 'grp')] + [s(f'{c}1', c.lower()) for c in 'CDEF'] +
         ['<c r="H1"><f>SUBTOTAL(103,A1:A10)</f><v>10</v></c>'])]
for r in range(2, 11):
    rows.append((r, [s(f'A{r}', f'n{r}'), s(f'B{r}', '東' if r % 2 == 0 else '西')] +
                 [f'<c r="{c}{r}"><v>{r * 10 + i}</v></c>' for i, c in enumerate('CDEF')]))
S = sheet(rows)
T = sheet([(1, [s('A1', 't')]), (5, ['<c r="A5"><f>SUBTOTAL(103,S!A1:A10)</f><v>10</v></c>'])])

for target in ('hidden.xlsx', 'hidden.orig.xlsx'):
    with zipfile.ZipFile(os.path.join(out, target), 'w', zipfile.ZIP_DEFLATED) as z:
        z.writestr('[Content_Types].xml', CT)
        z.writestr('_rels/.rels', RELS)
        z.writestr('xl/workbook.xml', WB)
        z.writestr('xl/_rels/workbook.xml.rels', WBRELS)
        z.writestr('xl/worksheets/sheet1.xml', S)
        z.writestr('xl/worksheets/sheet2.xml', T)
print('ok')
