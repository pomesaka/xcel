# オートフィルターの ▼ のメニューを確かめる xlsx を作る。
# S: A1 no、B1 grp、C1 memo。2〜10 行目は A に 1..9、B に 東 西 東 西 (空) 西 東 西 東（6 行目だけ空）、C に m2..m10。
# filter.xlsx はフィルターを持たない（xcel filter で当てる）。locked.xlsx は A1:B10 に、xcel が解釈しない条件（top10）を A 列に持つ。
# 使い方: python3 -I make_filter_book.py <フォルダ>  → filter.xlsx、locked.xlsx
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
      '</Types>')
RELS = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        f'<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="{R}/officeDocument" Target="xl/workbook.xml"/></Relationships>')
WB = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      f'<workbook xmlns="{NS}" xmlns:r="{R}">'
      '<sheets><sheet name="S" sheetId="1" r:id="rId1"/></sheets><calcPr calcId="191029"/></workbook>')
WBRELS = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          f'<Relationship Id="rId1" Type="{R}/worksheet" Target="worksheets/sheet1.xml"/>'
          '</Relationships>')

def s(ref, text):
    return f'<c r="{ref}" t="inlineStr"><is><t>{text}</t></is></c>'

GRP = {2: '東', 3: '西', 4: '東', 5: '西', 6: None, 7: '西', 8: '東', 9: '西', 10: '東'}
rows = [f'<row r="1">{s("A1", "no")}{s("B1", "grp")}{s("C1", "memo")}</row>']
for r in range(2, 11):
    b = s(f'B{r}', GRP[r]) if GRP[r] else ''
    rows.append(f'<row r="{r}"><c r="A{r}"><v>{r - 1}</v></c>{b}{s(f"C{r}", f"m{r}")}</row>')

def sheet(extra):
    return ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
            f'<worksheet xmlns="{NS}"><sheetData>{"".join(rows)}</sheetData>{extra}</worksheet>')

TOP10 = '<autoFilter ref="A1:B10"><filterColumn colId="0"><top10 val="3"/></filterColumn></autoFilter>'
for name, extra in (('filter.xlsx', ''), ('locked.xlsx', TOP10)):
    with zipfile.ZipFile(os.path.join(out, name), 'w', zipfile.ZIP_DEFLATED) as z:
        z.writestr('[Content_Types].xml', CT)
        z.writestr('_rels/.rels', RELS)
        z.writestr('xl/workbook.xml', WB)
        z.writestr('xl/_rels/workbook.xml.rels', WBRELS)
        z.writestr('xl/worksheets/sheet1.xml', sheet(extra))
print('ok')
