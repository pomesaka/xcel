import sys, zipfile, shutil
out = sys.argv[1] + "/link.xlsx"
def f(r, formula, v):
    formula = formula.replace("&", "&amp;").replace('"', "&quot;")
    return f'<c r="{r}" t="str"><f>{formula}</f><v>{v}</v></c>'
one = "".join([
  '<row r="1">' + f("A1", 'HYPERLINK("https://example.com/","web")', "web") + '</row>',
  '<row r="2">' + f("A2", 'HYPERLINK("mailto:a@example.com","mail")', "mail") + '</row>',
  '<row r="3">' + f("A3", 'HYPERLINK("#Two!C5","jump")', "jump") + '</row>',
  '<row r="4">' + f("A4", 'HYPERLINK("javascript:alert(1)","bad")', "bad") + '</row>',
  '<row r="5"><c r="A5" t="inlineStr"><is><t>https://example.com/plain</t></is></c></row>',
  '<row r="6">' + f("A6", 'HYPERLINK("#Hid!A1","hid")', "hid") + '</row>',
  '<row r="7">' + f("A7", 'HYPERLINK("#two!B9000","far")', "far") + '</row>',
  '<row r="8">' + f("A8", 'HYPERLINK("#D2","here")', "here") + '</row>',
])
def sheet(rows, tail=""):
    return ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>' + rows + '</sheetData>' + tail + '</worksheet>')
# Two の A1 のハイパーリンクの部品（行 1 の削除は元に戻せない）
links = '<hyperlinks><hyperlink ref="A1" location="One!A1"/></hyperlinks>'
two = '<row r="1"><c r="A1" t="inlineStr"><is><t>two</t></is></c></row>'
ct = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
  '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>'
  '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
  + "".join(f'<Override PartName="/xl/worksheets/sheet{i}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>' for i in (1,2,3)) + '</Types>')
rels = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
  '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>')
wb = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
  '<sheets><sheet name="One" sheetId="1" r:id="rId1"/><sheet name="Two" sheetId="2" r:id="rId2"/><sheet name="Hid" sheetId="3" state="hidden" r:id="rId3"/></sheets><calcPr calcId="191029"/></workbook>')
wrels = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
  + "".join(f'<Relationship Id="rId{i}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet{i}.xml"/>' for i in (1,2,3)) + '</Relationships>')
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("[Content_Types].xml", ct); z.writestr("_rels/.rels", rels)
    z.writestr("xl/workbook.xml", wb); z.writestr("xl/_rels/workbook.xml.rels", wrels)
    z.writestr("xl/worksheets/sheet1.xml", sheet(one)); z.writestr("xl/worksheets/sheet2.xml", sheet(two, links)); z.writestr("xl/worksheets/sheet3.xml", sheet(two))
shutil.copy(out, sys.argv[1] + "/link.orig.xlsx")
print(out)
