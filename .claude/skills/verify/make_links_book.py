# covers: none
# ブックのフォルダ <dir>/book に links.xlsx と資料を作る。使い方: python3 -I make_links_book.py <dir>
import sys, os, zipfile, shutil

base = sys.argv[1]
d = os.path.join(base, "book")
shutil.rmtree(d, ignore_errors=True)
os.makedirs(os.path.join(d, "notes", "sub"))
open(os.path.join(base, "outside.md"), "w").write("OUTSIDE SECRET\n")
open(os.path.join(d, "notes", "a.md"), "w").write("# A note\n\n<script>alert(1)</script> **raw**\n")
open(os.path.join(d, "notes", "sub", "b c.md"), "w").write("space file\n")
open(os.path.join(d, "page.html"), "w").write(
    "<!doctype html><title>page-orig</title><body><h1>page</h1>"
    "<script>document.title='SCRIPT-RAN';document.body.dataset.ran='1'</script></body>")
open(os.path.join(d, "secret.env"), "w").write("TOKEN=abc\n")
open(os.path.join(d, ".hidden.md"), "w").write("hidden\n")
os.symlink("../../outside.md", os.path.join(d, "notes", "out.md"))   # フォルダの外
os.symlink("../secret.env", os.path.join(d, "notes", "env.md"))      # 中だが開けない拡張子
os.symlink("a.md", os.path.join(d, "notes", "alias.md"))             # 中の .md（出せる）

NS = 'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'
def t(r, s):
    return f'<c r="{r}" t="inlineStr"><is><t>{s}</t></is></c>'
def fm(r, formula, v):
    formula = formula.replace("&", "&amp;").replace('"', "&quot;")
    return f'<c r="{r}" t="str"><f>{formula}</f><v>{v}</v></c>'
def row(n, *cells):
    return f'<row r="{n}">' + "".join(cells) + '</row>'

main_rows = "".join([
    row(1, t("A1", "ext-part")),
    row(2, t("A2", "md-part")),
    row(3, t("A3", "inbook-part")),
    row(4, t("A4", "html-part")),
    row(5, t("A5", "https://example.com/"), t("E5", "range-top")),
    row(6, t("A6", "notes/a.md")),
    row(7, t("A7", "hello")),
    row(8, t("A8", "secret.env")),
    row(9, t("A9", "../outside.md")),
    row(10, fm("A10", 'HYPERLINK("page.html","f")', "f")),
    row(11, t("A11", "https://example.com/text")),
    row(12, t("A12", "frag-part")),
    row(13, t("A13", "symlink-out")),
    row(14, t("A14", "space-part")),
    row(15, t("A15", "  https://example.com/sp  ")),
    row(16, t("A16", "see https://example.com/")),
    row(17, t("A17", "env-symlink")),
    row(18, t("A18", "alias-symlink")),
])
main_links = ('<hyperlinks>'
    '<hyperlink ref="A1" r:id="rId1"/>'
    '<hyperlink ref="A2" r:id="rId2"/>'
    '<hyperlink ref="A3" location="Sheet2!B3"/>'
    '<hyperlink ref="A4" r:id="rId3"/>'
    '<hyperlink ref="E5:F9" r:id="rId3"/>'
    '<hyperlink ref="A10" r:id="rId1"/>'
    '<hyperlink ref="A11" r:id="rId2"/>'
    '<hyperlink ref="A12" r:id="rId3" location="frag"/>'
    '<hyperlink ref="A13" r:id="rId4"/>'
    '<hyperlink ref="A14" r:id="rId5"/>'
    '<hyperlink ref="A17" r:id="rId6"/>'
    '<hyperlink ref="A18" r:id="rId7"/>'
    '</hyperlinks>')
main_rels = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    + "".join(f'<Relationship Id="{i}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink" Target="{tg}" TargetMode="External"/>'
              for i, tg in [("rId1", "https://example.com/ext"), ("rId2", "notes/a.md"), ("rId3", "page.html"),
                            ("rId4", "notes/out.md"), ("rId5", "notes/sub/b%20c.md"), ("rId6", "notes/env.md"),
                            ("rId7", "notes/alias.md")])
    + '</Relationships>')
two_rows = row(1, t("A1", "two")) + row(3, t("B3", "landing"))
big_rows = row(1, t("A1", "big-top")) + row(70, t("AH70", "big-end"))
big_links = '<hyperlinks><hyperlink ref="A1:AH70" r:id="rId1"/></hyperlinks>'
big_rels = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink" Target="notes/a.md" TargetMode="External"/></Relationships>')

def sheet(rows, tail=""):
    return f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet {NS}><sheetData>{rows}</sheetData>{tail}</worksheet>'
ct = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
  '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>'
  '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
  + "".join(f'<Override PartName="/xl/worksheets/sheet{i}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>' for i in (1,2,3)) + '</Types>')
rels = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
  '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>')
wb = (f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook {NS}>'
  '<sheets><sheet name="Main" sheetId="1" r:id="rId1"/><sheet name="Sheet2" sheetId="2" r:id="rId2"/><sheet name="Big" sheetId="3" r:id="rId3"/></sheets><calcPr calcId="191029"/></workbook>')
wrels = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
  + "".join(f'<Relationship Id="rId{i}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet{i}.xml"/>' for i in (1,2,3)) + '</Relationships>')
out = os.path.join(d, "links.xlsx")
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("[Content_Types].xml", ct); z.writestr("_rels/.rels", rels)
    z.writestr("xl/workbook.xml", wb); z.writestr("xl/_rels/workbook.xml.rels", wrels)
    z.writestr("xl/worksheets/sheet1.xml", sheet(main_rows, main_links))
    z.writestr("xl/worksheets/_rels/sheet1.xml.rels", main_rels)
    z.writestr("xl/worksheets/sheet2.xml", sheet(two_rows))
    z.writestr("xl/worksheets/sheet3.xml", sheet(big_rows, big_links))
    z.writestr("xl/worksheets/_rels/sheet3.xml.rels", big_rels)
shutil.copy(out, os.path.join(d, "links.orig.xlsx"))
print(out)
