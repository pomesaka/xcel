# covers: none
# xcel shot の確かめ用のブックを作る。
#   over.xlsx: S の A1:A3 に長い文字（B 列より右へはみ出す）、Two シートに値
#   big.xlsx : S に 1 行目 A..AZ と A 列 5000 行の値（--range 省略で大きすぎる）
# 使い方: python3 -I make_shot_books.py <フォルダ>
import sys, os, zipfile
out = sys.argv[1]
os.makedirs(out, exist_ok=True)
CT = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>%s</Types>'
OV = '<Override PartName="/xl/worksheets/sheet%d.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
RELS = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'
def col(i):
    s = ''
    i += 1
    while i:
        i, r = divmod(i - 1, 26)
        s = chr(65 + r) + s
    return s
def book(path, sheets):
    wb = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>' + ''.join('<sheet name="%s" sheetId="%d" r:id="rId%d"/>' % (n, i + 1, i + 1) for i, (n, _) in enumerate(sheets)) + '</sheets></workbook>'
    wr = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' + ''.join('<Relationship Id="rId%d" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet%d.xml"/>' % (i + 1, i + 1) for i in range(len(sheets))) + '</Relationships>'
    with zipfile.ZipFile(path, 'w', zipfile.ZIP_DEFLATED) as z:
        z.writestr('[Content_Types].xml', CT % ''.join(OV % (i + 1) for i in range(len(sheets))))
        z.writestr('_rels/.rels', RELS)
        z.writestr('xl/workbook.xml', wb)
        z.writestr('xl/_rels/workbook.xml.rels', wr)
        for i, (_, data) in enumerate(sheets):
            z.writestr('xl/worksheets/sheet%d.xml' % (i + 1), '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>' + data + '</sheetData></worksheet>')
def s(ref, t):
    return '<c r="%s" t="inlineStr"><is><t>%s</t></is></c>' % (ref, t)
over = ''.join('<row r="%d">%s</row>' % (r, s('A%d' % r, 'LONG TEXT OVERFLOWING FROM COLUMN A ROW %d' % r)) for r in range(1, 4))
over += '<row r="5">%s<c r="C5"><v>42</v></c></row>' % s('B5', 'b5')
two = '<row r="1">%s</row>' % s('A1', 'two')
book(os.path.join(out, 'over.xlsx'), [('S', over), ('Two', two)])
rows = ['<row r="1">' + ''.join('<c r="%s1"><v>%d</v></c>' % (col(i), i) for i in range(52)) + '</row>']
rows += ['<row r="%d"><c r="A%d"><v>%d</v></c></row>' % (r, r, r) for r in range(2, 5001)]
book(os.path.join(out, 'big.xlsx'), [('S', ''.join(rows))])
print('ok')
