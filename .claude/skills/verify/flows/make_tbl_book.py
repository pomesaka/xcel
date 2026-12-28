# covers: none
# 罫線の色、書式の無いリンク、replace、行と列の削除とコメント、表の続きに行を足す、を確かめる xlsx を作る。
# 値は作り物。styles.xml を持つ（format と fix が使える）。
# S: A1:C1 見出し（xf1 細線の格子と灰色の塗り）、A2:C3 データ（xf1）、A4:C4 最後の行（xf2 下だけ medium の閉じの線）
#    E10 =HYPERLINK（書式なし）、E11 =HYPERLINK（文字の色 #112233、下線なし）、E12 =HYPERLINK（下線あり）
#    H1 "apple pie"、H2 "pineapple"、H3 =H1&"!"（式）、H4 5（数）、I1 =LEN(H1)（下流）
#    K1:M1 に値（罫線の色を引く所）
# Two: A1:C6 に値（行と列の削除とコメント）
# 使い方: python3 -I make_tbl_book.py <フォルダ> <名前>  → <名前>.xlsx と <名前>.orig.xlsx
import sys, zipfile, os, shutil

out, name = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
NS = 'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"'
H = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
CT = (H + '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
      '<Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
      '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
      '</Types>')
RELS = (H + '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>')
WB = (H + f'<workbook {NS} xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<sheets><sheet name="S" sheetId="1" r:id="rId1"/><sheet name="Two" sheetId="2" r:id="rId2"/></sheets><calcPr calcId="191029"/></workbook>')
WBRELS = (H + '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
          '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/>'
          '<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
          '</Relationships>')
STYLES = (H + f'<styleSheet {NS}>'
          '<fonts count="3"><font><sz val="11"/><name val="Calibri"/></font>'
          '<font><sz val="11"/><color rgb="FF112233"/><name val="Calibri"/></font>'
          '<font><u/><sz val="11"/><name val="Calibri"/></font></fonts>'
          '<fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>'
          '<fill><patternFill patternType="solid"><fgColor rgb="FFEEEEEE"/><bgColor indexed="64"/></patternFill></fill></fills>'
          '<borders count="3"><border><left/><right/><top/><bottom/><diagonal/></border>'
          '<border><left style="thin"/><right style="thin"/><top style="thin"/><bottom style="thin"/><diagonal/></border>'
          '<border><left style="thin"/><right style="thin"/><top style="thin"/><bottom style="medium"/><diagonal/></border></borders>'
          '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
          '<cellXfs count="5"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
          '<xf numFmtId="0" fontId="0" fillId="2" borderId="1" xfId="0" applyFill="1" applyBorder="1"/>'
          '<xf numFmtId="0" fontId="0" fillId="2" borderId="2" xfId="0" applyFill="1" applyBorder="1"/>'
          '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
          '<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs>'
          '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>')

def s(r, text, xf=0):
    return f'<c r="{r}" s="{xf}" t="inlineStr"><is><t>{text}</t></is></c>'
def n(r, v, xf=0):
    return f'<c r="{r}" s="{xf}"><v>{v}</v></c>'
def f(r, formula, v, xf=0, t="str"):
    formula = formula.replace("&", "&amp;").replace('"', "&quot;")
    tt = f' t="{t}"' if t else ''
    return f'<c r="{r}" s="{xf}"{tt}><f>{formula}</f><v>{v}</v></c>'

rows = {
    1: [s("A1", "id", 1), s("B1", "name", 1), s("C1", "qty", 1), s("H1", "apple pie"), f("I1", "LEN(H1)", "9", t=None), s("K1", "k"), s("L1", "l"), s("M1", "m")],
    2: [n("A2", 1, 1), s("B2", "alpha", 1), n("C2", 10, 1), s("H2", "pineapple")],
    3: [n("A3", 2, 1), s("B3", "beta", 1), n("C3", 20, 1), f("H3", 'H1&"!"', "apple pie!")],
    4: [n("A4", 3, 2), s("B4", "gamma", 2), n("C4", 30, 2), n("H4", 5)],
    10: [f("E10", 'HYPERLINK("https://example.com/","plain")', "plain")],
    11: [f("E11", 'HYPERLINK("https://example.com/c","colored")', "colored", xf=3)],
    12: [f("E12", 'HYPERLINK("https://example.com/u","under")', "under", xf=4)],
}
def sheet(rows):
    body = "".join(f'<row r="{r}">' + "".join(cs) + '</row>' for r, cs in sorted(rows.items()))
    return H + f'<worksheet {NS}><sheetData>' + body + '</sheetData></worksheet>'
two = {r: [n(f"{c}{r}", r * 10 + i) for i, c in enumerate("ABC")] for r in range(1, 7)}

path = os.path.join(out, name + ".xlsx")
with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("[Content_Types].xml", CT)
    z.writestr("_rels/.rels", RELS)
    z.writestr("xl/workbook.xml", WB)
    z.writestr("xl/_rels/workbook.xml.rels", WBRELS)
    z.writestr("xl/styles.xml", STYLES)
    z.writestr("xl/worksheets/sheet1.xml", sheet(rows))
    z.writestr("xl/worksheets/sheet2.xml", sheet(two))
shutil.copy(path, os.path.join(out, name + ".orig.xlsx"))
print(path)
