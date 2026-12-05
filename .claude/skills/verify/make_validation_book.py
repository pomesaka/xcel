# 使い方: python3 -I make_validation_book.py <フォルダ>
# valid.xlsx と valid.orig.xlsx を作る。シート V の入力規則:
#   B2:B6 並びの選択肢 "未着手,着手,完了,1"（停止。error の題と文あり）
#   C2:C6 範囲の選択肢 L!$A$1:$A$4（注意。L の A1:A4 は 文字 a、数 2.5、空、文字 b）
#   D2:D6 整数 1〜10（情報。メッセージ無し）
#   E2:E6 並びの選択肢 "x,y" で showDropDown="1"（▼ を出さない設定）
#   F2:F6 並びの選択肢 "p,q" で showErrorMessage が無い（断らない）
# B2 は「着手」、A 列は見出し。
import sys, os, zipfile, shutil
d = sys.argv[1]; os.makedirs(d, exist_ok=True)
NS = 'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'
ct = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>'''
rels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'''
wb = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook {NS}><sheets><sheet name="V" sheetId="1" r:id="rId1"/><sheet name="L" sheetId="2" r:id="rId2"/></sheets><calcPr calcId="191029"/></workbook>'''
wbrels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/></Relationships>'''
def t(r, s):
    return f'<c r="{r}" t="inlineStr"><is><t>{s}</t></is></c>'
heads = ''.join(t(f'{c}1', h) for c, h in zip('ABCDEF', ['head', 'stop', 'warn', 'info', 'nodd', 'noerr']))
s1 = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet {NS}><dimension ref="A1:F6"/><sheetViews><sheetView workbookViewId="0"/></sheetViews><sheetFormatPr defaultRowHeight="15"/><sheetData><row r="1">{heads}</row><row r="2">{t("B2", "着手")}</row></sheetData><dataValidations count="5"><dataValidation type="list" allowBlank="1" showErrorMessage="1" errorTitle="状態" error="一覧から選ぶ" sqref="B2:B6"><formula1>"未着手,着手,完了,1"</formula1></dataValidation><dataValidation type="list" allowBlank="1" errorStyle="warning" showErrorMessage="1" sqref="C2:C6"><formula1>L!$A$1:$A$4</formula1></dataValidation><dataValidation type="whole" allowBlank="1" errorStyle="information" showErrorMessage="1" sqref="D2:D6"><formula1>1</formula1><formula2>10</formula2></dataValidation><dataValidation type="list" allowBlank="1" showDropDown="1" showErrorMessage="1" sqref="E2:E6"><formula1>"x,y"</formula1></dataValidation><dataValidation type="list" allowBlank="1" sqref="F2:F6"><formula1>"p,q"</formula1></dataValidation></dataValidations><pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" header="0.3" footer="0.3"/></worksheet>'''
s2 = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet {NS}><dimension ref="A1:A4"/><sheetViews><sheetView workbookViewId="0"/></sheetViews><sheetFormatPr defaultRowHeight="15"/><sheetData><row r="1">{t("A1", "a")}</row><row r="2"><c r="A2"><v>2.5</v></c></row><row r="4">{t("A4", "b")}</row></sheetData><pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" header="0.3" footer="0.3"/></worksheet>'''
p = os.path.join(d, 'valid.xlsx')
with zipfile.ZipFile(p, 'w', zipfile.ZIP_DEFLATED) as z:
    for n, x in [('[Content_Types].xml', ct), ('_rels/.rels', rels), ('xl/workbook.xml', wb), ('xl/_rels/workbook.xml.rels', wbrels), ('xl/worksheets/sheet1.xml', s1), ('xl/worksheets/sheet2.xml', s2)]:
        z.writestr(n, x)
shutil.copy(p, os.path.join(d, 'valid.orig.xlsx'))
print(p)
