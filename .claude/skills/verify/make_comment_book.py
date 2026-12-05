# コメントと範囲の選択と行の編集を確かめる、2 シートの xlsx と、その横の <book>.xlsx.xcel.json を作る。
# One: A1:F12 に値。B6:C7 は結合。Two: A1:D6 に値。
# コメント: c1 One B2:C3 返事あり / c2 One B3 返事待ち（B3 は c1 と重なる）/ c3 One E8 届いていない /
#           c4 Two A1 解決済み / c5 Two C4 返事あり。帯は 返事あり 2、届いていない 1。
# 使い方: python3 -I make_comment_book.py <フォルダ> <名前>  → <名前>.xlsx、<名前>.orig.xlsx、<名前>.xlsx.xcel.json
import sys, zipfile, os, json

out, name = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
CT = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
      '<Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
      '</Types>')
RELS = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>')
WB = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<sheets><sheet name="One" sheetId="1" r:id="rId1"/><sheet name="Two" sheetId="2" r:id="rId2"/></sheets><calcPr calcId="191029"/></workbook>')
WBRELS = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
          '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/>'
          '</Relationships>')

def col(i):
    return 'ABCDEFGHIJ'[i]

def sheet(rows, cols, tag, merge=None):
    body = ''
    for r in range(1, rows + 1):
        cells = ''
        for c in range(cols):
            ref = f'{col(c)}{r}'
            if merge and ref in merge[1]:
                continue
            cells += f'<c r="{ref}"><v>{r * 10 + c}</v></c>' if c else f'<c r="{ref}" t="inlineStr"><is><t>{tag}{r}</t></is></c>'
        body += f'<row r="{r}">{cells}</row>'
    m = f'<mergeCells count="1"><mergeCell ref="{merge[0]}"/></mergeCells>' if merge else ''
    return ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
            '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
            '<sheetData>' + body + '</sheetData>' + m + '</worksheet>')

for target in (f'{name}.xlsx', f'{name}.orig.xlsx'):
    with zipfile.ZipFile(os.path.join(out, target), 'w', zipfile.ZIP_DEFLATED) as z:
        z.writestr('[Content_Types].xml', CT)
        z.writestr('_rels/.rels', RELS)
        z.writestr('xl/workbook.xml', WB)
        z.writestr('xl/_rels/workbook.xml.rels', WBRELS)
        # 結合の B6:C7 は左上の B6 だけに値を置く
        z.writestr('xl/worksheets/sheet1.xml', sheet(12, 6, 'one', ('B6:C7', {'C6', 'B7', 'C7'})))
        z.writestr('xl/worksheets/sheet2.xml', sheet(6, 4, 'two'))

def msg(by, text, at='2026-12-05T21:00:00+09:00'):
    return {'by': by, 'at': at, 'text': text}

comments = {'version': 1, 'comments': [
    {'id': 'c1', 'sheet': 'One', 'range': 'B2:C3', 'thread': [msg('human', 'B2:C3 の合計は合っている？'), msg('claude', '合っています。B 列と C 列の和です。')], 'resolved': False, 'unsent': False},
    {'id': 'c2', 'sheet': 'One', 'range': 'B3', 'thread': [msg('human', 'B3 を 2 倍にして')], 'resolved': False, 'unsent': False},
    {'id': 'c3', 'sheet': 'One', 'range': 'E8', 'thread': [msg('human', 'E8 の出どころは？')], 'resolved': False, 'unsent': True},
    {'id': 'c4', 'sheet': 'Two', 'range': 'A1', 'thread': [msg('human', '見出しを直した'), msg('claude', '確認しました。')], 'resolved': True, 'unsent': False},
    {'id': 'c5', 'sheet': 'Two', 'range': 'C4', 'thread': [msg('human', 'C4 は何？'), msg('claude', '30 + 4 の値です。')], 'resolved': False, 'unsent': False},
]}
with open(os.path.join(out, f'{name}.xlsx.xcel.json'), 'w') as f:
    json.dump(comments, f, ensure_ascii=False)
print('ok')
