# 1 行と 1 列を固定したシート F（A1:T80 に値）と、コメント（c1 C3 返事あり、c2 C5:E7 返事あり、c3 D12 届いていない）を作る。
# 使い方: python3 -I make_freeze_book.py <フォルダ> <名前>
import sys, zipfile, os, json
out, name = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
cols = [chr(65 + i) for i in range(20)]
rows = ''.join('<row r="%d">' % r + ''.join('<c r="%s%d"><v>%d</v></c>' % (c, r, r * 100 + i) for i, c in enumerate(cols)) + '</row>' for r in range(1, 81))
sheet = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
         '<sheetViews><sheetView workbookViewId="0"><pane xSplit="1" ySplit="1" topLeftCell="B2" activePane="bottomRight" state="frozen"/></sheetView></sheetViews>'
         '<sheetData>' + rows + '</sheetData></worksheet>')
parts = {
    '[Content_Types].xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>',
    '_rels/.rels': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>',
    'xl/workbook.xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="F" sheetId="1" r:id="rId1"/></sheets></workbook>',
    'xl/_rels/workbook.xml.rels': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>',
    'xl/worksheets/sheet1.xml': sheet,
}
with zipfile.ZipFile(os.path.join(out, name + '.xlsx'), 'w', zipfile.ZIP_DEFLATED) as z:
    for k, v in parts.items():
        z.writestr(k, v)
m = lambda by, t: {'by': by, 'at': '2026-12-05T21:00:00+09:00', 'text': t}
cm = {'version': 1, 'comments': [
    {'id': 'c1', 'sheet': 'F', 'range': 'C3', 'thread': [m('human', 'q'), m('claude', 'a')], 'resolved': False, 'unsent': False},
    {'id': 'c2', 'sheet': 'F', 'range': 'C5:E7', 'thread': [m('human', 'q2'), m('claude', 'a2')], 'resolved': False, 'unsent': False},
    {'id': 'c3', 'sheet': 'F', 'range': 'D12', 'thread': [m('human', 'q3')], 'resolved': False, 'unsent': True},
]}
json.dump(cm, open(os.path.join(out, name + '.xlsx.xcel.json'), 'w'))
print('ok')
