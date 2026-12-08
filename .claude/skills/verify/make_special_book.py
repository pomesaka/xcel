# covers: none
# 使い方: python3 -I make_special_book.py <フォルダ>
# special.xlsx と special.orig.xlsx を作る。シート名に記号を持つ 6 枚（A&B、売上 2024、q#%+、it's (1)!、😀 絵、Plain）。
# styles.xml は最小のもの（書式を変えられる）。
# 各シート（Plain を除く）: A1=i*100+1, A2=i*100+2, A3=i*100+3, B1="s<i>", C1="=A1*2", A150="far<i>"（2 段目の塊）, AH1="col<i>"（2 列目の塊）。
# Plain の A<i> は各シートの A1 を指す式。各シートの B2 に "apple<i>"（検索と置換の的）。
import sys, os, zipfile, shutil
from xml.sax.saxutils import escape
d = sys.argv[1]; os.makedirs(d, exist_ok=True)
names = ["A&B", "売上 2024", "q#%+", "it's (1)!", "😀 絵", "Plain"]
NS = 'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'
WS = 'application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml'
ov = ''.join(f'<Override PartName="/xl/worksheets/sheet{i+1}.xml" ContentType="{WS}"/>' for i in range(len(names)))
ct = f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>{ov}<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>'
rels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'
sh = ''.join(f'<sheet name="{escape(n, {chr(39): "&apos;"})}" sheetId="{i+1}" r:id="rId{i+1}"/>' for i, n in enumerate(names))
wb = f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<workbook {NS}><sheets>{sh}</sheets><calcPr calcId="191029"/></workbook>'
W = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet'
rl = ''.join(f'<Relationship Id="rId{i+1}" Type="{W}" Target="worksheets/sheet{i+1}.xml"/>' for i in range(len(names))) + '<Relationship Id="rId99" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
styles = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="1"><font><sz val="11"/><name val="Calibri"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>'
wbrels = f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">{rl}</Relationships>'
HEAD = '<sheetViews><sheetView workbookViewId="0"/></sheetViews><sheetFormatPr defaultRowHeight="15"/>'
def s(at, t): return f'<c r="{at}" t="inlineStr"><is><t>{escape(t)}</t></is></c>'
def q(n): return "'" + n.replace("'", "''") + "'"
parts = []
for i, n in enumerate(names):
    k = i + 1
    if n == "Plain":
        rows = ''.join(f'<row r="{j+1}"><c r="A{j+1}"><f>{escape(q(m))}!A1</f><v>{(j+1)*100+1}</v></c></row>' for j, m in enumerate(names[:-1]))
        body = f'<dimension ref="A1:A5"/>{HEAD}<sheetData>{rows}</sheetData>'
    else:
        body = (f'<dimension ref="A1:AH150"/>{HEAD}<sheetData>'
                f'<row r="1"><c r="A1"><v>{k*100+1}</v></c>{s("B1", f"s{k}")}<c r="C1"><f>A1*2</f><v>{(k*100+1)*2}</v></c>{s("AH1", f"col{k}")}</row>'
                f'<row r="2"><c r="A2"><v>{k*100+2}</v></c>{s("B2", f"apple{k}")}</row>'
                f'<row r="3"><c r="A3"><v>{k*100+3}</v></c></row>'
                f'<row r="150">{s("A150", f"far{k}")}</row></sheetData>')
    parts.append((f'xl/worksheets/sheet{k}.xml', f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<worksheet {NS}>{body}<pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" header="0.3" footer="0.3"/></worksheet>'))
p = os.path.join(d, 'special.xlsx')
with zipfile.ZipFile(p, 'w', zipfile.ZIP_DEFLATED) as z:
    for n, t in [('[Content_Types].xml', ct), ('_rels/.rels', rels), ('xl/workbook.xml', wb), ('xl/_rels/workbook.xml.rels', wbrels), ('xl/styles.xml', styles)] + parts:
        z.writestr(n, t)
shutil.copy(p, os.path.join(d, 'special.orig.xlsx'))
print(p)
