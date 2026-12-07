# 使い方: python3 -I make_replay_book.py <フォルダ>
# 行の編集の保存で、開いたときの結合とオートフィルターを確かめるブックを作る。どれもシート S の A1:D9 に値（1 行目は見出し）。
# merge.xlsx は結合 B3:C4 と H20:I21（結合の左上でないセルに値を書かない）、filter.xlsx はオートフィルター A1:D9（C 列に条件）、
# both.xlsx は両方、sorted.xlsx は filter.xlsx のフィルターに sortState を足したもの。sheetData の後ろに autoFilter、mergeCells の順に置く（CT_Worksheet の順）。
import sys, zipfile, os
out = sys.argv[1]
os.makedirs(out, exist_ok=True)
CT = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>'''
RELS = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'''
WB = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="S" sheetId="1" r:id="rId1"/></sheets>%s<calcPr calcId="191029"/></workbook>'''
WBRELS = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>'''

def rows(merge_blank):
    # A1:D9 の値。見出しは 1 行目。merge_blank の番地には値を書かない（結合の中の左上のほか）
    rs = []
    for r in range(1, 10):
        cs = []
        for ci, col in enumerate("ABCD"):
            ref = f"{col}{r}"
            if ref in merge_blank:
                continue
            if r == 1:
                cs.append(f'<c r="{ref}" t="inlineStr"><is><t>h{col}</t></is></c>')
            else:
                cs.append(f'<c r="{ref}"><v>{r*10+ci}</v></c>')
        rs.append(f'<row r="{r}">{"".join(cs)}</row>')
    return "".join(rs)

def sheet(merge, autofilter, sort=False):
    blank = {"C3", "B4", "C4"} if merge else set()
    m = '<mergeCells count="2"><mergeCell ref="B3:C4"/><mergeCell ref="H20:I21"/></mergeCells>' if merge else ""
    st = '<sortState ref="A2:D9"><sortCondition ref="A2:A9"/></sortState>' if sort else ""
    af = ('<autoFilter ref="A1:D9"><filterColumn colId="2" hiddenButton="0"><customFilters><customFilter operator="greaterThanOrEqual" val="0"/></customFilters></filterColumn>' + st + '</autoFilter>'
          if autofilter else "")
    return ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
            '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
            f'<sheetData>{rows(blank)}</sheetData>{af}{m}</worksheet>')

def book(name, merge, autofilter, sort=False):
    dn = ('<definedNames><definedName name="_xlnm._FilterDatabase" localSheetId="0" hidden="1">S!$A$1:$D$9</definedName></definedNames>'
          if autofilter else "")
    p = os.path.join(out, name)
    with zipfile.ZipFile(p, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", CT)
        z.writestr("_rels/.rels", RELS)
        z.writestr("xl/workbook.xml", WB % dn)
        z.writestr("xl/_rels/workbook.xml.rels", WBRELS)
        z.writestr("xl/worksheets/sheet1.xml", sheet(merge, autofilter, sort))
    print(p)

book("merge.xlsx", True, False)
book("filter.xlsx", False, True)
book("both.xlsx", True, True)
book("sorted.xlsx", False, True, sort=True)
