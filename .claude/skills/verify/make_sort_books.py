# 使い方: python3 -I .claude/skills/verify/make_sort_books.py <フォルダ>
# sortState を持つ合成のブック。シート S の A1:D9 に値（1 行目は見出し hA..hD）。
# sorted2.xlsx: autoFilter A1:D9 に sortState A2:D9、条件 A2:A9 と C2:C9 の 2 つ
# wide.xlsx: autoFilter A1:D5、sortState A2:D9（フィルターより広い）
# table.xlsx: 表 T1 A1:D9。表の直下に sortState A2:D9 と条件 C2:C9
# table2.xlsx: 表 T1 A1:D9。表の autoFilter の中に sortState A2:D9 と条件 C2:C9
import sys, zipfile, os
out = sys.argv[1]; os.makedirs(out, exist_ok=True)
NS = 'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'
def ct(table):
    o = '<Override PartName="/xl/tables/table1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.table+xml"/>' if table else ''
    return ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>' + o + '</Types>')
RELS = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'
WB = f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<workbook {NS}><sheets><sheet name="S" sheetId="1" r:id="rId1"/></sheets><calcPr calcId="191029"/></workbook>'
WBRELS = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>'
SHRELS = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/table" Target="../tables/table1.xml"/></Relationships>'
def rows():
    rs = []
    for r in range(1, 10):
        cs = []
        for ci, col in enumerate("ABCD"):
            if r == 1:
                cs.append(f'<c r="{col}{r}" t="inlineStr"><is><t>h{col}</t></is></c>')
            else:
                cs.append(f'<c r="{col}{r}"><v>{r*10+ci}</v></c>')
        rs.append(f'<row r="{r}">{"".join(cs)}</row>')
    return "".join(rs)
FC = '<filterColumn colId="2" hiddenButton="0"><customFilters><customFilter operator="greaterThanOrEqual" val="0"/></customFilters></filterColumn>'
def sheet(af, table):
    tp = '<tableParts count="1"><tablePart r:id="rId1"/></tableParts>' if table else ''
    return f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<worksheet {NS}><sheetData>{rows()}</sheetData>{af}{tp}</worksheet>'
def table(inner):
    cols = "".join(f'<tableColumn id="{i+1}" name="h{c}"/>' for i, c in enumerate("ABCD"))
    return f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<table xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" id="1" name="T1" displayName="T1" ref="A1:D9">{inner}<tableColumns count="4">{cols}</tableColumns><tableStyleInfo name="TableStyleMedium2" showFirstColumn="0" showLastColumn="0" showRowStripes="1" showColumnStripes="0"/></table>'
def book(name, af="", tbl=None):
    p = os.path.join(out, name)
    with zipfile.ZipFile(p, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", ct(tbl is not None)); z.writestr("_rels/.rels", RELS)
        z.writestr("xl/workbook.xml", WB); z.writestr("xl/_rels/workbook.xml.rels", WBRELS)
        z.writestr("xl/worksheets/sheet1.xml", sheet(af, tbl is not None))
        if tbl is not None:
            z.writestr("xl/worksheets/_rels/sheet1.xml.rels", SHRELS)
            z.writestr("xl/tables/table1.xml", table(tbl))
    print(p)
book("sorted2.xlsx", f'<autoFilter ref="A1:D9">{FC}<sortState ref="A2:D9"><sortCondition ref="A2:A9"/><sortCondition descending="1" ref="C2:C9"/></sortState></autoFilter>')
book("wide.xlsx", f'<autoFilter ref="A1:D5">{FC}<sortState ref="A2:D9"><sortCondition ref="A2:A9"/></sortState></autoFilter>')
book("table.xlsx", tbl='<autoFilter ref="A1:D9"/><sortState ref="A2:D9"><sortCondition ref="C2:C9"/></sortState>')
book("table2.xlsx", tbl='<autoFilter ref="A1:D9"><sortState ref="A2:D9"><sortCondition ref="C2:C9"/></sortState></autoFilter>')
