# シートの並べ替え（xcel move-sheet、POST /api/sheets/move、タブのドラッグ）を確かめる 2 つの xlsx を作る。
# ms.xlsx: Sheet1、Sheet2..Sheet6（A1 に 2..6）、Hid（隠したシート、A1 100）の 7 枚。
#   Sheet1 の A1 =SUM(Sheet2:Sheet4!A1)（9）、A2 =SUM(Sheet2:Sheet6!A1)（20）、A3 =SHEET()（1）、A4 =SHEETS()（7）、
#   A5 =SHEET(Sheet5!A1)（5）、A6 =SHEETS(Sheet2:Sheet4!A1)（3）、A7 =SUM(Tot)（12）、A8 =A1*10（90。下流）
#   名前: Tot = Sheet3:Sheet5!$A$1（全体）、_xlnm.Print_Area（localSheetId 2 = Sheet3）、LocalN（localSheetId 6 = Hid）
#   workbookView の activeTab="3"（Sheet4）、firstSheet="1"（Sheet2）
# hid.xlsx: A、H1（隠す）、B、C、H2（隠す）、D の 6 枚。A1 にシートの名前。タブは A B C D
# 使い方: python3 -I make_move_sheet_book.py <フォルダ>  → ms.xlsx、ms.orig.xlsx、hid.xlsx、hid.orig.xlsx
import sys, zipfile, os, shutil

out = sys.argv[1]
os.makedirs(out, exist_ok=True)
NS = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main'
R = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
H = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'


def esc(s):
    return s.replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;').replace('"', '&quot;')


def sheet(cells):
    rows = {}
    for ref, xml in cells:
        rows.setdefault(int(''.join(ch for ch in ref if ch.isdigit())), []).append(xml)
    body = ''.join(f'<row r="{r}">{"".join(rows[r])}</row>' for r in sorted(rows))
    return H + f'<worksheet xmlns="{NS}"><sheetData>{body}</sheetData></worksheet>'


def num(ref, v):
    return (ref, f'<c r="{ref}"><v>{v}</v></c>')


def txt(ref, t):
    return (ref, f'<c r="{ref}" t="inlineStr"><is><t>{esc(t)}</t></is></c>')


def fml(ref, f, v):
    return (ref, f'<c r="{ref}"><f>{esc(f)}</f><v>{v}</v></c>')


def book(path, sheets, extra_wb=''):
    # sheets: [(名前, 隠すか, セルの並び)]
    n = len(sheets)
    ct = (H + '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/>'
          '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
          + ''.join(f'<Override PartName="/xl/worksheets/sheet{i+1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>' for i in range(n))
          + '</Types>')
    rels = H + f'<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="{R}/officeDocument" Target="xl/workbook.xml"/></Relationships>'
    shs = ''.join(
        f'<sheet name="{esc(nm)}" sheetId="{i+1}"' + (' state="hidden"' if hid else '') + f' r:id="rId{i+1}"/>'
        for i, (nm, hid, _) in enumerate(sheets))
    views, names = extra_wb
    wb = H + f'<workbook xmlns="{NS}" xmlns:r="{R}">{views}<sheets>{shs}</sheets>{names}<calcPr calcId="191029"/></workbook>'
    wbrels = (H + '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
              + ''.join(f'<Relationship Id="rId{i+1}" Type="{R}/worksheet" Target="worksheets/sheet{i+1}.xml"/>' for i in range(n))
              + '</Relationships>')
    with zipfile.ZipFile(path, 'w', zipfile.ZIP_DEFLATED) as z:
        z.writestr('[Content_Types].xml', ct)
        z.writestr('_rels/.rels', rels)
        z.writestr('xl/workbook.xml', wb)
        z.writestr('xl/_rels/workbook.xml.rels', wbrels)
        for i, (_, _, cells) in enumerate(sheets):
            z.writestr(f'xl/worksheets/sheet{i+1}.xml', sheet(cells))
    shutil.copyfile(path, path.replace('.xlsx', '.orig.xlsx'))


s1 = [fml('A1', 'SUM(Sheet2:Sheet4!A1)', 9), fml('A2', 'SUM(Sheet2:Sheet6!A1)', 20),
      fml('A3', 'SHEET()', 1), fml('A4', 'SHEETS()', 7), fml('A5', 'SHEET(Sheet5!A1)', 5),
      fml('A6', 'SHEETS(Sheet2:Sheet4!A1)', 3), fml('A7', 'SUM(Tot)', 12), fml('A8', 'A1*10', 90)]
ms = [('Sheet1', False, s1)] + [(f'Sheet{k}', False, [num('A1', k)]) for k in range(2, 7)] + [('Hid', True, [num('A1', 100)])]
views = '<bookViews><workbookView xWindow="0" yWindow="0" windowWidth="16000" windowHeight="9000" firstSheet="1" activeTab="3"/></bookViews>'
names = ('<definedNames><definedName name="_xlnm.Print_Area" localSheetId="2">Sheet3!$A$1:$B$2</definedName>'
         '<definedName name="LocalN" localSheetId="6">Hid!$A$1</definedName>'
         '<definedName name="Tot">Sheet3:Sheet5!$A$1</definedName></definedNames>')
book(os.path.join(out, 'ms.xlsx'), ms, (views, names))

hid = [(n, n.startswith('H'), [txt('A1', n)]) for n in ['A', 'H1', 'B', 'C', 'H2', 'D']]
book(os.path.join(out, 'hid.xlsx'), hid, ('', ''))
print('ok')
