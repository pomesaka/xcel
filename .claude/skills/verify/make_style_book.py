# テーマの色、横の揃え、罫線、日付の形式を確かめる xlsx を作る。
# styled.xlsx: theme1.xml（accent1=FF0000, accent2=00AA00）と indexedColors（10 番を FF8800）を持つ
# notheme.xlsx: 同じセルと書式で、テーマの部品と indexedColors を持たない
# どちらも .orig.xlsx の複製を作る。
import sys, zipfile, os

out = sys.argv[1]
os.makedirs(out, exist_ok=True)

def ct(theme):
    o = ('<Override PartName="/xl/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>' if theme else '')
    return ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
            '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
            '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
            '<Default Extension="xml" ContentType="application/xml"/>'
            '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
            '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
            '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
            + o + '</Types>')

RELS = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'''
WB = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="S" sheetId="1" r:id="rId1"/></sheets><calcPr calcId="191029"/></workbook>'''

def wbrels(theme):
    t = ('<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="theme/theme1.xml"/>' if theme else '')
    return ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
            '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
            + t + '</Relationships>')

def clr(name, rgb):
    return f'<a:{name}><a:srgbClr val="{rgb}"/></a:{name}>'

THEME = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
         '<a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="T"><a:themeElements><a:clrScheme name="T">'
         '<a:dk1><a:sysClr val="windowText" lastClr="000000"/></a:dk1><a:lt1><a:sysClr val="window" lastClr="FFFFFF"/></a:lt1>'
         + clr('dk2', '1F2937') + clr('lt2', 'EEEEEE') + clr('accent1', 'FF0000') + clr('accent2', '00AA00')
         + clr('accent3', '777777') + clr('accent4', 'FFCC00') + clr('accent5', '3366FF') + clr('accent6', '22AA44')
         + clr('hlink', '0000EE') + clr('folHlink', '551A8B') +
         '</a:clrScheme><a:fontScheme name="T"><a:majorFont><a:latin typeface="Calibri"/><a:ea typeface=""/><a:cs typeface=""/></a:majorFont>'
         '<a:minorFont><a:latin typeface="Calibri"/><a:ea typeface=""/><a:cs typeface=""/></a:minorFont></a:fontScheme>'
         '<a:fmtScheme name="T"><a:fillStyleLst/><a:lnStyleLst/><a:effectStyleLst/><a:bgFillStyleLst/></a:fmtScheme>'
         '</a:themeElements></a:theme>')

def indexed():
    pal = ['000000'] * 64
    pal[10] = 'FF8800'
    return '<colors><indexedColors>' + ''.join(f'<rgbColor rgb="FF{c}"/>' for c in pal) + '</indexedColors></colors>'

def side(name, style=None, color='<color auto="1"/>'):
    if style is None:
        return f'<{name}/>'
    return f'<{name} style="{style}">{color}</{name}>'

def border(l=None, r=None, t=None, b=None, color='<color auto="1"/>'):
    return ('<border>' + side('left', l, color) + side('right', r, color) + side('top', t, color)
            + side('bottom', b, color) + '<diagonal/></border>')

BORDERS = [
    border(),                                              # 0 なし
    border('thin', 'thin', 'thin', 'thin'),                # 1 細線
    border('thick', 'thick', 'thick', 'thick'),            # 2 太線
    border(b='double'),                                    # 3 下に二重線
    border('dotted', 'dotted', 'dotted', 'dotted'),        # 4 点線
    border('medium', 'medium', 'medium', 'medium', '<color rgb="FFFF00FF"/>'),  # 5 マゼンタの中線
    border('thin', 'thin', 'thin', 'thin', '<color theme="5"/>'),              # 6 テーマ accent2 の細線
]

def xf(num=0, font=0, fill=0, border=0, align=None):
    a = f' applyNumberFormat="1"' if num else ''
    if align:
        return f'<xf numFmtId="{num}" fontId="{font}" fillId="{fill}" borderId="{border}" xfId="0"{a} applyAlignment="1"><alignment {align}/></xf>'
    return f'<xf numFmtId="{num}" fontId="{font}" fillId="{fill}" borderId="{border}" xfId="0"{a}/>'

XFS = [
    xf(),                                  # 0 標準
    xf(fill=2),                            # 1 塗り theme 4
    xf(fill=3),                            # 2 塗り indexed 10
    xf(align='horizontal="center"'),       # 3
    xf(align='horizontal="right"'),        # 4
    xf(align='horizontal="left"'),         # 5
    xf(align='horizontal="centerContinuous"'),  # 6
    xf(border=1),                          # 7 細線
    xf(border=2),                          # 8 太線
    xf(border=3),                          # 9 二重線
    xf(border=4),                          # 10 点線
    xf(border=5),                          # 11 色付きの中線
    xf(border=1, align='vertical="top" wrapText="1"'),  # 12 日付を打って保存する先
    xf(num=2),                             # 13 0.00
    xf(border=1),                          # 14 結合セル
    xf(font=1),                            # 15 文字の色 theme 5 (accent2)
    xf(border=6),                          # 16 テーマ色の罫線
]

def styles(with_indexed):
    return ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
            '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
            '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><sz val="11"/><color theme="5"/><name val="Calibri"/></font></fonts>'
            '<fills count="4"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>'
            '<fill><patternFill patternType="solid"><fgColor theme="4"/><bgColor indexed="64"/></patternFill></fill>'
            '<fill><patternFill patternType="solid"><fgColor indexed="10"/><bgColor indexed="64"/></patternFill></fill></fills>'
            f'<borders count="{len(BORDERS)}">' + ''.join(BORDERS) + '</borders>'
            '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
            f'<cellXfs count="{len(XFS)}">' + ''.join(XFS) + '</cellXfs>'
            '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
            + (indexed() if with_indexed else '') +
            '</styleSheet>')

def s(ref, style, v=None):
    if v is None:
        return f'<c r="{ref}" s="{style}"/>'
    if isinstance(v, str):
        return f'<c r="{ref}" s="{style}" t="inlineStr"><is><t>{v}</t></is></c>'
    return f'<c r="{ref}" s="{style}"><v>{v}</v></c>'

ROWS = {
    1: [s('A1', 1, 'theme4'), s('B1', 2, 'idx10'), s('C1', 15, 'accent2')],
    3: [s('A3', 3, 'center'), s('B3', 4, 'right'), s('C3', 5, 123), s('D3', 6, 'cc'), s('E3', 0, 'gen'), s('F3', 0, 456), s('G3', 3, 789)],
    5: [s('B5', 7), s('D5', 8), s('F5', 9, 'dbl'), s('H5', 10), s('J5', 11), s('L5', 16)],
    8: [s('B8', 14, 'merged'), s('C8', 14), s('D8', 14)],
    9: [s('B9', 14), s('C9', 14), s('D9', 14)],
    11: [s('B11', 12), s('C11', 13, 1.5), s('D11', 0)],
}

def sheet():
    rows = ''.join(f'<row r="{r}">' + ''.join(cs) + '</row>' for r, cs in sorted(ROWS.items()))
    return ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
            '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
            '<cols><col min="1" max="12" width="12" customWidth="1"/></cols>'
            '<sheetData>' + rows + '</sheetData><mergeCells count="1"><mergeCell ref="B8:D9"/></mergeCells></worksheet>')

for name, theme in (('styled', True), ('notheme', False)):
    for target in (f'{name}.xlsx', f'{name}.orig.xlsx'):
        with zipfile.ZipFile(os.path.join(out, target), 'w', zipfile.ZIP_DEFLATED) as z:
            z.writestr('[Content_Types].xml', ct(theme))
            z.writestr('_rels/.rels', RELS)
            z.writestr('xl/workbook.xml', WB)
            z.writestr('xl/_rels/workbook.xml.rels', wbrels(theme))
            z.writestr('xl/styles.xml', styles(theme))
            z.writestr('xl/worksheets/sheet1.xml', sheet())
            if theme:
                z.writestr('xl/theme/theme1.xml', THEME)
print('ok')
