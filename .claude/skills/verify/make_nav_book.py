# キーでの移動（⌘矢印、Home、⌘Home、PageUp と PageDown）を確かめるブック nav.xlsx を作る。シートは N の 1 枚。
# 2 行と 1 列を固定（⌘Home は B3）。H 列と 20〜21 行は非表示。B30:C31 は結合（値は B30）。
#   A 列: A1:A5、A7 は =""（値のあるセルに数える）、A8:A10、A15、A150（最初の塊の外）
#   1 行目: A1:E1、G1、H1（非表示の列）、J1、AQ1（43 列目。最初の塊の外）
#   C 列: C17:C19、C20（非表示の行）、C25、C28:C29（下の C30:C31 は結合 B30:C31 の中）
#   D 列: D10、D20（非表示の行）のほかは空。D10 の ⌘↓ は格子の下の端へ
#   30 行目: A30、B30:C31（結合）、D30
# 使い方: python3 -I make_nav_book.py <フォルダ>
import sys, zipfile, os
out = sys.argv[1]
os.makedirs(out, exist_ok=True)

def col_name(i):
    s = ''
    i += 1
    while i:
        i, r = divmod(i - 1, 26)
        s = chr(65 + r) + s
    return s

def col_index(name):
    n = 0
    for ch in name:
        n = n * 26 + ord(ch) - 64
    return n - 1

cells = {}
def put(a1, xml_inner=None, num=None):
    col = ''.join(ch for ch in a1 if ch.isalpha())
    row = int(''.join(ch for ch in a1 if ch.isdigit()))
    cells[(row, col_index(col))] = (a1, xml_inner if xml_inner is not None else '<v>%d</v>' % num)

for r in (1, 2, 3, 4, 5, 8, 9, 10, 15, 150):
    put('A%d' % r, num=r)
put('A7', xml_inner='<f>""</f><v></v>')
for c in ('B', 'C', 'D', 'E', 'G', 'H', 'J', 'AQ'):
    put(c + '1', num=col_index(c) + 1)
for r in (17, 18, 19, 20, 25, 28, 29):
    put('C%d' % r, num=300 + r)
put('D10', num=410)
put('D20', num=420)
put('A30', num=130)
put('B30', num=230)
put('D30', num=430)

rows_xml = []
for r in sorted({k[0] for k in cells}):
    attrs = ' hidden="1"' if r in (20, 21) else ''
    cs = []
    for (rr, ci) in sorted(k for k in cells if k[0] == r):
        a1, inner = cells[(rr, ci)]
        t = ' t="str"' if inner.startswith('<f>') else ''
        cs.append('<c r="%s"%s>%s</c>' % (a1, t, inner))
    rows_xml.append('<row r="%d"%s>%s</row>' % (r, attrs, ''.join(cs)))
# 21 行目は値が無いが非表示にする
if 21 not in {k[0] for k in cells}:
    rows_xml.insert([i for i, x in enumerate(rows_xml) if x.startswith('<row r="25"')][0], '<row r="21" hidden="1"/>')

sheet = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
         '<sheetViews><sheetView workbookViewId="0"><pane xSplit="1" ySplit="2" topLeftCell="B3" activePane="bottomRight" state="frozen"/></sheetView></sheetViews>'
         '<cols><col min="8" max="8" width="8.43" hidden="1" customWidth="1"/></cols>'
         '<sheetData>' + ''.join(rows_xml) + '</sheetData>'
         '<mergeCells count="1"><mergeCell ref="B30:C31"/></mergeCells></worksheet>')
parts = {
    '[Content_Types].xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>',
    '_rels/.rels': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>',
    'xl/workbook.xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="N" sheetId="1" r:id="rId1"/></sheets><calcPr calcId="191029"/></workbook>',
    'xl/_rels/workbook.xml.rels': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>',
    'xl/worksheets/sheet1.xml': sheet,
}
with zipfile.ZipFile(os.path.join(out, 'nav.xlsx'), 'w', zipfile.ZIP_DEFLATED) as z:
    for k, v in parts.items():
        z.writestr(k, v)
print('ok')
