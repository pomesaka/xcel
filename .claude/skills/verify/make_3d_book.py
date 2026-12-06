# covers: none
# 使い方: python3 -I make_3d_book.py <フォルダ> → <フォルダ>/3d.xlsx と 3d.orig.xlsx
# 4 枚（Jan Feb Mar Apr、A1=1..4、B1=10..40）と、3D 参照の名前 Tot（Feb:Apr!$A$1）、Jan!C1 に =SUM(Tot)
import os, shutil, sys, zipfile
work = sys.argv[1]
os.makedirs(work, exist_ok=True)
out = os.path.join(work, "3d.xlsx")
names = ["Jan", "Feb", "Mar", "Apr"]
ns = 'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"'
rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
ct = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>' + "".join(f'<Override PartName="/xl/worksheets/sheet{i+1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>' for i in range(4)) + '</Types>'
wb = f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook {ns} xmlns:r="{rel}"><sheets>' + "".join(f'<sheet name="{n}" sheetId="{i+1}" r:id="rId{i+1}"/>' for i, n in enumerate(names)) + '</sheets><definedNames><definedName name="Tot">Feb:Apr!$A$1</definedName></definedNames><calcPr calcId="191029"/></workbook>'
wbrels = f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' + "".join(f'<Relationship Id="rId{i+1}" Type="{rel}/worksheet" Target="worksheets/sheet{i+1}.xml"/>' for i in range(4)) + '</Relationships>'
def sheet(i):
    extra = '<c r="C1"><f>SUM(Tot)</f><v>9</v></c>' if i == 0 else ''
    return f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet {ns}><sheetData><row r="1"><c r="A1"><v>{i+1}</v></c><c r="B1"><v>{(i+1)*10}</v></c>{extra}</row></sheetData></worksheet>'
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("[Content_Types].xml", ct)
    z.writestr("_rels/.rels", f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="{rel}/officeDocument" Target="xl/workbook.xml"/></Relationships>')
    z.writestr("xl/workbook.xml", wb)
    z.writestr("xl/_rels/workbook.xml.rels", wbrels)
    for i in range(4): z.writestr(f"xl/worksheets/sheet{i+1}.xml", sheet(i))

shutil.copyfile(out, os.path.join(work, "3d.orig.xlsx"))
